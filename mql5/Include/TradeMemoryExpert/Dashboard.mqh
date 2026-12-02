//+------------------------------------------------------------------+
//| TradeMemory Expert - the on-chart dashboard (E1).                 |
//|                                                                    |
//| A button toggles a table of all rebuilt positions (newest first,  |
//| in pages). Clicking a row opens its details. Unknown values are   |
//| shown blank. Only chart objects are used; nothing here trades.    |
//| Object texts are kept under 63 characters (MT5 label limit).      |
//+------------------------------------------------------------------+
#ifndef TMX_DASHBOARD_MQH
#define TMX_DASHBOARD_MQH

#include <TradeMemoryExpert\Types.mqh>
#include <TradeMemoryExpert\Json.mqh>
#include <TradeMemoryExpert\Rebuild.mqh>
#include <TradeMemoryExpert\Rows.mqh>
#include <TradeMemoryExpert\Export.mqh>

#define TMX_PREFIX     "TMX_"
#define TMX_TOGGLE     "TMX_toggle"
#define TMX_BG         C'11,31,58'
#define TMX_BG_ALT     C'17,42,77'
#define TMX_BG_HEAD    C'22,52,92'
#define TMX_BORDER     C'45,80,125'
#define TMX_ACCENT     C'56,189,248'
#define TMX_TEXT       C'226,232,240'
#define TMX_MUTED      C'148,163,184'
#define TMX_POS        C'74,222,128'
#define TMX_NEG        C'248,113,113'
#define TMX_NCOLS      19
#define TMX_LEFT       C'251,191,36'
#define TMX_BAR        C'30,64,110'

//+------------------------------------------------------------------+
//| Formatting: unknown -> blank                                      |
//+------------------------------------------------------------------+
string TMXFmt(const double v,const int dp)
  {
   if(TMIsNull(v))
      return("");
   return(DoubleToString(v,dp));
  }

string TMXFmtL(const long v)
  {
   if(v==LONG_MIN)
      return("");
   return(IntegerToString(v));
  }

string TMXTime(const long server_msc,const bool seconds)
  {
   if(server_msc==LONG_MIN)
      return("");
   return(TimeToString((datetime)(server_msc/1000),seconds ? TIME_DATE|TIME_SECONDS : TIME_DATE|TIME_MINUTES));
  }

string TMXClock(const long server_msc)
  {
   if(server_msc==LONG_MIN)
      return("");
   return(TimeToString((datetime)(server_msc/1000),TIME_SECONDS));
  }

string TMXPrecisionLabel(const string p)
  {
   if(p=="tick")
      return("ticks");
   if(p=="tick_with_gaps")
      return("ticks (gaps)");
   if(p=="m1_estimated")
      return("M1 estimate");
   if(p=="unavailable")
      return("no price data");
   return(p);
  }

string TMXCut(const string s)
  {
   if(StringLen(s)<=62)
      return(s);
   return(StringSubstr(s,0,61)+"~");
  }

//+------------------------------------------------------------------+
//| Chart-object helpers. Objects are created once and then only      |
//| updated in place (re-creating the table made it blink).           |
//|                                                                    |
//| Speed (founder's report, 2 Dec 2026): the expert keeps its own     |
//| list of the objects it drew and the values it last gave them.     |
//| It never asks the chart whether an object exists (ObjectFind      |
//| waits for the chart, ~800 times per redraw before) and only sends |
//| a property when its value changed.                                |
//+------------------------------------------------------------------+
struct TMXObj
  {
   string            name;
   int               x;
   int               y;
   int               w;
   int               h;
   int               size;
   int               anchor;
   color             c1;
   color             c2;
   string            text;
   bool              used;
  };

TMXObj g_tmx_obj[];
int    g_tmx_cursor=0;

/** Index of a drawn object, or -1. Objects are drawn in the same order on
 *  every pass, so the search starts where the last one ended. */
int TMXFind(const string name)
  {
   int n=ArraySize(g_tmx_obj);
   for(int k=0; k<n; k++)
     {
      int i=(g_tmx_cursor+k)%n;
      if(g_tmx_obj[i].name==name)
        {
         g_tmx_cursor=i+1;
         return(i);
        }
     }
   return(-1);
  }

/** Finds or creates an object; `fresh` = just created (set everything). */
int TMXGet(const string name,const ENUM_OBJECT type,const int zorder,bool &fresh)
  {
   fresh=false;
   int i=TMXFind(name);
   if(i<0)
     {
      if(!ObjectCreate(0,name,type,0,0,0))
         return(-1);
      ObjectSetInteger(0,name,OBJPROP_CORNER,CORNER_LEFT_UPPER);
      ObjectSetInteger(0,name,OBJPROP_BACK,false);
      ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false);
      ObjectSetInteger(0,name,OBJPROP_HIDDEN,true);
      ObjectSetInteger(0,name,OBJPROP_ZORDER,zorder);
      if(type!=OBJ_RECTANGLE_LABEL)
         ObjectSetString(0,name,OBJPROP_FONT,"Arial");
      i=ArraySize(g_tmx_obj);
      ArrayResize(g_tmx_obj,i+1,256);
      g_tmx_obj[i].name=name;
      g_tmx_cursor=i+1;
      fresh=true;
     }
   g_tmx_obj[i].used=true;
   return(i);
  }

