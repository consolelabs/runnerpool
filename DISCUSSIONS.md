# GitHub Discussions Guide

GitHub Discussions is the place for questions, setup tips, hardware stories, early ideas, and OS compatibility notes. Use [GitHub Issues](https://github.com/consolelabs/runnerpool/issues/new/choose) for reproducible bugs and concrete feature requests, and [SECURITY.md](SECURITY.md) for private security reports.

## Recommended Categories

| Category | Format | What belongs here |
|---|---|---|
| **Announcements** | Announcement (maintainers only) | Release announcements, platform support milestones, breaking-change notices |
| **Q&A** | Question / Answer | Setup questions, `config.toml` help, workflow `runs-on` label routing, multi-host Hub networking |
| **Show and Tell** | Open-ended | Hardware setups, Mac mini / Linux / Windows runner racks, CI build-time improvements |
| **Ideas & Feature Requests** | Open-ended | Early workflow ideas, hypervisor suggestions, UX improvements to discuss before filing an Issue |
| **OS & Hypervisor Compatibility** | Open-ended | Host compatibility reports across macOS, Ubuntu, Fedora, Arch, Omarchy, and Windows |

## Community and Moderation Guidelines

1. **Redact secrets before posting:** Never paste GitHub tokens, private keys, license keys, internal hostnames, or private IP addresses into Discussions or logs. Maintainers will edit or remove posts that accidentally expose credentials and ask you to rotate them.
2. **Keep security bugs private:** Never post exploit details or bypass steps in public Discussions. Follow [SECURITY.md](SECURITY.md) instead.
3. **Include environment basics in Q&A:** Sharing `runnerpool version` and your host OS/distro helps maintainers and other users answer faster.
4. **Mark accepted answers:** When a Q&A reply solves your question, mark it as the answer so future operators can find it quickly.
5. **Stay constructive and on topic:** Focus on technical details, reproducible behavior, and respectful feedback. Spam, harassment, or off-topic promotion will be removed.
