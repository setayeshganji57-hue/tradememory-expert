/**
 * TradeMemory MT5 Connector — TypeScript reference calculator (C1).
 *
 * The deterministic reference for connector/docs/SPEC.md. The MQL5 EA
 * implements the same steps in connector/mql5/Include/TradeMemory/Rebuild.mqh,
 * and the shared fixtures in connector/fixtures/cases/ must give identical
 * results in both (verification plan A).
 *
 * Rules for this file:
 *  - Pure: no I/O, no clock, no randomness, no imports. That keeps it
 *    runnable directly by Node (`npm run connector:audit`) and keeps it a
 *    line-by-line mirror of the MQL5 code.
 *  - Every floating-point expression is written in the exact order the MQL5
 *    port uses. Both languages use IEEE-754 doubles, so identical operations
 *    in identical order give bit-identical results. Do not "simplify" an
 *    expression here without making the same change in Rebuild.mqh.
 *  - All times are SERVER milliseconds, the way MT5 reports them. Conversion
 *    to UTC happens only when the contract record is built (record.ts).
 *  - Unknown is null, never 0.
 */

export const FORMULA_VERSION = "v2-connector";
export const CASE_FORMAT = "tm-connector-case/1";

/** Volume is handled as an integer number of 1e-8 lots so that
 * partial-close and scale-in arithmetic never accumulates float error. */
export const VOLUME_UNITS_PER_LOT = 100_000_000;
/** A gap between ticks longer than this is checked against M1 bars (SPEC §11). */
export const GAP_THRESHOLD_MS = 300_000;
export const BAR_MS = 60_000;
export const DAY_MS = 86_400_000;
export const POST_EXIT_MINUTES = [15, 60, 240] as const;
/** "Left on the table" looks up to 24 hours past the exit (SPEC §7.1, founder decision 2 Dec 2026). */
export const LEFT_ON_TABLE_MINUTES = 1440;

// ------------------------------------------------------------------
// Input types (the "case" format, shared with the EA's audit export)
// ------------------------------------------------------------------

export type Side = "buy" | "sell";
export type DealEntry = "in" | "out" | "inout" | "out_by";

export type CaseDeal = {
  ticket: string;
  order: string;
  position_id: string;
  entry: DealEntry;
  type: Side;
  time_msc: number;
  price: number;
  volume: number;
  commission: number;
  swap: number;
  fee: number;
  profit: number;
  reason: string;
  /** null = not set (MT5 reports 0.0) */
  sl: number | null;
  tp: number | null;
  magic: string;
  comment: string;
};

export type LiveEvent = {
  time_msc: number;
  old_sl: number | null;
  new_sl: number | null;
  old_tp: number | null;
  new_tp: number | null;
  bid: number | null;
  ask: number | null;
  source: "live" | "after_gap";
};

/** [time_msc, bid, ask] */
export type Tick = [number, number, number];
/** [open_time_msc, high, low, spread_points] — MT5 M1 bars are Bid bars. */
export type Bar = [number, number, number, number];

export type MpplOverride = { logical_position_id: string; segment_index: number; value: number | null };

export type CaseInput = {
  account: { currency_digits: number; margin_mode: "hedging" | "netting" };
  symbol: { name: string; digits: number; point: number };
  /** Every deal of ONE position_id, in any order. */
  deals: CaseDeal[];
  /** SL/TP changes captured live (C2). Empty in C1. Sorted by time. */
  live_events: LiveEvent[];
  ticks_status: "ok" | "failed";
  /** Sorted by time ascending. Covers the trade and, if requested, the post-exit windows. */
  ticks: Tick[];
  bars_status: "ok" | "failed";
  /** Sorted by open time ascending. */
  bars: Bar[];
  money_per_point_per_lot: { default: number | null; overrides: MpplOverride[] };
  post_exit: { requested: boolean; ticks_status: "ok" | "failed" };
};

// ------------------------------------------------------------------
// Output types (server-time version of the contract's fields)
// ------------------------------------------------------------------

export type Precision = "tick" | "tick_with_gaps" | "m1_estimated" | "unavailable";
export type WouldHit = "yes" | "no" | "not_applicable" | "unknown";
export type FirstHit = "tp" | "sl" | "neither" | "ambiguous" | "not_applicable" | "unknown";

export type Attribution = {
  part: "closing" | "opening";
  volume: number;
  commission: number;
  swap: number;
  fee: number;
  profit: number;
};

export type SegmentResult = {
  from_msc: number;
  to_msc: number;
  avg_entry: number;
  open_lots: number;
  mae_points: number | null;
  mfe_points: number | null;
  money_per_point_per_lot: number | null;
};