void TMXSetXY(const int i,const bool fresh,const int x,const int y)
  {
   if(fresh || g_tmx_obj[i].x!=x)
     {
      ObjectSetInteger(0,g_tmx_obj[i].name,OBJPROP_XDISTANCE,x);
      g_tmx_obj[i].x=x;
     }
   if(fresh || g_tmx_obj[i].y!=y)
     {
      ObjectSetInteger(0,g_tmx_obj[i].name,OBJPROP_YDISTANCE,y);
      g_tmx_obj[i].y=y;
     }
  }

void TMXSetWH(const int i,const bool fresh,const int w,const int h)
  {
   if(fresh || g_tmx_obj[i].w!=w)
     {
      ObjectSetInteger(0,g_tmx_obj[i].name,OBJPROP_XSIZE,w);
      g_tmx_obj[i].w=w;
     }
   if(fresh || g_tmx_obj[i].h!=h)
     {
      ObjectSetInteger(0,g_tmx_obj[i].name,OBJPROP_YSIZE,h);
      g_tmx_obj[i].h=h;
     }
  }

void TMXSetText(const int i,const bool fresh,const string text,const int size)
  {
   if(fresh || g_tmx_obj[i].text!=text)
     {
      ObjectSetString(0,g_tmx_obj[i].name,OBJPROP_TEXT,text);
      g_tmx_obj[i].text=text;
     }
   if(fresh || g_tmx_obj[i].size!=size)
     {
      ObjectSetInteger(0,g_tmx_obj[i].name,OBJPROP_FONTSIZE,size);
      g_tmx_obj[i].size=size;
     }
  }

void TMXRect(const string name,const int x,const int y,const int w,const int h,const color bg,const color border)
  {
   bool fresh=false;
   int i=TMXGet(name,OBJ_RECTANGLE_LABEL,10,fresh);
   if(i<0)
      return;
   if(fresh)
      ObjectSetInteger(0,name,OBJPROP_BORDER_TYPE,BORDER_FLAT);
   TMXSetXY(i,fresh,x,y);
   TMXSetWH(i,fresh,w,h);
   if(fresh || g_tmx_obj[i].c1!=bg)
     {
      ObjectSetInteger(0,name,OBJPROP_BGCOLOR,bg);
      g_tmx_obj[i].c1=bg;
     }
   if(fresh || g_tmx_obj[i].c2!=border)
     {
      ObjectSetInteger(0,name,OBJPROP_COLOR,border);
      g_tmx_obj[i].c2=border;
     }
  }

void TMXLabel(const string name,const int x,const int y,const string text,const color clr,const int size,const bool right_align)
  {
   bool fresh=false;
   int i=TMXGet(name,OBJ_LABEL,11,fresh);
   if(i<0)
      return;
   int anchor=(right_align ? (int)ANCHOR_RIGHT_UPPER : (int)ANCHOR_LEFT_UPPER);
   if(fresh || g_tmx_obj[i].anchor!=anchor)
     {
      ObjectSetInteger(0,name,OBJPROP_ANCHOR,anchor);
      g_tmx_obj[i].anchor=anchor;
     }
   TMXSetXY(i,fresh,x,y);
   // An empty label text makes MT5 show the word "Label": a blank cell is one space.
   TMXSetText(i,fresh,text=="" ? " " : TMXCut(text),size);
   if(fresh || g_tmx_obj[i].c1!=clr)
     {
      ObjectSetInteger(0,name,OBJPROP_COLOR,clr);
      g_tmx_obj[i].c1=clr;
     }
  }

void TMXButton(const string name,const int x,const int y,const int w,const int h,const string text,const color bg,const color fg,const int size)
  {
   bool fresh=false;
   int i=TMXGet(name,OBJ_BUTTON,12,fresh);
   if(i<0)
      return;
   if(fresh)
     {
      ObjectSetInteger(0,name,OBJPROP_BORDER_COLOR,TMX_BORDER);
      ObjectSetInteger(0,name,OBJPROP_STATE,false);
     }
   TMXSetXY(i,fresh,x,y);
   TMXSetWH(i,fresh,w,h);
   TMXSetText(i,fresh,TMXCut(text),size);
   if(fresh || g_tmx_obj[i].c1!=fg)
     {
      ObjectSetInteger(0,name,OBJPROP_COLOR,fg);
      g_tmx_obj[i].c1=fg;
     }
   if(fresh || g_tmx_obj[i].c2!=bg)
     {
      ObjectSetInteger(0,name,OBJPROP_BGCOLOR,bg);
      g_tmx_obj[i].c2=bg;
     }
  }

