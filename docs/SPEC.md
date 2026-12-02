> **TradeMemory Expert note (E1, 30 Nov 2026).** This spec was written for the
> TradeMemory MT5 Connector and is reused unchanged for the calculations. In
> the standalone expert: nothing is sent anywhere (ignore WebRequest/server
> notes); §14 "Starting point" is replaced by the **History from** input
> (default: all history); records are saved locally and shown in the
> dashboard; §18 below defines the table's numbers.

# TradeMemory MT5 Connector — Calculation Specification

**Version:** spec v1.1 (C0 approved; clarified in C1, see change log at the end) · **Formula version written to the database:** `v1-connector`
**Status:** C1 implemented. The calculator exists twice: `lib/connector/rebuild.ts` (TypeScript reference) and `connector/mql5/Include/TradeMemory/Rebuild.mqh` (EA). The shared fixtures (§15) must give identical results in both.

> **Plain-language summary for Setayesh.** When a trade closes, the EA looks at every price tick between the moment the trade opened and the moment it closed. From those ticks it finds the worst point the trade reached (MAE) and the best point (MFE), using the same price MT5 itself uses to show your floating profit: **Bid for a buy, Ask for a sell**. It also records every time you moved your SL or TP, while it happens, because MT5 does not keep that history anywhere. Four hours after the close it measures what the price did next. Every number carries a label saying how precise it is, and whether the EA was running the whole time.

Items marked **[DECISION]** changed or sharpened the build brief. **All were approved at the C0 gate with the recommended option** (D-SPEC-1 = option B). Clarifications found while building C1 are listed in the change log (§17); none changes an approved decision, but C1-Q1 asks you to confirm one detail.

---

## 0. Platform facts this spec relies on (re-checked in C0)

Each fact was checked against the official MQL5 reference pages on 26 Nov 2026. Each line cites the page it came from.

| # | Fact | Source page | Consequence |
|---|---|---|---|
| P1 | `CopyTicksRange(symbol, ticks[], flags, from_msc, to_msc)`. Both bounds are in ms and **both are inclusive** ("time >= from_msc", "time <= to_msc"). It returns a count, or -1 on error. | docs/series/copyticksrange | The window rule in §2 maps 1:1 onto the call. |
| P2 | In an **Expert Advisor**, `CopyTicks*` "can wait for the result for **45 seconds**". On timeout it returns what it has, and synchronization continues in the background. | docs/series/copyticks | A tick request can freeze the EA for up to 45 s. See §11.1 and §12. |
| P3 | `COPY_TICKS_INFO` returns "ticks with Bid and/or Ask changes". With `COPY_TICKS_ALL`, "unchanged fields will be filled with last known values". | docs/series/copyticks | We request `COPY_TICKS_INFO`. Bid and Ask are both present on every tick. |
| P4 | `WebRequest` is **synchronous** ("breaks the program execution and waits"), is **not available in indicators**, and **cannot run in the Strategy Tester**. | docs/network/webrequest | Network calls run only in `OnTimer` (brief). Verification happens on a live demo account. |
| P5 | An SL/TP change on an open position raises `TRADE_TRANSACTION_POSITION` ("Changing a position not related to a deal execution … Stop Loss and Take Profit levels can be changed"). | docs/constants/…/enum_trade_transaction_type | This is the live capture event. |
| P6 | The transaction queue holds **1,024** entries. If a handler is slow, "the previous ones can be superseded". Arrival order "is not guaranteed". | docs/event_handlers/ontradetransaction | The 1-second snapshot comparison (brief) is required, not optional. Event payloads carry **no timestamp**, so the EA stamps the time it observes each event (§6.2). |
| P7 | `DEAL_SL`/`DEAL_TP`: "Entry and reversal deals use the Stop Loss values from the original order"; "Exit deals use the Stop Loss of a position as at the time of position closing". | docs/constants/…/dealproperties | `sl_at_entry` comes from the **first entry deal's** `DEAL_SL`, and `final_sl` from the **last exit deal's** `DEAL_SL`. No order-history lookup is needed. |
| P8 | `DEAL_REASON` has 11 values: client, mobile, web, expert, sl, tp, so, rollover, vmargin, split, corporate_action. `DEAL_ENTRY` has 4: in, out, inout, out_by. `DEAL_FEE` exists. | docs/constants/…/dealproperties | These are the contract enums. |
| P9 | `POSITION_IDENTIFIER` "does not change throughout its life cycle and corresponds to the ticket of an order used to open a position". `POSITION_TICKET` **can change** ("charging swaps with position re-opening"), and in a netting reversal it is replaced while the identifier stays the same. | docs/constants/…/positionproperties | `position_id` = `POSITION_IDENTIFIER` = `DEAL_POSITION_ID`, never `POSITION_TICKET`. |
| P10 | `OrderCalcProfit` "calculates the profit for the current account, in the current market conditions". The result "can differ in different market environments". | docs/trading/ordercalcprofit | Money values are labelled **derived** (§9). |
| P11 | `GlobalVariableSetOnCondition` is atomic "within one client terminal". | docs/globals/globalvariablesetoncondition | A terminal global variable cannot stop the same account running in a **second terminal**. That case needs another mechanism (§12.2). |
| P12 | `TimeTradeServer()` and `TimeGMT()` are both **computed on the trader's PC** from its own clock and DST settings. Neither value is sent by the broker. | docs/dateandtime/timetradeserver, timegmt | The broker UTC offset is an estimate that depends on the PC clock being right (§10). |

