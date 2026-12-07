---
name: runnerpool-operator
description: 'Use for day-to-day runnerpool operator tasks on a host: install and bring the pool up, move workflows from GitHub-hosted runners with migrate, run doctor and reconcile checks, pause/snooze/drain nodes, join a host to a hub, join a fresh VPS over SSH, manage hub operator tokens and node tags, self-update, and collect a redacted support bundle before filing an issue. Triggers: "run runnerpool", "bring the pool up", "move my workflows to runnerpool", "check CI host health", "snooze the node", "add a VPS to the pool", "update runnerpool", "make a support bundle". NOT for incident triage playbooks (use runnerpool-triage) or image/toolchain lifecycle work (use runnerpool-ops).'
---

# runnerpool-operator

Operator skill for the `runnerpool` CLI on a single host. Every command below works from a plain shell; pass `--json` when you need machine-readable output.

## Safety rules

- `runnerpool doctor` and `runnerpool reconcile` are read-only; run them freely.
- `runnerpool up`, `down`, `install`, and `uninstall` change host services and firewall state. Run them only when the operator asked for a state change. Each supports `--dry-run`; prefer it first when unsure.
- Never paste tokens, license keys, or private keys into output. `runnerpool support-bundle` already redacts them; keep it that way.

## Install and first boot

```sh
runnerpool init          # wizard: hardware detect, GitHub App auth, writes 0600 config.toml
runnerpool install       # host services + firewall, then doctor checks (--dry-run first)
runnerpool up            # apply setup and start the standalone pool
runnerpool doctor        # read-only health checks; run after install
```

## Move workflows to the pool

```sh
runnerpool migrate                      # preview: lists GitHub-hosted jobs, most expensive first, and the diff
runnerpool migrate --apply              # rewrite runs-on lines in .github/workflows (comments and layout kept)
runnerpool migrate path/to/repo --only macos --apply   # one platform, another repo
```

`migrate` writes nothing without `--apply`. Show the preview to the operator before applying, and let them commit the change.

## Day-to-day checks

```sh
runnerpool quickstart --synthetic --no-bg-macos --json  # Day-0 fast-track smoke job (<90s target)
runnerpool doctor --fix --dry-run --json                # preview auto-remediation and public-repo safety check
runnerpool reconcile                                    # declared-vs-live drift; exit 0 clean, 1 drift, 2 probe error
runnerpool slo                                          # job latency, throughput, estimated savings
runnerpool nodes --json                                 # list fleet nodes including disk_pressure_state
runnerpool jobs list --status unroutable --json         # stranded/unroutable jobs with reason and remediation_hint
runnerpool cache status --json                          # LAN cache stats and per-repo quota breakdown
runnerpool cache clear --repo <owner/repo> --json       # audited operator cache clear
runnerpool image sync --manifest <path> --json          # verify Ed25519 manifest and sync chunked deltas
runnerpool image build --file runnerpool.image.toml --json
runnerpool image rollback --json                        # instant rollback to N-1 verified digest
runnerpool version                                      # version and build metadata
```

Personal/shared machines (`profile = "shared"`) block public repositories by default (`[node.safety] allow_public_repos = false`), and nodes running low on disk headroom auto-skip dispatch (`rejected_disk_pressure`) while running local politeness GC.

## Pause, snooze, resume, drain

```sh
runnerpool node pause <name>            # manual pause; beats quiet hours and battery auto-resume
runnerpool node snooze <name> 1h        # pause for a bounded time
runnerpool node resume <name>           # resume now
runnerpool node drain <name>            # finish running jobs, take no new ones
```

Smart quiet hours and laptop battery auto-snooze live under the `[quiet]` config table. A manual pause or a longer manual snooze always wins; auto-resume never overrides it. Run `runnerpool node resume <name> --override-quiet 1h` on the node's own host to turn quiet hours and the battery rule off for a bounded window.

## Hub and join

```sh
runnerpool hub init      # init the control plane on the hub host
runnerpool hub invite    # mint a signed invite token on the hub
runnerpool hub status    # hub health
runnerpool join <hub-url> --token <invite>  # join this host to a hub
runnerpool hub invite --format cloud-init --overlay tailscale   # paste-ready VPS template
runnerpool node bootstrap ssh://ci@203.0.113.10 --hub <hub-url> --token <invite> --dry-run   # plan, zero ssh calls
```

Run `node bootstrap` without `--dry-run` only when the operator named the target host.

## Operator tokens, audit and tags

