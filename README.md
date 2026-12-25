<div align="center">

# Runnerpool

Run your GitHub Actions jobs on the Macs and Linux machines you already own, inside virtual machines.

[![Release](https://img.shields.io/github/v/release/consolelabs/runnerpool?label=release)](https://github.com/consolelabs/runnerpool/releases/latest)
[![Hosts](https://img.shields.io/badge/hosts-Apple%20silicon%20%7C%20Linux-000000)](#where-it-runs)

[Website](https://runnerpool.dev) · [Docs](https://runnerpool.dev/docs) · [Pricing](https://runnerpool.dev/pricing) · [Changelog](https://runnerpool.dev/changelog)

<img src="screenshots/nodes-live-dark.png" alt="The Runnerpool app with two Macs online, three jobs running, and one warning about a machine" width="900">

<sub>The fleet window, reading a local Hub with demo data.</sub>

</div>

This repo holds the releases, the installers, the security pages and the issue tracker of Runnerpool. The source code is not here.

## Why Runnerpool

- **No minutes to pay for.** Jobs run on your hardware, on as many machines as your plan allows.
- **A clean start on a Mac.** Each macOS job gets a fresh virtual machine, and each Linux job a fresh container inside a VM. The files of one job are gone before the next.
- **A wall around your network.** Firewall rules let a job reach the internet and keep it away from your local network. On a Mac, `sudo runnerpool shield enable` adds them to the host; pools for an organization or for public pull requests need it.
- **Small to run.** One command on one machine. No Kubernetes, and no server of ours in between.
- **No telemetry.** Every address it can contact is in [a list you can check yourself](SECURITY-TRANSPARENCY.md).

## Get it

**Mac app** (Apple silicon, signed and notarized): download the `.dmg` from the [latest release](https://github.com/consolelabs/runnerpool/releases/latest), or:

```sh
brew install --cask consolelabs/tap/runnerpool
```

**Command line** (Apple silicon or Linux). The installer checks the SHA-256 of what it downloads and never uses `sudo`:

```sh
curl -fsSL https://raw.githubusercontent.com/consolelabs/runnerpool/main/deploy/install/install.sh -o install-runnerpool.sh
sh install-runnerpool.sh --dry-run     # shows what it would do
sh install-runnerpool.sh
```

Homebrew and manual installs: [docs/install.md](docs/install.md).

## Run your first job

```sh
runnerpool init       # finds your hardware and creates your GitHub App; you approve it in the browser
runnerpool doctor     # checks the machine, changes nothing
runnerpool up         # starts the pool
runnerpool tui        # shows machines and jobs live
```

Then point a workflow at your machine. Only the `runs-on` line changes, and `runnerpool migrate` shows the edit before it writes anything. On a single Mac the labels are:

```yaml
runs-on: [self-hosted, linux-pool, pr-shared]   # Linux job
runs-on: [self-hosted, macos-build]             # macOS job
```

**Or let a coding agent do it.** Give Claude Code, Codex or another terminal agent this line. It stops once, for you to approve the GitHub App:

```text
Read https://runnerpool.dev/setup.md and set up Runnerpool on this machine for my repos
```

## What it does

| You want to | Runnerpool |
|---|---|
| Use several machines as one | A Hub gives each job to a free machine: `runnerpool hub init`, `hub invite`, then `join` on each one |
| Know why a job failed | Names the failure, and can hold the VM so you open a shell in it: `runnerpool job shell` |
| Keep working on a shared Mac | Holds new jobs when memory, load or heat is high, and can give way while you work |
| Build faster | Keeps a build cache on your own network. Pull requests cannot overwrite the main branch's copy |
| Control where jobs connect | Learns the addresses each repo uses, then locks the list: `runnerpool egress` |
| Let an agent look after it | An MCP server, and [skills](skills) for setup, daily work and problems |

## How it works

```
 GitHub ◄── asks for ──  Runnerpool  ── starts ──►  a VM or container
            queued jobs  on your Mac                runs one job with a
                         or Linux host              single-use runner key
                              ▲                     then is removed
                              │ encrypted, machines dial out
                       your other machines (with a Hub)
```

No runner stays registered on GitHub between jobs, and worker machines open no inbound port.

## Where it runs

| Host | Jobs | Between jobs |
|---|---|---|
| Mac with Apple silicon | Linux and macOS. macOS jobs need 24 GB of memory, or 32 GB for two at a time, the most Apple allows on one Mac | Fresh VM or container |
| Linux, `amd64` or `arm64` | Linux | New VM process, but **not yet a clean disk** |
| Windows | Not available: no Windows build is published yet | |

Intel Macs are not supported.

## Plans

| Plan | For |
|---|---|
| **Free** | Personal repositories on up to 2 machines. No account, nothing to activate |
| **Pro** | Up to 5 machines and 1 GitHub organization |
| **Team** | Up to 10 machines and unlimited organizations |
| **Enterprise** | More machines, by agreement |

Pro and Team are [one-time purchases](https://runnerpool.dev/pricing). An offline license key works with no network. An online key contacts the license service only when you run a `runnerpool license` command.

## Help and security

- Bugs, questions and ideas: [open an issue](https://github.com/consolelabs/runnerpool/issues/new/choose).
- Report a vulnerability in private: [SECURITY.md](SECURITY.md).
- For the person who has to approve it: [GitHub permissions, every outbound address and firewall samples](SECURITY-TRANSPARENCY.md).
- Will it pay off for you? [Calculator](https://runnerpool.dev/calculator).

Runnerpool is commercial software under its [license agreement](https://runnerpool.dev/eula). Made by [Console Labs](https://console.so).
