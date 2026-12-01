# Feature map: Slack tidy in Chrome

| Feature | File | Driven by |
|---------|------|-----------|
| Tidy keeps a mention, a link and the words | [tidy-keeps-mention.md](tidy-keeps-mention.md) | `drive.sh run` (repeat 5 times) |
| Sent message holds the mention | [sent-mention.md](sent-mention.md) | manual |
| Tidy of plain text | [tidy-plain.md](tidy-plain.md) | `drive.sh run`, read `after.value` |
| Ctrl+@ is retired | [ctrl-at-retired.md](ctrl-at-retired.md) | `drive.sh doctor` |
