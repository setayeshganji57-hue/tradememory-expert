//+------------------------------------------------------------------+
//| TradeMemory Expert - minimal JSON reader and writer helpers.   |
//| Written for this project (brief: no third-party code, no DLLs).   |
//+------------------------------------------------------------------+
#ifndef TM_JSON_MQH
#define TM_JSON_MQH

#include <TradeMemoryExpert\Types.mqh>

#define TMJ_NULL    0
#define TMJ_BOOL    1
#define TMJ_NUMBER  2
#define TMJ_STRING  3
#define TMJ_ARRAY   4
#define TMJ_OBJECT  5

//+------------------------------------------------------------------+
//| A parsed JSON value. Owns its children.                           |
//+------------------------------------------------------------------+
class CTMJson
  {
public:
   int               kind;
   bool              b;
   double            num;
   string            str;
   string            keys[];
   CTMJson          *items[];

                     CTMJson(void)
     {
      kind=TMJ_NULL;
      b=false;
      num=0.0;
      str="";
     }
                    ~CTMJson(void)
     {
      int n=ArraySize(items);
      for(int i=0; i<n; i++)
         if(CheckPointer(items[i])==POINTER_DYNAMIC)
            delete items[i];
     }
   int               Size(void)
     {
      return(ArraySize(items));
     }
   CTMJson          *At(const int i)
     {
      if(i<0 || i>=ArraySize(items))
         return(NULL);
      return(items[i]);
     }
   CTMJson          *Get(const string key)
     {
      int n=ArraySize(keys);
      for(int i=0; i<n; i++)
         if(keys[i]==key)
            return(items[i]);
      return(NULL);
     }
   string            KeyAt(const int i)
     {
      if(i<0 || i>=ArraySize(keys))
         return("");
      return(keys[i]);
     }
   void              Add(const string key,CTMJson *child)
     {
      int n=ArraySize(items);
      ArrayResize(items,n+1);
      ArrayResize(keys,n+1);
      items[n]=child;
      keys[n]=key;
     }
  };

//+------------------------------------------------------------------+
//| Recursive-descent parser.                                         |
//+------------------------------------------------------------------+
class CTMJsonParser
  {
private:
   string            m_s;
   int               m_pos;
   int               m_len;
   string            m_err;

   ushort            Peek(void)
     {
      if(m_pos<m_len)
         return(StringGetCharacter(m_s,m_pos));
      return(0);
     }
   void              SkipWs(void)
     {
      while(m_pos<m_len)
        {
         ushort c=StringGetCharacter(m_s,m_pos);
         if(c==' ' || c=='\t' || c=='\n' || c=='\r')
            m_pos++;
         else
            break;
        }
     }
   bool              Fail(const string why)
     {
      if(m_err=="")
         m_err=why+" at position "+IntegerToString(m_pos);
      return(false);
     }
   bool              Literal(const string word)
     {
      int n=StringLen(word);
      if(m_pos+n>m_len || StringSubstr(m_s,m_pos,n)!=word)
         return(Fail("expected '"+word+"'"));
      m_pos+=n;
      return(true);
     }
   bool              ParseString(string &out)
     {
      out="";
      if(Peek()!='"')
         return(Fail("expected '\"'"));
      m_pos++;
      int runStart=m_pos;
      while(m_pos<m_len)
        {
         ushort c=StringGetCharacter(m_s,m_pos);
         if(c=='"')
           {
            out+=StringSubstr(m_s,runStart,m_pos-runStart);
            m_pos++;
            return(true);
           }
         if(c=='\\')
           {
            out+=StringSubstr(m_s,runStart,m_pos-runStart);
            m_pos++;
            if(m_pos>=m_len)
               return(Fail("unterminated escape"));
            ushort e=StringGetCharacter(m_s,m_pos);
            if(e=='"')
               out+="\"";
            else
               if(e=='\\')
                  out+="\\";
               else
                  if(e=='/')
                     out+="/";
                  else
                     if(e=='b')
                        out+=ShortToString((ushort)8);
                     else
                        if(e=='f')
                           out+=ShortToString((ushort)12);
                        else
                           if(e=='n')
                              out+="\n";
                           else
                              if(e=='r')
                                 out+="\r";
                              else
                                 if(e=='t')
                                    out+="\t";
                                 else
                                    if(e=='u')
                                      {
                                       if(m_pos+4>=m_len)
                                          return(Fail("short \\u escape"));
                                       int code=0;
                                       for(int h=1; h<=4; h++)
                                         {
                                          ushort x=StringGetCharacter(m_s,m_pos+h);
                                          int v=-1;
                                          if(x>='0' && x<='9')
                                             v=x-'0';
                                          if(x>='a' && x<='f')
                                             v=x-'a'+10;
                                          if(x>='A' && x<='F')
                                             v=x-'A'+10;
                                          if(v<0)
                                             return(Fail("bad \\u escape"));
                                          code=code*16+v;
                                         }
                                       out+=ShortToString((ushort)code);
                                       m_pos+=4;
                                      }
                                    else
                                       return(Fail("bad escape"));
            m_pos++;
            runStart=m_pos;
            continue;
           }
         m_pos++;
        }
      return(Fail("unterminated string"));
     }
   CTMJson          *ParseValue(void)
     {
      SkipWs();
      ushort c=Peek();
      CTMJson *node=new CTMJson();
      bool ok=true;
      if(c=='{')
        {
         node.kind=TMJ_OBJECT;
         m_pos++;
         SkipWs();
         if(Peek()=='}')
            m_pos++;
         else
           {
            while(ok)
              {
               SkipWs();
               string key="";
               if(!ParseString(key))
                 {
                  ok=false;
                  break;
                 }
               SkipWs();
               if(Peek()!=':')
                 {
                  ok=Fail("expected ':'");
                  break;
                 }
               m_pos++;
               CTMJson *child=ParseValue();
               if(child==NULL)
                 {
                  ok=false;
                  break;
                 }
               node.Add(key,child);
               SkipWs();
               ushort d=Peek();
               if(d==',')
                 {
                  m_pos++;
                  continue;
                 }
               if(d=='}')
                 {
                  m_pos++;
                  break;
                 }
               ok=Fail("expected ',' or '}'");
              }
           }
        }
      else
         if(c=='[')
           {
            node.kind=TMJ_ARRAY;
            m_pos++;
            SkipWs();
            if(Peek()==']')
               m_pos++;
            else
              {
               while(ok)
                 {
                  CTMJson *child=ParseValue();
                  if(child==NULL)
                    {
                     ok=false;
                     break;
                    }
                  node.Add("",child);
                  SkipWs();
                  ushort d=Peek();
                  if(d==',')
                    {
                     m_pos++;
                     continue;
                    }
                  if(d==']')
                    {
                     m_pos++;
                     break;
                    }
                  ok=Fail("expected ',' or ']'");
                 }
              }
           }
         else
            if(c=='"')
              {
               node.kind=TMJ_STRING;
               ok=ParseString(node.str);
              }
            else
               if(c=='t')
                 {
                  node.kind=TMJ_BOOL;
                  node.b=true;
                  ok=Literal("true");
                 }
               else
                  if(c=='f')
                    {
                     node.kind=TMJ_BOOL;
                     node.b=false;
                     ok=Literal("false");
                    }
                  else
                     if(c=='n')
                       {
                        node.kind=TMJ_NULL;
                        ok=Literal("null");
                       }
                     else
                       {
                        int start=m_pos;
                        while(m_pos<m_len)
                          {
                           ushort d=StringGetCharacter(m_s,m_pos);
                           if((d>='0' && d<='9') || d=='-' || d=='+' || d=='.' || d=='e' || d=='E')
                              m_pos++;
                           else
                              break;
                          }
                        if(m_pos==start)
                           ok=Fail("unexpected character");
                        else
                          {
                           node.kind=TMJ_NUMBER;
                           node.num=StringToDouble(StringSubstr(m_s,start,m_pos-start));
                          }
                       }
      if(!ok)
        {
         delete node;
         return(NULL);
        }
      return(node);
     }

public:
   CTMJson          *Parse(const string text,string &err)
     {
      m_s=text;
      m_pos=0;
      m_len=StringLen(text);
      m_err="";
      CTMJson *root=ParseValue();
      if(root!=NULL)
        {
         SkipWs();
         if(m_pos!=m_len)
           {
            Fail("trailing characters");
            delete root;
            root=NULL;
           }
        }
      err=m_err;
      return(root);
     }
  };

