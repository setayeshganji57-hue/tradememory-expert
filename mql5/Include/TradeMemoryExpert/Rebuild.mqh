//+------------------------------------------------------------------+
//| TradeMemory Expert - rebuild calculation (pure, no MT5 calls). |
//|                                                                    |
//| Line-by-line mirror of lib/connector/rebuild.ts. Every floating-   |
//| point expression is written in the same order as the TypeScript   |
//| so both give identical doubles. Change both files together.        |
//| All times are SERVER milliseconds.                                 |
//+------------------------------------------------------------------+
#ifndef TM_REBUILD_MQH
#define TM_REBUILD_MQH

#include <TradeMemoryExpert\Config.mqh>
#include <TradeMemoryExpert\Types.mqh>
#include <TradeMemoryExpert\Json.mqh>

//--- an internal part of a deal belonging to one logical trade
struct TMPart
  {
   int               logical;
   int               deal;
   long              units;
   bool              opening;
   bool              has_attr;
   int               attr_part;
   double            a_volume;
   double            a_commission;
   double            a_swap;
   double            a_fee;
   double            a_profit;
  };

struct TMShape
  {
   long              from_msc;
   long              to_msc;
   double            avg;
   long              open_units;
  };

struct TMExt
  {
   double            min_p;
   long              min_t;
   double            max_p;
   long              max_t;
   long              count;
  };

//+------------------------------------------------------------------+
//| Small helpers (twins of the TypeScript helpers)                   |
//+------------------------------------------------------------------+
long TMPointsFromDiff(const double diff,const double pt)
  {
   if(diff<=0.0)
      return(0);
   return((long)MathRound(diff/pt));
  }

long TMToUnits(const double vol)
  {
   return((long)MathRound(vol*(double)TM_UNITS_PER_LOT));
  }

int TMCompareTickets(const string a,const string b)
  {
   int la=StringLen(a);
   int lb=StringLen(b);
   if(la!=lb)
      return(la<lb ? -1 : 1);
   for(int i=0; i<la; i++)
     {
      ushort ca=StringGetCharacter(a,i);
      ushort cb=StringGetCharacter(b,i);
      if(ca!=cb)
         return(ca<cb ? -1 : 1);
     }
   return(0);
  }

bool TMSameLevel(const double a,const double b)
  {
   if(TMIsNull(a) || TMIsNull(b))
      return(TMIsNull(a) && TMIsNull(b));
   return(a==b);
  }

double TMLevelOrNull(const double x)
  {
   if(!TMIsNull(x) && x>0.0)
      return(x);
   return(TM_NULL_DBL);
  }

string TMLogicalId(const string position_id,const int idx)
  {
   if(idx==0)
      return(position_id);
   return(position_id+":"+IntegerToString(idx));
  }

void TMExtReset(TMExt &e)
  {
   e.min_p=0.0;
   e.min_t=0;
   e.max_p=0.0;
   e.max_t=0;
   e.count=0;
  }

void TMObserve(TMExt &e,const long t,const double p)
  {
   if(e.count==0)
     {
      e.min_p=p;
      e.min_t=t;
      e.max_p=p;
      e.max_t=t;
     }
   else
     {
      if(p<e.min_p || (p==e.min_p && t<e.min_t))
        {
         e.min_p=p;
         e.min_t=t;
        }
      if(p>e.max_p || (p==e.max_p && t<e.max_t))
        {
         e.max_p=p;
         e.max_t=t;
        }
     }
   e.count++;
  }

/** SPEC s.2: daily chunks at server midnight, both bounds inclusive. */
void TMDailyChunks(const long from_msc,const long to_msc,long &cf[],long &ct[])
  {
   ArrayResize(cf,0);
   ArrayResize(ct,0);
   long start=from_msc;
   while(start<=to_msc)
     {
      long day_end=(start/TM_DAY_MS)*TM_DAY_MS+TM_DAY_MS-1;
      long end=(day_end<to_msc ? day_end : to_msc);
      int n=ArraySize(cf);
      ArrayResize(cf,n+1);
      ArrayResize(ct,n+1);
      cf[n]=start;
      ct[n]=end;
      start=end+1;
     }
  }

double TMSidePrice(CTMCaseInput &in,const int i,const int direction)
  {
   return(direction==TM_BUY ? in.ticks[i].bid : in.ticks[i].ask);
  }

bool TMBarInRange(CTMCaseInput &in,const int i,const long from_msc,const long to_msc)
  {
   return(in.bars[i].t<=to_msc && in.bars[i].t+TM_BAR_MS>from_msc);
  }

bool TMHasBarsInRange(CTMCaseInput &in,const long from_msc,const long to_msc)
  {
   int n=ArraySize(in.bars);
   for(int i=0; i<n; i++)
      if(TMBarInRange(in,i,from_msc,to_msc))
         return(true);
   return(false);
  }

//+------------------------------------------------------------------+
//| Step 1: sort deals and split into logical trades (SPEC s.13)       |
//+------------------------------------------------------------------+
void TMSortDeals(CTMCaseInput &in,int &order[])
  {
   int n=ArraySize(in.deals);
   ArrayResize(order,n);
   for(int i=0; i<n; i++)
      order[i]=i;
   for(int i=1; i<n; i++)
     {
      int key=order[i];
      int j=i-1;
      while(j>=0)
        {
         int o=order[j];
         bool after=false;
         if(in.deals[o].time_msc!=in.deals[key].time_msc)
            after=(in.deals[o].time_msc>in.deals[key].time_msc);
         else
            after=(TMCompareTickets(in.deals[o].ticket,in.deals[key].ticket)>0);
         if(!after)
            break;
         order[j+1]=order[j];
         j--;
        }
      order[j+1]=key;
     }
  }

