import { describe, expect, it } from "vitest";
import { readFileSync } from "node:fs";
import path from "node:path";
import {
  heartbeatRequestSchema,
  positionRecordSchema,
  positionsRequestSchema,
  MAX_RECORDS_PER_BATCH,
  type PositionRecord,
} from "../src/schema.ts";

/**
 * Connector C0 — data contract v1. These tests pin the contract described
 * in docs/SPEC.md: the hand-calculated example payloads
 * in connector/fixtures/contract/ must validate, internally add up, and
 * the most likely sender mistakes must be rejected with a clear path.
 *
 * Scope: shape and internal consistency only. The excursion/segment
 * arithmetic itself is the C1 reference calculator's job (src/
 * calculate.ts, not yet written) and its own fixtures.
 */

const contractDir = path.resolve(__dirname, "../fixtures/records");

function loadJson(file: string): unknown {
  return JSON.parse(readFileSync(path.join(contractDir, file), "utf-8")) as unknown;
}

const EXAMPLES = [
  "position-hedging-buy-partial-close.rev1.json",
  "position-hedging-sell-no-sl.rev2.json",
  "position-netting-reversal.rev1.json",
] as const;

function loadRecord(file: (typeof EXAMPLES)[number]): PositionRecord {
  return positionRecordSchema.parse(loadJson(file));
}

/** A fresh, mutable deep copy of an example, for negative tests. */
function mutableExample(file: (typeof EXAMPLES)[number]): Record<string, unknown> {
  return structuredClone(loadJson(file)) as Record<string, unknown>;
}

function issuePaths(result: { success: boolean; error?: { issues: { path: (string | number)[] }[] } }): string[] {
  return (result.error?.issues ?? []).map((i) => i.path.join("."));
}

const cents = (n: number) => Math.round(n * 100);

describe("connector contract v1 — example payloads validate", () => {
  it.each(EXAMPLES)("%s is a valid position record", (file) => {
    const result = positionRecordSchema.safeParse(loadJson(file));
    expect(result.success, JSON.stringify(result.error?.issues ?? [], null, 2)).toBe(true);
  });

  it("heartbeat.json is a valid heartbeat request", () => {
    const result = heartbeatRequestSchema.safeParse(loadJson("heartbeat.json"));
    expect(result.success, JSON.stringify(result.error?.issues ?? [], null, 2)).toBe(true);
  });
});

describe("connector contract v1 — example payloads add up (hand-calculated values are consistent)", () => {
  it.each(EXAMPLES)("%s: totals equal the sum of this position's deal values", (file) => {
    const rec = loadRecord(file);
    const part = (d: PositionRecord["deals"][number]) => d.attribution ?? d;
    const sum = (key: "commission" | "swap" | "fee" | "profit") =>
      rec.deals.reduce((acc, d) => acc + cents(part(d)[key]), 0);
    expect(cents(rec.totals.gross_profit)).toBe(sum("profit"));
    expect(cents(rec.totals.commission)).toBe(sum("commission"));
    expect(cents(rec.totals.swap)).toBe(sum("swap"));
    expect(cents(rec.totals.fee)).toBe(sum("fee"));
    expect(cents(rec.totals.net_profit)).toBe(
      cents(rec.totals.gross_profit) + cents(rec.totals.commission) + cents(rec.totals.swap) + cents(rec.totals.fee)
    );
  });

  it.each(EXAMPLES)("%s: entry volume equals exit volume", (file) => {
    const rec = loadRecord(file);
    const lots = (d: PositionRecord["deals"][number]) => Math.round((d.attribution?.volume ?? d.volume) * 100);
    const opened = rec.deals
      .filter((d) => d.entry === "in" || d.attribution?.part === "opening")
      .reduce((a, d) => a + lots(d), 0);
    const closed = rec.deals
      .filter((d) => d.entry === "out" || d.entry === "out_by" || d.attribution?.part === "closing")
      .reduce((a, d) => a + lots(d), 0);
    expect(closed).toBe(opened);
  });

  it.each(EXAMPLES)("%s: position points are the max across segments; money is the max of points × lots × value", (file) => {
    const rec = loadRecord(file);
    const ex = rec.excursion;
    if (ex.precision === "unavailable") throw new Error("examples all carry a measured excursion");
    const segs = ex.segments;
    expect(ex.mae_points).toBe(Math.max(...segs.map((s) => s.mae_points ?? 0)));
    expect(ex.mfe_points).toBe(Math.max(...segs.map((s) => s.mfe_points ?? 0)));
    const money = (pts: (s: (typeof segs)[number]) => number | null) =>
      Math.max(...segs.map((s) => cents((pts(s) ?? 0) * s.open_lots * (s.money_per_point_per_lot ?? 0))));
    expect(cents(ex.mae_money_derived ?? NaN)).toBe(money((s) => s.mae_points));
    expect(cents(ex.mfe_money_derived ?? NaN)).toBe(money((s) => s.mfe_points));
  });

  it("partial-close example: the money maximum comes from a different segment than the points maximum", () => {
    // Segment 1: 310 points × 0.20 lots = 62.00; segment 2: 500 points × 0.10 lots = 50.00.
    // Position MFE points = 500 (segment 2) but MFE money = 62.00 (segment 1).
    const rec = loadRecord("position-hedging-buy-partial-close.rev1.json");
    if (rec.excursion.precision === "unavailable") throw new Error("expected a measured excursion");
    expect(rec.excursion.mfe_points).toBe(500);
    expect(rec.excursion.mfe_money_derived).toBe(62);
  });

  it("initial_risk_points = |entry − sl_at_entry| / point for the examples that have an SL", () => {
    for (const file of EXAMPLES) {
      const rec = loadRecord(file);
      const first = rec.deals[0]!;
      const entry = first.price;
      if (rec.risk.sl_at_entry === null) {
        expect(rec.risk.initial_risk_points).toBeNull();
        continue;
      }
      expect(rec.risk.initial_risk_points).toBe(
        Math.round(Math.abs(entry - rec.risk.sl_at_entry) / rec.symbol.point)
      );
    }
  });
});