export type ExcursionResult = {
  precision: Precision;
  price_side: "bid" | "ask";
  mae_points: number | null;
  mae_price: number | null;
  mae_time_msc: number | null;
  mfe_points: number | null;
  mfe_price: number | null;
  mfe_time_msc: number | null;
  mae_money_derived: number | null;
  mfe_money_derived: number | null;
  tick_count: number;
  longest_gap_ms: number | null;
  segments: SegmentResult[];
};

export type RiskResult = {
  sl_at_entry: number | null;
  tp_at_entry: number | null;
  sl_at_entry_source: "order" | "live" | null;
  no_sl_at_entry: boolean;
  sl_set_seconds_after_entry: number | null;
  final_sl: number | null;
  final_tp: number | null;
  initial_risk_points: number | null;
};

export type SlTpEvent = {
  time_msc: number;
  old_sl: number | null;
  new_sl: number | null;
  old_tp: number | null;
  new_tp: number | null;
  bid: number | null;
  ask: number | null;
  source: "live" | "history" | "after_gap";
};

export type Totals = { gross_profit: number; commission: number; swap: number; fee: number; net_profit: number };

export type PostExitWindow = {
  minutes: number;
  from_msc: number;
  to_msc: number;
  precision: Precision;
  tick_count: number;
  best_price: number | null;
  best_time_msc: number | null;
  worst_price: number | null;
  worst_time_msc: number | null;
  tp_level: number | null;
  sl_level: number | null;
  tp_would_hit: WouldHit;
  tp_hit_time_msc: number | null;
  sl_would_hit: WouldHit;
  sl_hit_time_msc: number | null;
  first_hit: FirstHit;
};

/** How the "left on the table" search ended (SPEC §7.1). */
export type LeftEnd = "sl" | "tp" | "not_reached" | "ambiguous" | "no_sl" | "unknown";

export type LeftOnTable = {
  minutes: number;
  from_msc: number;
  to_msc: number;
  precision: Precision;
  tick_count: number;
  sl_level: number | null;
  tp_level: number | null;
  end: LeftEnd;
  end_time_msc: number | null;
  best_price: number | null;
  best_time_msc: number | null;
  points: number | null;
  /** Volume closed by the final exit: the size that would have stayed open. */
  lots: number;
  money_per_point_per_lot: number | null;
  money_derived: number | null;
};

export type PostExitResult = {
  reference_price: number;
  price_side: "bid" | "ask";
  windows: PostExitWindow[];
  left_on_table: LeftOnTable;
};

export type LogicalResult = {
  logical_position_id: string;
  logical_index: number;
  direction: Side;
  open_time_msc: number;
  close_time_msc: number;
  deals: { ticket: string; entry: DealEntry; attribution: Attribution | null }[];
  tick_chunks: [number, number][];
  risk: RiskResult;
  sl_tp_events: SlTpEvent[];
  excursion: ExcursionResult;
  totals: Totals;
  post_exit: PostExitResult | null;
};

export type CaseResult = { logical: LogicalResult[]; open_remainder: boolean };

export class RebuildError extends Error {}

// ------------------------------------------------------------------
// Small deterministic helpers (each has an identically named MQL5 twin)
// ------------------------------------------------------------------

/** Round half away from zero to `digits` decimals. MathRound in MQL5 and
 * Math.round in JS agree for non-negative arguments, so the sign is
 * handled separately. */
export function roundHalfAway(x: number, digits: number): number {
  const f = Math.pow(10, digits);
  const r = Math.round(Math.abs(x) * f) / f;
  return x < 0 ? -r : r;
}

/** Integer points for a price difference: SPEC §3. Non-positive
 * differences are 0 (floored), never negative. */
export function pointsFromDiff(diff: number, point: number): number {
  if (diff <= 0) return 0;
  return Math.round(diff / point);
}

export function toUnits(volume: number): number {
  return Math.round(volume * VOLUME_UNITS_PER_LOT);
}

/** Compares two MT5 ticket strings numerically without converting to
 * a (lossy) number: shorter digit strings are smaller. */
export function compareTickets(a: string, b: string): number {
  if (a.length !== b.length) return a.length < b.length ? -1 : 1;
  return a < b ? -1 : a > b ? 1 : 0;
}

function sameLevel(a: number | null, b: number | null): boolean {
  if (a === null || b === null) return a === null && b === null;
  return a === b;
}

function levelOrNull(x: number | null): number | null {
  return x !== null && x > 0 ? x : null;
}

/** SPEC §2: daily chunks at server midnight, bounds inclusive. */
export function dailyChunks(fromMsc: number, toMsc: number): [number, number][] {
  const out: [number, number][] = [];
  let start = fromMsc;
  while (start <= toMsc) {
    const dayEnd = Math.floor(start / DAY_MS) * DAY_MS + DAY_MS - 1;
    const end = dayEnd < toMsc ? dayEnd : toMsc;
    out.push([start, end]);
    start = end + 1;
  }
  return out;
}

