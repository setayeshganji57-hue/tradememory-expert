//+------------------------------------------------------------------+
//| TradeMemoryExpertTests.mq5                                        |
//|                                                                    |
//| Verification plan A, MQL5 side: runs the shared fixtures          |
//| (connector/fixtures/cases, embedded in TestFixtures.mqh) through  |
//| the same calculation the EA uses (Rebuild.mqh) and compares every |
//| value with the hand-calculated expectation, using the same        |
//| precision rules as the TypeScript tests.                          |
//|                                                                    |
//| Output: the Experts/Scripts journal, and                           |
//| <Common>\Files\TradeMemory\tests\results.txt                      |
//| READ-ONLY: performs no trading of any kind.                        |
//+------------------------------------------------------------------+
#property copyright   "TradeMemory"
// MT5 file version: the MQL5 Market rejects a major version of 0 ("0.10" gave a
// compiler warning). The connector's own version is TM_CONNECTOR_VERSION.
#property version     "1.00"
#property description "TradeMemory Expert - calculation and table parity tests (no trading)."

#include <TradeMemoryExpert\Config.mqh>
#include <TradeMemoryExpert\Rebuild.mqh>
#include <TradeMemoryExpert\CaseJson.mqh>
#include <TradeMemoryExpert\Export.mqh>
#include <TradeMemoryExpert\Rows.mqh>
#include <TradeMemoryExpert\TestFixtures.mqh>

string g_report="";

void Out(const string line)
  {
   Print(line);
   g_report+=line+"\n";
  }

//+------------------------------------------------------------------+
//| Parse a fixture into an input object. Caller deletes the root.    |
//+------------------------------------------------------------------+
CTMJson *LoadFixture(const int i,CTMCaseInput &in,string &err)
  {
   string json="";
   TMFixtureJson(i,json);
   CTMJsonParser parser;
   CTMJson *root=parser.Parse(json,err);
   if(root==NULL)
      return(NULL);
   if(!TMCaseInputFromJson(root.Get("input"),in,err))
     {
      delete root;
      return(NULL);
     }
   return(root);
  }

//+------------------------------------------------------------------+
//| Compare a computed result with the fixture's expected result.     |
//+------------------------------------------------------------------+
bool CompareWithExpected(CTMJson *root,CTMCaseInput &in,CTMCaseResult &res,int &checked,int &failed,string &report)
  {
   string err="";
   string actual_json=TMResultToJson(in,res);
   CTMJsonParser parser;
   CTMJson *actual=parser.Parse(actual_json,err);
   if(actual==NULL)
     {
      report+="      could not re-read the computed result: "+err+"\n";
      failed++;
      return(false);
     }
   TMCompareTrees(root.Get("expected"),actual,"","",in.digits,in.currency_digits,checked,failed,report);
   delete actual;
   return(failed==0);
  }

//+------------------------------------------------------------------+
//| One fixture: rebuild and compare every value.                     |
//+------------------------------------------------------------------+
bool RunFixture(const int i)
  {
   string id=TMFixtureId(i);
   CTMCaseInput in;
   string err="";
   CTMJson *root=LoadFixture(i,in,err);
   if(root==NULL)
     {
      Out(id+"  FAIL  cannot read fixture: "+err);
      return(false);
     }
   CTMCaseResult res;
   if(!TMRebuildCase(in,res))
     {
      Out(id+"  FAIL  calculation rejected the input: "+res.error);
      delete root;
      return(false);
     }
   int checked=0;
   int failed=0;
   string report="";
   bool ok=CompareWithExpected(root,in,res,checked,failed,report);
   delete root;
   if(ok)
      Out(id+"  PASS  ("+IntegerToString(checked)+" values identical)");
   else
     {
      Out(id+"  FAIL  ("+IntegerToString(failed)+" of "+IntegerToString(checked)+" values differ)");
      Out(report);
     }
   return(ok);
  }

int FindFixture(const string id)
  {
   for(int i=0; i<TM_FIXTURE_COUNT; i++)
      if(TMFixtureId(i)==id)
         return(i);
   return(-1);
  }

