import { describe, expect, it } from "vitest";
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, readdirSync, statSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { FORBIDDEN, scan } from "../scripts/guard.ts";
import { renderMqlFixtures } from "../scripts/mql-fixtures.ts";
import { BAR_MS, DAY_MS, GAP_THRESHOLD_MS, VOLUME_UNITS_PER_LOT, FORMULA_VERSION, CASE_FORMAT, LEFT_ON_TABLE_MINUTES } from "../src/rebuild.ts";

/**
 * Connector C1 — the tooling around the calculation:
 *  - the read-only guard (brief D3) really fails on a trade function;
 *  - the MQL5 test fixtures are exactly the JSON fixtures (no drift);
 *  - `npm run connector:audit` passes a matching file and fails a tampered one;
 *  - the MQL5 constants equal the TypeScript constants;
 *  - MQL5 sources are plain ASCII (MetaEditor may read UTF-8 without a BOM as ANSI).
 */

const root = path.resolve(__dirname, "..");
const mqlDir = path.join(root, "mql5");
const casesDir = path.join(root, "fixtures/cases");
const NODE_FLAGS = ["--disable-warning=MODULE_TYPELESS_PACKAGE_JSON"];

function runScript(script: string, args: string[]): { code: number; out: string } {
  try {
    const out = execFileSync(process.execPath, [...NODE_FLAGS, path.join(root, script), ...args], { encoding: "utf-8", stdio: "pipe" });
    return { code: 0, out };
  } catch (e) {
    const err = e as { status: number; stdout: string; stderr: string };
    return { code: err.status, out: `${err.stdout}${err.stderr}` };
  }
}

function listFiles(dir: string): string[] {
  return readdirSync(dir).flatMap((n) => {
    const full = path.join(dir, n);
    return statSync(full).isDirectory() ? listFiles(full) : [full];
  });
}

describe("read-only guard (npm run guard)", () => {
  it("scans the real MQL5 sources and finds no trade function", () => {
    const { files, hits } = scan(mqlDir);
    expect(files.length).toBeGreaterThanOrEqual(10);
    expect(hits).toEqual([]);
  });

  it("the CLI passes on the real sources", () => {
    const r = runScript("scripts/guard.ts", []);
    expect(r.code, r.out).toBe(0);
    expect(r.out).toContain("guard passed");
  });

  it.each(FORBIDDEN)("the CLI FAILS when a file mentions %s", (token) => {
    const dir = mkdtempSync(path.join(tmpdir(), "tm-guard-"));
    writeFileSync(path.join(dir, "Bad.mq5"), `void OnTick()\n  {\n   // uses ${token}\n  }\n`);
    const r = runScript("scripts/guard.ts", [dir]);
    expect(r.code).toBe(1);
    expect(r.out).toContain(token);
  });

  it("the CLI FAILS on an empty directory instead of passing vacuously", () => {
    const dir = mkdtempSync(path.join(tmpdir(), "tm-guard-empty-"));
    const r = runScript("scripts/guard.ts", [dir]);
    expect(r.code).toBe(1);
  });
});

describe("MQL5 fixtures are generated from the JSON fixtures", () => {
  it("TestFixtures.mqh is up to date (run `npm run gen-fixtures` if this fails)", () => {
    const onDisk = readFileSync(path.join(mqlDir, "Include/TradeMemoryExpert/TestFixtures.mqh"), "utf-8");
    expect(onDisk).toBe(renderMqlFixtures(casesDir));
  });

  it("embeds all 23 fixtures", () => {
    expect(renderMqlFixtures(casesDir)).toContain("#define TM_FIXTURE_COUNT 23");
  });
});

describe("npm run audit", () => {
  it("passes a fixture whose stored result matches (every value MATCH)", () => {
    const r = runScript("scripts/audit.ts", [path.join(casesDir, "F11.json")]);
    expect(r.code, r.out).toBe(0);
    expect(r.out).toContain("AUDIT PASSED");
    expect(r.out).not.toContain("DIFFERENT");
  });

  it("FAILS and names the field when a stored value was changed", () => {
    const dir = mkdtempSync(path.join(tmpdir(), "tm-audit-"));
    const c = JSON.parse(readFileSync(path.join(casesDir, "F07.json"), "utf-8")) as {
      expected: { logical: { excursion: { mae_money_derived: number } }[] };
    };
    c.expected.logical[0]!.excursion.mae_money_derived = 5; // the hand value is 20.00
    const file = path.join(dir, "tampered.json");
    writeFileSync(file, JSON.stringify(c));
    const r = runScript("scripts/audit.ts", [file, "--only-differences"]);
    expect(r.code).toBe(1);
    expect(r.out).toContain("logical[0].excursion.mae_money_derived");
    expect(r.out).toContain("DIFFERENT");
    expect(r.out).toContain("AUDIT FAILED");
  });

  it("validates a contract record and rejects a broken one", () => {
    const good = path.join(root, "fixtures/records/position-hedging-sell-no-sl.rev2.json");
    expect(runScript("scripts/audit.ts", [good]).code).toBe(0);
    const dir = mkdtempSync(path.join(tmpdir(), "tm-audit-rec-"));
    const rec = JSON.parse(readFileSync(good, "utf-8")) as Record<string, unknown>;
    rec.position_id = 700000301; // a number instead of a digit string
    const bad = path.join(dir, "bad.json");
    writeFileSync(bad, JSON.stringify(rec));
    const r = runScript("scripts/audit.ts", [bad]);
    expect(r.code).toBe(1);
    expect(r.out).toContain("INVALID position_id");
  });
});

