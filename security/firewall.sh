#!/bin/sh
# In-VM egress firewall for Lima VZ Linux CI tier VMs (vm-ci-pr, vm-ci-deploy,
# vm-ci-imagebuild). Runs as root via ci-pool-firewall.service before
# docker.service starts, and idempotently on re-run.
#
# Every job container may reach the public internet (and 1.1.1.1 / 8.8.8.8 DNS,
# unless its repo's egress policy is locked) and nothing else. Both IPv4 and IPv6 egress to host loopback (192.168.5.2),
# RFC1918 LAN/Docker bridges, Tailscale CGNAT (100.64.0.0/10), link-local /
# metadata (169.254.0.0/16), loopback, and multicast are dropped.
set -eu

# br_netfilter is required so bridge traffic on br-cijobs passes iptables.
modprobe br_netfilter
sysctl -w net.bridge.bridge-nf-call-iptables=1 >/dev/null
sysctl -w net.bridge.bridge-nf-call-ip6tables=1 >/dev/null

if [ "$(sysctl -n net.bridge.bridge-nf-call-iptables)" != "1" ]; then
  echo "ci-pool-firewall: net.bridge.bridge-nf-call-iptables must be 1" >&2
  exit 1
fi
if [ "$(sysctl -n net.bridge.bridge-nf-call-ip6tables)" != "1" ]; then
  echo "ci-pool-firewall: net.bridge.bridge-nf-call-ip6tables must be 1" >&2
  exit 1
fi

# LAN build cache relay pinhole (ADR 0003 section 7): job containers on
# br-cijobs may reach runnerpool-vmgw on the bridge gateway, TCP VMGW_PORT only.
# Exact interface, address, protocol and port; every other gateway port and
# all RFC1918 / east-west destinations stay dropped.
VMGW_IF="br-cijobs"
VMGW_ADDR="172.30.0.1/32"
VMGW_PORT="47998"

# Ephemeral per-lease multi-forge LocalFetchShim relay pinhole: job containers
# on br-cijobs (SHIM_SUBNET) may reach the in-VM TCP relay on the bridge gateway
# (VMGW_ADDR), TCP SHIM_PORTS only (disjoint from VMGW_PORT and all host services).
SHIM_SUBNET="172.30.0.0/24"
SHIM_PORTS="47900:47963"

# Egress lock (ADR 0003 section 8, SM-3, a one-way door). A locked job
# container may resolve names only through the runnerpool-vmgw DNS stub on
# the bridge gateway, UDP and TCP VMGW_DNS_PORT. Public-DNS RETURN rules are
# scoped to sources outside LOCKED_SET, so a locked container can never
# bypass the stub with dig @1.1.1.1. The node adds a container IP to
# LOCKED_SET and writes DROP / RETURN rules only to EGRESS_LOCK_CHAIN, which
# CI-EGRESS jumps to after every base DROP, so a lock can only narrow.
VMGW_DNS_PORT="53"
LOCKED_SET="rp_locked_srcs"
EGRESS_LOCK_CHAIN="RP-EGRESS-LOCK"

BLOCKED="0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12 192.0.0.0/24 192.168.0.0/16 198.18.0.0/15 224.0.0.0/4 240.0.0.0/4"

# Ensure rule sits at position 1 of chain in table with no duplicate copies
# and zero open window (duplicates below rule 1 are removed by descending line number).
first() { # table chain rule...
  table=$1 chain=$2
  shift 2
  if [ "$(iptables -w -t "$table" -S "$chain" 1 2>/dev/null)" != "-A $chain $*" ]; then
    iptables -w -t "$table" -I "$chain" 1 "$@"
  fi
  dups=$(iptables -w -t "$table" -S "$chain" 2>/dev/null | awk -v pat="-A $chain $*" 'NR > 2 && $0 == pat { print NR - 1 }' | sort -rn)
  for num in $dups; do
    iptables -w -t "$table" -D "$chain" "$num"
  done
}

first6() { # table chain rule...
  table=$1 chain=$2
  shift 2
  if [ "$(ip6tables -w -t "$table" -S "$chain" 1 2>/dev/null)" != "-A $chain $*" ]; then
    ip6tables -w -t "$table" -I "$chain" 1 "$@"
  fi
  dups=$(ip6tables -w -t "$table" -S "$chain" 2>/dev/null | awk -v pat="-A $chain $*" 'NR > 2 && $0 == pat { print NR - 1 }' | sort -rn)
  for num in $dups; do
    ip6tables -w -t "$table" -D "$chain" "$num"
  done
}

# The lock membership set and chain exist before any rule names them, and a
# re-run never flushes them: they hold live per-lease state owned by the node.
# Without ipset no container can be locked, so public DNS stays unscoped.
LOCK_SCOPE=0
if command -v ipset >/dev/null 2>&1; then
  ipset create "$LOCKED_SET" hash:ip family inet -exist
  LOCK_SCOPE=1
fi
iptables -w -N "$EGRESS_LOCK_CHAIN" 2>/dev/null || true

