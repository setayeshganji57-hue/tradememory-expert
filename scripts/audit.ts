/**
 * npm run audit -- <file> [<file> ...] [--only-differences]
 *
 * For an EA audit export or a fixture ("format": "tm-connector-case/1"):
 * recomputes the result with the TypeScript reference calculator from the
 * file's own input and compares it with the result stored in the file,
 * number by number (MATCH / DIFFERENT), at each field's declared precision.
 *
 * For a contract record written by the EA ("schema_version": 1): validates
 * it against the zod contract (src/schema.ts).
 *
 * Exit code 0 only if every file fully matches / validates.
 */
import { readFileSync } from "node:fs";
import { rebuildCase, CASE_FORMAT, type CaseInput } from "../src/rebuild.ts";
import { compareResults } from "../src/compare.ts";
import { positionRecordSchema } from "../src/schema.ts";

function fmt(v: unknown): string {
  return v === undefined ? "(missing)" : JSON.stringify(v);
}

function auditFile(file: string, onlyDiffs: boolean): boolean {
  let data: Record<string, unknown>;
  try {
    data = JSON.parse(readFileSync(file, "utf-8")) as Record<string, unknown>;
  } catch (e) {
    console.log(`\n${file}\n  ERROR: cannot read JSON (${(e as Error).message})`);
    return false;
  }

  if (data.format === CASE_FORMAT) {
    const input = data.input as CaseInput;
    let actual;
    try {
      actual = rebuildCase(input);
    } catch (e) {
      console.log(`\n${file}\n  ERROR: the reference calculator rejected this input: ${(e as Error).message}`);
      return false;
    }
    const rows = compareResults(data.expected, actual, { digits: input.symbol.digits, currencyDigits: input.account.currency_digits });
    const bad = rows.filter((r) => !r.match);
    console.log(`\n${file}  (${String(data.id ?? "")})`);
    console.log(`  ${"field".padEnd(58)} ${"in file (EA)".padEnd(20)} ${"recomputed (TS)".padEnd(20)} result`);
    for (const r of rows) {
      if (onlyDiffs && r.match) continue;
      console.log(`  ${r.path.padEnd(58)} ${fmt(r.expected).padEnd(20)} ${fmt(r.actual).padEnd(20)} ${r.match ? "MATCH" : "DIFFERENT"}`);
    }
    console.log(`  → ${rows.length - bad.length}/${rows.length} values MATCH${bad.length ? `, ${bad.length} DIFFERENT` : ""}`);
    return bad.length === 0;
  }

  if (data.schema_version === 1) {
    const parsed = positionRecordSchema.safeParse(data);
    console.log(`\n${file}  (contract record ${String(data.logical_position_id ?? "")}, revision ${String(data.revision ?? "")})`);
    if (parsed.success) {
      console.log("  → valid contract v1 record");
      return true;
    }
    for (const issue of parsed.error.issues) console.log(`  INVALID ${issue.path.join(".")}: ${issue.message}`);
    return false;
  }

  console.log(`\n${file}\n  ERROR: not a connector case file or contract record`);
  return false;
}

const args = process.argv.slice(2);
const onlyDiffs = args.includes("--only-differences");
const files = args.filter((a) => !a.startsWith("--"));
if (files.length === 0) {
  console.error("usage: npm run audit -- <file> [<file> ...] [--only-differences]");
  process.exit(2);
}
let allOk = true;
for (const f of files) allOk = auditFile(f, onlyDiffs) && allOk;
console.log(`\n${allOk ? "AUDIT PASSED" : "AUDIT FAILED"} — ${files.length} file(s)`);
process.exit(allOk ? 0 : 1);
