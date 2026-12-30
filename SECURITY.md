# Security

Runnerpool is designed to run untrusted or high-churn CI builds on your own hardware without putting your host machine or local network at risk.

## Reporting a Vulnerability

Please **do not** report security vulnerabilities through public GitHub Issues.

Instead, report vulnerabilities privately through [GitHub Private Vulnerability Reporting](https://github.com/consolelabs/runnerpool/security/advisories/new).

Include as much of the following as you can:

- Runnerpool version (`runnerpool version`) and host OS / distro.
- Steps to reproduce or a proof-of-concept description.
- Impact assessment (for example host escape, firewall bypass, or credential exposure).

### Response Targets

- **Acknowledgement:** within 48 hours.
- **Triage and remediation plan:** within 7 days.
- **Coordinated disclosure:** once a fix is shipped in a tagged release, we publish a security advisory and credit reporters who wish to be named.

## Isolation Model Summary

Runnerpool enforces defense in depth across every CI job:

- **A fresh start on a Mac:** A macOS job gets a fresh VM. A Linux job gets a fresh container; up to 4 Linux jobs of one trust level share the VM around it by default. The VM of a macOS job and the container of a Linux job are destroyed when the job ends.
- **Linux machines:** Each job starts a new VM process, but has no private disk yet: files that one job leaves can be there for the next. Use such a machine only for repositories that trust each other.
- **Windows machines:** All jobs run in one Linux system (WSL2). Runnerpool asks Windows to stop it after a job, but its files stay, so files that one job leaves can be there for the next. Use such a machine only for repositories that trust each other. Runnerpool does not run jobs in Hyper-V VMs on Windows machines yet.
- **Single-use runners:** A runner is never reused across jobs.
- **Host egress firewall:** Host-side firewall rules block VM-to-LAN and VM-to-VM lateral traffic while allowing only required outbound internet and GitHub endpoints.
- **Single-use runner tokens:** Each job receives a freshly minted one-time GitHub Actions JIT runner registration token scoped strictly to that job, delivered over private stdin or mode-0600 files (never via process command-line arguments).
- **Private credentials on disk:** Config and credential files are validated for strict `0600` permissions and non-symlink paths, with native OS secret-store support where available.
- **Offline verification, zero telemetry:** Runnerpool makes no background analytics or phone-home requests.

## Outbound Endpoint Allowlist

Runnerpool binaries connect only to the destinations below. There is no telemetry, analytics, crash reporting, or background update check, and the license check is an offline Ed25519 signature verification that works with the network unplugged.

| Who connects | Destination | Port | When | Why |
|---|---|---|---|---|
| `runnerpool` or `runnerpool-hub` | `api.github.com` | 443 | While running | Poll queued jobs, mint single-use runner configs, App token exchange |
| `runnerpool init` | `github.com`, `api.github.com` | 443 | Once, during setup | GitHub App manifest flow; the callback lands on `127.0.0.1` |
| Worker node | Your own Hub address | Your Hub port | While running | Outbound mTLS WebSocket; workers open no inbound port |
| Worker node | `api.github.com` (`/zen`) or your `github_probe_url` | 443 | Every 5 minutes | One timed GET for a latency reading; sends no data; `github_probe_interval = "off"` disables it |
| `runnerpool` or `runnerpool-hub` | Alert endpoints you configure | 443 | On alerts and heartbeats | Only URLs you set in `[[monitoring.webhooks]]`, `[[alert_sinks]]`, and heartbeat URLs; none by default |
| `runnerpool image` | Image sources you configure (OCI registry, `cloud-images.ubuntu.com`, toolchain mirrors) | 443 | Only when you pull or build an image | Fetch images and toolchains, each checked against a pinned digest |
| `runnerpool quickstart` | `releases.runnerpool.dev` | 443 | Only when you run `quickstart` | Download the Day-0 Linux micro-image and the macOS golden image; each is checked against its SHA-256 before use; no data about you or your machine is sent |
| Hub LAN build cache | `proxy.golang.org`, `registry.npmjs.org`, `index.crates.io`, `registry-1.docker.io` | 443 | Only when the LAN build cache is on and a job asks for a package the cache lacks | Relay the job's own package download |
| `runnerpool license activate <online key>`, `license deactivate`, `license status` | `api.polar.sh` and `runnerpool.dev` (`/api/license/lease`) | 443 | Only when a Polar organization id is configured and you run one of these commands | Claim, check or release one machine seat for an online key and fetch a short-lived signed lease; sends the key, a salted hash of the hardware ID and your label. Offline `rpl_1` keys never use the network |
| Desktop app, Upgrade Plan button | `runnerpool.dev` (`/pricing`) | 443 | Only when you click it on a machine over its licensed host count | Opens the plan page in your browser; the app sends nothing itself |
| `runnerpool update` | `api.github.com`, `github.com`, and the release download host | 443 | Only when you run `update` | Read the latest release and download the archive and checksums |
| `runnerpool node bootstrap` | The SSH target you name, then `raw.githubusercontent.com` and `github.com` from that target | 22, then 443 | Only when you run it | Install and join a fresh host; `--dry-run` connects to nothing |
| `runnerpool hub invite --format` output | Installer and release hosts, plus `tailscale.com` with `--overlay tailscale` | 443 | When the printed template runs on the new host | The template is printed only; the hub dials nothing itself |
| Job VMs (your CI jobs) | The public internet | Any | While a job runs | Your workflow steps; private ranges are blocked by the shipped VM isolation rules |

Not on the list: any analytics, crash-report or vendor address. The one Runnerpool-run host is `releases.runnerpool.dev`, used only by `runnerpool quickstart`. The website appears only as a printed link in `runnerpool license buy`, which opens your browser only with `--open`. `runnerpool support-bundle` writes a local zip and uploads nothing.

To verify this yourself on an installed host, run:

```bash
strings "$(command -v runnerpool)" | grep -Eo 'https?://[A-Za-z0-9.-]+' | sort -u
```

Every host printed is explained by the table above or by the full reference, and three more strings are context, not destinations: `1.1.1.1` is the VM isolation probe target, dialed from inside a job VM to prove the internet works while the LAN is blocked; `www.apple.com` is the plist DTD line in the macOS service templates, XML schema text that is never dialed; `tailscale.com` appears only in `hub invite --format` output when you opt into the Tailscale overlay. The full transparency reference, including per-OS firewall samples and step-by-step network captures, is published at `https://runnerpool.dev/security-transparency.md`.

## Verifying Release Artifacts

Every release publishes a `SHA256SUMS.txt` file alongside the platform archives. Always verify the digest before installing.

### macOS

```bash
shasum -a 256 -c SHA256SUMS.txt --ignore-missing
```

For signed and notarized macOS releases, you can also verify the code signature on the extracted binaries:

```bash
codesign --verify --deep --strict --verbose=2 ./runnerpool ./runnerpool-hub
```

### Linux

```bash
sha256sum -c SHA256SUMS.txt --ignore-missing
```

### Windows (PowerShell)

```powershell
Get-FileHash .\runnerpool_<version>_windows_amd64.zip -Algorithm SHA256
```

Compare the output hash against the matching line in `SHA256SUMS.txt`.
