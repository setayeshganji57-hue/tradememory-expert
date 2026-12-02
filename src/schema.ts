/**
 * TradeMemory MT5 Connector — data contract v1 (zod).
 *
 * This file is the single source of truth for the shape of everything the
 * EA sends and the API returns. connector/docs/DATA_CONTRACT.md describes
 * the same contract in plain language; if the two ever disagree, this file
 * wins and the document is wrong.
 *
 * Status (C0): contract only. No route handler imports this yet.
 *
 * Conventions (see DATA_CONTRACT.md §2):
 *  - Every `*_msc` value is UTC milliseconds since 1970-01-01.
 *  - MT5 identifiers (login, tickets, position_id, order, magic) are sent
 *    as strings of digits, never JSON numbers. MT5 tickets are 64-bit
 *    unsigned integers and a JSON number loses precision above 2^53 —
 *    the same reason account_positions.ticket is `text` (Phase 3 §B).
 *  - A price level of "not set" (MT5 reports 0.0) is sent as null and
 *    documented as "not set" — never as 0.
 *  - Unknown values are null, never 0 (CLAUDE.md rule 4).
 */
import { z } from "zod";

export const CONTRACT_SCHEMA_VERSION = 1 as const;

/** Hard cap on records per POST /positions batch (EA batches at most 50). */
export const MAX_RECORDS_PER_BATCH = 50;

/** Post-exit observation windows, in minutes (SPEC.md §7). */
export const POST_EXIT_WINDOWS_MINUTES = [15, 60, 240] as const;

// ------------------------------------------------------------------
// Primitives
// ------------------------------------------------------------------

const digitString = z
  .string()
  .regex(/^[0-9]{1,20}$/, "must be a string of 1–20 digits (MT5 64-bit identifier)");

const utcMsc = z.number().int().nonnegative();

const price = z.number().finite().positive();
const nullableLevel = price.nullable(); // null = level not set
const money = z.number().finite();
const volume = z.number().finite().positive();
const nonNegInt = z.number().int().nonnegative();

const semver = z.string().regex(/^\d+\.\d+\.\d+$/, "must be MAJOR.MINOR.PATCH");

// ------------------------------------------------------------------
// Account and symbol
// ------------------------------------------------------------------

export const accountSchema = z
  .object({
    login: digitString,
    server: z.string().min(1).max(128),
    company: z.string().max(256),
    currency: z.string().min(3).max(8),
    currency_digits: z.number().int().min(0).max(8),
    margin_mode: z.enum(["hedging", "netting"]),
    trade_mode: z.enum(["demo", "real", "contest"]),
  })
  .strict();

export const symbolSchema = z
  .object({
    raw: z.string().min(1).max(64),
    /** Reserved. v1 always sends null — the EA does not guess a
     * "normalized" name by stripping broker suffixes (rule: no silent
     * assumptions). See DATA_CONTRACT.md §4.3. */
    normalized: z.null(),
    digits: z.number().int().min(0).max(10),
    point: z.number().finite().positive(),
    contract_size: z.number().finite().positive(),
  })
  .strict();

// ------------------------------------------------------------------
// Deals
// ------------------------------------------------------------------

export const dealEntrySchema = z.enum(["in", "out", "inout", "out_by"]);

/** All 11 ENUM_DEAL_REASON values (verified against the MQL5 docs, C0). */
export const dealReasonSchema = z.enum([
  "client",
  "mobile",
  "web",
  "expert",
  "sl",
  "tp",
  "so",
  "rollover",
  "vmargin",
  "split",
  "corporate_action",
]);

/** Only present on `inout` (netting reversal) deals: the share of the
 * deal that belongs to THIS logical position. SPEC.md §13. */
export const dealAttributionSchema = z
  .object({
    part: z.enum(["closing", "opening"]),
    volume: volume,
    commission: money,
    swap: money,
    fee: money,
    profit: money,
  })
  .strict();