describe("MQL5 and TypeScript agree on constants", () => {
  const config = readFileSync(path.join(mqlDir, "Include/TradeMemoryExpert/Config.mqh"), "utf-8");
  const define = (name: string): string => {
    const m = config.match(new RegExp(`#define\\s+${name}\\s+(\\S+)`));
    if (!m) throw new Error(`${name} not defined in Config.mqh`);
    return m[1]!;
  };

  it("thresholds and units", () => {
    expect(Number(define("TM_UNITS_PER_LOT"))).toBe(VOLUME_UNITS_PER_LOT);
    expect(Number(define("TM_GAP_THRESHOLD_MS"))).toBe(GAP_THRESHOLD_MS);
    expect(Number(define("TM_BAR_MS"))).toBe(BAR_MS);
    expect(Number(define("TM_DAY_MS"))).toBe(DAY_MS);
    expect(Number(define("TM_POST_MAX_MS"))).toBe(LEFT_ON_TABLE_MINUTES * 60_000);
    expect(Number(define("TM_REV2_DELAY_MS"))).toBe(LEFT_ON_TABLE_MINUTES * 60_000 + 60_000);
    expect(Number(define("TM_ALIVE_GAP_MS"))).toBe(10_000);
    expect(Number(define("TM_FETCH_ATTEMPTS"))).toBe(5);
    expect(Number(define("TM_FETCH_RETRY_MS"))).toBe(2_000);
  });

  it("formula version and case format", () => {
    expect(define("TM_FORMULA_VERSION")).toBe(`"${FORMULA_VERSION}"`);
    expect(define("TM_CASE_FORMAT")).toBe(`"${CASE_FORMAT}"`);
  });

  it("the connector version is a semver the contract accepts", () => {
    expect(define("TM_CONNECTOR_VERSION")).toMatch(/^"\d+\.\d+\.\d+"$/);
  });
});

