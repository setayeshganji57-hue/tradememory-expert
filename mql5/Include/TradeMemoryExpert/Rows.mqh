//+------------------------------------------------------------------+
//| TradeMemory Expert - the numbers shown in the dashboard table.    |
//| Line-by-line mirror of src/rows.ts. Every value is computed from  |
//| a saved position record, rounded once to its display precision,   |
//| or left null (shown blank). Change both files together.           |
//+------------------------------------------------------------------+
#ifndef TMX_ROWS_MQH
#define TMX_ROWS_MQH

#include <TradeMemoryExpert\Types.mqh>
#include <TradeMemoryExpert\Json.mqh>

struct TMXPip
  {
   string            symbol;
   double            size;
  };

struct TMXRow
  {
   string            id;
   string            symbol;
   int               direction;
   int               revision;
   long              open_srv;
   long              close_srv;
   double            duration;
   double            lots;
   double            entry_vwap;
   double            exit_vwap;
   double            gross;          // P/L before costs (shown as "P/L")
   double            comm;
   double            swp;
   double            fee;
   double            net;            // kept in the data, not shown
   long              realized_pts;
   double            realized_pips;
   long              mae_pts;
   double            mae_money;
   double            mae_pips;
   double            mae_min;
   long              mfe_pts;
   double            mfe_money;
   double            mfe_pips;
   double            mfe_min;
   double            eff;
   double            r;
   double            sl_entry;
   double            tp_entry;
   double            sl_final;
   double            tp_final;
   int               changes;
   string            precision;
   bool              complete;
   bool              post;
   long              left_pts;       // left on the table (SPEC s.7.1); LONG_MIN = blank
   double            left_pips;
   double            left_money;
   string            left_end;       // "" = no revision 2 yet
   int               digits;
   double            point;
   int               cd;
   string            currency;
   string            file;
  };

//+------------------------------------------------------------------+
//| Pip sizes input: "XAUUSD=0.1;EURUSD=0.0001". Malformed entries    |
//| are reported in `invalid`, never guessed.                         |
//+------------------------------------------------------------------+
bool TMXIsPlainNumber(const string s)
  {
   int n=StringLen(s);
   if(n==0)
      return(false);
   int dots=0;
   for(int i=0; i<n; i++)
     {
      ushort c=StringGetCharacter(s,i);
      if(c=='.')
         dots++;
      else
         if(c<'0' || c>'9')
            return(false);
     }
   return(dots<=1);
  }

int TMXParsePipSizes(const string text,TMXPip &pips[],string &invalid)
  {
   ArrayResize(pips,0);
   invalid="";
   string parts[];
   int n=StringSplit(text,';',parts);
   for(int i=0; i<n; i++)
     {
      string e=parts[i];
      StringTrimLeft(e);
      StringTrimRight(e);
      if(e=="")
         continue;
      int eq=StringFind(e,"=");
      string sym="";
      string val="";
      if(eq>0)
        {
         sym=StringSubstr(e,0,eq);
         val=StringSubstr(e,eq+1);
         StringTrimLeft(sym);
         StringTrimRight(sym);
         StringTrimLeft(val);
         StringTrimRight(val);
        }
      double v=(TMXIsPlainNumber(val) ? StringToDouble(val) : -1.0);
      if(sym=="" || v<=0.0)
        {
         invalid+=(invalid=="" ? "" : "; ")+e;
         continue;
        }
      int k=ArraySize(pips);
      ArrayResize(pips,k+1);
      pips[k].symbol=sym;
      pips[k].size=v;
     }
   return(ArraySize(pips));
  }

double TMXPipFor(TMXPip &pips[],const string symbol)
  {
   for(int i=0; i<ArraySize(pips); i++)
      if(pips[i].symbol==symbol)
         return(pips[i].size);
   return(TM_NULL_DBL);
  }

double TMXPips(const long points,const double pt,const double pip)
  {
   if(points==LONG_MIN || TMIsNull(pip))
      return(TM_NULL_DBL);
   return(TMRoundHalfAway(((double)points*pt)/pip,1));
  }

/** Minutes from the open; an M1 bar time inside the entry minute can lie
 *  before the entry and is shown as 0, never negative. */
double TMXMinutesAfter(const long open_msc,const long t)
  {
   if(t==LONG_MIN)
      return(TM_NULL_DBL);
   long d=t-open_msc;
   return(TMRoundHalfAway((double)(d>0 ? d : 0)/60000.0,1));
  }

