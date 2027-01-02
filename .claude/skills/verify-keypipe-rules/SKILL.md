---
name: verify-keypipe-rules
description: Verify keypipe's context-rule pipeline (trigger, when, transform, output) from docs/design/context-rules.md on macOS. Drives the real binary with a fake desktop (--context + --smoke-feed) and, on a Mac, the live CGEventTap and AX path through TextEdit via System Events. Use after touching Sources/keypipe, config.example.json, or before claiming a context rule works.
---

# verify-keypipe-rules

Proves the rules in `docs/design/context-rules.md` behave as the user sees them. Two harnesses.

- **Fake desktop.** `keypipe --config C --context X.json --smoke-feed KEYS`. Real config loading, real rule selection, real shell execution. Only the desktop (focus, field text, erase, builtin sinks) is replaced by `FakeDesktop`, which is the production boundary.
- **Live Mac.** The daemon with the real CGEventTap and AX. Keys typed by `System Events`, end state read back from TextEdit by AppleScript.

Target is macOS only. Run it on a Mac. On Linux, R0a fails and the live items skip by design.

## Launch

```sh
.claude/skills/verify-keypipe-rules/verify.sh            # everything
.claude/skills/verify-keypipe-rules/verify.sh --no-live  # skip M items (no Accessibility needed)
```

The script builds with `swift build` (R1a). There is no server for the fake harness; every feed is a fresh process. The live harness starts one daemon in the background, ready when `daemon.log` contains `keypipe started`, and stops it on exit.

## Doctor

```sh
.claude/skills/verify-keypipe-rules/verify.sh --doctor
```

Read-only. Reports the host OS, the swift toolchain, and, when the binary exists, `keypipe --probe` (Accessibility trust and the current snapshot). Run it first whenever anything looks off.

