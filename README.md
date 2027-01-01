# SuppleForever

A World of Warcraft: Forever add-on (Interface `16001`) that combines auction
profit rankings, a crafting materials tracker, a talent planner, quest-target
highlights, bag item markers and quick actions in one add-on. Version 1.9.0.

## Install

Unzip `SuppleForever-1.9.0.zip` into your Forever client's `Interface\AddOns`
folder so you get `AddOns\SuppleForever\SuppleForever.toc`, then `/reload` and
tick **SuppleForever** at character select. If you used the old SuppleStonks or
SuppleCrafter add-ons, remove those folders so you do not get duplicate buttons.

## Auction house and crafting tracker

1. Open each profession window once (Tailoring, Leatherworking, Blacksmithing,
   Alchemy, Engineering). SuppleForever records your learned recipes per
   character.
2. Type `/sf` to open the main window. At the Auction House press
   **Scan Auction House** (or `/sf scan`). The scan sends read-only search
   queries and leaves the Auction House open until it finishes.
3. Pick a recipe on the left. The detail pane shows reagents, cost per craft,
   the 5% fee, profit per craft, and the biggest batch your budget covers with
   a buy list. Controls include profession tabs, search, **Profitable only**,
   sort order, budget boxes, **Use all my gold** and **Use reagents I already
   own**.
4. Press **Track plan** to add that recipe and its planned craft count to the
   tracker, or **Send to chat** to post the buy list. **Add to Tracker** in the
   Professions window adds the recipe you are looking at.

The tracker lists each material with `Bag / Bank` owned and **Need** remaining,
plus a green check when covered. Craft progress shows a `2/5` badge or green
**Done**; clicking the badge resets progress. Press **Craft** on a tracked
recipe to open the Professions window directly at that recipe and start
crafting. Remove a recipe with the red `x`, collapse or clear the list, lock,
drag and resize the window. The close button hides it; `/sc` or `/sf list`
shows it again.

## Talent planner

In the in-game Talents menu press **Plan** (beside **Apply**), or type
`/sf plan`, to open the talent planner. It reads your class's live talent
trees: left-click a talent to add its next rank in levelling order, right-click
to remove a rank, and use **Undo** and **Clear** to revise. A plan holds at
most 51 points. The next talent to pick is outlined in gold and is also shown
directly on the Talents menu buttons, so you do not need the planner open while
levelling.

## Quest highlights

Hostile enemies tied to an active quest sparkle on their nameplates. The game
decides which units count, so this simply makes those targets easier to spot.

## Bag item markers

Hover a bag item and press **SPACE** to cycle it through
**unmarked > Junk > Auction > Crafting > unmarked**. Marked items show a silver
strike (Junk), a gold coin (Auction) or an anvil (Crafting).

Items marked **Junk** are sold automatically when you open a merchant, even if
your bags are closed at the time. Favourites, quest items and anything the game
protects are never sold. The bottom-left of the bag window shows what your gold
will be once everything marked Junk is sold (vendor prices, full stacks; an
asterisk means item prices are still loading).

## Quick actions

Three red buttons with yellow text - **Reload UI**, **Sit** and **Sleep** - can
each be dragged anywhere on the screen and remember their own position.

## Commands

| Command | Action |
| --- | --- |
| `/sf` | Open or close the main window |
| `/sf scan` | Start an auction house scan |
| `/sf plan` | Open the talent planner |
| `/sf list`, `/sc` | Toggle the crafting tracker |
| `/mark key SPACE` | Change the bag-marking key |
| `/mark autosell on\|off` | Turn junk auto-selling on or off |
| `/sf help` | List commands |

`/ss` and `/supplestonks` remain aliases for the old `/ss` commands.

## Settings

Game Settings > AddOns > SuppleForever has one checkbox per feature, grouped as
Auction + Crafting tracker, Highlights, Talent Tree, Bag Positioning and Quick
Actions. Unticking a feature hides its buttons and windows and blocks its
commands until you tick it again.

## How the numbers work

- Sale price per craft: lowest auction price for the output, times its yield.
- Reagent cost per craft: each reagent at its lowest per-unit auction price.
  With **Use reagents I already own**, bag and bank items are consumed first at
  no cost and the rest is priced from the auction house.
- Listing fee: 5% of the sale price, rounded to copper, paid on every craft.
- Affordable crafts: the largest batch whose reagent cost plus fees fits your
  budget. Profit assumes every item sells at the scanned price; an unsold
  listing loses its upfront fee.
- Tracker counts: bags plus the combined bank for your character. Starting
  output count is the baseline, so items you already owned do not count as
  crafts.

## Storage

Prices are account-wide in `SuppleStonksDB` along with window settings; learned
recipes and plans are per character in the same table, the tracker is per
character in `SuppleCrafterDB`, talent plans in `SuppleTalentDB`, bag marks in
`SuppleBagsDB` and quick-action positions in `SuppleQuickActionsDB`.
Unofficial personal fan project; see `LICENSE` and `CHANGELOG.md`.