# Public DNS (1.1.1.1, 8.8.8.8) RETURN for sources outside LOCKED_SET only.
public_dns() { # table chain
  for dns in 1.1.1.1 8.8.8.8; do
    for proto in udp tcp; do
      if [ "$LOCK_SCOPE" = "1" ]; then
        iptables -w -t "$1" -A "$2" -m set ! --match-set "$LOCKED_SET" src -d "$dns" -p "$proto" --dport 53 -j RETURN
      else
        iptables -w -t "$1" -A "$2" -d "$dns" -p "$proto" --dport 53 -j RETURN
      fi
    done
  done
}

# Helper to populate a CI-EGRESS-shaped chain in table.
populate_egress() { # table chain
  t=$1 c=$2
  iptables -w -t "$t" -N "$c" 2>/dev/null || true
  iptables -w -t "$t" -F "$c"
  if [ "$t" = "filter" ]; then
    iptables -w -t "$t" -A "$c" -m conntrack --ctstate ESTABLISHED,RELATED -j RETURN
  fi
  public_dns "$t" "$c"
  for net in $BLOCKED; do
    iptables -w -t "$t" -A "$c" -d "$net" -j DROP
  done
  if [ "$t" = "filter" ]; then
    # Narrow-only per-lease lock, evaluated after every base DROP.
    iptables -w -t "$t" -A "$c" -j "$EGRESS_LOCK_CHAIN"
  fi
  iptables -w -t "$t" -A "$c" -j RETURN
}

populate_src() { # table chain egress_chain
  t=$1 c=$2 eg=$3
  iptables -w -t "$t" -N "$c" 2>/dev/null || true
  iptables -w -t "$t" -F "$c"
  iptables -w -t "$t" -A "$c" -i eth0 -j RETURN
  iptables -w -t "$t" -A "$c" -i lo -j RETURN
  if [ "$t" = "raw" ]; then
    # Cache relay pinhole: let exactly this packet skip CI-EGRESS (which
    # drops 172.16.0.0/12) so it can reach the CI-IN pinhole below.
    iptables -w -t "$t" -A "$c" -i "$VMGW_IF" -d "$VMGW_ADDR" -p tcp --dport "$VMGW_PORT" -j RETURN
    # Per-lease shim relay pinhole: narrow fixed TCP port band from br-cijobs subnet to bridge gateway.
    iptables -w -t "$t" -A "$c" -i "$VMGW_IF" -s "$SHIM_SUBNET" -d "$VMGW_ADDR" -p tcp --dport "$SHIM_PORTS" -j RETURN
    # DNS stub pinhole: same exact-gateway rule for UDP and TCP port 53.
    iptables -w -t "$t" -A "$c" -i "$VMGW_IF" -d "$VMGW_ADDR" -p udp --dport "$VMGW_DNS_PORT" -j RETURN
    iptables -w -t "$t" -A "$c" -i "$VMGW_IF" -d "$VMGW_ADDR" -p tcp --dport "$VMGW_DNS_PORT" -j RETURN
  fi
  iptables -w -t "$t" -A "$c" -j "$eg"
}

populate_vm_out() { # chain egress_chain
  c=$1 eg=$2
  iptables -w -N "$c" 2>/dev/null || true
  iptables -w -F "$c"
  iptables -w -A "$c" -m conntrack --ctstate ESTABLISHED,RELATED -j RETURN
  iptables -w -A "$c" -o lo -j RETURN
  iptables -w -A "$c" -p udp --dport 67 -j RETURN
  iptables -w -A "$c" -d 1.1.1.1 -p udp --dport 53 -j RETURN
  iptables -w -A "$c" -d 1.1.1.1 -p tcp --dport 53 -j RETURN
  iptables -w -A "$c" -d 8.8.8.8 -p udp --dport 53 -j RETURN
  iptables -w -A "$c" -d 8.8.8.8 -p tcp --dport 53 -j RETURN
  iptables -w -A "$c" -j "$eg"
}

# Swap through temporary holding chains in raw and filter so neither container
# nor VM host-netns egress has any open window while CI-EGRESS / CI-SRC /
# CI-VM-OUT are flushed and rebuilt on re-run.
iptables -w -N DOCKER-USER 2>/dev/null || true

# 1. Stage temporary chains in raw and filter and hook them at position 1.
populate_egress raw CI-EGRESS-TMP
populate_src raw CI-SRC-TMP CI-EGRESS-TMP
first raw PREROUTING -j CI-SRC-TMP

populate_egress filter CI-EGRESS-TMP
populate_src filter CI-SRC-TMP CI-EGRESS-TMP
populate_vm_out CI-VM-OUT-TMP CI-EGRESS-TMP
first filter DOCKER-USER -j CI-SRC-TMP
first filter FORWARD -j DOCKER-USER
first filter OUTPUT -j CI-VM-OUT-TMP

# 2. Rebuild canonical chains while temporary chains enforce every packet.
populate_egress raw CI-EGRESS
populate_src raw CI-SRC CI-EGRESS
first raw PREROUTING -j CI-SRC

populate_egress filter CI-EGRESS
populate_src filter CI-SRC CI-EGRESS
populate_vm_out CI-VM-OUT CI-EGRESS
first filter DOCKER-USER -j CI-SRC
first filter FORWARD -j DOCKER-USER
first filter OUTPUT -j CI-VM-OUT

