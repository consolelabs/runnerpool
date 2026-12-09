---
name: runnerpool-setup
description: 'Use for first-time Runnerpool host setup on any machine: install the CLI (Homebrew, SHA-256 verified install.sh or install.ps1), run runnerpool init with the single human GitHub App handoff or runnerpool join to a Hub, gate on runnerpool doctor, start runnerpool up or runnerpool node run, and preview runnerpool migrate --dry-run. Triggers: "set up runnerpool", "install runnerpool", "turn this machine into a runner", "join this host to the hub", "follow setup.md". NOT for day-to-day operator work (use runnerpool-operator) or incident triage (use runnerpool-triage).'
---

# runnerpool-setup

Agent-first setup for the `runnerpool` CLI. The contract below is the shipped
`https://runnerpool.dev/setup.md` verbatim: follow it exactly, in order. Run
read-only probes freely, preview every mutation with `--dry-run --json`, and
hand off to the human only at the marked SINGLE HUMAN HANDOFF step.

Standalone Mac labels are `[self-hosted, linux-pool, pr-shared]` for Linux jobs
and `[self-hosted, macos-build]` for macOS jobs. Hub fleet labels are
`[self-hosted, linux]` and `[self-hosted, macos]`. Never mix the two sets.

---

# Runnerpool Agent Setup Contract

Target URL: `https://runnerpool.dev/setup.md`
Audience: AI coding agents (Claude Code, Codex, OpenAgents) executing host setup via shell.
Mode: Deterministic, `--json` output (zero ANSI), fail-closed, one explicit human handoff.

## Global Agent Rules

1. Run read-only probes (`version`, `doctor`, `reconcile`) freely.
2. Always run `--dry-run --json` before mutating host services, firewall rules, or workflow files.
3. Never print tokens, PEM private keys, `license.key` contents, or `config.toml` secrets to stdout or chat.
4. Never bypass Hub CA pinning (`ca_fingerprint`) or disable TLS verification.
5. Stop and hand off to the human ONLY at the marked **SINGLE HUMAN HANDOFF** step (or if `doctor` exits `2` with an OS/VPN blocker requiring human action).

---

## Step 0: Preflight Check

Detect OS, architecture, and whether `runnerpool` is already installed:

```bash
uname -sm
command -v runnerpool && runnerpool version --json
```

- Supported host architectures: `darwin/arm64` (Apple Silicon), `linux/amd64`, `linux/arm64`, `windows/amd64`.
- macOS Intel (`darwin/x86_64` without Rosetta arm64) is unsupported: stop and report.
- `runnerpool version --json` exit `0` returns `{name, version, commit, date, go, os, arch}`.

---

## Step 1: Install `runnerpool`

Choose the method matching the host OS:

### macOS (Apple Silicon) or Linux (Homebrew)

```bash
brew install consolelabs/tap/runnerpool
runnerpool version --json
```

### macOS / Linux (SHA-256 Verified POSIX Installer, No `sudo`)

```bash
curl -fsSL https://raw.githubusercontent.com/consolelabs/runnerpool/main/deploy/install/install.sh -o /tmp/runnerpool-install.sh
sh /tmp/runnerpool-install.sh --dry-run
sh /tmp/runnerpool-install.sh
rm -f /tmp/runnerpool-install.sh
runnerpool version --json
```

### Linux Host Runtime Prerequisites (KVM, `nftables`, `systemd`)

Preview first, then apply (requires `sudo` on fresh Linux hosts):

```bash
sudo bash deploy/linux/install-linux.sh --dry-run
sudo bash deploy/linux/install-linux.sh
```

### Windows 11 (22H2+, PowerShell)

```powershell
# Inspect deploy/install/install.ps1 first, then run:
.\deploy\install\install.ps1
runnerpool version --json
```

---

## Step 2: Initialize Host (`standalone` OR `fleet join`)

Pick Branch A (standalone host) or Branch B (join an existing `runnerpool-hub`).

### Branch A: Standalone Host (`runnerpool init`)

Preview first with `--dry-run --json`:

```bash
# Personal repository (free tier, up to 2 hosts):
runnerpool init --repo <owner/repo> --tier repo --profile shared --yes --dry-run --json

# Organization pool (requires Pro/Team/Enterprise license):
runnerpool init --org <org> --tier pr --profile dedicated --yes --dry-run --json
```

#### SINGLE HUMAN HANDOFF (GitHub App Manifest Approval)

If no existing GitHub App credentials are supplied (`--app-id`, `--installation-id`, `--pem-file`), `runnerpool init` starts a local HTTP callback on `127.0.0.1` and prints a `github.com` manifest registration URL.

1. Run `runnerpool init --org <org> --tier pr --yes --json` (or `--repo <owner/repo> --tier repo --yes --json`).
2. Present the printed `github.com` URL to the human and ask them to:
   - Click **Create GitHub App** (least-privilege manifest: `--org` requests Organization `Self-hosted runners: Read and write`; `--repo --tier repo` requests Repository `Administration: Read and write`; both also request `Actions: Read` and `Metadata: Read`).
   - Install the App on the target org or repository.
3. Wait for `runnerpool init` to receive the loopback callback, store the private key in Keychain or a `0600` PEM file, write `0600 ~/.config/runnerpool/config.toml`, and exit `0`.