int TMAddPart(TMPart &parts[],const int logical,const int deal,const long units,const bool opening)
  {
   int n=ArraySize(parts);
   ArrayResize(parts,n+1);
   parts[n].logical=logical;
   parts[n].deal=deal;
   parts[n].units=units;
   parts[n].opening=opening;
   parts[n].has_attr=false;
   parts[n].attr_part=TM_PART_CLOSING;
   parts[n].a_volume=0.0;
   parts[n].a_commission=0.0;
   parts[n].a_swap=0.0;
   parts[n].a_fee=0.0;
   parts[n].a_profit=0.0;
   return(n);
  }

bool TMSplitLogical(CTMCaseInput &in,const int &order[],TMPart &parts[],int &lg_dir[],bool &lg_closed[],bool &open_remainder,string &err)
  {
   ArrayResize(parts,0);
   ArrayResize(lg_dir,0);
   ArrayResize(lg_closed,0);
   int cur=-1;
   long open_units=0;
   int next_index=0;
   int cd=in.currency_digits;
   int n=ArraySize(order);
   for(int k=0; k<n; k++)
     {
      int di=order[k];
      long units=TMToUnits(in.deals[di].volume);
      if(units<=0)
        {
         err="deal "+in.deals[di].ticket+" has no volume";
         return(false);
        }
      int entry=in.deals[di].entry;
      if(entry==TM_ENTRY_IN)
        {
         if(cur<0)
           {
            cur=next_index;
            next_index++;
            ArrayResize(lg_dir,cur+1);
            ArrayResize(lg_closed,cur+1);
            lg_dir[cur]=in.deals[di].type;
            lg_closed[cur]=false;
            open_units=0;
           }
         else
            if(in.deals[di].type!=lg_dir[cur])
              {
               err="deal "+in.deals[di].ticket+" is an 'in' deal in the opposite direction of the open position";
               return(false);
              }
         TMAddPart(parts,cur,di,units,true);
         open_units+=units;
        }
      else
         if(entry==TM_ENTRY_OUT || entry==TM_ENTRY_OUT_BY)
           {
            if(cur<0)
              {
               err="deal "+in.deals[di].ticket+" closes a position that is not open";
               return(false);
              }
            if(units>open_units)
              {
               err="deal "+in.deals[di].ticket+" closes more volume than is open";
               return(false);
              }
            TMAddPart(parts,cur,di,units,false);
            open_units-=units;
            if(open_units==0)
              {
               lg_closed[cur]=true;
               cur=-1;
              }
           }
         else
           {
            // inout: netting reversal
            if(cur<0 || open_units<=0)
              {
               err="reversal deal "+in.deals[di].ticket+" with no open position";
               return(false);
              }
            if(units<=open_units)
              {
               err="reversal deal "+in.deals[di].ticket+" does not exceed the open volume";
               return(false);
              }
            long closing_units=open_units;
            long opening_units=units-open_units;
            double cc=TMRoundHalfAway((in.deals[di].commission*(double)closing_units)/(double)units,cd);
            double cs=TMRoundHalfAway((in.deals[di].swap*(double)closing_units)/(double)units,cd);
            double cf=TMRoundHalfAway((in.deals[di].fee*(double)closing_units)/(double)units,cd);
            int pc=TMAddPart(parts,cur,di,closing_units,false);
            parts[pc].has_attr=true;
            parts[pc].attr_part=TM_PART_CLOSING;
            parts[pc].a_volume=(double)closing_units/(double)TM_UNITS_PER_LOT;
            parts[pc].a_commission=cc;
            parts[pc].a_swap=cs;
            parts[pc].a_fee=cf;
            parts[pc].a_profit=in.deals[di].profit;
            lg_closed[cur]=true;
            cur=next_index;
            next_index++;
            ArrayResize(lg_dir,cur+1);
            ArrayResize(lg_closed,cur+1);
            lg_dir[cur]=in.deals[di].type;
            lg_closed[cur]=false;
            int po=TMAddPart(parts,cur,di,opening_units,true);
            parts[po].has_attr=true;
            parts[po].attr_part=TM_PART_OPENING;
            parts[po].a_volume=(double)opening_units/(double)TM_UNITS_PER_LOT;
            parts[po].a_commission=TMRoundHalfAway(in.deals[di].commission-cc,cd);
            parts[po].a_swap=TMRoundHalfAway(in.deals[di].swap-cs,cd);
            parts[po].a_fee=TMRoundHalfAway(in.deals[di].fee-cf,cd);
            parts[po].a_profit=0.0;
            open_units=opening_units;
           }
     }
   open_remainder=(cur>=0);
   return(true);
  }

//+------------------------------------------------------------------+
//| Step 2: segments (SPEC s.4)                                        |
//+------------------------------------------------------------------+
void TMBuildSegments(CTMCaseInput &in,TMPart &parts[],const int &pidx[],TMShape &shapes[])
  {
   ArrayResize(shapes,0);
   double avg=0.0;
   long open_units=0;
   int n=ArraySize(pidx);
   int i=0;
   while(i<n)
     {
      long t=in.deals[parts[pidx[i]].deal].time_msc;
      while(i<n && in.deals[parts[pidx[i]].deal].time_msc==t)
        {
         int p=pidx[i];
         if(parts[p].opening)
           {
            double px=in.deals[parts[p].deal].price;
            if(open_units==0)
               avg=px;
            else
               avg=(avg*(double)open_units+px*(double)parts[p].units)/(double)(open_units+parts[p].units);
            open_units+=parts[p].units;
           }
         else
            open_units-=parts[p].units;
         i++;
        }
      if(open_units>0 && i<n)
        {
         int s=ArraySize(shapes);
         ArrayResize(shapes,s+1);
         shapes[s].from_msc=t;
         shapes[s].to_msc=in.deals[parts[pidx[i]].deal].time_msc;
         shapes[s].avg=avg;
         shapes[s].open_units=open_units;
        }
     }
  }