export const dealSchema = z
  .object({
    ticket: digitString,
    order: digitString,
    position_id: digitString,
    entry: dealEntrySchema,
    type: z.enum(["buy", "sell"]),
    time_msc: utcMsc,
    price: price,
    volume: volume,
    commission: money,
    swap: money,
    fee: money,
    profit: money,
    reason: dealReasonSchema,
    sl: nullableLevel,
    tp: nullableLevel,
    magic: digitString,
    comment: z.string().max(64),
    attribution: dealAttributionSchema.nullable(),
  })
  .strict()
  .refine((d) => (d.entry === "inout") === (d.attribution !== null), {
    message: "attribution is required on inout deals and must be null on all others",
    path: ["attribution"],
  });

// ------------------------------------------------------------------
// Risk and SL/TP history
// ------------------------------------------------------------------

export const riskSchema = z
  .object({
    sl_at_entry: nullableLevel,
    tp_at_entry: nullableLevel,
    /** Where sl_at_entry came from: the opening deal's DEAL_SL ("order"),
     * the first SL seen live after entry ("live"), or null if none. */
    sl_at_entry_source: z.enum(["order", "live"]).nullable(),
    no_sl_at_entry: z.boolean(),
    sl_set_seconds_after_entry: z.number().finite().nonnegative().nullable(),
    final_sl: nullableLevel,
    final_tp: nullableLevel,
    /** |avg entry of the first segment − sl_at_entry| / point, rounded.
     * null when there is no sl_at_entry or the SL was not on the loss side. */
    initial_risk_points: z.number().int().positive().nullable(),
  })
  .strict()
  .refine((r) => r.no_sl_at_entry === (r.sl_at_entry_source !== "order"), {
    message: "no_sl_at_entry must be true exactly when the opening order carried no SL",
    path: ["no_sl_at_entry"],
  })
  .refine((r) => (r.sl_at_entry === null) === (r.sl_at_entry_source === null), {
    message: "sl_at_entry and sl_at_entry_source must both be null or both be set",
    path: ["sl_at_entry_source"],
  })
  .refine(
    (r) => (r.sl_at_entry_source === "live") === (r.sl_set_seconds_after_entry !== null),
    {
      message: "sl_set_seconds_after_entry is set exactly when sl_at_entry came from a live change",
      path: ["sl_set_seconds_after_entry"],
    }
  );

export const slTpEventSchema = z
  .object({
    time_msc: utcMsc,
    old_sl: nullableLevel,
    new_sl: nullableLevel,
    old_tp: nullableLevel,
    new_tp: nullableLevel,
    bid: price.nullable(),
    ask: price.nullable(),
    /** live: seen by OnTradeTransaction/the 1s timer while the EA ran.
     * history: derived from deal history (DEAL_SL/DEAL_TP).
     * after_gap: a difference found when the EA came back after being
     * offline — the change happened somewhere inside an offline interval
     * and time_msc is only the moment it was detected. */
    source: z.enum(["live", "history", "after_gap"]),
  })
  .strict();

// ------------------------------------------------------------------
// Excursion
// ------------------------------------------------------------------

export const precisionSchema = z.enum(["tick", "tick_with_gaps", "m1_estimated", "unavailable"]);

export const segmentSchema = z
  .object({
    from_msc: utcMsc,
    to_msc: utcMsc,
    avg_entry: price,
    open_lots: volume,
    mae_points: nonNegInt.nullable(),
    mfe_points: nonNegInt.nullable(),
    money_per_point_per_lot: z.number().finite().positive().nullable(),
  })
  .strict()
  .refine((s) => s.to_msc >= s.from_msc, { message: "to_msc must be >= from_msc", path: ["to_msc"] });

const excursionMeasured = z
  .object({
    precision: z.enum(["tick", "tick_with_gaps", "m1_estimated"]),
    price_side: z.enum(["bid", "ask"]),
    mae_points: nonNegInt,
    mae_price: price,
    mae_time_msc: utcMsc,
    mfe_points: nonNegInt,
    mfe_price: price,
    mfe_time_msc: utcMsc,
    mae_money_derived: z.number().finite().nonnegative().nullable(),
    mfe_money_derived: z.number().finite().nonnegative().nullable(),
    tick_count: nonNegInt,
    longest_gap_ms: nonNegInt.nullable(),
    segments: z.array(segmentSchema).min(1),
  })
  .strict();

