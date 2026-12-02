import { describe, expect, it } from "vitest";
import { readdirSync, readFileSync } from "node:fs";
import path from "node:path";
import {
  CASE_FORMAT,
  dailyChunks,
  pointsFromDiff,
  rebuildCase,
  RebuildError,
  roundHalfAway,
  type CaseInput,
  type CaseResult,
  type Tick,
} from "../src/rebuild.ts";
import { compareResults } from "../src/compare.ts";
import { toContractRecord } from "../src/record.ts";
import { positionRecordSchema } from "../src/schema.ts";

/**
 * Connector C1 — verification plan A, TypeScript side.
 *
 * Every case in connector/fixtures/cases/ carries hand-calculated expected
 * values (with the working in `hand_calculation`). The reference calculator
 * must reproduce every value exactly, after rounding each field to its
 * declared precision (src/compare.ts). The MQL5 test script runs
 * the same cases inside MT5.
 */

type CaseFile = {
  format: string;
  id: string;
  name: string;
  hand_calculation: string[];
  input: CaseInput;
  expected: CaseResult;
};

const casesDir = path.resolve(__dirname, "../fixtures/cases");
const caseFiles = readdirSync(casesDir).filter((f) => f.endsWith(".json")).sort();

function loadCase(file: string): CaseFile {
  return JSON.parse(readFileSync(path.join(casesDir, file), "utf-8")) as CaseFile;
}

function mismatches(c: CaseFile, actual: unknown) {
  return compareResults(c.expected, actual, {
    digits: c.input.symbol.digits,
    currencyDigits: c.input.account.currency_digits,
  }).filter((x) => !x.match);
}

describe("connector fixtures — inventory", () => {
  it("has all 14 fixtures the brief requires plus the C1 and E1.5 extras (23 in total)", () => {
    expect(caseFiles).toEqual(Array.from({ length: 23 }, (_, i) => `F${String(i + 1).padStart(2, "0")}.json`));
  });

  it.each(caseFiles)("%s is a well-formed case file with a hand calculation", (file) => {
    const c = loadCase(file);
    expect(c.format).toBe(CASE_FORMAT);
    expect(c.hand_calculation.length).toBeGreaterThan(0);
    expect(c.expected.logical.length).toBeGreaterThan(0);
  });
});

describe("connector parity — TypeScript reference reproduces every hand-calculated value", () => {
  it.each(caseFiles)("%s", (file) => {
    const c = loadCase(file);
    const diffs = mismatches(c, rebuildCase(c.input));
    expect(diffs, JSON.stringify(diffs.slice(0, 10), null, 2)).toEqual([]);
  });
});

describe("connector parity — the comparison can actually fail (controls)", () => {
  it("a single changed point value is reported, at the right path", () => {
    const c = loadCase("F06.json");
    const actual = rebuildCase(c.input);
    const tampered = structuredClone(actual);
    tampered.logical[0]!.excursion.mfe_points = 499;
    const diffs = mismatches(c, tampered);
    expect(diffs.map((d) => d.path)).toEqual(["logical[0].excursion.mfe_points"]);
  });

  it("a price that differs only beyond the symbol's digits matches; one that differs at the last digit does not", () => {
    const c = loadCase("F04.json");
    const actual = rebuildCase(c.input);
    const within = structuredClone(actual);
    within.logical[0]!.excursion.mae_price = 1997.9000001; // rounds to 1997.90
    expect(mismatches(c, within)).toEqual([]);
    const beyond = structuredClone(actual);
    beyond.logical[0]!.excursion.mae_price = 1997.91;
    expect(mismatches(c, beyond).map((d) => d.path)).toEqual(["logical[0].excursion.mae_price"]);
  });

  it("null and 0 are never treated as equal", () => {
    const c = loadCase("F19.json");
    const actual = rebuildCase(c.input);
    const tampered = structuredClone(actual);
    tampered.logical[0]!.excursion.mae_points = 0;
    expect(mismatches(c, tampered).map((d) => d.path)).toEqual(["logical[0].excursion.mae_points"]);
  });

  it("comparing one case's expectation with another case's result reports many differences", () => {
    const f04 = loadCase("F04.json");
    const f05 = loadCase("F05.json");
    expect(mismatches(f04, rebuildCase(f05.input)).length).toBeGreaterThan(10);
  });
});

