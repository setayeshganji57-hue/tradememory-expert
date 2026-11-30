# Decisions log

| Date | Decision | By |
|---|---|---|
| 26 Nov 2026 | C0 spec, data contract and all recommendations approved (write auth B, dedup B1) | Founder |
| 30 Nov 2026 | C1 engine: 23/23 parity in MT5; compile 0 errors 0 warnings (after fixing the version property and include paths) | Verified on founder's Mac |
| 30 Nov 2026 | **Pivot:** the connector becomes a standalone product, *TradeMemory Expert*, in its own repository; no website connection for now; table on the chart; history of all past positions; blank when data can't be read | Founder |
| 30 Nov 2026 | Approved tools for this repository: TypeScript, Vitest, zod (plus @types/node, the type definitions TypeScript needs to check Node scripts — flagged for confirmation) | Founder |

Open questions carried over: swap split on a netting reversal (SPEC C1-Q1; recommendation: all swap to the closing part).
