---
name: verify-keypipe-windows-core
description: Gate the C# Keypipe.Core fake-desktop fire path on Linux via dotnet test (V1-V12 mapped to C# test names). Use after touching src/Keypipe.Core or tests/Keypipe.Core.Tests, or before claiming the Windows port preserves the fire contract. Does not run TLC and needs no hooks, UIA, or live Notepad.
---

# verify-keypipe-windows-core

`dotnet test` gate for slice 1 of the Windows port (SPEC `keypipe-mvp/plan/2026-11-05/SPEC-windows-core.md`):
the fire procedure ported into C# `Keypipe.Core`, reproduced on a fake desktop. No hooks, no UIA, <!-- docsym-ok: deferred this slice, expires 2027-05-01, approved-by kp-lead -->
no `SendInput`, no live Notepad. `Keypipe.Windows` stays a stub or absent until a later slice. <!-- docsym-ok: deferred this slice, expires 2027-05-01, approved-by kp-lead -->

The contract it gates is fixed by `.claude/skills/verify-keypipe-fire-path/` and
`artifacts/windows-port-analysis.md` §7. The TLA specs under `verify-keypipe-fire-path` stay
authoritative for the model and must remain green if invoked — but this skill never runs TLC;
C# green does not require TLC. Formal follow-up is a later `maintain-formal-verification` slice.

Sync commit: e6c6b3bea93ca94b2d6dcd07145cd04f905928ce. The V1–V18 items below describe that
tree, checked by the maintain run that landed it. This skill's own commit changes no covered
code; before moving the sync commit forward, re-read the covered diff and rerun the full gate.

## Verification items V1–V18 → C# tests

| ID | Rule (harm when broken) | C# test (class.method) | Swift reference |
| --- | --- | --- | --- |
| V1 | Composing stops before deny/erase/shell (conversion in progress deleted or sent to a command) | `FireTests.ComposingDoesNotFireOrErase` | `testComposingDoesNotFireOrErase` |
| V2 | Secure/password field stops the same way (password erased or handed to a shell) | `FireTests.SecureFieldStopsBeforeDenyEraseAndShell` | `HudTests` secure cases / `FactsTests` secure snapshot |
| V3 | Typed trigger in a terminal does nothing; only a hotkey that reads no field passes (whole pane read or erased) | `FireTests.TerminalTextTriggerStops_TerminalHotkeyWithoutFieldPasses` | `testTerminalFocusDoesNothingAtAll` |
| V4 | Unreadable fact stops, never falls through to the next rule (rule meant for one site runs elsewhere) | `FireTests.UnreadableFactStopsWithoutFallingThrough` | `testUnreadableStopsWithoutFallingThrough` |
| V5 | Front changed during a slow read erases and runs nothing (backspaces land in the window just switched to) | `FireTests.FrontChangeDuringSlowReadErasesNothing` | `testFrontChangeDuringSlowReadErasesNothing` |
| V6 | This trigger's `when` failing never selects a shorter trigger (`@@@` failing its `when` still fires `@@`) | `FireTests.NoMatchDoesNotEraseOrTryShorterTrigger` | `testNoMatchDoesNotEraseOrTryShorterTrigger` |
| V7 | Hotkey posts no Backspace; `textField` sees the field (trigger removed), `any` sees empty (chord deletes chars; transform sees trigger or empty) | `FireTests.HotkeyReadsFieldWithoutErasing_AndIgnoresUnconfiguredChords`, `FireTests.AnySuppliesEmptyInputAndErasesOnlyInTextFields` | `testHotkeyReadsFieldWithoutErasingAndIgnoresUnconfiguredChords`, `testAnySuppliesEmptyInputAndErasesOnlyInTextFields` |
| V8 | `--line`/`--rule` (supplied path) pass stdin through for either focus (voice/zsh text dropped, or field sent instead) | `FireTests.FireRuleRunsOnlyThatRuleWithCallersInputInEveryFocus` | `testFireRuleRunsOnlyThatRuleWithTheCallersInputInEveryFocus` |
| V9 | Failed transform (nonzero, timeout, empty) delivers nothing; each `onFail` stage runs at most once (empty/failed output wipes the field; fallback loops) | `FireTests.EmptyTransformOutputNotifiesInsteadOfWipingField`, `FireTests.TransformFallbackRunsOnceWithSameInput`, `FireTests.OutputFallbackRunsOnce` | `testEmptyTransformOutputNotifiesInsteadOfWipingField`, `testTransformFallbackRunsOnceWithSameInputAndFailureReason`, `testFallbackFailureNotifiesWithoutRetrying`, `testOutputFallbackReceivesResultAndReason` |
| V10 | `started` is only a background spawn that did start; `typeText` on the supplied path never reports success (phantom delivery recorded; caller believes text was typed with no caret) | `FireTests.FailedSpawnIsReportedAsFailedNotStarted`, `SinksTests.TypeTextOnSuppliedPathIsUnsupported` | `testFailedSpawnIsReportedAsFailedNotStarted`, `testTypeTextWithoutACaretFailsAsUnsupported` |
| V11 | One keystroke returns the longest configured suffix; the firing keystroke clears the buffer (`ab`+`b` fires `b`; with `@@`+`@@@` the 2nd char fires `@@` and `@@@` never accumulates) | `TriggerMatcherTests.LongestMatchWins_AndBufferResetsOnFire` | `testLongestMatchWinsInEitherOrder`, `testDetectsCompletionAndResets` |
| V12 | Erase readback never hands a half-deleted trigger to the transform; within 5 reads of a 3-char trigger, one-backspace-per-read and ignores-backspace apps both yield the body | `FireTests.EraseWaitsForEveryBackspaceBeforeReading`, `FireTests.EraseIgnoresBackspaceStillYieldsBody`, `FireTests.EraseReadbackStaysWithinFiveReads` | `testEraseWaitsForEveryBackspaceBeforeReading`, `testBackspaceAndRewriteRemoveOnlyOneTrigger`, `testEraseWaitsForTheTriggerToLandBeforeBackspacing` |
| V13 | Glob matching is fnmatch, not regex: a negated class excludes only its members, a backslash escapes, an invalid range never matches and never throws (a `when` glob that crashes or inverts takes the rule to the wrong app) | `FactsTests.GlobNegatedClassExcludesItsMembers`, `FactsTests.GlobCaretInClassIsLiteral`, `FactsTests.GlobBackslashEscapesTheNextCharacter`, `FactsTests.GlobInvalidRangeNeverMatchesAndNeverThrows`, `FactsTests.GlobOrdinaryPatternsStillMatch` | `testGlobsKeepExactIdsExact` |
| V14 | A hotkey spec ending in a separator has an empty key and is rejected; only a doubled separator means the plus key (a spec accepted with the wrong key fires on a chord the author never configured) | `TriggerMatcherTests.HotkeyParseRejectsATrailingPlus`, `TriggerMatcherTests.HotkeyParseRejectsABareTrailingSeparator`, `TriggerMatcherTests.HotkeyParseKeepsThePlusKey` | `testRejectionReasons` |
| V15 | Counts are characters, not UTF-16 units: the 64-character trigger limit, the erase Backspace count on both erase paths, and the matcher buffer (a non-BMP trigger is rejected at load, or erase deletes characters past the trigger) | `FireTests.EraseCountsCharactersNotUtf16Units`, `FireTests.AnyFocusEraseCountsCharactersNotUtf16Units`, `SinksTests.TriggerLengthLimitCountsCharactersNotUtf16Units` | `testTriggerLengthBoundary` |
| V16 | The fired label is capped at 40 graphemes after whitespace collapses and the ends trim, not before (a padded label shows one character less than the Mac pill) | `FireTests.FiredLabelCapsAfterCollapsingWhitespace` | `testLabelTextIsCappedAt40AfterCollapsingWhitespace` |
| V17 | A malformed config fails `ConfigLoader.Load` with the same wrapped error as the file path, never a raw JSON exception (a caller catching config errors misses the failure and runs on a stale config) | `SinksTests.LoadFailureIsWrappedLikeLoadFile` | `testMalformedShapesAndMissingFile` |
| V18 | The fake desktop's write timing modes are driven, not just implemented: a late write counts as written, an ignored write is the ignored output failure, a field gone after erase is the gone output failure (an untested mode can hide a sink that reports success for text nobody received) | `SinksTests.ReplaceInputLandsOnLaterReadWithWritePerRead`, `SinksTests.ReplaceInputIgnoredWriteIsAnOutputFailure`, `FireTests.FieldGoneAfterEraseFailsOutputAsGone` | `testDelayedWriteCountsAsWrittenNotIgnored`, `testIgnoredWriteFallsBackAndGoneFieldNotifiesByDefault` |

