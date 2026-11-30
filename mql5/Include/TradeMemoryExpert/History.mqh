//+------------------------------------------------------------------+
//| TradeMemory Expert - reading MT5 history, ticks and bars.      |
//| READ-ONLY: only history/market-data/info functions are used.      |
//+------------------------------------------------------------------+
#ifndef TM_HISTORY_MQH
#define TM_HISTORY_MQH

#include <TradeMemoryExpert\Config.mqh>
#include <TradeMemoryExpert\Types.mqh>
#include <TradeMemoryExpert\Log.mqh>

struct TMAccountInfo
  {
   string            login;
   string            server;
   string            company;
   string            currency;
   int               currency_digits;
   bool              netting;
   bool              exchange;
   string            trade_mode;
  };

void TMLoadAccount(TMAccountInfo &a)
  {
   a.login=IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN));
   a.server=AccountInfoString(ACCOUNT_SERVER);
   a.company=AccountInfoString(ACCOUNT_COMPANY);
   a.currency=AccountInfoString(ACCOUNT_CURRENCY);
   a.currency_digits=(int)AccountInfoInteger(ACCOUNT_CURRENCY_DIGITS);
   ENUM_ACCOUNT_MARGIN_MODE mm=(ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE);
   a.netting=(mm==ACCOUNT_MARGIN_MODE_RETAIL_NETTING);
   a.exchange=(mm==ACCOUNT_MARGIN_MODE_EXCHANGE);
   ENUM_ACCOUNT_TRADE_MODE tm=(ENUM_ACCOUNT_TRADE_MODE)AccountInfoInteger(ACCOUNT_TRADE_MODE);
   if(tm==ACCOUNT_TRADE_MODE_DEMO)
      a.trade_mode="demo";
   else
      if(tm==ACCOUNT_TRADE_MODE_CONTEST)
         a.trade_mode="contest";
      else
         a.trade_mode="real";
  }

string TMUlongText(const ulong v)
  {
   return(StringFormat("%I64u",v));
  }

/** Server time now, ms (seconds resolution). */
long TMNowServerMs(void)
  {
   return((long)TimeTradeServer()*1000);
  }

/** UTC now, ms (from the PC clock - SPEC P12). */
long TMNowUtcMs(void)
  {
   return((long)TimeGMT()*1000);
  }

/** Broker server UTC offset, rounded to 15 minutes (SPEC s.10). */
long TMServerUtcOffsetSec(void)
  {
   long diff=(long)TimeTradeServer()-(long)TimeGMT();
   return((long)MathRound((double)diff/900.0)*900);
  }

string TMReasonText(const ENUM_DEAL_REASON r)
  {
   switch(r)
     {
      case DEAL_REASON_CLIENT:
         return("client");
      case DEAL_REASON_MOBILE:
         return("mobile");
      case DEAL_REASON_WEB:
         return("web");
      case DEAL_REASON_EXPERT:
         return("expert");
      case DEAL_REASON_SL:
         return("sl");
      case DEAL_REASON_TP:
         return("tp");
      case DEAL_REASON_SO:
         return("so");
      case DEAL_REASON_ROLLOVER:
         return("rollover");
      case DEAL_REASON_VMARGIN:
         return("vmargin");
      case DEAL_REASON_SPLIT:
         return("split");
      case DEAL_REASON_CORPORATE_ACTION:
         return("corporate_action");
      default:
         break;
     }
   return("");
  }

//+------------------------------------------------------------------+
//| All buy/sell deals of one position (by POSITION_IDENTIFIER).      |
//+------------------------------------------------------------------+
bool TMLoadPositionDeals(const long position_id,CTMCaseInput &in,string &symbol,string &err)
  {
   ArrayResize(in.deals,0);
   symbol="";
   if(!HistorySelectByPosition(position_id))
     {
      err="HistorySelectByPosition failed, error "+IntegerToString(GetLastError());
      return(false);
     }
   int total=HistoryDealsTotal();
   for(int i=0; i<total; i++)
     {
      ulong ticket=HistoryDealGetTicket(i);
      if(ticket==0)
         continue;
      ENUM_DEAL_TYPE dt=(ENUM_DEAL_TYPE)HistoryDealGetInteger(ticket,DEAL_TYPE);
      if(dt!=DEAL_TYPE_BUY && dt!=DEAL_TYPE_SELL)
         continue;
      ENUM_DEAL_ENTRY de=(ENUM_DEAL_ENTRY)HistoryDealGetInteger(ticket,DEAL_ENTRY);
      int entry=-1;
      if(de==DEAL_ENTRY_IN)
         entry=TM_ENTRY_IN;
      if(de==DEAL_ENTRY_OUT)
         entry=TM_ENTRY_OUT;
      if(de==DEAL_ENTRY_INOUT)
         entry=TM_ENTRY_INOUT;
      if(de==DEAL_ENTRY_OUT_BY)
         entry=TM_ENTRY_OUT_BY;
      if(entry<0)
        {
         err="deal "+TMUlongText(ticket)+" has an entry type this version does not support";
         return(false);
        }
      int n=ArraySize(in.deals);
      ArrayResize(in.deals,n+1);
      in.deals[n].ticket=TMUlongText(ticket);
      in.deals[n].order=IntegerToString(HistoryDealGetInteger(ticket,DEAL_ORDER));
      in.deals[n].position_id=IntegerToString(HistoryDealGetInteger(ticket,DEAL_POSITION_ID));
      in.deals[n].entry=entry;
      in.deals[n].type=(dt==DEAL_TYPE_BUY ? TM_BUY : TM_SELL);
      in.deals[n].time_msc=HistoryDealGetInteger(ticket,DEAL_TIME_MSC);
      in.deals[n].price=HistoryDealGetDouble(ticket,DEAL_PRICE);
      in.deals[n].volume=HistoryDealGetDouble(ticket,DEAL_VOLUME);
      in.deals[n].commission=HistoryDealGetDouble(ticket,DEAL_COMMISSION);
      in.deals[n].swap=HistoryDealGetDouble(ticket,DEAL_SWAP);
      in.deals[n].fee=HistoryDealGetDouble(ticket,DEAL_FEE);
      in.deals[n].profit=HistoryDealGetDouble(ticket,DEAL_PROFIT);
      in.deals[n].reason=TMReasonText((ENUM_DEAL_REASON)HistoryDealGetInteger(ticket,DEAL_REASON));
      double sl=HistoryDealGetDouble(ticket,DEAL_SL);
      double tp=HistoryDealGetDouble(ticket,DEAL_TP);
      in.deals[n].sl=(sl>0.0 ? sl : TM_NULL_DBL);
      in.deals[n].tp=(tp>0.0 ? tp : TM_NULL_DBL);
      in.deals[n].magic=IntegerToString(HistoryDealGetInteger(ticket,DEAL_MAGIC));
      in.deals[n].comment=HistoryDealGetString(ticket,DEAL_COMMENT);
      symbol=HistoryDealGetString(ticket,DEAL_SYMBOL);
     }
   if(ArraySize(in.deals)==0)
     {
      err="no buy/sell deals found for position "+IntegerToString(position_id);
      return(false);
     }
   return(true);
  }