If existing credentials are already available on disk, run completely non-interactively (no browser handoff needed):

```bash
runnerpool init \
  --org <org> \
  --tier pr \
  --backend pem-file \
  --app-id <numeric-id> \
  --installation-id <numeric-id> \
  --pem-file <path-to-pem> \
  --non-interactive \
  --yes \
  --json
```

- Exit `0`: `ok: true`, `config_written: true`, `config_path`, `app`, `credential.key_stored: true`.
- Exit `2`: bad flags, missing inputs under `--non-interactive`, widened App permissions, or write error. Read `error` and stop.

### Branch B: Join an Existing `runnerpool-hub` (`runnerpool join`)

Requires the invite token (`rpi_1.<invite>`) and Hub CA fingerprint (`sha256:<hub-ca>`) from `runnerpool hub invite`.

```bash
# Preview first:
runnerpool join <hub-url> \
  --token rpi_1.<invite> \
  --ca-sha256 sha256:<hub-ca> \
  --profile dedicated \
  --non-interactive \
  --dry-run \
  --json

# Apply join:
runnerpool join <hub-url> \
  --token rpi_1.<invite> \
  --ca-sha256 sha256:<hub-ca> \
  --profile dedicated \
  --non-interactive \
  --json
```

For multi-endpoint failover under the same pinned `ca_fingerprint`, edit `config.toml` after joining and replace `hub_url` with an ordered `hub_urls` list.

- Exit `0`: `ok: true`, `node_id`, `node_name`, `ca_fingerprint`, `config_path`, `cert_path`, `provisioned`.
- Exit `2`: CA fingerprint mismatch, invalid/expired token, or usage error. Never bypass `ca_fingerprint`.

---

## Step 3: Preflight Health Gate (`runnerpool doctor`)

Always run `doctor` before starting services:

```bash
runnerpool doctor --format json
```

Parse `exit_code` and `checks[]` (`name`, `status`, `code`, `detail`, `hint`):

| Exit Code | Meaning | Agent Action |
|---|---|---|
| `0` | All checks passed | Proceed to Step 4 |
| `1` | Non-blocking warnings | Report warnings (`detail` + `hint`), proceed to Step 4 |
| `2` | Blocking failure | **STOP.** Report failing checks (`name`, `code`, `detail`, `hint`) to the human. Common codes: `tls_inspection_proxy`, `ca_pin_mismatch`, `vpn_route_override`, `vm_subnet_conflict`. |

---

## Step 4: Start Services & Verify

### Standalone Host (`runnerpool up`)

```bash
# 1. Preview exact firewall anchors/tables and service plists/units:
runnerpool up --dry-run --json

# 2. Apply and start (non-interactive, skips interactive first-job prompt):
runnerpool up --non-interactive --json
```

- Exit `0`: `ok: true`, `applied: true`, `service_started: true`.
- Exit `1`: first-job verification wait timed out (only when `--verify` is active).
- Exit `2`: provision or firewall failure. Read `error` and stop.

### Hub Worker Node (`runnerpool node run`)

```bash
runnerpool node run --events
```

Verify from an operator shell with `RUNNERPOOL_HUB_CA` and `RUNNERPOOL_HUB_TOKEN` set:

```bash
runnerpool node ls --json
runnerpool node test <node-name> --json
```

---

## Step 5: Optional Workflow Migration & Agent Skill Install

### Preview Workflow Migration (Never Mutate Without Review)

```bash
runnerpool migrate --dry-run --json
```

- Exit `0`: preview complete. Show the diff summary to the human before running `runnerpool migrate --apply --json`.
- **Standalone Mac note:** `runnerpool migrate` writes Hub labels (`[self-hosted, linux]` / `[self-hosted, macos]`). On a standalone Mac (no Hub), replace those migrated labels with `[self-hosted, linux-pool, pr-shared]` for Linux jobs and `[self-hosted, macos-build]` for macOS jobs before committing.
- Exit `1`: one or more workflow files skipped (inspect output).
- Exit `2`: parse or usage error.

### Install Operator Skill for Future Sessions

```bash
runnerpool skill install --target all --dry-run --json
runnerpool skill install --target all --json
```

Writes `~/.claude/skills/runnerpool/SKILL.md`, `~/.codex/skills/runnerpool/SKILL.md`, and `~/.agents/skills/runnerpool/SKILL.md`.

---

## Exit Code & Command Quick Matrix

| Command | Exit `0` | Exit `1` | Exit `2` |
|---|---|---|---|
| `runnerpool version --json` | Ok | Encode error | N/A |
| `runnerpool init --json` | Ok | N/A | Input / permission / write error |
| `runnerpool doctor --format json` | Pass | Warnings | Blocked (stop) |
| `runnerpool reconcile --format json` | Clean | Drift | Probe error |
| `runnerpool up --json` | Started | First-job wait timed out | Failure |
| `runnerpool down --json` | Stopped | N/A | Failure |
| `runnerpool join --json` | Joined | N/A | CA pin / auth / usage error |
| `runnerpool migrate --dry-run --json` | Done | File skipped | Error |
| `runnerpool license status --json` | Valid (offline) | Grace, expired, or denied | Invalid key / usage error |
| `runnerpool support-bundle --json` | Bundle written (local) | N/A | Error |
| `runnerpool skill install --json` | Installed | N/A | Error |