describe("connector parity — SPEC rules checked independently of the fixtures", () => {
  it("F13: with one entry, the segment result equals the simple single-entry calculation", () => {
    const c = loadCase("F13.json");
    const r = rebuildCase(c.input).logical[0]!;
    const entry = c.input.deals.find((d) => d.entry === "in")!;
    const exit = c.input.deals.find((d) => d.entry === "out")!;
    const point = c.input.symbol.point;
    // Simple calculation, written independently: min/max Bid in [entry, exit].
    const bids = c.input.ticks.filter((t) => t[0] >= entry.time_msc && t[0] <= exit.time_msc).map((t) => t[1]);
    bids.push(exit.price);
    const simpleMae = Math.max(0, Math.round((entry.price - Math.min(...bids)) / point));
    const simpleMfe = Math.max(0, Math.round((Math.max(...bids) - entry.price) / point));
    expect(r.excursion.segments).toHaveLength(1);
    expect(r.excursion.mae_points).toBe(simpleMae);
    expect(r.excursion.mfe_points).toBe(simpleMfe);
    expect(r.excursion.segments[0]!.mae_points).toBe(simpleMae);
    expect(r.excursion.segments[0]!.mfe_points).toBe(simpleMfe);
  });

  it("F14: daily chunked retrieval returns every tick exactly once (no duplicate at midnight) and the same result", () => {
    const c = loadCase("F14.json");
    const open = c.input.deals[0]!.time_msc;
    const close = c.input.deals[1]!.time_msc;
    const chunks = dailyChunks(open, close);
    expect(chunks).toHaveLength(3);
    // Simulate one CopyTicksRange call per chunk (both bounds inclusive).
    const reassembled: Tick[] = [];
    for (const [from, to] of chunks) reassembled.push(...c.input.ticks.filter((t) => t[0] >= from && t[0] <= to));
    const window = c.input.ticks.filter((t) => t[0] >= open && t[0] <= close);
    expect(reassembled).toEqual(window);
    expect(reassembled).toHaveLength(349);
    const viaChunks = rebuildCase({ ...c.input, ticks: reassembled });
    expect(mismatches(c, viaChunks)).toEqual([]);
  });

  it("dailyChunks: one chunk inside a day; consecutive chunks never overlap or leave a gap", () => {
    const D = 1795392000000;
    expect(dailyChunks(D + 1000, D + 5000)).toEqual([[D + 1000, D + 5000]]);
    const chunks = dailyChunks(D + 1000, D + 3 * 86_400_000 + 7);
    for (let i = 1; i < chunks.length; i++) expect(chunks[i]![0]).toBe(chunks[i - 1]![1] + 1);
    expect(chunks[0]![0]).toBe(D + 1000);
    expect(chunks[chunks.length - 1]![1]).toBe(D + 3 * 86_400_000 + 7);
  });

  it("pointsFromDiff floors non-positive differences at 0 and rounds half away from zero", () => {
    expect(pointsFromDiff(-0.5, 0.01)).toBe(0);
    expect(pointsFromDiff(0, 0.01)).toBe(0);
    expect(pointsFromDiff(0.004, 0.01)).toBe(0);
    expect(pointsFromDiff(0.025, 0.01)).toBe(3); // 2.5 points, half rounds away from zero
    expect(pointsFromDiff(2000.15 - 1998.37, 0.01)).toBe(178);
  });

  it("roundHalfAway rounds half away from zero for both signs", () => {
    expect(roundHalfAway(2.5, 0)).toBe(3);
    expect(roundHalfAway(-2.5, 0)).toBe(-3);
    expect(roundHalfAway(-3.5 * 0.5, 2)).toBe(-1.75);
    expect(roundHalfAway(-2.8000000000000003, 2)).toBe(-2.8);
  });

  it("is deterministic: the same input gives the same output twice", () => {
    for (const file of caseFiles) {
      const c = loadCase(file);
      expect(rebuildCase(c.input)).toEqual(rebuildCase(c.input));
    }
  });
});

describe("connector parity — every fixture result maps to a valid contract v1 record", () => {
  it.each(caseFiles)("%s", (file) => {
    const c = loadCase(file);
    const result = rebuildCase(c.input);
    for (const r of result.logical) {
      const record = toContractRecord(r, {
        revision: r.post_exit === null ? 1 : 2,
        connector_version: "1.0.0",
        account: {
          login: "1000001",
          server: "TestBroker-Demo",
          company: "Synthetic Broker Ltd.",
          currency: "USD",
          currency_digits: c.input.account.currency_digits,
          margin_mode: c.input.account.margin_mode,
          trade_mode: "demo",
        },
        symbol: { raw: c.input.symbol.name, digits: c.input.symbol.digits, point: c.input.symbol.point, contract_size: 100 },
        position_id: c.input.deals[0]!.position_id,
        deals: c.input.deals,
        server_utc_offset_sec: 7200,
        server_utc_offset_captured_at_msc: r.close_time_msc - 7_200_000 + 1000,
        alive_gap_threshold_ms: 10_000,
        offline_intervals_server: [],
      });
      const parsed = positionRecordSchema.safeParse(record);
      expect(parsed.success, JSON.stringify(parsed.error?.issues ?? [], null, 2)).toBe(true);
      expect(record.open_time_msc).toBe(r.open_time_msc - 7_200_000);
    }
  });
});

describe("connector rebuild — malformed deal sequences are rejected, never guessed", () => {
  const base = loadCase("F04.json").input;
  const deal = base.deals[0]!;

  it("an exit with no open position", () => {
    expect(() => rebuildCase({ ...base, deals: [{ ...deal, entry: "out" }] })).toThrow(RebuildError);
  });

  it("closing more volume than is open", () => {
    expect(() =>
      rebuildCase({ ...base, deals: [deal, { ...base.deals[1]!, volume: 0.2 }] })
    ).toThrow(RebuildError);
  });

  it("a deal that belongs to another position", () => {
    expect(() => rebuildCase({ ...base, deals: [deal, { ...base.deals[1]!, position_id: "999" }] })).toThrow(RebuildError);
  });

  it("a reversal that does not exceed the open volume", () => {
    expect(() =>
      rebuildCase({ ...base, deals: [deal, { ...base.deals[1]!, entry: "inout" }] })
    ).toThrow(RebuildError);
  });

  it("a still-open position yields no logical trade and open_remainder = true", () => {
    const r = rebuildCase({ ...base, deals: [deal] });
    expect(r.logical).toEqual([]);
    expect(r.open_remainder).toBe(true);
  });
});
