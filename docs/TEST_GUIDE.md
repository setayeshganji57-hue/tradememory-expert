# E1 test guide — on your Mac (about 20 minutes)

You need: MT5 for macOS and your **demo** account (20328005, WMMarkets-Demo).
The expert is read-only: it never opens, changes or closes a trade.

## 1. Install (clean)
1. In MT5: **File → Open Data Folder → MQL5**.
2. Unzip `TradeMemoryExpert-E1.zip`. Copy:
   - `MQL5/Include/TradeMemoryExpert` (whole folder, 12 files) → **MQL5/Include**
   - `MQL5/Experts/TradeMemoryExpert.mq5` → **MQL5/Experts**
   - `MQL5/Scripts/TradeMemoryExpertTests.mq5` → **MQL5/Scripts**

   *(The old connector files — `Include/TradeMemory`, `TradeMemoryConnector…` —
   can stay or be deleted; they are not used.)*

## 2. Compile both files
In MetaEditor (F4): open each `.mq5`, press **F7**. **Expected:** `0 errors, 0 warnings`
for both. Screenshot each.

## 3. Run the tests inside MT5
Drag **TradeMemoryExpertTests** onto any chart → **Experts** tab.
**Expected:** `F01 PASS` … `F23 PASS`, then `F01-rows PASS` … `F23-rows PASS`,
`F13-simple PASS`, `F14-chunks PASS`, and **`TOTAL: 48/48 PASS`**. Screenshot it.

## 4. Attach the expert to your demo account
1. Make sure the demo account is logged in.
2. Drag **TradeMemoryExpert** onto a chart → **Inputs**:
   - *History from*: leave **0** (all history) — or pick a date to limit it
   - *Pip sizes*: optional, e.g. `XAUUSD@=0.1` (use your broker's exact symbol name)
   - leave the rest → **OK**.
3. **Expected:**
   - a dark table appears; the top line says
     `rebuilding history: N positions left`, counting down, then `up to date: N positions`;
   - each closed position becomes one row (newest first): ticket, symbol, BUY/SELL,
     opened, minutes held, lots, P/L (before costs), MAE, MFE, **Left** (profit left on
     the table, points/pip and money), exit efficiency (with a small bar), R, SL/TP at entry,
     SL/TP changes, and the price-data label; a green/red edge marks a win/loss;
   - **Left** fills in 24 hours after a close; `+` after it means "at least" (the SL
     was not reached within 24 h); blank when there was no SL at close;
   - after updating from an older version, all positions are calculated again once
     (the top line counts down); older saved files are kept, not deleted;
   - **blank cells** where a value is not available;
   - the **Hide table / TradeMemory table** button (top right) hides/shows it;
   - **< Prev / Next >** change pages;
   - **clicking a row** opens its details; **< Back** returns.
4. If the one-click trading panel covers the table's top line, press **Alt+T**
   (hides that panel) or set the input *Table top position* to 160.

## 5. Send me
- the two compile screenshots and the test result screenshot;
- a screenshot of the table, and one of a row's details;
- the zipped `records` folder: Finder → **⌘⇧G** →
  `~/Library/Application Support/net.metaquotes.wine.metatrader5/drive_c/users`
  → (your user) → **AppData → Roaming → MetaQuotes → Terminal → Common → Files →
  TradeMemoryExpert → 20328005_WMMarkets-Demo → records**.
  I run `npm run audit` on it: every record must be valid.
