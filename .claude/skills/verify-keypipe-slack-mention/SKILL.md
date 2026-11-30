---
name: verify-keypipe-slack-mention
description: Verify keypipe's tidy-slack rule (alt+@, LLM tidy of the focused field) on the real Slack web app in Chrome - a draft with a mention is tidied and the mention must still be a mention (an op with attributes.slackmention.id in Slack's own slack/texty clipboard JSON), not plain "@name" text. Drives the real daemon with pastes, Slack's @ button and the Opt+@ chord into the composer of the operator's self DM, copies the draft before and after, and keeps the evidence. Use after touching the tidy-slack rule in ~/.config/keypipe/config.json, the hotkey input or output paths in Sources/keypipe, or before claiming a tidy keeps Slack mentions.
---

# verify-keypipe-slack-mention

Goal. In Slack in Chrome, write a message with a mention, press Opt+@ (the `tidy-slack` rule),
and the message comes back tidied with the mention still a mention. Ctrl+@ (`tidy`) is retired:
on 2026-12-01 the operator chose Opt+@ only (Ctrl+@ also left a blank line) and the browser app only.

What keypipe does today: a hotkey with `focus: textField` reads the whole field as plain text (the
composer's AXValue), the transform sends it to an LLM, and tidy-slack's output puts the result on
the clipboard as plain text and pastes it over the whole field (Cmd+A, Cmd+V). The mention object
is gone after that; Slack turns pasted `@Display Name` back into a mention only sometimes.
Observed on 2026-12-01 (self mention): kept when the LLM output had a space or a line break before
`@`, lost when it wrote `確認です、@Toshio ...`. Why Slack relinks is not verified.

## Setup (once per Mac)

Put the Slack ids of the browser's workspace in `~/.config/keypipe/verify-slack.env` (not in the repo):

```sh
SLACK_TEAM=T...      # from the app.slack.com/client/<TEAM>/... URL
SLACK_DM=D...        # the operator's DM with themself
SLACK_HANDLE=name    # pasted after Slack's @ button to pick the operator
```

The Slack MCP in Claude Code may be signed in to a different workspace than the browser (on
2026-12-01 the MCP saw coam, the browser MFS), so take the ids from the browser: open the self DM
in Chrome; the window's Accessibility tree lists DM ids as AXDOMIdentifier `D...`, and
`/client/<TEAM>/<D...>` opens one. The drive mentions the operator in their own DM, so nobody
else is notified. The terminal that runs the drive needs the Accessibility grant.

## Launch

The daemon under test is this checkout's `.build/Keypipe.app`, started by `make start` (`make dev`
after a code change); ready when `~/.local/state/keypipe/keypipe.log` shows `keypipe started`.
Chrome must run with a signed-in `app.slack.com` tab. The drive builds its helpers (`ax.swift`,
`pb.swift`) into `~/.local/state/keypipe/verify-slack-mention/bin` on first use.

One daemon, one Chrome, one keyboard and one clipboard: two drives cannot run side by side, and
the operator must keep hands off the Mac during a run (about 25 s). Ask before each run.

## Doctor

```sh
.claude/skills/verify-keypipe-slack-mention/drive.sh doctor
```

Read-only. Checks the env file, that keypipe runs from this checkout, that the config has exactly
one alt+@ rule and it is tidy-slack (warns while a ctrl+@ rule remains), the Accessibility grant,
and a Slack tab.

## Drive

```sh
.claude/skills/verify-keypipe-slack-mention/drive.sh run
```

Steps: open the self DM and bring Chrome to the front; click the composer (found through
Accessibility: an AXTextArea with class ql-editor); clear it; paste `確認です `; press Slack's @
button ("メンバーをメンションする"), paste `$SLACK_HANDLE`, accept the suggestion with Tab; paste
` よろしくお願いします`; copy the draft; press Opt+@; wait for the log line `keypipe hud alt+@`;
copy the draft again. Return is never pressed and nothing is sent.

- Every key is preceded by `ax check` (Chrome in front and the composer focused). Otherwise the
  run exits 3 and sends no key. Keep this guard: System Events types into whatever is in front.
- Text goes in by Cmd+V, never typed: the operator's IME is ATOK, which turned typed `kp verify`
  into kana and `@` into a full-width sign; selecting the ABC input source from the script did not
  reach Chrome.
- The check is Slack's own copy, not Accessibility: AX shows a mention and the text `@name` the
  same way (an AXStaticText with no class or link). Cmd+C in the composer puts `slack/texty` JSON
  in `org.chromium.web-custom-data`; `pb texty` decodes it, and a mention is an op with
  `attributes.slackmention.id`.
- The tidy is an LLM call, so one PASS proves little. Repeat:
  `for i in 1 2 3 4 5; do .claude/skills/verify-keypipe-slack-mention/drive.sh run; done`.

Knobs: `LOAD_WAIT` (s after opening the DM, default 5), `COMPLETE_WAIT` (s for the suggestion,
default 2), `FIRE_WAIT` (half seconds for the fire, default 40), `TEXT_HEAD`, `TEXT_TAIL`.

## Evidence

Each run writes `~/.local/state/keypipe/verify-slack-mention/evidence/<YYYYmmdd-HHMMSS>/`:
`before.texty.json` / `after.texty.json` (Slack's model of the draft), `before.value` /
`after.value` (the AXValue keypipe reads), `before.ax` / `after.ax` (composer subtree),
`keypipe.log` (the daemon's lines for this fire), `clipboard.after-fire` (every pasteboard type
right after the fire, which shows what the rule pasted), `clipboard.before`, `result.txt`.

PASS needs all of: at least one mention in `before.texty.json` (else the journey did not set up,
a FAIL), `keypipe hud alt+@ ok` in the log, and the same mention ids after.

## Cleanup

```sh
.claude/skills/verify-keypipe-slack-mention/drive.sh clean
```

Clears the draft (only when the composer is focused in front) and puts back the plain text the
clipboard held before the last run; rich clipboard types are not restored. Run it after every run:
a second run without it saves the first run's leftovers as `clipboard.before`. It never deletes
`evidence/` and leaves the daemon running (the drive did not start it).

## Features

See [features/README.md](features/README.md).