describe("MQL5 sources", () => {
  it("declare an MT5 file version the MQL5 Market accepts (major >= 1, x.yy) — MetaEditor warned on \"0.10\"", () => {
    const programs = listFiles(mqlDir).filter((f) => f.endsWith(".mq5"));
    expect(programs.length).toBe(2);
    for (const file of programs) {
      const m = readFileSync(file, "utf-8").match(/^#property\s+version\s+"([^"]*)"\s*$/m);
      expect(m, `${path.relative(root, file)} has no #property version on its own line`).not.toBeNull();
      expect(m![1], path.relative(root, file)).toMatch(/^[1-9][0-9]{0,2}\.[0-9]{1,3}$/);
    }
  });

  it("include only our own files, by full TradeMemoryExpert path (a bare \"Types.mqh\" can resolve to another file; suspected cause of 44 errors on the founder's Mac)", () => {
    const shipped = new Set(listFiles(path.join(mqlDir, "Include/TradeMemoryExpert")).map((f) => path.basename(f)));
    for (const file of listFiles(mqlDir)) {
      const lines = readFileSync(file, "utf-8").split("\n");
      lines.forEach((line, i) => {
        if (!/^\s*#include\b/.test(line)) return;
        const where = `${path.relative(root, file)}:${i + 1}`;
        const m = line.match(/^\s*#include\s+<TradeMemoryExpert\\([A-Za-z]+\.mqh)>\s*$/);
        expect(m, `${where} must use #include <TradeMemoryExpert\\File.mqh>: ${line.trim()}`).not.toBeNull();
        expect(shipped.has(m![1]!), `${where} includes a file we do not ship: ${m![1]}`).toBe(true);
      });
    }
  });

  it("never reuse a class member's name for a method parameter or local variable (MetaEditor warns: 'declaration hides member')", () => {
    const problems: string[] = [];
    for (const file of listFiles(mqlDir).filter((f) => /\.(mq5|mqh)$/.test(f))) {
      const src = readFileSync(file, "utf-8");
      for (const cls of src.matchAll(/\nclass\s+(\w+)\s*\n\s*\{([\s\S]*?)\n {2}\};/g)) {
        const body = cls[2]!;
        const members = new Set<string>();
        for (const line of body.split("\n")) {
          const f = line.match(/^ {3}(?:const\s+)?[A-Za-z_]\w*\s+\*?([A-Za-z_]\w*)(?:\[[^\]]*\])?;/);
          if (f) members.add(f[1]!);
        }
        for (const sig of body.matchAll(/^ {3}[\w\s*&]*?\b(\w+)\s*\(([^)]*)\)\s*$/gm)) {
          if (["if", "for", "while", "switch", "return"].includes(sig[1]!)) continue; // statements, not signatures
          for (const part of sig[2]!.split(",")) {
            const name = part.replace(/\[\]/g, "").trim().split(/[\s&*]+/).pop() ?? "";
            if (members.has(name)) problems.push(`${path.relative(root, file)}: ${cls[1]}.${sig[1]}() parameter '${name}'`);
          }
        }
        for (const line of body.split("\n")) {
          const d = line.match(/^ {6,}(?:const\s+)?(?:int|long|ulong|uint|double|bool|string|color|ushort|datetime|[A-Z]\w+)\s+\*?([A-Za-z_]\w*)\s*(?:=|;|\[)/);
          if (d && members.has(d[1]!)) problems.push(`${path.relative(root, file)}: ${cls[1]} local '${d[1]}'`);
        }
      }
    }
    expect(problems).toEqual([]);
  });

  it("dashboard updates objects in place: delete-all only when the expert stops (re-creating every object made the table blink in the founder's recording)", () => {
    const src = readFileSync(path.join(mqlDir, "Include/TradeMemoryExpert/Dashboard.mqh"), "utf-8");
    const calls = [...src.matchAll(/ObjectsDeleteAll\(/g)].length;
    expect(calls).toBe(1);
    const destroy = src.match(/void\s+Destroy\(void\)\s*\{([\s\S]*?)\n {5}\}/);
    expect(destroy, "Destroy() not found").not.toBeNull();
    expect(destroy![1]).toContain("ObjectsDeleteAll(");
    // nothing visible changed -> no redraw (only the status label may be updated)
    expect(src).toMatch(/if\(sig==m_sig\)\s*\{[\s\S]{0,400}?return;\s*\}/);
    const ea = readFileSync(path.join(mqlDir, "Experts/TradeMemoryExpert.mq5"), "utf-8");
    expect(ea).not.toContain("ObjectsDeleteAll(");
  });

  it("dashboard never waits for the chart while drawing (ObjectFind/ObjectGet/ObjectsTotal/ObjectName are synchronous; ~800 calls per redraw made the table slow)", () => {
    const dash = readFileSync(path.join(mqlDir, "Include/TradeMemoryExpert/Dashboard.mqh"), "utf-8");
    const ea = readFileSync(path.join(mqlDir, "Experts/TradeMemoryExpert.mq5"), "utf-8");
    for (const src of [dash, ea]) {
      expect(src).not.toMatch(/\b(ObjectFind|ObjectGetInteger|ObjectGetDouble|ObjectGetString|ObjectsTotal|ObjectName)\(/);
    }
    // the measuring font is selected in one place only (cached per size)
    expect([...dash.matchAll(/TextSetFont\(/g)].length).toBe(1);
  });

  it("are plain ASCII", () => {
    for (const file of listFiles(mqlDir)) {
      const bad = readFileSync(file, "utf-8").split("\n").findIndex((l) => /[^\x00-\x7f]/.test(l));
      expect(bad, `${path.relative(root, file)}: non-ASCII on line ${bad + 1}`).toBe(-1);
    }
  });

  it("contain the expected files", () => {
    const rel = listFiles(mqlDir).map((f) => path.relative(mqlDir, f)).sort();
    expect(rel).toEqual([
      "Experts/TradeMemoryExpert.mq5",
      "Include/TradeMemoryExpert/CaseJson.mqh",
      "Include/TradeMemoryExpert/Config.mqh",
      "Include/TradeMemoryExpert/Dashboard.mqh",
      "Include/TradeMemoryExpert/Export.mqh",
      "Include/TradeMemoryExpert/History.mqh",
      "Include/TradeMemoryExpert/Jobs.mqh",
      "Include/TradeMemoryExpert/Json.mqh",
      "Include/TradeMemoryExpert/Log.mqh",
      "Include/TradeMemoryExpert/Rebuild.mqh",
      "Include/TradeMemoryExpert/Rows.mqh",
      "Include/TradeMemoryExpert/TestFixtures.mqh",
      "Include/TradeMemoryExpert/Types.mqh",
      "Scripts/TradeMemoryExpertTests.mq5",
    ]);
  });
});