// ------------------------------------------------------------------
// Step 1: split one position's deals into logical trades (SPEC §13)
// ------------------------------------------------------------------

type DealPart = { deal: CaseDeal; units: number; isOpening: boolean; attribution: Attribution | null };
type LogicalDeals = { index: number; direction: Side; parts: DealPart[] };

export function sortDeals(deals: CaseDeal[]): CaseDeal[] {
  return [...deals].sort((a, b) => (a.time_msc !== b.time_msc ? a.time_msc - b.time_msc : compareTickets(a.ticket, b.ticket)));
}

function splitLogical(sorted: CaseDeal[], currencyDigits: number): { logical: LogicalDeals[]; openRemainder: boolean } {
  const logical: LogicalDeals[] = [];
  let current: LogicalDeals | null = null;
  let openUnits = 0;
  let nextIndex = 0;

  for (const deal of sorted) {
    const units = toUnits(deal.volume);
    if (units <= 0) throw new RebuildError(`deal ${deal.ticket} has no volume`);

    if (deal.entry === "in") {
      if (current === null) {
        current = { index: nextIndex, direction: deal.type, parts: [] };
        nextIndex++;
        openUnits = 0;
      } else if (deal.type !== current.direction) {
        throw new RebuildError(`deal ${deal.ticket} is an 'in' deal in the opposite direction of the open position`);
      }
      current.parts.push({ deal, units, isOpening: true, attribution: null });
      openUnits += units;
    } else if (deal.entry === "out" || deal.entry === "out_by") {
      if (current === null) throw new RebuildError(`deal ${deal.ticket} closes a position that is not open`);
      if (units > openUnits) throw new RebuildError(`deal ${deal.ticket} closes more volume than is open`);
      current.parts.push({ deal, units, isOpening: false, attribution: null });
      openUnits -= units;
      if (openUnits === 0) {
        logical.push(current);
        current = null;
      }
    } else {
      // inout: netting reversal
      if (current === null || openUnits <= 0) throw new RebuildError(`reversal deal ${deal.ticket} with no open position`);
      if (units <= openUnits) throw new RebuildError(`reversal deal ${deal.ticket} does not exceed the open volume`);
      const closingUnits = openUnits;
      const openingUnits = units - openUnits;
      const closingCommission = roundHalfAway((deal.commission * closingUnits) / units, currencyDigits);
      const closingSwap = roundHalfAway((deal.swap * closingUnits) / units, currencyDigits);
      const closingFee = roundHalfAway((deal.fee * closingUnits) / units, currencyDigits);
      const closing: Attribution = {
        part: "closing",
        volume: closingUnits / VOLUME_UNITS_PER_LOT,
        commission: closingCommission,
        swap: closingSwap,
        fee: closingFee,
        profit: deal.profit,
      };
      const opening: Attribution = {
        part: "opening",
        volume: openingUnits / VOLUME_UNITS_PER_LOT,
        commission: roundHalfAway(deal.commission - closingCommission, currencyDigits),
        swap: roundHalfAway(deal.swap - closingSwap, currencyDigits),
        fee: roundHalfAway(deal.fee - closingFee, currencyDigits),
        profit: 0,
      };
      current.parts.push({ deal, units: closingUnits, isOpening: false, attribution: closing });
      logical.push(current);
      current = { index: nextIndex, direction: deal.type, parts: [] };
      nextIndex++;
      current.parts.push({ deal, units: openingUnits, isOpening: true, attribution: opening });
      openUnits = openingUnits;
    }
  }
  return { logical, openRemainder: current !== null };
}

export function logicalPositionId(positionId: string, index: number): string {
  return index === 0 ? positionId : `${positionId}:${index}`;
}

// ------------------------------------------------------------------
// Step 2: segments (SPEC §4)
// ------------------------------------------------------------------

type SegmentShape = { from: number; to: number; avg: number; openUnits: number };

function buildSegments(parts: DealPart[]): SegmentShape[] {
  const segments: SegmentShape[] = [];
  let avg = 0;
  let openUnits = 0;
  let i = 0;
  while (i < parts.length) {
    const t = parts[i]!.deal.time_msc;
    // Apply every part at this exact time (one boundary).
    while (i < parts.length && parts[i]!.deal.time_msc === t) {
      const p = parts[i]!;
      if (p.isOpening) {
        if (openUnits === 0) {
          avg = p.deal.price;
        } else {
          avg = (avg * openUnits + p.deal.price * p.units) / (openUnits + p.units);
        }
        openUnits += p.units;
      } else {
        openUnits -= p.units;
      }
      i++;
    }
    if (openUnits > 0 && i < parts.length) {
      const next = parts[i]!.deal.time_msc;
      segments.push({ from: t, to: next, avg, openUnits });
    }
  }
  return segments;
}

