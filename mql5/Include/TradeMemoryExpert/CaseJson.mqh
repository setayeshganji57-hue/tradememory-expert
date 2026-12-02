//+------------------------------------------------------------------+
//| TradeMemory Expert - case JSON (input reader, result writer,   |
//| comparator). Mirrors lib/connector/rebuild.ts types and           |
//| lib/connector/compare.ts rules.                                   |
//+------------------------------------------------------------------+
#ifndef TM_CASEJSON_MQH
#define TM_CASEJSON_MQH

#include <TradeMemoryExpert\Config.mqh>
#include <TradeMemoryExpert\Types.mqh>
#include <TradeMemoryExpert\Json.mqh>

//+------------------------------------------------------------------+
//| enum <-> text                                                     |
//+------------------------------------------------------------------+
string TMEntryText(const int v)
  {
   if(v==TM_ENTRY_IN)
      return("in");
   if(v==TM_ENTRY_OUT)
      return("out");
   if(v==TM_ENTRY_INOUT)
      return("inout");
   return("out_by");
  }

int TMEntryFromText(const string s)
  {
   if(s=="in")
      return(TM_ENTRY_IN);
   if(s=="out")
      return(TM_ENTRY_OUT);
   if(s=="inout")
      return(TM_ENTRY_INOUT);
   if(s=="out_by")
      return(TM_ENTRY_OUT_BY);
   return(-1);
  }

string TMSideText(const int v)
  {
   return(v==TM_BUY ? "buy" : "sell");
  }

string TMPriceSideText(const int direction)
  {
   return(direction==TM_BUY ? "bid" : "ask");
  }

string TMPrecisionText(const int v)
  {
   if(v==TM_PREC_TICK)
      return("tick");
   if(v==TM_PREC_TICK_GAPS)
      return("tick_with_gaps");
   if(v==TM_PREC_M1)
      return("m1_estimated");
   return("unavailable");
  }

string TMHitText(const int v)
  {
   if(v==TM_HIT_YES)
      return("yes");
   if(v==TM_HIT_NO)
      return("no");
   if(v==TM_HIT_NA)
      return("not_applicable");
   return("unknown");
  }

string TMLeftEndText(const int v)
  {
   if(v==TM_LEFT_SL)
      return("sl");
   if(v==TM_LEFT_TP)
      return("tp");
   if(v==TM_LEFT_NOT_REACHED)
      return("not_reached");
   if(v==TM_LEFT_AMBIGUOUS)
      return("ambiguous");
   if(v==TM_LEFT_NO_SL)
      return("no_sl");
   return("unknown");
  }

/** "left_on_table" object (SPEC s.7.1); times shifted by `off` ms (0 = server time). */
string TMLeftJson(CTMCaseResult &res,const int r,const int dg,const int cd,const long close_msc,const long off)
  {
   string s="{\"minutes\":"+IntegerToString(TM_LEFT_MINUTES);
   s+=",\"from_msc\":"+IntegerToString(close_msc+1-off);
   s+=",\"to_msc\":"+IntegerToString(close_msc+(long)TM_LEFT_MINUTES*60000-off);
   s+=",\"precision\":\""+TMPrecisionText(res.logical[r].left_precision)+"\"";
   s+=",\"tick_count\":"+TMJInt64(res.logical[r].left_ticks);
   s+=",\"sl_level\":"+TMJNum(res.logical[r].final_sl,dg);
   s+=",\"tp_level\":"+TMJNum(res.logical[r].final_tp,dg);
   s+=",\"end\":\""+TMLeftEndText(res.logical[r].left_end)+"\"";
   s+=",\"end_time_msc\":"+(res.logical[r].left_end_t==LONG_MIN ? "null" : IntegerToString(res.logical[r].left_end_t-off));
   s+=",\"best_price\":"+TMJNum(res.logical[r].left_best,dg);
   s+=",\"best_time_msc\":"+(res.logical[r].left_best_t==LONG_MIN ? "null" : IntegerToString(res.logical[r].left_best_t-off));
   s+=",\"points\":"+TMJInt64(res.logical[r].left_points);
   s+=",\"lots\":"+TMJNum(res.logical[r].left_lots,8);
   s+=",\"money_per_point_per_lot\":"+TMJNum(res.logical[r].left_mppl,8);
   s+=",\"money_derived\":"+TMJNum(res.logical[r].left_money,cd)+"}";
   return(s);
  }

