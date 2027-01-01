# Changelog

## 1.9.1
- Fixed empty bag slots inheriting marks: a button whose own slot is empty no
  longer falls back to another bag, so marking one item can no longer light up
  the same column in rows whose slots are empty.

## 1.9.0
- Added a projected balance on the bag window's money row (bottom-left): your
  gold after selling everything marked Junk, at vendor prices for full stacks.
  An asterisk means some item prices are still loading.

## 1.8.4
- Fixed column linking: marking one bag item also marked every item above and
  below it. Two causes on the combined bag frame: the mark-key candidate list
  checked `GetBagID()` (which falls back to the parent frame's ID, identical
  for every button) before the per-button `bagid` attribute, and its dedupe
  table clobbered the candidate list for small bag numbers. The `bagid`
  attribute is now checked first and the dedupe set is separate.
- Rewrote the README to cover what each feature does and how to use it;
  internal diagnostics moved out of the public docs.

## 1.8.3
- Fixed auto-sell stalling: the merchant context table was dropped when
  `SellNext` was restructured to wait for the merchant frame, so every sale
  check evaluated as "autosell off". The context is rebuilt each tick again,
  and `MERCHANT_SHOW` before the frame is shown no longer tears the sale down.

## 1.8.2
- Fixed junk auto-sell: it enumerated open bag buttons, so nothing was sold
  when the bags were closed at a merchant. Auto-sell now iterates bag slots
  directly through `C_Container` (JunkMarker-style), independent of the bag UI.
- Removed the title-bar tag buttons and their direct click-to-tag mode (they
  never appeared reliably and SPACE marking works).

## 1.8.1
- Fixed tagging that still silently failed: Forever can withhold item GUIDs
  from addons (`C_Item.GetItemGUID` returned nil for a valid bag slot in your
  debug output), and marks were keyed by GUID. Marks now fall back to a
  per-character `bag:slot` key when the GUID is unavailable. Note: a mark does
  not follow an item if you move it to another slot while the GUID is withheld.

## 1.8.0
- Fixed item identity on the combined bag frame: Blizzard's
  `ContainerFrameItemButtonMixin:SetBagID` only writes a secure `bagid`
  attribute (never `self.bagID`), and the combined frame has no bag ID of its
  own, so `GetBagID()` returned nil and every slot resolved to nothing. Item
  identity now tries GetBagID, the `bagid` attribute, the `bagID` field and the
  parent frame, keeping the first candidate whose slot holds an item.
- `/mark debug` now enumerates each frame's own buttons and prints the first
  three resolved slots with raw GetBagID/GetID/attribute values.

## 1.7.9
- Renamed the bag-marker slash command to `/mark` (with `/marks` alias);
  `/jm` belonged to the JunkMarker add-on this feature was inspired by.

## 1.7.8
- Fixed marking not responding: saved settings from older builds could hold a
  bare `ALT`/`CTRL` modifier as the hover key, which `SetOverrideBindingClick`
  rejects (silently). Bare modifier keys now reset to `SPACE` on load and
  `/jm key` refuses them.

## 1.7.7
- Added `/sf status`: prints the loaded version, whether each feature module
  initialised, whether the `/jm` handler and cycle button exist, and what the
  live bag frames expose (shown state, EnumerateItems, tag holders).

## 1.7.6
- Bag marking now follows JunkMarker's lifecycle exactly: secure binding,
  cycle button and 0.15s ticker are created at PLAYER_LOGIN, not during file
  load, where early secure setup could be blocked silently.
- Failed feature initialisation is printed in chat, and PLAYER_LOGIN prints
  the running version so a stale installed build cannot hide itself.

## 1.7.5
- Restored JunkMarker's `IsShown()` guard around `EnumerateItems()` and
  protected the enumeration with `pcall`: hidden bag frames with uninitialised
  `Items` previously made `ipairs(nil)` error and killed the refresh ticker.
- Installation now completes before being marked done, retries out of combat,
  and attaches the title-bar tag buttons from the 0.15s refresh ticker.

## 1.7.4
- Fixed the real bag-marking blocker: Forever's
  `BaseContainerFrameMixin:EnumerateItems()` returns `ipairs(self.Items)`,
  yielding `(index, ItemButton)`. Iterating only the first value gave us index
  numbers instead of buttons, so no hover hooks, overlays, SPACE binding or
  auto-sell ever attached. Now consumes `(index, button)` exactly as
  JunkMarker does.