## How to run

```sh
sh .claude/skills/verify-keypipe-windows-core/verify.sh
sh .claude/skills/verify-keypipe-windows-core/verify.sh --filter "FullyQualifiedName~LongestMatchWins"
```

Full PR gate (docs + C#; CI `make check` runs the docs half on macos-latest):

```sh
sh .claude/skills/verify-keypipe-windows-core/check.sh
```

To re-confirm the model separately: `sh .claude/skills/verify-keypipe-fire-path/check.sh`.

## Doctor

Read-only pre-check when anything looks off:

```sh
export PATH="$HOME/.dotnet:$PATH"
dotnet --version              # expect 8.0.x
test -f Keypipe.sln && echo solution-present || echo solution-MISSING
dotnet sln Keypipe.sln list   # must include src/Keypipe.Core + tests/Keypipe.Core.Tests
```

If `dotnet` is missing, install the .NET 8 SDK and re-run — do not hand-simulate results.
If the solution lists projects outside `src/Keypipe.Core`, `tests/Keypipe.Core.Tests`, or an
empty `Keypipe.Windows` stub, that is scope drift for this slice: flag it, do not extend the gate. <!-- docsym-ok: deferred this slice, expires 2027-05-01, approved-by kp-lead -->

## Drive

After any single-item run, finish with the full unfiltered gate before claiming green.

## Evidence

What to capture for a proof and where it goes:

- Save the full `dotnet test` transcript with the command to
  `.verify-evidence/windows-core-<yyyymmdd-hhmmss>/verify.log`.
- Proof is the real `dotnet test` path against the fake desktop. Mock only at `IDesktop` and
  the shell runner.

## Cleanup

Nothing to tear down: `dotnet test` leaves no daemon, port, or profile behind. Never kill by
process name. Cleanup removes scratch state only (`bin/`, `obj/`, stray evidence dirs from failed
iterations) — never the proof transcript named above. After cleanup, confirm the evidence file
still exists at the named location.

`features/README.md` indexes the feature map.