// ------------------------------------------------------------------
// Step 3: extremes over a time range
// ------------------------------------------------------------------

type Extreme = { minP: number; minT: number; maxP: number; maxT: number; count: number };

function emptyExtreme(): Extreme {
  return { minP: 0, minT: 0, maxP: 0, maxT: 0, count: 0 };
}

function observe(e: Extreme, t: number, p: number): void {
  if (e.count === 0) {
    e.minP = p;
    e.minT = t;
    e.maxP = p;
    e.maxT = t;
  } else {
    if (p < e.minP || (p === e.minP && t < e.minT)) {
      e.minP = p;
      e.minT = t;
    }
    if (p > e.maxP || (p === e.maxP && t < e.maxT)) {
      e.maxP = p;
      e.maxT = t;
    }
  }
  e.count++;
}

function sidePrice(tick: Tick, direction: Side): number {
  return direction === "buy" ? tick[1] : tick[2];
}

/** Ticks, then closing-deal prices (SPEC D-SPEC-1, approved), within [from, to]. */
function tickExtreme(ticks: Tick[], direction: Side, from: number, to: number, closingDeals: DealPart[]): Extreme {
  const e = emptyExtreme();
  for (const tk of ticks) {
    if (tk[0] < from || tk[0] > to) continue;
    const p = sidePrice(tk, direction);
    if (p <= 0) continue;
    observe(e, tk[0], p);
  }
  for (const d of closingDeals) {
    if (d.deal.time_msc < from || d.deal.time_msc > to) continue;
    observe(e, d.deal.time_msc, d.deal.price);
  }
  return e;
}

/** A bar belongs to a range when any part of its minute overlaps it. */
function barInRange(bar: Bar, from: number, to: number): boolean {
  return bar[0] <= to && bar[0] + BAR_MS > from;
}

function barExtreme(bars: Bar[], direction: Side, point: number, from: number, to: number, closingDeals: DealPart[]): Extreme {
  const e = emptyExtreme();
  for (const b of bars) {
    if (!barInRange(b, from, to)) continue;
    if (direction === "buy") {
      observe(e, b[0], b[2]);
      observe(e, b[0], b[1]);
    } else {
      const spread = b[3] * point;
      observe(e, b[0], b[2] + spread);
      observe(e, b[0], b[1] + spread);
    }
  }
  for (const d of closingDeals) {
    if (d.deal.time_msc < from || d.deal.time_msc > to) continue;
    observe(e, d.deal.time_msc, d.deal.price);
  }
  return e;
}

// ------------------------------------------------------------------
// Step 4: tick gaps and precision label (SPEC §11)
// ------------------------------------------------------------------

type GapInfo = { tickCount: number; longestGap: number; unprovenGap: boolean };

/** Finds gaps longer than GAP_THRESHOLD_MS (including window start →
 * first tick and last tick → window end) and whether any of them is
 * proven to be missing data: an M1 bar lies entirely inside it, or the
 * bars could not be fetched at all (cannot prove the market was closed). */
function gapInfo(ticks: Tick[], direction: Side, from: number, to: number, barsStatus: "ok" | "failed", bars: Bar[]): GapInfo {
  let prev = from;
  let count = 0;
  let longest = 0;
  let unproven = false;
  const check = (a: number, b: number) => {
    const g = b - a;
    if (g > longest) longest = g;
    if (g > GAP_THRESHOLD_MS) {
      if (barsStatus === "failed") {
        unproven = true;
      } else {
        for (const bar of bars) {
          if (bar[0] > a && bar[0] + BAR_MS <= b) {
            unproven = true;
            break;
          }
        }
      }
    }
  };
  for (const tk of ticks) {
    if (tk[0] < from || tk[0] > to) continue;
    if (sidePrice(tk, direction) <= 0) continue;
    check(prev, tk[0]);
    prev = tk[0];
    count++;
  }
  check(prev, to);
  return { tickCount: count, longestGap: longest, unprovenGap: unproven };
}

function hasBarsInRange(bars: Bar[], from: number, to: number): boolean {
  for (const b of bars) if (barInRange(b, from, to)) return true;
  return false;
}

// ------------------------------------------------------------------
// Step 5: excursion for one logical trade
// ------------------------------------------------------------------