//+------------------------------------------------------------------+
//| Step 3: extremes (ticks or M1 bars, plus closing fills)           |
//+------------------------------------------------------------------+
void TMObserveClosingFills(CTMCaseInput &in,TMPart &parts[],const int &pidx[],const long from_msc,const long to_msc,TMExt &e)
  {
   int n=ArraySize(pidx);
   for(int k=0; k<n; k++)
     {
      int p=pidx[k];
      if(parts[p].opening)
         continue;
      long t=in.deals[parts[p].deal].time_msc;
      if(t<from_msc || t>to_msc)
         continue;
      TMObserve(e,t,in.deals[parts[p].deal].price);
     }
  }

void TMTickExtreme(CTMCaseInput &in,TMPart &parts[],const int &pidx[],const int direction,const long from_msc,const long to_msc,TMExt &e)
  {
   TMExtReset(e);
   int n=ArraySize(in.ticks);
   for(int i=0; i<n; i++)
     {
      long t=in.ticks[i].t;
      if(t<from_msc || t>to_msc)
         continue;
      double p=TMSidePrice(in,i,direction);
      if(p<=0.0)
         continue;
      TMObserve(e,t,p);
     }
   TMObserveClosingFills(in,parts,pidx,from_msc,to_msc,e);
  }

void TMBarExtreme(CTMCaseInput &in,TMPart &parts[],const int &pidx[],const int direction,const long from_msc,const long to_msc,TMExt &e)
  {
   TMExtReset(e);
   int n=ArraySize(in.bars);
   for(int i=0; i<n; i++)
     {
      if(!TMBarInRange(in,i,from_msc,to_msc))
         continue;
      long t=in.bars[i].t;
      if(direction==TM_BUY)
        {
         TMObserve(e,t,in.bars[i].low);
         TMObserve(e,t,in.bars[i].high);
        }
      else
        {
         double spread=in.bars[i].spread*in.point;
         TMObserve(e,t,in.bars[i].low+spread);
         TMObserve(e,t,in.bars[i].high+spread);
        }
     }
   TMObserveClosingFills(in,parts,pidx,from_msc,to_msc,e);
  }

//+------------------------------------------------------------------+
//| Step 4: gaps and precision (SPEC s.11)                             |
//+------------------------------------------------------------------+
void TMGapCheck(CTMCaseInput &in,const long a,const long b,long &longest,bool &unproven)
  {
   long g=b-a;
   if(g>longest)
      longest=g;
   if(g>TM_GAP_THRESHOLD_MS)
     {
      if(!in.bars_ok)
         unproven=true;
      else
        {
         int n=ArraySize(in.bars);
         for(int i=0; i<n; i++)
           {
            if(in.bars[i].t>a && in.bars[i].t+TM_BAR_MS<=b)
              {
               unproven=true;
               break;
              }
           }
        }
     }
  }

void TMGapInfo(CTMCaseInput &in,const int direction,const long from_msc,const long to_msc,long &count,long &longest,bool &unproven)
  {
   long prev=from_msc;
   count=0;
   longest=0;
   unproven=false;
   int n=ArraySize(in.ticks);
   for(int i=0; i<n; i++)
     {
      long t=in.ticks[i].t;
      if(t<from_msc || t>to_msc)
         continue;
      if(TMSidePrice(in,i,direction)<=0.0)
         continue;
      TMGapCheck(in,prev,t,longest,unproven);
      prev=t;
      count++;
     }
   TMGapCheck(in,prev,to_msc,longest,unproven);
  }

double TMMpplFor(CTMCaseInput &in,const string logical_id,const int segment_index)
  {
   int n=ArraySize(in.mppl_over);
   for(int i=0; i<n; i++)
      if(in.mppl_over[i].logical_id==logical_id && in.mppl_over[i].segment_index==segment_index)
         return(in.mppl_over[i].value);
   return(in.mppl_default);
  }

