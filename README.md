# Runnerpool

Runnerpool turns hardware you already own into a pool of ephemeral GitHub Actions runners. On a Mac, each job starts in a fresh VM, or in a fresh container for Linux jobs, and it is thrown away when the job ends. A job on a Linux machine starts a new VM process, but has no private disk yet. Your existing workflows keep using standard `runs-on: [self-hosted, ...]` labels with zero workflow YAML rewrites.

This repository hosts official Runnerpool binary releases, user documentation, security references, and issue tracking. Product site and docs: [runnerpool.dev](https://runnerpool.dev).

## Why Runnerpool

- **Fresh VM or container per job on a Mac:** The files of one job are gone before the next.
- **No Kubernetes or cloud gateway:** Start on one machine with the `runnerpool` CLI, or connect multiple machines across your LAN with the single-binary `runnerpool-hub` control plane.
- **Host protection built in:** Automatic CPU, memory, and swap headroom guards keep both dedicated build servers and shared developer machines responsive.
- **Zero telemetry:** Runs locally on your infrastructure with offline license verification.

## Solo Free Tier

Running personal repositories on up to 2 hosts is free: no credit card, no account, no sign-in and no telemetry. There is nothing to activate and no nag banner.

| Use | License |
|---|---|
| Personal repositories (`[[repos]]`) on up to 2 hosts | Free |
| Up to 5 hosts + 1 GitHub Organization (`[[orgs]]`) | Pro (perpetual, verified offline) |
| Up to 10 hosts + unlimited GitHub Organizations (`[[orgs]]`) | Team (perpetual, verified offline) |
| Custom fleets (10+ hosts) + unlimited GitHub Organizations | Enterprise (verified offline) |

When a setup needs a license, Runnerpool tells you which one and the exact command (`runnerpool license status`, `runnerpool license activate <file>`). License checks are an Ed25519 signature check that works with the network unplugged. Run `runnerpool license buy` to print the purchase link.

## Screenshots

The screenshots use demo data (a made-up organization and machines). They follow your system light or dark setting.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="screenshots/fleet-overview-dark.png">
  <img alt="Fleet Overview: severity-sorted machines, issues rail and Cmd+K quick jump" src="screenshots/fleet-overview-light.png" width="900">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="screenshots/popover-usual-bar-dark.png">
  <img alt="Menu-bar popover: running jobs against their usual pace, and the local value counter" src="screenshots/popover-usual-bar-light.png" width="900">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="screenshots/jobs-why-failed-dark.png">
  <img alt="Jobs window: why a job failed, with a held VM you can open a shell in" src="screenshots/jobs-why-failed-light.png" width="900">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="screenshots/topology-live-dark.png">
  <img alt="Live topology and host diagnostics: outbound-only links and per-host checks" src="screenshots/topology-live-light.png" width="900">
</picture>

## Supported Host Operating Systems

| Host OS | Architectures | Workload VMs |
|---|---|---|
| macOS (Apple Silicon) | `arm64` | Headless Linux VMs and GUI macOS VMs |
| Linux (Ubuntu, Fedora, Arch, Omarchy, and others) | `amd64`, `arm64` | Headless Linux microVMs and GUI Linux VMs |
| Windows (Windows 11 / Windows Server) | `amd64` | Linux jobs in one shared WSL2 system |

## Quick Install

### Homebrew (macOS and Linux)

```bash
brew install consolelabs/tap/runnerpool
runnerpool version
```

### POSIX Installer (macOS and Linux)

`install.sh` downloads the release archive and `SHA256SUMS.txt`, verifies the checksum, and only then installs. It never uses sudo:

```bash
curl -fsSL https://raw.githubusercontent.com/consolelabs/runnerpool/main/deploy/install/install.sh -o /tmp/runnerpool-install.sh
sh /tmp/runnerpool-install.sh --dry-run
sh /tmp/runnerpool-install.sh
rm -f /tmp/runnerpool-install.sh
runnerpool version
```

### PowerShell Installer (Windows)

```powershell
Invoke-WebRequest -UseBasicParsing -Uri https://raw.githubusercontent.com/consolelabs/runnerpool/main/deploy/install/install.ps1 -OutFile $env:TEMP\runnerpool-install.ps1
& $env:TEMP\runnerpool-install.ps1 -DryRun
& $env:TEMP\runnerpool-install.ps1
Remove-Item $env:TEMP\runnerpool-install.ps1
runnerpool version
```

`install.ps1` verifies the SHA-256 checksum before installing into `%LOCALAPPDATA%\Runnerpool\bin` and needs no administrator rights.

### macOS App (Homebrew Cask or DMG)

```bash
brew install --cask consolelabs/tap/runnerpool-desktop
```

Or download `runnerpool_<version>_desktop_darwin_aarch64.dmg` from [GitHub Releases](https://github.com/consolelabs/runnerpool/releases), check it against `SHA256SUMS.txt`, open it and drag Runnerpool to Applications. Signed and notarized release builds open without a Gatekeeper warning; a release candidate may be unsigned and says so in its notes.

### Linux Packages (`.deb`, `.rpm`, Arch)

Each release that ships Linux packages attaches them next to the archives. Check the download against `SHA256SUMS.txt` first, then:

```bash
sudo apt install ./runnerpool_<version>_amd64.deb      # Debian, Ubuntu
sudo dnf install ./runnerpool-<version>-1.x86_64.rpm   # Fedora, RHEL
yay -S runnerpool-bin                                  # Arch Linux, Omarchy (AUR)
```

The `.deb` and `.rpm` files, and the AUR build file, install `runnerpool` and `runnerpool-hub` into `/usr/bin` and nothing else; run `runnerpool init` afterwards. Packages for `arm64` use the same names with `arm64` or `aarch64`.

### Direct Release Binary

1. Download the archive for your OS and architecture plus `SHA256SUMS.txt` from [GitHub Releases](https://github.com/consolelabs/runnerpool/releases).
2. Verify the checksum before extracting (see [SECURITY.md](SECURITY.md)):

```bash
shasum -a 256 -c SHA256SUMS.txt --ignore-missing
```

3. Extract the archive and place `runnerpool` and `runnerpool-hub` on your `PATH`:

```bash
tar -xzf runnerpool_<version>_darwin_arm64.tar.gz
./runnerpool version
```

## 1-Prompt Agent Setup

Point Claude Code, Codex, or any terminal coding agent at the machine-readable setup contract:

```text
Read https://runnerpool.dev/setup.md and set up Runnerpool on this machine for my repos
```

[https://runnerpool.dev/setup.md](https://runnerpool.dev/setup.md) is a deterministic, fail-closed runbook: preflight checks, SHA-256 verified installs, `--json` output contracts, exact exit codes, and exactly one human handoff for GitHub App approval.

## Zero Telemetry, Offline License

Runnerpool makes no analytics, crash-reporting, or phone-home requests, and runs no background update check. License verification is an offline Ed25519 signature check that works with the network unplugged. The binaries talk only to GitHub, to your own Hub, to alert endpoints you configure, and to image sources when you pull or build an image. [SECURITY.md](SECURITY.md) lists the full outbound endpoint allowlist and how to prove it yourself.

## Documentation

- **Full documentation:** [runnerpool.dev/docs](https://runnerpool.dev/docs)
- **Hardware payback and cost calculator:** [runnerpool.dev/calculator](https://runnerpool.dev/calculator)
- **Security transparency and Trust Kit:** [SECURITY-TRANSPARENCY.md](SECURITY-TRANSPARENCY.md) (every outbound connection, sample firewall rules, how to prove zero telemetry) and the [`security/`](security/) folder. Check your own host with `runnerpool doctor --security-audit`.
- **Agent skills pack:** `skills/` holds `runnerpool-setup`, `runnerpool-operator`, and `runnerpool-triage` playbooks for terminal coding agents.

## First Steps

```bash
# 1. Run the guided Day-0 setup wizard
runnerpool init

# 2. Verify host hypervisor, storage, firewall, and config preflight
runnerpool doctor

# 3. Start the local runner pool
runnerpool up

# 4. Launch the live terminal dashboard
runnerpool tui
```

To pool multiple machines across macOS, Linux, and Windows hosts, promote one host with `runnerpool hub init`, mint a single-use invite token with `runnerpool hub invite`, and join worker machines with `runnerpool join <hub-url> --token <token>`.

## Community, Support, and Feedback

- **Bug reports and feature requests:** Open a structured form in [GitHub Issues](https://github.com/consolelabs/runnerpool/issues/new/choose).
- **Questions, hardware setups, and ideas:** Open a [new issue](https://github.com/consolelabs/runnerpool/issues/new/choose) and pick the form that fits.
- **Security and isolation details:** Read [SECURITY.md](SECURITY.md) for our VM isolation summary, checksum verification commands, and private vulnerability reporting process.