//+------------------------------------------------------------------+
//| F13: the segment result equals the simple single-entry formula.   |
//+------------------------------------------------------------------+
bool CheckSingleEntryEquivalence(void)
  {
   int i=FindFixture("F13");
   CTMCaseInput in;
   string err="";
   CTMJson *root=LoadFixture(i,in,err);
   if(root==NULL)
     {
      Out("F13-simple  FAIL  "+err);
      return(false);
     }
   delete root;
   CTMCaseResult res;
   TMRebuildCase(in,res);
   int entry=-1;
   int exit_deal=-1;
   for(int k=0; k<ArraySize(in.deals); k++)
     {
      if(in.deals[k].entry==TM_ENTRY_IN)
         entry=k;
      if(in.deals[k].entry==TM_ENTRY_OUT)
         exit_deal=k;
     }
   if(entry<0 || exit_deal<0)
     {
      Out("F13-simple  FAIL  fixture has no single entry/exit");
      return(false);
     }
   double lo=in.deals[exit_deal].price;
   double hi=in.deals[exit_deal].price;
   for(int k=0; k<ArraySize(in.ticks); k++)
     {
      if(in.ticks[k].t<in.deals[entry].time_msc || in.ticks[k].t>in.deals[exit_deal].time_msc)
         continue;
      if(in.ticks[k].bid<lo)
         lo=in.ticks[k].bid;
      if(in.ticks[k].bid>hi)
         hi=in.ticks[k].bid;
     }
   long simple_mae=TMPointsFromDiff(in.deals[entry].price-lo,in.point);
   long simple_mfe=TMPointsFromDiff(hi-in.deals[entry].price,in.point);
   bool ok=(ArraySize(res.segs)==1 && res.logical[0].mae_pts==simple_mae && res.logical[0].mfe_pts==simple_mfe &&
            res.segs[0].mae_pts==simple_mae && res.segs[0].mfe_pts==simple_mfe);
   Out("F13-simple  "+(ok ? "PASS" : "FAIL")+"  segment MAE/MFE "+IntegerToString(res.logical[0].mae_pts)+"/"+
       IntegerToString(res.logical[0].mfe_pts)+" vs simple "+IntegerToString(simple_mae)+"/"+IntegerToString(simple_mfe));
   return(ok);
  }

//+------------------------------------------------------------------+
//| F14: daily chunked retrieval returns every tick exactly once.     |
//+------------------------------------------------------------------+
bool CheckChunkReassembly(void)
  {
   int i=FindFixture("F14");
   CTMCaseInput in;
   string err="";
   CTMJson *root=LoadFixture(i,in,err);
   if(root==NULL)
     {
      Out("F14-chunks  FAIL  "+err);
      return(false);
     }
   long open_msc=in.deals[0].time_msc;
   long close_msc=in.deals[0].time_msc;
   for(int k=0; k<ArraySize(in.deals); k++)
     {
      if(in.deals[k].time_msc<open_msc)
         open_msc=in.deals[k].time_msc;
      if(in.deals[k].time_msc>close_msc)
         close_msc=in.deals[k].time_msc;
     }
   long cf[];
   long ct[];
   TMDailyChunks(open_msc,close_msc,cf,ct);
   TMTick joined[];
   ArrayResize(joined,0);
   for(int c=0; c<ArraySize(cf); c++)
      for(int k=0; k<ArraySize(in.ticks); k++)
         if(in.ticks[k].t>=cf[c] && in.ticks[k].t<=ct[c])
           {
            int n=ArraySize(joined);
            ArrayResize(joined,n+1);
            joined[n].t=in.ticks[k].t;
            joined[n].bid=in.ticks[k].bid;
            joined[n].ask=in.ticks[k].ask;
           }
   int window=0;
   for(int k=0; k<ArraySize(in.ticks); k++)
      if(in.ticks[k].t>=open_msc && in.ticks[k].t<=close_msc)
         window++;
   // Replace the input's ticks with the chunk-reassembled ones and rerun.
   ArrayResize(in.ticks,ArraySize(joined));
   for(int k=0; k<ArraySize(joined); k++)
     {
      in.ticks[k].t=joined[k].t;
      in.ticks[k].bid=joined[k].bid;
      in.ticks[k].ask=joined[k].ask;
     }
   CTMCaseResult res;
   TMRebuildCase(in,res);
   int checked=0;
   int failed=0;
   string report="";
   bool same=CompareWithExpected(root,in,res,checked,failed,report);
   delete root;
   bool ok=(ArraySize(cf)==3 && ArraySize(joined)==window && window==349 && same);
   Out("F14-chunks  "+(ok ? "PASS" : "FAIL")+"  "+IntegerToString(ArraySize(cf))+" chunks, "+
       IntegerToString(ArraySize(joined))+" ticks reassembled (window has "+IntegerToString(window)+")");
   if(!same)
      Out(report);
   return(ok);
  }