/** Changes only the text of an object already drawn (status line updates). */
void TMXUpdateText(const string name,const string text)
  {
   int i=TMXFind(name);
   if(i<0)
      return;
   string t=(text=="" ? " " : TMXCut(text));
   if(g_tmx_obj[i].text!=t)
     {
      ObjectSetString(0,name,OBJPROP_TEXT,t);
      g_tmx_obj[i].text=t;
     }
  }

/** Removes drawn objects: those not used in this pass (unused_only), or all
 *  except the ones named in keep1/keep2. */
void TMXRemove(const bool unused_only,const string keep1,const string keep2)
  {
   int n=ArraySize(g_tmx_obj);
   int k=0;
   for(int i=0; i<n; i++)
     {
      string nm=g_tmx_obj[i].name;
      bool drop=(unused_only ? !g_tmx_obj[i].used : (nm!=keep1 && nm!=keep2));
      if(drop)
        {
         ObjectDelete(0,nm);
         continue;
        }
      if(k!=i)
         g_tmx_obj[k]=g_tmx_obj[i];
      k++;
     }
   ArrayResize(g_tmx_obj,k,256);
   g_tmx_cursor=0;
  }

void TMXMarkUnused(void)
  {
   for(int i=0; i<ArraySize(g_tmx_obj); i++)
      g_tmx_obj[i].used=false;
   g_tmx_cursor=0;
  }

//+------------------------------------------------------------------+
//| Text measuring: the real rendered size on this screen (Retina /   |
//| high-DPI screens draw text larger than its point size suggests).  |
//+------------------------------------------------------------------+
int g_tmx_font=0;

/** Selects the measuring font only when the size changes (it was set again
 *  for every one of ~700 cells per redraw). */
bool TMXFont(const int size)
  {
   if(g_tmx_font==size)
      return(true);
   if(!TextSetFont("Arial",-size*10))
     {
      g_tmx_font=0;
      return(false);
     }
   g_tmx_font=size;
   return(true);
  }

int TMXTextWidth(const string text,const int size)
  {
   uint w=0;
   uint h=0;
   if(!TMXFont(size) || !TextGetSize(text=="" ? " " : text,w,h))
      return(StringLen(text)*size);
   return((int)w);
  }

int TMXTextHeight(const int size)
  {
   uint w=0;
   uint h=0;
   if(!TMXFont(size) || !TextGetSize("Ag",w,h))
      return(size*2);
   return((int)h);
  }

