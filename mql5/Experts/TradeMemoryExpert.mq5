//+------------------------------------------------------------------+
//| TradeMemoryExpert.mq5                                             |
//|                                                                    |
//| TradeMemory Expert - E1 build (history + dashboard).              |
//|                                                                    |
//| READ-ONLY. This program never places, modifies or closes an order |
//| or a position; it uses no trade function at all (enforced by      |
//| `npm run guard`). It works on its own: no website, no internet.   |
//|                                                                    |
//| What it does:                                                     |
//|  - rebuilds every closed position in the account history (from    |
//|    the "History from" date) using ticks, or M1 bars when ticks    |
//|    are missing (labelled), or leaves values blank;                |
//|  - keeps doing that for every position that closes later;         |
//|  - shows everything in a table on the chart (button top right).   |
//| Results are saved in <Common>\Files\TradeMemoryExpert so the next  |
//| start is instant.                                                  |
//+------------------------------------------------------------------+
#property copyright   "TradeMemory"
// MT5 file version: the MQL5 Market rejects a major version of 0 ("0.10" gave a
// compiler warning). The expert's own version is TM_CONNECTOR_VERSION.
#property version   "1.21"
#property description "TradeMemory Expert: MAE/MFE and trade details for every position, in a table on the chart. Read-only - never trades."

#include <TradeMemoryExpert\Config.mqh>
#include <TradeMemoryExpert\Log.mqh>
#include <TradeMemoryExpert\History.mqh>
#include <TradeMemoryExpert\Export.mqh>
#include <TradeMemoryExpert\Jobs.mqh>
#include <TradeMemoryExpert\Rows.mqh>
#include <TradeMemoryExpert\Dashboard.mqh>

input datetime InpHistoryFrom=0;          // History from (0 = all history)
input string   InpPipSizes="";            // Pip sizes, e.g. XAUUSD=0.1;EURUSD=0.0001 (blank = no pip values)
input bool     InpShowPips=false;         // Table shows MAE/MFE in pip (needs pip sizes)
input bool     InpShowTable=true;         // Show the table when the expert starts
input int      InpTableTop=90;            // Table top position (pixels from the top of the chart)
input int      InpFontSize=9;             // Table font size
input bool     InpAuditExport=false;      // Also save verification files (ticks + results)
input int      InpLogLevel=1;             // Log level: 0 errors, 1 info, 2 debug

TMAccountInfo  g_acct;
string         g_folder="";
long           g_history_from=0;
bool           g_active=false;
TMXPip         g_pips[];
TMXRow         g_rows[];
int            g_order[];
CTMXDashboard  g_dash;
CTMRebuildJob *g_job=NULL;
long           g_queue[];
long           g_done[];
long           g_wait_pos[];
long           g_wait_due[];
int            g_timer_calls=0;
bool           g_rows_changed=true;
ulong          g_last_render=0;
string         g_problem="";

//+------------------------------------------------------------------+
//| Small list helpers                                                |
//+------------------------------------------------------------------+
bool InList(const long v,const long &list[])
  {
   for(int i=0; i<ArraySize(list); i++)
      if(list[i]==v)
         return(true);
   return(false);
  }

void Append(const long v,long &list[])
  {
   int n=ArraySize(list);
   ArrayResize(list,n+1);
   list[n]=v;
  }

int WaitIndex(const long pos)
  {
   for(int i=0; i<ArraySize(g_wait_pos); i++)
      if(g_wait_pos[i]==pos)
         return(i);
   return(-1);
  }

void SetWait(const long pos,const long due)
  {
   int i=WaitIndex(pos);
   if(i<0)
     {
      i=ArraySize(g_wait_pos);
      ArrayResize(g_wait_pos,i+1);
      ArrayResize(g_wait_due,i+1);
      g_wait_pos[i]=pos;
     }
   g_wait_due[i]=due;
  }

//+------------------------------------------------------------------+
//| Rows: loaded from the saved records                               |
//+------------------------------------------------------------------+
int RowIndex(const string id)
  {
   for(int i=0; i<ArraySize(g_rows); i++)
      if(g_rows[i].id==id)
         return(i);
   return(-1);
  }

