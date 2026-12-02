/**
 * TradeMemory Expert — the numbers shown in the dashboard table (E1).
 *
 * One table row per position record (src/schema.ts). The MQL5 twin is
 * mql5/Include/TradeMemoryExpert/Rows.mqh; both must give identical rows
 * for every fixture (tests/rows.test.ts + the MT5 test script).
 *
 * Rules (docs/SPEC.md §18):
 *  - Every value is either computed from recorded data or null (shown
 *    blank). Nothing is guessed, nothing unknown becomes 0.
 *  - pip values exist only for symbols the trader configured a pip size
 *    for (input "Pip sizes"); otherwise null. No pip table is built in.
 *  - Each value is rounded once, here, to the precision it is displayed
 *    with, so the TypeScript and MQL5 tables are identical.
 *  - Same operation order as Rows.mqh (IEEE-754 doubles in both).
 */
import type { PositionRecord } from "./schema.ts";
import type { LeftEnd } from "./rebuild.ts";
import { roundHalfAway } from "./rebuild.ts";

export const ROW_FORMULA_VERSION = "v2-rows";

export type PipSizes = Record<string, number>;

/** Parses the "Pip sizes" input, e.g. "XAUUSD=0.1; EURUSD=0.0001".
 * Malformed entries are reported, never guessed. */
export function parsePipSizes(text: string): { sizes: PipSizes; invalid: string[] } {
  const sizes: PipSizes = {};
  const invalid: string[] = [];
  for (const raw of text.split(";")) {
    const entry = raw.trim();
    if (entry === "") continue;
    const eq = entry.indexOf("=");
    const symbol = eq > 0 ? entry.slice(0, eq).trim() : "";
    const value = eq > 0 ? Number(entry.slice(eq + 1).trim()) : NaN;
    if (symbol === "" || !Number.isFinite(value) || value <= 0) invalid.push(entry);
    else sizes[symbol] = value;
  }
  return { sizes, invalid };
}

export type Row = {
  logical_position_id: string;
  symbol: string;
  direction: "buy" | "sell";
  revision: number;
  open_server_msc: number;
  close_server_msc: number;
  duration_minutes: number;
  lots: number;
  entry_vwap: number;
  exit_vwap: number;
  /** Trading result before costs (founder decision, 1 Dec 2026): the table
   * shows this as "P/L", and the costs as their own columns. */
  gross_profit: number;
  commission: number;
  swap: number;
  fee: number;
  /** Kept in the data for completeness; not shown in the table. */
  net_profit: number;
  realized_points: number;
  realized_pips: number | null;
  mae_points: number | null;
  mae_money_derived: number | null;
  mae_pips: number | null;
  mae_minutes: number | null;
  mfe_points: number | null;
  mfe_money_derived: number | null;
  mfe_pips: number | null;
  mfe_minutes: number | null;
  exit_efficiency_pct: number | null;
  r_multiple: number | null;
  sl_at_entry: number | null;
  tp_at_entry: number | null;
  final_sl: number | null;
  final_tp: number | null;
  sl_tp_changes: number;
  precision: PositionRecord["excursion"]["precision"];
  management_data_complete: boolean;
  post_exit_available: boolean;
  /** Profit left on the table (SPEC §7.1, v2-rows). Null before revision 2,
   * with no SL at close, or with no price data. */
  left_points: number | null;
  left_pips: number | null;
  left_money_derived: number | null;
  /** How the 24 h search ended; null before revision 2. */
  left_end: LeftEnd | null;
};

function pips(points: number | null, point: number, pip: number | undefined): number | null {
  if (points === null || pip === undefined) return null;
  return roundHalfAway((points * point) / pip, 1);
}

/** Minutes from the open to a moment. With M1 data the moment is a bar's
 * open time and can lie before the entry inside the same minute: that is
 * shown as 0, not as a negative time. */
function minutesAfter(open: number, t: number | null): number | null {
  if (t === null) return null;
  const d = t - open;
  return roundHalfAway((d > 0 ? d : 0) / 60000, 1);
}

export function rowFromRecord(rec: PositionRecord, pipSizes: PipSizes): Row {
  const point = rec.symbol.point;
  const pip = pipSizes[rec.symbol.raw];
  const off = rec.server_utc_offset_sec * 1000;

  // Volume-weighted entry and exit over this logical trade's parts.
  let inVol = 0;
  let inPx = 0;
  let outVol = 0;
  let outPx = 0;
  for (const d of rec.deals) {
    const opening = d.entry === "in" || (d.entry === "inout" && d.attribution?.part === "opening");
    const vol = d.attribution !== null ? d.attribution.volume : d.volume;
    if (opening) {
      inVol += vol;
      inPx += vol * d.price;
    } else {
      outVol += vol;
      outPx += vol * d.price;
    }
  }
  const entry = inPx / inVol;
  const exit = outPx / outVol;
  const diff = rec.direction === "buy" ? exit - entry : entry - exit;
  const realized = roundHalfAway(diff / point, 0);

  const ex = rec.excursion;
  const maePts = ex.mae_points;
  const mfePts = ex.mfe_points;
  const risk = rec.risk.initial_risk_points;
  const left = rec.post_exit !== null ? rec.post_exit.left_on_table : null;

  return {
    logical_position_id: rec.logical_position_id,
    symbol: rec.symbol.raw,
    direction: rec.direction,
    revision: rec.revision,
    open_server_msc: rec.open_time_msc + off,
    close_server_msc: rec.close_time_msc + off,
    duration_minutes: roundHalfAway((rec.close_time_msc - rec.open_time_msc) / 60000, 1),
    lots: roundHalfAway(inVol, 8),
    entry_vwap: roundHalfAway(entry, rec.symbol.digits + 3),
    exit_vwap: roundHalfAway(exit, rec.symbol.digits + 3),
    gross_profit: rec.totals.gross_profit,
    commission: rec.totals.commission,
    swap: rec.totals.swap,
    fee: rec.totals.fee,
    net_profit: rec.totals.net_profit,
    realized_points: realized,
    realized_pips: pips(realized, point, pip),
    mae_points: maePts,
    mae_money_derived: ex.mae_money_derived,
    mae_pips: pips(maePts, point, pip),
    mae_minutes: minutesAfter(rec.open_time_msc, ex.mae_time_msc),
    mfe_points: mfePts,
    mfe_money_derived: ex.mfe_money_derived,
    mfe_pips: pips(mfePts, point, pip),
    mfe_minutes: minutesAfter(rec.open_time_msc, ex.mfe_time_msc),
    exit_efficiency_pct: realized > 0 && mfePts !== null && mfePts > 0 ? roundHalfAway((realized / mfePts) * 100, 1) : null,
    r_multiple: risk !== null ? roundHalfAway(realized / risk, 2) : null,
    sl_at_entry: rec.risk.sl_at_entry,
    tp_at_entry: rec.risk.tp_at_entry,
    final_sl: rec.risk.final_sl,
    final_tp: rec.risk.final_tp,
    sl_tp_changes: rec.sl_tp_events.length,
    precision: ex.precision,
    management_data_complete: rec.completeness.management_data_complete,
    post_exit_available: rec.post_exit !== null,
    left_points: left !== null ? left.points : null,
    left_pips: pips(left !== null ? left.points : null, point, pip),
    left_money_derived: left !== null ? left.money_derived : null,
    left_end: left !== null ? left.end : null,
  };
}