```sh
runnerpool hub token create --name ops --role admin   # first token: admin, on the hub host
runnerpool hub token create --name agent --role agent --scopes read,brief --ttl 24h
runnerpool auth agent-login --hub <hub-url> --scopes read,brief --ttl 24h
runnerpool hub token approve <code>                   # admin approves device-code sign-in
export RUNNERPOOL_HUB_TOKEN=<token>                   # every hub command and the TUI send it
runnerpool hub token list
runnerpool hub audit --since 7d --format csv          # who changed what
runnerpool node tag <name> --set gpu,ssd              # admin sets the trusted tags
```

## Routing overrides, burst, and self-managed TLS

```sh
runnerpool repo policy show <owner/repo> --json
runnerpool repo policy apply <owner/repo> --tier-order personal,shared --vcpus 4 --memory-mib 8192 --clamp=true --json
runnerpool repo policy clear <owner/repo> --json
runnerpool burst status --json
runnerpool burst enable --reason "local host maintenance" --cap-usd 25 --json
runnerpool burst disable --json
runnerpool doctor --json                              # checks tls-ca-bundle and self-managed VCS TLS chains
```

A `viewer` token can read but gets 403 on any change. Scoped `agent` tokens narrow `RoleAgent` to the requested scopes (`read`, `brief`, `repro`, `hold`) and expire after `--ttl`. Tags a node names at join are placement hints, not a security boundary. Never print a token in output.

## Jobs from GitLab, Forgejo or Gitea

```sh
runnerpool job ls --hub <hub-url>            # PROVIDER column: github, gitlab, forgejo or gitea
runnerpool job inspect <lease-id> --hub <hub-url>   # Provider line and the provider's own job link
```

Extra CI providers go in `[[providers]]` in the config (see `docs/configuration.md`). Keep their tokens in `token_env`, never in a shared file. A GitLab job request claims the job at once: never start `gitlab-runner run-single` against GitLab for a job runnerpool already took, because that claims a second job. No command polls GitLab or Forgejo yet; the hub only stores and shows the provider of jobs it is given.

## Security audit, cached reads, and TUI

```sh
runnerpool doctor --security-audit --format json            # 11-check compliance proof (md, html, json; optional --out)
runnerpool hub status --fresh --json                        # bypass local <30ms SWR snapshot cache (also nodes, topology, history)
runnerpool tui --once                                       # instant SWR-backed 4th-surface fleet snapshot (UsualBar, burst, OTLP, failing_tests)
```

Read-only MCP also exposes `security_audit` returning `{passed, exit_code, summary, findings}` through the fail-closed redaction gate.

## Fleet overview, host diagnostics, loopback API, and MCP

```sh
runnerpool fleet status --json                  # nodes sorted by severity, anti-flap health, Alerts vs Warnings (read-only)
runnerpool fleet status --discover-tailscale --json   # also list Tailscale machines not yet in the fleet (opt-in, read-only)
runnerpool nodes discover --json                # the same discovery on its own
runnerpool doctor --json                        # adds Tailscale key expiry and subnet overlap, clock skew, sleep policy
runnerpool api info --json                      # where the loopback JSON API listens (needs [local_api] enabled = true)
```

The loopback API is off by default, binds `127.0.0.1` only, serves `GET` and `HEAD` (OpenAPI at `/v1/openapi.json`), and refuses any request that carries an `Origin` header. It is never reachable from the network.

Register `runnerpool mcp` with your agent (`claude mcp add runnerpool -- runnerpool mcp`). Read-only tools: `signals`, `job_brief`, `job_status`, `topology`, `repro`, `doctor_status`, `fleet_status`, `discover_nodes`, `image_status`, `cache_status`, `burst_status`, `repo_policy`, `metrics`, `security_audit`. The one action tool is `job_hold` (audited and rate limited).

## Support bundle

When filing a bug or asking for help, collect a redacted bundle and attach it to the GitHub issue:

```sh
runnerpool support-bundle --out runnerpool-support.zip --since 24h --include-logs
```

The zip holds version, doctor and reconcile output, the redacted config, bounded recent logs, and a MANIFEST.txt listing every file and its redaction count. Nothing is uploaded; read MANIFEST.txt before attaching.

## Install this skill

```sh
runnerpool skill install                    # all targets (claude, codex, agents)
runnerpool skill install --target claude    # one target
runnerpool skill install --dry-run          # list target paths, write nothing
```

## Update and remove

```sh
runnerpool version            # confirm the build you run
runnerpool update --check     # is there a newer release? changes nothing
runnerpool update --yes       # SHA-256 check, swap, health check, rollback on failure
runnerpool uninstall          # stop and remove managed services (--purge also drops config and state)
```

`update` refuses a Homebrew install (use `brew upgrade`). Run it only when the operator asked for an upgrade, then run `runnerpool doctor` once to confirm the host still passes checks.
