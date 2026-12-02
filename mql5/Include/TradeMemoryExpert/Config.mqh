//+------------------------------------------------------------------+
//| TradeMemory Expert - constants shared by the EA and scripts.      |
//| READ-ONLY: this project never uses any trade function.            |
//+------------------------------------------------------------------+
#ifndef TM_CONFIG_MQH
#define TM_CONFIG_MQH

#define TM_CONNECTOR_VERSION   "0.3.0"
#define TM_SCHEMA_VERSION      1
#define TM_FORMULA_VERSION     "v2-connector"
#define TM_CASE_FORMAT         "tm-connector-case/1"

#define TM_UNITS_PER_LOT       100000000
#define TM_GAP_THRESHOLD_MS    300000
#define TM_BAR_MS              60000
#define TM_DAY_MS              86400000
#define TM_ALIVE_GAP_MS        10000

#define TM_REV1_SETTLE_MS      10000
#define TM_REV2_DELAY_MS       86460000   // 24 h + 60 s settle (SPEC s.7, s.7.1)
#define TM_POST_MAX_MS         86400000   // 24 h: left on the table (SPEC s.7.1)
#define TM_LEFT_MINUTES        1440

#define TM_FETCH_ATTEMPTS      5
#define TM_FETCH_RETRY_MS      2000

#define TM_ROOT_FOLDER         "TradeMemoryExpert"

#endif
//+------------------------------------------------------------------+