function mpplFor(input: CaseInput, logicalId: string, segmentIndex: number): number | null {
  for (const o of input.money_per_point_per_lot.overrides) {
    if (o.logical_position_id === logicalId && o.segment_index === segmentIndex) return o.value;
  }
  return input.money_per_point_per_lot.default;
}

function computeExcursion(input: CaseInput, ld: LogicalDeals, logicalId: string, open: number, close: number): ExcursionResult {
  const direction = ld.direction;
  const point = input.symbol.point;
  const shapes = buildSegments(ld.parts);
  const closingDeals = ld.parts.filter((p) => !p.isOpening);

  let precision: Precision;
  let tickCount = 0;
  let longestGap: number | null = null;
  if (input.ticks_status === "ok") {
    const g = gapInfo(input.ticks, direction, open, close, input.bars_status, input.bars);
    tickCount = g.tickCount;
    longestGap = g.longestGap;
    precision = g.unprovenGap ? "tick_with_gaps" : "tick";
  } else if (input.bars_status === "ok" && hasBarsInRange(input.bars, open, close)) {
    precision = "m1_estimated";
  } else {
    precision = "unavailable";
  }

  const segments: SegmentResult[] = [];
  let maeBest = -1;
  let mfeBest = -1;
  let maePrice: number | null = null;
  let maeTime: number | null = null;
  let mfePrice: number | null = null;
  let mfeTime: number | null = null;
  let maeMoneyMax = -1;
  let mfeMoneyMax = -1;
  let moneyKnown = true;

  shapes.forEach((s, idx) => {
    const lots = s.openUnits / VOLUME_UNITS_PER_LOT;
    const mppl = mpplFor(input, logicalId, idx);
    let maePts: number | null = null;
    let mfePts: number | null = null;
    if (precision !== "unavailable") {
      const e =
        precision === "m1_estimated"
          ? barExtreme(input.bars, direction, point, s.from, s.to, closingDeals)
          : tickExtreme(input.ticks, direction, s.from, s.to, closingDeals);
      if (e.count > 0) {
        let maePx: number;
        let maeT: number;
        let mfePx: number;
        let mfeT: number;
        if (direction === "buy") {
          maePts = pointsFromDiff(s.avg - e.minP, point);
          maePx = e.minP;
          maeT = e.minT;
          mfePts = pointsFromDiff(e.maxP - s.avg, point);
          mfePx = e.maxP;
          mfeT = e.maxT;
        } else {
          maePts = pointsFromDiff(e.maxP - s.avg, point);
          maePx = e.maxP;
          maeT = e.maxT;
          mfePts = pointsFromDiff(s.avg - e.minP, point);
          mfePx = e.minP;
          mfeT = e.minT;
        }
        if (maePts > maeBest) {
          maeBest = maePts;
          maePrice = maePx;
          maeTime = maeT;
        }
        if (mfePts > mfeBest) {
          mfeBest = mfePts;
          mfePrice = mfePx;
          mfeTime = mfeT;
        }
        if (mppl === null) {
          moneyKnown = false;
        } else {
          const maeMoney = maePts * lots * mppl;
          const mfeMoney = mfePts * lots * mppl;
          if (maeMoney > maeMoneyMax) maeMoneyMax = maeMoney;
          if (mfeMoney > mfeMoneyMax) mfeMoneyMax = mfeMoney;
        }
      }
    }
    segments.push({
      from_msc: s.from,
      to_msc: s.to,
      avg_entry: s.avg,
      open_lots: lots,
      mae_points: maePts,
      mfe_points: mfePts,
      money_per_point_per_lot: mppl,
    });
  });

  const measured = precision !== "unavailable" && maeBest >= 0;
  const cd = input.account.currency_digits;
  return {
    precision: measured ? precision : "unavailable",
    price_side: direction === "buy" ? "bid" : "ask",
    mae_points: measured ? maeBest : null,
    mae_price: measured ? maePrice : null,
    mae_time_msc: measured ? maeTime : null,
    mfe_points: measured ? mfeBest : null,
    mfe_price: measured ? mfePrice : null,
    mfe_time_msc: measured ? mfeTime : null,
    mae_money_derived: measured && moneyKnown && maeMoneyMax >= 0 ? roundHalfAway(maeMoneyMax, cd) : null,
    mfe_money_derived: measured && moneyKnown && mfeMoneyMax >= 0 ? roundHalfAway(mfeMoneyMax, cd) : null,
    tick_count: measured ? tickCount : 0,
    longest_gap_ms: measured && precision !== "m1_estimated" ? longestGap : null,
    segments,
  };
}

// ------------------------------------------------------------------
// Step 6: risk and SL/TP events (SPEC §5, §6)
// ------------------------------------------------------------------

