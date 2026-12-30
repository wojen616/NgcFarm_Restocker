# Changelog

## 1.2.2 — Tooltips (2026-12-30)
- Purchase tips show total cost, bundle overruns and blockers first. Long plans and results use a short preview. Bank tips reflect automatic or manual transfers.

## 1.2.1 (2026-12-27)
- The Restocker window no longer opens at a bank or vendor that has none of the items you are missing
  (sold out counts as not having it).

## 1.2.0 (2026-12-22)
- Restocker works per character: each character has its own list, targets and settings (they were shared
  by the whole account). The window position stays shared.
- The old shared list goes to the characters that have opened the bank with it (if there is none, to the
  first one that logs in); other characters start with an empty list. Known characters keep the settings.

## 1.1.1 (2026-12-21)
- Clearer tooltips: *Buy at vendors* names the *Buy missing* button, *Window at bank and vendors* in one
  sentence, the bank note in the vendor tooltip. No behaviour changes.

## 1.1.0 (2026-12-13)
- The bank no longer holds back buying: Buy buys everything missing from your bags; what the bank
  holds is only shown (*Buy N · in bank: M*, *In bank: M*, vendor tooltip). Setting *Buy only what the
  bank lacks* removed (its saved value is dropped).

## 1.0.0 (2026-12-13)
- First version: NgcFarm module **Restocker** (Modules list, module menu, `/restock`).
- Your own list (empty at first): add by drop, Shift-click, name or ID; Target per item; edit, order, remove.
- Preview: bags, bank (live / last visit / game count), missing, what the open vendor sells and costs, why not.
- Take from bank (off by default; automatically when the bank opens or by button): bank, bank tabs,
  Reagent Bank, Warband bank; one confirmed move at a time; stops when the bank closes.
- Buy at vendors (off by default): only on a click on Buy; bundles, stock, gold and bag space limits;
  never currency items; result checked in the bags.
- Restocker window beside the bank / vendor, Shift-drag, X closes it for that visit.
- Data in NgcFarmDB.modules.restocker (account); Active per character.