bool TMLoadSymbol(const string sym,CTMCaseInput &in,double &contract_size)
  {
   if(!SymbolSelect(sym,true))
      TMLog(TM_LOG_DEBUG,"SymbolSelect("+sym+") returned false; reading its properties anyway");
   in.symbol_name=sym;
   in.digits=(int)SymbolInfoInteger(sym,SYMBOL_DIGITS);
   in.point=SymbolInfoDouble(sym,SYMBOL_POINT);
   contract_size=SymbolInfoDouble(sym,SYMBOL_TRADE_CONTRACT_SIZE);
   return(in.point>0.0 && contract_size>0.0);
  }

//+------------------------------------------------------------------+
//| M1 bars overlapping [from_msc, to_msc]. Returns -1 on failure.    |
//+------------------------------------------------------------------+
int TMFetchBars(const string sym,const long from_msc,const long to_msc,CTMCaseInput &in)
  {
   MqlRates rates[];
   datetime start=(datetime)((from_msc/TM_BAR_MS)*60);
   datetime stop=(datetime)(to_msc/1000);
   int n=CopyRates(sym,PERIOD_M1,start,stop,rates);
   if(n<0)
      return(-1);
   ArrayResize(in.bars,n);
   for(int i=0; i<n; i++)
     {
      in.bars[i].t=(long)rates[i].time*1000;
      in.bars[i].high=rates[i].high;
      in.bars[i].low=rates[i].low;
      in.bars[i].spread=(double)rates[i].spread;
     }
   return(n);
  }

//+------------------------------------------------------------------+
//| One chunk of ticks, appended to in.ticks. Returns -1 on failure.  |
//+------------------------------------------------------------------+
int TMFetchTicksChunk(const string sym,const long from_msc,const long to_msc,CTMCaseInput &in)
  {
   MqlTick ticks[];
   int n=CopyTicksRange(sym,ticks,COPY_TICKS_INFO,(ulong)from_msc,(ulong)to_msc);
   if(n<0)
      return(-1);
   int base=ArraySize(in.ticks);
   ArrayResize(in.ticks,base+n);
   for(int i=0; i<n; i++)
     {
      in.ticks[base+i].t=ticks[i].time_msc;
      in.ticks[base+i].bid=ticks[i].bid;
      in.ticks[base+i].ask=ticks[i].ask;
     }
   return(n);
  }

/** True when an M1 bar lying fully inside the chunk starts more than a
 *  minute after the last tick returned for it: the local tick history
 *  is probably still synchronizing (CopyTicks may return partial data
 *  after its wait, SPEC P2), so the chunk is retried. */
bool TMChunkLooksUnsynced(CTMCaseInput &in,const int first_tick,const long chunk_from,const long chunk_to)
  {
   if(!in.bars_ok)
      return(false);
   int nt=ArraySize(in.ticks);
   long last=(nt>first_tick ? in.ticks[nt-1].t : chunk_from-1);
   int nb=ArraySize(in.bars);
   for(int i=0; i<nb; i++)
     {
      long bt=in.bars[i].t;
      if(bt>last+TM_BAR_MS && bt>=chunk_from && bt+TM_BAR_MS-1<=chunk_to)
         return(true);
     }
   return(false);
  }

/** Account-currency value of one point for one lot at `avg` (SPEC s.9).
 *  OrderCalcProfit only CALCULATES - it does not trade. */
double TMMoneyPerPointPerLot(const string sym,const int direction,const double avg,const double pt)
  {
   double profit=0.0;
   ENUM_ORDER_TYPE ot=(direction==TM_BUY ? ORDER_TYPE_BUY : ORDER_TYPE_SELL);
   double close_px=(direction==TM_BUY ? avg+pt : avg-pt);
   if(!OrderCalcProfit(ot,sym,1.0,avg,close_px,profit))
      return(TM_NULL_DBL);
   if(profit<=0.0)
      return(TM_NULL_DBL);
   return(profit);
  }

#endif
//+------------------------------------------------------------------+