# 3. Detach and remove temporary holding chains.
while iptables -w -t raw -D PREROUTING -j CI-SRC-TMP 2>/dev/null; do :; done
iptables -w -t raw -F CI-SRC-TMP 2>/dev/null || true
iptables -w -t raw -X CI-SRC-TMP 2>/dev/null || true
iptables -w -t raw -F CI-EGRESS-TMP 2>/dev/null || true
iptables -w -t raw -X CI-EGRESS-TMP 2>/dev/null || true

while iptables -w -D DOCKER-USER -j CI-SRC-TMP 2>/dev/null; do :; done
while iptables -w -D OUTPUT -j CI-VM-OUT-TMP 2>/dev/null; do :; done
iptables -w -F CI-VM-OUT-TMP 2>/dev/null || true
iptables -w -X CI-VM-OUT-TMP 2>/dev/null || true
iptables -w -F CI-SRC-TMP 2>/dev/null || true
iptables -w -X CI-SRC-TMP 2>/dev/null || true
iptables -w -F CI-EGRESS-TMP 2>/dev/null || true
iptables -w -X CI-EGRESS-TMP 2>/dev/null || true

# Block container-to-VM host services (sshd, dockerd) via holding-chain swap.
iptables -w -N CI-IN-TMP 2>/dev/null || true
iptables -w -F CI-IN-TMP
iptables -w -A CI-IN-TMP -i eth0 -j RETURN
iptables -w -A CI-IN-TMP -i lo -j RETURN
iptables -w -A CI-IN-TMP -i "$VMGW_IF" -d "$VMGW_ADDR" -p tcp --dport "$VMGW_PORT" -j RETURN
iptables -w -A CI-IN-TMP -i "$VMGW_IF" -s "$SHIM_SUBNET" -d "$VMGW_ADDR" -p tcp --dport "$SHIM_PORTS" -j RETURN
iptables -w -A CI-IN-TMP -i "$VMGW_IF" -d "$VMGW_ADDR" -p udp --dport "$VMGW_DNS_PORT" -j RETURN
iptables -w -A CI-IN-TMP -i "$VMGW_IF" -d "$VMGW_ADDR" -p tcp --dport "$VMGW_DNS_PORT" -j RETURN
iptables -w -A CI-IN-TMP -j DROP
first filter INPUT -j CI-IN-TMP

iptables -w -N CI-IN 2>/dev/null || true
iptables -w -F CI-IN
iptables -w -A CI-IN -i eth0 -j RETURN
iptables -w -A CI-IN -i lo -j RETURN
iptables -w -A CI-IN -i "$VMGW_IF" -d "$VMGW_ADDR" -p tcp --dport "$VMGW_PORT" -j RETURN
iptables -w -A CI-IN -i "$VMGW_IF" -s "$SHIM_SUBNET" -d "$VMGW_ADDR" -p tcp --dport "$SHIM_PORTS" -j RETURN
iptables -w -A CI-IN -i "$VMGW_IF" -d "$VMGW_ADDR" -p udp --dport "$VMGW_DNS_PORT" -j RETURN
iptables -w -A CI-IN -i "$VMGW_IF" -d "$VMGW_ADDR" -p tcp --dport "$VMGW_DNS_PORT" -j RETURN
iptables -w -A CI-IN -j DROP
first filter INPUT -j CI-IN
while iptables -w -D INPUT -j CI-IN-TMP 2>/dev/null; do :; done
iptables -w -F CI-IN-TMP 2>/dev/null || true
iptables -w -X CI-IN-TMP 2>/dev/null || true

# IPv6 parity: drop all container and non-loopback VM IPv6 egress via holding-chain swap.
ip6tables -w -t raw -N CI-SRC-TMP 2>/dev/null || true
ip6tables -w -t raw -F CI-SRC-TMP
ip6tables -w -t raw -A CI-SRC-TMP -i eth0 -j RETURN
ip6tables -w -t raw -A CI-SRC-TMP -i lo -j RETURN
ip6tables -w -t raw -A CI-SRC-TMP -j DROP
first6 raw PREROUTING -j CI-SRC-TMP

ip6tables -w -t raw -N CI-SRC 2>/dev/null || true
ip6tables -w -t raw -F CI-SRC
ip6tables -w -t raw -A CI-SRC -i eth0 -j RETURN
ip6tables -w -t raw -A CI-SRC -i lo -j RETURN
ip6tables -w -t raw -A CI-SRC -j DROP
first6 raw PREROUTING -j CI-SRC
while ip6tables -w -t raw -D PREROUTING -j CI-SRC-TMP 2>/dev/null; do :; done
ip6tables -w -t raw -F CI-SRC-TMP 2>/dev/null || true
ip6tables -w -t raw -X CI-SRC-TMP 2>/dev/null || true
first6 filter FORWARD -j DROP
first6 filter OUTPUT ! -o lo -j DROP

mkdir -p /run/ci-pool
date -u +%FT%TZ > /run/ci-pool/firewall-applied
