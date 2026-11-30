// Writes connector/fixtures/cases/*.json — the shared parity fixtures
// (verification plan A). Run: node connector/fixtures/build-cases.mjs
//
// EVERY `expected` value below was calculated by hand from SPEC.md and is
// typed in literally; this script only formats data and expands the one
// regular tick series (F14). It never calls the calculator. If the
// calculator disagrees with a value here, the disagreement is investigated
// — the expected value is not copied from the code.
import { writeFileSync, mkdirSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const outDir = path.join(path.dirname(fileURLToPath(import.meta.url)), "cases");
mkdirSync(outDir, { recursive: true });

const D0 = 1795392000000; // a server midnight (D0 / 86_400_000 is an integer)
const T = D0 + 28_800_000; // 08:00 server time on that day

const XAU = { name: "XAUUSD", digits: 2, point: 0.01 };
const EUR = { name: "EURUSD", digits: 5, point: 0.00001 };

function deal(pos, ticket, entry, type, t, price, volume, x = {}) {
  return {
    ticket, order: x.order ?? ticket, position_id: pos, entry, type, time_msc: t, price, volume,
    commission: x.commission ?? 0, swap: x.swap ?? 0, fee: x.fee ?? 0, profit: x.profit ?? 0,
    reason: x.reason ?? "client", sl: x.sl ?? null, tp: x.tp ?? null, magic: "0", comment: "",
  };
}

function input(x) {
  return {
    account: { currency_digits: 2, margin_mode: x.margin_mode ?? "hedging" },
    symbol: x.symbol ?? XAU,
    deals: x.deals,
    live_events: x.live_events ?? [],
    ticks_status: x.ticks_status ?? "ok",
    ticks: x.ticks ?? [],
    bars_status: x.bars_status ?? "ok",
    bars: x.bars ?? [],
    money_per_point_per_lot: { default: 1, overrides: [] },
    post_exit: x.post_exit ?? { requested: false, ticks_status: "ok" },
  };
}

const NO_RISK = {
  sl_at_entry: null, tp_at_entry: null, sl_at_entry_source: null, no_sl_at_entry: true,
  sl_set_seconds_after_entry: null, final_sl: null, final_tp: null, initial_risk_points: null,
};
const T0 = (n) => ({ gross_profit: n, commission: 0, swap: 0, fee: 0, net_profit: n });

function logical(x) {
  return {
    logical_position_id: x.id, logical_index: x.index ?? 0, direction: x.direction,
    open_time_msc: x.open, close_time_msc: x.close,
    deals: x.deals, tick_chunks: x.chunks ?? [[x.open, x.close]],
    risk: x.risk ?? NO_RISK, sl_tp_events: x.events ?? [],
    excursion: x.excursion, totals: x.totals, post_exit: x.post_exit ?? null,
  };
}

function exc(side, x) {
  return {
    precision: x.precision ?? "tick", price_side: side,
    mae_points: x.mae[0], mae_price: x.mae[1], mae_time_msc: x.mae[2],
    mfe_points: x.mfe[0], mfe_price: x.mfe[1], mfe_time_msc: x.mfe[2],
    mae_money_derived: x.money[0], mfe_money_derived: x.money[1],
    tick_count: x.count, longest_gap_ms: x.gap, segments: x.segments,
  };
}

const seg = (from, to, avg, lots, mae, mfe, mppl = 1) =>
  ({ from_msc: from, to_msc: to, avg_entry: avg, open_lots: lots, mae_points: mae, mfe_points: mfe, money_per_point_per_lot: mppl });
const d = (ticket, entry, attribution = null) => ({ ticket, entry, attribution });

const cases = [];
function add(id, name, hand, inp, logicalResults, openRemainder = false) {
  cases.push({
    format: "tm-connector-case/1", id, name, hand_calculation: hand,
    input: inp, expected: { logical: logicalResults, open_remainder: openRemainder },
  });
}

// ---------------------------------------------------------------- F01
add("F01", "Entry-minute trap (buy)", [
  "Entry at T+30s. Ticks at T+5s (bid 1990.00) and T+20s (bid 1995.00) are BEFORE the entry and excluded; the M1 bar for that minute has low 1990.00 but is not used because ticks are available.",
  "Window ticks (bid): 1999.80 (T+30s), 1999.50 (T+40s), 2003.00 (T+100s), 2002.00 (T+240s). Tick at T+250s is after the exit and excluded.",
  "MAE = 2000.00 − 1999.50 = 0.50 → 50 points. MFE = 2003.00 − 2000.00 = 3.00 → 300 points.",
  "Money: 50 × 0.10 lots × 1.00 = 5.00; 300 × 0.10 × 1.00 = 30.00. Gaps: 10s, 60s, 140s → longest 140000 ms.",
], input({
  deals: [deal("1001", "1", "in", "buy", T + 30_000, 2000.0, 0.1), deal("1001", "2", "out", "sell", T + 240_000, 2002.0, 0.1, { profit: 20 })],
  ticks: [[T + 5_000, 1990.0, 1990.2], [T + 20_000, 1995.0, 1995.2], [T + 30_000, 1999.8, 2000.0], [T + 40_000, 1999.5, 1999.7], [T + 100_000, 2003.0, 2003.2], [T + 240_000, 2002.0, 2002.2], [T + 250_000, 2009.0, 2009.2]],
  bars: [[T, 2000.0, 1990.0, 20], [T + 60_000, 2003.1, 1999.4, 20], [T + 120_000, 2003.0, 2002.0, 20], [T + 180_000, 2002.5, 2001.8, 20], [T + 240_000, 2009.0, 2002.0, 20]],
}), [logical({
  id: "1001", direction: "buy", open: T + 30_000, close: T + 240_000, deals: [d("1", "in"), d("2", "out")],
  excursion: exc("bid", { mae: [50, 1999.5, T + 40_000], mfe: [300, 2003.0, T + 100_000], money: [5, 30], count: 4, gap: 140_000,
    segments: [seg(T + 30_000, T + 240_000, 2000.0, 0.1, 50, 300)] }),
  totals: T0(20),
})]);

// ---------------------------------------------------------------- F02
add("F02", "Exit-minute trap (sell)", [
  "Sell 0.50 EURUSD at 1.10000 (T+60s), bought back at 1.09950 (T+150s). Ticks at T+170s (ask 1.10500) and T+175s (ask 1.09000) are in the exit minute but AFTER the exit: excluded.",
  "Window asks: 1.10000, 1.09980, 1.10020, 1.09950 (+ exit fill 1.09950 at T+150s).",
  "MAE = 1.10020 − 1.10000 = 0.00020 → 20 points (T+120s). MFE = 1.10000 − 1.09950 = 0.00050 → 50 points (T+150s).",
  "Money: 20 × 0.5 × 1 = 10.00; 50 × 0.5 × 1 = 25.00. Costs: −1.75 × 2 = −3.50; net 25.00 − 3.50 = 21.50.",
], input({
  symbol: EUR,
  deals: [deal("1002", "11", "in", "sell", T + 60_000, 1.1, 0.5, { commission: -1.75 }), deal("1002", "12", "out", "buy", T + 150_000, 1.0995, 0.5, { commission: -1.75, profit: 25 })],
  ticks: [[T + 60_000, 1.0999, 1.1], [T + 90_000, 1.0997, 1.0998], [T + 120_000, 1.1001, 1.1002], [T + 150_000, 1.0994, 1.0995], [T + 170_000, 1.1049, 1.105], [T + 175_000, 1.0899, 1.09]],
}), [logical({
  id: "1002", direction: "sell", open: T + 60_000, close: T + 150_000, deals: [d("11", "in"), d("12", "out")],
  excursion: exc("ask", { mae: [20, 1.1002, T + 120_000], mfe: [50, 1.0995, T + 150_000], money: [10, 25], count: 4, gap: 30_000,
    segments: [seg(T + 60_000, T + 150_000, 1.1, 0.5, 20, 50)] }),
  totals: { gross_profit: 25, commission: -3.5, swap: 0, fee: 0, net_profit: 21.5 },
})]);

// ---------------------------------------------------------------- F03
add("F03", "Sell with a spread spike", [
  "Sell 0.20 XAUUSD at 2000.00, SL 2005.00. At T+100s Bid is 1999.90 but Ask spikes to 2003.00: a sell is measured on Ask, so the spike IS adverse.",
  "MAE = 2003.00 − 2000.00 = 3.00 → 300 points (T+100s). MFE = 2000.00 − 1997.20 = 2.80 → 280 points (T+300s).",
  "Money: 300 × 0.20 = 60.00; 280 × 0.20 = 56.00. Initial risk: 2005.00 − 2000.00 = 5.00 → 500 points.",
  "Gaps: 50s, 50s, 50s, 150s, 60s → 150000 ms.",
], input({
  deals: [deal("1003", "21", "in", "sell", T, 2000.0, 0.2, { sl: 2005 }), deal("1003", "22", "out", "buy", T + 360_000, 1998.2, 0.2, { profit: 36, sl: 2005 })],
  ticks: [[T, 1999.8, 2000.0], [T + 50_000, 1999.0, 1999.2], [T + 100_000, 1999.9, 2003.0], [T + 150_000, 1999.6, 1999.8], [T + 300_000, 1997.0, 1997.2], [T + 360_000, 1998.0, 1998.2]],
}), [logical({
  id: "1003", direction: "sell", open: T, close: T + 360_000, deals: [d("21", "in"), d("22", "out")],
  risk: { sl_at_entry: 2005, tp_at_entry: null, sl_at_entry_source: "order", no_sl_at_entry: false, sl_set_seconds_after_entry: null, final_sl: 2005, final_tp: null, initial_risk_points: 500 },
  excursion: exc("ask", { mae: [300, 2003.0, T + 100_000], mfe: [280, 1997.2, T + 300_000], money: [60, 56], count: 6, gap: 150_000,
    segments: [seg(T, T + 360_000, 2000.0, 0.2, 300, 280)] }),
  totals: T0(36),
})]);

// ---------------------------------------------------------------- F04
add("F04", "Basic buy", [
  "Buy 0.10 XAUUSD at 2000.00 (T+10s), SL 1995.00, TP 2010.00; closed at 2004.00 (T+600s).",
  "Tick at T+9s (before entry) and T+601s (after exit) excluded. Min bid 1997.90 (T+120s) → MAE 2.10 → 210 points.",
  "Max bid 2005.10 first at T+300s (again at T+500s; first time wins) → MFE 5.10 → 510 points.",
  "Money 21.00 / 51.00. Risk 2000.00 − 1995.00 = 500 points. Costs −0.50 × 2; net 40.00 − 1.00 = 39.00. Gaps max 100000 ms.",
], input({
  deals: [deal("1004", "31", "in", "buy", T + 10_000, 2000.0, 0.1, { commission: -0.5, sl: 1995, tp: 2010 }), deal("1004", "32", "out", "sell", T + 600_000, 2004.0, 0.1, { commission: -0.5, profit: 40, sl: 1995, tp: 2010 })],
  ticks: [[T + 9_000, 1999.7, 1999.9], [T + 10_000, 1999.8, 2000.0], [T + 60_000, 1998.4, 1998.6], [T + 120_000, 1997.9, 1998.1], [T + 200_000, 2001.0, 2001.2], [T + 300_000, 2005.1, 2005.3], [T + 400_000, 2003.0, 2003.2], [T + 500_000, 2005.1, 2005.3], [T + 600_000, 2004.0, 2004.2], [T + 601_000, 2010.0, 2010.2]],
}), [logical({
  id: "1004", direction: "buy", open: T + 10_000, close: T + 600_000, deals: [d("31", "in"), d("32", "out")],
  risk: { sl_at_entry: 1995, tp_at_entry: 2010, sl_at_entry_source: "order", no_sl_at_entry: false, sl_set_seconds_after_entry: null, final_sl: 1995, final_tp: 2010, initial_risk_points: 500 },
  excursion: exc("bid", { mae: [210, 1997.9, T + 120_000], mfe: [510, 2005.1, T + 300_000], money: [21, 51], count: 8, gap: 100_000,
    segments: [seg(T + 10_000, T + 600_000, 2000.0, 0.1, 210, 510)] }),
  totals: { gross_profit: 40, commission: -1, swap: 0, fee: 0, net_profit: 39 },
})]);

// ---------------------------------------------------------------- F05
add("F05", "Basic sell (and a gap of exactly 5 minutes is not a gap)", [
  "Sell 1.00 EURUSD at 1.08500 (T+5s), SL 1.08800, TP 1.08000; bought back at 1.08300 (T+900s).",
  "Max ask 1.08570 (T+100s) → MAE 70 points. Min ask 1.08250 (T+400s) → MFE 250 points.",
  "Gap T+400s → T+700s is exactly 300000 ms: NOT more than 5 minutes, so precision stays 'tick'.",
  "Money 70.00 / 250.00. Risk 1.08800 − 1.08500 → 300 points. Net 200.00 − 7.00 = 193.00.",
], input({
  symbol: EUR,
  deals: [deal("1005", "41", "in", "sell", T + 5_000, 1.085, 1.0, { commission: -3.5, sl: 1.088, tp: 1.08 }), deal("1005", "42", "out", "buy", T + 900_000, 1.083, 1.0, { commission: -3.5, profit: 200, sl: 1.088, tp: 1.08 })],
  ticks: [[T, 1.0848, 1.0849], [T + 5_000, 1.0849, 1.085], [T + 100_000, 1.0856, 1.0857], [T + 200_000, 1.084, 1.0841], [T + 400_000, 1.0824, 1.0825], [T + 700_000, 1.0835, 1.0836], [T + 900_000, 1.0829, 1.083]],
}), [logical({
  id: "1005", direction: "sell", open: T + 5_000, close: T + 900_000, deals: [d("41", "in"), d("42", "out")],
  risk: { sl_at_entry: 1.088, tp_at_entry: 1.08, sl_at_entry_source: "order", no_sl_at_entry: false, sl_set_seconds_after_entry: null, final_sl: 1.088, final_tp: 1.08, initial_risk_points: 300 },
  excursion: exc("ask", { mae: [70, 1.0857, T + 100_000], mfe: [250, 1.0825, T + 400_000], money: [70, 250], count: 6, gap: 300_000,
    segments: [seg(T + 5_000, T + 900_000, 1.085, 1.0, 70, 250)] }),
  totals: { gross_profit: 200, commission: -7, swap: 0, fee: 0, net_profit: 193 },
})]);

// ---------------------------------------------------------------- F06
add("F06", "Partial close (money maximum from a different segment)", [
  "Buy 0.20 at 2000.00, SL 1997.00, TP 2005.00. Close 0.10 at 2003.00 (T+1000s), close 0.10 at 2005.00 by TP (T+2000s); the last deal shows SL 2000.00.",
  "Segment 1 [T, T+1000s], 0.20 lots: min bid 1998.50 → MAE 150; max bid 2003.10 → MFE 310.",
  "Segment 2 [T+1000s, T+2000s], 0.10 lots: min bid 2001.20 is ABOVE entry → MAE 0 (floored); max 2005.00 → MFE 500.",
  "Position: MAE 150 (segment 1, 1998.50, T+200s); MFE 500 (segment 2, 2005.00, T+2000s).",
  "Money: MAE max(150 × 0.2 = 30.00, 0) = 30.00. MFE max(310 × 0.2 = 62.00, 500 × 0.1 = 50.00) = 62.00 — from segment 1.",
  "SL changed 1997 → 2000 somewhere before the final exit; only history shows it, so one 'history' event at the exit deal's time.",
], input({
  deals: [
    deal("1006", "51", "in", "buy", T, 2000.0, 0.2, { commission: -1.4, sl: 1997, tp: 2005 }),
    deal("1006", "52", "out", "sell", T + 1_000_000, 2003.0, 0.1, { commission: -0.7, profit: 30, sl: 1997, tp: 2005 }),
    deal("1006", "53", "out", "sell", T + 2_000_000, 2005.0, 0.1, { commission: -0.7, profit: 50, reason: "tp", sl: 2000, tp: 2005 }),
  ],
  ticks: [[T, 1999.8, 2000.0], [T + 200_000, 1998.5, 1998.7], [T + 400_000, 2000.5, 2000.7], [T + 600_000, 2003.1, 2003.3], [T + 800_000, 2002.0, 2002.2], [T + 1_000_000, 2003.0, 2003.2], [T + 1_150_000, 2002.5, 2002.7], [T + 1_300_000, 2001.2, 2001.4], [T + 1_500_000, 2003.5, 2003.7], [T + 1_800_000, 2004.8, 2005.0], [T + 2_000_000, 2005.0, 2005.2]],
}), [logical({
  id: "1006", direction: "buy", open: T, close: T + 2_000_000, deals: [d("51", "in"), d("52", "out"), d("53", "out")],
  risk: { sl_at_entry: 1997, tp_at_entry: 2005, sl_at_entry_source: "order", no_sl_at_entry: false, sl_set_seconds_after_entry: null, final_sl: 2000, final_tp: 2005, initial_risk_points: 300 },
  events: [{ time_msc: T + 2_000_000, old_sl: 1997, new_sl: 2000, old_tp: 2005, new_tp: 2005, bid: null, ask: null, source: "history" }],
  excursion: exc("bid", { mae: [150, 1998.5, T + 200_000], mfe: [500, 2005.0, T + 2_000_000], money: [30, 62], count: 11, gap: 300_000,
    segments: [seg(T, T + 1_000_000, 2000.0, 0.2, 150, 310), seg(T + 1_000_000, T + 2_000_000, 2000.0, 0.1, 0, 500)] }),
  totals: { gross_profit: 80, commission: -2.8, swap: 0, fee: 0, net_profit: 77.2 },
})]);

// ---------------------------------------------------------------- F07
add("F07", "Scale-in (netting): VWAP updates", [
  "Netting. Buy 0.10 at 1.10000 (T), add 0.30 at 1.10040 (T+600s), close 0.40 at 1.10100 (T+1200s).",
  "Segment 2 average entry = (0.10 × 1.10000 + 0.30 × 1.10040) / 0.40 = 1.10030.",
  "Segment 1: min bid 1.09950 → MAE 50; max 1.10030 → MFE 30. Segment 2: min 1.09980 → MAE 1.10030 − 1.09980 = 50; max 1.10120 → MFE 90.",
  "Position MAE 50: tie between segments → the EARLIER segment's price/time (1.09950, T+300s). MFE 90 (1.10120, T+1000s).",
  "Money: MAE max(50 × 0.1 = 5, 50 × 0.4 = 20) = 20.00 (segment 2, while the points came from segment 1). MFE max(3, 36) = 36.00.",
  "Profit (1.10100 − 1.10030) × 100000 × 0.40 = 28.00; costs −0.35 −1.05 −1.40 = −2.80; net 25.20.",
], input({
  symbol: EUR, margin_mode: "netting",
  deals: [
    deal("1007", "61", "in", "buy", T, 1.1, 0.1, { commission: -0.35 }),
    deal("1007", "62", "in", "buy", T + 600_000, 1.1004, 0.3, { commission: -1.05 }),
    deal("1007", "63", "out", "sell", T + 1_200_000, 1.101, 0.4, { commission: -1.4, profit: 28 }),
  ],
  ticks: [[T, 1.0999, 1.1], [T + 300_000, 1.0995, 1.0996], [T + 600_000, 1.1003, 1.1004], [T + 800_000, 1.0998, 1.0999], [T + 1_000_000, 1.1012, 1.1013], [T + 1_200_000, 1.101, 1.1011]],
}), [logical({
  id: "1007", direction: "buy", open: T, close: T + 1_200_000, deals: [d("61", "in"), d("62", "in"), d("63", "out")],
  excursion: exc("bid", { mae: [50, 1.0995, T + 300_000], mfe: [90, 1.1012, T + 1_000_000], money: [20, 36], count: 6, gap: 300_000,
    segments: [seg(T, T + 600_000, 1.1, 0.1, 50, 30), seg(T + 600_000, T + 1_200_000, 1.1003, 0.4, 50, 90)] }),
  totals: { gross_profit: 28, commission: -2.8, swap: 0, fee: 0, net_profit: 25.2 },
})]);

// ---------------------------------------------------------------- F08
add("F08", "SL moved twice (live events)", [
  "Buy 0.10 at 2000.00, SL 1995.00, TP 2010.00. Live: SL 1995 → 1998 at T+100s; SL 1998 → 2001 at T+250s. Stopped at 2000.90 (slipped below SL 2001.00) at T+400s.",
  "The two live events are reported as captured. The exit deal shows SL 2001/TP 2010 = the last live state, so no extra history event.",
  "Min bid 1999.80 at T (the entry spread) → MAE 20; the slipped exit fill 2000.90 is higher, so it does not set MAE. Max bid 2005.00 → MFE 500.",
  "Money 2.00 / 50.00. Initial risk 2000.00 − 1995.00 → 500 points (from the ORDER's SL, not the moved one).",
], input({
  deals: [deal("1008", "71", "in", "buy", T, 2000.0, 0.1, { sl: 1995, tp: 2010 }), deal("1008", "72", "out", "sell", T + 400_000, 2000.9, 0.1, { profit: 9, reason: "sl", sl: 2001, tp: 2010 })],
  live_events: [
    { time_msc: T + 100_000, old_sl: 1995, new_sl: 1998, old_tp: 2010, new_tp: 2010, bid: 2001.0, ask: 2001.2, source: "live" },
    { time_msc: T + 250_000, old_sl: 1998, new_sl: 2001, old_tp: 2010, new_tp: 2010, bid: 2004.0, ask: 2004.2, source: "live" },
  ],
  ticks: [[T, 1999.8, 2000.0], [T + 100_000, 2001.0, 2001.2], [T + 200_000, 2005.0, 2005.2], [T + 250_000, 2004.0, 2004.2], [T + 350_000, 2002.0, 2002.2], [T + 400_000, 2001.0, 2001.2]],
}), [logical({
  id: "1008", direction: "buy", open: T, close: T + 400_000, deals: [d("71", "in"), d("72", "out")],
  risk: { sl_at_entry: 1995, tp_at_entry: 2010, sl_at_entry_source: "order", no_sl_at_entry: false, sl_set_seconds_after_entry: null, final_sl: 2001, final_tp: 2010, initial_risk_points: 500 },
  events: [
    { time_msc: T + 100_000, old_sl: 1995, new_sl: 1998, old_tp: 2010, new_tp: 2010, bid: 2001.0, ask: 2001.2, source: "live" },
    { time_msc: T + 250_000, old_sl: 1998, new_sl: 2001, old_tp: 2010, new_tp: 2010, bid: 2004.0, ask: 2004.2, source: "live" },
  ],
  excursion: exc("bid", { mae: [20, 1999.8, T], mfe: [500, 2005.0, T + 200_000], money: [2, 50], count: 6, gap: 100_000,
    segments: [seg(T, T + 400_000, 2000.0, 0.1, 20, 500)] }),
  totals: T0(9),
})]);

// ---------------------------------------------------------------- F09
add("F09", "No SL at entry, SL added 45.5 s later", [
  "Sell 1.00 EURUSD at 1.08500 with NO SL (opened from mobile). Live event at T+45.5s sets SL 1.08700.",
  "sl_at_entry = 1.08700 from 'live', no_sl_at_entry = true, sl_set_seconds_after_entry = 45.5. Initial risk 1.08700 − 1.08500 → 200 points.",
  "Max ask 1.08620 (T+200s) → MAE 120. Min ask 1.08310 (T+400s) → MFE 190. Money 120.00 / 190.00.",
  "Net 150.00 − 7.00 − 1.20 (swap) = 141.80.",
], input({
  symbol: EUR,
  deals: [deal("1009", "81", "in", "sell", T, 1.085, 1.0, { commission: -3.5, reason: "mobile" }), deal("1009", "82", "out", "buy", T + 600_000, 1.0835, 1.0, { commission: -3.5, swap: -1.2, profit: 150, sl: 1.087 })],
  live_events: [{ time_msc: T + 45_500, old_sl: null, new_sl: 1.087, old_tp: null, new_tp: null, bid: 1.08512, ask: 1.08519, source: "live" }],
  ticks: [[T, 1.0849, 1.085], [T + 45_500, 1.08512, 1.08519], [T + 200_000, 1.0861, 1.0862], [T + 400_000, 1.083, 1.0831], [T + 600_000, 1.0834, 1.0835]],
}), [logical({
  id: "1009", direction: "sell", open: T, close: T + 600_000, deals: [d("81", "in"), d("82", "out")],
  risk: { sl_at_entry: 1.087, tp_at_entry: null, sl_at_entry_source: "live", no_sl_at_entry: true, sl_set_seconds_after_entry: 45.5, final_sl: 1.087, final_tp: null, initial_risk_points: 200 },
  events: [{ time_msc: T + 45_500, old_sl: null, new_sl: 1.087, old_tp: null, new_tp: null, bid: 1.08512, ask: 1.08519, source: "live" }],
  excursion: exc("ask", { mae: [120, 1.0862, T + 200_000], mfe: [190, 1.0831, T + 400_000], money: [120, 190], count: 5, gap: 200_000,
    segments: [seg(T, T + 600_000, 1.085, 1.0, 120, 190)] }),
  totals: { gross_profit: 150, commission: -7, swap: -1.2, fee: 0, net_profit: 141.8 },
})]);

// ---------------------------------------------------------------- F10
add("F10", "Weekend gap (market closed: still 'tick')", [
  "Buy 0.10 at 2000.00 on the last trading evening; closed at 2008.00 two days later.",
  "The 172 800 000 ms weekend gap has NO M1 bar fully inside it (the market was closed), so it does not count as missing data: precision 'tick'.",
  "Min bid 1998.00 (T+300s) → MAE 200. Max bid 2010.00 (Monday gap-up) → MFE 1000. Money 20.00 / 100.00.",
  "The trade spans three server days → three daily chunks, split at server midnight. Net 80.00 − 2.50 swap = 77.50.",
], input({
  deals: [deal("1010", "91", "in", "buy", T, 2000.0, 0.1), deal("1010", "92", "out", "sell", T + 173_520_000, 2008.0, 0.1, { profit: 80, swap: -2.5 })],
  ticks: [[T, 1999.8, 2000.0], [T + 300_000, 1998.0, 1998.2], [T + 600_000, 1999.0, 1999.2], [T + 173_400_000, 2010.0, 2010.3], [T + 173_520_000, 2008.0, 2008.3]],
  bars: [[T, 2000.0, 1999.7, 20], [T + 300_000, 1998.5, 1998.0, 20], [T + 600_000, 1999.2, 1999.0, 20], [T + 173_400_000, 2010.2, 2009.5, 30], [T + 173_460_000, 2009.8, 2008.5, 30], [T + 173_520_000, 2008.4, 2007.9, 30]],
}), [logical({
  id: "1010", direction: "buy", open: T, close: T + 173_520_000, deals: [d("91", "in"), d("92", "out")],
  chunks: [[T, D0 + 86_399_999], [D0 + 86_400_000, D0 + 172_799_999], [D0 + 172_800_000, T + 173_520_000]],
  excursion: exc("bid", { mae: [200, 1998.0, T + 300_000], mfe: [1000, 2010.0, T + 173_400_000], money: [20, 100], count: 5, gap: 172_800_000,
    segments: [seg(T, T + 173_520_000, 2000.0, 0.1, 200, 1000)] }),
  totals: { gross_profit: 80, commission: 0, swap: -2.5, fee: 0, net_profit: 77.5 },
})]);

// ---------------------------------------------------------------- F11
add("F11", "Netting reversal", [
  "Netting. Buy 1.00 at 1.10000 (T). Reversal: sell 2.00 at 1.10100 (T+600s, commission −7.00, profit 100.00). Close: buy 1.00 at 1.10050 (T+1200s).",
  "Reversal split (SPEC §13): closing part 1.00 lot gets profit 100.00 and commission −7.00 × 1/2 = −3.50; opening part 1.00 lot gets profit 0 and commission −7.00 − (−3.50) = −3.50.",
  "Logical '9001' (buy, T → T+600s): min bid 1.09950 → MAE 50; max bid 1.10150 → MFE 150. Net 100.00 − 7.00 = 93.00.",
  "Logical '9001:1' (sell, T+600s → T+1200s, entry 1.10100): max ask 1.10130 → MAE 30; min ask 1.10030 → MFE 70. Net 50.00 − 7.00 = 43.00.",
  "The reversal deal's SL/TP belongs to the new order, so it is not used as the first trade's final SL/TP.",
], input({
  symbol: EUR, margin_mode: "netting",
  deals: [
    deal("9001", "9101", "in", "buy", T, 1.1, 1.0, { commission: -3.5 }),
    deal("9001", "9102", "inout", "sell", T + 600_000, 1.101, 2.0, { commission: -7, profit: 100 }),
    deal("9001", "9103", "out", "buy", T + 1_200_000, 1.1005, 1.0, { commission: -3.5, profit: 50 }),
  ],
  ticks: [[T, 1.0999, 1.1], [T + 200_000, 1.0995, 1.0996], [T + 400_000, 1.1015, 1.1016], [T + 600_000, 1.1009, 1.101], [T + 800_000, 1.1012, 1.1013], [T + 1_000_000, 1.1002, 1.1003], [T + 1_200_000, 1.1004, 1.1005]],
}), [
  logical({
    id: "9001", index: 0, direction: "buy", open: T, close: T + 600_000,
    deals: [d("9101", "in"), d("9102", "inout", { part: "closing", volume: 1, commission: -3.5, swap: 0, fee: 0, profit: 100 })],
    excursion: exc("bid", { mae: [50, 1.0995, T + 200_000], mfe: [150, 1.1015, T + 400_000], money: [50, 150], count: 4, gap: 200_000,
      segments: [seg(T, T + 600_000, 1.1, 1.0, 50, 150)] }),
    totals: { gross_profit: 100, commission: -7, swap: 0, fee: 0, net_profit: 93 },
  }),
  logical({
    id: "9001:1", index: 1, direction: "sell", open: T + 600_000, close: T + 1_200_000,
    deals: [d("9102", "inout", { part: "opening", volume: 1, commission: -3.5, swap: 0, fee: 0, profit: 0 }), d("9103", "out")],
    excursion: exc("ask", { mae: [30, 1.1013, T + 800_000], mfe: [70, 1.1003, T + 1_000_000], money: [30, 70], count: 4, gap: 200_000,
      segments: [seg(T + 600_000, T + 1_200_000, 1.101, 1.0, 30, 70)] }),
    totals: { gross_profit: 50, commission: -7, swap: 0, fee: 0, net_profit: 43 },
  }),
]);

// ---------------------------------------------------------------- F12
add("F12", "Zero adverse movement", [
  "Buy 0.10 at 2000.00 (a limit fill); the lowest bid afterwards is 2000.10, above the entry.",
  "MAE = max(0, 2000.00 − 2000.10) = 0 points — a REAL zero, not unknown. MAE price/time are still the least favourable quote: 2000.10 at T.",
  "Max bid 2004.00 → MFE 400. Money 0.00 / 40.00.",
], input({
  deals: [deal("1012", "121", "in", "buy", T, 2000.0, 0.1), deal("1012", "122", "out", "sell", T + 200_000, 2004.0, 0.1, { profit: 40 })],
  ticks: [[T, 2000.1, 2000.3], [T + 100_000, 2002.0, 2002.2], [T + 200_000, 2004.0, 2004.2]],
}), [logical({
  id: "1012", direction: "buy", open: T, close: T + 200_000, deals: [d("121", "in"), d("122", "out")],
  excursion: exc("bid", { mae: [0, 2000.1, T], mfe: [400, 2004.0, T + 200_000], money: [0, 40], count: 3, gap: 100_000,
    segments: [seg(T, T + 200_000, 2000.0, 0.1, 0, 400)] }),
  totals: T0(40),
})]);

// ---------------------------------------------------------------- F13
add("F13", "Single entry: segment result equals the simple calculation", [
  "Buy 0.30 at 2000.15 (a non-round entry), closed at 2001.00.",
  "Simple calculation: MAE = 2000.15 − min bid 1998.37 = 1.78 → 178 points; MFE = max bid 2003.42 − 2000.15 = 3.27 → 327 points.",
  "Exactly one segment, so the segment result must equal the simple result (the test also checks this directly).",
  "Money 178 × 0.30 = 53.40; 327 × 0.30 = 98.10.",
], input({
  deals: [deal("1013", "131", "in", "buy", T, 2000.15, 0.3), deal("1013", "132", "out", "sell", T + 250_000, 2001.0, 0.3, { profit: 25.5 })],
  ticks: [[T, 1999.95, 2000.15], [T + 50_000, 1998.37, 1998.57], [T + 150_000, 2003.42, 2003.62], [T + 250_000, 2001.0, 2001.2]],
}), [logical({
  id: "1013", direction: "buy", open: T, close: T + 250_000, deals: [d("131", "in"), d("132", "out")],
  excursion: exc("bid", { mae: [178, 1998.37, T + 50_000], mfe: [327, 2003.42, T + 150_000], money: [53.4, 98.1], count: 4, gap: 100_000,
    segments: [seg(T, T + 250_000, 2000.15, 0.3, 178, 327)] }),
  totals: T0(25.5),
})]);

// ---------------------------------------------------------------- F14
{
  const open = D0 + 79_200_000; // 22:00 on day 0
  const close = D0 + 183_600_000; // 03:00 on day 2
  const ticks = [];
  for (let i = 0; i <= 348; i++) {
    const t = open + i * 300_000;
    if (i === 50) ticks.push([t, 1996.0, 1996.3]);
    else if (i === 300) ticks.push([t, 2012.0, 2012.3]);
    else ticks.push([t, 2001.0, 2001.3]);
  }
  add("F14", "Multi-day trade (daily chunking)", [
    "Buy 0.50 at 2001.30 at 22:00 on day 0; closed at 2001.00 at 03:00 on day 2. 349 ticks, one every 5 minutes exactly (never a gap > 5 minutes). Bid is 2001.00 except tick #50 (1996.00) and tick #300 (2012.00).",
    "Chunks split at server midnight: [22:00, 23:59:59.999], [day 1 00:00, 23:59:59.999], [day 2 00:00, 03:00]. Tick #24 sits exactly on the first midnight and must be counted once (349 ticks total).",
    "MAE = 2001.30 − 1996.00 = 5.30 → 530 points (tick #50 = open + 15 000 000 ms). MFE = 2012.00 − 2001.30 = 10.70 → 1070 points (tick #300 = open + 90 000 000 ms).",
    "Money 530 × 0.5 = 265.00; 1070 × 0.5 = 535.00. Net −15.00 − 6.00 swap = −21.00.",
  ], input({
    deals: [deal("1014", "141", "in", "buy", open, 2001.3, 0.5), deal("1014", "142", "out", "sell", close, 2001.0, 0.5, { profit: -15, swap: -6 })],
    ticks,
  }), [logical({
    id: "1014", direction: "buy", open, close, deals: [d("141", "in"), d("142", "out")],
    chunks: [[open, D0 + 86_399_999], [D0 + 86_400_000, D0 + 172_799_999], [D0 + 172_800_000, close]],
    excursion: exc("bid", { mae: [530, 1996.0, open + 15_000_000], mfe: [1070, 2012.0, open + 90_000_000], money: [265, 535], count: 349, gap: 300_000,
      segments: [seg(open, close, 2001.3, 0.5, 530, 1070)] }),
    totals: { gross_profit: -15, commission: 0, swap: -6, fee: 0, net_profit: -21 },
  })]);
}

// ---------------------------------------------------------------- F15
add("F15", "M1 fallback (sell), including post-exit on M1", [
  "Tick retrieval failed; M1 bars are used. Sell 0.10 at 2000.00 at T+30s, SL 2002.00, TP 1997.00; bought back at 1998.50 at T+150s.",
  "Bars used: the full minutes T, T+60s, T+120s (the entry and exit minutes are included in full → an estimate/upper bound). Ask ≈ bar price + spread × 0.01.",
  "Ask highs: 2001.00+0.20 = 2001.20, 2000.50+0.25 = 2000.75, 1999.20+0.30 = 1999.50 → MAE = 2001.20 − 2000.00 → 120 points at bar T.",
  "Ask lows: 1999.20, 1997.80+0.25 = 1998.05, 1998.30, exit fill 1998.50 → MFE = 2000.00 − 1998.05 → 195 points at bar T+60s. Money 12.00 / 19.50.",
  "Post-exit (from T+150.001s) uses bars overlapping each window. 15 min: ask lows 1998.30, 1996.80, 1999.30, 1998.30 → best 1996.80 (bar T+180s), TP 1997 crossed there; ask highs max 2002.40 (bar T+300s), SL 2002 crossed there → first hit TP.",
  "60 and 240 min add bar T+1200s (ask high 2003.30 → worst 2003.30).",
], input({
  deals: [deal("1015", "151", "in", "sell", T + 30_000, 2000.0, 0.1, { sl: 2002, tp: 1997 }), deal("1015", "152", "out", "buy", T + 150_000, 1998.5, 0.1, { profit: 15, sl: 2002, tp: 1997 })],
  ticks_status: "failed", ticks: [],
  bars: [[T - 60_000, 2000.8, 1999.5, 20], [T, 2001.0, 1999.0, 20], [T + 60_000, 2000.5, 1997.8, 25], [T + 120_000, 1999.2, 1998.0, 30], [T + 180_000, 1998.6, 1996.5, 30], [T + 300_000, 2002.1, 1999.0, 30], [T + 600_000, 1999.0, 1998.0, 30], [T + 1_200_000, 2003.0, 2001.0, 30]],
  post_exit: { requested: true, ticks_status: "failed" },
}), [logical({
  id: "1015", direction: "sell", open: T + 30_000, close: T + 150_000, deals: [d("151", "in"), d("152", "out")],
  risk: { sl_at_entry: 2002, tp_at_entry: 1997, sl_at_entry_source: "order", no_sl_at_entry: false, sl_set_seconds_after_entry: null, final_sl: 2002, final_tp: 1997, initial_risk_points: 200 },
  excursion: exc("ask", { precision: "m1_estimated", mae: [120, 2001.2, T], mfe: [195, 1998.05, T + 60_000], money: [12, 19.5], count: 0, gap: null,
    segments: [seg(T + 30_000, T + 150_000, 2000.0, 0.1, 120, 195)] }),
  totals: T0(15),
  post_exit: {
    reference_price: 1998.5, price_side: "ask",
    windows: [
      { minutes: 15, from_msc: T + 150_001, to_msc: T + 1_050_000, precision: "m1_estimated", tick_count: 0, best_price: 1996.8, best_time_msc: T + 180_000, worst_price: 2002.4, worst_time_msc: T + 300_000, tp_level: 1997, sl_level: 2002, tp_would_hit: "yes", tp_hit_time_msc: T + 180_000, sl_would_hit: "yes", sl_hit_time_msc: T + 300_000, first_hit: "tp" },
      { minutes: 60, from_msc: T + 150_001, to_msc: T + 3_750_000, precision: "m1_estimated", tick_count: 0, best_price: 1996.8, best_time_msc: T + 180_000, worst_price: 2003.3, worst_time_msc: T + 1_200_000, tp_level: 1997, sl_level: 2002, tp_would_hit: "yes", tp_hit_time_msc: T + 180_000, sl_would_hit: "yes", sl_hit_time_msc: T + 300_000, first_hit: "tp" },
      { minutes: 240, from_msc: T + 150_001, to_msc: T + 14_550_000, precision: "m1_estimated", tick_count: 0, best_price: 1996.8, best_time_msc: T + 180_000, worst_price: 2003.3, worst_time_msc: T + 1_200_000, tp_level: 1997, sl_level: 2002, tp_would_hit: "yes", tp_hit_time_msc: T + 180_000, sl_would_hit: "yes", sl_hit_time_msc: T + 300_000, first_hit: "tp" },
    ],
  },
})]);

// ---------------------------------------------------------------- F16
add("F16", "Exit slippage beyond the last tick (D-SPEC-1)", [
  "Buy 0.10 at 2000.00, SL 1999.00. The lowest bid tick touches 1999.00, but the stop fills at 1998.80 (slippage).",
  "Exit fills count as observations (approved D-SPEC-1 option B): MAE = 2000.00 − 1998.80 = 1.20 → 120 points at T+100s. Ticks alone would give only 100.",
  "MFE: max bid 2000.50 → 50 points. Money 12.00 / 5.00. Initial risk 100 points.",
], input({
  deals: [deal("1016", "161", "in", "buy", T, 2000.0, 0.1, { sl: 1999 }), deal("1016", "162", "out", "sell", T + 100_000, 1998.8, 0.1, { profit: -12, reason: "sl", sl: 1999 })],
  ticks: [[T, 1999.8, 2000.0], [T + 50_000, 2000.5, 2000.7], [T + 100_000, 1999.0, 1999.2]],
}), [logical({
  id: "1016", direction: "buy", open: T, close: T + 100_000, deals: [d("161", "in"), d("162", "out")],
  risk: { sl_at_entry: 1999, tp_at_entry: null, sl_at_entry_source: "order", no_sl_at_entry: false, sl_set_seconds_after_entry: null, final_sl: 1999, final_tp: null, initial_risk_points: 100 },
  excursion: exc("bid", { mae: [120, 1998.8, T + 100_000], mfe: [50, 2000.5, T + 50_000], money: [12, 5], count: 3, gap: 50_000,
    segments: [seg(T, T + 100_000, 2000.0, 0.1, 120, 50)] }),
  totals: T0(-12),
})]);

// ---------------------------------------------------------------- F17
add("F17", "Post-exit continuation (ticks)", [
  "Buy 0.10 at 2000.00, SL 1995.00, TP 2006.00; closed manually at 2003.00 at T+300s. Post-exit windows start at T+300.001s (the exit millisecond is excluded).",
  "15 min (to T+1200s): bids 2004.00, 2002.00, 2001.50 → best 2004.00 (T+600s), worst 2001.50 (T+1200s, exactly on the boundary, included). TP/SL not reached → first hit 'neither'.",
  "60 min (to T+3900s): adds 2006.10 (T+2400s, TP 2006 reached) and 2005.00 → best 2006.10, TP yes at T+2400s, first hit TP.",
  "240 min (to T+14700s): adds 1994.50 (T+6000s, SL 1995 reached) and 1996.00 at exactly T+14700s. The tick at T+14700.001s is outside and excluded. Worst 1994.50; SL yes at T+6000s; first hit still TP.",
  "Gaps longer than 5 minutes exist, but no M1 bar lies fully inside any of them → precision 'tick'.",
], input({
  deals: [deal("1017", "171", "in", "buy", T, 2000.0, 0.1, { sl: 1995, tp: 2006 }), deal("1017", "172", "out", "sell", T + 300_000, 2003.0, 0.1, { profit: 30, sl: 1995, tp: 2006 })],
  ticks: [[T, 1999.8, 2000.0], [T + 150_000, 2001.0, 2001.2], [T + 300_000, 2003.0, 2003.2], [T + 600_000, 2004.0, 2004.2], [T + 900_000, 2002.0, 2002.2], [T + 1_200_000, 2001.5, 2001.7], [T + 2_400_000, 2006.1, 2006.3], [T + 3_900_000, 2005.0, 2005.2], [T + 6_000_000, 1994.5, 1994.7], [T + 14_700_000, 1996.0, 1996.2], [T + 14_700_001, 2050.0, 2050.2]],
  bars: [[T, 2000.0, 1999.8, 20], [T + 120_000, 2001.2, 2001.0, 20], [T + 300_000, 2003.1, 2003.0, 20], [T + 600_000, 2004.1, 2004.0, 20], [T + 900_000, 2002.1, 2002.0, 20], [T + 1_200_000, 2001.6, 2001.5, 20], [T + 2_400_000, 2006.2, 2006.1, 20], [T + 3_900_000, 2005.1, 2005.0, 20], [T + 6_000_000, 1994.6, 1994.5, 20], [T + 14_700_000, 2050.1, 1996.0, 20]],
  post_exit: { requested: true, ticks_status: "ok" },
}), [logical({
  id: "1017", direction: "buy", open: T, close: T + 300_000, deals: [d("171", "in"), d("172", "out")],
  risk: { sl_at_entry: 1995, tp_at_entry: 2006, sl_at_entry_source: "order", no_sl_at_entry: false, sl_set_seconds_after_entry: null, final_sl: 1995, final_tp: 2006, initial_risk_points: 500 },
  excursion: exc("bid", { mae: [20, 1999.8, T], mfe: [300, 2003.0, T + 300_000], money: [2, 30], count: 3, gap: 150_000,
    segments: [seg(T, T + 300_000, 2000.0, 0.1, 20, 300)] }),
  totals: T0(30),
  post_exit: {
    reference_price: 2003.0, price_side: "bid",
    windows: [
      { minutes: 15, from_msc: T + 300_001, to_msc: T + 1_200_000, precision: "tick", tick_count: 3, best_price: 2004.0, best_time_msc: T + 600_000, worst_price: 2001.5, worst_time_msc: T + 1_200_000, tp_level: 2006, sl_level: 1995, tp_would_hit: "no", tp_hit_time_msc: null, sl_would_hit: "no", sl_hit_time_msc: null, first_hit: "neither" },
      { minutes: 60, from_msc: T + 300_001, to_msc: T + 3_900_000, precision: "tick", tick_count: 5, best_price: 2006.1, best_time_msc: T + 2_400_000, worst_price: 2001.5, worst_time_msc: T + 1_200_000, tp_level: 2006, sl_level: 1995, tp_would_hit: "yes", tp_hit_time_msc: T + 2_400_000, sl_would_hit: "no", sl_hit_time_msc: null, first_hit: "tp" },
      { minutes: 240, from_msc: T + 300_001, to_msc: T + 14_700_000, precision: "tick", tick_count: 7, best_price: 2006.1, best_time_msc: T + 2_400_000, worst_price: 1994.5, worst_time_msc: T + 6_000_000, tp_level: 2006, sl_level: 1995, tp_would_hit: "yes", tp_hit_time_msc: T + 2_400_000, sl_would_hit: "yes", sl_hit_time_msc: T + 6_000_000, first_hit: "tp" },
    ],
  },
})]);

// ---------------------------------------------------------------- F18
add("F18", "Missing ticks while the market was open → 'tick_with_gaps'", [
  "Buy 0.10 at 2000.00; ticks at T, T+100s and T+700s only. The 600000 ms gap contains an M1 bar at T+300s that lies fully inside it, so the market traded there and local ticks are missing → 'tick_with_gaps'.",
  "The bar at T+660s overlaps the gap's end and does not by itself prove missing ticks; the bar at T+300s does.",
  "The values still come from ticks (MAE 20, MFE 200); the bar's low 1990.00 is NOT used. Money 2.00 / 20.00.",
], input({
  deals: [deal("1018", "181", "in", "buy", T, 2000.0, 0.1), deal("1018", "182", "out", "sell", T + 700_000, 2002.0, 0.1, { profit: 20 })],
  ticks: [[T, 1999.8, 2000.0], [T + 100_000, 2001.0, 2001.2], [T + 700_000, 2002.0, 2002.2]],
  bars: [[T, 2000.1, 1999.7, 20], [T + 60_000, 2001.1, 2000.9, 20], [T + 300_000, 1992.0, 1990.0, 20], [T + 660_000, 2002.1, 2001.9, 20]],
}), [logical({
  id: "1018", direction: "buy", open: T, close: T + 700_000, deals: [d("181", "in"), d("182", "out")],
  excursion: exc("bid", { precision: "tick_with_gaps", mae: [20, 1999.8, T], mfe: [200, 2002.0, T + 700_000], money: [2, 20], count: 3, gap: 600_000,
    segments: [seg(T, T + 700_000, 2000.0, 0.1, 20, 200)] }),
  totals: T0(20),
})]);

// ---------------------------------------------------------------- F19
add("F19", "No price data at all → 'unavailable' (null, never 0)", [
  "Ticks AND M1 bars both failed. Every excursion number is null (unknown), tick_count 0. The segment structure (time range, entry, lots) is still known.",
  "Post-exit: TP 2005.00 was set but cannot be checked → 'unknown' (not 'no'); no SL → 'not_applicable'; first hit 'unknown'.",
], input({
  deals: [deal("1019", "191", "in", "buy", T, 2000.0, 0.1, { tp: 2005 }), deal("1019", "192", "out", "sell", T + 60_000, 2001.0, 0.1, { profit: 10, tp: 2005 })],
  ticks_status: "failed", bars_status: "failed",
  post_exit: { requested: true, ticks_status: "failed" },
}), [logical({
  id: "1019", direction: "buy", open: T, close: T + 60_000, deals: [d("191", "in"), d("192", "out")],
  risk: { sl_at_entry: null, tp_at_entry: 2005, sl_at_entry_source: null, no_sl_at_entry: true, sl_set_seconds_after_entry: null, final_sl: null, final_tp: 2005, initial_risk_points: null },
  excursion: {
    precision: "unavailable", price_side: "bid", mae_points: null, mae_price: null, mae_time_msc: null, mfe_points: null, mfe_price: null, mfe_time_msc: null,
    mae_money_derived: null, mfe_money_derived: null, tick_count: 0, longest_gap_ms: null, segments: [seg(T, T + 60_000, 2000.0, 0.1, null, null)],
  },
  totals: T0(10),
  post_exit: {
    reference_price: 2001.0, price_side: "bid",
    windows: [15, 60, 240].map((m) => ({
      minutes: m, from_msc: T + 60_001, to_msc: T + 60_000 + m * 60_000, precision: "unavailable", tick_count: 0,
      best_price: null, best_time_msc: null, worst_price: null, worst_time_msc: null, tp_level: 2005, sl_level: null,
      tp_would_hit: "unknown", tp_hit_time_msc: null, sl_would_hit: "not_applicable", sl_hit_time_msc: null, first_hit: "unknown",
    })),
  },
})]);

// ---------------------------------------------------------------- F20
add("F20", "Close by an opposite position (out_by)", [
  "Hedging. Buy 0.10 at 2000.00 closed by an opposite position (DEAL_ENTRY_OUT_BY) at 2003.00 — the opposite position's open price.",
  "The out_by fill counts as an exit observation (D-SPEC-1): max bid = max(2002.80 tick, 2003.00 fill) = 2003.00 → MFE 300 at T+120s, consistent with the realized 30.00 profit.",
  "MAE: min bid 1999.80 at T → 20. Money 2.00 / 30.00.",
], input({
  deals: [deal("1020", "201", "in", "buy", T, 2000.0, 0.1), deal("1020", "202", "out_by", "sell", T + 120_000, 2003.0, 0.1, { profit: 30 })],
  ticks: [[T, 1999.8, 2000.0], [T + 60_000, 2002.5, 2002.7], [T + 120_000, 2002.8, 2003.0]],
}), [logical({
  id: "1020", direction: "buy", open: T, close: T + 120_000, deals: [d("201", "in"), d("202", "out_by")],
  excursion: exc("bid", { mae: [20, 1999.8, T], mfe: [300, 2003.0, T + 120_000], money: [2, 30], count: 3, gap: 60_000,
    segments: [seg(T, T + 120_000, 2000.0, 0.1, 20, 300)] }),
  totals: T0(30),
})]);

// ---------------------------------------------------------------- F21
add("F21", "M1 post-exit: TP and SL in the same bar → first hit 'ambiguous'", [
  "Buy 0.10 at 2000.00, SL 1990.00, TP 2010.00; closed at 2001.00 at T+120s. Ticks failed → M1.",
  "Excursion bars T, T+60s, T+120s: min low 1999.50 (bar T) → MAE 50; max high 2001.50 (bar T+60s) → MFE 150. Money 5.00 / 15.00.",
  "Post-exit: the bar at T+600s has high 2011.00 (≥ TP 2010) AND low 1989.00 (≤ SL 1990). Both levels are crossed inside one minute and the order within the bar is unknown → TP yes, SL yes, first hit 'ambiguous' (never a guess).",
], input({
  deals: [deal("1021", "211", "in", "buy", T, 2000.0, 0.1, { sl: 1990, tp: 2010 }), deal("1021", "212", "out", "sell", T + 120_000, 2001.0, 0.1, { profit: 10, sl: 1990, tp: 2010 })],
  ticks_status: "failed", ticks: [],
  bars: [[T, 2001.0, 1999.5, 20], [T + 60_000, 2001.5, 2000.5, 20], [T + 120_000, 2001.2, 2000.8, 20], [T + 600_000, 2011.0, 1989.0, 20]],
  post_exit: { requested: true, ticks_status: "failed" },
}), [logical({
  id: "1021", direction: "buy", open: T, close: T + 120_000, deals: [d("211", "in"), d("212", "out")],
  risk: { sl_at_entry: 1990, tp_at_entry: 2010, sl_at_entry_source: "order", no_sl_at_entry: false, sl_set_seconds_after_entry: null, final_sl: 1990, final_tp: 2010, initial_risk_points: 1000 },
  excursion: exc("bid", { precision: "m1_estimated", mae: [50, 1999.5, T], mfe: [150, 2001.5, T + 60_000], money: [5, 15], count: 0, gap: null,
    segments: [seg(T, T + 120_000, 2000.0, 0.1, 50, 150)] }),
  totals: T0(10),
  post_exit: {
    reference_price: 2001.0, price_side: "bid",
    windows: [15, 60, 240].map((m) => ({
      minutes: m, from_msc: T + 120_001, to_msc: T + 120_000 + m * 60_000, precision: "m1_estimated", tick_count: 0,
      best_price: 2011.0, best_time_msc: T + 600_000, worst_price: 1989.0, worst_time_msc: T + 600_000, tp_level: 2010, sl_level: 1990,
      tp_would_hit: "yes", tp_hit_time_msc: T + 600_000, sl_would_hit: "yes", sl_hit_time_msc: T + 600_000, first_hit: "ambiguous",
    })),
  },
})]);

for (const c of cases) {
  const file = path.join(outDir, `${c.id}.json`);
  writeFileSync(file, JSON.stringify(c, null, 1) + "\n");
}
console.log(`wrote ${cases.length} cases to ${outDir}`);