Live items need two Accessibility grants in System Settings > Privacy & Security > Accessibility: the built `keypipe` binary (for the tap and AX) and the terminal running the script (for `System Events` keystrokes). The terminal also needs Automation grants for TextEdit and System Events; the first `osascript` call raises the dialog and blocks until it is answered (AppleEvent timeout -1712 after about 60 s). Set the input source to ABC. Any text expander (espanso) must not own a trigger that is a prefix of a test trigger (`@@` once was; it has been removed from the user's config, and the live run passes with espanso running). Keys are translated from keycode and shift with `UCKeyTranslate` on the current layout (since the hotkey change), so a `System Events` keystroke for a shifted key now arrives as the shifted character even though the event's stored string is unshifted (`probes/chord.swift` shows both). M6 types the shifted `!!!` to prove it.

Throwaway probes that settled the design's runtime risks live in [`probes/`](probes/) (`axprobe.swift`, `axwrite.swift`, `tap.swift`, `chord.swift`, `imsel.swift`); build each with `swiftc -O -o <out> <file>`. Results are in `docs/design/verification-plan.md`.

## Contract the script asserts

Transcript lines the binary prints, in both harnesses.

| Line | Meaning |
| --- | --- |
| `keypipe started ...` | daemon ready |
| `keypipe matched <trigger> rule <n>` | rule `n` (0-based config index) chosen |
| `keypipe nomatch <trigger>` | trigger typed, no rule's `when` satisfied |
| `keypipe composing <trigger>` | trigger typed mid-IME-composition, nothing fired |
| `keypipe erase <count>` | Backspaces sent for the trigger (`0` when no text element is focused) |
| `keypipe erase-rewrite` | the app ignored the Backspaces; the trigger was removed by writing `AXValue` |
| `keypipe transform exit <status>` | transform finished |
| `keypipe transform timeout <seconds>` / `keypipe transform empty` | transform killed at `shellTimeout` / exited 0 with empty stdout; a failure, so `onFail.transform` runs if present |
| `keypipe fallback transform exit <n>` / `... timeout <s>` / `... empty` | result of `onFail.transform` (run once with the same input and `KEYPIPE_FAILURE`) |
| `keypipe apply <sink> <json-string>` | builtin sink applied (`replaceInput` only after the readback matches) |
| `keypipe apply-failed replaceInput ignored` / `gone` | the AXValue write did not stick / the field handle died; `onFail.output` runs if present, else the result is notified |
| `keypipe output-shell exit <status>` / `keypipe output-shell timeout <seconds>` | output.shell finished / killed at the deadline; nonzero or timeout runs `onFail.output` if present |
| `keypipe [fallback ]<stage> stderr <json-string>` | after a nonzero exit, the last nonempty stderr line of that shell; the failure notification ends with `: <that line>`, while the token and `KEYPIPE_FAILURE` stay `exit <n>` |
| `keypipe fallback output-shell exit <n>` / `keypipe fallback apply ...` | result of `onFail.output`; if it fails too, `apply notify "<label, else name, else trigger> output failed: <reason>"` |
| `keypipe erase-failed trigger-absent` / `rewrite-ignored` | the field did not end with the trigger / the rewrite did not stick; the fire continues with the field as read |
| `keypipe field <json-string>` | FakeDesktop only, final field text |
| `keypipe hud <trigger> <status> ...` | one line per fire that reaches the pill: status ok, failed, or started, then the label and the icon (H1-H8); draws only on macOS |

Line names share prefixes (`erase`, `erase-rewrite`), so a `lacks` check on a bare name matches up to the trailing space: `'keypipe erase '`.

Context JSON for `--context`: `{"app":"<bundle id>","focusIsTextField":true,"fieldText":"...","composing":false,"ignoresBackspace":false,"backspacePerRead":false}`. `backspacePerRead` delivers one queued Backspace per field read, like an app that processes key events between polls; `keysPerRead` does the same for typed keys, like the tap seeing a key before the app has appended it. `ignoresWrite` accepts `setText` but keeps the old text (only observable when the result differs from the field). `"fieldGoneAfter":"erase"` makes the first write after the erase fail and later reads return nil, like a window closed during a slow transform. `writePerRead` applies `setText` on the read after the next one, like Chromium and Electron landing an AXValue write about 12 to 25 ms later (measured with `probes/axwrite.swift`). Typed keys append to `fieldText`; erase removes from its end. A rule only reads the field when it declares `"when":{"focus":"textField"}` (design revision 3); `focus: any` rules get an empty input, so every item that asserts field text through `$1` or stdin declares `textField`.

`--probe` prints one JSON line: `{"trusted":bool,"app":...,"focus":"textField"|"composing"|"none","focusIsTextField":bool,"fieldText":...}` (`fieldText` only when `focus` is `textField`). It never prompts and exits 0 even when untrusted.

## Items

`verify.sh` names each automated item in its output.

| ID | What | Harness |
| --- | --- | --- |
| R1d | the Linux build and `swift test` in a `swift:6.0` container (README promises the Linux feed build; a Glibc-only break never shows on a Mac). Skips without Docker; `DOCKER=<binary>` when it is not on PATH. `swift test` gets SIGTERM at 900 s and SIGKILL 30 s later (`timeout -k 30 900` inside the container; the docker client ignores SIGALRM, so the pull itself is not bounded); it fails, not skips, when Docker runs but the `swift:6.0` image cannot be pulled (offline). `--ulimit nofile=131072` makes fd 70000 usable. `ShellTests.testDetachedJobHasItsOwnSessionAndNoInheritedDescriptors` pins setsid and that a held pipe, low and at fd 70000 (200 on a Mac), is not inherited; `ShellTests.testDetachedJobDoesNotStartWhenDescriptorsCannotBeListed` (Linux only) pins that no job starts when the descriptor listing fails | build |
| M0 | Accessibility granted to keypipe (M0a); daemon prints `keypipe started` within 5 s (M0b, gates M1-M5) | live |
| M1 | TextEdit `hello@@@` becomes `HELLO` | live |
| M2 | TextEdit `1abc;;;` sends `1abc` to output.shell, field left as `1abc` (digit first: TextEdit auto-capitalizes `abc` to `Abc`) | live |
| M2b | TextEdit `1xyz///` under a `focus: any` rule: only the trigger is erased (field `1xyz`), output.shell gets empty input | live |
| M5 | TextEdit `1hello` then `keystroke "@" using control down` under a `ctrl+@` textField rule: field becomes `1HELLO`, nothing erased | live |
| M6 | TextEdit `1xyz!!!` under a `!!!` any rule: shifted key translated to `!`, trigger erased (field `1xyz`) | live |
| M3 | Finder frontmost, `@@@` is seen (`nomatch` +1), no rule fires, daemon still alive | live |
| M7 | Chrome `textarea` (file URL): `hello@@@` becomes `HELLO` through a delayed AXValue write, no `apply-failed`; the tab is closed afterwards | live |
| M4 | iTerm2 probe recorded (risk check, not a behavior claim; terminal behavior is in `verify-keypipe-terminals`) | live |

Feature recipes live in [`features/`](features/README.md).

## Items for the extension design

For `docs/design/extension-architecture.md`. R11a, R11b, R12a-h and R13a are in
`verify.sh` and run with `--no-live`. M8 and M9 are live items that
are still to do: they need a person at the Mac (Automation prompt, real typing). Property-style
checks are in `verify-keypipe-trigger` (P1-P10).

| ID | PR | What | Harness |
| --- | --- | --- | --- |
| R11b | PR1 | a background output reports `started` with a job that did spawn. The failing spawn is checked in-process only (`EngineTests.testFailedSpawnIsReportedAsFailedNotStarted`, a stub that returns false); breaking `posix_spawn` from outside is not reliable. On Linux `spawnDetached` also returns false when it cannot list the descriptors to close, pinned per function in ShellTests (see R1d) | fake |
| R11c | PR1 | the job parses the parent's config bytes, not the file (`JobRequest.configBytes`); jobs.log keeps `job rule N from <path>`. `EngineTests.testJobParsesTheParentsBytesNotTheFile` runs `keypipe --job` with a config file that changed after the parent read it | fake |
| R12f | PR2 | after a slow read the gates are taken again, before and after waiting for a late trigger key: another app, another focus kind or a password field, another field of the same app (`Desktop.sameField`, AX `CFEqual` on a Mac), or a field that no longer ends with the trigger stops the fire with no Backspace (`keypipe front-changed`, `blocked` with reason `front-changed`). Same-app cases are in-process (`FactsTests.testSlowReadRetakesTheGatesBeforeErasing`). The real URL script is compiled and its error handler driven in `FactsTests.testFrontTabScriptCompilesAndKeepsRealErrors` (R1b runs it) | fake |
| M8 | PR2 | Chrome on a local `file:///tmp/M8.html` textarea with a rule whose `when.url` is `["file:///tmp/M8.html"]` (a `https://github.com/*` rule does not match a `file://` page; use a real GitHub page to test that glob): first fire prompts for Automation; after granting, `hello@@@` becomes the transform result; a denied prompt stops the fire with a notification; TextEdit never prompts. Note whether the prompt survives the 1 s read deadline | live |
| R13a | PR3 | `typeText` via `--line`: `failed ... unsupported`, `onFail.output: notify` runs. Moving the front (another app, a terminal, a password field, another field) during the transform types nothing and fails as `gone`, primary and `onFail.output` alike (`SinksTests.testTypeTextTypesNothingWhenTheFrontMovedDuringTheTransform`, R1b) | fake |
| M9 | PR3 | `typeText` in TextEdit types the transform result after the erased trigger, tagged events not re-matched (no second fire). Repeat with a Japanese input source on and nothing being composed: the result must arrive as written, not reinterpreted by the IME (record what happens; if it is mangled, typeText must refuse non-keyboard-layout input sources). Also switch apps during a slow transform: nothing is typed (`gone`) | live |

## Items for the fired HUD (SPEC-hud.md H1-H10)

Fake harness everywhere below (`--no-live` covers all of it). Full contract
in [`features/hud.md`](features/hud.md).

| ID | What | Harness |
| --- | --- | --- |
| H10 | MAC_UNVERIFIED: live pill (placement, durations, replace, icon render) is a manual Mac checklist, always SKIP | manual |

## Evidence

Per run: `.verify-evidence/rules-<timestamp>-<pid>/` in the repo (gitignored). Override with `KP_EVIDENCE`.

- `results.tsv` one row per item with PASS, FAIL, or SKIP.
- `env.txt` commit, OS, swift, tmux.
- `<item>.config.json`, `<item>.context.json`, `<item>.out`, `<item>.exit` for every feed.
- `*.sent` files written by output.shell, `R6c.pane`, `M*.text`, `daemon.log`, `*.probe.json`.

Proof standard. A PASS needs the action and the resulting state: the transcript line plus the final field or the side-effect file. A transcript line alone is not proof of a sink. Do not report an M item as verified from an R item.

## Cleanup

The `EXIT` trap kills only PIDs the run started (recorded in `daemon.pid`) and the tmux server on the run's own socket `kpv-<pid>`. It never touches the evidence dir, and prints `FAIL cleanup removed evidence` if `results.tsv` is gone. M1 closes its TextEdit document without saving.

## Isolation

Fake feeds are independent processes and can run in parallel. Live items cannot: two daemons would both see every keystroke. Do not run the live part while another keypipe daemon is running, and do not type during M1 to M3.

## Status

Stages 1 to 7 of `docs/design/failure-fallback.md` are implemented: `--no-live` passes every R item, the live items M0 to M6 run against the real CGEventTap and AX (`MacKeyTap`, `MacDesktop`), and per-stage fallbacks (`onFail`, `shellTimeout`, `KEYPIPE_FAILURE`) are covered by R9. Stage 8 (select-all and paste) was dropped: Chromium and a real Electron app accept AXValue writes with a short delay instead of ignoring them (measured 2026-11-01), so `performWrite` waits up to 200 ms for the readback (R4f) and no paste sink exists.
