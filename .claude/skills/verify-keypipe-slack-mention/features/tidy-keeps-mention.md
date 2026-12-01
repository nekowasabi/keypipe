# Tidy keeps a mention, a link and the words

## Sub-features
- Only the prose is tidied (punctuation, line breaks); the words stay.
- Every mention (slack/texty `slackmention.id`) and link (`slackslug.id`) is still a mention or link after the tidy.
- The `¥` that Opt+@ types into Chrome at the caret is gone.
- When the LLM changed words or markers, the draft stays as it was and keypipe reports why.

## How to get to it (user POV)
In Slack in Chrome, write a message with a link and a mention, leave the caret mid-text, press Opt+@.

## Driving it with drive.sh
`drive.sh run` then `drive.sh clean`, 5 times in a row. Evidence: `before.texty.json` vs
`after.texty.json`, `before.value` vs `after.value`, `result.txt`.

## Gotchas
- History, 2026-12-01: the plain-text paste of an LLM tidy of the whole AXValue lost a mention after
  `、`, dropped a URL line, kept the typed `¥` mid-text; pasting over a selection that starts with a
  link dropped the prose. shell/slack-tidy.js (markers, paste into the emptied field) fixed those.
- The LLM still drops words or line breaks now and then; slack-tidy.js puts line breaks back and
  refuses word changes, so such a run fails with the draft kept, which is the wanted outcome.