string TMFirstHitText(const int v)
  {
   if(v==TM_FIRST_TP)
      return("tp");
   if(v==TM_FIRST_SL)
      return("sl");
   if(v==TM_FIRST_NEITHER)
      return("neither");
   if(v==TM_FIRST_AMBIGUOUS)
      return("ambiguous");
   if(v==TM_FIRST_NA)
      return("not_applicable");
   return("unknown");
  }

string TMSourceText(const int v)
  {
   if(v==TM_SRC_LIVE)
      return("live");
   if(v==TM_SRC_HISTORY)
      return("history");
   return("after_gap");
  }

string TMSlSourceJson(const int v)
  {
   if(v==TM_SLSRC_ORDER)
      return("\"order\"");
   if(v==TM_SLSRC_LIVE)
      return("\"live\"");
   return("null");
  }

//+------------------------------------------------------------------+
//| Read a case "input" object                                        |
//+------------------------------------------------------------------+
bool TMCaseInputFromJson(CTMJson *inp,CTMCaseInput &in,string &err)
  {
   if(inp==NULL || inp.kind!=TMJ_OBJECT)
     {
      err="input is not an object";
      return(false);
     }
   CTMJson *acct=inp.Get("account");
   CTMJson *sym=inp.Get("symbol");
   CTMJson *deals=inp.Get("deals");
   CTMJson *live=inp.Get("live_events");
   CTMJson *ticks=inp.Get("ticks");
   CTMJson *bars=inp.Get("bars");
   CTMJson *mppl=inp.Get("money_per_point_per_lot");
   CTMJson *post=inp.Get("post_exit");
   if(acct==NULL || sym==NULL || deals==NULL || live==NULL || ticks==NULL || bars==NULL || mppl==NULL || post==NULL)
     {
      err="input is missing a required field";
      return(false);
     }
   in.currency_digits=TMJInt(acct.Get("currency_digits"));
   in.netting=(TMJString(acct.Get("margin_mode"))=="netting");
   in.symbol_name=TMJString(sym.Get("name"));
   in.digits=TMJInt(sym.Get("digits"));
   in.point=TMJDouble(sym.Get("point"));

   int nd=deals.Size();
   ArrayResize(in.deals,nd);
   for(int i=0; i<nd; i++)
     {
      CTMJson *d=deals.At(i);
      in.deals[i].ticket=TMJString(d.Get("ticket"));
      in.deals[i].order=TMJString(d.Get("order"));
      in.deals[i].position_id=TMJString(d.Get("position_id"));
      in.deals[i].entry=TMEntryFromText(TMJString(d.Get("entry")));
      in.deals[i].type=(TMJString(d.Get("type"))=="buy" ? TM_BUY : TM_SELL);
      in.deals[i].time_msc=TMJLong(d.Get("time_msc"));
      in.deals[i].price=TMJDouble(d.Get("price"));
      in.deals[i].volume=TMJDouble(d.Get("volume"));
      in.deals[i].commission=TMJDouble(d.Get("commission"));
      in.deals[i].swap=TMJDouble(d.Get("swap"));
      in.deals[i].fee=TMJDouble(d.Get("fee"));
      in.deals[i].profit=TMJDouble(d.Get("profit"));
      in.deals[i].reason=TMJString(d.Get("reason"));
      in.deals[i].sl=TMJDouble(d.Get("sl"));
      in.deals[i].tp=TMJDouble(d.Get("tp"));
      in.deals[i].magic=TMJString(d.Get("magic"));
      in.deals[i].comment=TMJString(d.Get("comment"));
      if(in.deals[i].entry<0)
        {
         err="deal "+in.deals[i].ticket+" has an unknown entry";
         return(false);
        }
     }

   int nl=live.Size();
   ArrayResize(in.live,nl);
   for(int i=0; i<nl; i++)
     {
      CTMJson *e=live.At(i);
      in.live[i].t=TMJLong(e.Get("time_msc"));
      in.live[i].old_sl=TMJDouble(e.Get("old_sl"));
      in.live[i].new_sl=TMJDouble(e.Get("new_sl"));
      in.live[i].old_tp=TMJDouble(e.Get("old_tp"));
      in.live[i].new_tp=TMJDouble(e.Get("new_tp"));
      in.live[i].bid=TMJDouble(e.Get("bid"));
      in.live[i].ask=TMJDouble(e.Get("ask"));
      in.live[i].source=(TMJString(e.Get("source"))=="after_gap" ? TM_SRC_AFTER_GAP : TM_SRC_LIVE);
     }

   in.ticks_ok=(TMJString(inp.Get("ticks_status"))=="ok");
   int nt=ticks.Size();
   ArrayResize(in.ticks,nt);
   for(int i=0; i<nt; i++)
     {
      CTMJson *tk=ticks.At(i);
      in.ticks[i].t=TMJLong(tk.At(0));
      in.ticks[i].bid=TMJDouble(tk.At(1));
      in.ticks[i].ask=TMJDouble(tk.At(2));
     }

   in.bars_ok=(TMJString(inp.Get("bars_status"))=="ok");
   int nb=bars.Size();
   ArrayResize(in.bars,nb);
   for(int i=0; i<nb; i++)
     {
      CTMJson *b=bars.At(i);
      in.bars[i].t=TMJLong(b.At(0));
      in.bars[i].high=TMJDouble(b.At(1));
      in.bars[i].low=TMJDouble(b.At(2));
      in.bars[i].spread=TMJDouble(b.At(3));
     }

   in.mppl_default=TMJDouble(mppl.Get("default"));
   CTMJson *over=mppl.Get("overrides");
   int no=(over==NULL ? 0 : over.Size());
   ArrayResize(in.mppl_over,no);
   for(int i=0; i<no; i++)
     {
      CTMJson *o=over.At(i);
      in.mppl_over[i].logical_id=TMJString(o.Get("logical_position_id"));
      in.mppl_over[i].segment_index=TMJInt(o.Get("segment_index"));
      in.mppl_over[i].value=TMJDouble(o.Get("value"));
     }

   in.post_requested=TMJBool(post.Get("requested"));
   in.post_ticks_ok=(TMJString(post.Get("ticks_status"))=="ok");
   return(true);
  }

