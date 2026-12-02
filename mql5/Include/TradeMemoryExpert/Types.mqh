//+------------------------------------------------------------------+
//| TradeMemory Expert - data types for the rebuild calculation.   |
//| Mirrors the types in lib/connector/rebuild.ts.                    |
//|                                                                    |
//| Null handling: MQL5 has no null for numbers, so "unknown / not     |
//| set" is a sentinel that is ALWAYS written to JSON as null - never  |
//| as 0 (CLAUDE.md rule 4):                                           |
//|   doubles: TM_NULL_DBL (test with TMIsNull)                       |
//|   longs:   LONG_MIN                                                |
//| Collections are flat arrays tagged with their logical-trade index |
//| so no struct ever has to be copied or hold a dynamic array.       |
//+------------------------------------------------------------------+
#ifndef TM_TYPES_MQH
#define TM_TYPES_MQH

#define TM_NULL_DBL (-1.0e300)

bool TMIsNull(const double v)
  {
   return(v<=-1.0e299);
  }

// deal entry
#define TM_ENTRY_IN      0
#define TM_ENTRY_OUT     1
#define TM_ENTRY_INOUT   2
#define TM_ENTRY_OUT_BY  3
// side
#define TM_BUY           0
#define TM_SELL          1
// precision
#define TM_PREC_TICK         0
#define TM_PREC_TICK_GAPS    1
#define TM_PREC_M1           2
#define TM_PREC_UNAVAILABLE  3
// would-hit
#define TM_HIT_YES       0
#define TM_HIT_NO        1
#define TM_HIT_NA        2
#define TM_HIT_UNKNOWN   3
// first-hit
#define TM_FIRST_TP        0
#define TM_FIRST_SL        1
#define TM_FIRST_NEITHER   2
#define TM_FIRST_AMBIGUOUS 3
#define TM_FIRST_NA        4
#define TM_FIRST_UNKNOWN   5

// How the "left on the table" search ended (SPEC s.7.1)
#define TM_LEFT_SL          0
#define TM_LEFT_TP          1
#define TM_LEFT_NOT_REACHED 2
#define TM_LEFT_AMBIGUOUS   3
#define TM_LEFT_NO_SL       4
#define TM_LEFT_UNKNOWN     5
// event source
#define TM_SRC_LIVE       0
#define TM_SRC_HISTORY    1
#define TM_SRC_AFTER_GAP  2
// sl_at_entry source
#define TM_SLSRC_NONE    -1
#define TM_SLSRC_ORDER    0
#define TM_SLSRC_LIVE     1
// attribution part
#define TM_PART_CLOSING   0
#define TM_PART_OPENING   1

//--- input
struct TMDeal
  {
   string            ticket;
   string            order;
   string            position_id;
   int               entry;
   int               type;
   long              time_msc;
   double            price;
   double            volume;
   double            commission;
   double            swap;
   double            fee;
   double            profit;
   string            reason;
   double            sl;          // TM_NULL_DBL = not set
   double            tp;          // TM_NULL_DBL = not set
   string            magic;
   string            comment;
  };

struct TMTick
  {
   long              t;
   double            bid;
   double            ask;
  };

struct TMBar
  {
   long              t;           // open time, server ms
   double            high;
   double            low;
   double            spread;      // points
  };

struct TMLiveEvent
  {
   long              t;
   double            old_sl;
   double            new_sl;
   double            old_tp;
   double            new_tp;
   double            bid;
   double            ask;
   int               source;
  };

struct TMMpplOverride
  {
   string            logical_id;
   int               segment_index;
   double            value;
  };

class CTMCaseInput
  {
public:
   int               currency_digits;
   bool              netting;
   string            symbol_name;
   int               digits;
   double            point;
   TMDeal            deals[];
   TMLiveEvent       live[];
   bool              ticks_ok;
   TMTick            ticks[];
   bool              bars_ok;
   TMBar             bars[];
   double            mppl_default;
   TMMpplOverride    mppl_over[];
   bool              post_requested;
   bool              post_ticks_ok;

                     CTMCaseInput(void)
     {
      currency_digits=2;
      netting=false;
      symbol_name="";
      digits=0;
      point=0.0;
      ticks_ok=false;
      bars_ok=false;
      mppl_default=TM_NULL_DBL;
      post_requested=false;
      post_ticks_ok=false;
     }
  };

//--- output
struct TMLogical
  {
   string            id;
   int               index;
   int               direction;
   long              open_msc;
   long              close_msc;
   // risk
   double            sl_at_entry;
   double            tp_at_entry;
   int               sl_source;
   bool              no_sl;
   double            sl_set_seconds;
   double            final_sl;
   double            final_tp;
   long              initial_risk;
   // excursion
   int               precision;
   long              mae_pts;
   double            mae_price;
   long              mae_t;
   long              mfe_pts;
   double            mfe_price;
   long              mfe_t;
   double            mae_money;
   double            mfe_money;
   long              tick_count;
   long              longest_gap;
   // totals
   double            gross;
   double            commission;
   double            swap;
   double            fee;
   double            net;
   // post-exit
   bool              has_post;
   double            post_ref;
   // left on the table (SPEC s.7.1)
   int               left_precision;
   long              left_ticks;
   int               left_end;
   long              left_end_t;      // LONG_MIN = null
   double            left_best;       // TM_NULL_DBL = null
   long              left_best_t;     // LONG_MIN = null
   long              left_points;     // LONG_MIN = null
   double            left_lots;
   double            left_mppl;       // TM_NULL_DBL = null
   double            left_money;      // TM_NULL_DBL = null
  };

struct TMDealRef
  {
   int               logical;
   int               deal;        // index into CTMCaseInput.deals
   bool              has_attr;
   int               attr_part;
   double            a_volume;
   double            a_commission;
   double            a_swap;
   double            a_fee;
   double            a_profit;
  };

struct TMChunk
  {
   int               logical;
   long              from_msc;
   long              to_msc;
  };

struct TMSegment
  {
   int               logical;
   long              from_msc;
   long              to_msc;
   double            avg;
   double            lots;
   long              mae_pts;     // LONG_MIN = null
   long              mfe_pts;     // LONG_MIN = null
   double            mppl;        // TM_NULL_DBL = null
  };

struct TMEvent
  {
   int               logical;
   long              t;
   double            old_sl;
   double            new_sl;
   double            old_tp;
   double            new_tp;
   double            bid;
   double            ask;
   int               source;
  };

struct TMWindow
  {
   int               logical;
   int               minutes;
   long              from_msc;
   long              to_msc;
   int               precision;
   long              tick_count;
   double            best;
   long              best_t;
   double            worst;
   long              worst_t;
   double            tp_level;
   double            sl_level;
   int               tp_hit;
   long              tp_t;
   int               sl_hit;
   long              sl_t;
   int               first_hit;
  };

class CTMCaseResult
  {
public:
   bool              ok;
   string            error;
   bool              open_remainder;
   TMLogical         logical[];
   TMDealRef         deals[];
   TMChunk           chunks[];
   TMSegment         segs[];
   TMEvent           events[];
   TMWindow          windows[];

                     CTMCaseResult(void)
     {
      ok=false;
      error="";
      open_remainder=false;
     }
   void              Reset(void)
     {
      ok=false;
      error="";
      open_remainder=false;
      ArrayResize(logical,0);
      ArrayResize(deals,0);
      ArrayResize(chunks,0);
      ArrayResize(segs,0);
      ArrayResize(events,0);
      ArrayResize(windows,0);
     }
  };

#endif
//+------------------------------------------------------------------+