//+------------------------------------------------------------------+
//| The dashboard                                                     |
//+------------------------------------------------------------------+
class CTMXDashboard
  {
public:
   bool              visible;
   string            status;
   bool              show_pips;
   int               font_size;
   int               top;

private:
   int               m_col_w[TMX_NCOLS];
   string            m_titles[TMX_NCOLS];
   bool              m_right[TMX_NCOLS];
   int               m_page;
   int               m_detail;       // index into the display order, -1 = table
   int               m_rows_per_page;
   int               m_x0;
   int               m_y0;
   int               m_w;
   int               m_h;
   double            m_scale;
   string            m_sig;
   string            m_view;
   string            m_status;
   bool              m_locked;
   bool              m_saved_scroll;

   /** While the table is open the chart does not scroll under it; the
    *  trader's own setting is restored when the table closes. */
   void              LockChart(const bool lock)
     {
      if(lock && !m_locked)
        {
         m_saved_scroll=(bool)ChartGetInteger(0,CHART_MOUSE_SCROLL);
         ChartSetInteger(0,CHART_MOUSE_SCROLL,false);
         m_locked=true;
        }
      if(!lock && m_locked)
        {
         ChartSetInteger(0,CHART_MOUSE_SCROLL,m_saved_scroll);
         m_locked=false;
        }
     }

   /** Layout distances are given for a standard 96-dpi screen and scaled. */
   int               Px(const int v)
     {
      return((int)MathRound(v*m_scale));
     }

   int               Clamp(const int v,const int lo,const int hi)
     {
      if(v<lo)
         return(lo);
      if(v>hi)
         return(hi);
      return(v);
     }

   void              SetColumns(void)
     {
      // Costs (commission, swap, fee) are on each position's detail page, not
      // in the table (founder decision, 2 Dec 2026).
      string titles[TMX_NCOLS]= {"Position","Symbol","Side","Opened (server)","Held min","Lots","P/L",
                                 "MAE","MAE","MFE","MFE","Left","Left","Exit eff %","R","SL entry","TP entry","SL/TP chg","Data"
                                };
      bool right[TMX_NCOLS]= {false,false,false,false,true,true,true,true,true,true,true,true,true,true,true,true,true,true,false};
      for(int i=0; i<TMX_NCOLS; i++)
        {
         m_titles[i]=titles[i];
         m_col_w[i]=0;
         m_right[i]=right[i];
        }
     }

   string            Cell(TMXRow &row,const int col,color &clr)
     {
      clr=TMX_TEXT;
      if(col==0)
         return(row.id);
      if(col==1)
         return(row.symbol);
      if(col==2)
        {
         clr=(row.direction==TM_BUY ? TMX_POS : TMX_NEG);
         return(row.direction==TM_BUY ? "BUY" : "SELL");
        }
      if(col==3)
         return(TMXTime(row.open_srv,false));
      if(col==4)
         return(TMXFmt(row.duration,1));
      if(col==5)
         return(TMXFmt(row.lots,2));
      if(col==6)
        {
         if(!TMIsNull(row.gross))
            clr=(row.gross>=0.0 ? TMX_POS : TMX_NEG);
         return(TMXFmt(row.gross,row.cd));
        }
      if(col==7)
         return(show_pips ? TMXFmt(row.mae_pips,1) : TMXFmtL(row.mae_pts));
      if(col==8)
         return(TMXFmt(row.mae_money,row.cd));
      if(col==9)
         return(show_pips ? TMXFmt(row.mfe_pips,1) : TMXFmtL(row.mfe_pts));
      if(col==10)
         return(TMXFmt(row.mfe_money,row.cd));
      if(col==11 || col==12)
        {
         // "+" = at least this much: SL not reached within 24 h, or SL and TP in one minute
         string v=(col==11 ? (show_pips ? TMXFmt(row.left_pips,1) : TMXFmtL(row.left_pts)) : TMXFmt(row.left_money,row.cd));
         if(v!="" && (row.left_end=="not_reached" || row.left_end=="ambiguous"))
            v+="+";
         if(row.left_pts!=LONG_MIN && row.left_pts>0)
            clr=TMX_LEFT;
         return(v);
        }
      if(col==13)
         return(TMXFmt(row.eff,1));
      if(col==14)
        {
         if(!TMIsNull(row.r))
            clr=(row.r>=0.0 ? TMX_POS : TMX_NEG);
         return(TMXFmt(row.r,2));
        }
      if(col==15)
         return(TMXFmt(row.sl_entry,row.digits));
      if(col==16)
         return(TMXFmt(row.tp_entry,row.digits));
      if(col==17)
         return(IntegerToString(row.changes));
      clr=(row.precision=="tick" ? TMX_TEXT : TMX_MUTED);
      return(TMXPrecisionLabel(row.precision));
     }

   //--- detail lines: key/value pairs
   string            m_keys[];
   string            m_vals[];
   void              Add(const string k,const string v)
     {
      int n=ArraySize(m_keys);
      ArrayResize(m_keys,n+1);
      ArrayResize(m_vals,n+1);
      m_keys[n]=k;
      m_vals[n]=v;
     }

   string            Join(const string a,const string b)
     {
      if(a=="")
         return(b);
      if(b=="")
         return(a);
      return(a+" | "+b);
     }

   string            Excursion(const long pts,const double money,const double pip,const double minutes,const string price,const string ccy,const int cd)
     {
      if(pts==LONG_MIN)
         return("");
      string s=IntegerToString(pts)+" pts";
      if(!TMIsNull(money))
         s=Join(s,DoubleToString(money,cd)+" "+ccy);
      if(!TMIsNull(pip))
         s=Join(s,DoubleToString(pip,1)+" pip");
      if(!TMIsNull(minutes))
         s=Join(s,"after "+DoubleToString(minutes,1)+" min");
      if(price!="")
         s=Join(s,"at "+price);
      return(s);
     }

   /** "350 pts | 35.00 USD | 35.0 pip (0.10 lots kept open)" */
   string            LeftText(TMXRow &row,CTMJson *left)
     {
      if(row.left_pts==LONG_MIN)
         return(row.left_end=="no_sl" ? "blank: no SL at close" : "blank: no price data");
      string s=(row.left_end=="not_reached" || row.left_end=="ambiguous" ? "at least " : "")+IntegerToString(row.left_pts)+" pts";
      if(!TMIsNull(row.left_money))
         s=Join(s,DoubleToString(row.left_money,row.cd)+" "+row.currency);
      if(!TMIsNull(row.left_pips))
         s=Join(s,DoubleToString(row.left_pips,1)+" pip");
      if(left!=NULL)
         s+="  ("+TMXFmt(TMJDouble(left.Get("lots")),2)+" lots)";
      return(s);
     }

   string            LeftEndText(TMXRow &row,CTMJson *left)
     {
      if(left==NULL)
         return("");
      int dg=row.digits;
      string best=TMXFmt(TMJDouble(left.Get("best_price")),dg);
      string e=row.left_end;
      if(e=="sl")
         return("SL "+TMXFmt(TMJDouble(left.Get("sl_level")),dg)+" hit; best before it "+best);
      if(e=="tp")
         return("TP "+TMXFmt(TMJDouble(left.Get("tp_level")),dg)+" would have closed it");
      if(e=="not_reached")
         return("SL not reached within 24 h; best "+best);
      if(e=="ambiguous")
         return("SL and TP in the same minute; best before "+best);
      if(e=="no_sl")
         return("no SL at close");
      return("no price data after the exit");
     }

   void              BuildDetail(TMXRow &row)
     {
      ArrayResize(m_keys,0);
      ArrayResize(m_vals,0);
      int dg=row.digits;
      Add("Position",row.id);
      Add("Symbol / side / size",row.symbol+"  "+(row.direction==TM_BUY ? "BUY" : "SELL")+"  "+TMXFmt(row.lots,2)+" lots");
      Add("Opened (server time)",TMXTime(row.open_srv,true));
      Add("Closed (server time)",TMXTime(row.close_srv,true));
      Add("Held",TMXFmt(row.duration,1)+" min");
      Add("P/L (before costs)",TMXFmt(row.gross,row.cd)+" "+row.currency);
      Add("Costs (own expenses)","commission "+TMXFmt(row.comm,row.cd)+" | swap "+TMXFmt(row.swp,row.cd)+" | fee "+TMXFmt(row.fee,row.cd)+" "+row.currency);
      Add("Entry / exit price",TMXFmt(row.entry_vwap,dg)+"  ->  "+TMXFmt(row.exit_vwap,dg));
      string result=IntegerToString(row.realized_pts)+" pts";
      if(!TMIsNull(row.realized_pips))
         result=Join(result,DoubleToString(row.realized_pips,1)+" pip");
      Add("Result",result);

      // Everything else comes from the saved record.
      string text="";
      string err="";
      CTMJsonParser parser;
      CTMJson *rec=NULL;
      if(TMReadTextFile(row.file,text))
         rec=parser.Parse(text,err);
      if(rec==NULL)
        {
         Add("Details","could not read the saved record");
         return;
        }
      long off=TMJLong(rec.Get("server_utc_offset_sec"))*1000;
      CTMJson *ex=rec.Get("excursion");
      CTMJson *risk=rec.Get("risk");

      Add("MAE (worst point)",Excursion(row.mae_pts,row.mae_money,row.mae_pips,row.mae_min,TMXFmt(TMJDouble(ex.Get("mae_price")),dg),row.currency,row.cd));
      Add("MFE (best point)",Excursion(row.mfe_pts,row.mfe_money,row.mfe_pips,row.mfe_min,TMXFmt(TMJDouble(ex.Get("mfe_price")),dg),row.currency,row.cd));
      Add("Exit efficiency",TMIsNull(row.eff) ? "" : DoubleToString(row.eff,1)+" % of the MFE kept");
      Add("R multiple",TMXFmt(row.r,2));
      string slsrc=TMJString(risk.Get("sl_at_entry_source"));
      string sl_entry=TMXFmt(row.sl_entry,dg);
      if(slsrc=="live")
         sl_entry+="  (added "+TMXFmt(TMJDouble(risk.Get("sl_set_seconds_after_entry")),1)+" s after entry)";
      Add("SL at entry",TMJBool(risk.Get("no_sl_at_entry")) && slsrc!="live" ? "none" : sl_entry);
      Add("TP at entry",TMIsNull(row.tp_entry) ? "none" : TMXFmt(row.tp_entry,dg));
      Add("SL / TP at close",(TMIsNull(row.sl_final) ? "none" : TMXFmt(row.sl_final,dg))+"  /  "+(TMIsNull(row.tp_final) ? "none" : TMXFmt(row.tp_final,dg)));
      Add("Initial risk",TMXFmtL(TMJLong(risk.Get("initial_risk_points")))=="" ? "" : TMXFmtL(TMJLong(risk.Get("initial_risk_points")))+" pts");

      CTMJson *events=rec.Get("sl_tp_events");
      int ne=(events==NULL ? 0 : events.Size());
      Add("SL/TP changes",IntegerToString(ne)+(row.complete ? "" : "  (only those visible in history)"));
      for(int i=0; i<ne && i<8; i++)
        {
         CTMJson *e=events.At(i);
         string what="";
         double os=TMJDouble(e.Get("old_sl"));
         double ns=TMJDouble(e.Get("new_sl"));
         double ot=TMJDouble(e.Get("old_tp"));
         double nt=TMJDouble(e.Get("new_tp"));
         if(!TMSameLevel(os,ns))
            what=Join(what,"SL "+(TMIsNull(os) ? "none" : TMXFmt(os,dg))+" -> "+(TMIsNull(ns) ? "none" : TMXFmt(ns,dg)));
         if(!TMSameLevel(ot,nt))
            what=Join(what,"TP "+(TMIsNull(ot) ? "none" : TMXFmt(ot,dg))+" -> "+(TMIsNull(nt) ? "none" : TMXFmt(nt,dg)));
         string src=TMJString(e.Get("source"));
         Add("   "+TMXClock(TMJLong(e.Get("time_msc"))+off)+(src=="history" ? " (seen at close)" : ""),what);
        }

      string pd=TMXPrecisionLabel(row.precision);
      long tc=TMJLong(ex.Get("tick_count"));
      long gap=TMJLong(ex.Get("longest_gap_ms"));
      if(row.precision=="tick" || row.precision=="tick_with_gaps")
         pd+="  |  "+IntegerToString(tc)+" ticks  |  longest gap "+(gap==LONG_MIN ? "" : IntegerToString(gap/1000)+" s");
      Add("Price data",pd);

      CTMJson *deals=rec.Get("deals");
      Add("Deals",IntegerToString(deals.Size()));
      for(int i=0; i<deals.Size() && i<8; i++)
        {
         CTMJson *d=deals.At(i);
         CTMJson *attr=d.Get("attribution");
         double vol=(TMJIsNull(attr) ? TMJDouble(d.Get("volume")) : TMJDouble(attr.Get("volume")));
         Add("   "+TMJString(d.Get("entry"))+"  "+TMXClock(TMJLong(d.Get("time_msc"))+off),
             TMXFmt(vol,2)+" @ "+TMXFmt(TMJDouble(d.Get("price")),dg)+"  P/L "+TMXFmt(TMJDouble(d.Get("profit")),row.cd)+"  "+TMJString(d.Get("reason")));
        }

      CTMJson *post=rec.Get("post_exit");
      if(TMJIsNull(post))
        {
         Add("Left on the table","available 24 h after the close");
         Add("After the exit","available 24 h after the close");
        }
      else
        {
         Add("Left on the table",LeftText(row,post.Get("left_on_table")));
         Add("   how it ended",LeftEndText(row,post.Get("left_on_table")));
         CTMJson *w=post.Get("windows");
         for(int i=0; i<w.Size(); i++)
           {
            CTMJson *win=w.At(i);
            string s="best "+TMXFmt(TMJDouble(win.Get("best_price")),dg)+" | worst "+TMXFmt(TMJDouble(win.Get("worst_price")),dg);
            s+=" | TP "+TMJString(win.Get("tp_would_hit"))+" | SL "+TMJString(win.Get("sl_would_hit"));
            Add("After exit "+IntegerToString(TMJInt(win.Get("minutes")))+" min",s);
           }
        }
      if(!row.complete)
         Add("SL/TP moves","not recorded live yet (coming in the next version)");
      delete rec;
     }

   void              RenderDetail(TMXRow &row,const int line_h,const int fs)
     {
      int bw=TMXTextWidth("< Back",fs)+Px(24);
      TMXButton("TMX_back",m_x0+m_w-bw-Px(8),m_y0+Px(4),bw,line_h,"< Back",TMX_BG_HEAD,TMX_TEXT,fs);
      BuildDetail(row);
      int key_w=0;
      for(int i=0; i<ArraySize(m_keys); i++)
        {
         int kw=TMXTextWidth(m_keys[i],fs);
         if(kw>key_w)
            key_w=kw;
        }
      key_w+=Px(16);
      int col_w=(m_w-Px(20))/2;
      int y0=m_y0+line_h+Px(14);
      int rows_fit=(m_h-line_h-Px(20))/line_h;
      if(rows_fit<1)
         rows_fit=1;
      for(int i=0; i<ArraySize(m_keys); i++)
        {
         int col=i/rows_fit;
         if(col>1)
            break;
         int xk=m_x0+Px(10)+col*col_w;
         int y=y0+(i%rows_fit)*line_h;
         TMXLabel("TMX_k"+IntegerToString(i),xk,y,m_keys[i],TMX_MUTED,fs,false);
         TMXLabel("TMX_v"+IntegerToString(i),xk+key_w,y,m_vals[i],TMX_TEXT,fs,false);
        }
     }

public:
                     CTMXDashboard(void)
     {
      SetColumns();
      visible=true;
      status="";
      show_pips=false;
      font_size=9;
      top=90;
      m_page=0;
      m_detail=-1;
      m_rows_per_page=10;
      m_x0=6;
      m_y0=90;
      m_w=800;
      m_h=400;
      m_scale=1.0;
      m_sig="";
      m_view="";
      m_status="";
      m_locked=false;
      m_saved_scroll=true;
     }

   void              Destroy(void)
     {
      LockChart(false);
      ObjectsDeleteAll(0,TMX_PREFIX);
      ArrayResize(g_tmx_obj,0);
      g_tmx_cursor=0;
      m_sig="";
      m_view="";
      ChartRedraw(0);
     }

   void              Draw(TMXRow &rows[],const int &order[])
     {
      int cw=(int)ChartGetInteger(0,CHART_WIDTH_IN_PIXELS);
      int ch=(int)ChartGetInteger(0,CHART_HEIGHT_IN_PIXELS);
      // Screen scale: the larger of the reported DPI and the measured text size.
      double by_dpi=(double)TerminalInfoInteger(TERMINAL_SCREEN_DPI)/96.0;
      double by_text=(double)TMXTextHeight(9)/15.0;
      m_scale=MathMax(1.0,MathMax(by_dpi,by_text));
      int fs=font_size;
      int line_h=TMXTextHeight(fs)+Px(8);

      string toggle=(visible ? "Hide table" : "TradeMemory table");
      int tw=TMXTextWidth("TradeMemory table",fs)+Px(20);
      TMXButton(TMX_TOGGLE,cw-tw-Px(10),Px(30),tw,line_h,toggle,TMX_BG_HEAD,TMX_TEXT,fs);
      if(!visible)
        {
         return;
        }
      m_x0=Px(10);
      m_y0=Px(top);
      m_w=cw-m_x0-Px(10);
      m_h=ch-m_y0-Px(4);
      if(m_w<Px(300) || m_h<5*line_h)
        {
         return;
        }

      int n=ArraySize(order);
      if(m_detail>=0 && m_detail<n)
        {
         TMXRect("TMX_panel",m_x0,m_y0,m_w,m_h,TMX_BG,TMX_BORDER);
         TMXLabel("TMX_title",m_x0+Px(10),m_y0+Px(6),"TradeMemory Expert "+TM_CONNECTOR_VERSION,TMX_ACCENT,fs+1,false);
         RenderDetail(rows[order[m_detail]],line_h,fs);
         return;
        }
      m_detail=-1;
      string ccy=(n>0 ? rows[order[0]].currency : "money");

      // Pick the largest font (down to 7) at which this page's columns fit.
      int first=0;
      int on_page=0;
      int pages=1;
      int total_w=0;
      string cells[];
      color colors[];
      string heads[TMX_NCOLS];
      for(int attempt=0; attempt<6; attempt++)
        {
         line_h=TMXTextHeight(fs)+Px(8);
         m_rows_per_page=(m_h-2*line_h-Px(14)-line_h)/line_h;
         if(m_rows_per_page<1)
            m_rows_per_page=1;
         pages=(n+m_rows_per_page-1)/m_rows_per_page;
         if(pages<1)
            pages=1;
         m_page=Clamp(m_page,0,pages-1);
         first=m_page*m_rows_per_page;
         on_page=(m_rows_per_page<n-first ? m_rows_per_page : n-first);
         if(on_page<0)
            on_page=0;
         ArrayResize(cells,on_page*TMX_NCOLS);
         ArrayResize(colors,on_page*TMX_NCOLS);
         total_w=Px(16);
         for(int c=0; c<TMX_NCOLS; c++)
           {
            string title=m_titles[c];
            if(c==7 || c==9 || c==11)
               title+=(show_pips ? " pip" : " pts");
            if(c==8 || c==10 || c==12)
               title+=" "+ccy;
            heads[c]=title;
            int w=TMXTextWidth(title,fs);
            for(int i=0; i<on_page; i++)
              {
               color clr=TMX_TEXT;
               string txt=Cell(rows[order[first+i]],c,clr);
               cells[i*TMX_NCOLS+c]=txt;
               colors[i*TMX_NCOLS+c]=clr;
               int cwid=TMXTextWidth(txt,fs);
               if(cwid>w)
                  w=cwid;
              }
            m_col_w[c]=w+Px(16);
            total_w+=m_col_w[c];
           }
         if(total_w<=m_w || fs<=7)
            break;
         fs--;
        }

      TMXRect("TMX_panel",m_x0,m_y0,m_w,m_h,TMX_BG,TMX_BORDER);
      string title_txt="TradeMemory Expert "+TM_CONNECTOR_VERSION;
      TMXLabel("TMX_title",m_x0+Px(10),m_y0+Px(6),title_txt,TMX_ACCENT,fs+1,false);
      TMXLabel("TMX_status",m_x0+Px(10)+TMXTextWidth(title_txt,fs+1)+Px(20),m_y0+Px(7),status,TMX_MUTED,fs,false);

      string page_txt="Page "+IntegerToString(m_page+1)+" / "+IntegerToString(pages);
      int bw=TMXTextWidth("Next >",fs)+Px(24);
      int pw=TMXTextWidth(page_txt,fs)+Px(20);
      int bx=m_x0+m_w-Px(8)-bw;
      TMXButton("TMX_next",bx,m_y0+Px(4),bw,line_h,"Next >",TMX_BG_HEAD,TMX_TEXT,fs);
      TMXLabel("TMX_page",bx-pw+Px(10),m_y0+Px(7),page_txt,TMX_MUTED,fs,false);
      TMXButton("TMX_prev",bx-pw-bw,m_y0+Px(4),bw,line_h,"< Prev",TMX_BG_HEAD,TMX_TEXT,fs);

      int head_y=m_y0+line_h+Px(10);
      TMXRect("TMX_head",m_x0+1,head_y,m_w-2,line_h,TMX_BG_HEAD,TMX_BG_HEAD);
      int pad=Px(8);
      int x=m_x0+pad;
      int shown=0;
      for(int c=0; c<TMX_NCOLS; c++)
        {
         if(x+m_col_w[c]>m_x0+m_w)
            break;
         int tx=(m_right[c] ? x+m_col_w[c]-pad : x);
         TMXLabel("TMX_h"+IntegerToString(c),tx,head_y+Px(4),heads[c],TMX_ACCENT,fs,m_right[c]);
         x+=m_col_w[c];
         shown++;
        }

      if(n==0)
        {
         TMXLabel("TMX_empty",m_x0+Px(10),head_y+line_h+Px(8),"No closed positions yet. Rebuilt positions appear here.",TMX_MUTED,fs,false);
         return;
        }
      for(int i=0; i<on_page; i++)
        {
         int y=head_y+line_h*(i+1);
         string rid="TMX_r"+IntegerToString(i);
         color bg=(i%2==0 ? TMX_BG : TMX_BG_ALT);
         TMXRect(rid+"_bg",m_x0+1,y,m_w-2,line_h,bg,bg);
         // win / loss edge (P/L before costs)
         int ri=order[first+i];
         color edge=(TMIsNull(rows[ri].gross) ? TMX_MUTED : (rows[ri].gross>=0.0 ? TMX_POS : TMX_NEG));
         TMXRect(rid+"_edge",m_x0+1,y+Px(2),Px(3),line_h-Px(4),edge,edge);
         x=m_x0+pad;
         for(int c=0; c<shown; c++)
           {
            int tx=(m_right[c] ? x+m_col_w[c]-pad : x);
            if(c==13 && !TMIsNull(rows[ri].eff))
              {
               // exit efficiency bar: share of the best price (MFE) kept
               int bar_w=(int)MathRound((m_col_w[c]-2*pad)*MathMin(MathMax(rows[ri].eff,0.0),100.0)/100.0);
               if(bar_w>0)
                  TMXRect(rid+"_eff",x+m_col_w[c]-pad-bar_w,y+Px(3),bar_w,line_h-Px(6),TMX_BAR,TMX_BAR);
              }
            TMXLabel(rid+"_c"+IntegerToString(c),tx,y+Px(4),cells[i*TMX_NCOLS+c],colors[i*TMX_NCOLS+c],fs,m_right[c]);
            x+=m_col_w[c];
           }
        }
      // Two labels: an MT5 label shows at most 63 characters.
      string hint="Click a row for details. Blank = not available.";
      string hint2=(shown<TMX_NCOLS ? "Some columns are hidden: widen the chart." : "Left + = at least (SL not reached in 24 h).");
      TMXLabel("TMX_hint",m_x0+Px(10),m_y0+m_h-line_h,hint,TMX_MUTED,fs,false);
      TMXLabel("TMX_hint2",m_x0+Px(10)+TMXTextWidth(hint,fs)+Px(16),m_y0+m_h-line_h,hint2,TMX_MUTED,fs,false);
     }

   /** Draws the dashboard. Does nothing when nothing visible has changed
    *  (data version, status, page, view, chart size), so the table never
    *  blinks; otherwise updates objects in place. */
   void              Render(TMXRow &rows[],const int &order[],const long data_version)
     {
      int cw=(int)ChartGetInteger(0,CHART_WIDTH_IN_PIXELS);
      int ch=(int)ChartGetInteger(0,CHART_HEIGHT_IN_PIXELS);
      string sig=IntegerToString(data_version)+"|"+IntegerToString(m_page)+"|"+IntegerToString(m_detail)+"|"+
                 (visible ? "1" : "0")+"|"+IntegerToString(cw)+"x"+IntegerToString(ch)+"|"+IntegerToString(ArraySize(order));
      if(sig==m_sig)
        {
         // Only the status line changed (e.g. "N positions left"): update
         // that one label instead of redrawing the table.
         if(status!=m_status)
           {
            m_status=status;
            TMXUpdateText("TMX_status",status);
            ChartRedraw(0);
           }
         return;
        }
      m_sig=sig;
      m_status=status;
      // Switching between the table and a position's details: remove the
      // old view first, so the two are never on screen together (founder's
      // recording, 2 Dec 2026: rows appeared over the detail text).
      string view=(!visible ? "hidden" : (m_detail>=0 ? "detail" : "table"));
      if(view!=m_view)
        {
         TMXRemove(false,TMX_TOGGLE,"TMX_panel");
         m_view=view;
        }
      LockChart(visible);
      TMXMarkUnused();
      Draw(rows,order);
      // remove only the objects this pass did not draw (e.g. rows of a shorter page)
      TMXRemove(true,"","");
      ChartRedraw(0);
     }

   /** Returns true when the dashboard must be drawn again. */
   bool              OnClick(const string name,const int count)
     {
      if(StringFind(name,TMX_PREFIX)!=0)
         return(false);
      if(name==TMX_TOGGLE)
        {
         visible=!visible;
         return(true);
        }
      if(name=="TMX_prev")
        {
         m_page--;
         return(true);
        }
      if(name=="TMX_next")
        {
         m_page++;
         return(true);
        }
      if(name=="TMX_back")
        {
         m_detail=-1;
         return(true);
        }
      if(m_detail<0 && StringFind(name,"TMX_r")==0)
        {
         int us=StringFind(name,"_",5);
         if(us>5)
           {
            int i=(int)StringToInteger(StringSubstr(name,5,us-5));
            int idx=m_page*m_rows_per_page+i;
            if(idx>=0 && idx<count)
              {
               m_detail=idx;
               return(true);
              }
           }
        }
      return(false);
     }
  };

#endif
//+------------------------------------------------------------------+