//+------------------------------------------------------------------+
//| Step 5: excursion                                                 |
//+------------------------------------------------------------------+
void TMComputeExcursion(CTMCaseInput &in,TMPart &parts[],const int &pidx[],const int r,const int direction,CTMCaseResult &res)
  {
   double pt=in.point;
   long open_msc=res.logical[r].open_msc;
   long close_msc=res.logical[r].close_msc;
   TMShape shapes[];
   TMBuildSegments(in,parts,pidx,shapes);

   int precision=TM_PREC_UNAVAILABLE;
   long tick_count=0;
   long longest_gap=LONG_MIN;
   if(in.ticks_ok)
     {
      long cnt=0;
      long lg=0;
      bool unproven=false;
      TMGapInfo(in,direction,open_msc,close_msc,cnt,lg,unproven);
      tick_count=cnt;
      longest_gap=lg;
      precision=(unproven ? TM_PREC_TICK_GAPS : TM_PREC_TICK);
     }
   else
      if(in.bars_ok && TMHasBarsInRange(in,open_msc,close_msc))
         precision=TM_PREC_M1;
      else
         precision=TM_PREC_UNAVAILABLE;

   long mae_best=-1;
   long mfe_best=-1;
   double mae_price=TM_NULL_DBL;
   long mae_time=LONG_MIN;
   double mfe_price=TM_NULL_DBL;
   long mfe_time=LONG_MIN;
   double mae_money_max=-1.0;
   double mfe_money_max=-1.0;
   bool money_known=true;

   int ns=ArraySize(shapes);
   for(int idx=0; idx<ns; idx++)
     {
      double lots=(double)shapes[idx].open_units/(double)TM_UNITS_PER_LOT;
      double mppl=TMMpplFor(in,res.logical[r].id,idx);
      long mae_pts=LONG_MIN;
      long mfe_pts=LONG_MIN;
      if(precision!=TM_PREC_UNAVAILABLE)
        {
         TMExt e;
         TMExtReset(e);
         if(precision==TM_PREC_M1)
            TMBarExtreme(in,parts,pidx,direction,shapes[idx].from_msc,shapes[idx].to_msc,e);
         else
            TMTickExtreme(in,parts,pidx,direction,shapes[idx].from_msc,shapes[idx].to_msc,e);
         if(e.count>0)
           {
            double mae_px=0.0;
            long mae_t=0;
            double mfe_px=0.0;
            long mfe_t=0;
            if(direction==TM_BUY)
              {
               mae_pts=TMPointsFromDiff(shapes[idx].avg-e.min_p,pt);
               mae_px=e.min_p;
               mae_t=e.min_t;
               mfe_pts=TMPointsFromDiff(e.max_p-shapes[idx].avg,pt);
               mfe_px=e.max_p;
               mfe_t=e.max_t;
              }
            else
              {
               mae_pts=TMPointsFromDiff(e.max_p-shapes[idx].avg,pt);
               mae_px=e.max_p;
               mae_t=e.max_t;
               mfe_pts=TMPointsFromDiff(shapes[idx].avg-e.min_p,pt);
               mfe_px=e.min_p;
               mfe_t=e.min_t;
              }
            if(mae_pts>mae_best)
              {
               mae_best=mae_pts;
               mae_price=mae_px;
               mae_time=mae_t;
              }
            if(mfe_pts>mfe_best)
              {
               mfe_best=mfe_pts;
               mfe_price=mfe_px;
               mfe_time=mfe_t;
              }
            if(TMIsNull(mppl))
               money_known=false;
            else
              {
               double mae_money=(double)mae_pts*lots*mppl;
               double mfe_money=(double)mfe_pts*lots*mppl;
               if(mae_money>mae_money_max)
                  mae_money_max=mae_money;
               if(mfe_money>mfe_money_max)
                  mfe_money_max=mfe_money;
              }
           }
        }
      int s=ArraySize(res.segs);
      ArrayResize(res.segs,s+1);
      res.segs[s].logical=r;
      res.segs[s].from_msc=shapes[idx].from_msc;
      res.segs[s].to_msc=shapes[idx].to_msc;
      res.segs[s].avg=shapes[idx].avg;
      res.segs[s].lots=lots;
      res.segs[s].mae_pts=mae_pts;
      res.segs[s].mfe_pts=mfe_pts;
      res.segs[s].mppl=mppl;
     }

   bool measured=(precision!=TM_PREC_UNAVAILABLE && mae_best>=0);
   int cd=in.currency_digits;
   res.logical[r].precision=(measured ? precision : TM_PREC_UNAVAILABLE);
   res.logical[r].mae_pts=(measured ? mae_best : LONG_MIN);
   res.logical[r].mae_price=(measured ? mae_price : TM_NULL_DBL);
   res.logical[r].mae_t=(measured ? mae_time : LONG_MIN);
   res.logical[r].mfe_pts=(measured ? mfe_best : LONG_MIN);
   res.logical[r].mfe_price=(measured ? mfe_price : TM_NULL_DBL);
   res.logical[r].mfe_t=(measured ? mfe_time : LONG_MIN);
   res.logical[r].mae_money=((measured && money_known && mae_money_max>=0.0) ? TMRoundHalfAway(mae_money_max,cd) : TM_NULL_DBL);
   res.logical[r].mfe_money=((measured && money_known && mfe_money_max>=0.0) ? TMRoundHalfAway(mfe_money_max,cd) : TM_NULL_DBL);
   res.logical[r].tick_count=(measured ? tick_count : 0);
   res.logical[r].longest_gap=((measured && precision!=TM_PREC_M1) ? longest_gap : LONG_MIN);
  }

//+------------------------------------------------------------------+
//| Step 6: risk and SL/TP events (SPEC s.5, s.6)                       |
//+------------------------------------------------------------------+
void TMAddEvent(CTMCaseResult &res,const int r,const long t,const double old_sl,const double new_sl,const double old_tp,const double new_tp,const double bid,const double ask,const int source)
  {
   int n=ArraySize(res.events);
   ArrayResize(res.events,n+1);
   res.events[n].logical=r;
   res.events[n].t=t;
   res.events[n].old_sl=old_sl;
   res.events[n].new_sl=new_sl;
   res.events[n].old_tp=old_tp;
   res.events[n].new_tp=new_tp;
   res.events[n].bid=bid;
   res.events[n].ask=ask;
   res.events[n].source=source;
  }

