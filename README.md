# SuppleForever

A World of Warcraft: Forever add-on (Interface `16001`) that combines SuppleStonks
and SuppleCrafter into one window and one tracker. Version 1.7.9.

Price your learned recipes at the auction house, see the profit after the 5%
listing fee and the biggest batch your gold covers, and send a buy list to chat.
When you pick a recipe to make, press **Track plan** and its target craft count
goes straight into the SuppleForever tracking list: one place that shows the
materials you still need, what you own in bags and bank, and how many crafts
you have finished.

## Install

Unzip `SuppleForever-1.7.9.zip` into your Forever client's `Interface\AddOns`
folder so you get `AddOns\SuppleForever\SuppleForever.toc`, then `/reload` and
tick **SuppleForever** at character select.

Remove the old `SuppleCrafter` and `SuppleStonks` add-on folders so you do not
get duplicate buttons and windows. Your saved data carries over untouched:
auction prices, learned recipes and plans live in `SuppleStonksDB`; tracked
recipes, quantities, craft progress and window layout live in the per-character
`SuppleCrafterDB`.

## Use

1. Open each profession window once (Tailoring, Leatherworking, Blacksmithing,
   Alchemy, Engineering). SuppleForever records your learned recipes per
   character.
2. Type `/sf` to open the main window. Open the Auction House and press
   **Scan Auction House** (or `/sf scan`). The scan sends read-only search
   queries and leaves the Auction House open until it finishes.
3. Pick a recipe on the left. The detail pane shows reagents, cost per craft,
   the 5% fee, profit per craft, and the biggest batch your budget covers with
   a buy list. Controls include profession tabs, search, **Profitable only**,
   sort order, gold/silver/copper budget, **Use all my gold** and **Use reagents
   I already own**.
4. Press **Track plan** to add that recipe and its planned craft count to the
   SuppleForever tracker. Press **Send to chat** to post the buy list.
5. You can also add any recipe straight from the Professions window: the
   **Add to Tracker** button sits beside **Track Recipe**.
6. In the in-game Talents menu, press **Plan** (book icon, beside **Apply**)
   or type `/sf plan` to open the talent planner. It reads your class's live
   talent trees: left-click a talent to add its next rank in levelling order,
   right-click to remove the last planned rank of that talent, and use **Undo**
   or **Clear** to revise the plan. A plan holds at most 51 points. The next
   talent to pick is outlined in gold with a **Next** label and highlighted in
   the **Plan Order** list; the same gold **Next** marker is shown directly on
   the native Talents menu buttons so you do not need to open the planner while
   levelling. Ranks you already learned in game are dimmed so the highlight
   advances as you level. Trees, icons, names, ranks, rows, columns,
   tier requirements and prerequisites all come from the live client data, and
   plans are saved per class and tree in `SuppleTalentDB`.
7. Hostile enemies tied to an active quest sparkle on their nameplates,
   including kill targets and mobs the client links to a quest item. The
   sparkle uses Blizzard's native texture and does not change soft-targeting,
   interact-key or self-cast settings. The client does not expose loot tables,
   so drop sources are recognised only when the game itself marks the unit as
   quest-related or shows a quest objective on its tooltip.
8. Three small tag buttons sit on the backpack title bar: silver strike
   (**Junk**), gold coin (**Auction**) and anvil (**Crafting**). Click one,
   then click a bag item to tag it directly with no keybind. You can also
   **hover a bag item and press SPACE** (change with `/mark key CTRL-G`, etc.) to
   cycle **unmarked > Junk > Auction > Crafting > unmarked**. Junk is auto-sold
   when you open a merchant; favourites and protected items are never sold. Use
   `/mark autosell on|off`, `/mark settings` or `/mark debug` (prints what bag
   frames and items the add-on sees).
9. Three independent red buttons with yellow text  -  **Reload UI** (`/reload`),
   **Sit** (`/sit`) and **Sleep** (`/sleep`)  -  can each be dragged anywhere and
   remember their own position per character. Bag windows can also be dragged
   by their title bar with **Lock** and **Reset** controls on the main bag.

