import { describe, expect, it } from "vitest";
import { readFileSync, readdirSync } from "node:fs";
import path from "node:path";
import { rebuildCase, type CaseInput } from "../src/rebuild.ts";
import { fixtureRecords, TEST_PIP_SIZES_TEXT } from "../src/fixture-records.ts";
import { parsePipSizes, rowFromRecord, type Row } from "../src/rows.ts";
import { positionRecordSchema } from "../src/schema.ts";

/**
 * E1 — the dashboard table's numbers, checked against values calculated
 * by hand (shown next to each expectation). The MT5 test script then has
 * to produce exactly the same rows for all 23 fixtures (parity).
 */

const casesDir = path.resolve(__dirname, "../fixtures/cases");
const PIPS = parsePipSizes(TEST_PIP_SIZES_TEXT).sizes;

function rowsFor(id: string): Row[] {
  const c = JSON.parse(readFileSync(path.join(casesDir, `${id}.json`), "utf-8")) as { input: CaseInput };
  return fixtureRecords(c.input, rebuildCase(c.input), "0.2.0").map((r) => rowFromRecord(r, PIPS));
}

describe("rows — hand-calculated values", () => {
  it("F04 basic buy", () => {
    const r = rowsFor("F04")[0]!;
    expect(r.lots).toBe(0.1);
    expect(r.realized_points).toBe(400); // 2004.00 - 2000.00 = 4.00 -> 400 points
    expect(r.realized_pips).toBe(40); // 400 x 0.01 / 0.1
    expect(r.exit_efficiency_pct).toBe(78.4); // 400 / 510 = 78.43 %
    expect(r.r_multiple).toBe(0.8); // 400 / 500
    expect(r.duration_minutes).toBe(9.8); // (600 s - 10 s) / 60 = 9.83
    expect(r.mae_minutes).toBe(1.8); // (120 s - 10 s) / 60 = 1.83
    expect(r.mfe_minutes).toBe(4.8); // (300 s - 10 s) / 60 = 4.83
    expect(r.mae_pips).toBe(21); // 210 x 0.01 / 0.1
    expect(r.mfe_pips).toBe(51); // 510 x 0.01 / 0.1
    expect(r.gross_profit).toBe(40); // P/L before costs: 0.10 lot x 100 x 4.00
    expect(r.commission).toBe(-1); // -0.50 on each of the 2 deals, shown separately
    expect(r.swap).toBe(0);
    expect(r.fee).toBe(0);
    expect(r.sl_tp_changes).toBe(0);
    expect(r.precision).toBe("tick");
    expect(r.post_exit_available).toBe(false);
  });

  it("F06 partial close: exit price is the volume-weighted average of both closes", () => {
    const r = rowsFor("F06")[0]!;
    expect(r.lots).toBe(0.2);
    expect(r.exit_vwap).toBe(2004); // (0.1 x 2003 + 0.1 x 2005) / 0.2
    expect(r.realized_points).toBe(400);
    expect(r.exit_efficiency_pct).toBe(80); // 400 / 500
    expect(r.r_multiple).toBe(1.33); // 400 / 300
    expect(r.duration_minutes).toBe(33.3); // 2000 s / 60
    expect(r.mae_minutes).toBe(3.3); // 200 s / 60
    expect(r.mfe_minutes).toBe(33.3);
    expect(r.gross_profit).toBe(80); // 30.00 + 50.00
    expect(r.commission).toBe(-2.8); // -1.40 - 0.70 - 0.70
    expect(r.sl_tp_changes).toBe(1); // SL 1997 -> 2000 seen on the last close
    expect(r.final_sl).toBe(2000);
  });

  it("F11 netting reversal: two rows, one per logical trade", () => {
    const [a, b] = rowsFor("F11");
    expect(a!.logical_position_id).toBe("9001");
    expect(a!.realized_points).toBe(100); // 1.10100 - 1.10000
    expect(a!.exit_efficiency_pct).toBe(66.7); // 100 / 150
    expect(a!.realized_pips).toBe(10); // 100 x 0.00001 / 0.0001
    expect(a!.mae_pips).toBe(5);
    expect(a!.mfe_minutes).toBe(6.7); // 400 s / 60
    expect(a!.gross_profit).toBe(100); // the reversal's profit belongs to the closing part
    expect(a!.commission).toBe(-7); // -3.50 own entry + -3.50 share of the reversal
    expect(b!.logical_position_id).toBe("9001:1");
    expect(b!.direction).toBe("sell");
    expect(b!.realized_points).toBe(50); // 1.10100 - 1.10050 (a sell)
    expect(b!.exit_efficiency_pct).toBe(71.4); // 50 / 70
    expect(b!.mae_minutes).toBe(3.3); // (800 s - 600 s) / 60
    expect(b!.r_multiple).toBeNull(); // no SL -> no R
  });

  it("F15 M1 estimate: an excursion time inside the entry minute is shown as 0, never negative", () => {
    const r = rowsFor("F15")[0]!;
    expect(r.realized_points).toBe(150); // 2000.00 - 1998.50 (a sell)
    expect(r.exit_efficiency_pct).toBe(76.9); // 150 / 195
    expect(r.r_multiple).toBe(0.75); // 150 / 200
    expect(r.mae_minutes).toBe(0); // bar T is 30 s before the entry
    expect(r.mfe_minutes).toBe(0.5); // bar T+60 s is 30 s after the entry
    expect(r.precision).toBe("m1_estimated");
    expect(r.post_exit_available).toBe(true);
  });

  it("F16 losing trade: negative R, no exit efficiency", () => {
    const r = rowsFor("F16")[0]!;
    expect(r.realized_points).toBe(-120); // 1998.80 - 2000.00
    expect(r.realized_pips).toBe(-12);
    expect(r.exit_efficiency_pct).toBeNull(); // only defined for a winning exit
    expect(r.r_multiple).toBe(-1.2); // -120 / 100
  });

  it("F19 no price data: every excursion value is blank (null), never 0", () => {
    const r = rowsFor("F19")[0]!;
    expect(r.mae_points).toBeNull();
    expect(r.mae_money_derived).toBeNull();
    expect(r.mae_pips).toBeNull();
    expect(r.mae_minutes).toBeNull();
    expect(r.mfe_points).toBeNull();
    expect(r.exit_efficiency_pct).toBeNull();
    expect(r.realized_points).toBe(100); // the deals are still known
    expect(r.precision).toBe("unavailable");
  });

  it("F22 left on the table: the SL at close ends the count; size = the lots closed last", () => {
    const r = rowsFor("F22")[0]!;
    expect(r.left_end).toBe("sl");
    expect(r.left_points).toBe(350); // best 2007.50 before the SL tick 2001.00; 2007.50 - 2004.00
    expect(r.left_pips).toBe(35); // 350 x 0.01 / 0.1
    expect(r.left_money_derived).toBe(35); // 350 x 0.10 lot x 1.00 (not the 0.20 opened)
  });

  it("F23 left on the table: SL not reached within 24 h -> a minimum", () => {
    const r = rowsFor("F23")[0]!;
    expect(r.left_end).toBe("not_reached");
    expect(r.left_points).toBe(200); // 1.09900 - 1.09700 (a sell, Ask side)
    expect(r.left_pips).toBe(20); // 200 x 0.00001 / 0.0001
    expect(r.left_money_derived).toBe(60); // 200 x 0.30 x 1.00
  });

  it("F17 left on the table is capped at the TP; F19 (no SL) is blank, never 0", () => {
    const a = rowsFor("F17")[0]!;
    expect(a.left_end).toBe("tp");
    expect(a.left_points).toBe(300); // TP 2006.00 - exit 2003.00, although the bid reached 2006.10
    expect(a.left_money_derived).toBe(30);
    const b = rowsFor("F19")[0]!;
    expect(b.left_end).toBe("no_sl");
    expect(b.left_points).toBeNull();
    expect(b.left_pips).toBeNull();
    expect(b.left_money_derived).toBeNull();
    const c = rowsFor("F04")[0]!; // revision 1: no post-exit data yet
    expect(c.left_end).toBeNull();
    expect(c.left_points).toBeNull();
  });

  it("a symbol with no configured pip size has blank pip values (no built-in pip table)", () => {
    const c = JSON.parse(readFileSync(path.join(casesDir, "F04.json"), "utf-8")) as { input: CaseInput };
    const rec = fixtureRecords(c.input, rebuildCase(c.input), "0.2.0")[0]!;
    const r = rowFromRecord(rec, {});
    expect(r.mae_pips).toBeNull();
    expect(r.mfe_pips).toBeNull();
    expect(r.realized_pips).toBeNull();
    expect(r.mae_points).toBe(210);
  });
});

describe("rows — every fixture produces valid records and complete rows", () => {
  const ids = readdirSync(casesDir).filter((f) => f.endsWith(".json")).map((f) => f.replace(".json", "")).sort();

  it.each(ids)("%s", (id) => {
    const c = JSON.parse(readFileSync(path.join(casesDir, `${id}.json`), "utf-8")) as { input: CaseInput };
    for (const rec of fixtureRecords(c.input, rebuildCase(c.input), "0.2.0")) {
      expect(positionRecordSchema.safeParse(rec).success).toBe(true);
      const row = rowFromRecord(rec, PIPS);
      expect(row.lots).toBeGreaterThan(0);
      expect(Number.isFinite(row.realized_points)).toBe(true);
    }
  });
});

describe("pip sizes input", () => {
  it("reads symbol=size pairs and reports malformed entries instead of guessing", () => {
    const { sizes, invalid } = parsePipSizes(" XAUUSD = 0.1 ; EURUSD=0.0001;; GBPUSD=abc; =0.1; US30=-1 ");
    expect(sizes).toEqual({ XAUUSD: 0.1, EURUSD: 0.0001 });
    expect(invalid).toEqual(["GBPUSD=abc", "=0.1", "US30=-1"]);
  });
});
