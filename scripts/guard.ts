/**
 * Read-only guard (connector brief, D3): fails if any file under the given
 * directory (default: connector/mql5) mentions a trade function or the
 * standard trade library — even in a comment. The EA must never place,
 * modify or close orders or positions.
 *
 * Usage: npm run guard [-- <dir>]
 */
import { readdirSync, readFileSync, statSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

export const FORBIDDEN = ["OrderSendAsync", "OrderSend", "CTrade", "Trade.mqh", "PositionClose", "PositionModify", "OrderModify"];

export type GuardHit = { file: string; line: number; token: string; text: string };

function listFiles(dir: string): string[] {
  const out: string[] = [];
  for (const name of readdirSync(dir)) {
    const full = path.join(dir, name);
    if (statSync(full).isDirectory()) out.push(...listFiles(full));
    else out.push(full);
  }
  return out;
}

export function scan(dir: string): { files: string[]; hits: GuardHit[] } {
  const files = listFiles(dir).sort();
  const hits: GuardHit[] = [];
  for (const file of files) {
    const lines = readFileSync(file, "utf-8").split(/\r?\n/);
    lines.forEach((text, i) => {
      for (const token of FORBIDDEN) {
        if (text.includes(token)) hits.push({ file, line: i + 1, token, text: text.trim() });
      }
    });
  }
  return { files, hits };
}

const isMain = process.argv[1] !== undefined && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (isMain) {
  const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
  const dir = path.resolve(process.argv[2] ?? path.join(repoRoot, "mql5"));
  const { files, hits } = scan(dir);
  if (files.length === 0) {
    console.error(`guard FAILED — no files found under ${dir} (refusing to pass on an empty directory)`);
    process.exit(1);
  }
  if (hits.length > 0) {
    console.error(`guard FAILED — ${hits.length} forbidden reference(s) found:`);
    for (const h of hits) console.error(`  ${path.relative(repoRoot, h.file)}:${h.line}  ${h.token}  →  ${h.text}`);
    process.exit(1);
  }
  console.log(`guard passed — ${files.length} file(s) scanned under ${path.relative(repoRoot, dir) || dir}, no trade functions referenced (${FORBIDDEN.join(", ")}).`);
}