//+------------------------------------------------------------------+
//| Write a result in the same shape as the TypeScript CaseResult     |
//+------------------------------------------------------------------+
string TMResultToJson(CTMCaseInput &in,CTMCaseResult &res)
  {
   int dg=in.digits;
   int cd=in.currency_digits;
   string s="{\"logical\":[";
   int nr=ArraySize(res.logical);
   for(int r=0; r<nr; r++)
     {
      if(r>0)
         s+=",";
      s+="{\"logical_position_id\":"+TMJQuote(res.logical[r].id);
      s+=",\"logical_index\":"+IntegerToString(res.logical[r].index);
      s+=",\"direction\":\""+TMSideText(res.logical[r].direction)+"\"";
      s+=",\"open_time_msc\":"+TMJInt64(res.logical[r].open_msc);
      s+=",\"close_time_msc\":"+TMJInt64(res.logical[r].close_msc);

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
         s+="{\"ticket\":"+TMJQuote(in.deals[d].ticket)+",\"entry\":\""+TMEntryText(in.deals[d].entry)+"\",\"attribution\":";
         if(!res.deals[i].has_attr)
            s+="null";
         else
           {
            s+="{\"part\":\""+(res.deals[i].attr_part==TM_PART_CLOSING ? "closing" : "opening")+"\"";
            s+=",\"volume\":"+TMJNum(res.deals[i].a_volume,8);
            s+=",\"commission\":"+TMJNum(res.deals[i].a_commission,cd);
            s+=",\"swap\":"+TMJNum(res.deals[i].a_swap,cd);
            s+=",\"fee\":"+TMJNum(res.deals[i].a_fee,cd);
            s+=",\"profit\":"+TMJNum(res.deals[i].a_profit,cd)+"}";
           }
         s+="}";
        }
      s+="]";

      s+=",\"tick_chunks\":[";
      first=true;
      for(int i=0; i<ArraySize(res.chunks); i++)
        {
         if(res.chunks[i].logical!=r)
            continue;
         if(!first)
            s+=",";
         first=false;
         s+="["+TMJInt64(res.chunks[i].from_msc)+","+TMJInt64(res.chunks[i].to_msc)+"]";
        }
      s+="]";

      s+=",\"risk\":{\"sl_at_entry\":"+TMJNum(res.logical[r].sl_at_entry,dg);
      s+=",\"tp_at_entry\":"+TMJNum(res.logical[r].tp_at_entry,dg);
      s+=",\"sl_at_entry_source\":"+TMSlSourceJson(res.logical[r].sl_source);
      s+=",\"no_sl_at_entry\":"+TMJBoolStr(res.logical[r].no_sl);
      s+=",\"sl_set_seconds_after_entry\":"+TMJNum(res.logical[r].sl_set_seconds,3);
      s+=",\"final_sl\":"+TMJNum(res.logical[r].final_sl,dg);
      s+=",\"final_tp\":"+TMJNum(res.logical[r].final_tp,dg);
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
         s+="{\"time_msc\":"+TMJInt64(res.events[i].t);
         s+=",\"old_sl\":"+TMJNum(res.events[i].old_sl,dg);
         s+=",\"new_sl\":"+TMJNum(res.events[i].new_sl,dg);
         s+=",\"old_tp\":"+TMJNum(res.events[i].old_tp,dg);
         s+=",\"new_tp\":"+TMJNum(res.events[i].new_tp,dg);
         s+=",\"bid\":"+TMJNum(res.events[i].bid,dg);
         s+=",\"ask\":"+TMJNum(res.events[i].ask,dg);
         s+=",\"source\":\""+TMSourceText(res.events[i].source)+"\"}";
        }
      s+="]";

      s+=",\"excursion\":{\"precision\":\""+TMPrecisionText(res.logical[r].precision)+"\"";
      s+=",\"price_side\":\""+TMPriceSideText(res.logical[r].direction)+"\"";
      s+=",\"mae_points\":"+TMJInt64(res.logical[r].mae_pts);
      s+=",\"mae_price\":"+TMJNum(res.logical[r].mae_price,dg);
      s+=",\"mae_time_msc\":"+TMJInt64(res.logical[r].mae_t);
      s+=",\"mfe_points\":"+TMJInt64(res.logical[r].mfe_pts);
      s+=",\"mfe_price\":"+TMJNum(res.logical[r].mfe_price,dg);
      s+=",\"mfe_time_msc\":"+TMJInt64(res.logical[r].mfe_t);
      s+=",\"mae_money_derived\":"+TMJNum(res.logical[r].mae_money,cd);
      s+=",\"mfe_money_derived\":"+TMJNum(res.logical[r].mfe_money,cd);
      s+=",\"tick_count\":"+TMJInt64(res.logical[r].tick_count);
      s+=",\"longest_gap_ms\":"+TMJInt64(res.logical[r].longest_gap);
      s+=",\"segments\":[";
      first=true;
      for(int i=0; i<ArraySize(res.segs); i++)
        {
         if(res.segs[i].logical!=r)
            continue;
         if(!first)
            s+=",";
         first=false;
         s+="{\"from_msc\":"+TMJInt64(res.segs[i].from_msc);
         s+=",\"to_msc\":"+TMJInt64(res.segs[i].to_msc);
         s+=",\"avg_entry\":"+TMJNum(res.segs[i].avg,dg+3);
         s+=",\"open_lots\":"+TMJNum(res.segs[i].lots,8);
         s+=",\"mae_points\":"+TMJInt64(res.segs[i].mae_pts);
         s+=",\"mfe_points\":"+TMJInt64(res.segs[i].mfe_pts);
         s+=",\"money_per_point_per_lot\":"+TMJNum(res.segs[i].mppl,8)+"}";
        }
      s+="]}";

      s+=",\"totals\":{\"gross_profit\":"+TMJNum(res.logical[r].gross,cd);
      s+=",\"commission\":"+TMJNum(res.logical[r].commission,cd);
      s+=",\"swap\":"+TMJNum(res.logical[r].swap,cd);
      s+=",\"fee\":"+TMJNum(res.logical[r].fee,cd);
      s+=",\"net_profit\":"+TMJNum(res.logical[r].net,cd)+"}";

      s+=",\"post_exit\":";
      if(!res.logical[r].has_post)
         s+="null";
      else
        {
         s+="{\"reference_price\":"+TMJNum(res.logical[r].post_ref,dg);
         s+=",\"price_side\":\""+TMPriceSideText(res.logical[r].direction)+"\",\"windows\":[";
         first=true;
         for(int i=0; i<ArraySize(res.windows); i++)
           {
            if(res.windows[i].logical!=r)
               continue;
            if(!first)
               s+=",";
            first=false;
            s+="{\"minutes\":"+IntegerToString(res.windows[i].minutes);
            s+=",\"from_msc\":"+TMJInt64(res.windows[i].from_msc);
            s+=",\"to_msc\":"+TMJInt64(res.windows[i].to_msc);
            s+=",\"precision\":\""+TMPrecisionText(res.windows[i].precision)+"\"";
            s+=",\"tick_count\":"+TMJInt64(res.windows[i].tick_count);
            s+=",\"best_price\":"+TMJNum(res.windows[i].best,dg);
            s+=",\"best_time_msc\":"+TMJInt64(res.windows[i].best_t);
            s+=",\"worst_price\":"+TMJNum(res.windows[i].worst,dg);
            s+=",\"worst_time_msc\":"+TMJInt64(res.windows[i].worst_t);
            s+=",\"tp_level\":"+TMJNum(res.windows[i].tp_level,dg);
            s+=",\"sl_level\":"+TMJNum(res.windows[i].sl_level,dg);
            s+=",\"tp_would_hit\":\""+TMHitText(res.windows[i].tp_hit)+"\"";
            s+=",\"tp_hit_time_msc\":"+TMJInt64(res.windows[i].tp_t);
            s+=",\"sl_would_hit\":\""+TMHitText(res.windows[i].sl_hit)+"\"";
            s+=",\"sl_hit_time_msc\":"+TMJInt64(res.windows[i].sl_t);
            s+=",\"first_hit\":\""+TMFirstHitText(res.windows[i].first_hit)+"\"}";
           }
         s+="],\"left_on_table\":"+TMLeftJson(res,r,dg,cd,res.logical[r].close_msc,0)+"}";
        }
      s+="}";
     }
   s+="],\"open_remainder\":"+TMJBoolStr(res.open_remainder)+"}";
   return(s);
  }

