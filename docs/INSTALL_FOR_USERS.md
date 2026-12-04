# TradeMemory Expert — install in 3 steps

TradeMemory Expert shows the history of your closed positions in a table on
your MetaTrader 5 chart: result, MAE, MFE, profit left on the table, exit
efficiency, R and more. It is **read-only**: it never opens, changes or closes
a trade, and it does not connect to the internet.

You need: MetaTrader 5 (kept up to date) and the file `TradeMemoryExpert.ex5`.

## 1. Put the file in MetaTrader
1. In MetaTrader 5: **File → Open Data Folder**.
2. Open **MQL5 → Experts**.
3. Copy `TradeMemoryExpert.ex5` into that folder. Close the folder window.

## 2. Refresh
In MetaTrader's **Navigator** (Ctrl+N if hidden), right-click **Expert Advisors**
→ **Refresh**. *TradeMemoryExpert* appears in the list.

## 3. Drag it onto any chart
Drag **TradeMemoryExpert** onto a chart → **OK**.
The table appears. The first time, it reads your account history; the top line
counts down ("rebuilding history: N positions left") until it says
"up to date". Then:

- **Click a row** to see that position's details; **< Back** returns.
- **< Prev / Next >** change pages.
- **Hide table / TradeMemory table** (top right) hides or shows it.
- A **blank** cell means the value could not be read — it is never guessed.
- **Left** (profit left on the table) appears 24 hours after a trade closes;
  a `+` after it means "at least this much".

## Optional settings (when dragging it onto the chart → Inputs)
| Setting | What it does |
|---|---|
| History from | Only show positions opened after this date (0 = all) |
| Pip sizes | e.g. `XAUUSD=0.1;EURUSD=0.0001` — use your broker's exact symbol names; needed for pip values |
| Table shows pip | Show MAE/MFE/Left in pip instead of points |
| Table top position | Move the table down if a panel covers it (e.g. 160) |
| Table font size | Bigger or smaller text |

## If something looks wrong
- The table is covered by the one-click trading panel: press **Alt+T**, or set
  *Table top position* to 160.
- "The program was compiled with a newer version": update MetaTrader 5
  (Help → Check for updates).
- The expert does not need "Algo Trading" switched on, and needs no DLL or
  web permissions.
