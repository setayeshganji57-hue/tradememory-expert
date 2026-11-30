# TradeMemory Expert

A **read-only** MetaTrader 5 Expert Advisor that rebuilds every position in your
account history and shows, in a table on the chart, how each trade really went:
**MAE** (worst point), **MFE** (best point), when each happened, the SL/TP at
entry and at close, exit efficiency, R multiple, and what price did after you
exited. It works on its own — no website, no account, no internet — and it never
trades.

| Folder | What is inside |
|---|---|
| `mql5/` | The expert (`Experts/TradeMemoryExpert.mq5`), its include files (`Include/TradeMemoryExpert/`) and the MT5 test script (`Scripts/TradeMemoryExpertTests.mq5`) |
| `src/` | The TypeScript reference: the same calculations, used to test the expert |
| `fixtures/cases/` | 21 hand-calculated test cases shared by both |
| `tests/` | Automated tests (`npm test`) |
| `scripts/` | `npm run audit` (recheck the expert's own files), `npm run guard` (no trade functions), `npm run gen-fixtures` |
| `docs/` | `PRODUCT.md`, `SPEC.md` (every formula), `TEST_GUIDE.md`, `DECISIONS.md` |

Developer checks: `npm ci` then `npm run check`.
