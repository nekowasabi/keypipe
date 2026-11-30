# Ctrl+@ is retired

## Sub-features
- No rule binds ctrl+@ (it inserted a blank line).

## How to get to it (user POV)
Press Ctrl+@ in Slack: only Slack's own handling happens.

## Driving it with drive.sh
`drive.sh doctor` prints `ok   no ctrl+@ rule` or a WARN.

## Gotchas
- The config lives outside the repo (`~/.config/keypipe/config.json`); removed on 2026-12-01, backup `config.json.bak-20261201`.