//+------------------------------------------------------------------+
//| Typed accessors (NULL / JSON null -> sentinels, never 0).         |
//+------------------------------------------------------------------+
bool TMJIsNull(CTMJson *n)
  {
   return(n==NULL || n.kind==TMJ_NULL);
  }

double TMJDouble(CTMJson *n)
  {
   if(TMJIsNull(n))
      return(TM_NULL_DBL);
   return(n.num);
  }

long TMJLong(CTMJson *n)
  {
   if(TMJIsNull(n))
      return(LONG_MIN);
   return((long)MathRound(n.num));
  }

int TMJInt(CTMJson *n)
  {
   if(TMJIsNull(n))
      return(0);
   return((int)MathRound(n.num));
  }

string TMJString(CTMJson *n)
  {
   if(n==NULL || n.kind!=TMJ_STRING)
      return("");
   return(n.str);
  }

bool TMJBool(CTMJson *n)
  {
   if(n==NULL || n.kind!=TMJ_BOOL)
      return(false);
   return(n.b);
  }

//+------------------------------------------------------------------+
//| Writer helpers.                                                   |
//+------------------------------------------------------------------+
string TMJQuote(const string s)
  {
   string out="\"";
   int n=StringLen(s);
   for(int i=0; i<n; i++)
     {
      ushort c=StringGetCharacter(s,i);
      if(c=='"')
         out+="\\\"";
      else
         if(c=='\\')
            out+="\\\\";
         else
            if(c=='\n')
               out+="\\n";
            else
               if(c=='\r')
                  out+="\\r";
               else
                  if(c=='\t')
                     out+="\\t";
                  else
                     if(c<32)
                        out+=StringFormat("\\u%04x",(int)c);
                     else
                        out+=ShortToString(c);
     }
   return(out+"\"");
  }

/** Round half away from zero (mirror of roundHalfAway in rebuild.ts). */
double TMRoundHalfAway(const double x,const int places)
  {
   double f=MathPow(10.0,places);
   double r=MathRound(MathAbs(x)*f)/f;
   return(x<0.0 ? -r : r);
  }

/** A number at a fixed precision, or null for the sentinel. */
string TMJNum(const double v,const int places)
  {
   if(TMIsNull(v))
      return("null");
   return(DoubleToString(TMRoundHalfAway(v,places),places));
  }

string TMJInt64(const long v)
  {
   if(v==LONG_MIN)
      return("null");
   return(IntegerToString(v));
  }

string TMJBoolStr(const bool v)
  {
   return(v ? "true" : "false");
  }

#endif
//+------------------------------------------------------------------+