void TMComputeRiskAndEvents(CTMCaseInput &in,TMPart &parts[],const int &pidx[],const int r,const int direction,const double first_avg,CTMCaseResult &res)
  {
   double pt=in.point;
   long open_msc=res.logical[r].open_msc;
   long close_msc=res.logical[r].close_msc;
   int np=ArraySize(pidx);
   int first_deal=parts[pidx[0]].deal;
   int last_deal=parts[pidx[np-1]].deal;
   double entry_sl=TMLevelOrNull(in.deals[first_deal].sl);
   double entry_tp=TMLevelOrNull(in.deals[first_deal].tp);

   // live events inside [open, close], input order
   int live[];
   ArrayResize(live,0);
   int nl=ArraySize(in.live);
   for(int i=0; i<nl; i++)
      if(in.live[i].t>=open_msc && in.live[i].t<=close_msc)
        {
         int k=ArraySize(live);
         ArrayResize(live,k+1);
         live[k]=i;
        }

   double sl_at_entry=TM_NULL_DBL;
   int source=TM_SLSRC_NONE;
   double sl_set_seconds=TM_NULL_DBL;
   if(!TMIsNull(entry_sl))
     {
      sl_at_entry=entry_sl;
      source=TM_SLSRC_ORDER;
     }
   else
     {
      for(int k=0; k<ArraySize(live); k++)
        {
         int i=live[k];
         if(!TMIsNull(in.live[i].new_sl))
           {
            sl_at_entry=in.live[i].new_sl;
            source=TM_SLSRC_LIVE;
            sl_set_seconds=(double)(in.live[i].t-open_msc)/1000.0;
            break;
           }
        }
     }

   long initial_risk=LONG_MIN;
   if(!TMIsNull(sl_at_entry))
     {
      double diff=(direction==TM_BUY ? first_avg-sl_at_entry : sl_at_entry-first_avg);
      long pts=TMPointsFromDiff(diff,pt);
      if(pts>0)
         initial_risk=pts;
     }

   // closing deals, excluding reversal deals (their SL/TP is the NEW order's)
   int closing[];
   ArrayResize(closing,0);
   for(int k=0; k<np; k++)
     {
      int p=pidx[k];
      if(parts[p].opening || in.deals[parts[p].deal].entry==TM_ENTRY_INOUT)
         continue;
      int c=ArraySize(closing);
      ArrayResize(closing,c+1);
      closing[c]=parts[p].deal;
     }

   double cur_sl=entry_sl;
   double cur_tp=entry_tp;
   int li=0;
   int dj=0;
   int n_live=ArraySize(live);
   int n_close=ArraySize(closing);
   while(li<n_live || dj<n_close)
     {
      bool take_live=(li<n_live && (dj>=n_close || in.live[live[li]].t<=in.deals[closing[dj]].time_msc));
      if(take_live)
        {
         int i=live[li];
         TMAddEvent(res,r,in.live[i].t,in.live[i].old_sl,in.live[i].new_sl,in.live[i].old_tp,in.live[i].new_tp,in.live[i].bid,in.live[i].ask,in.live[i].source);
         cur_sl=in.live[i].new_sl;
         cur_tp=in.live[i].new_tp;
         li++;
        }
      else
        {
         int d=closing[dj];
         double d_sl=TMLevelOrNull(in.deals[d].sl);
         double d_tp=TMLevelOrNull(in.deals[d].tp);
         if(!TMSameLevel(d_sl,cur_sl) || !TMSameLevel(d_tp,cur_tp))
           {
            TMAddEvent(res,r,in.deals[d].time_msc,cur_sl,d_sl,cur_tp,d_tp,TM_NULL_DBL,TM_NULL_DBL,TM_SRC_HISTORY);
            cur_sl=d_sl;
            cur_tp=d_tp;
           }
         dj++;
        }
     }

   res.logical[r].sl_at_entry=sl_at_entry;
   res.logical[r].tp_at_entry=entry_tp;
   res.logical[r].sl_source=source;
   res.logical[r].no_sl=(source!=TM_SLSRC_ORDER);
   res.logical[r].sl_set_seconds=sl_set_seconds;
   bool by_reversal=(in.deals[last_deal].entry==TM_ENTRY_INOUT);
   res.logical[r].final_sl=(by_reversal ? cur_sl : TMLevelOrNull(in.deals[last_deal].sl));
   res.logical[r].final_tp=(by_reversal ? cur_tp : TMLevelOrNull(in.deals[last_deal].tp));
   res.logical[r].initial_risk=initial_risk;
  }

//+------------------------------------------------------------------+
//| Step 7: totals (SPEC s.9)                                          |
//+------------------------------------------------------------------+
void TMComputeTotals(CTMCaseInput &in,TMPart &parts[],const int &pidx[],const int r,CTMCaseResult &res)
  {
   double g=0.0;
   double c=0.0;
   double s=0.0;
   double f=0.0;
   int np=ArraySize(pidx);
   for(int k=0; k<np; k++)
     {
      int p=pidx[k];
      if(parts[p].has_attr)
        {
         g+=parts[p].a_profit;
         c+=parts[p].a_commission;
         s+=parts[p].a_swap;
         f+=parts[p].a_fee;
        }
      else
        {
         int d=parts[p].deal;
         g+=in.deals[d].profit;
         c+=in.deals[d].commission;
         s+=in.deals[d].swap;
         f+=in.deals[d].fee;
        }
     }
   int cd=in.currency_digits;
   double gross=TMRoundHalfAway(g,cd);
   double comm=TMRoundHalfAway(c,cd);
   double swp=TMRoundHalfAway(s,cd);
   double fe=TMRoundHalfAway(f,cd);
   res.logical[r].gross=gross;
   res.logical[r].commission=comm;
   res.logical[r].swap=swp;
   res.logical[r].fee=fe;
   res.logical[r].net=TMRoundHalfAway(gross+comm+swp+fe,cd);
  }

