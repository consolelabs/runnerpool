# Security Transparency (Trust Kit)

This page is for the person who has to approve Runnerpool on a company network. It lists every permission the GitHub App asks for, every host the binaries talk to, sample firewall rules that allow only those hosts, and a step-by-step way to prove for yourself that `runnerpool` and `runnerpool-hub` never phone home.

Short version:

- No telemetry, no analytics, no crash reporting, no update check in the background.
- The license check is an offline signature check. It works with the network unplugged.
- The binaries talk to GitHub, to your own Hub, and to alert endpoints you configure. Nothing else, except image downloads that you start by hand.

## 1. GitHub App permissions

`runnerpool init` creates a GitHub App from a manifest with the smallest permission set for the pool type you pick. Setup refuses any wider permission, and at run time every App installation and every token it mints is checked again; a widened permission stops the pool. The exact sets come from the code that builds the manifest.

| Pool type | Permission | Access | Why it is needed |
|---|---|---|---|
| Organization pool | Self-hosted runners (organization) | Read and write | Create a single-use (JIT) runner config for each job, and remove runners left behind by a crashed VM. |
| Organization pool | Actions | Read | See which jobs are queued and which labels they ask for. |
| Organization pool | Metadata | Read | Required by GitHub for every App; lists the repositories the App is installed on. |
| Deploy pool | Self-hosted runners (organization) | Read and write | Same as above. |
| Deploy pool | Actions | Read (write only with `allow_cancel_run`) | Read queued jobs. Write is opt-in and only lets the pool cancel a run it owns. |
| Deploy pool | Contents | Read | Read-only repository access for deploy pools. Setup refuses write. |
| Deploy pool | Metadata | Read | Required by GitHub for every App. |
| Personal repository pool | Administration (repository) | Read and write | GitHub puts repository-level self-hosted runners under this permission; it is used only to register and remove runners. |
| Personal repository pool | Actions | Read | See queued jobs. |
| Personal repository pool | Metadata | Read | Required by GitHub for every App. |

Never requested: contents write, pull requests, issues, secrets, workflows, organization administration, members, or any user-level permission.

The App private key stays on your machine (macOS Keychain, a `0600` PEM file, or your own 1Password Connect server). It never leaves the host and is never written to logs.

## 2. What the binaries talk to