/** Reads one saved record into the table (keeps the highest revision). */
void LoadRowFromFile(const string path)
  {
   string text="";
   if(!TMReadTextFile(path,text))
      return;
   if(!TMRecordTextIsCurrent(text))
     {
      // written by an older calculation version: it is being calculated again
      TMLog(TM_LOG_DEBUG,"older record ignored: "+path);
      return;
     }
   string err="";
   CTMJsonParser parser;
   CTMJson *rec=parser.Parse(text,err);
   if(rec==NULL)
     {
      TMLog(TM_LOG_ERROR,"could not read "+path+": "+err);
      return;
     }
   string id=TMJString(rec.Get("logical_position_id"));
   int revision=TMJInt(rec.Get("revision"));
   int i=RowIndex(id);
   if(i>=0 && g_rows[i].revision>revision)
     {
      delete rec;
      return;
     }
   bool is_new=(i<0);
   if(is_new)
     {
      i=ArraySize(g_rows);
      ArrayResize(g_rows,i+1);
     }
   if(TMXRowFromRecord(rec,g_pips,g_rows[i]))
     {
      g_rows[i].file=path;
      g_rows_changed=true;
     }
   else
     {
      TMLog(TM_LOG_ERROR,"record "+path+" is incomplete; skipped");
      if(is_new)
         ArrayResize(g_rows,i);
     }
   delete rec;
  }

void LoadAllRows(void)
  {
   string name="";
   string filter=g_folder+"\\records\\*.json";
   long h=FileFindFirst(filter,name,FILE_COMMON);
   if(h==INVALID_HANDLE)
      return;
   do
     {
      LoadRowFromFile(g_folder+"\\records\\"+name);
     }
   while(FileFindNext(h,name));
   FileFindClose(h);
  }

/** Display order: newest close first. */
void SortRows(void)
  {
   int n=ArraySize(g_rows);
   ArrayResize(g_order,n);
   for(int i=0; i<n; i++)
      g_order[i]=i;
   for(int i=1; i<n; i++)
     {
      int key=g_order[i];
      int j=i-1;
      while(j>=0 && g_rows[g_order[j]].close_srv<g_rows[key].close_srv)
        {
         g_order[j+1]=g_order[j];
         j--;
        }
      g_order[j+1]=key;
     }
  }

//+------------------------------------------------------------------+
//| History scan: every position with a closing deal since the        |
//| "History from" date, newest first.                                |
//+------------------------------------------------------------------+
void ScanHistory(void)
  {
   datetime to=TimeTradeServer()+60;
   if(!HistorySelect((datetime)(g_history_from/1000),to))
     {
      TMLog(TM_LOG_ERROR,"HistorySelect failed, error "+IntegerToString(GetLastError()));
      return;
     }
   long now=TMNowServerMs();
   long found[];
   long found_t[];
   ArrayResize(found,0);
   ArrayResize(found_t,0);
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
      if(de==DEAL_ENTRY_IN)
         continue;
      long pos=HistoryDealGetInteger(ticket,DEAL_POSITION_ID);
      long t=HistoryDealGetInteger(ticket,DEAL_TIME_MSC);
      bool seen=false;
      for(int k=0; k<ArraySize(found); k++)
         if(found[k]==pos)
           {
            if(t>found_t[k])
               found_t[k]=t;
            seen=true;
            break;
           }
      if(!seen)
        {
         int k=ArraySize(found);
         ArrayResize(found,k+1);
         ArrayResize(found_t,k+1);
         found[k]=pos;
         found_t[k]=t;
        }
     }
   // newest close first
   int n=ArraySize(found);
   for(int i=1; i<n; i++)
     {
      long kp=found[i];
      long kt=found_t[i];
      int j=i-1;
      while(j>=0 && found_t[j]<kt)
        {
         found[j+1]=found[j];
         found_t[j+1]=found_t[j];
         j--;
        }
      found[j+1]=kp;
      found_t[j+1]=kt;
     }
   for(int i=0; i<n; i++)
     {
      long pos=found[i];
      if(InList(pos,g_done) || InList(pos,g_queue))
         continue;
      if(g_job!=NULL && g_job.position_id==pos)
         continue;
      int w=WaitIndex(pos);
      if(w>=0 && g_wait_due[w]>now)
         continue;
      Append(pos,g_queue);
     }
  }

//+------------------------------------------------------------------+
//| Status line                                                       |
//+------------------------------------------------------------------+
string StatusText(void)
  {
   string s=g_acct.login+" | "+g_acct.server+" | ";
   int left=ArraySize(g_queue)+(g_job!=NULL ? 1 : 0);
   if(left>0)
      s+="rebuilding history: "+IntegerToString(left)+" positions left";
   else
      s+="up to date: "+IntegerToString(ArraySize(g_rows))+" positions";
   if(g_problem!="")
      s+=" | "+g_problem;
   return(s);
  }

/** Counts table data changes; the dashboard redraws only when it moves. */
long g_rows_version=0;