//+------------------------------------------------------------------+
//| Comparator (mirror of lib/connector/compare.ts)                   |
//+------------------------------------------------------------------+
int TMPrecisionForKey(const string key,const int dg,const int cd)
  {
   if(key=="mae_price" || key=="mfe_price" || key=="best_price" || key=="worst_price" || key=="reference_price" ||
      key=="tp_level" || key=="sl_level" || key=="sl_at_entry" || key=="tp_at_entry" || key=="final_sl" ||
      key=="final_tp" || key=="old_sl" || key=="new_sl" || key=="old_tp" || key=="new_tp" || key=="bid" || key=="ask")
      return(dg);
   if(key=="avg_entry" || key=="entry_vwap" || key=="exit_vwap")
      return(dg+3);
   if(key=="realized_pips" || key=="mae_pips" || key=="mfe_pips" || key=="mae_minutes" || key=="mfe_minutes" ||
      key=="duration_minutes" || key=="exit_efficiency_pct" || key=="left_pips")
      return(1);
   if(key=="r_multiple")
      return(2);
   if(key=="mae_money_derived" || key=="mfe_money_derived" || key=="gross_profit" || key=="commission" ||
      key=="swap" || key=="fee" || key=="net_profit" || key=="profit" || key=="money_derived" || key=="left_money_derived")
      return(cd);
   if(key=="open_lots" || key=="volume" || key=="money_per_point_per_lot" || key=="lots")
      return(8);
   if(key=="sl_set_seconds_after_entry")
      return(3);
   return(-1);
  }