| Who connects | Destination | Port | When | Why |
|---|---|---|---|---|
| `runnerpool` (single machine) or `runnerpool-hub` (fleet) | `api.github.com` | 443 | While running | Poll queued jobs (ETag cached), create JIT runner configs, App token exchange. |
| `runnerpool init` | `github.com`, `api.github.com` | 443 | Once, during setup | GitHub App manifest flow (browser opens `github.com`; the callback lands on `127.0.0.1`). |
| Worker machine (`runnerpool` node agent) | Your Hub address | Your Hub port (example 8443) | While running | Outbound mTLS WebSocket. Worker machines open no inbound port. |
| Worker machine (`runnerpool` node agent) | `api.github.com` (`/zen`), or `[node].github_probe_url` | 443 | Every 5 minutes while running | One timed GET for the GitHub API latency reading in node telemetry. Sends no data. `[node].github_probe_interval = "off"` turns it off. |
| `runnerpool` or `runnerpool-hub` | Alert endpoints you configure (Slack, Discord, Switchboard, Watchkeeper, any webhook) | 443 | On alerts and heartbeats | Only the URLs in `[[monitoring.webhooks]]`, `[[alert_sinks]]` and the heartbeat URLs. `runnerpool-hub` pings a Watchkeeper heartbeat URL every 5 minutes when one is set. None by default. |
| Your Prometheus server | `runnerpool-hub` `/metrics` | The hub port, or a loopback port set in `[metrics] bind` | When you scrape | Inbound. Off unless `[metrics] enabled = true`. Shows node names and capacity, no org or repo names. Set `bearer_token` when it shares the hub port. |
| `runnerpool image` (pull, build), `limactl`, `tart`, `lume` | Image sources you configure (an OCI registry, `cloud-images.ubuntu.com`, toolchain mirrors such as `nodejs.org`, `go.dev`, `registry.npmjs.org`, `static.rust-lang.org`) | 443 | Only when you pull or build a golden image | Fetch images and toolchains. Every file is checked against a pinned SHA-256 or SRI digest. |
| `runnerpool quickstart` | `releases.runnerpool.dev` | 443 | Only when you run `quickstart` | Download the Day-0 Linux micro-image and, in the background, the macOS golden image. The file is checked against its SHA-256 (and its Ed25519 signature when one is published) before it is activated. Plain file downloads: no account, no cookies, no data sent about you or your machine. |
| Hub LAN build cache (`runnerpool-hub`, `runnerpool-vmgw`) | `proxy.golang.org`, `registry.npmjs.org`, `index.crates.io`, `registry-1.docker.io` | 443 | Only when the LAN build cache is on and a job VM asks for a package the cache does not hold | Relay the job's own package download and keep a copy on your LAN. |
| `runnerpool license activate <online key>`, `license deactivate`, `license status` | `api.polar.sh` (the Polar license-keys API) and `runnerpool.dev` (`/api/license/lease`) | 443 | Only when a Polar organization id is configured and you run one of these commands (status also revalidates when a receipt exists) | Claim, check or release one machine seat for an online Pro or Team key, and fetch a short-lived signed lease for it. Sends the key, the machine fingerprint (a salted hash of the hardware ID, never the ID itself) and the label you chose. Offline `rpl_1` keys never use the network, and with no organization id configured nothing is sent at all. Override the hosts with `RUNNERPOOL_POLAR_API_URL` and `RUNNERPOOL_LEASE_URL` (https, or loopback http). |
| Desktop app, Upgrade Plan button | `runnerpool.dev` (`/pricing`) | 443 | Only when you click the button on a machine that is over its licensed host count | Opens the plan page in your browser with the tier and `source=app`. The app sends nothing itself. |
| `runnerpool update` | `api.github.com`, `github.com` and the release download host it redirects to | 443 | Only when you run `update` | Read the latest release, download the archive and the SHA-256 sums. Never runs on its own. |
| `runnerpool node bootstrap` | The SSH target you name; the target then fetches the installer from `raw.githubusercontent.com` and the release from `github.com` (or your `--release-base`) | 22 (or `--port`), then 443 from the target | Only when you run it | Install and join a fresh VPS. `--dry-run` connects to nothing. |
| Hosts that run a `hub invite --format` template | The same installer and release hosts, plus `tailscale.com` with `--overlay tailscale` | 443 | When the template runs on the new host | Install the binary and, if asked, the overlay. The template is printed only; the hub runs nothing. |
| `runnerpool-hub` (free-tier offload, opt-in) | `api.cloudflare.com` | 443 | Only when `[offload] enabled = true`, the repo has `cloudflare_offload_enabled = true`, and a trusted job declares `job_scope = "cloudflare_build"` with verified `wrangler.toml`/`wrangler.jsonc` | Dispatch a verified Cloudflare Workers/Pages build to the connected Cloudflare project. Off by default; never sends arbitrary CI jobs. |
| `runnerpool-hub` (free-tier offload, opt-in) | Configured GitLab host (`gitlab.com` or `[gitlab] base_url`) | 443 | Only when `[offload] enabled = true` and `forge_minutes` tier is enabled for a GitLab repo | Read namespace compute-minute usage to stay above `forge_minutes_floor_pct`. Off by default. |
| `runnerpool` or `runnerpool-hub` (incident sinks, opt-in) | `api.linear.app` (Linear GraphQL), configured Jira host (`<site>.atlassian.net`), `events.pagerduty.com` (PagerDuty Events API v2) | 443 | Only when explicitly enabled in `[sinks]` and a `culprit_found`, quarantine, or repeated failure event fires (or `runnerpool sinks test`) | Create/dedupe tracker issues or trigger/resolve incidents. All payloads pass the fail-closed redaction gate before send. Off by default. |
| `runnerpool` or `runnerpool-hub` (secret & ACL sync, opt-in) | AWS Secrets Manager (`secretsmanager.<region>.amazonaws.com` via `aws` CLI), 1Password (`op` CLI), and `api.tailscale.com` (Tailscale ACL API) | 443 | Only when `[secretsync]` is configured or `runnerpool secretsync resolve|diff` is run | Resolve `op://` / `arn:aws:secretsmanager:` references read-only in memory (never written to SQLite), or diff/apply Tailscale fleet ACLs (`--apply` requires an explicit write-scoped API key env var). Off by default. |
| Job VMs (your CI jobs, not the Runnerpool binaries) | The public internet | Any | While a job runs | Your workflow steps. Private ranges (LAN, loopback, overlay, link-local, metadata) are blocked by the shipped VM isolation rules. The isolation probe inside a VM dials `1.1.1.1:443` to prove internet works while the LAN is blocked. |

Not on the list: any analytics, crash-report or vendor address. The one Runnerpool-run host is `releases.runnerpool.dev`, used only by `runnerpool quickstart`. The website `runnerpool.dev` appears only in `runnerpool license buy`, which prints a link with the tier and the word `cli` or `tui`, and opens no connection (it starts your browser only with `--open`). `runnerpool support-bundle` writes a local zip and uploads nothing.

