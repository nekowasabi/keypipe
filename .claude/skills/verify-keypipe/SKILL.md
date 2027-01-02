---
name: verify-keypipe
description: Verify keypipe Mac background daemon (key sequence to action, Espanso-like, no menu bar). Covers scaffold, daemon lifecycle, JSON config with @@@ trigger, context stub, trigger pipeline, and quality gates. Use after touching keypipe code or config, when behavior is suspect, or before opening the MVP PR.
---

# verify-keypipe

Drives the real artifact (built binary, example config, unit tests), never
internal setters or test-only endpoints. Proof is the action plus the
resulting state (log lines, files written, exit codes), not just a final
screen. Mocks only where a production boundary already isolates the system
(Mac-only CGEvent tap, absent on Linux).

## Launch

The script defaults `REPO` to the checkout that holds it and writes evidence
under `<repo>/.verify-evidence/` (gitignored). Set `BRANCH=<name>` to make V0
also require that branch; unset, V0 does not gate on the branch.

## Doctor

```sh
.claude/skills/verify-keypipe/verify.sh --doctor   # V0 only: branch, toolchain, repo layout probe
```

## Drive

```sh
.claude/skills/verify-keypipe/verify.sh            # full V0..V7 run
.claude/skills/verify-keypipe/verify.sh --doctor   # V0 only
```

## Evidence

Each run writes `results.tsv`, `env.txt` and its transcripts to its own evidence dir.

## Cleanup

Kill only PIDs the run started (recorded in the evidence dir). Never kill by
process name. Cleanup removes spawned processes and temp run dirs, never the
evidence dir. After cleanup, confirm `results.tsv` still exists; a cleanup
that eats the proof fails the run.

## Failures

Never weaken a journey to make it pass: a missing file is a FAIL.

## Feature map

`features/README.md` indexes user-facing journeys; one file per journey.
A journey that lacks its seed reports SKIP/FAIL with
the reason in that file's `Gotchas`, never a weakened assertion.