describe("connector contract v1 — rejects sender mistakes", () => {
  it("rejects identifiers sent as JSON numbers (64-bit tickets lose precision above 2^53)", () => {
    const rec = mutableExample("position-hedging-buy-partial-close.rev1.json");
    rec.position_id = 700000101;
    expect(issuePaths(positionRecordSchema.safeParse(rec))).toContain("position_id");
  });

  it("rejects a revision 2 record without post_exit, and a revision 1 record with it", () => {
    const rev2 = mutableExample("position-hedging-sell-no-sl.rev2.json");
    rev2.post_exit = null;
    expect(issuePaths(positionRecordSchema.safeParse(rev2))).toContain("post_exit");

    const rev1 = mutableExample("position-hedging-sell-no-sl.rev2.json");
    rev1.revision = 1;
    expect(issuePaths(positionRecordSchema.safeParse(rev1))).toContain("post_exit");
  });

  it("rejects a sell measured on bid", () => {
    const rec = mutableExample("position-hedging-sell-no-sl.rev2.json");
    (rec.excursion as Record<string, unknown>).price_side = "bid";
    expect(issuePaths(positionRecordSchema.safeParse(rec))).toContain("excursion.price_side");
  });

  it("rejects an SL level sent as 0 (null means 'not set'; 0 is never used for it)", () => {
    const rec = mutableExample("position-netting-reversal.rev1.json");
    (rec.risk as Record<string, unknown>).final_sl = 0;
    expect(issuePaths(positionRecordSchema.safeParse(rec))).toContain("risk.final_sl");
  });

  it("rejects 'unavailable' precision that still carries numbers (null is not zero)", () => {
    const rec = mutableExample("position-netting-reversal.rev1.json");
    const unavailable = {
      precision: "unavailable",
      price_side: "ask",
      mae_points: null,
      mae_price: null,
      mae_time_msc: null,
      mfe_points: null,
      mfe_price: null,
      mfe_time_msc: null,
      mae_money_derived: null,
      mfe_money_derived: null,
      tick_count: 0,
      longest_gap_ms: null,
      segments: [],
    };
    // Control: a correctly-formed "unavailable" excursion is accepted…
    rec.excursion = unavailable;
    expect(positionRecordSchema.safeParse(rec).success).toBe(true);
    // …and changing only mae_points from null to 0 makes it invalid.
    rec.excursion = { ...unavailable, mae_points: 0 };
    expect(issuePaths(positionRecordSchema.safeParse(rec))).toContain("excursion.mae_points");
  });

  it("rejects a :n suffix on a hedging account (hedging has no reversals)", () => {
    const rec = mutableExample("position-hedging-buy-partial-close.rev1.json");
    rec.logical_position_id = "700000101:1";
    expect(issuePaths(positionRecordSchema.safeParse(rec))).toContain("logical_position_id");
  });

  it("rejects a deal that belongs to a different position", () => {
    const rec = mutableExample("position-hedging-buy-partial-close.rev1.json");
    const deals = rec.deals as Record<string, unknown>[];
    deals[1]!.position_id = "999";
    expect(issuePaths(positionRecordSchema.safeParse(rec))).toContain("deals.1.position_id");
  });

  it("rejects an inout deal without attribution", () => {
    const rec = mutableExample("position-netting-reversal.rev1.json");
    (rec.deals as Record<string, unknown>[])[0]!.attribution = null;
    expect(issuePaths(positionRecordSchema.safeParse(rec))).toContain("deals.0.attribution");
  });

  it("rejects management_data_complete=true when offline intervals exist", () => {
    const rec = mutableExample("position-hedging-buy-partial-close.rev1.json");
    (rec.completeness as Record<string, unknown>).offline_intervals = [
      { from_msc: 1795422000000, to_msc: 1795422600000 },
    ];
    expect(issuePaths(positionRecordSchema.safeParse(rec))).toContain("completeness.management_data_complete");
  });

  it("rejects unknown fields (strict objects) so a typo cannot be silently ignored", () => {
    const rec = mutableExample("position-hedging-buy-partial-close.rev1.json");
    rec.pips = 12;
    expect(positionRecordSchema.safeParse(rec).success).toBe(false);
  });

  it("rejects a non-15-minute broker UTC offset", () => {
    const rec = mutableExample("position-hedging-buy-partial-close.rev1.json");
    rec.server_utc_offset_sec = 7201;
    expect(issuePaths(positionRecordSchema.safeParse(rec))).toContain("server_utc_offset_sec");
  });

  it(`caps a positions batch at ${MAX_RECORDS_PER_BATCH} records and requires at least one`, () => {
    const envelope = (n: number) => ({
      schema_version: 1,
      connector_version: "1.0.0",
      instance_id: "3f2a9c0d4b1e4e7a9c6d2b8f0a1e5c37",
      sent_at_msc: 1795694400000,
      records: Array.from({ length: n }, () => ({})),
    });
    expect(positionsRequestSchema.safeParse(envelope(MAX_RECORDS_PER_BATCH)).success).toBe(true);
    expect(positionsRequestSchema.safeParse(envelope(MAX_RECORDS_PER_BATCH + 1)).success).toBe(false);
    expect(positionsRequestSchema.safeParse(envelope(0)).success).toBe(false);
  });
});