//+------------------------------------------------------------------+
//| One table row from a parsed position record.                      |
//+------------------------------------------------------------------+
bool TMXRowFromRecord(CTMJson *rec,TMXPip &pips[],TMXRow &row)
  {
   if(rec==NULL || rec.kind!=TMJ_OBJECT)
      return(false);
   CTMJson *sym=rec.Get("symbol");
   CTMJson *deals=rec.Get("deals");
   CTMJson *ex=rec.Get("excursion");
   CTMJson *risk=rec.Get("risk");
   CTMJson *totals=rec.Get("totals");
   CTMJson *acct=rec.Get("account");
   CTMJson *comp=rec.Get("completeness");
   if(sym==NULL || deals==NULL || ex==NULL || risk==NULL || totals==NULL || acct==NULL || comp==NULL || deals.Size()==0)
      return(false);

   double pt=TMJDouble(sym.Get("point"));
   int dg=TMJInt(sym.Get("digits"));
   row.symbol=TMJString(sym.Get("raw"));
   double pip=TMXPipFor(pips,row.symbol);
   long off=TMJLong(rec.Get("server_utc_offset_sec"))*1000;
   long open_msc=TMJLong(rec.Get("open_time_msc"));
   long close_msc=TMJLong(rec.Get("close_time_msc"));
   row.direction=(TMJString(rec.Get("direction"))=="buy" ? TM_BUY : TM_SELL);

   double in_vol=0.0;
   double in_px=0.0;
   double out_vol=0.0;
   double out_px=0.0;
   for(int i=0; i<deals.Size(); i++)
     {
      CTMJson *d=deals.At(i);
      string entry=TMJString(d.Get("entry"));
      CTMJson *attr=d.Get("attribution");
      bool has_attr=!TMJIsNull(attr);
      bool opening=(entry=="in" || (entry=="inout" && has_attr && TMJString(attr.Get("part"))=="opening"));
      double vol=(has_attr ? TMJDouble(attr.Get("volume")) : TMJDouble(d.Get("volume")));
      double px=TMJDouble(d.Get("price"));
      if(opening)
        {
         in_vol+=vol;
         in_px+=vol*px;
        }
      else
        {
         out_vol+=vol;
         out_px+=vol*px;
        }
     }
   if(in_vol<=0.0 || out_vol<=0.0)
      return(false);
   double entry_px=in_px/in_vol;
   double exit_px=out_px/out_vol;
   double diff=(row.direction==TM_BUY ? exit_px-entry_px : entry_px-exit_px);
   long realized=(long)TMRoundHalfAway(diff/pt,0);

   long mae=TMJLong(ex.Get("mae_points"));
   long mfe=TMJLong(ex.Get("mfe_points"));
   long rsk=TMJLong(risk.Get("initial_risk_points"));

   row.id=TMJString(rec.Get("logical_position_id"));
   row.revision=TMJInt(rec.Get("revision"));
   row.open_srv=open_msc+off;
   row.close_srv=close_msc+off;
   row.duration=TMRoundHalfAway((double)(close_msc-open_msc)/60000.0,1);
   row.lots=TMRoundHalfAway(in_vol,8);
   row.entry_vwap=TMRoundHalfAway(entry_px,dg+3);
   row.exit_vwap=TMRoundHalfAway(exit_px,dg+3);
   row.gross=TMJDouble(totals.Get("gross_profit"));
   row.comm=TMJDouble(totals.Get("commission"));
   row.swp=TMJDouble(totals.Get("swap"));
   row.fee=TMJDouble(totals.Get("fee"));
   row.net=TMJDouble(totals.Get("net_profit"));
   row.realized_pts=realized;
   row.realized_pips=TMXPips(realized,pt,pip);
   row.mae_pts=mae;
   row.mae_money=TMJDouble(ex.Get("mae_money_derived"));
   row.mae_pips=TMXPips(mae,pt,pip);
   row.mae_min=TMXMinutesAfter(open_msc,TMJLong(ex.Get("mae_time_msc")));
   row.mfe_pts=mfe;
   row.mfe_money=TMJDouble(ex.Get("mfe_money_derived"));
   row.mfe_pips=TMXPips(mfe,pt,pip);
   row.mfe_min=TMXMinutesAfter(open_msc,TMJLong(ex.Get("mfe_time_msc")));
   row.eff=((realized>0 && mfe!=LONG_MIN && mfe>0) ? TMRoundHalfAway(((double)realized/(double)mfe)*100.0,1) : TM_NULL_DBL);
   row.r=(rsk!=LONG_MIN ? TMRoundHalfAway((double)realized/(double)rsk,2) : TM_NULL_DBL);
   row.sl_entry=TMJDouble(risk.Get("sl_at_entry"));
   row.tp_entry=TMJDouble(risk.Get("tp_at_entry"));
   row.sl_final=TMJDouble(risk.Get("final_sl"));
   row.tp_final=TMJDouble(risk.Get("final_tp"));
   CTMJson *events=rec.Get("sl_tp_events");
   row.changes=(events==NULL ? 0 : events.Size());
   row.precision=TMJString(ex.Get("precision"));
   row.complete=TMJBool(comp.Get("management_data_complete"));
   row.post=!TMJIsNull(rec.Get("post_exit"));
   CTMJson *post=rec.Get("post_exit");
   CTMJson *left=NULL;
   if(row.post)
      left=post.Get("left_on_table");
   row.left_pts=(left!=NULL ? TMJLong(left.Get("points")) : LONG_MIN);
   row.left_pips=TMXPips(left!=NULL ? TMJLong(left.Get("points")) : LONG_MIN,pt,pip);
   row.left_money=(left!=NULL ? TMJDouble(left.Get("money_derived")) : TM_NULL_DBL);
   row.left_end=(left!=NULL ? TMJString(left.Get("end")) : "");
   row.digits=dg;
   row.point=pt;
   row.cd=TMJInt(acct.Get("currency_digits"));
   row.currency=TMJString(acct.Get("currency"));
   return(true);
  }

