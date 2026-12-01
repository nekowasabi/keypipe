---
name: verify-keypipe-slack-mention
description: Verify keypipe's tidy-slack rule (alt+@, LLM tidy of the focused field, pasted back by shell/slack-tidy.js) on the real Slack web app in Chrome - a draft with a mention is tidied and the mention must still be a mention (an op with attributes.slackmention.id in Slack's own slack/texty clipboard JSON), not plain "@name" text. Drives the real daemon with pastes, Slack's @ button and the Opt+@ chord into the composer of the operator's self DM, copies the draft before and after, and keeps the evidence. Use after touching shell/slack-tidy.js, the tidy-slack rule in ~/.config/keypipe/config.json, the hotkey input or output paths in Sources/keypipe, or before claiming a tidy keeps Slack mentions.
---

# verify-keypipe-slack-mention

Goal. In Slack in Chrome, write a message with a mention, press Opt+@ (the `tidy-slack` rule),
and the message comes back tidied with the mention still a mention. Ctrl+@ (`tidy`) is retired:
on 2026-12-01 the operator chose Opt+@ only (Ctrl+@ also left a blank line) and the browser app only.

How it works. The rule has no transform; its output is `shell/slack-tidy.js` with the tidy
command `~/.config/keypipe/tidy.sh` (an LLM tidy of stdin). The script:
1. Drops the character Opt+@ typed into Chrome itself (keypipe only listens, so the app gets the
   chord too): ATOK types `¥` at the caret, the ABC layout `“`.
2. Copies the field (Cmd+A, Cmd+C) and reads Slack's `slack/texty` ops, not the AXValue (which
   shows a link without its `https://`).
3. Swaps every part that is not prose for a marker `⟦n⟧`: an op with attributes (a mention
   `slackmention`, a link `slackslug`), an embed (an emoji), a URL inside the text.
4. Runs the tidy command on that text, puts the parts back at the markers, empties the field and
   pastes the result with `slack/texty`. Pasting over a selection that starts with a link dropped
   the prose (2026-12-01); pasting into the emptied field did not.
5. Before the rebuild, it puts back an original line break the LLM dropped (the words around it
   must match), then compares the text without spaces, line breaks and punctuation: the tidy may
   only add those. The LLM dropped a sentence in 2 of 5 runs and a line break in 1 (2026-12-01).
6. If the words changed, a marker is missing, repeated or out of order, or the command fails, it
   pastes nothing, leaves the draft as it was, puts the tidied text on the clipboard and exits 1
   (keypipe shows the reason).

`shell/slack-tidy.js --self-test` checks the split, the rebuild and the clipboard format without keys.

History (2026-12-01): the plain-text paste of an LLM tidy of the whole AXValue lost a mention after
`、` (evidence `20261201-081003`), dropped a URL line in 2 of 3 runs, and kept the `¥` Opt+@ typed
mid-text.

## Setup (once per Mac)

The rule in `~/.config/keypipe/config.json`; `tidy.sh` holds the tidy prompt, which tells the LLM
to keep every `⟦n⟧` marker in place:

```json
{ "name": "tidy-slack", "label": "整形 (Slack)", "hotkey": "alt+@", "when": { "focus": "textField" },
  "output": { "shell": "$HOME/repos/keypipe/shell/slack-tidy.js $HOME/.config/keypipe/tidy.sh" } }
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
shell/slack-tidy.js --self-test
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
through Accessibility: an AXTextArea with class ql-editor); clear it; paste
`https://example.com/keypipe-verify` and a line break (Slack makes it a link) and `確認です `;
press Slack's @ button ("メンバーをメンションする"), paste `$SLACK_HANDLE`, accept the suggestion
with Tab; paste ` よろしくお願いします`; copy the draft; put the caret before ` よろしくお願いします`
(mid-text, where Opt+@ types its `¥`); press Opt+@; wait for the log line `keypipe hud alt+@`;
copy the draft again. Return is never pressed and nothing is sent.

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
`keypipe.log` (the daemon's lines for this fire, with slack-tidy's stderr on a failure),
`clipboard.after-fire` (every pasteboard type right after the fire), `clipboard.before`,
`result.txt`.

PASS needs all of: at least one mention and one link in `before.texty.json` (else the journey
did not set up, a FAIL), `keypipe hud alt+@ ok` in the log, the same mention ids and link URLs
after, no `¥` or `“` in `after.texty.json`, and the same text without spaces, line breaks and
punctuation in `before.value` and `after.value`. On 2026-12-01 with this drive: 5 PASS in a row.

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