//+------------------------------------------------------------------+
//| Table rows: record written by the EA's writer -> row, compared    |
//| with the TypeScript rows (src/rows.ts) embedded in the fixture.    |
//| Account details mirror src/fixture-records.ts.                    |
//+------------------------------------------------------------------+
void TMTestAccount(CTMCaseInput &in,TMAccountInfo &a)
  {
   a.login="1000001";
   a.server="TestBroker-Demo";
   a.company="Synthetic Broker Ltd.";
   a.currency="USD";
   a.currency_digits=in.currency_digits;
   a.netting=in.netting;
   a.exchange=false;
   a.trade_mode="demo";
  }

bool RunRows(const int i)
  {
   string id=TMFixtureId(i)+"-rows";
   CTMCaseInput in;
   string err="";
   CTMJson *root=LoadFixture(i,in,err);
   if(root==NULL)
     {
      Out(id+"  FAIL  cannot read fixture: "+err);
      return(false);
     }
   CTMCaseResult res;
   CTMJson *expected=root.Get("rows");
   if(!TMRebuildCase(in,res) || expected==NULL || expected.Size()!=ArraySize(res.logical))
     {
      Out(id+"  FAIL  rows missing or calculation rejected the input");
      delete root;
      return(false);
     }
   TMAccountInfo acct;
   TMTestAccount(in,acct);
   TMXPip pips[];
   string invalid="";
   TMXParsePipSizes("XAUUSD=0.1;EURUSD=0.0001",pips,invalid);
   int checked=0;
   int failed=0;
   string report="";
   for(int r=0; r<ArraySize(res.logical); r++)
     {
      int rev=(res.logical[r].has_post ? 2 : 1);
      string rec_json=TMRecordJson(in,res,r,rev,acct,100.0,7200,0);
      CTMJsonParser p1;
      CTMJson *rec=p1.Parse(rec_json,err);
      TMXRow row;
      if(rec==NULL || !TMXRowFromRecord(rec,pips,row))
        {
         failed++;
         report+="      row "+IntegerToString(r)+": could not build the row ("+err+")\n";
         if(rec!=NULL)
            delete rec;
         continue;
        }
      delete rec;
      CTMJsonParser p2;
      CTMJson *actual=p2.Parse(TMXRowToJson(row),err);
      if(actual==NULL)
        {
         failed++;
         report+="      row "+IntegerToString(r)+": could not re-read the row\n";
         continue;
        }
      TMCompareTrees(expected.At(r),actual,"rows["+IntegerToString(r)+"]","",in.digits,in.currency_digits,checked,failed,report);
      delete actual;
     }
   delete root;
   bool ok=(failed==0);
   if(ok)
      Out(id+"  PASS  ("+IntegerToString(checked)+" values identical)");
   else
     {
      Out(id+"  FAIL  ("+IntegerToString(failed)+" of "+IntegerToString(checked)+" values differ)");
      Out(report);
     }
   return(ok);
  }

//+------------------------------------------------------------------+
void OnStart()
  {
   Out("TradeMemory Expert "+TM_CONNECTOR_VERSION+" - calculation and table parity tests ("+TM_FORMULA_VERSION+")");
   int passed=0;
   int total=0;
   for(int i=0; i<TM_FIXTURE_COUNT; i++)
     {
      total++;
      if(RunFixture(i))
         passed++;
     }
   for(int i=0; i<TM_FIXTURE_COUNT; i++)
     {
      total++;
      if(RunRows(i))
         passed++;
     }
   total++;
   if(CheckSingleEntryEquivalence())
      passed++;
   total++;
   if(CheckChunkReassembly())
      passed++;
   Out("TOTAL: "+IntegerToString(passed)+"/"+IntegerToString(total)+" PASS"+(passed==total ? "" : "  <-- FAILURES ABOVE"));

   if(!FolderCreate(TM_ROOT_FOLDER,FILE_COMMON))
      Print("Note: could not create folder ",TM_ROOT_FOLDER," (it may already exist)");
   if(!FolderCreate(TM_ROOT_FOLDER+"\\tests",FILE_COMMON))
      Print("Note: could not create folder ",TM_ROOT_FOLDER,"\\tests (it may already exist)");
   string path=TM_ROOT_FOLDER+"\\tests\\results.txt";
   int h=FileOpen(path,FILE_WRITE|FILE_TXT|FILE_ANSI|FILE_COMMON);
   if(h!=INVALID_HANDLE)
     {
      uint written=FileWriteString(h,g_report);
      FileClose(h);
      Print("Results written to Common\\Files\\",path," (",written," bytes)");
     }
   else
      Print("Could not write ",path,", error ",GetLastError());
  }
//+------------------------------------------------------------------+
