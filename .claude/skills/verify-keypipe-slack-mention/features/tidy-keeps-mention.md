# Tidy keeps a mention

## Sub-features
- The draft is tidied (punctuation, line breaks) by the LLM transform.
- Every mention id in the draft (slack/texty `slackmention.id`) is still there after the tidy.
- When the LLM dropped or reworded a mention, the draft stays as it was and keypipe reports why.

## How to get to it (user POV)
In Slack in Chrome, write a message, pick a person from the @ suggestions, press Opt+@.

## Driving it with drive.sh
`drive.sh run` then `drive.sh clean`, 5 times in a row. Evidence: `before.texty.json` vs
`after.texty.json`, `result.txt` (`mentions before=1 [U...] after=1 [U...]`).

## Gotchas
- Before shell/slack-paste.js (plain-text paste): kept twice, lost once in three runs (lost after `、@`).
- With shell/slack-paste.js on 2026-12-01: 4 of 5, then 5 of 5 PASS, all as `確認です、@Toshio ...`.
  The one FAIL was the LLM deleting the mention text; since then the prompt asks to keep mentions
  and slack-paste.js leaves the draft untouched in that case. That keep-the-draft path has only the
  self-test, no live run yet: the drive cannot make the LLM drop a mention on demand.
