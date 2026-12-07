---
name: runnerpool-triage
description: 'Use for live Runnerpool incident triage on a host or fleet: stuck or failing GitHub Actions jobs, runnerpool doctor blocking failures, reconcile drift, hub connectivity problems, license check failures, or a user asking "why is CI stuck" or "is runnerpool healthy". Read-first diagnosis with exit-code-driven actions, bounded restarts, and a redacted support-bundle handoff to a GitHub issue. Triggers: "triage runnerpool", "CI is stuck", "runnerpool doctor failed", "job never started", "node offline". NOT for first-time setup (use runnerpool-setup), routine ops (use runnerpool-operator), or editing CI workflow files.'
---

# runnerpool-triage

Read-first incident triage for the `runnerpool` CLI and `runnerpool-hub` fleet.
Every command below is a shipped verb; pass `--json` for machine-readable
output, except `reconcile`, which takes `--format json` (`--json` is rejected
with exit `2`). Read the exit code before acting.

## Safety rules

- Read-only commands (`version`, `doctor`, `reconcile`, `slo`, `node ls`,
  `hub status`, `license status`, `job ls`, `job inspect`, `egress status`)
  are always safe. Run them freely before touching anything.
- State changes (`node pause`, `node snooze`, `node resume`, `node drain`,
  `job hold`, `job cancel`, `down`, `up`) run only after evidence names a
  cause, and at most two service restarts per host per hour. More than that:
  stop and escalate.
- Never bypass Hub CA pinning (`ca_fingerprint`), never disable TLS
  verification, and never print tokens, PEM keys, or license payloads.
- Never run `runnerpool uninstall` during triage; it removes state needed for
  diagnosis.

## Step 1: Gather evidence (read-only)

```sh
runnerpool version --json              # build identity
runnerpool doctor --format json        # host health gate
runnerpool reconcile --format json     # declared-vs-live drift
runnerpool slo                         # recent job latency and throughput
```

On a fleet member or operator shell (needs `RUNNERPOOL_HUB_TOKEN`):

```sh
runnerpool hub status --hub <hub-url> --json   # control plane health
runnerpool node ls --json                       # node states
runnerpool job ls --hub <hub-url> --json        # queued, running, held jobs
runnerpool job inspect <lease-or-job-id> --hub <hub-url>   # one job's detail
```

## Step 2: Read the exit codes

| Command | Exit 0 | Exit 1 | Exit 2 |
|---|---|---|---|
| `doctor --format json` | all checks pass | warnings only, keep going | blocking failure, read `checks[]` and stop |
| `reconcile --format json` | clean | drift found, read `rows[]` entries where `drift` is `yes` | probe error, read `probe_errors` |
| `hub status` | hub reachable | N/A | unreachable or auth failure |
| `license status --json` | valid license or free tier | grace, expired, or entitlement denied | invalid key or usage error |

A `doctor` exit `2` is a wall: report the failing `checks[]` entries
(`name`, `code`, `detail`, `hint`) instead of guessing. Common codes and
their first moves:

| Code | Meaning | First move |
|---|---|---|
| `tls_inspection_proxy` | a TLS-intercepting proxy breaks the pinned Hub CA on the Hub connection | add the Hub host to `NO_PROXY` or request a TLS-inspection bypass for it |
| `ca_pin_mismatch` | Hub CA fingerprint does not match the node config | re-join with the printed `ca-sha256` from `runnerpool hub invite` |
| `vpn_route_override` | a VPN route hijacks Hub or Tailscale traffic | add a route exception or disconnect the VPN |
| `vm_subnet_conflict` | job VM subnet overlaps the LAN | pick a free subnet in `config.toml` |

## Step 3: Classify and act

- **Stuck queue, healthy host:** `runnerpool job ls --hub <hub-url> --json`.
  A job `held` for debug expires at its hold TTL (15 minutes hard cap); a
  `queued` job with free capacity usually means a label mismatch between
  `runs-on` and the pool.
- **Drift between config and live state:** read the `rows[]` entries from
  `reconcile` where `drift` is `yes`. Stale runners left by a crashed VM are
  removed by the pool scheduler on the next `runnerpool up`; `reconcile`
  itself is strictly read-only, so confirm before forcing anything.
- **Node should stop taking jobs:** `runnerpool node drain <name>` to finish
  running jobs, or `runnerpool node pause <name>` / `node snooze <name> 1h`
  for a bounded hold. `runnerpool node resume <name>` undoes it.
- **Network isolation questions:** `runnerpool egress status` (or
  `runnerpool egress status <repo>`) shows whether a locked repo's job VM is
  limited to its learned allowlist.
- **License failures:** `runnerpool license status --json` verifies the
  offline Ed25519 key locally; it needs no network and fails only on a bad
  key, expiry, or usage error.

## Step 4: Restart, bounded

Only after Step 2 named a blocking cause:

```sh
runnerpool down --json    # stop the pool
runnerpool up --json      # apply setup and start again
```

Two restarts per host per hour is the ceiling. A third failure means the
restart is not the fix: stop and go to Step 5.

## Step 5: Escalate with a redacted bundle

```sh
runnerpool support-bundle --out runnerpool-support.zip --since 24h --include-logs
```

The zip holds `version`, `doctor`, and `reconcile` output, the redacted
config, bounded logs, and a `MANIFEST.txt` listing every file and its
redaction count. Nothing is uploaded. Read `MANIFEST.txt`, confirm zero
secrets, then attach the zip to a new issue at
`https://github.com/consolelabs/runnerpool/issues/new/choose`. Security
problems go to private vulnerability reporting instead; see `SECURITY.md`.
