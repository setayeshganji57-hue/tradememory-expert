/** Usage: npm run connector:gen-fixtures — rewrites TestFixtures.mqh. */
import { writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { renderMqlFixtures } from "./mql-fixtures.ts";

const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const out = path.join(repoRoot, "mql5/Include/TradeMemoryExpert/TestFixtures.mqh");
writeFileSync(out, renderMqlFixtures(path.join(repoRoot, "fixtures/cases")));
console.log(`wrote ${path.relative(repoRoot, out)}`);
