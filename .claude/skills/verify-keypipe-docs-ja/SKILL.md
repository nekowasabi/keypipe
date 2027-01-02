---
name: verify-keypipe-docs-ja
description: Verify the Japanese README translation for keypipe (docs only, no Swift build). Checks README.ja.md exists, mutual README links, Japanese content, and preserved technical terms. Use after touching README.md or README.ja.md on docs/readme-ja, or before opening the docs PR.
---

# verify-keypipe-docs-ja

```sh
.claude/skills/verify-keypipe-docs-ja/verify-docs-ja.sh
EVIDENCE=.verify-evidence/verify-docs-ja-manual .claude/skills/verify-keypipe-docs-ja/verify-docs-ja.sh   # pinned evidence dir
```

README.ja.md mirrors the sections of README.md. Code blocks, commands, paths, JSON keys and
flag names stay in English. The script checks only three terms, so read the translation for
machine-translated flag names or JSON keys.

Never edit sources, tests, or config as part of verification. Do not weaken a check to make it pass.
