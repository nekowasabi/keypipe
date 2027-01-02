# keypipe: rules for agents

Before claiming done, run `make check` (build, `swift test`, `make lint`, `make check-docs`;
CI runs the same command). Behavior on a real Mac: `make verify-auto`, then the skills in
`.claude/skills/`.

## Rule table

When the operator corrects you, fix the mistake and add a row. A row with no enforcer that
gets repeated must move up to a check in the same change. Drop a row once the mistake can't happen.

| Rule | Enforced by | Past mistakes |
|------|-------------|---------------|
| A bad command line exits 2 before the config is read; it never starts the daemon or runs one of two modes. A missing name under `--rule` exits 2 after loading, like a nonmatching `--line` | `Invocation.parse` in `Sources/keypipe/Invocation.swift`, `InvocationTests` | dbb4e06, 2e33ff3, bd121ba, a0a9081, 285184d, 0017de2 |
| A new flag is one case of `Flag` in `Sources/keypipe/Invocation.swift`, with its role and value kind | exhaustive switches in `Invocation.swift` and `main.swift`, `InvocationTests` | bd121ba |
| Run the formatter only through `make lint`; scripts do not look for swift-format themselves | `Makefile` `FORMAT`, R1c and V7a call `make lint` | 28de2bc, 8630c35 |
| Checks run the binary or `swift test`; never grep Sources for type or function names | V4a/V5a/V5d were deleted; review only | da918df, 8d3bd48 |
| Backticked `camelCase` and `Type.member` in README and SKILL.md must exist in Sources or Tests | `make check-docs` (`scripts/check-doc-symbols.sh`) | 722248c, 9041e36, `Sink.allCases` |
| Exit codes and `blocked` reasons in README.md, README.ja.md and docs/design/context-rules.md match `Ending` and `FireResult.Gate` | `ContractDocTests` | 285184d, 0017de2, 5d3045d |
| Delete code no product path calls instead of keeping it for tests | `SourceCheckTests` (`Tests/keypipeTests/SourceCheck.swift`) | 5d3045d (`hasSlowTerm`), 8d3bd48 (`select`, `matches`), b5f17fc |
| A test drives the product path (`Engine.key`, `Engine.fire`, `keypipe --job`) and does not re-enact it | `TriggerMatcher.feed` clears its own buffer; `TriggerExhaustiveTests`, `ContextTests`, `EngineTests` | 722248c, 8d3bd48, b5f17fc |

Exceptions to `check-docs` go on the line as
`<!-- docsym-ok: reason, expires YYYY-MM-DD, approved-by NAME -->`.