//+------------------------------------------------------------------+
//| Step 8: post-exit windows (SPEC s.7)                               |
//+------------------------------------------------------------------+
bool TMTpCrossed(const int direction,const double price,const double tp)
  {
   return(direction==TM_BUY ? price>=tp : price<=tp);
  }

bool TMSlCrossed(const int direction,const double price,const double sl)
  {
   return(direction==TM_BUY ? price<=sl : price>=sl);
  }

int TMFirstHit(const int tp,const long tp_t,const int sl,const long sl_t)
  {
   if(tp==TM_HIT_NA && sl==TM_HIT_NA)
      return(TM_FIRST_NA);
   if(tp==TM_HIT_UNKNOWN || sl==TM_HIT_UNKNOWN)
      return(TM_FIRST_UNKNOWN);
   if(tp_t==LONG_MIN && sl_t==LONG_MIN)
      return(TM_FIRST_NEITHER);
   if(sl_t==LONG_MIN)
      return(TM_FIRST_TP);
   if(tp_t==LONG_MIN)
      return(TM_FIRST_SL);
   if(tp_t<sl_t)
      return(TM_FIRST_TP);
   if(sl_t<tp_t)
      return(TM_FIRST_SL);
   return(TM_FIRST_AMBIGUOUS);
  }

void TMConsider(const int direction,const long t,const double favourable,const double adverse,const double tp,const double sl,
                bool &has_best,double &best,long &best_t,bool &has_worst,double &worst,long &worst_t,long &tp_t,long &sl_t)
  {
   if(!has_best || (direction==TM_BUY ? favourable>best : favourable<best))
     {
      has_best=true;
      best=favourable;
      best_t=t;
     }
   if(!has_worst || (direction==TM_BUY ? adverse<worst : adverse>worst))
     {
      has_worst=true;
      worst=adverse;
      worst_t=t;
     }
   if(!TMIsNull(tp) && tp_t==LONG_MIN && TMTpCrossed(direction,favourable,tp))
      tp_t=t;
   if(!TMIsNull(sl) && sl_t==LONG_MIN && TMSlCrossed(direction,adverse,sl))
      sl_t=t;
  }

/** Precision label and tick count for a post-exit window (SPEC s.7, s.11). */
void TMPostPrecision(CTMCaseInput &in,const int direction,const long from_msc,const long to_msc,int &precision,long &tick_count)
  {
   tick_count=0;
   if(in.post_ticks_ok)
     {
      long cnt=0;
      long lg=0;
      bool unproven=false;
      TMGapInfo(in,direction,from_msc,to_msc,cnt,lg,unproven);
      tick_count=cnt;
      precision=(unproven ? TM_PREC_TICK_GAPS : TM_PREC_TICK);
      return;
     }
   if(in.bars_ok && TMHasBarsInRange(in,from_msc,to_msc))
     {
      precision=TM_PREC_M1;
      return;
     }
   precision=TM_PREC_UNAVAILABLE;
  }

/** One observation for "left on the table"; returns true when the trade
 *  would have closed here (mirror of `step` in computeLeftOnTable). */
bool TMLeftStep(const int direction,const long t,const double favourable,const double adverse,const double tp,const double sl,
                bool &has_best,double &best,long &best_t,int &end_kind,long &end_time)
  {
   bool sl_hit=TMSlCrossed(direction,adverse,sl);
   bool tp_hit=(!TMIsNull(tp) && TMTpCrossed(direction,favourable,tp));
   if(sl_hit && tp_hit)
     {
      end_kind=TM_LEFT_AMBIGUOUS;
      end_time=t;
      return(true);
     }
   if(sl_hit)
     {
      end_kind=TM_LEFT_SL;
      end_time=t;
      return(true);
     }
   if(tp_hit)
     {
      has_best=true;
      best=tp;
      best_t=t;
      end_kind=TM_LEFT_TP;
      end_time=t;
      return(true);
     }
   if(!has_best || (direction==TM_BUY ? favourable>best : favourable<best))
     {
      has_best=true;
      best=favourable;
      best_t=t;
     }
   return(false);
  }

/** Profit left on the table (SPEC s.7.1): had the size closed at the final
 *  exit stayed open, the best price it could still have reached before the
 *  SL at close was touched, capped at the TP at close, within 24 hours. */