/** The row in the same JSON shape as the TypeScript Row (for the parity test). */
string TMXRowToJson(TMXRow &row)
  {
   int dg=row.digits;
   string s="{\"logical_position_id\":"+TMJQuote(row.id);
   s+=",\"symbol\":"+TMJQuote(row.symbol);
   s+=",\"direction\":\""+(row.direction==TM_BUY ? "buy" : "sell")+"\"";
   s+=",\"revision\":"+IntegerToString(row.revision);
   s+=",\"open_server_msc\":"+IntegerToString(row.open_srv);
   s+=",\"close_server_msc\":"+IntegerToString(row.close_srv);
   s+=",\"duration_minutes\":"+TMJNum(row.duration,1);
   s+=",\"lots\":"+TMJNum(row.lots,8);
   s+=",\"entry_vwap\":"+TMJNum(row.entry_vwap,dg+3);
   s+=",\"exit_vwap\":"+TMJNum(row.exit_vwap,dg+3);
   s+=",\"gross_profit\":"+TMJNum(row.gross,row.cd);
   s+=",\"commission\":"+TMJNum(row.comm,row.cd);
   s+=",\"swap\":"+TMJNum(row.swp,row.cd);
   s+=",\"fee\":"+TMJNum(row.fee,row.cd);
   s+=",\"net_profit\":"+TMJNum(row.net,row.cd);
   s+=",\"realized_points\":"+IntegerToString(row.realized_pts);
   s+=",\"realized_pips\":"+TMJNum(row.realized_pips,1);
   s+=",\"mae_points\":"+TMJInt64(row.mae_pts);
   s+=",\"mae_money_derived\":"+TMJNum(row.mae_money,row.cd);
   s+=",\"mae_pips\":"+TMJNum(row.mae_pips,1);
   s+=",\"mae_minutes\":"+TMJNum(row.mae_min,1);
   s+=",\"mfe_points\":"+TMJInt64(row.mfe_pts);
   s+=",\"mfe_money_derived\":"+TMJNum(row.mfe_money,row.cd);
   s+=",\"mfe_pips\":"+TMJNum(row.mfe_pips,1);
   s+=",\"mfe_minutes\":"+TMJNum(row.mfe_min,1);
   s+=",\"exit_efficiency_pct\":"+TMJNum(row.eff,1);
   s+=",\"r_multiple\":"+TMJNum(row.r,2);
   s+=",\"sl_at_entry\":"+TMJNum(row.sl_entry,dg);
   s+=",\"tp_at_entry\":"+TMJNum(row.tp_entry,dg);
   s+=",\"final_sl\":"+TMJNum(row.sl_final,dg);
   s+=",\"final_tp\":"+TMJNum(row.tp_final,dg);
   s+=",\"sl_tp_changes\":"+IntegerToString(row.changes);
   s+=",\"precision\":"+TMJQuote(row.precision);
   s+=",\"management_data_complete\":"+TMJBoolStr(row.complete);
   s+=",\"post_exit_available\":"+TMJBoolStr(row.post);
   s+=",\"left_points\":"+TMJInt64(row.left_pts);
   s+=",\"left_pips\":"+TMJNum(row.left_pips,1);
   s+=",\"left_money_derived\":"+TMJNum(row.left_money,row.cd);
   s+=",\"left_end\":"+(row.left_end=="" ? "null" : TMJQuote(row.left_end))+"}";
   return(s);
  }

#endif
//+------------------------------------------------------------------+
