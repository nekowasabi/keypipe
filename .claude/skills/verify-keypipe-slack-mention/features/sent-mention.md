# Sent message holds the mention

## Sub-features
- Sent after a tidy, the message notifies the mentioned person.

## How to get to it (user POV)
After Opt+@, send the message in Slack.

## Driving it with drive.sh
Not automated: the drive never sends, and the Slack MCP may read another workspace than the
browser's. The composer's slack/texty copy is what Slack sends, so `tidy-keeps-mention` covers it.

## Gotchas
- Sending is an outward action; do it only with the operator's go-ahead, to the self DM.