## 1.7.3
- Added the supplied 64x64 cog-and-sword `Icon.tga` as the add-on icon in the
  AddOns list.

## 1.7.2
- Fixed the bag-button enumeration that prevented bag markers from working in
  Forever: `container:EnumerateItems()` returns a table of ItemButtons, not an
  iterator function.
- Switched the default marking key to hover + `SPACE` using JunkMarker's proven
  secure override-binding pattern (`/jm key <KEY>` changes it), while keeping
  the three backpack tag buttons for direct click-to-tag.

## 1.7.1
- Added `/jm debug` to print the bag frames, item buttons, tags and item
  identities the add-on actually sees in-game, so mismatches can be diagnosed.

## 1.7.0
- Added three small tag buttons to the backpack title bar (silver strike for
  Junk, gold coin for Auction, anvil for Crafting). Click a tag button, then
  click a bag item to apply that tag directly with no keybind; click the armed
  button again to cancel.
- Bag buttons are now registered from `container:EnumerateItems()` even while
  hidden and refreshed on `BAG_OPEN`, so click hooks attach reliably as bags open.

## 1.6.2
- Fixed Alt/Ctrl+click marking by triggering on each bag button's
  `OnMouseDown` instead of relying on the secure `ALT-BUTTON1` override
  binding, with a short debounce and cursor cleanup after the click.

## 1.6.1
- Made the three Quick Action buttons fully independent (no container frame),
  each draggable anywhere with its own saved position.
- Restored bag positioning using the same explicit mouse-down / cursor-move /
  mouse-up drag mechanism, and suspended native anchor restores while dragging
  so bags no longer snap back.

## 1.6.0
- Added a movable **Quick Actions** bar with native red/yellow buttons for
  **Reload UI** (`/reload`), **Sit** (`/sit`) and **Sleep** (`/sleep`); its
  position saves per character and it has its own settings section.
- Dropped bag window repositioning (unreliable across Forever bag layouts).
- Switched bag item marking to **Alt+click** by default because Forever binds
  `CTRL-BUTTON1` to DRESSUP; `/jm key alt|ctrl` switches the modifier, and an
  `OnClick` fallback marks stacks even if Blizzard's handler sees the click first.

## 1.5.1
- Fixed bag markers in Forever: replaced the Mainline `OnClick` mixin hook
  with hover tracking and a secure `CTRL-BUTTON1` override binding, and use
  `container:EnumerateItems()` for bag buttons and merchant auto-sell.
- Fixed bag repositioning: added a dedicated title-bar drag handle on each bag
  (Forever's native title bar is not draggable), unlocked dragging by default,
  and hooked `UpdateContainerFrameAnchors` to restore saved positions.

## 1.5.0
- Added **Bag markers** under a new settings section: Ctrl+click a bag item to
  cycle unmarked > Junk (silver strike and grey overlay) > Auction (native gold
  coin icon) > Crafting (native anvil icon) > unmarked. Junk stacks auto-sell
  when you visit a merchant, while locked/favourite, quest, refundable and
  unsellable items are skipped. Keeps `/jm` and `/junkmarker` with
  `/jm autosell on|off` and `/jm settings`.
- Added **Bag Positioning** under its own settings section: remembers Blizzard
  bag window positions per character with **Lock** and **Reset** controls on
  the main bag; no resizing or layout overrides.

## 1.4.2
- Flattened the AddOns settings: the three sections and their tick boxes now
  appear directly on the main SuppleForever page with no expandable
  subcategories.

## 1.4.1
- Rebuilt the quest-enemy sparkle as seven independently twinkling Blizzard
  `Interface\COMMON\StreamSpark` glints (random respawn in a flattened disc,
  rotation, scale pulse, upward drift and fade, with an additive glow plus tint
  layer), matching the standard quest-sparkle motion without touching engine
  loot sparkle or soft-target CVars.

## 1.4.0
- Added an AddOns settings page under **Game Settings > AddOns > SuppleForever**
  with toggles to turn features off individually, saved in
  `SuppleForeverSettings`:
  - Auction + Crafting tracker: Auction scanner, Crafting tracker
  - Highlights: Quest enemy sparkles
  - Talent Tree: Talent planner
- Disabling a feature hides its buttons/windows and blocks its slash commands;
  re-enabling restores it immediately.

## 1.3.1
- Replaced the seven orbiting cooldown stars with Blizzard's own gold
  `Interface\COMMON\StreamSpark` spark (three small glints) and the native
  `questlog-quest-glow-yellow` halo for a subtler, standard-WoW look.

## 1.3.0
- Added nameplate sparkles for hostile enemies tied to an active quest: kill
  targets, mobs the client links to a quest item via
  `C_QuestLog.UnitIsRelatedToActiveQuest`, units with a quest objective line in
  `C_TooltipInfo.GetUnit`, and units whose name matches an unfinished objective.
- Uses a pooled overlay with Blizzard's native `Interface\Cooldown\star4`
  texture; changes no soft-targeting, interact-key or self-cast CVars.
- Independent implementation; does not bundle or copy GPL-3.0 code from
  ForeverLootSparkles or its coloring companion.

## 1.2.3
- Fixed a leftover nil width on the "Talent data not available" notice and made
  the offline fake reject non-numeric `SetWidth` calls so it cannot regress.

## 1.2.2
- Set the planner's full window to 1400x720 (capped to the viewport minus
  margins), with a fixed 10px gap between each tree and the Plan Order bar and
  the same 16px outer margin around the window. Split the remaining width 27%
  per talent tree and 19% for Plan Order, and used the tile spacing as the
  horizontal padding inside each tree section.

