# CLAUDE.md — instructions for AI-assisted work on TradeMemory Expert

Read `docs/PRODUCT.md` (what the product is) and `docs/SPEC.md` (how every
number is calculated) before any implementation task. If a request conflicts
with them, flag the conflict instead of silently resolving it.

## Non-negotiable rules

1. **Read-only.** The expert never places, modifies or closes orders or
   positions. `npm run guard` must pass (it fails on any trade function, even
   in a comment).
2. **Unknown is blank.** A value that cannot be read is null in data and blank
   on screen — never 0, never an invented default. Labels say how precise a
   number is (ticks / ticks with gaps / M1 estimate / no price data).
3. **One calculation, two implementations, one result.** Every number the
   expert shows exists in the TypeScript reference (`src/`) and in MQL5
   (`mql5/Include/TradeMemoryExpert/`), written line by line in the same order.
   Fixtures (`fixtures/cases/`) carry hand-calculated expectations; the
   TypeScript tests and the MT5 test script must both reproduce them exactly.
4. **Raw stays raw.** Deal values are stored as MT5 reports them; derived values
   are labelled derived. `pip` (never "pips" as a field name) is computed only
   from the trader's own pip-size input — no built-in pip table.
5. **Every formula has a version** (`v1-connector`, `v1-rows`). Changing a
   formula's behaviour means bumping it.
6. **MQL5 hygiene** (each rule exists because of a real compile problem):
   includes always as `#include <TradeMemoryExpert\File.mqh>`; plain ASCII only;
   `#property version` with a major version >= 1; explicit casts for narrowing
   conversions; a method parameter or local never reuses a class member's
   name; 0 errors **and** 0 warnings in MetaEditor.
7. **Chart layout** (each rule exists because of a real display problem on the
   founder's Retina Mac): never hard-code text widths — measure text with
   `TextGetSize` and scale distances for the screen; an empty label text is
   written as one space (MT5 shows the word "Label" otherwise).

## Working process

- Propose a bounded plan before large changes; no unrelated edits.
- Run `npm run check` (typecheck + tests + guard) before considering a change
  complete; regenerate MQL5 fixtures with `npm run gen-fixtures` when fixtures
  or row formulas change.
- MetaEditor is not available in the cloud container: "compiles" is only ever
  reported as verified when the founder has pasted the compile result.
- The founder is non-technical: explain in plain language, separate Verified
  from Not verified, and give step-by-step test instructions for macOS.
