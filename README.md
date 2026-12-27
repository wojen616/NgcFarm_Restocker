# NgcFarm Restocker

An [NgcFarm](../NgcFarm) module (NgcFarm window → **Modules → Restocker**, or the module menu: the
NgcFarm icon in the session window header) that keeps **your own list** of supplies (Flash Powder,
Blinding Powder, reagents, water...) at a target count: it takes the missing pieces from the bank and
buys them at vendors when you click **Buy**.

The list is **empty** at first: nothing is added for you.

## Use

- **Add an item**: drop it (from your bags or the bank) on the `+` slot or on the list, Shift-click its
  link while the box has the focus, or type its **name** or **ID**, set **Target**, click **Add**
  (or Enter). A name works for items in your bags, in the open bank, at the open vendor, or known to the
  game. Adding a listed item selects it.
- **Edit**: change **Target** in the list (Enter or click away saves; Esc undoes), move with ▲/▼
  (earlier = taken and bought first), **x** removes the entry (your items stay where they are).
  Target 0 keeps the item on the list without restocking it.
- **Preview** per item: **Bags** (all carried bags), **Bank** (white = the open bank now; gray = what it
  held at your last visit, or what the game counts while it is closed; `?` = unknown), **Missing**,
  **Vendor** (at an open vendor: pieces Buy buys · cost, or *not sold*, *currency*; what the bank holds never
  lowers what Buy buys, it is only shown as *in bank: N*), **Status**
  (*Stocked*, *Take N from bank*, *Buy N*, *Not in your bank*, *Not sold by this vendor*, *Not enough
  gold*, *Not enough bag space*, *Vendor stock too low*, *Costs currency or items: buy it by hand*...).

## Settings

| Setting | Default | What it does |
|---|---|---|
| Take from bank | off | While the bank is open, missing pieces move from the bank into your bags. |
| Automatically when the bank opens | on | Opening the bank takes them; off = only the **Take from bank** button. |
| Buy at vendors | off | At a vendor, **Buy** buys the missing pieces. Only when you click. |
| Window at bank and vendors | on | The Restocker window opens beside the bank / vendor when it has something you are missing. |
| Report in chat | on | One line after each Take from bank / Buy. |
| Active on this character | on | Off: no automatic bank moves and no window on this character. |

**Each character has its own list and settings**, kept with its last bank visit in NgcFarm's SavedVariables
(`NgcFarmDB.modules.restocker.chars`: `"First-Surname"` on WoW Forever, `"Name-Realm"` elsewhere). A new
character starts with an empty list and the defaults above. Only the window position is shared.
The shared list of 1.1.1 and earlier goes to the characters that have opened the bank with it (or, if
there is none, to the first one that logs in); the other characters start with an empty list.

## Bank

Only while the bank is open (it stops when the bank closes). Bank, bank bags or bank tabs, Reagent Bank
and Warband bank, whichever the client has. One move at a time (pick up, or split off just the pieces
needed; onto a partial stack of the item or into a free slot), waiting for the game to show it before
the next. The Reagent Bag takes only crafting reagents, profession bags only their kind. Partial
results are reported (*Bank has only part of it*, *Not in your bank*, *Not enough bag space*).

## Vendor

Nothing is bought without your click on **Buy** (page or window); the button shows the pieces and the
cost first, its tooltip lists them. Buys up to the target in whole bundles of what the vendor sells
(a bundle may go a few pieces over), limited by the vendor's stock, your gold and free bag space.
Items that cost currency or other items are never bought. The result is checked in your bags
(*The vendor did not sell all of it*).

## Chat

`/restock` (or `/ngcrs`) opens the page; `/restock bank`, `/restock buy`,
`/restock add <name|ID|link> [target]`, `/restock list`.

## Development

- `python3 -m unittest tools/test_restocker.py` (mocked WoW API, Lua 5.1 via `lupa`),
  `python3 -m unittest tools/test_with_ngcfarm.py` (inside the real NgcFarm window; `../NgcFarm`).
- `python3 tools/make_icon.py <NgcFarm>/curseforge/logo.png [preview.png]` makes `Media/*.tga`.
- `python3 tools/build_release.py` makes `release/NgcFarm_Restocker-<version>.zip`.
