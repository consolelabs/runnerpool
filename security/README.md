# Security Trust Kit

Everything a security reviewer needs to check Runnerpool without taking our word for it. Nothing here needs an account, and nothing phones home.

| Question | Where to look |
|---|---|
| What does it connect to? | [SECURITY-TRANSPARENCY.md](../SECURITY-TRANSPARENCY.md), section "What the binaries talk to" |
| What do the host firewall rules look like? | `pf/` (macOS), `firewall.sh` (inside the Linux job VM) and `nftables/` (Linux host) in this folder |
| How do I prove it makes no hidden connections? | [SECURITY-TRANSPARENCY.md](../SECURITY-TRANSPARENCY.md), section "Prove zero telemetry yourself" |
| Is my own host set up safely right now? | `runnerpool doctor --security-audit` (below) |
| How do I report a problem? | [SECURITY.md](../SECURITY.md) |

## Outbound endpoints

| Destination | Why |
|---|---|
| `api.github.com` | Poll queued jobs and mint single-use runner configs |
| Your own self-hosted Git forge, if you use one | Same job, on your server |
| Your own OCI registry, only when you pull or build an image | Fetch images, each checked against a pinned digest |
| Alert endpoints you configure | Only the URLs you set; none by default |
| `releases.runnerpool.dev`, only when you run `runnerpool quickstart` | Download the Day-0 images, checked against their SHA-256 before use |

The full table, with ports and timing, is in [SECURITY-TRANSPARENCY.md](../SECURITY-TRANSPARENCY.md). There is no telemetry, no crash reporting and no background update check.

## Audit samples in this folder

These files are copies of what the release installs. They are here to read, not to run as they are.

- `pf/runnerpool-macos-net-isolation` renders the macOS host `pf` anchor that keeps job VMs off your LAN.
- `firewall.sh` is the egress firewall that runs inside each Linux job VM.
- `nftables/nftables-isolation.nft.tmpl` is the Linux host equivalent.

## Check your own host

```bash
runnerpool doctor --security-audit
runnerpool doctor --security-audit --format html --out runnerpool-audit.html
runnerpool doctor --security-audit --format json
```

The report is one page. It checks that jobs run inside a hardware VM, that the egress lock is configured, that raw job output is never stored, that image digests are verified, that no unexpected port is open and that the license check is offline. The command exits `0` only when no check fails, so you can run it in a script or a review. `--out` writes the file with mode `0600`. Nothing leaves the machine.

## Check a download

Every release lists `SHA256SUMS.txt`. The installer checks it for you and stops with nothing installed if a file does not match:

```bash
curl -fsSL https://raw.githubusercontent.com/consolelabs/runnerpool/main/deploy/install/install.sh -o runnerpool-install.sh
sh runnerpool-install.sh --dry-run
sh runnerpool-install.sh
```

To check by hand, see "Verifying Release Artifacts" in [SECURITY.md](../SECURITY.md).