void TMComputeLeftOnTable(CTMCaseInput &in,const int r,const int direction,const long close_msc,const double reference,
                          const double tp,const double sl,const double lots,const double mppl,CTMCaseResult &res)
  {
   double pt=in.point;
   long from_msc=close_msc+1;
   long to_msc=close_msc+(long)TM_LEFT_MINUTES*60000;
   int precision=TM_PREC_UNAVAILABLE;
   long tick_count=0;
   TMPostPrecision(in,direction,from_msc,to_msc,precision,tick_count);
   res.logical[r].left_precision=precision;
   res.logical[r].left_ticks=tick_count;
   res.logical[r].left_end=TM_LEFT_NOT_REACHED;
   res.logical[r].left_end_t=LONG_MIN;
   res.logical[r].left_best=TM_NULL_DBL;
   res.logical[r].left_best_t=LONG_MIN;
   res.logical[r].left_points=LONG_MIN;
   res.logical[r].left_lots=lots;
   res.logical[r].left_mppl=mppl;
   res.logical[r].left_money=TM_NULL_DBL;
   if(TMIsNull(sl))
     {
      res.logical[r].left_end=TM_LEFT_NO_SL;
      return;
     }
   if(precision==TM_PREC_UNAVAILABLE)
     {
      res.logical[r].left_end=TM_LEFT_UNKNOWN;
      return;
     }

   bool has_best=false;
   double best=TM_NULL_DBL;
   long best_t=LONG_MIN;
   int end_kind=TM_LEFT_NOT_REACHED;
   long end_time=LONG_MIN;
   if(precision==TM_PREC_TICK || precision==TM_PREC_TICK_GAPS)
     {
      int n=ArraySize(in.ticks);
      for(int i=0; i<n; i++)
        {
         long t=in.ticks[i].t;
         if(t<from_msc || t>to_msc)
            continue;
         double p=TMSidePrice(in,i,direction);
         if(p<=0.0)
            continue;
         if(TMLeftStep(direction,t,p,p,tp,sl,has_best,best,best_t,end_kind,end_time))
            break;
        }
     }
   else
     {
      int n=ArraySize(in.bars);
      for(int i=0; i<n; i++)
        {
         if(!TMBarInRange(in,i,from_msc,to_msc))
            continue;
         double spread=(direction==TM_BUY ? 0.0 : in.bars[i].spread*pt);
         double high=in.bars[i].high+spread;
         double low=in.bars[i].low+spread;
         bool closes=(direction==TM_BUY ? TMLeftStep(direction,in.bars[i].t,high,low,tp,sl,has_best,best,best_t,end_kind,end_time) :
                    TMLeftStep(direction,in.bars[i].t,low,high,tp,sl,has_best,best,best_t,end_kind,end_time));
         if(closes)
            break;
        }
     }

   long points=(!has_best ? (long)0 : TMPointsFromDiff(direction==TM_BUY ? best-reference : reference-best,pt));
   res.logical[r].left_end=end_kind;
   res.logical[r].left_end_t=end_time;
   res.logical[r].left_best=(has_best ? best : TM_NULL_DBL);
   res.logical[r].left_best_t=(has_best ? best_t : LONG_MIN);
   res.logical[r].left_points=points;
   res.logical[r].left_money=(TMIsNull(mppl) ? TM_NULL_DBL : TMRoundHalfAway((double)points*lots*mppl,in.currency_digits));
  }

void TMComputePostExit(CTMCaseInput &in,const int r,const int direction,const long close_msc,const double tp,const double sl,
                       const double last_lots,const double last_mppl,CTMCaseResult &res)
  {
   double pt=in.point;
   long from_msc=close_msc+1;
   int minutes_list[3]= {15,60,240};
   for(int w=0; w<3; w++)
     {
      int minutes=minutes_list[w];
      long to_msc=close_msc+(long)minutes*60000;
      int precision=TM_PREC_UNAVAILABLE;
      long tick_count=0;
      TMPostPrecision(in,direction,from_msc,to_msc,precision,tick_count);

      bool has_best=false;
      double best=TM_NULL_DBL;
      long best_t=LONG_MIN;
      bool has_worst=false;
      double worst=TM_NULL_DBL;
      long worst_t=LONG_MIN;
      long tp_t=LONG_MIN;
      long sl_t=LONG_MIN;

      if(precision==TM_PREC_TICK || precision==TM_PREC_TICK_GAPS)
        {
         int n=ArraySize(in.ticks);
         for(int i=0; i<n; i++)
           {
            long t=in.ticks[i].t;
            if(t<from_msc || t>to_msc)
               continue;
            double p=TMSidePrice(in,i,direction);
            if(p<=0.0)
               continue;
            TMConsider(direction,t,p,p,tp,sl,has_best,best,best_t,has_worst,worst,worst_t,tp_t,sl_t);
           }
        }
      else
         if(precision==TM_PREC_M1)
           {
            int n=ArraySize(in.bars);
            for(int i=0; i<n; i++)
              {
               if(!TMBarInRange(in,i,from_msc,to_msc))
                  continue;
               double spread=(direction==TM_BUY ? 0.0 : in.bars[i].spread*pt);
               double high=in.bars[i].high+spread;
               double low=in.bars[i].low+spread;
               if(direction==TM_BUY)
                  TMConsider(direction,in.bars[i].t,high,low,tp,sl,has_best,best,best_t,has_worst,worst,worst_t,tp_t,sl_t);
               else
                  TMConsider(direction,in.bars[i].t,low,high,tp,sl,has_best,best,best_t,has_worst,worst,worst_t,tp_t,sl_t);
              }
           }

      int tp_hit=TM_HIT_NO;
      int sl_hit=TM_HIT_NO;
      if(TMIsNull(tp))
         tp_hit=TM_HIT_NA;
      else
         if(precision==TM_PREC_UNAVAILABLE)
            tp_hit=TM_HIT_UNKNOWN;
         else
            tp_hit=(tp_t!=LONG_MIN ? TM_HIT_YES : TM_HIT_NO);
      if(TMIsNull(sl))
         sl_hit=TM_HIT_NA;
      else
         if(precision==TM_PREC_UNAVAILABLE)
            sl_hit=TM_HIT_UNKNOWN;
         else
            sl_hit=(sl_t!=LONG_MIN ? TM_HIT_YES : TM_HIT_NO);

      long tp_t_out=(tp_hit==TM_HIT_YES ? tp_t : LONG_MIN);
      long sl_t_out=(sl_hit==TM_HIT_YES ? sl_t : LONG_MIN);

      int k=ArraySize(res.windows);
      ArrayResize(res.windows,k+1);
      res.windows[k].logical=r;
      res.windows[k].minutes=minutes;
      res.windows[k].from_msc=from_msc;
      res.windows[k].to_msc=to_msc;
      res.windows[k].precision=precision;
      res.windows[k].tick_count=tick_count;
      res.windows[k].best=(has_best ? best : TM_NULL_DBL);
      res.windows[k].best_t=(has_best ? best_t : LONG_MIN);
      res.windows[k].worst=(has_worst ? worst : TM_NULL_DBL);
      res.windows[k].worst_t=(has_worst ? worst_t : LONG_MIN);
      res.windows[k].tp_level=tp;
      res.windows[k].sl_level=sl;
      res.windows[k].tp_hit=tp_hit;
      res.windows[k].tp_t=tp_t_out;
      res.windows[k].sl_hit=sl_hit;
      res.windows[k].sl_t=sl_t_out;
      res.windows[k].first_hit=TMFirstHit(tp_hit,tp_t_out,sl_hit,sl_t_out);
     }
   TMComputeLeftOnTable(in,r,direction,close_msc,res.logical[r].post_ref,tp,sl,last_lots,last_mppl,res);
  }