const excursionUnavailable = z
  .object({
    precision: z.literal("unavailable"),
    price_side: z.enum(["bid", "ask"]),
    mae_points: z.null(),
    mae_price: z.null(),
    mae_time_msc: z.null(),
    mfe_points: z.null(),
    mfe_price: z.null(),
    mfe_time_msc: z.null(),
    mae_money_derived: z.null(),
    mfe_money_derived: z.null(),
    tick_count: z.literal(0),
    longest_gap_ms: z.null(),
    segments: z.array(segmentSchema),
  })
  .strict();

export const excursionSchema = z.discriminatedUnion("precision", [
  excursionMeasured.extend({ precision: z.literal("tick") }),
  excursionMeasured.extend({ precision: z.literal("tick_with_gaps") }),
  excursionMeasured.extend({ precision: z.literal("m1_estimated") }),
  excursionUnavailable,
]);

// ------------------------------------------------------------------
// Post-exit (revision 2 only)
// ------------------------------------------------------------------

/** yes / no / not_applicable (no level was set) / unknown (no price data
 * for the window — never reported as "no"). Never a bare boolean —
 * SPEC.md §7, CLAUDE.md rule 4. (C1: "ambiguous" replaced by "unknown";
 * same-bar ambiguity is expressed by first_hit, see SPEC §7.) */
export const wouldHitSchema = z.enum(["yes", "no", "not_applicable", "unknown"]);

export const postExitWindowSchema = z
  .object({
    minutes: z.union([z.literal(15), z.literal(60), z.literal(240)]),
    from_msc: utcMsc,
    to_msc: utcMsc,
    precision: precisionSchema,
    tick_count: nonNegInt,
    best_price: price.nullable(),
    best_time_msc: utcMsc.nullable(),
    worst_price: price.nullable(),
    worst_time_msc: utcMsc.nullable(),
    tp_level: nullableLevel,
    sl_level: nullableLevel,
    tp_would_hit: wouldHitSchema,
    tp_hit_time_msc: utcMsc.nullable(),
    sl_would_hit: wouldHitSchema,
    sl_hit_time_msc: utcMsc.nullable(),
    first_hit: z.enum(["tp", "sl", "neither", "ambiguous", "not_applicable", "unknown"]),
  })
  .strict();

/** Profit left on the table (SPEC §7.1, formula v2-connector). Values are
 * null when there was no SL at close (`no_sl`) or no price data (`unknown`). */
export const leftOnTableSchema = z
  .object({
    minutes: z.literal(1440),
    from_msc: utcMsc,
    to_msc: utcMsc,
    precision: precisionSchema,
    tick_count: nonNegInt,
    sl_level: nullableLevel,
    tp_level: nullableLevel,
    end: z.enum(["sl", "tp", "not_reached", "ambiguous", "no_sl", "unknown"]),
    end_time_msc: utcMsc.nullable(),
    best_price: price.nullable(),
    best_time_msc: utcMsc.nullable(),
    points: nonNegInt.nullable(),
    lots: volume,
    money_per_point_per_lot: z.number().finite().nonnegative().nullable(),
    money_derived: money.nullable(),
  })
  .strict()
  .superRefine((l, ctx) => {
    const blank = l.end === "no_sl" || l.end === "unknown";
    if (blank !== (l.points === null)) {
      ctx.addIssue({ code: z.ZodIssueCode.custom, path: ["points"], message: "points are null exactly when end is no_sl or unknown" });
    }
    if ((l.end === "no_sl") !== (l.sl_level === null)) {
      ctx.addIssue({ code: z.ZodIssueCode.custom, path: ["end"], message: "end is no_sl exactly when there is no SL at close" });
    }
  });

export const postExitSchema = z
  .object({
    reference_price: price,
    price_side: z.enum(["bid", "ask"]),
    windows: z.array(postExitWindowSchema).length(POST_EXIT_WINDOWS_MINUTES.length),
    left_on_table: leftOnTableSchema,
  })
  .strict()
  .refine(
    (p) => p.windows.map((w) => w.minutes).join(",") === POST_EXIT_WINDOWS_MINUTES.join(","),
    { message: "windows must be exactly 15, 60, 240 minutes in that order", path: ["windows"] }
  );