## 1.2.1
- Rebuilt the talent planner layout around the viewport: the outer window is
  sized to the screen minus 32px margins on every side, and the sidebar, scroll
  buttons and three padded tree grids are derived from that frame so no inner
  section can spill past its parent. Restored roomier tree grids and verified
  the bounds across four viewport sizes.

## 1.2.0
- Added a **Craft** button to each recipe in the tracker. It opens the
  Professions window directly to that recipe using Blizzard's
  `ProfessionsUtil.OpenProfessionFrameToRecipe`, with an `OpenTradeSkill` plus
  `SelectRecipe` fallback, so you can start crafting without searching the
  recipe list.

## 1.1.4
- Changed the **Next** highlight to blue (blue-tinted native frame, blue glow
  and blue label) in both the planner and the native Talents menu so it no
  longer resembles Blizzard's yellow/gold border for already learned talents.

## 1.1.3
- Widened the talent planner window to 1260x632 and pinned the Plan Order
  scrollbar 30px inside the sidebar so the scrollbar buttons sit well within
  the window's right border.

## 1.1.2
- Gave the planner more side margin, reserved extra room for the Plan Order
  scrollbar buttons, and scaled the frame down on small viewports so the whole
  window stays inside the screen bounds.

## 1.1.1
- Highlights the next unlearned pick directly on the native Talents menu
  buttons with a gold **Next** marker, so the planner does not need to be open
  while levelling.
- Planner talent buttons now use Blizzard's native talent button art with a
  compact grid and window margins that stay inside the frame.

## 1.1.0
- Added the talent planner: a **Plan** button (book icon) beside **Apply** in
  the in-game Talents menu, and `/sf plan` to open it directly.
- Reads your class's live `C_Traits` trees for group names, icons, talent
  icons, names, ranks, row/column positions, tier requirements and
  prerequisites; falls back to the active config if the view loadout is
  unavailable.
- Left-click adds a talent's next rank in levelling order, right-click removes
  a rank and prunes later picks that depended on it; **Undo** and **Clear**
  revise the plan. A plan holds up to 51 points.
- Highlights the next unlearned pick in gold in the talent tree and the Plan
  Order list, and dims picks already learned in game as you level.
- Saves plans per class and tree in the account-wide `SuppleTalentDB`,
  independent of your actual learned talents.

## 1.0.0
- First combined release of SuppleStonks and SuppleCrafter in one add-on,
  `SuppleForever` (Interface 16001).
- Keeps auction scanning, profit ranking with 5% listing fee, affordable craft
  batches, Send to chat buy lists, profession tabs, search, budget controls and
  read-only auction queries.
- Keeps the Professions window **Add to Tracker** button and the movable,
  resizable tracker with `Bag / Bank` and `Need` rows, craft progress and
  **Done** badge, remove, collapse, clear confirmation, lock and `/sc` toggle.
- Replaces SuppleStonks' separate buy-list tracker: **Track plan** adds the
  selected recipe and its `targetCrafts` quantity straight into the
  SuppleForever tracking list and opens it.
- `/sf` primary slash command; `/ss`, `/supplestonks` and `/sc` aliases remain.
- Preserves existing `SuppleStonksDB` and per-character `SuppleCrafterDB` data.