function computeRiskAndEvents(
  input: CaseInput,
  ld: LogicalDeals,
  open: number,
  close: number,
  firstAvg: number
): { risk: RiskResult; events: SlTpEvent[] } {
  const point = input.symbol.point;
  const first = ld.parts[0]!.deal;
  const last = ld.parts[ld.parts.length - 1]!.deal;
  const entrySl = levelOrNull(first.sl);
  const entryTp = levelOrNull(first.tp);

  const live = input.live_events.filter((e) => e.time_msc >= open && e.time_msc <= close);

  let slAtEntry: number | null = null;
  let source: "order" | "live" | null = null;
  let slSetSeconds: number | null = null;
  if (entrySl !== null) {
    slAtEntry = entrySl;
    source = "order";
  } else {
    for (const e of live) {
      if (e.new_sl !== null) {
        slAtEntry = e.new_sl;
        source = "live";
        slSetSeconds = (e.time_msc - open) / 1000;
        break;
      }
    }
  }

  let initialRisk: number | null = null;
  if (slAtEntry !== null) {
    const diff = ld.direction === "buy" ? firstAvg - slAtEntry : slAtEntry - firstAvg;
    const pts = pointsFromDiff(diff, point);
    if (pts > 0) initialRisk = pts;
  }

  // Timeline: live events and closing deals in time order (live first on a tie).
  // A reversal (inout) deal's DEAL_SL/DEAL_TP is the NEW order's level
  // ("entry and reversal deals use the values from the original order"),
  // not the closing position's level, so it says nothing about this
  // logical trade's SL/TP and is left out of the timeline.
  const events: SlTpEvent[] = [];
  let curSl = entrySl;
  let curTp = entryTp;
  const closing = ld.parts.filter((p) => !p.isOpening && p.deal.entry !== "inout").map((p) => p.deal);
  let li = 0;
  let di = 0;
  while (li < live.length || di < closing.length) {
    const takeLive = li < live.length && (di >= closing.length || live[li]!.time_msc <= closing[di]!.time_msc);
    if (takeLive) {
      const e = live[li]!;
      events.push({ ...e });
      curSl = e.new_sl;
      curTp = e.new_tp;
      li++;
    } else {
      const d = closing[di]!;
      const dSl = levelOrNull(d.sl);
      const dTp = levelOrNull(d.tp);
      if (!sameLevel(dSl, curSl) || !sameLevel(dTp, curTp)) {
        events.push({
          time_msc: d.time_msc,
          old_sl: curSl,
          new_sl: dSl,
          old_tp: curTp,
          new_tp: dTp,
          bid: null,
          ask: null,
          source: "history",
        });
        curSl = dSl;
        curTp = dTp;
      }
      di++;
    }
  }

  return {
    risk: {
      sl_at_entry: slAtEntry,
      tp_at_entry: entryTp,
      sl_at_entry_source: source,
      no_sl_at_entry: source !== "order",
      sl_set_seconds_after_entry: slSetSeconds,
      // Closed by a reversal: the last level known from the timeline.
      final_sl: last.entry === "inout" ? curSl : levelOrNull(last.sl),
      final_tp: last.entry === "inout" ? curTp : levelOrNull(last.tp),
      initial_risk_points: initialRisk,
    },
    events,
  };
}

// ------------------------------------------------------------------
// Step 7: totals (SPEC §9)
// ------------------------------------------------------------------

function computeTotals(ld: LogicalDeals, cd: number): Totals {
  let g = 0;
  let c = 0;
  let s = 0;
  let f = 0;
  for (const p of ld.parts) {
    const src = p.attribution ?? p.deal;
    g += src.profit;
    c += src.commission;
    s += src.swap;
    f += src.fee;
  }
  const gross = roundHalfAway(g, cd);
  const commission = roundHalfAway(c, cd);
  const swap = roundHalfAway(s, cd);
  const fee = roundHalfAway(f, cd);
  return { gross_profit: gross, commission, swap, fee, net_profit: roundHalfAway(gross + commission + swap + fee, cd) };
}

// ------------------------------------------------------------------
// Step 8: post-exit windows (SPEC §7)
// ------------------------------------------------------------------

function tpCrossed(direction: Side, price: number, tp: number): boolean {
  return direction === "buy" ? price >= tp : price <= tp;
}

function slCrossed(direction: Side, price: number, sl: number): boolean {
  return direction === "buy" ? price <= sl : price >= sl;
}

function firstHit(tp: WouldHit, tpT: number | null, sl: WouldHit, slT: number | null): FirstHit {
  if (tp === "not_applicable" && sl === "not_applicable") return "not_applicable";
  if (tp === "unknown" || sl === "unknown") return "unknown";
  if (tpT === null && slT === null) return "neither";
  if (slT === null) return "tp";
  if (tpT === null) return "sl";
  if (tpT < slT) return "tp";
  if (slT < tpT) return "sl";
  return "ambiguous";
}

