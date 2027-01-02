# keypipe: rules for agents

Before claiming done, run `make check`. For behavior on a real Mac, run `make verify-auto`,
then the skills in `.claude/skills/`.

When the operator corrects you, fix the mistake and add a row.

| Rule | Enforced by |
|------|-------------|
| A bad command line exits 2 before the config is read | `Invocation.parse` (`Sources/keypipe/Invocation.swift`), `InvocationTests` |
| A new flag is one case of `Flag` with its role and value kind | exhaustive switches in `Invocation.swift` and `main.swift` |
| Scripts run the formatter through `make lint` | `SourceCheckTests` |
| Checks run the binary or `swift test` and do not grep source code | `SourceCheckTests` |
| Code in `Sources/` is used by product code | `SourceCheckTests` |
| Backticked symbols in README and SKILL.md exist in the code | `make check-docs` |
| Documented exit codes and `blocked` reasons match the code | `ContractDocTests` |
| Tests drive the product path and do not re-enact it | `TriggerMatcher.feed`, `TriggerExhaustiveTests`, `ContextTests`, `EngineTests` |