string TMJText(CTMJson *n)
  {
   if(n==NULL)
      return("(missing)");
   if(n.kind==TMJ_NULL)
      return("null");
   if(n.kind==TMJ_BOOL)
      return(n.b ? "true" : "false");
   if(n.kind==TMJ_NUMBER)
      return(DoubleToString(n.num,10));
   if(n.kind==TMJ_STRING)
      return("\""+n.str+"\"");
   if(n.kind==TMJ_ARRAY)
      return("[array]");
   return("{object}");
  }

bool TMLeafMatches(const string key,CTMJson *e,CTMJson *a,const int dg,const int cd)
  {
   if(e==NULL || a==NULL)
      return(false);
   if(e.kind==TMJ_NULL || a.kind==TMJ_NULL)
      return(e.kind==a.kind);
   if(e.kind!=a.kind)
      return(false);
   if(e.kind==TMJ_NUMBER)
     {
      int places=TMPrecisionForKey(key,dg,cd);
      if(places<0)
         return(e.num==a.num);
      return(TMRoundHalfAway(e.num,places)==TMRoundHalfAway(a.num,places));
     }
   if(e.kind==TMJ_BOOL)
      return(e.b==a.b);
   if(e.kind==TMJ_STRING)
      return(e.str==a.str);
   return(false);
  }