The tracker lists each material with `Bag / Bank` owned and **Need** remaining,
plus the number still missing in red or a green check when covered. Craft
progress uses the same bag-and-bank check on the output item: a `2/5` badge or
green **Done** shows how many crafts you have completed, material totals shrink
to the crafts left, and clicking the badge resets progress. Press **Craft** on a
recipe to open the Professions window directly to that recipe and start
crafting. Remove a recipe with the red `x` on the left of its icon, collapse or
clear the list, lock, drag and resize the window. The close button hides it; `/sc` or `/sf list` shows it again.

Slash commands: `/sf` opens or closes the main window, `/sf status` prints a
diagnostic of the loaded modules and bag frames, `/sf scan` starts an
auction scan, `/sf plan` opens the talent planner, `/sf list` and `/sc` toggle
the tracker, `/sf help` lists commands. To turn features off individually, use
**Esc > Options > AddOns > SuppleForever**: Auction + Crafting tracker (Auction
scanner, Crafting tracker), Highlights (Quest enemy sparkles), Talent Tree
(Talent planner), Bag markers (Bag item markers), Bag Positioning (Remember bag
positions), Quick Actions (Quick action buttons).
`/ss` and `/supplestonks` remain aliases for the old `/ss` commands.

## How the numbers work

- Sale price per craft: lowest auction price for the output, times its yield.
- Reagent cost per craft: each reagent at its lowest per-unit auction price.
  With **Use reagents I already own**, bag and bank items are consumed first at
  no cost and the rest is priced from the auction house. There is no vendor
  price guess: the game exposes the vendor sell price, not the purchase price.
- Listing fee: 5% of the sale price, rounded to copper, paid on every craft.
- Affordable crafts: the largest batch whose reagent cost plus fees fits your
  budget. Profit assumes every item sells at the scanned price; an unsold
  listing loses its upfront fee.
- Tracker counts: bags plus the combined bank for your character; the account
  bank and "uses" are excluded. Starting output count is the baseline, so items
  you already owned do not count as crafts. Receiving the output from a quest,
  trade or auction house counts the same as crafting it, and recipes with no
  output item cannot measure progress this way.

## Scope and storage

No automatic crafting, bidding, posting or cancelling. Prices are account-wide
in `SuppleStonksDB` along with window settings; learned recipes and plans are
per character in the same table, the tracker is per character in
`SuppleCrafterDB`, and talent plans are account-wide in `SuppleTalentDB`. Gold
and inventory counts are read live when the window refreshes. Unofficial
personal fan project; see `LICENSE` and `CHANGELOG.md`.

## Development

Pure logic lives in `Stonks_Engine.lua`, `Crafter_Core.lua`,
`Talents_Core.lua`, `QuestSparkles_Core.lua` and `BagMarkers_Core.lua`, with no
WoW API calls. `Bridge.lua` connects the SuppleStonks detail pane to the
SuppleCrafter tracker and adds `/sf plan`, while `Talents_UI.lua` reads live
`C_Traits` data and draws the planner, `QuestSparkles_UI.lua` draws nameplate
sparkles for quest enemies, `BagMarkers_UI.lua` handles bag markers,
`BagPositioning.lua` remembers bag positions, and `QuickActions.lua` draws the
three movable utility buttons. Offline tests need Lua
5.1 (on `PATH` or in `%LUA51_DIR%`):

```powershell
powershell -File tools\check.ps1
powershell -File tools\build-zip.ps1
```

`tools\check.ps1` runs syntax checks, all test suites, an ASCII source check and
version consistency. `tools\build-zip.ps1` builds `dist\SuppleForever-<version>.zip`
with a top-level `SuppleForever` folder and writes its SHA-256.

### Versioning

Bump `SuppleForever.toc`, `README.md`, `Stonks_Core.lua` (`ns.VERSION`) and
`CHANGELOG.md` together, commit, then build a matching zip for every iteration:

- Minor tweak or improvement: `0.0.(N+1)` (patch bump, e.g. `1.7.9` -> `1.7.10`).
- New feature: `0.(N+1).0` (minor bump, patch reset, e.g. `1.7.9` -> `1.8.0`).
- Full redo or overhaul: `(N+1).0.0` (major bump, minor and patch reset,
  e.g. `1.7.9` -> `2.0.0`).

### New features and settings

Before implementing a new feature, ask whether it should get its own settings
group/toggle or be bundled into an existing one. Current settings groups under
**Game Settings > AddOns > SuppleForever**: Auction + Crafting tracker,
Highlights, Talent Tree, Bag markers, Bag Positioning, Quick Actions.
