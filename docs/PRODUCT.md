# TradeMemory Expert — product definition (v0.2, E1)

**Decided by the founder on 30 Nov 2026** (see `DECISIONS.md`): TradeMemory
Expert is a standalone MetaTrader 5 expert. It is **not** connected to the
TradeMemory website; a connection may be decided later.

## What it does
1. When attached to any chart, it reads the **account history** (from the
   "History from" date, default: all) and rebuilds every closed position.
2. For each position it measures, from tick data (or 1-minute bars when ticks
   are not available, labelled "M1 estimate"; otherwise blank):
   MAE and MFE (points, money, pip when a pip size is given), when they
   happened, the realized result, exit efficiency, R multiple, SL/TP at entry
   and at close, costs, and price movement 15/60/240 minutes after the exit.
3. It keeps doing this for every position that closes while it runs.
4. It shows everything in a **table on the chart** (button at the top right),
   newest first, with pages; clicking a row shows all details.
5. Results are saved in `Common\Files\TradeMemoryExpert\<login>_<server>`, so
   the next start is instant.

## Honest limits
- **SL/TP moves on past trades cannot be recovered**: MT5 does not store them,
  and price charts don't contain them. Past trades show SL/TP at entry, at each
  close and at the final close. Every move is recorded only for trades made
  while the expert runs (E2).
- Tick history depends on the broker; older trades may get an "M1 estimate"
  (an upper bound for buys, an estimate for sells) or blank values.

## Never
Places, modifies or closes trades; gives signals or advice; needs a password.

## Phases
| Phase | Content | Status |
|---|---|---|
| E0 (= connector C0/C1) | Calculation engine, 21 fixtures, parity in MT5 | Done (23/23 PASS in MT5) |
| **E1** | History rebuild + table + details | **Built, awaiting test** |
| E2 | Live SL/TP tracking for new trades | Next |
| E3 | Summary tab: descriptive insights (n shown, hidden below 10) | Planned |
| E4 | `.ex5` release + plain-language install guide | Planned |
