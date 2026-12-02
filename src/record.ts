/**
 * Builds a contract v1 position record (lib/connector/schema.ts) from one
 * logical result of the reference calculator (rebuild.ts).
 *
 * This is the mapping the EA's record writer mirrors: the calculation runs
 * in SERVER milliseconds, and only here are times converted to UTC
 * (SPEC §10: utc = server − server_utc_offset_sec × 1000).
 */
import type { PositionRecord } from "./schema.ts";
import { FORMULA_VERSION, type CaseDeal, type LogicalResult } from "./rebuild.ts";

export type RecordMeta = {
  revision: 1 | 2;
  connector_version: string;
  account: PositionRecord["account"];
  symbol: { raw: string; digits: number; point: number; contract_size: number };
  position_id: string;
  /** Every deal of the position (server times), as given to the calculator. */
  deals: CaseDeal[];
  server_utc_offset_sec: number;
  /** UTC ms. */
  server_utc_offset_captured_at_msc: number;
  alive_gap_threshold_ms: number;
  /** Offline intervals in SERVER ms (converted here). */
  offline_intervals_server: { from_msc: number; to_msc: number }[];
};

export function toContractRecord(r: LogicalResult, meta: RecordMeta): PositionRecord {
  const off = meta.server_utc_offset_sec * 1000;
  const utc = (t: number) => t - off;
  const utcOrNull = (t: number | null) => (t === null ? null : t - off);
  const byTicket = new Map(meta.deals.map((d) => [d.ticket, d] as const));

  const deals = r.deals.map((ref) => {
    const d = byTicket.get(ref.ticket);
    if (!d) throw new Error(`deal ${ref.ticket} missing from meta.deals`);
    return {
      ticket: d.ticket,
      order: d.order,
      position_id: d.position_id,
      entry: d.entry,
      type: d.type,
      time_msc: utc(d.time_msc),
      price: d.price,
      volume: d.volume,
      commission: d.commission,
      swap: d.swap,
      fee: d.fee,
      profit: d.profit,
      reason: d.reason as PositionRecord["deals"][number]["reason"],
      sl: d.sl !== null && d.sl > 0 ? d.sl : null,
      tp: d.tp !== null && d.tp > 0 ? d.tp : null,
      magic: d.magic,
      comment: d.comment,
      attribution: ref.attribution,
    };
  });

  const ex = r.excursion;
  const segments = ex.segments.map((s) => ({ ...s, from_msc: utc(s.from_msc), to_msc: utc(s.to_msc) }));
  const excursion =
    ex.precision === "unavailable"
      ? {
          precision: "unavailable" as const,
          price_side: ex.price_side,
          mae_points: null,
          mae_price: null,
          mae_time_msc: null,
          mfe_points: null,
          mfe_price: null,
          mfe_time_msc: null,
          mae_money_derived: null,
          mfe_money_derived: null,
          tick_count: 0 as const,
          longest_gap_ms: null,
          segments,
        }
      : {
          ...ex,
          mae_time_msc: utcOrNull(ex.mae_time_msc),
          mfe_time_msc: utcOrNull(ex.mfe_time_msc),
          segments,
        };

  const offline = meta.offline_intervals_server.map((i) => ({ from_msc: utc(i.from_msc), to_msc: utc(i.to_msc) }));

  return {
    schema_version: 1,
    revision: meta.revision,
    connector_version: meta.connector_version,
    formula_version: FORMULA_VERSION,
    account: meta.account,
    logical_position_id: r.logical_position_id,
    position_id: meta.position_id,
    symbol: {
      raw: meta.symbol.raw,
      normalized: null,
      digits: meta.symbol.digits,
      point: meta.symbol.point,
      contract_size: meta.symbol.contract_size,
    },
    direction: r.direction,
    open_time_msc: utc(r.open_time_msc),
    close_time_msc: utc(r.close_time_msc),
    server_utc_offset_sec: meta.server_utc_offset_sec,
    server_utc_offset_captured_at_msc: meta.server_utc_offset_captured_at_msc,
    deals,
    risk: r.risk,
    sl_tp_events: r.sl_tp_events.map((e) => ({ ...e, time_msc: utc(e.time_msc) })),
    excursion: excursion as PositionRecord["excursion"],
    post_exit:
      r.post_exit === null
        ? null
        : {
            ...r.post_exit,
            windows: r.post_exit.windows.map((w) => ({
              ...w,
              minutes: w.minutes as 15 | 60 | 240,
              from_msc: utc(w.from_msc),
              to_msc: utc(w.to_msc),
              best_time_msc: utcOrNull(w.best_time_msc),
              worst_time_msc: utcOrNull(w.worst_time_msc),
              tp_hit_time_msc: utcOrNull(w.tp_hit_time_msc),
              sl_hit_time_msc: utcOrNull(w.sl_hit_time_msc),
            })),
            left_on_table: {
              ...r.post_exit.left_on_table,
              minutes: 1440 as const,
              from_msc: utc(r.post_exit.left_on_table.from_msc),
              to_msc: utc(r.post_exit.left_on_table.to_msc),
              end_time_msc: utcOrNull(r.post_exit.left_on_table.end_time_msc),
              best_time_msc: utcOrNull(r.post_exit.left_on_table.best_time_msc),
            },
          },
    completeness: {
      management_data_complete: offline.length === 0,
      alive_gap_threshold_ms: meta.alive_gap_threshold_ms,
      offline_intervals: offline,
    },
    totals: r.totals,
  };
}