/** Precision label and tick count for a post-exit window (SPEC §7, §11). */
function postPrecision(input: CaseInput, direction: Side, from: number, to: number): { precision: Precision; tickCount: number } {
  if (input.post_exit.ticks_status === "ok") {
    const g = gapInfo(input.ticks, direction, from, to, input.bars_status, input.bars);
    return { precision: g.unprovenGap ? "tick_with_gaps" : "tick", tickCount: g.tickCount };
  }
  if (input.bars_status === "ok" && hasBarsInRange(input.bars, from, to)) return { precision: "m1_estimated", tickCount: 0 };
  return { precision: "unavailable", tickCount: 0 };
}

/** Profit left on the table (SPEC §7.1): had the size closed at the final
 * exit stayed open, the best price it could still have reached before the
 * SL at close was touched, capped at the TP at close, within 24 hours. */
function computeLeftOnTable(
  input: CaseInput,
  direction: Side,
  close: number,
  reference: number,
  tp: number | null,
  sl: number | null,
  lots: number,
  mppl: number | null
): LeftOnTable {
  const point = input.symbol.point;
  const from = close + 1;
  const to = close + LEFT_ON_TABLE_MINUTES * 60_000;
  const { precision, tickCount } = postPrecision(input, direction, from, to);
  const out: LeftOnTable = {
    minutes: LEFT_ON_TABLE_MINUTES,
    from_msc: from,
    to_msc: to,
    precision,
    tick_count: tickCount,
    sl_level: sl,
    tp_level: tp,
    end: "not_reached",
    end_time_msc: null,
    best_price: null,
    best_time_msc: null,
    points: null,
    lots,
    money_per_point_per_lot: mppl,
    money_derived: null,
  };
  if (sl === null) {
    out.end = "no_sl";
    return out;
  }
  if (precision === "unavailable") {
    out.end = "unknown";
    return out;
  }

  let best: number | null = null;
  let bestT: number | null = null;
  let end: LeftEnd = "not_reached";
  let endT: number | null = null;
  // One observation; returns true when the trade would have closed here.
  // An observation that touches the SL is not counted (the trade was over);
  // under M1 that is a minimum, because the order inside the minute is unknown.
  const step = (t: number, favourable: number, adverse: number): boolean => {
    const slHit = slCrossed(direction, adverse, sl);
    const tpHit = tp !== null && tpCrossed(direction, favourable, tp);
    if (slHit && tpHit) {
      end = "ambiguous";
      endT = t;
      return true;
    }
    if (slHit) {
      end = "sl";
      endT = t;
      return true;
    }
    if (tpHit) {
      best = tp;
      bestT = t;
      end = "tp";
      endT = t;
      return true;
    }
    if (best === null || (direction === "buy" ? favourable > best : favourable < best)) {
      best = favourable;
      bestT = t;
    }
    return false;
  };

  if (precision === "tick" || precision === "tick_with_gaps") {
    for (const tk of input.ticks) {
      if (tk[0] < from || tk[0] > to) continue;
      const p = sidePrice(tk, direction);
      if (p <= 0) continue;
      if (step(tk[0], p, p)) break;
    }
  } else {
    for (const b of input.bars) {
      if (!barInRange(b, from, to)) continue;
      const spread = direction === "buy" ? 0 : b[3] * point;
      const high = b[1] + spread;
      const low = b[2] + spread;
      const stop = direction === "buy" ? step(b[0], high, low) : step(b[0], low, high);
      if (stop) break;
    }
  }

  const bestPx = best as number | null;
  const points = bestPx === null ? 0 : pointsFromDiff(direction === "buy" ? bestPx - reference : reference - bestPx, point);
  out.end = end;
  out.end_time_msc = endT;
  out.best_price = bestPx;
  out.best_time_msc = bestT;
  out.points = points;
  out.money_derived = mppl === null ? null : roundHalfAway(points * lots * mppl, input.account.currency_digits);
  return out;
}