void Redraw(const bool force)
  {
   ulong now=GetTickCount64();
   if(!force && now-g_last_render<1500)
      return;
   if(g_rows_changed)
     {
      SortRows();
      g_rows_changed=false;
      g_rows_version++;
     }
   g_dash.status=StatusText();
   g_dash.Render(g_rows,g_order,g_rows_version);
   g_last_render=now;
  }

//+------------------------------------------------------------------+
int OnInit(void)
  {
   g_tm_log_level=InpLogLevel;
   TMLoadAccount(g_acct);
   g_dash.Destroy();   // removes anything left on the chart by an earlier run
   g_dash.visible=InpShowTable;
   g_dash.show_pips=InpShowPips;
   g_dash.font_size=(InpFontSize<6 ? 6 : (InpFontSize>16 ? 16 : InpFontSize));
   g_dash.top=(InpTableTop<0 ? 0 : InpTableTop);
   if(g_acct.exchange)
     {
      g_active=false;
      g_problem="exchange-mode accounts are not supported";
      TMLog(TM_LOG_ERROR,g_problem);
      Redraw(true);
      return(INIT_SUCCEEDED);
     }
   string invalid="";
   TMXParsePipSizes(InpPipSizes,g_pips,invalid);
   if(invalid!="")
     {
      g_problem="pip sizes not understood: "+invalid;
      TMLog(TM_LOG_ERROR,g_problem);
     }
   g_history_from=(long)InpHistoryFrom*1000;
   g_folder=TM_ROOT_FOLDER+"\\"+TMSafeName(g_acct.login+"_"+g_acct.server);
   TMEnsureFolder(TM_ROOT_FOLDER);
   TMEnsureFolder(g_folder);
   TMEnsureFolder(g_folder+"\\records");
   TMEnsureFolder(g_folder+"\\audit");
   LoadAllRows();
   g_active=true;
   if(!EventSetTimer(1))
     {
      g_active=false;
      g_problem="could not start the 1-second timer (error "+IntegerToString(GetLastError())+")";
      TMLog(TM_LOG_ERROR,g_problem);
     }
   TMLog(TM_LOG_INFO,"started for "+g_acct.login+" on "+g_acct.server+"; "+IntegerToString(ArraySize(g_rows))+" saved positions loaded; files in Common\\Files\\"+g_folder);
   Redraw(true);
   return(INIT_SUCCEEDED);
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   if(CheckPointer(g_job)==POINTER_DYNAMIC)
      delete g_job;
   g_job=NULL;
   g_dash.Destroy();
   TMLog(TM_LOG_DEBUG,"stopped, reason "+IntegerToString(reason));
  }

void OnTimer(void)
  {
   if(!g_active)
      return;
   g_timer_calls++;
   ulong started=GetTickCount64();
   // Work for up to ~100 ms per second, so clicks on the table are answered quickly.
   while(GetTickCount64()-started<100)
     {
      if(g_job==NULL)
        {
         if(ArraySize(g_queue)==0)
           {
            if(g_timer_calls%10==1)
               ScanHistory();
            if(ArraySize(g_queue)==0)
               break;
           }
         long pos=g_queue[0];
         if(!ArrayRemove(g_queue,0,1))
            ArrayResize(g_queue,0);
         g_job=new CTMRebuildJob(pos);
        }
      if(g_job.IsWaiting())
         break;
      g_job.Step(g_acct,g_folder,g_history_from,InpAuditExport);
      if(g_job.stage==TM_JOB_DONE)
        {
         for(int i=0; i<ArraySize(g_job.written_files); i++)
            LoadRowFromFile(g_job.written_files[i]);
         if(g_job.position_finished)
            Append(g_job.position_id,g_done);
         else
            if(g_job.next_due_msc!=LONG_MIN)
               SetWait(g_job.position_id,g_job.next_due_msc);
         delete g_job;
         g_job=NULL;
        }
     }
   Redraw(false);
  }

void OnChartEvent(const int id,const long &lparam,const double &dparam,const string &sparam)
  {
   if(id==CHARTEVENT_OBJECT_CLICK)
     {
      // Buttons are kept between redraws, so release the pressed look first.
      // (no ObjectFind/ObjectGet here: those wait for the chart)
      if(StringFind(sparam,TMX_PREFIX)==0)
         ObjectSetInteger(0,sparam,OBJPROP_STATE,false);
      if(g_dash.OnClick(sparam,ArraySize(g_order)))
         Redraw(true);
      else
         ChartRedraw(0);
     }
   if(id==CHARTEVENT_CHART_CHANGE)
      Redraw(true);
  }
//+------------------------------------------------------------------+