## 3. Sample host firewall rules (operator samples)

These samples lock the Runnerpool binaries to the hosts above. They are samples for your own audit: `runnerpool install` does not apply them. The rules Runnerpool installs (`pf` anchors on macOS, `table inet runnerpool_isolation` on Linux, Hyper-V port ACLs on Windows) restrict the job VMs, which is a different job.

They match sockets that processes owned by the Runnerpool user open. How job VM traffic leaves the host differs per OS, and it decides whether a sample can block:

| Host | How job VM traffic leaves | Safe sample mode |
|---|---|---|
| macOS, Linux VMs (Lima) | Lima user-mode networking: a host process owned by the same user as Runnerpool carries the job's traffic | Count and log only. A per-user block would also block your CI jobs. Use Little Snitch per-process rules (section 4) to enforce. |
| macOS, macOS VMs (Tart, Lume) | Kernel NAT, not a user socket | Count and log, same rule set as above. |
| Linux (Firecracker, KVM) | Forwarded through a bridge, never the host output chain | Enforce: the output-chain rule does not see job traffic. |
| Windows (WSL2, Hyper-V) | Hyper-V NAT on the host | Enforce on a dedicated host only, and keep the NAT allowed. |

Test your CI jobs after applying any sample.

GitHub's address ranges change. Pull the current `api` and `web` ranges from `https://api.github.com/meta` into the allowlist file and refresh it on a schedule. Addresses below use documentation ranges (`192.0.2.0/24`, `198.51.100.0/24`).

### macOS: `pf`

Run the daemon as a dedicated user (here `_runnerpool`) so `pf` can match its sockets. The last rule passes and logs instead of blocking, because Lima's job traffic comes from a process owned by that same user. Anything it logs is traffic outside the allowlist, from Runnerpool or from a job; read `pflog0` to tell which (section 4, step 3).

```text
# /etc/pf.anchors/runnerpool-egress  (operator sample)
table <rp_github> persist file "/etc/pf.anchors/runnerpool-github.txt"
table <rp_hub>    persist { 192.0.2.10 }
table <rp_alerts> persist { 198.51.100.20 }

pass  out quick proto { udp tcp } from any to any port 53 user _runnerpool keep state
pass  out quick proto tcp from any to <rp_github> port 443  user _runnerpool keep state
pass  out quick proto tcp from any to <rp_hub>    port 8443 user _runnerpool keep state
pass  out quick proto tcp from any to <rp_alerts> port 443  user _runnerpool keep state
pass  out log quick proto { udp tcp } from any to any      user _runnerpool keep state   # audit: logged, not blocked
```

```bash
# load the anchor (add 'anchor "runnerpool-egress"' and 'load anchor "runnerpool-egress" from "/etc/pf.anchors/runnerpool-egress"' to /etc/pf.conf first)
sudo pfctl -f /etc/pf.conf
sudo pfctl -a runnerpool-egress -sr
```

### Linux and Omarchy: `nftables`

A separate table, so `ufw` and your own rules are untouched. Nothing here flushes the ruleset.

```text
#!/usr/sbin/nft -f
# /etc/nftables.d/runnerpool-egress.nft  (operator sample)
table inet runnerpool_egress {}
flush table inet runnerpool_egress

table inet runnerpool_egress {
    set github { type ipv4_addr; flags interval; elements = { 192.0.2.0/28 } }   # replace from api.github.com/meta
    set hub    { type ipv4_addr; elements = { 192.0.2.10 } }
    set alerts { type ipv4_addr; elements = { 198.51.100.20 } }

    chain out {
        type filter hook output priority filter; policy accept;
        meta skuid != "runnerpool" return
        ct state established,related accept
        meta l4proto { udp, tcp } th dport 53 counter accept
        ip daddr @github tcp dport 443  counter accept
        ip daddr @hub    tcp dport 8443 counter accept
        ip daddr @alerts tcp dport 443  counter accept
        counter log prefix "runnerpool-egress-drop " drop
    }
}
```

```bash
sudo nft -f /etc/nftables.d/runnerpool-egress.nft
sudo nft list table inet runnerpool_egress
```

### Windows: Windows Defender Firewall

Windows has no per-program "allow only these, block the rest" in one rule, because a block rule always beats an allow rule. On a dedicated CI host, set outbound to block for the profile and allow only what the host needs. Do not do this on a shared desktop.

