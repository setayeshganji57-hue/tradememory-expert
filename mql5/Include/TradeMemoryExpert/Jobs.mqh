//+------------------------------------------------------------------+
//| TradeMemory Expert - non-blocking rebuild of one position.     |
//|                                                                    |
//| One Step() per 1-second timer call, so the EA never sits in a      |
//| long loop (SPEC D-SPEC-5): collect deals -> M1 bars -> tick        |
//| chunks (one chunk per step, up to 5 attempts >= 2 s apart) ->      |
//| compute -> write local files.                                      |
//+------------------------------------------------------------------+
#ifndef TM_JOBS_MQH
#define TM_JOBS_MQH

#include <TradeMemoryExpert\Config.mqh>
#include <TradeMemoryExpert\Types.mqh>
#include <TradeMemoryExpert\Log.mqh>
#include <TradeMemoryExpert\Rebuild.mqh>
#include <TradeMemoryExpert\History.mqh>
#include <TradeMemoryExpert\Export.mqh>

#define TM_JOB_COLLECT  0
#define TM_JOB_BARS     1
#define TM_JOB_TICKS    2
#define TM_JOB_COMPUTE  3
#define TM_JOB_DONE     4

class CTMRebuildJob
  {
public:
   long              position_id;
   int               stage;
   bool              position_finished;   // nothing more will ever be written for it
   long              next_due_msc;        // server ms when it next needs a look (LONG_MIN = none)
   int               records_written;
   string            last_message;
   string            written_files[];

private:
   int               m_attempts;
   ulong             m_next_try;
   string            m_symbol;
   double            m_contract_size;
   CTMCaseInput      m_in;
   long              m_cf[];
   long              m_ct[];
   int               m_chunk;
   int               m_chunk_first_tick;
   string            m_need_id[];
   int               m_need_rev[];
   long              m_win_from;
   long              m_win_to;

   string            RecordPath(const string folder,const string logical_id,const int rev)
     {
      // ':' (netting ids) is not allowed in Windows file names; TMSafeName maps it to '_'.
      return(folder+"\\records\\"+TMSafeName(logical_id)+"_r"+IntegerToString(rev)+".json");
     }
   /** A saved record counts only if this calculation version wrote it; an
    *  older record (e.g. without "left on the table") is calculated again. */
   bool              IsCurrent(const string path)
     {
      if(!FileIsExist(path,FILE_COMMON))
         return(false);
      string text="";
      if(!TMReadTextFile(path,text))
         return(false);
      return(TMRecordTextIsCurrent(text));
     }
   bool              Waiting(void)
     {
      return(GetTickCount64()<m_next_try);
     }
   void              RetryLater(void)
     {
      m_attempts++;
      m_next_try=GetTickCount64()+(ulong)TM_FETCH_RETRY_MS;
     }

public:
                     CTMRebuildJob(const long pos_id)
     {
      position_id=pos_id;
      stage=TM_JOB_COLLECT;
      position_finished=false;
      next_due_msc=LONG_MIN;
      records_written=0;
      last_message="";
      m_attempts=0;
      m_next_try=0;
      m_symbol="";
      m_contract_size=0.0;
      m_chunk=0;
      m_chunk_first_tick=0;
      m_win_from=0;
      m_win_to=0;
     }

private:
   //--- stage 0: what needs to be written for this position, and the price window
   void              Collect(const string folder,const long history_from_msc,TMAccountInfo &acct)
     {
      string err="";
      m_in.currency_digits=acct.currency_digits;
      m_in.netting=acct.netting;
      if(!TMLoadPositionDeals(position_id,m_in,m_symbol,err))
        {
         TMLog(TM_LOG_ERROR,"position "+IntegerToString(position_id)+": "+err);
         last_message="position "+IntegerToString(position_id)+": "+err;
         stage=TM_JOB_DONE;
         return;
        }
      if(!TMLoadSymbol(m_symbol,m_in,m_contract_size))
        {
         TMLog(TM_LOG_ERROR,"position "+IntegerToString(position_id)+": cannot read symbol "+m_symbol);
         stage=TM_JOB_DONE;
         return;
        }
      // Structure-only pass: which logical trades are closed, and when.
      m_in.ticks_ok=false;
      m_in.bars_ok=false;
      m_in.post_requested=false;
      CTMCaseResult res;
      if(!TMRebuildCase(m_in,res))
        {
         TMLog(TM_LOG_ERROR,"position "+IntegerToString(position_id)+": "+res.error);
         last_message="position "+IntegerToString(position_id)+" could not be rebuilt: "+res.error;
         stage=TM_JOB_DONE;
         return;
        }
      long now=TMNowServerMs();
      bool all_final=!res.open_remainder;
      ArrayResize(m_need_id,0);
      ArrayResize(m_need_rev,0);
      m_win_from=LONG_MAX;
      m_win_to=LONG_MIN;
      for(int r=0; r<ArraySize(res.logical); r++)
        {
         if(res.logical[r].open_msc<history_from_msc)
            continue;   // before the "History from" input: not rebuilt
         string id=res.logical[r].id;
         long close_msc=res.logical[r].close_msc;
         bool has_r2=IsCurrent(RecordPath(folder,id,2));
         if(has_r2)
            continue;
         all_final=false;
         int target=0;
         if(now>=close_msc+TM_REV2_DELAY_MS)
            target=2;
         else
            if(now>=close_msc+TM_REV1_SETTLE_MS)
               target=1;
         long due=(target==0 ? close_msc+TM_REV1_SETTLE_MS : close_msc+TM_REV2_DELAY_MS);
         if(target==1 && IsCurrent(RecordPath(folder,id,1)))
            target=0;
         if(target==0)
           {
            if(next_due_msc==LONG_MIN || due<next_due_msc)
               next_due_msc=due;
            continue;
           }
         int k=ArraySize(m_need_id);
         ArrayResize(m_need_id,k+1);
         ArrayResize(m_need_rev,k+1);
         m_need_id[k]=id;
         m_need_rev[k]=target;
         if(target==1 && (next_due_msc==LONG_MIN || close_msc+TM_REV2_DELAY_MS<next_due_msc))
            next_due_msc=close_msc+TM_REV2_DELAY_MS;
         long wf=res.logical[r].open_msc;
         long wt=(target==2 ? close_msc+TM_POST_MAX_MS : close_msc);
         if(wf<m_win_from)
            m_win_from=wf;
         if(wt>m_win_to)
            m_win_to=wt;
        }
      position_finished=all_final;
      if(ArraySize(m_need_id)==0)
        {
         stage=TM_JOB_DONE;
         return;
        }
      TMDailyChunks(m_win_from,m_win_to,m_cf,m_ct);
      m_attempts=0;
      m_next_try=0;
      stage=TM_JOB_BARS;
     }

   //--- stage 1: M1 bars for the whole window
   void              FetchBars(void)
     {
      if(Waiting())
         return;
      int n=TMFetchBars(m_symbol,m_win_from,m_win_to,m_in);
      if(n<0)
        {
         RetryLater();
         if(m_attempts<TM_FETCH_ATTEMPTS)
            return;
         m_in.bars_ok=false;
         ArrayResize(m_in.bars,0);
         TMLog(TM_LOG_INFO,"position "+IntegerToString(position_id)+": M1 bars unavailable after "+IntegerToString(TM_FETCH_ATTEMPTS)+" attempts");
        }
      else
         m_in.bars_ok=true;
      ArrayResize(m_in.ticks,0);
      m_chunk=0;
      m_attempts=0;
      m_next_try=0;
      stage=TM_JOB_TICKS;
     }

   //--- stage 2: one tick chunk per call
   void              FetchTicks(void)
     {
      if(Waiting())
         return;
      m_chunk_first_tick=ArraySize(m_in.ticks);
      int n=TMFetchTicksChunk(m_symbol,m_cf[m_chunk],m_ct[m_chunk],m_in);
      if(n<0)
        {
         ArrayResize(m_in.ticks,m_chunk_first_tick);
         RetryLater();
         if(m_attempts<TM_FETCH_ATTEMPTS)
            return;
         // Ticks failed: the whole position falls back to M1 (no mixing, SPEC s.11.1).
         TMLog(TM_LOG_INFO,"position "+IntegerToString(position_id)+": ticks unavailable after "+IntegerToString(TM_FETCH_ATTEMPTS)+" attempts; using M1 bars");
         m_in.ticks_ok=false;
         ArrayResize(m_in.ticks,0);
         stage=TM_JOB_COMPUTE;
         return;
        }
      if(m_attempts<TM_FETCH_ATTEMPTS-1 && TMChunkLooksUnsynced(m_in,m_chunk_first_tick,m_cf[m_chunk],m_ct[m_chunk]))
        {
         ArrayResize(m_in.ticks,m_chunk_first_tick);
         RetryLater();
         TMLog(TM_LOG_DEBUG,"position "+IntegerToString(position_id)+": tick chunk "+IntegerToString(m_chunk)+" looks unsynchronized, retrying");
         return;
        }
      m_chunk++;
      m_attempts=0;
      m_next_try=0;
      if(m_chunk>=ArraySize(m_cf))
        {
         m_in.ticks_ok=true;
         stage=TM_JOB_COMPUTE;
        }
     }

   //--- stage 3: calculate and write local files
   void              Compute(TMAccountInfo &acct,const string folder,const bool audit_export)
     {
      bool any_rev2=false;
      for(int k=0; k<ArraySize(m_need_rev); k++)
         if(m_need_rev[k]==2)
            any_rev2=true;
      m_in.post_requested=any_rev2;
      m_in.post_ticks_ok=m_in.ticks_ok;

      // Pass 1 gives each segment's average entry; the value of one point
      // per lot is then read from MT5 for each segment (SPEC s.9).
      m_in.mppl_default=TM_NULL_DBL;
      ArrayResize(m_in.mppl_over,0);
      CTMCaseResult first;
      if(!TMRebuildCase(m_in,first))
        {
         TMLog(TM_LOG_ERROR,"position "+IntegerToString(position_id)+": "+first.error);
         stage=TM_JOB_DONE;
         return;
        }
      for(int r=0; r<ArraySize(first.logical); r++)
        {
         int seg_index=0;
         for(int s=0; s<ArraySize(first.segs); s++)
           {
            if(first.segs[s].logical!=r)
               continue;
            int k=ArraySize(m_in.mppl_over);
            ArrayResize(m_in.mppl_over,k+1);
            m_in.mppl_over[k].logical_id=first.logical[r].id;
            m_in.mppl_over[k].segment_index=seg_index;
            m_in.mppl_over[k].value=TMMoneyPerPointPerLot(m_symbol,first.logical[r].direction,first.segs[s].avg,m_in.point);
            seg_index++;
           }
        }
      CTMCaseResult res;
      if(!TMRebuildCase(m_in,res))
        {
         TMLog(TM_LOG_ERROR,"position "+IntegerToString(position_id)+": "+res.error);
         stage=TM_JOB_DONE;
         return;
        }

      long offset_sec=TMServerUtcOffsetSec();
      long captured=TMNowUtcMs();
      int max_rev=(any_rev2 ? 2 : 1);
      if(audit_export)
        {
         string path=folder+"\\audit\\"+IntegerToString(position_id)+"_r"+IntegerToString(max_rev)+"_"+IntegerToString(TMNowServerMs())+".json";
         if(TMWriteAuditCase(path,IntegerToString(position_id),m_in,res))
            TMLog(TM_LOG_INFO,"audit file written: Common\\Files\\"+path);
        }
      for(int k=0; k<ArraySize(m_need_id); k++)
        {
         for(int r=0; r<ArraySize(res.logical); r++)
           {
            if(res.logical[r].id!=m_need_id[k])
               continue;
            string json=TMRecordJson(m_in,res,r,m_need_rev[k],acct,m_contract_size,offset_sec,captured);
            string path=RecordPath(folder,m_need_id[k],m_need_rev[k]);
            if(TMWriteTextFile(path,json))
              {
               records_written++;
               int wf=ArraySize(written_files);
               ArrayResize(written_files,wf+1);
               written_files[wf]=path;
               last_message=res.logical[r].id+" revision "+IntegerToString(m_need_rev[k])+" ("+TMPrecisionText(res.logical[r].precision)+")";
               TMLog(TM_LOG_INFO,"record written: Common\\Files\\"+path);
              }
           }
        }
      stage=TM_JOB_DONE;
     }

public:
   /** True while waiting between fetch attempts (nothing to do this moment). */
   bool              IsWaiting(void)
     {
      return(Waiting());
     }

   void              Step(TMAccountInfo &acct,const string folder,const long history_from_msc,const bool audit_export)
     {
      if(stage==TM_JOB_COLLECT)
         Collect(folder,history_from_msc,acct);
      else
         if(stage==TM_JOB_BARS)
            FetchBars();
         else
            if(stage==TM_JOB_TICKS)
               FetchTicks();
            else
               if(stage==TM_JOB_COMPUTE)
                  Compute(acct,folder,audit_export);
     }
  };

#endif
//+------------------------------------------------------------------+
