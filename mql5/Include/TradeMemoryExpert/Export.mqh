//+------------------------------------------------------------------+
//| TradeMemory Expert - local files: audit case export and the    |
//| contract v1 record (mirror of lib/connector/record.ts).           |
//| C1 writes local files only; nothing is sent anywhere.             |
//+------------------------------------------------------------------+
#ifndef TM_EXPORT_MQH
#define TM_EXPORT_MQH

#include <TradeMemoryExpert\Config.mqh>
#include <TradeMemoryExpert\Types.mqh>
#include <TradeMemoryExpert\Json.mqh>
#include <TradeMemoryExpert\Log.mqh>
#include <TradeMemoryExpert\History.mqh>
#include <TradeMemoryExpert\CaseJson.mqh>

string TMSafeName(const string s)
  {
   string out="";
   int n=StringLen(s);
   for(int i=0; i<n; i++)
     {
      ushort c=StringGetCharacter(s,i);
      bool keep=((c>='A' && c<='Z') || (c>='a' && c<='z') || (c>='0' && c<='9') || c=='-' || c=='_' || c=='.');
      out+=(keep ? ShortToString(c) : "_");
     }
   return(out);
  }

void TMEnsureFolder(const string path)
  {
   if(!FolderCreate(path,FILE_COMMON))
      TMLog(TM_LOG_DEBUG,"FolderCreate("+path+") returned false (it may already exist), error "+IntegerToString(GetLastError()));
  }

bool TMWriteTextFile(const string path,const string text)
  {
   int h=FileOpen(path,FILE_WRITE|FILE_TXT|FILE_ANSI|FILE_COMMON);
   if(h==INVALID_HANDLE)
     {
      TMLog(TM_LOG_ERROR,"cannot write "+path+", error "+IntegerToString(GetLastError()));
      return(false);
     }
   uint written=FileWriteString(h,text);
   FileClose(h);
   return(written>0 || StringLen(text)==0);
  }

bool TMReadTextFile(const string path,string &text)
  {
   text="";
   if(!FileIsExist(path,FILE_COMMON))
      return(false);
   int h=FileOpen(path,FILE_READ|FILE_TXT|FILE_ANSI|FILE_COMMON);
   if(h==INVALID_HANDLE)
      return(false);
   while(!FileIsEnding(h))
      text+=FileReadString(h);
   FileClose(h);
   return(true);
  }

/** Input money/price/volume values, written so they read back as the
 *  same double (they originate from short decimals). */
string TMJIn(const double v)
  {
   if(TMIsNull(v))
      return("null");
   return(DoubleToString(v,10));
  }