```powershell
# operator sample, elevated PowerShell, dedicated CI host only
$rp  = "$env:LOCALAPPDATA\Programs\runnerpool\runnerpool.exe"
$hub = "$env:LOCALAPPDATA\Programs\runnerpool\runnerpool-hub.exe"
$gh  = Get-Content C:\ProgramData\runnerpool\github-ranges.txt   # from api.github.com/meta

New-NetFirewallRule -DisplayName "Runnerpool to GitHub" -Direction Outbound -Program $rp  -RemoteAddress $gh -Protocol TCP -RemotePort 443 -Action Allow
New-NetFirewallRule -DisplayName "Runnerpool Hub to GitHub" -Direction Outbound -Program $hub -RemoteAddress $gh -Protocol TCP -RemotePort 443 -Action Allow
New-NetFirewallRule -DisplayName "Runnerpool to Hub" -Direction Outbound -Program $rp -RemoteAddress 192.0.2.10 -Protocol TCP -RemotePort 8443 -Action Allow
New-NetFirewallRule -DisplayName "Runnerpool alerts" -Direction Outbound -Program $rp -RemoteAddress 198.51.100.20 -Protocol TCP -RemotePort 443 -Action Allow
# keep DNS, Windows Update and the Hyper-V NAT for job VMs allowed before you flip the default:
Set-NetFirewallProfile -Profile Domain,Private,Public -DefaultOutboundAction Block -LogBlocked True
```

### Egress lock (opt-in, `[egress]`)

A locked repo's job VM may resolve names only through the `runnerpool-vmgw` DNS stub on its gateway, and reach only the IPs the stub answered for allowlisted names. Every template keeps this narrow-only:

| Host | Public DNS for a locked VM | Lock rules |
|---|---|---|
| macOS headless (Lima) | `1.1.1.1` / `8.8.8.8` returns skip `rp_locked_srcs` members | `RP-EGRESS-LOCK`, `DROP` and `RETURN` only, after every base `DROP` |
| macOS GUI (pf) | blocked by the lease sub-anchor (`to !$gw port 53`) | `runnerpool-egress/<lease>`, `block quick` only, after the private block |
| Linux (nftables) | accept limited to `ip saddr != @locked_vms` | `egress_lock`, `drop` and `return` only, after the private drops |
| Windows (Hyper-V) | deny ACL at weight 210/211 for non-gateway port 53 | `RunnerpoolEgressLock` group, deny only; base `Runnerpool-Block-*` rules untouched |

Residual risk: a pinned IP serves any name on it (shared CDN front ends), and DNS over HTTPS to an allowed IP bypasses the stub. Closing that needs an SNI-aware proxy, which v0.5 does not ship. The stub binds an explicit gateway address, never a wildcard, and holds no node key, JIT config or firewall right.

## 4. Prove zero telemetry yourself

Do these on a machine where Runnerpool is installed and configured. Each step has a pass condition.

### Step 1: list every address the binary knows about

```bash
strings "$(command -v runnerpool)" | grep -Eo 'https?://[A-Za-z0-9.-]+' | sort -u
```

Pass: every host printed is explained below. On a current build the list is:

| String | Why it is in the binary |
|---|---|
| `api.github.com`, `github.com` | GitHub API and App setup (section 2) |
| `127.0.0.1` | Local callback for the GitHub App setup |
| `cloud-images.ubuntu.com`, `nodejs.org`, `go.dev`, `registry.npmjs.org`, `static.rust-lang.org` | Image and toolchain sources, used only when you build a golden image |
| `releases.runnerpool.dev`, `runnerpool.dev` | Default image download for `runnerpool quickstart`; the website link printed by `runnerpool license buy` (section 2) |
| `proxy.golang.org`, `index.crates.io`, `registry-1.docker.io`, `raw.githubusercontent.com` | Package registries the LAN build cache relays to; the installer host named in `node bootstrap` (section 2) |
| `hub.local` | Example address in help text; never dialed |
| `1.1.1.1` | Target of the isolation probe, dialed from inside a job VM |
| `www.apple.com` | The plist DTD line in macOS service templates; text, never dialed |
| `hub.example.internal` (in `runnerpool-hub`) | Example address in help text; never dialed |
| Strings such as `http://nosniff...` | Unrelated strings stored next to each other in the binary; not addresses |

No analytics or crash-report host appears. If a host prints that is not in this table, treat it as a bug and report it as a security issue.

### Step 2 (macOS): watch it live with Little Snitch

1. In Little Snitch, open **Network Monitor** and filter on `runnerpool`, `runnerpool-hub`, `runnerpool-linux-bin` and `runnerpool-macos-bin`.
2. Switch to **Silent Mode: Deny** for those processes so any new destination is blocked and listed.
3. Run `runnerpool up`, let jobs run for an hour, then run `runnerpool license status`, `runnerpool doctor` and `runnerpool slo`.

