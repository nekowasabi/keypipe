---
name: verify-keypipe-slack-mention
description: Verify keypipe's tidy-slack rule (alt+@, LLM tidy of the focused field, pasted back by shell/slack-paste.js) on the real Slack web app in Chrome - a draft with a mention is tidied and the mention must still be a mention (an op with attributes.slackmention.id in Slack's own slack/texty clipboard JSON), not plain "@name" text. Drives the real daemon with pastes, Slack's @ button and the Opt+@ chord into the composer of the operator's self DM, copies the draft before and after, and keeps the evidence. Use after touching shell/slack-paste.js, the tidy-slack rule in ~/.config/keypipe/config.json, the hotkey input or output paths in Sources/keypipe, or before claiming a tidy keeps Slack mentions.
---

# verify-keypipe-slack-mention

Goal. In Slack in Chrome, write a message with a mention, press Opt+@ (the `tidy-slack` rule),
and the message comes back tidied with the mention still a mention. Ctrl+@ (`tidy`) is retired:
on 2026-12-01 the operator chose Opt+@ only (Ctrl+@ also left a blank line) and the browser app only.

How it works. A hotkey with `focus: textField` reads the whole field as plain text (the
composer's AXValue) and the transform sends it to an LLM. The output, `shell/slack-paste.js`,
copies the draft first (Cmd+A, Cmd+C), takes the mention ops out of Slack's `slack/texty` JSON,
finds each mention's label (`@Display Name`) in the tidied text, and pastes the text together
with a rebuilt `slack/texty`, so Slack gets the mentions back as mentions. If the LLM dropped or
reworded a label, it pastes nothing, leaves the draft as it was, puts the tidied text on the
clipboard and exits 1 (keypipe shows the reason). `shell/slack-paste.js --self-test` checks the
clipboard format and the rebuild without keys.

Before the fix (plain-text paste, 2026-12-01), Slack turned a pasted `@Display Name` back into a
mention only sometimes: kept after a space or a line break, lost after `、` (evidence
`20261201-081003`).

## Setup (once per Mac)

The rule in `~/.config/keypipe/config.json` (transform shortened; it is the LLM tidy, whose
prompt also says to keep every `@` mention exactly):

```json
{ "name": "tidy-slack", "label": "整形 (Slack)", "hotkey": "alt+@", "when": { "focus": "textField" },
  "transform": "<LLM tidy of $KEYPIPE_INPUT>",
  "output": { "shell": "$HOME/repos/keypipe/shell/slack-paste.js" } }
```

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
the operator must keep hands off the Mac during a run (about 25 s). Ask before each batch of runs.

## Doctor

```sh
.claude/skills/verify-keypipe-slack-mention/drive.sh doctor
shell/slack-paste.js --self-test
```

Read-only. Checks the env file, that keypipe runs from this checkout, that the config has exactly
one alt+@ rule and it is tidy-slack (warns while a ctrl+@ rule remains), the Accessibility grant,
and a Slack tab.

## Drive

```sh
for i in 1 2 3 4 5; do
  .claude/skills/verify-keypipe-slack-mention/drive.sh run
  .claude/skills/verify-keypipe-slack-mention/drive.sh clean
done
```

The tidy is an LLM call, so one PASS proves little: the proof is 5 PASS in a row.

Steps of one run: open the self DM and bring Chrome to the front; click the composer (found
through Accessibility: an AXTextArea with class ql-editor); clear it; paste `確認です `; press
Slack's @ button ("メンバーをメンションする"), paste `$SLACK_HANDLE`, accept the suggestion with
Tab; paste ` よろしくお願いします`; copy the draft; press Opt+@; wait for the log line
`keypipe hud alt+@`; copy the draft again. Return is never pressed and nothing is sent.

- Every key is preceded by `ax check` (Chrome in front and the composer focused), and the click by
  a check that Chrome is in front. Otherwise the run exits 3 or 1 and sends nothing. Keep these
  guards: System Events types, and a click lands, wherever the front window is.
- Text goes in by Cmd+V, never typed: the operator's IME is ATOK, which turned typed `kp verify`
  into kana and `@` into a full-width sign; selecting the ABC input source from the script did not
  reach Chrome.
- The check is Slack's own copy, not Accessibility: AX shows a mention and the text `@name` the
  same way (an AXStaticText with no class or link). Cmd+C in the composer puts `slack/texty` JSON
  in `org.chromium.web-custom-data`; `pb texty` decodes it, and a mention is an op with
  `attributes.slackmention.id`.
- With a 2 s wait for the suggestion, one run lost the composer's focus at Tab (exit 3, cause not
  verified); the default is 3 s.

Knobs: `LOAD_WAIT` (s after opening the DM, default 5), `COMPLETE_WAIT` (s for the suggestion,
default 3), `FIRE_WAIT` (half seconds for the fire, default 40), `TEXT_HEAD`, `TEXT_TAIL`.

## Evidence

Each run writes `~/.local/state/keypipe/verify-slack-mention/evidence/<YYYYmmdd-HHMMSS>/`:
`before.texty.json` / `after.texty.json` (Slack's model of the draft), `before.value` /
`after.value` (the AXValue keypipe reads), `before.ax` / `after.ax` (composer subtree),
`keypipe.log` (the daemon's lines for this fire, with slack-paste's stderr on a failure),
`clipboard.after-fire` (every pasteboard type right after the fire), `clipboard.before`,
`result.txt`.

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
