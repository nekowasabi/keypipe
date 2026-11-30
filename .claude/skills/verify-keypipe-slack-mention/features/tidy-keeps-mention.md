# Tidy keeps a mention

## Sub-features
- The draft is tidied (punctuation, line breaks) by the LLM transform.
- Every mention id in the draft (slack/texty `slackmention.id`) is still there after the tidy.

## How to get to it (user POV)
In Slack in Chrome, write a message, pick a person from the @ suggestions, press Opt+@.

## Driving it with drive.sh
`drive.sh run`, then `drive.sh clean`; repeat 5 times. Evidence: `before.texty.json` vs
`after.texty.json`, `result.txt` (`mentions before=1 [U...] after=1 [U...]`).

## Gotchas
- 2026-12-01 baseline, three runs: kept twice (`確認です @Toshio`, `確認です。⏎@Toshio`), lost once
  (`確認です、@Toshio`, evidence `20261201-081003`; that run predates the texty check and was
  read from the clipboard by hand). The rule pastes plain text, so a PASS depends on the LLM output.
