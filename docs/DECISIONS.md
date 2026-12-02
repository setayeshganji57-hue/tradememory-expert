# Decisions log

| Date | Decision | By |
|---|---|---|
| 26 Nov 2026 | C0 spec, data contract and all recommendations approved (write auth B, dedup B1) | Founder |
| 30 Nov 2026 | C1 engine: 23/23 parity in MT5; compile 0 errors 0 warnings (after fixing the version property and include paths) | Verified on founder's Mac |
| 30 Nov 2026 | **Pivot:** the connector becomes a standalone product, *TradeMemory Expert*, in its own repository; no website connection for now; table on the chart; history of all past positions; blank when data can't be read | Founder |
| 30 Nov 2026 | Approved tools for this repository: TypeScript, Vitest, zod (plus @types/node, the type definitions TypeScript needs to check Node scripts — flagged for confirmation) | Founder |

| 1 Dec 2026 | @types/node approved | Founder |
| 1 Dec 2026 | The TradeMemory website project and its draft PR #3 stay exactly as they are (kept for later; nothing deleted or closed) | Founder |
| 1 Dec 2026 | Commission, swap and fee are the position's own expenses: the table shows **P/L before costs** and each cost in its own column; no net figure in the table (net stays in the saved data) | Founder |
| 2 Dec 2026 | **Left on the table** (SPEC §7.1): measured from the final exit with the SL **at close**; a TP at close ends the count (capped at the TP); look ahead **24 h**; **no SL → blank**. Formula `v2-connector` / `v2-rows` | Founder |
| 2 Dec 2026 | Commission, swap and fee columns removed from the **table**; they stay on each position's detail page | Founder |
| 2 Dec 2026 | Roadmap order approved: E1.5 (left on the table + look) → E2 (own values/notes, live SL/TP) → E3 (summary + export) → E4 (website side). Manual edits and the website connection: on hold | Founder |

Open question: swap on a netting **reversal** deal. Following the 1 Dec decision (costs belong to the position that incurred them), the swap on a reversal belongs to the position being closed, since it was charged for holding it. Today the engine splits it by volume (SPEC D-SPEC-8). Changing it is an engine formula change (now `v2-connector` -> `v3-connector`), with a new fixture. Waiting for the founder's one-line confirmation before changing it.