Not stated on the pages read, and to be confirmed in C1/C4 on a real terminal:
- the exact error code `CopyTicksRange` returns while history is still syncing
- the error code `WebRequest` returns when the URL isn't on the allow list
- what `MqlRates.spread` means precisely (the minimum, or the last spread in the bar)

---

## 1. Price side

| Direction | Price series used | Why |
|---|---|---|
| buy | **Bid** | A buy is closed by selling at Bid. MT5 shows a buy's floating profit on Bid. |
| sell | **Ask** | A sell is closed by buying at Ask. |

Consequence (stated so it isn't a surprise): a buy fills at Ask but is measured on Bid. So **MAE of a buy includes the spread at entry**. This is the same loss MT5 shows on screen the instant the trade opens. The same is true for a sell, mirrored.

Ticks whose price on the measured side is `<= 0` are ignored. The count of ignored ticks is kept in the audit export.

## 2. Window

- **Start:** `DEAL_TIME_MSC` of the first entry deal.
- **End:** `DEAL_TIME_MSC` of the final exit deal.
- **Both are inclusive.** This matches `CopyTicksRange` (P1).
- Ticks are requested in **server time**, because MT5 stores `DEAL_TIME_MSC` and tick times in server time. Results are converted to UTC afterwards (§10).
- Long positions are requested in **daily chunks**. A chunk runs from server midnight to the next server midnight − 1 ms, clipped to the window. Chunks are concatenated in time order. A tick at a chunk boundary can only land in one chunk, because the bounds are inclusive and chunk *n+1* starts at `end_n + 1`.

This rule avoids the **entry-minute trap** and the **exit-minute trap**. M1 candles include prices from before the entry and after the exit inside the same minute; ticks don't. Both traps are required fixtures (§15).

## 3. Definitions

For each segment *s* (§4), with `E` = that segment's average entry:

| | MAE (adverse) | MFE (favourable) |
|---|---|---|
| buy | `E − min(Bid)` | `max(Bid) − E` |
| sell | `max(Ask) − E` | `E − min(Ask)` |

- Both are **floored at 0**. A trade that never went against you has MAE = 0. This is a real value, not "unknown".
- **Points** = `0` if the price difference is `<= 0`, otherwise `MathRound(price_difference / SYMBOL_POINT)`. `MathRound` rounds half away from zero, and JavaScript's `Math.round` gives the same result for a positive argument. Both implementations perform exactly these double-precision operations in this order, so they produce identical results. *(v1.1: v1 said "MathRound(MathAbs(...)), then floored", which read ambiguously for negative differences. The rule was always "floored at 0"; only the wording changed.)*
- **Price** = the actual extreme quote (`min(Bid)`, etc.) observed in the segment. It is stored even when the floored points are 0.
- **Time** = `time_msc` of the **first** tick that reached the extreme. Ties go to the earliest tick.
- If a segment contains no ticks, its MAE/MFE points are null (unknown), not 0.

**[DECISION D-SPEC-1, approved: option B] Exit fills count as price observations.** A stop that fills with slippage can close below the lowest Bid tick. Take a buy stopped at 1,999.80 while the lowest Bid tick was 2,000.00. Ticks alone give an MAE of 0 points, but the trade lost 20 points. That looks like a bug to a trader.
- **Option A (brief as written):** ticks only. Simple, but MAE can be smaller than the realized loss.
- **Option B (approved):** also include each closing deal's price as an observation at its own `time_msc`. This covers `out`, `out_by`, and the closing part of an `inout`. Exit deals for a buy are executed at Bid-side prices, so they are legitimate same-side observations. For `out_by`, the price is the opposite position's open price, which is also the price the realized profit was computed from, so MFE/MAE stay consistent with the realized result (fixture F20).

## 4. Segments (partial-close and scale-in)

1. Sort the position's deals by `time_msc`, breaking ties by deal ticket. Deals with **identical** `time_msc` form one boundary. Open lots are taken after all of them.
2. Segment *k* runs from boundary *k* to boundary *k+1*, both inclusive. A tick exactly on a boundary belongs to both neighbouring segments. This is harmless for a max/min.
3. Each segment records:
   - `avg_entry`: the volume-weighted average entry price of the volume still open. A scale-in changes it. A partial-close does not, which matches how MT5 reports a position's open price.

     `avg_entry = Σ(volume_i × price_i) / Σ(volume_i)` over the entry deals still contributing. Sums run in deal order. For partial closes, the remaining volume keeps the same average.
   - `open_lots`
   - segment MAE/MFE points
   - `money_per_point_per_lot` (§9)
4. **Position-level points** = the maximum across segments. The price and time come from the segment that set the maximum (the earliest such segment on a tie).
5. **Position-level money excursion** = the maximum across segments of `points × open_lots × money_per_point_per_lot`, rounded to the account currency's digits. This can come from a **different** segment than the points maximum. Example: 310 points on 0.20 lots outweighs 500 points on 0.10 lots. The example payload `connector/fixtures/contract/position-hedging-buy-partial-close.rev1.json` is exactly this case.
6. **Single-entry equivalence:** with one entry deal and one exit deal there is exactly one segment, and the result must equal the simple calculation of §3. A required fixture proves this (§15, F13).

`avg_entry` is reported rounded to `digits + 3` decimals. Points are always computed from the **unrounded** value.

## 5. Initial risk

| Field | Rule |
|---|---|
| `sl_at_entry` | The first entry deal's `DEAL_SL` if it is > 0 (P7). Source = `order`. Otherwise, the first SL that appears live after entry. Source = `live`, with `sl_set_seconds_after_entry`. Otherwise null. |
| `no_sl_at_entry` | `true` when the first entry deal's `DEAL_SL` is 0, i.e. the order carried no SL, even if one was added a second later. |
| `tp_at_entry` | The first entry deal's `DEAL_TP` if it is > 0, else null. |
| `final_sl` / `final_tp` | The last exit deal's `DEAL_SL` / `DEAL_TP` if > 0, else null. |
| `initial_risk_points` | `MathRound(MathAbs(first-segment avg_entry − sl_at_entry) / point)`. Null if there is no `sl_at_entry`, or if the SL was already on the profit side (buy: SL ≥ entry; sell: SL ≤ entry). |
| R-multiple | Computed **in the web app**, never in the EA. It is `realized points ÷ initial_risk_points`, and only exists when `initial_risk_points` is not null. |

A level that MT5 reports as `0.0` means "not set". It is sent as `null` and documented as "not set". It is never stored as 0.

## 6. SL/TP events

### 6.1 What is recorded
Every change creates one event with:
- `time_msc`
- `old_sl`, `new_sl`, `old_tp`, `new_tp` (null = not set)
- `bid` and `ask` at that moment (from `SymbolInfoTick`)
- `source`

### 6.2 How changes are detected
- **Primary:** `OnTradeTransaction` with `TRADE_TRANSACTION_POSITION` (P5).
- **Safety net:** every 1-second `OnTimer` tick compares each open position's SL/TP with the stored snapshot. Either path that sees a difference first records the event. The snapshot is updated in the same step, so the change cannot be recorded twice.
- **Time:** MT5 transaction events carry no timestamp (P6), so `time_msc` is when the EA observed the change. It is computed as estimated server time in ms: `TimeTradeServer()` anchored to `GetTickCount64()` at a second boundary, then converted to UTC. **Expected accuracy: about ±1 second** while the EA is responsive. While the EA is blocked (§11.1) the timestamp can be late by the blocked time, so blocked periods longer than the alive threshold are recorded as offline intervals (§12).

### 6.3 Sources
| Source | Meaning |
|---|---|
| `live` | Seen while the EA was running and responsive. |
| `history` | Derived from deal history when no live record explains it. Every closing deal shows the position's SL/TP at that moment (P7). Walking the closing deals in time order, any deal whose SL/TP differs from the last known level produces one `history` event. Its `time_msc` is **the time of that deal**: the latest moment the change can have happened, not the moment it happened. A reversal (`inout`) deal is skipped, because its SL/TP belongs to the new order (P7). |
| `after_gap` **[D-SPEC-2, approved]** | The EA was offline. When it came back, the position's SL/TP differed from its snapshot. The change happened somewhere inside the listed offline interval; `time_msc` is only when it was detected. The brief lists `live` and `history` only. Without this third value, a change made while the EA was off would either be dropped or carry a falsely precise time. |

## 7. Post-exit continuation (revision 2)

- **Windows:** `(exit, exit + 15 min]`, `(exit, exit + 60 min]` and `(exit, exit + 240 min]`, all measured from the final exit deal's `time_msc`. The exit millisecond itself is excluded, so `from_msc = exit + 1`. All three windows share the start; they are nested, not consecutive.
- Measured on the same side as the trade: Bid for a buy, Ask for a sell. `reference_price` = the final exit deal price.
- **Best** = the most favourable price for the original direction (buy: max Bid; sell: min Ask). **Worst** = the opposite. Each comes with the time it was first reached.
- **Would-hit**, using the last TP and last SL (`final_tp`, `final_sl`). Each is a **4-state value, never a boolean**:
  - `yes`: the level was crossed. Buy TP: Bid ≥ TP. Buy SL: Bid ≤ SL. Sell TP: Ask ≤ TP. Sell SL: Ask ≥ SL.
  - `no`: the level was not crossed.
  - `not_applicable`: no level was set.
  - `unknown`: no price data at all for the window (`unavailable`). *(v1.1: replaces v1's `ambiguous`, which belonged to `first_hit`. Reporting `no` without data would claim something unknown. See fixture F19.)*
- `first_hit` (`tp` / `sl` / `neither` / `ambiguous` / `not_applicable` / `unknown`) says which level was hit **first**. Ticks give an ordered price path, so this is a legitimate ordered claim (product doc §16 and ANA-07 forbid it only from unordered data). Under M1, if both are first crossed in the same bar, the order inside the bar is unknown, so it is `ambiguous` (fixture F21). `unknown` means there was no data.
- **M1 windows** use every bar whose minute overlaps the window, including the exit bar (prices from before the exit can therefore appear). That's the same "full bar" rule as §11.2, and the label `m1_estimated` says so.
- **Sending:** revision 2 is built once `now ≥ exit + 24 h + 60 s` (the settle delay; 240 min + 60 s before `v2-connector`, see §7.1). If the terminal was off at that moment, it is built from tick history the next time the EA runs. Revision 1 is never held back waiting for revision 2.
- **Market closed:** windows are clock time, so a Friday-evening exit's 240-minute window may contain no ticks. `tick_count = 0` with best/worst = null is a valid, honest result. Insights treat it as "no data", not "price did not move".
- **[DECISION D-SPEC-3, approved] Observation window vs. product doc §23.** The product doc's default observation window for post-exit fields is "end of the selected trading session". The brief uses fixed 15/60/240-minute windows. These are kept **separate**: connector windows are stored with their `minutes` value and are never compared with, or written into, the manual `trade_reviews.post_exit_favorable_pip` / `target_after_sl` fields (§23 forbids comparing different windows as if they were identical).

### 7.1 Profit left on the table (formula `v2-connector`, founder decisions 2 Dec 2026)

The question: *had the size closed at the final exit stayed open, how much more could it still have made before the SL took it out?*

- **Size:** the volume closed by the final exit deal (for a reversal, its closing part). Earlier partial closes are not included; the detail page shows the size used.
- **Levels:** the SL and TP **at close** (`final_sl`, `final_tp`): the trade as it actually was (e.g. with the SL moved to break-even).
- **Window:** `(exit, exit + 24 h]`, the exit millisecond excluded and the end included. Price side and precision label as in §7 and §11.
- **Search:** observations in time order. An observation that touches the SL ends the search and is **not counted** (the trade was over). One that touches the TP ends it and counts as exactly the TP (the trade would have closed there). Otherwise, the most favourable price so far is kept.
- **M1:** a bar's favourable extreme is compared with the TP and its adverse extreme with the SL. A bar that touches both ends the search as `ambiguous` and is not counted; a bar that touches only the SL is not counted either. The result is then a minimum.
- **Result:** `points` = favourable difference between the best price and the final exit price (§3 rule: ≤ 0 → 0); 0 if no price before the end was better. `money_derived` = points × size × the last segment's value of a point per lot, rounded to the account currency.
- **`end`:** `sl` | `tp` | `not_reached` (no level touched within 24 h: a minimum, shown with `+`) | `ambiguous` (a minimum) | `no_sl` (no SL at close: **blank**, never 0) | `unknown` (no price data: blank).
- **Sending:** because of the 24 h window, revision 2 is now built at `exit + 24 h + 60 s` (was 240 min + 60 s). The 15/60/240-minute windows are unchanged and arrive with it.
- **Older records:** each record now carries `formula_version`. Records from an older version are ignored by the table and calculated again (the files are not deleted).
- Fixtures: F15 (M1, TP), F17 (ticks, TP cap), F19 (no SL → blank), F21 (M1, ambiguous), F22 (SL ends the count; partial close), F23 (not reached; window end included).

## 8. Units

- **Source of truth:** prices, plus integer points from `SYMBOL_POINT`, with prices rounded to `SYMBOL_DIGITS` before comparison.
- **pip conversion happens only in the web app**, by reusing the existing per-account, per-symbol rule `instrument_rules.pip_size` (migration 0004). Its rule is "never invent a default; show *Configuration required* when missing". No pip table is hardcoded (CLAUDE.md rule 5). If a symbol has no rule, point-based and ratio-based insights still show, and pip views say *Configuration required*. See `C0_REPORT.md` §5.

## 9. Money (derived)

- Commission, swap, fee and profit are stored **per deal, as MT5 reports them**. These are source values. `totals.*` are their sums, and `net_profit = gross_profit + commission + swap + fee`, using the existing sign convention (costs are negative, see migration 0003's comment on `trades.formula_version`).
- `money_per_point_per_lot` per segment = `OrderCalcProfit(direction, symbol, 1.0, avg_entry, avg_entry ± point)` (+ for a buy, − for a sell), evaluated **once when the position is rebuilt**.
- `mae_money_derived` / `mfe_money_derived` follow §4.5. They are labelled **derived** everywhere. For a symbol whose profit currency differs from the account currency (e.g. USDJPY on a USD account), the conversion rate used is the one at rebuild time, not at the moment of the excursion. That's an approximation, stated in the UI.
- Rounding: account currency digits (`ACCOUNT_CURRENCY_DIGITS`), half away from zero.

## 10. Time

- Every `*_msc` value in the payload is **UTC ms** = server ms − `server_utc_offset_sec × 1000`.
- `server_utc_offset_sec` = `TimeTradeServer() − TimeGMT()`, rounded to the nearest 15 minutes, captured **when the position is rebuilt**. `server_utc_offset_captured_at_msc` records when that happened.
- **Limits, stated honestly (P12):**
  1. Both functions use the trader's PC clock, so a wrong PC clock or timezone gives a wrong offset.
  2. For a catch-up rebuild, days after the close, the offset may have changed since the trade, because broker DST changes. The web app shows a "time offset captured later than the trade" note when `captured_at − close_time > 1 hour`.
- **[DECISION D-SPEC-4, approved]** The brief's contract had only `server_utc_offset_sec`. I added `server_utc_offset_captured_at_msc` so the second limit is visible instead of silent.

## 11. Precision label (one per position)

| Label | Meaning |
|---|---|
| `tick` | Ticks were obtained and no gap longer than 5 minutes was found while the market was open. |
| `tick_with_gaps` | Ticks were obtained, but at least one gap of **more than 5 minutes** exists (including window-start → first tick and last tick → window-end) **and** either an M1 bar lies **fully** inside that gap (bar open > gap start and bar open + 60 s ≤ gap end), or the M1 bars could not be fetched at all. A bar fully inside the gap proves the market traded there, so local ticks are missing (fixture F18). Without bars we cannot prove the market was closed, so we don't claim `tick`. A gap of exactly 5 minutes is not a gap (fixture F05). A weekend has no bars inside it, so it stays `tick` (fixture F10). *(v1.1: "fully inside" made precise, because a bar overlapping the gap's edge can legitimately hold the tick that ends the gap.)* |
| `m1_estimated` | Tick retrieval failed its retries (§11.1), so M1 bars were used instead. |
| `unavailable` | Neither ticks nor M1 bars could be obtained. All excursion numbers are null, never 0. |

### 11.1 Retries before falling back
**[DECISION D-SPEC-5, approved]** The brief says 5 attempts, 2 seconds apart. Because of P2, a single attempt can itself block for up to 45 s. So:
- **Attempts are non-blocking across timer ticks:** one chunk request per `OnTimer` call, and no `Sleep()`. M1 bars for the window are fetched first, also with up to 5 attempts.
- There are up to **5 attempts per chunk, at least 2 s apart**.
- **`-1` (error):** retried. After the 5th failure the whole position falls back to M1. Mixing tick chunks and M1 chunks inside one position is not allowed.
- **Possibly still syncing:** an M1 bar lying fully inside the chunk starts more than a minute after the last tick returned, which is the partial result CopyTicks gives after its 45 s wait (P2). This is retried too. If it is still the case after 5 attempts, the ticks **are accepted**, and §11's gap rule labels the result `tick_with_gaps`. Missing ticks are a precision problem, not a reason to discard real ticks. *(v1.1 clarification.)*

### 11.2 M1 fallback
- Use every M1 bar whose minute overlaps the segment (bar open ≤ segment end and bar open + 60 s > segment start). This means the full entry and exit minutes are included, so the result is an **upper bound** on the true excursion.
- Buy: MAE from `min(low)`, MFE from `max(high)`. MT5 bars are built from Bid.
- Sell: Ask is estimated as Bid + `bar.spread × point`. MAE from `max(high) + spread`, MFE from `min(low) + spread`.
- Time = the bar's open time. The label says the time is approximate, to the minute.
- **[DECISION D-SPEC-6, approved] The upper-bound claim holds for buys. For sells it holds only if the bar's recorded spread was at least the real spread at the extreme.** MQL5 docs do not define `MqlRates.spread` precisely (it is often the minimum spread in the bar). SPEC and UI must therefore say "upper bound (buy) / estimate (sell)", not "upper bound" for both. To be verified on a terminal in C1.

## 12. Completeness (was the EA alive?)

- `management_data_complete = true` only if the EA was alive for the whole time from entry to exit, i.e. no gap between consecutive 1-second `OnTimer` calls exceeded the **alive threshold**. Otherwise `offline_intervals[]` lists each gap (`from_msc`, `to_msc`), and the flag is false.
- **[DECISION D-SPEC-7, approved] Alive threshold: 10 s, not 5 s.** A gap means "SL/TP changes in this period may be missing or timed late". The EA itself can legitimately pause the timer:
  - a `WebRequest` blocks for up to its 5-second timeout (P4)
  - a tick chunk request can block (P2)

  With a 5 s threshold, every slow network call would mark all open trades "incomplete", even though nothing was missed. A 10 s threshold covers the 5 s timeout plus the 1 s timer plus margin. Any longer block is still recorded honestly as an offline interval.
- Offline intervals are detected two ways:
  1. live, by comparing consecutive timer calls
  2. across restarts, via `last_alive_msc` in the state file. The interval runs from `last_alive_msc` to the first timer call after restart.

### 12.1 Single instance in one terminal
A terminal global-variable lock (`GlobalVariableSetOnCondition`, P11), keyed by login and server. The holder refreshes it every second, and a lock older than 30 s may be taken over. A second instance in the same terminal shows *"Another TradeMemory connector is already running for this account in this terminal"* and does nothing.

### 12.2 Same account in two terminals
P11 means a global variable can't detect this case. Two layers:
1. A lock file in `FILE_COMMON`. This is shared by terminals on the **same PC** only.
2. **Server-side**: every heartbeat carries a random `instance_id`. If two different instance_ids heartbeat for the same token within 120 s, the response sets `duplicate_instance: true`, and both panels show a warning.

Either way, server idempotency (DATA_CONTRACT §6) guarantees **no duplicate records** even if two instances do send.

## 13. Account modes

- **Hedging** (first priority): one `position_id` = one logical position. `logical_position_id = "<position_id>"`.
- **Netting**:
  - A reversal deal (`DEAL_ENTRY_INOUT`) closes the current logical trade and opens a new one. The `position_id` stays the same (P9).
  - `logical_position_id` = `"<position_id>"` for the first logical trade, and `"<position_id>:<n>"` for the trade opened by the *n*-th reversal (n ≥ 1). Hedging IDs and the first netting trade therefore look identical.
  - **[DECISION D-SPEC-8, approved; see C1-Q1] Splitting an `inout` deal.** If the deal volume is V and the open volume before it is O:
    - the **closing** part is O, and gets all of the deal's `profit`
    - the **opening** part is V − O, and gets profit 0
    - commission, fee and swap are split **by volume**: closing gets O/V, opening gets the remainder

    The remainder rule means the two parts always add back exactly to the deal's values. Rounding uses account currency digits. MT5 does not document a split, so this is a convention (fixture F11).
  - **The reversal deal's SL/TP** (`DEAL_SL`/`DEAL_TP`) belong to the **new** order (P7). So they are the opening part's `sl_at_entry`/`tp_at_entry`, and are **not** read as the closing trade's final SL/TP. A trade closed by a reversal reports the last level known for it. *(v1.1 clarification, found while building F11.)*
- **`DEAL_ENTRY_OUT_BY`** (close by an opposite position) is treated as an exit deal for each of the two positions. Each position has its own out_by deal.
- **Exchange mode** (`ACCOUNT_MARGIN_MODE_EXCHANGE`) is not supported. The panel says so and the EA does nothing.

## 14. Starting point and catch-up

- The EA processes only positions whose **first entry deal is at or after `connected_at`**. `connected_at` is the time of the first successful server response, stored on the server and in the local state file. Before C4, when there is no server, it is the time the EA was first started on this account.
- Older trades come from the statement upload, as now.
- A position opened before `connected_at` but closed after it is **not** sent. It belongs to the statement history. This edge case is shown in the install guide.
- **Catch-up on start:** `HistorySelect(connected_at, now)`, then rebuild every closed position not yet recorded in the state file. If it was open while the EA was offline, it gets `management_data_complete = false` with the matching offline intervals.

## 15. Required fixtures (verification plan A)

Each fixture is a JSON file in `connector/fixtures/`, holding ticks, M1 bars where relevant, deals and an expected output. Each must produce **identical** output in the TypeScript reference (vitest) and in `TradeMemoryConnectorTests.mq5` inside MT5.

| # | Fixture | What it proves |
|---|---|---|
| F1 | entry-minute trap | Ticks before the entry inside the same minute are ignored. |
| F2 | exit-minute trap | Ticks after the exit inside the same minute are ignored. |
| F3 | sell with a spread spike | A sell is measured on Ask. A spread spike counts as adverse. |
| F4 | basic buy | §3 |
| F5 | basic sell | §3 |
| F6 | partial-close | §4: avg entry unchanged, open lots drop, money max from a different segment |
| F7 | scale-in | §4: VWAP updates |
| F8 | SL moved twice | §6 events, `final_sl` |
| F9 | no SL at entry (set 45.5 s later) | §5 `live` source |
| F10 | weekend gap | `tick_with_gaps` only when M1 bars show trading, not over a closed market |
| F11 | netting reversal | §13 IDs and the `inout` split |
| F12 | zero adverse movement | MAE = 0 (a real value), MAE price/time still reported |
| F13 | single entry, segment = simple | §4.6 equivalence |
| F14 | multi-day trade | §2 daily chunking gives the same result as an unchunked run |
| F15 | M1 fallback | §11.2 upper bound, sell spread rule |
| F16 | exit slippage beyond the last tick | D-SPEC-1 option B |
| F17 | post-exit on ticks | §7 windows, boundary ticks, TP first |
| F18 | missing ticks while the market was open | §11 `tick_with_gaps` |
| F19 | no data at all | `unavailable`: every number null, would-hit `unknown` |
| F20 | close by an opposite position | `out_by` handling |
| F21 | M1 post-exit with TP and SL in one bar | `first_hit = ambiguous` |

All 21 live in `connector/fixtures/cases/`. Each holds its hand calculation in plain language (`hand_calculation`), its inputs, and the hand-calculated expected result. Expected values are typed in by hand in `connector/fixtures/build-cases.mjs`, never produced by the calculator.

## 16. What this spec deliberately does not do

- No trading signals, no advice, and no "optimal SL" (out of scope).
- The EA does not compute pip, R-multiple, or any insight. It sends measurements; the deterministic TypeScript in the web app does the rest (CLAUDE.md rule 6).
- The EA never places, modifies or closes an order or position (D3). The `connector:guard` script, built in C1, enforces this mechanically.

## 17. Change log

**v1.1 (C1).** All C0 decisions were approved with the recommended options. Building C1 found these clarifications. None reverses an approved decision.

| # | Section | Change |
|---|---|---|
| 1 | §3 | Points wording: `0` if the difference is ≤ 0, else `MathRound(diff / point)` (the rule is unchanged). |
| 2 | §3 | D-SPEC-1 (approved B) also covers `out_by` fills and the closing part of an `inout`. |
| 3 | §6.3 | A `history` event's time is the time of the deal that revealed the change. That's an upper bound, stated rather than implied. |
| 4 | §13 | A reversal deal's SL/TP belong to the new order and are not read as the closing trade's final levels. |
| 5 | §7 | Would-hit `unknown` (no data) replaces `ambiguous`, which now appears only in `first_hit`. M1 windows include the exit bar. |
| 6 | §11 | "Bar fully inside the gap" made precise. No bars at all plus a > 5 min gap → `tick_with_gaps`. |
| 7 | §11.1 | Retry rules: `-1` → retry, then M1. "Still syncing" → retry, then accept the ticks with the gap label. Bars are fetched first. |
| 8 | §12 | C1 has no live SL/TP tracking yet (that's C2), so every C1 record has `management_data_complete = false`, with the whole trade as its offline interval. That's honest, not a gap. |

**C1-Q1 (needs your answer).** D-SPEC-8 splits a reversal's **swap** by volume, as approved. But MT5 describes `DEAL_SWAP` as "cumulative swap on close", which is swap earned by the position being **closed**. I recommend giving the closing part all of the swap, the same as profit. It's a one-line change in both implementations plus fixture F11. I have **not** made it; it waits for your answer.

## 18. Dashboard table (E1, formula version `v2-rows`)

One row per logical position, computed from its saved record by `src/rows.ts`
and its MQL5 twin `Rows.mqh`. Each value is rounded once, to the precision it is
shown with. Unknown → blank.

| Column / field | Rule | Shown with |
|---|---|---|
| Lots | Σ opening volume (an `inout` deal counts only its opening part) | 2 dp (stored 8) |
| P/L | Gross profit **before costs** (`totals.gross_profit`). Founder decision, 1 Dec 2026: costs are the position's own expenses and are not folded into the P/L shown | currency digits |
| Commission, Swap, Fee | Each cost on its own, as MT5 reports it (negative = charged). **Detail page only** since 2 Dec 2026 | currency digits |
| Left (points / pip / money) | `post_exit.left_on_table` (§7.1): points and money from the record, pip = points × point ÷ pip size; blank before revision 2, with no SL at close, or with no data; `+` when `end` is `not_reached` or `ambiguous` | integer / 1 dp / currency digits |
| Entry / exit price | Volume-weighted average of the opening / closing parts | symbol digits |
| Result (points) | buy: (exit − entry) ÷ point; sell: (entry − exit) ÷ point; half away from zero | integer, signed |
| Held (min) | (close − open) ÷ 60 000 | 1 dp |
| MAE / MFE | from the record (SPEC §3–4); blank when precision is `unavailable` | points / money |
| MAE / MFE min | minutes from the open to the moment it was reached; an M1 bar time inside the entry minute is shown as 0, never negative | 1 dp |
| pip values | points × point ÷ the trader's pip size for that symbol (input "Pip sizes"); blank if not configured | 1 dp |
| Exit efficiency % | result ÷ MFE × 100, only when result > 0 and MFE > 0 | 1 dp |
| R multiple | result ÷ initial risk points, only when an initial risk exists | 2 dp |
| SL/TP at entry, at close | from the record (SPEC §5) | symbol digits |
| SL/TP changes | number of recorded events (history-only for past trades) | integer |

Hand-checked in `tests/rows.test.ts` (F04, F06, F11, F15, F16, F19); MT5 parity
for all 23 fixtures in `TradeMemoryExpertTests.mq5` (`Fxx-rows`). Left on the table hand-checked for F17, F19, F22, F23.