// ------------------------------------------------------------------
// Completeness and totals
// ------------------------------------------------------------------

export const completenessSchema = z
  .object({
    management_data_complete: z.boolean(),
    alive_gap_threshold_ms: z.number().int().positive(),
    offline_intervals: z.array(
      z.object({ from_msc: utcMsc, to_msc: utcMsc }).strict()
    ),
  })
  .strict()
  .refine((c) => c.management_data_complete === (c.offline_intervals.length === 0), {
    message: "management_data_complete must be true exactly when there are no offline intervals",
    path: ["management_data_complete"],
  });

export const totalsSchema = z
  .object({
    gross_profit: money,
    commission: money,
    swap: money,
    fee: money,
    net_profit: money,
  })
  .strict();

// ------------------------------------------------------------------
// Position record
// ------------------------------------------------------------------

const logicalPositionId = z
  .string()
  .regex(/^[0-9]{1,20}(:[1-9][0-9]{0,5})?$/, "must be <position_id> or <position_id>:<n> with n >= 1");

export const positionRecordSchema = z
  .object({
    schema_version: z.literal(CONTRACT_SCHEMA_VERSION),
    revision: z.union([z.literal(1), z.literal(2)]),
    connector_version: semver,
    /** Calculation version that produced this record (rebuild.ts FORMULA_VERSION). */
    formula_version: z.string().regex(/^v[0-9]+-connector$/),
    account: accountSchema,
    logical_position_id: logicalPositionId,
    position_id: digitString,
    symbol: symbolSchema,
    direction: z.enum(["buy", "sell"]),
    open_time_msc: utcMsc,
    close_time_msc: utcMsc,
    server_utc_offset_sec: z
      .number()
      .int()
      .min(-14 * 3600)
      .max(14 * 3600)
      .refine((s) => s % 900 === 0, "must be a whole number of 15-minute steps"),
    server_utc_offset_captured_at_msc: utcMsc,
    deals: z.array(dealSchema).min(2),
    risk: riskSchema,
    sl_tp_events: z.array(slTpEventSchema),
    excursion: excursionSchema,
    post_exit: postExitSchema.nullable(),
    completeness: completenessSchema,
    totals: totalsSchema,
  })
  .strict()
  .superRefine((rec, ctx) => {
    const [base, suffix] = rec.logical_position_id.split(":");
    if (base !== rec.position_id) {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        path: ["logical_position_id"],
        message: "logical_position_id must start with position_id",
      });
    }
    if (suffix !== undefined && rec.account.margin_mode !== "netting") {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        path: ["logical_position_id"],
        message: "a :n suffix only exists on netting accounts (hedging has no reversals)",
      });
    }
    if ((rec.revision === 2) !== (rec.post_exit !== null)) {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        path: ["post_exit"],
        message: "post_exit is null in revision 1 and required in revision 2",
      });
    }
    if (rec.close_time_msc < rec.open_time_msc) {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        path: ["close_time_msc"],
        message: "close_time_msc must be >= open_time_msc",
      });
    }
    for (const [i, d] of rec.deals.entries()) {
      if (d.position_id !== rec.position_id) {
        ctx.addIssue({
          code: z.ZodIssueCode.custom,
          path: ["deals", i, "position_id"],
          message: "every deal must belong to this position_id",
        });
      }
      if (i > 0 && d.time_msc < rec.deals[i - 1]!.time_msc) {
        ctx.addIssue({
          code: z.ZodIssueCode.custom,
          path: ["deals", i, "time_msc"],
          message: "deals must be sorted by time_msc ascending",
        });
      }
    }
    const first = rec.deals[0];
    const last = rec.deals[rec.deals.length - 1];
    const opens = (d: z.infer<typeof dealSchema>) =>
      d.entry === "in" || (d.entry === "inout" && d.attribution?.part === "opening");
    const closes = (d: z.infer<typeof dealSchema>) =>
      d.entry === "out" ||
      d.entry === "out_by" ||
      (d.entry === "inout" && d.attribution?.part === "closing");
    if (first && !opens(first)) {
      ctx.addIssue({ code: z.ZodIssueCode.custom, path: ["deals", 0], message: "the first deal must open the position" });
    }
    if (last && !closes(last)) {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        path: ["deals", rec.deals.length - 1],
        message: "the last deal must close the position (records are only sent for closed positions)",
      });
    }
    if (first && first.time_msc !== rec.open_time_msc) {
      ctx.addIssue({ code: z.ZodIssueCode.custom, path: ["open_time_msc"], message: "open_time_msc must equal the first deal's time_msc" });
    }
    if (last && last.time_msc !== rec.close_time_msc) {
      ctx.addIssue({ code: z.ZodIssueCode.custom, path: ["close_time_msc"], message: "close_time_msc must equal the last deal's time_msc" });
    }
    const expectedSide = rec.direction === "buy" ? "bid" : "ask";
    if (rec.excursion.price_side !== expectedSide) {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        path: ["excursion", "price_side"],
        message: `a ${rec.direction} position is measured on ${expectedSide}`,
      });
    }
    if (rec.post_exit && rec.post_exit.price_side !== expectedSide) {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        path: ["post_exit", "price_side"],
        message: `a ${rec.direction} position is measured on ${expectedSide}`,
      });
    }
  });

