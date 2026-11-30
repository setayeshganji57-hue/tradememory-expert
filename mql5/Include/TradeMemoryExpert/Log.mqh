//+------------------------------------------------------------------+
//| TradeMemory Expert - logging.                                  |
//+------------------------------------------------------------------+
#ifndef TM_LOG_MQH
#define TM_LOG_MQH

#define TM_LOG_ERROR  0
#define TM_LOG_INFO   1
#define TM_LOG_DEBUG  2

int g_tm_log_level=TM_LOG_INFO;

void TMLog(const int level,const string message)
  {
   if(level>g_tm_log_level)
      return;
   string tag="INFO";
   if(level==TM_LOG_ERROR)
      tag="ERROR";
   if(level==TM_LOG_DEBUG)
      tag="DEBUG";
   Print("[TradeMemory Expert ",tag,"] ",message);
  }

#endif
//+------------------------------------------------------------------+