void TMNoteMismatch(const string path,CTMJson *e,CTMJson *a,int &failed,string &report)
  {
   failed++;
   if(failed<=10)
      report+="      "+path+": expected "+TMJText(e)+", got "+TMJText(a)+"\n";
  }

void TMCompareTrees(CTMJson *e,CTMJson *a,const string path,const string key,const int dg,const int cd,int &checked,int &failed,string &report)
  {
   if(e!=NULL && a!=NULL && e.kind==TMJ_ARRAY && a.kind==TMJ_ARRAY)
     {
      checked++;
      if(e.Size()!=a.Size())
         TMNoteMismatch(path+".length",e,a,failed,report);
      int n=(e.Size()<a.Size() ? e.Size() : a.Size());
      for(int i=0; i<n; i++)
         TMCompareTrees(e.At(i),a.At(i),path+"["+IntegerToString(i)+"]",key,dg,cd,checked,failed,report);
      return;
     }
   if(e!=NULL && a!=NULL && e.kind==TMJ_OBJECT && a.kind==TMJ_OBJECT)
     {
      int ne=e.Size();
      for(int i=0; i<ne; i++)
        {
         string k=e.KeyAt(i);
         string child=(path=="" ? k : path+"."+k);
         CTMJson *ac=a.Get(k);
         if(ac==NULL)
           {
            checked++;
            TMNoteMismatch(child,e.At(i),NULL,failed,report);
            continue;
           }
         TMCompareTrees(e.At(i),ac,child,k,dg,cd,checked,failed,report);
        }
      int na=a.Size();
      for(int i=0; i<na; i++)
        {
         string k=a.KeyAt(i);
         if(e.Get(k)==NULL)
           {
            checked++;
            TMNoteMismatch((path=="" ? k : path+"."+k),NULL,a.At(i),failed,report);
           }
        }
      return;
     }
   checked++;
   if(!TMLeafMatches(key,e,a,dg,cd))
      TMNoteMismatch(path,e,a,failed,report);
  }

#endif
//+------------------------------------------------------------------+