//+------------------------------------------------------------------+
//| Entry point (mirror of rebuildCase)                               |
//+------------------------------------------------------------------+
bool TMRebuildCase(CTMCaseInput &in,CTMCaseResult &res)
  {
   res.Reset();
   int nd=ArraySize(in.deals);
   if(nd==0)
     {
      res.error="no deals";
      return(false);
     }
   string position_id=in.deals[0].position_id;
   for(int i=0; i<nd; i++)
      if(in.deals[i].position_id!=position_id)
        {
         res.error="deal "+in.deals[i].ticket+" belongs to another position";
         return(false);
        }

   int order[];
   TMSortDeals(in,order);
   TMPart parts[];
   int lg_dir[];
   bool lg_closed[];
   bool open_remainder=false;
   string err="";
   if(!TMSplitLogical(in,order,parts,lg_dir,lg_closed,open_remainder,err))
     {
      res.error=err;
      return(false);
     }

   int nlg=ArraySize(lg_dir);
   int np=ArraySize(parts);
   for(int lg=0; lg<nlg; lg++)
     {
      if(!lg_closed[lg])
         continue;
      int pidx[];
      ArrayResize(pidx,0);
      for(int p=0; p<np; p++)
         if(parts[p].logical==lg)
           {
            int k=ArraySize(pidx);
            ArrayResize(pidx,k+1);
            pidx[k]=p;
           }
      int npl=ArraySize(pidx);
      int r=ArraySize(res.logical);
      ArrayResize(res.logical,r+1);
      int direction=lg_dir[lg];
      res.logical[r].id=TMLogicalId(position_id,lg);
      res.logical[r].index=lg;
      res.logical[r].direction=direction;
      res.logical[r].open_msc=in.deals[parts[pidx[0]].deal].time_msc;
      res.logical[r].close_msc=in.deals[parts[pidx[npl-1]].deal].time_msc;

      for(int k=0; k<npl; k++)
        {
         int p=pidx[k];
         int d=ArraySize(res.deals);
         ArrayResize(res.deals,d+1);
         res.deals[d].logical=r;
         res.deals[d].deal=parts[p].deal;
         res.deals[d].has_attr=parts[p].has_attr;
         res.deals[d].attr_part=parts[p].attr_part;
         res.deals[d].a_volume=parts[p].a_volume;
         res.deals[d].a_commission=parts[p].a_commission;
         res.deals[d].a_swap=parts[p].a_swap;
         res.deals[d].a_fee=parts[p].a_fee;
         res.deals[d].a_profit=parts[p].a_profit;
        }

      long cf[];
      long ct[];
      TMDailyChunks(res.logical[r].open_msc,res.logical[r].close_msc,cf,ct);
      for(int k=0; k<ArraySize(cf); k++)
        {
         int c=ArraySize(res.chunks);
         ArrayResize(res.chunks,c+1);
         res.chunks[c].logical=r;
         res.chunks[c].from_msc=cf[k];
         res.chunks[c].to_msc=ct[k];
        }

      int seg_start=ArraySize(res.segs);
      TMComputeExcursion(in,parts,pidx,r,direction,res);
      double first_avg=(ArraySize(res.segs)>seg_start ? res.segs[seg_start].avg : in.deals[parts[pidx[0]].deal].price);
      TMComputeRiskAndEvents(in,parts,pidx,r,direction,first_avg,res);
      TMComputeTotals(in,parts,pidx,r,res);
      res.logical[r].has_post=in.post_requested;
      res.logical[r].post_ref=in.deals[parts[pidx[npl-1]].deal].price;
      if(in.post_requested)
        {
         double last_lots=(double)parts[pidx[npl-1]].units/(double)TM_UNITS_PER_LOT;
         double last_mppl=(ArraySize(res.segs)>seg_start ? res.segs[ArraySize(res.segs)-1].mppl : TM_NULL_DBL);
         TMComputePostExit(in,r,direction,res.logical[r].close_msc,res.logical[r].final_tp,res.logical[r].final_sl,last_lots,last_mppl,res);
        }
     }
   res.open_remainder=open_remainder;
   res.ok=true;
   return(true);
  }

#endif
//+------------------------------------------------------------------+
