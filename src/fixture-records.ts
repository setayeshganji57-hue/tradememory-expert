/**
 * Builds position records from a fixture's calculation result with fixed,
 * synthetic account details. The MT5 test script (TradeMemoryExpertTests.mq5)
 * writes its records with exactly the same details, so the two sides can be
 * compared record-for-record and row-for-row.
 */
import type { PositionRecord } from "./schema.ts";
import type { CaseInput, CaseResult } from "./rebuild.ts";
import { toContractRecord } from "./record.ts";

/** Mirrors TMTestAccount() in TradeMemoryExpertTests.mq5. */
export const TEST_ACCOUNT = {
  login: "1000001",
  server: "TestBroker-Demo",
  company: "Synthetic Broker Ltd.",
  currency: "USD",
  trade_mode: "demo" as const,
};
export const TEST_CONTRACT_SIZE = 100;
export const TEST_OFFSET_SEC = 7200;
export const TEST_CAPTURED_AT_MSC = 0;
/** Mirrors the pip-size input used by the MT5 test script. */
export const TEST_PIP_SIZES_TEXT = "XAUUSD=0.1;EURUSD=0.0001";

export function fixtureRecords(input: CaseInput, result: CaseResult, connectorVersion: string): PositionRecord[] {
  return result.logical.map((r) =>
    toContractRecord(r, {
      revision: r.post_exit === null ? 1 : 2,
      connector_version: connectorVersion,
      account: {
        ...TEST_ACCOUNT,
        currency_digits: input.account.currency_digits,
        margin_mode: input.account.margin_mode,
      },
      symbol: { raw: input.symbol.name, digits: input.symbol.digits, point: input.symbol.point, contract_size: TEST_CONTRACT_SIZE },
      position_id: input.deals[0]!.position_id,
      deals: input.deals,
      server_utc_offset_sec: TEST_OFFSET_SEC,
      server_utc_offset_captured_at_msc: TEST_CAPTURED_AT_MSC,
      alive_gap_threshold_ms: 10_000,
      // E1 has no live SL/TP tracking yet, so the EA reports the whole
      // trade as not tracked (SPEC §12); the fixture records do the same.
      offline_intervals_server: [{ from_msc: r.open_time_msc, to_msc: r.close_time_msc }],
    })
  );
}