export type PositionRecord = z.infer<typeof positionRecordSchema>;

// ------------------------------------------------------------------
// Endpoint envelopes
// ------------------------------------------------------------------

export const positionsRequestSchema = z
  .object({
    schema_version: z.literal(CONTRACT_SCHEMA_VERSION),
    connector_version: semver,
    instance_id: z.string().regex(/^[0-9a-f]{32}$/, "must be 32 lowercase hex characters"),
    sent_at_msc: utcMsc,
    /** Envelope is checked first; each record is then validated on its own
     * so one bad record cannot block the other 49 (DATA_CONTRACT.md §6). */
    records: z.array(z.unknown()).min(1).max(MAX_RECORDS_PER_BATCH),
  })
  .strict();

export const recordResultSchema = z
  .object({
    logical_position_id: z.string().nullable(),
    revision: z.number().int().nullable(),
    index: nonNegInt,
    status: z.enum(["accepted", "duplicate", "superseded", "conflict", "invalid"]),
    /** The HTTP status this record would have had on its own. */
    code: z.union([z.literal(200), z.literal(400), z.literal(409)]),
    message: z.string().nullable(),
  })
  .strict();

export const positionsResponseSchema = z
  .object({ results: z.array(recordResultSchema) })
  .strict();

export const heartbeatRequestSchema = z
  .object({
    schema_version: z.literal(CONTRACT_SCHEMA_VERSION),
    connector_version: semver,
    instance_id: z.string().regex(/^[0-9a-f]{32}$/, "must be 32 lowercase hex characters"),
    sent_at_msc: utcMsc,
    account: accountSchema,
    terminal_build: z.number().int().positive(),
    open_positions: nonNegInt,
    queue_length: nonNegInt,
    failed_count: nonNegInt,
    local_connected_at_msc: utcMsc.nullable(),
  })
  .strict();

export const heartbeatResponseSchema = z
  .object({
    ok: z.literal(true),
    latest_version: semver,
    connected_at_msc: utcMsc,
    server_time_msc: utcMsc,
    duplicate_instance: z.boolean(),
  })
  .strict();

export const errorCodeSchema = z.enum([
  "TOKEN_MISSING",
  "TOKEN_INVALID",
  "TOKEN_REVOKED",
  "ACCOUNT_MISMATCH",
  "SCHEMA_INVALID",
  "BODY_TOO_LARGE",
  "RATE_LIMITED",
  "UNSUPPORTED_SCHEMA_VERSION",
  "INTERNAL",
]);

export const errorResponseSchema = z
  .object({
    error: z.object({ code: errorCodeSchema, message: z.string() }).strict(),
  })
  .strict();

export type HeartbeatRequest = z.infer<typeof heartbeatRequestSchema>;
export type PositionsRequest = z.infer<typeof positionsRequestSchema>;
export type RecordResult = z.infer<typeof recordResultSchema>;
