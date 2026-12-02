/**
 * Field-by-field comparison of two connector results (C1).
 *
 * Used by the parity tests and by `npm run connector:audit`. The MQL5 test
 * script (TradeMemoryConnectorTests.mq5) applies the same rules.
 *
 * "Identical" means identical after rounding each value to the precision
 * its field is defined with (verification plan A):
 *  - prices and SL/TP levels: the symbol's digits
 *  - avg_entry: digits + 3 (SPEC §4)
 *  - money: the account currency's digits
 *  - lots/volume and money_per_point_per_lot: 8 decimals
 *  - sl_set_seconds_after_entry: 3 decimals (milliseconds)
 *  - everything else (points, times, counts, labels): exact
 */

export type ComparePrecisions = { digits: number; currencyDigits: number };
export type FieldComparison = { path: string; expected: unknown; actual: unknown; match: boolean };

const PRICE_KEYS = new Set([
  "mae_price",
  "mfe_price",
  "best_price",
  "worst_price",
  "reference_price",
  "tp_level",
  "sl_level",
  "sl_at_entry",
  "tp_at_entry",
  "final_sl",
  "final_tp",
  "old_sl",
  "new_sl",
  "old_tp",
  "new_tp",
  "bid",
  "ask",
]);

const MONEY_KEYS = new Set([
  "mae_money_derived",
  "mfe_money_derived",
  "gross_profit",
  "commission",
  "swap",
  "fee",
  "net_profit",
  "profit",
  "money_derived",
  "left_money_derived",
]);

const EIGHT_DECIMAL_KEYS = new Set(["open_lots", "volume", "money_per_point_per_lot", "lots"]);

/** Dashboard row values (src/rows.ts) displayed with one decimal. */
const ONE_DECIMAL_KEYS = new Set([
  "realized_pips",
  "mae_pips",
  "mfe_pips",
  "mae_minutes",
  "mfe_minutes",
  "duration_minutes",
  "exit_efficiency_pct",
  "left_pips",
]);

/** Decimal places a numeric field is compared at; null = exact. */
export function precisionForKey(key: string, p: ComparePrecisions): number | null {
  if (PRICE_KEYS.has(key)) return p.digits;
  if (key === "avg_entry" || key === "entry_vwap" || key === "exit_vwap") return p.digits + 3;
  if (ONE_DECIMAL_KEYS.has(key)) return 1;
  if (key === "r_multiple") return 2;
  if (MONEY_KEYS.has(key)) return p.currencyDigits;
  if (EIGHT_DECIMAL_KEYS.has(key)) return 8;
  if (key === "sl_set_seconds_after_entry") return 3;
  return null;
}

function roundTo(x: number, digits: number): number {
  const f = Math.pow(10, digits);
  const r = Math.round(Math.abs(x) * f) / f;
  return x < 0 ? -r : r;
}

function leafMatches(key: string, expected: unknown, actual: unknown, p: ComparePrecisions): boolean {
  if (expected === null || actual === null) return expected === actual;
  if (typeof expected === "number" && typeof actual === "number") {
    const digits = precisionForKey(key, p);
    if (digits === null) return expected === actual;
    return roundTo(expected, digits) === roundTo(actual, digits);
  }
  return typeof expected === typeof actual && expected === actual;
}

/** Walks `expected` and `actual` together and returns one entry per leaf
 * value (and per array length / missing key), in a stable order. */
export function compareResults(expected: unknown, actual: unknown, p: ComparePrecisions, path = "", key = ""): FieldComparison[] {
  const out: FieldComparison[] = [];
  if (Array.isArray(expected) && Array.isArray(actual)) {
    out.push({ path: `${path}.length`, expected: expected.length, actual: actual.length, match: expected.length === actual.length });
    const n = Math.min(expected.length, actual.length);
    for (let i = 0; i < n; i++) out.push(...compareResults(expected[i], actual[i], p, `${path}[${i}]`, key));
    return out;
  }
  if (isPlainObject(expected) && isPlainObject(actual)) {
    const keys = [...new Set([...Object.keys(expected), ...Object.keys(actual)])].sort();
    for (const k of keys) {
      const childPath = path === "" ? k : `${path}.${k}`;
      if (!(k in expected) || !(k in actual)) {
        out.push({ path: childPath, expected: expected[k], actual: actual[k], match: false });
        continue;
      }
      out.push(...compareResults(expected[k], actual[k], p, childPath, k));
    }
    return out;
  }
  out.push({ path, expected, actual, match: leafMatches(key, expected, actual, p) });
  return out;
}

function isPlainObject(x: unknown): x is Record<string, unknown> {
  return typeof x === "object" && x !== null && !Array.isArray(x);
}