function computePostExit(
  input: CaseInput,
  direction: Side,
  close: number,
  reference: number,
  tp: number | null,
  sl: number | null,
  lastLots: number,
  lastMppl: number | null
): PostExitResult {
  const point = input.symbol.point;
  const from = close + 1;
  const windows: PostExitWindow[] = [];
  for (const minutes of POST_EXIT_MINUTES) {
    const to = close + minutes * 60_000;
    const { precision, tickCount } = postPrecision(input, direction, from, to);

    let best: number | null = null;
    let bestT: number | null = null;
    let worst: number | null = null;
    let worstT: number | null = null;
    let tpT: number | null = null;
    let slT: number | null = null;

    const consider = (t: number, favourable: number, adverse: number) => {
      // favourable: the price most in the trade's favour within this observation;
      // adverse: the price most against it. For a tick both are the same price.
      if (best === null || (direction === "buy" ? favourable > best : favourable < best)) {
        best = favourable;
        bestT = t;
      }
      if (worst === null || (direction === "buy" ? adverse < worst : adverse > worst)) {
        worst = adverse;
        worstT = t;
      }
      if (tp !== null && tpT === null && tpCrossed(direction, favourable, tp)) tpT = t;
      if (sl !== null && slT === null && slCrossed(direction, adverse, sl)) slT = t;
    };

    if (precision === "tick" || precision === "tick_with_gaps") {
      for (const tk of input.ticks) {
        if (tk[0] < from || tk[0] > to) continue;
        const p = sidePrice(tk, direction);
        if (p <= 0) continue;
        consider(tk[0], p, p);
      }
    } else if (precision === "m1_estimated") {
      for (const b of input.bars) {
        if (!barInRange(b, from, to)) continue;
        const spread = direction === "buy" ? 0 : b[3] * point;
        const high = b[1] + spread;
        const low = b[2] + spread;
        if (direction === "buy") consider(b[0], high, low);
        else consider(b[0], low, high);
      }
    }

    let tpHit: WouldHit;
    let slHit: WouldHit;
    if (tp === null) tpHit = "not_applicable";
    else if (precision === "unavailable") tpHit = "unknown";
    else tpHit = tpT !== null ? "yes" : "no";
    if (sl === null) slHit = "not_applicable";
    else if (precision === "unavailable") slHit = "unknown";
    else slHit = slT !== null ? "yes" : "no";

    windows.push({
      minutes,
      from_msc: from,
      to_msc: to,
      precision,
      tick_count: tickCount,
      best_price: best,
      best_time_msc: bestT,
      worst_price: worst,
      worst_time_msc: worstT,
      tp_level: tp,
      sl_level: sl,
      tp_would_hit: tpHit,
      tp_hit_time_msc: tpHit === "yes" ? tpT : null,
      sl_would_hit: slHit,
      sl_hit_time_msc: slHit === "yes" ? slT : null,
      first_hit: firstHit(tpHit, tpHit === "yes" ? tpT : null, slHit, slHit === "yes" ? slT : null),
    });
  }
  return {
    reference_price: reference,
    price_side: direction === "buy" ? "bid" : "ask",
    windows,
    left_on_table: computeLeftOnTable(input, direction, close, reference, tp, sl, lastLots, lastMppl),
  };
}

// ------------------------------------------------------------------
// Entry point
// ------------------------------------------------------------------

export function rebuildCase(input: CaseInput): CaseResult {
  if (input.deals.length === 0) throw new RebuildError("no deals");
  const positionId = input.deals[0]!.position_id;
  for (const d of input.deals) {
    if (d.position_id !== positionId) throw new RebuildError(`deal ${d.ticket} belongs to another position`);
  }
  const sorted = sortDeals(input.deals);
  const split = splitLogical(sorted, input.account.currency_digits);

  const logical: LogicalResult[] = split.logical.map((ld) => {
    const id = logicalPositionId(positionId, ld.index);
    const open = ld.parts[0]!.deal.time_msc;
    const last = ld.parts[ld.parts.length - 1]!.deal;
    const close = last.time_msc;
    const excursion = computeExcursion(input, ld, id, open, close);
    const firstAvg = excursion.segments.length > 0 ? excursion.segments[0]!.avg_entry : ld.parts[0]!.deal.price;
    const { risk, events } = computeRiskAndEvents(input, ld, open, close, firstAvg);
    return {
      logical_position_id: id,
      logical_index: ld.index,
      direction: ld.direction,
      open_time_msc: open,
      close_time_msc: close,
      deals: ld.parts.map((p) => ({ ticket: p.deal.ticket, entry: p.deal.entry, attribution: p.attribution })),
      tick_chunks: dailyChunks(open, close),
      risk,
      sl_tp_events: events,
      excursion,
      totals: computeTotals(ld, input.account.currency_digits),
      post_exit: input.post_exit.requested
        ? computePostExit(
            input,
            ld.direction,
            close,
            last.price,
            risk.final_tp,
            risk.final_sl,
            ld.parts[ld.parts.length - 1]!.units / VOLUME_UNITS_PER_LOT,
            excursion.segments.length > 0 ? excursion.segments[excursion.segments.length - 1]!.money_per_point_per_lot : null
          )
        : null,
    };
  });

  return { logical, open_remainder: split.openRemainder };
}