//+------------------------------------------------------------------+
//| Audit export: the full case (input + this EA's own result), in    |
//| the shared fixture format, so `npm run connector:audit` can       |
//| recompute it with the TypeScript reference (verification B).      |
//+------------------------------------------------------------------+
bool TMWriteAuditCase(const string path,const string id,CTMCaseInput &in,CTMCaseResult &res)
  {
   int h=FileOpen(path,FILE_WRITE|FILE_TXT|FILE_ANSI|FILE_COMMON);
   if(h==INVALID_HANDLE)
     {
      TMLog(TM_LOG_ERROR,"cannot write audit file "+path+", error "+IntegerToString(GetLastError()));
      return(false);
     }
   string s="{\"format\":\""+TM_CASE_FORMAT+"\",\"id\":"+TMJQuote(id)+",\"name\":\"EA audit export\",\"source\":\"ea\"";
   s+=",\"connector_version\":\""+TM_CONNECTOR_VERSION+"\",\"hand_calculation\":[],\"input\":{";
   s+="\"account\":{\"currency_digits\":"+IntegerToString(in.currency_digits)+",\"margin_mode\":\""+(in.netting ? "netting" : "hedging")+"\"}";
   s+=",\"symbol\":{\"name\":"+TMJQuote(in.symbol_name)+",\"digits\":"+IntegerToString(in.digits)+",\"point\":"+TMJIn(in.point)+"}";
   s+=",\"deals\":[";
   for(int i=0; i<ArraySize(in.deals); i++)
     {
      if(i>0)
         s+=",";
      s+="{\"ticket\":"+TMJQuote(in.deals[i].ticket)+",\"order\":"+TMJQuote(in.deals[i].order);
      s+=",\"position_id\":"+TMJQuote(in.deals[i].position_id)+",\"entry\":\""+TMEntryText(in.deals[i].entry)+"\"";
      s+=",\"type\":\""+TMSideText(in.deals[i].type)+"\",\"time_msc\":"+IntegerToString(in.deals[i].time_msc);
      s+=",\"price\":"+TMJIn(in.deals[i].price)+",\"volume\":"+TMJIn(in.deals[i].volume);
      s+=",\"commission\":"+TMJIn(in.deals[i].commission)+",\"swap\":"+TMJIn(in.deals[i].swap);
      s+=",\"fee\":"+TMJIn(in.deals[i].fee)+",\"profit\":"+TMJIn(in.deals[i].profit);
      s+=",\"reason\":"+TMJQuote(in.deals[i].reason)+",\"sl\":"+TMJIn(in.deals[i].sl)+",\"tp\":"+TMJIn(in.deals[i].tp);
      s+=",\"magic\":"+TMJQuote(in.deals[i].magic)+",\"comment\":"+TMJQuote(in.deals[i].comment)+"}";
     }
   s+="],\"live_events\":[";
   for(int i=0; i<ArraySize(in.live); i++)
     {
      if(i>0)
         s+=",";
      s+="{\"time_msc\":"+IntegerToString(in.live[i].t)+",\"old_sl\":"+TMJIn(in.live[i].old_sl)+",\"new_sl\":"+TMJIn(in.live[i].new_sl);
      s+=",\"old_tp\":"+TMJIn(in.live[i].old_tp)+",\"new_tp\":"+TMJIn(in.live[i].new_tp);
      s+=",\"bid\":"+TMJIn(in.live[i].bid)+",\"ask\":"+TMJIn(in.live[i].ask);
      s+=",\"source\":\""+(in.live[i].source==TM_SRC_AFTER_GAP ? "after_gap" : "live")+"\"}";
     }
   s+="],\"ticks_status\":\""+(in.ticks_ok ? "ok" : "failed")+"\",\"ticks\":[";
   uint w=FileWriteString(h,s);
   // Ticks are streamed line by line: a long trade can have tens of thousands.
   int nt=ArraySize(in.ticks);
   for(int i=0; i<nt; i++)
     {
      string line=(i>0 ? ",\n" : "\n")+"["+IntegerToString(in.ticks[i].t)+","+TMJIn(in.ticks[i].bid)+","+TMJIn(in.ticks[i].ask)+"]";
      w+=FileWriteString(h,line);
     }
   s="],\"bars_status\":\""+(in.bars_ok ? "ok" : "failed")+"\",\"bars\":[";
   for(int i=0; i<ArraySize(in.bars); i++)
     {
      if(i>0)
         s+=",";
      s+="["+IntegerToString(in.bars[i].t)+","+TMJIn(in.bars[i].high)+","+TMJIn(in.bars[i].low)+","+DoubleToString(in.bars[i].spread,0)+"]";
     }
   s+="],\"money_per_point_per_lot\":{\"default\":"+(TMIsNull(in.mppl_default) ? "null" : DoubleToString(in.mppl_default,16))+",\"overrides\":[";
   for(int i=0; i<ArraySize(in.mppl_over); i++)
     {
      if(i>0)
         s+=",";
      s+="{\"logical_position_id\":"+TMJQuote(in.mppl_over[i].logical_id)+",\"segment_index\":"+IntegerToString(in.mppl_over[i].segment_index);
      s+=",\"value\":"+(TMIsNull(in.mppl_over[i].value) ? "null" : DoubleToString(in.mppl_over[i].value,16))+"}";
     }
   s+="]},\"post_exit\":{\"requested\":"+TMJBoolStr(in.post_requested)+",\"ticks_status\":\""+(in.post_ticks_ok ? "ok" : "failed")+"\"}}";
   s+=",\"expected\":"+TMResultToJson(in,res)+"}\n";
   w+=FileWriteString(h,s);
   FileClose(h);
   return(w>0);
  }