Pass: the only destinations are `api.github.com` (and `github.com` during `init`), your Hub, and your alert URLs. The denied list stays empty.

### Step 3 (macOS): count packets with `pfctl`

With the `pf` sample from section 3 loaded:

```bash
sudo pfctl -a runnerpool-egress -vsr          # per-rule packet and byte counters
sudo tcpdump -n -e -ttt -i pflog0              # live view of anything the block rule drops
```

Pass: pause the machine first (`runnerpool node pause <name>`) so no job runs. With only Runnerpool itself talking, the logged catch-all rule stays at `Packets: 0` and `pflog0` stays quiet. While jobs run, every packet it logs comes from a job VM.

### Step 4 (Linux, Omarchy): count packets with `nftables`

With the `nftables` sample from section 3 loaded:

```bash
sudo nft list chain inet runnerpool_egress out     # counters on every rule
sudo journalctl -k --grep runnerpool-egress-drop   # anything the drop rule logged
ss -tnp | grep runnerpool                          # open connections right now
```

Pass: the counter on the final `drop` rule stays `packets 0 bytes 0`, and `ss` shows only GitHub, Hub and alert addresses.

### Step 5 (Windows): check owned connections and the firewall log

```powershell
Get-NetTCPConnection -OwningProcess (Get-Process runnerpool, runnerpool-hub).Id |
  Select-Object RemoteAddress, RemotePort, State
Get-Content "$env:SystemRoot\System32\LogFiles\Firewall\pfirewall.log" -Tail 50
```

Pass: remote addresses are GitHub, your Hub and your alert endpoints only; no blocked line names a Runnerpool binary.

### Step 6: license check with the network off

```bash
# unplug the network or turn Wi-Fi off, then:
runnerpool license status
```

Pass: it prints the tier and expiry with exit code 0. The check reads the key file and verifies its Ed25519 signature locally.

## 5. Check your own host: `runnerpool doctor --security-audit`

One command checks the security promises on the machine in front of you and writes a one-page report you can hand to a reviewer:

```bash
runnerpool doctor --security-audit                                   # Markdown to the terminal
runnerpool doctor --security-audit --format html --out audit.html    # one self-contained page
runnerpool doctor --security-audit --format json                     # for scripts
```

| Check | What it proves | Result when it is not true |
|---|---|---|
| `vm-isolation` | Every enabled pool runs jobs inside a hardware VM, never on the bare host | FAIL |
| `egress-lock` | The per-repo egress allowlist is configured with a safe DNS bind | FAIL on an unsafe bind, WARN when the lock is off |
| `d4-redaction-gate` | The redaction gate is active and no raw job output is stored | FAIL |
| `signed-image-digests` | The active golden image digest matches a signed manifest | FAIL on a mismatch, WARN when no image is recorded yet |
| `inbound-listeners` | The runnerpool processes listen on loopback or the VM gateway only | FAIL on an unexpected bind |
| `license-offline-posture` | The license is checked offline; personal repos on up to 2 hosts need none and report no telemetry sinks | FAIL for an unreadable or unverifiable license file, WARN when an org or Hub setup has no license |
| `public-repo-fail-closed`, `cache-poisoning-guard`, `hub-rbac-posture`, `tls-ca-posture` | Public repos are blocked by default, the LAN cache is isolated per repo, Hub tokens are role scoped, and no insecure TLS switch exists | FAIL when the setting is unsafe |

The command exits `0` when no check fails and `1` when any check fails, so a script or a review can stop on it. `--out` writes the file with mode `0600`, and file paths in the report go through the same redaction as a support bundle. Nothing is sent anywhere. To see it fail on purpose, run it with a bare-metal backend: `MACOS_POOL_IMAGE_BACKEND=bare runnerpool doctor --security-audit` prints `vm-isolation` as FAIL and exits `1`.

## 6. Reporting a security problem

Auto-bisect (when `[bisect].enabled = true`) creates and deletes temporary `refs/heads/runnerpool-bisect/*` branches in customer repositories (requiring `contents: write`), and target workflows must declare `workflow_dispatch` with `bisect_job` and `bisect_sha` inputs. Compare and dispatch calls prefer the Hub's scoped GitHub App installation token (`RUNNERPOOL_RELIABILITY_APP_*`); `RUNNERPOOL_GITHUB_TOKEN` is supported only as an optional fallback when no GitHub App is configured. When `[compile_pool].enabled = true`, compile worker TLS certificates must chain to the Hub CA configured in `node.ca_path`.

See `SECURITY.md` for how to report a vulnerability privately. Please do not open a public issue for one.