/** True when a saved record was written by the current calculation version. */
bool TMRecordTextIsCurrent(const string text)
  {
   return(StringFind(text,"\"formula_version\":\""+TM_FORMULA_VERSION+"\"")>=0);
  }

//+------------------------------------------------------------------+
//| Contract v1 record for one logical trade (UTC times).             |
//+------------------------------------------------------------------+
string TMRecordJson(CTMCaseInput &in,CTMCaseResult &res,const int r,const int revision,TMAccountInfo &acct,
                    const double contract_size,const long offset_sec,const long captured_utc_msc)
  {
   int dg=in.digits;
   int cd=in.currency_digits;
   long off=offset_sec*1000;
   string s="{\"schema_version\":"+IntegerToString(TM_SCHEMA_VERSION)+",\"revision\":"+IntegerToString(revision);
   s+=",\"connector_version\":\""+TM_CONNECTOR_VERSION+"\"";
   s+=",\"formula_version\":\""+TM_FORMULA_VERSION+"\"";
   s+=",\"account\":{\"login\":"+TMJQuote(acct.login)+",\"server\":"+TMJQuote(acct.server)+",\"company\":"+TMJQuote(acct.company);
   s+=",\"currency\":"+TMJQuote(acct.currency)+",\"currency_digits\":"+IntegerToString(acct.currency_digits);
   s+=",\"margin_mode\":\""+(acct.netting ? "netting" : "hedging")+"\",\"trade_mode\":\""+acct.trade_mode+"\"}";
   s+=",\"logical_position_id\":"+TMJQuote(res.logical[r].id);
   s+=",\"position_id\":"+TMJQuote(in.deals[0].position_id);
   s+=",\"symbol\":{\"raw\":"+TMJQuote(in.symbol_name)+",\"normalized\":null,\"digits\":"+IntegerToString(dg);
   s+=",\"point\":"+TMJIn(in.point)+",\"contract_size\":"+TMJIn(contract_size)+"}";
   s+=",\"direction\":\""+TMSideText(res.logical[r].direction)+"\"";
   s+=",\"open_time_msc\":"+IntegerToString(res.logical[r].open_msc-off);
   s+=",\"close_time_msc\":"+IntegerToString(res.logical[r].close_msc-off);
   s+=",\"server_utc_offset_sec\":"+IntegerToString(offset_sec);
   s+=",\"server_utc_offset_captured_at_msc\":"+IntegerToString(captured_utc_msc);

   s+=",\"deals\":[";
   bool first=true;
   for(int i=0; i<ArraySize(res.deals); i++)
     {
      if(res.deals[i].logical!=r)
         continue;
      if(!first)
         s+=",";
      first=false;
      int d=res.deals[i].deal;
      s+="{\"ticket\":"+TMJQuote(in.deals[d].ticket)+",\"order\":"+TMJQuote(in.deals[d].order);
      s+=",\"position_id\":"+TMJQuote(in.deals[d].position_id)+",\"entry\":\""+TMEntryText(in.deals[d].entry)+"\"";
      s+=",\"type\":\""+TMSideText(in.deals[d].type)+"\",\"time_msc\":"+IntegerToString(in.deals[d].time_msc-off);
      s+=",\"price\":"+TMJIn(in.deals[d].price)+",\"volume\":"+TMJIn(in.deals[d].volume);
      s+=",\"commission\":"+TMJIn(in.deals[d].commission)+",\"swap\":"+TMJIn(in.deals[d].swap);
      s+=",\"fee\":"+TMJIn(in.deals[d].fee)+",\"profit\":"+TMJIn(in.deals[d].profit);
      s+=",\"reason\":"+TMJQuote(in.deals[d].reason)+",\"sl\":"+TMJNum(in.deals[d].sl,dg)+",\"tp\":"+TMJNum(in.deals[d].tp,dg);
      s+=",\"magic\":"+TMJQuote(in.deals[d].magic)+",\"comment\":"+TMJQuote(in.deals[d].comment)+",\"attribution\":";
      if(!res.deals[i].has_attr)
         s+="null}";
      else
        {
         s+="{\"part\":\""+(res.deals[i].attr_part==TM_PART_CLOSING ? "closing" : "opening")+"\"";
         s+=",\"volume\":"+TMJNum(res.deals[i].a_volume,8)+",\"commission\":"+TMJNum(res.deals[i].a_commission,cd);
         s+=",\"swap\":"+TMJNum(res.deals[i].a_swap,cd)+",\"fee\":"+TMJNum(res.deals[i].a_fee,cd);
         s+=",\"profit\":"+TMJNum(res.deals[i].a_profit,cd)+"}}";
        }
     }
   s+="]";

   s+=",\"risk\":{\"sl_at_entry\":"+TMJNum(res.logical[r].sl_at_entry,dg)+",\"tp_at_entry\":"+TMJNum(res.logical[r].tp_at_entry,dg);
   s+=",\"sl_at_entry_source\":"+TMSlSourceJson(res.logical[r].sl_source)+",\"no_sl_at_entry\":"+TMJBoolStr(res.logical[r].no_sl);
   s+=",\"sl_set_seconds_after_entry\":"+TMJNum(res.logical[r].sl_set_seconds,3);
   s+=",\"final_sl\":"+TMJNum(res.logical[r].final_sl,dg)+",\"final_tp\":"+TMJNum(res.logical[r].final_tp,dg);
   s+=",\"initial_risk_points\":"+TMJInt64(res.logical[r].initial_risk)+"}";

   s+=",\"sl_tp_events\":[";
   first=true;
   for(int i=0; i<ArraySize(res.events); i++)
     {
      if(res.events[i].logical!=r)
         continue;
      if(!first)
         s+=",";
      first=false;
      s+="{\"time_msc\":"+IntegerToString(res.events[i].t-off);
      s+=",\"old_sl\":"+TMJNum(res.events[i].old_sl,dg)+",\"new_sl\":"+TMJNum(res.events[i].new_sl,dg);
      s+=",\"old_tp\":"+TMJNum(res.events[i].old_tp,dg)+",\"new_tp\":"+TMJNum(res.events[i].new_tp,dg);
      s+=",\"bid\":"+TMJNum(res.events[i].bid,dg)+",\"ask\":"+TMJNum(res.events[i].ask,dg);
      s+=",\"source\":\""+TMSourceText(res.events[i].source)+"\"}";
     }
   s+="]";

   bool measured=(res.logical[r].precision!=TM_PREC_UNAVAILABLE);
   s+=",\"excursion\":{\"precision\":\""+TMPrecisionText(res.logical[r].precision)+"\"";
   s+=",\"price_side\":\""+TMPriceSideText(res.logical[r].direction)+"\"";
   s+=",\"mae_points\":"+TMJInt64(res.logical[r].mae_pts)+",\"mae_price\":"+TMJNum(res.logical[r].mae_price,dg);
   s+=",\"mae_time_msc\":"+(measured ? IntegerToString(res.logical[r].mae_t-off) : "null");
   s+=",\"mfe_points\":"+TMJInt64(res.logical[r].mfe_pts)+",\"mfe_price\":"+TMJNum(res.logical[r].mfe_price,dg);
   s+=",\"mfe_time_msc\":"+(measured ? IntegerToString(res.logical[r].mfe_t-off) : "null");
   s+=",\"mae_money_derived\":"+TMJNum(res.logical[r].mae_money,cd)+",\"mfe_money_derived\":"+TMJNum(res.logical[r].mfe_money,cd);
   s+=",\"tick_count\":"+TMJInt64(res.logical[r].tick_count)+",\"longest_gap_ms\":"+TMJInt64(res.logical[r].longest_gap);
   s+=",\"segments\":[";
   first=true;
   for(int i=0; i<ArraySize(res.segs); i++)
     {
      if(res.segs[i].logical!=r)
         continue;
      if(!first)
         s+=",";
      first=false;
      s+="{\"from_msc\":"+IntegerToString(res.segs[i].from_msc-off)+",\"to_msc\":"+IntegerToString(res.segs[i].to_msc-off);
      s+=",\"avg_entry\":"+TMJNum(res.segs[i].avg,dg+3)+",\"open_lots\":"+TMJNum(res.segs[i].lots,8);
      s+=",\"mae_points\":"+TMJInt64(res.segs[i].mae_pts)+",\"mfe_points\":"+TMJInt64(res.segs[i].mfe_pts);
      s+=",\"money_per_point_per_lot\":"+TMJNum(res.segs[i].mppl,8)+"}";
     }
   s+="]}";

   s+=",\"post_exit\":";
   if(revision<2 || !res.logical[r].has_post)
      s+="null";
   else
     {
      s+="{\"reference_price\":"+TMJNum(res.logical[r].post_ref,dg)+",\"price_side\":\""+TMPriceSideText(res.logical[r].direction)+"\",\"windows\":[";
      first=true;
      for(int i=0; i<ArraySize(res.windows); i++)
        {
         if(res.windows[i].logical!=r)
            continue;
         if(!first)
            s+=",";
         first=false;
         s+="{\"minutes\":"+IntegerToString(res.windows[i].minutes);
         s+=",\"from_msc\":"+IntegerToString(res.windows[i].from_msc-off)+",\"to_msc\":"+IntegerToString(res.windows[i].to_msc-off);
         s+=",\"precision\":\""+TMPrecisionText(res.windows[i].precision)+"\",\"tick_count\":"+TMJInt64(res.windows[i].tick_count);
         s+=",\"best_price\":"+TMJNum(res.windows[i].best,dg);
         s+=",\"best_time_msc\":"+(res.windows[i].best_t==LONG_MIN ? "null" : IntegerToString(res.windows[i].best_t-off));
         s+=",\"worst_price\":"+TMJNum(res.windows[i].worst,dg);
         s+=",\"worst_time_msc\":"+(res.windows[i].worst_t==LONG_MIN ? "null" : IntegerToString(res.windows[i].worst_t-off));
         s+=",\"tp_level\":"+TMJNum(res.windows[i].tp_level,dg)+",\"sl_level\":"+TMJNum(res.windows[i].sl_level,dg);
         s+=",\"tp_would_hit\":\""+TMHitText(res.windows[i].tp_hit)+"\"";
         s+=",\"tp_hit_time_msc\":"+(res.windows[i].tp_t==LONG_MIN ? "null" : IntegerToString(res.windows[i].tp_t-off));
         s+=",\"sl_would_hit\":\""+TMHitText(res.windows[i].sl_hit)+"\"";
         s+=",\"sl_hit_time_msc\":"+(res.windows[i].sl_t==LONG_MIN ? "null" : IntegerToString(res.windows[i].sl_t-off));
         s+=",\"first_hit\":\""+TMFirstHitText(res.windows[i].first_hit)+"\"}";
        }
      s+="],\"left_on_table\":"+TMLeftJson(res,r,dg,cd,res.logical[r].close_msc,off)+"}";
     }

   // E1: SL/TP changes are not tracked live yet (that is E2), so management
   // data is never complete: the whole trade is reported as not tracked.
   s+=",\"completeness\":{\"management_data_complete\":false,\"alive_gap_threshold_ms\":"+IntegerToString(TM_ALIVE_GAP_MS);
   s+=",\"offline_intervals\":[{\"from_msc\":"+IntegerToString(res.logical[r].open_msc-off)+",\"to_msc\":"+IntegerToString(res.logical[r].close_msc-off)+"}]}";

   s+=",\"totals\":{\"gross_profit\":"+TMJNum(res.logical[r].gross,cd)+",\"commission\":"+TMJNum(res.logical[r].commission,cd);
   s+=",\"swap\":"+TMJNum(res.logical[r].swap,cd)+",\"fee\":"+TMJNum(res.logical[r].fee,cd);
   s+=",\"net_profit\":"+TMJNum(res.logical[r].net,cd)+"}}";
   return(s);
  }

#endif
//+------------------------------------------------------------------+
