# SuppleForever - API findings (WoW Forever 1.60.1, interface 16001)

Consolidated from the verified SuppleCrafter and SuppleStonks findings.
All calls below were checked against the 1.60.1 interface source mirror.

All paths below are relative to the extracted UI source mirror
`C:\Users\Dean\AppData\Local\Temp\opencode\wow-ui-source-forever\Interface\AddOns\`
unless noted. Mirror `version.txt` is `1.60.1.71427`.

Anything marked **CHECK IN GAME** cannot be proven offline and is on the user
verification list.

## 1. Loading and the Professions window

- `Blizzard_Professions/Blizzard_Professions.toc`: `## LoadOnDemand: 1`,
  `## AllowLoad: game`, `## AllowLoadGameType: mainline`. Forever-specific files
  load through `[Game]... [AllowLoadGameType camelot]` (Camelot is the Forever
  game type), for example `[Game]\Blizzard_ProfessionsCrafting.lua`.
- `Blizzard_Professions/Blizzard_Professions_Bootstrap.lua` lines 1-5:
  `ProfessionsFrame_LoadUI()` is defined at login (bootstrap file) and calls
  `LoadAddOnWithErrorHandling(AddonName)`.
- `ProfessionsFrame` is declared in
  `Blizzard_Professions/Camelot/Blizzard_ProfessionsFrame.xml` line 10
  (`inherits="ProfessionsFrameBase"`, size 673x594) and exists only after
  `ProfessionsFrame_LoadUI()` has run.
- Therefore SuppleCrafter does **not** touch `ProfessionsFrame` at load. It waits
  for `TRADE_SKILL_SHOW` (registered by `Blizzard_ProfessionsFrame.lua` line 11)
  and then calls `EnsureProfessionsButton()`.
- Crafting page structure (`Blizzard_Professions/Blizzard_ProfessionsCrafting.xml`
  lines 121-163): `ProfessionsFrame.CraftingPage` contains `RecipeList`
  (top-left 5,-72, width 304 in Camelot) and `SchematicForm` anchored to the
  right of `RecipeList`.
- `ProfessionsMixin:OnShow` (`Blizzard_ProfessionsFrame.lua` lines 520-524)
  triggers `EventRegistry` event `"ProfessionsFrame.Show"`.
- `ProfessionsCraftingPageMixin:Refresh` triggers
  `"Professions.CraftingDisplayRefresh"` (`Blizzard_ProfessionsCrafting.lua`
  line 1062).

## 2. Selected recipe: event flow and how to read it

Flow when the player clicks a recipe in the list:

1. `ProfessionsRecipeListMixin` selection callback
   (`Blizzard_ProfessionsTemplates/Blizzard_ProfessionsRecipeList.lua` lines
   136-156) triggers `"ProfessionsRecipeListMixin.Event.OnRecipeSelected"` with
   `(data.recipeInfo, self)` when the recipe ID changes.
2. `ProfessionsCraftingPageMixin:OnRecipeSelected`
   (`Blizzard_ProfessionsCrafting.lua` lines 436-447) calls `self:SelectRecipe(recipeInfo)`.
3. `ProfessionsCraftingPageMixin:SelectRecipe` (lines 449-468) calls
   `self.SchematicForm:Init(highestRecipe or recipeInfo)` first, then
   `self.RecipeList:SelectRecipe(...)`, then triggers
   `"Professions.RecipeSelected"` with `(self, elementData)`.
   - Payload caveat: the second argument is the list's **element data object**
     (`elementData:GetData().recipeInfo`), not the recipe info table itself. The
     gamepad handler in `Blizzard_ProfessionsFrame.lua` lines 1089-1094 names it
     `recipeInfo`, which is misleading. SuppleCrafter therefore ignores the
     payload and reads the schematic form.
4. `ProfessionsRecipeSchematicFormMixin:GetRecipeInfo()`
   (`Blizzard_ProfessionsTemplates/Blizzard_ProfessionsRecipeSchematicForm.lua`
   lines 1530-1532) returns `self.currentRecipeInfo`, set by `Init`.

SuppleCrafter reads the selection only through
`ProfessionsFrame.CraftingPage.SchematicForm:GetRecipeInfo()` and refreshes on:
`Professions.RecipeSelected`, `ProfessionsRecipeListMixin.Event.OnRecipeSelected`,
`Professions.ProfessionSelected`, `Professions.CraftingDisplayRefresh`,
`ProfessionsFrame.Show`, `TRADE_SKILL_SHOW`, `TRADE_SKILL_LIST_UPDATE`,
`TRADE_SKILL_NAME_UPDATE`, `TRADE_SKILL_CLOSE`.

## 3. Recipe and schematic data

- `C_TradeSkillUI.GetRecipeInfo(recipeSpellID, recipeLevel?)` returns
  `TradeSkillRecipeInfo` or nil
  (`Blizzard_APIDocumentationGenerated/TradeSkillUIDocumentation.lua` lines
  639-653). Fields used: `recipeID`, `name`, `learned`, `isRecraft`,
  `isSalvageRecipe`, `isDummyRecipe`, `isGatheringRecipe`.
- `C_TradeSkillUI.GetRecipeSchematic(recipeSpellID, isRecraft, recipeLevel?)`
  returns `CraftingRecipeSchematic` (lines 753-768).
- `CraftingRecipeSchematic`
  (`TradeSkillUITypesDocumentation.lua` lines 281-297): `recipeID`, `icon`,
  `quantityMin`, `quantityMax`, `name`, `recipeType`, `productQuality`,
  `outputItemID`, `reagentSlotSchematics`, `isRecraft`.
- `CraftingReagentSlotSchematic` (lines 243-259): `reagents` (list of
  `CraftingReagent { itemID?, currencyID? }`), `reagentType`, `variableQuantities`,
  `quantityRequired`, `slotInfo?` (`slotText`), `dataSlotType`, `dataSlotIndex`,
  `slotIndex`, `required`, `hiddenInCraftingForm`.
- `Enum.CraftingReagentType`
  (`ProfessionConstantsDocumentation.lua` lines 195-207): `Modifying = 0`,
  `Basic = 1`, `Finishing = 2`, `Automatic = 3`.
- All documentation entries carry `SecretArguments = "AllowedWhenUntainted"`:
  calls are fine from addon code on values the addon owns.
- `ProfessionsUtil.GetRecipeSchematic(...)`
  (`Blizzard_FrameXMLUtil/ProfessionsUtil.lua` lines 50-62) is a wrapper around
  `C_TradeSkillUI.GetRecipeSchematic` that also attaches helper methods to every
  slot: `GetQuantityRequired(reagent)`, `HasVariableQuantities()`,
  `IsVariableQuantityReagent(reagent)`, `GetVariableQuantityRange(reagent)`.
  SuppleCrafter prefers this wrapper when present and falls back to plain fields.

### Which slots count as "listed reagents"

The official Objective Tracker recipe module
(`Blizzard_ObjectiveTracker/Blizzard_ProfessionsRecipeTracker.lua` lines
128-201) is the reference implementation shipped in this client:

- Only slots where `ProfessionsUtil.IsReagentSlotRequired(slot)` is true are
  listed (`ProfessionsUtil.lua` lines 128-138). Optional finishing/modifying
  slots (`required == false`) are not part of "materials needed".
- Required basic slots: display reagent is `slot.reagents[1]`; the item name
  comes from that reagent; quantity required is `slot:GetQuantityRequired(reagent)`;
  owned count is the sum over **all** `slot.reagents`
  (`ProfessionsUtil.AccumulateReagentsInPossession(slot.reagents)`).
- `Professions.GetReagentInputMode(slot)`
  (`Blizzard_ProfessionsTemplates/Blizzard_Professions.lua` lines 754-765): a
  Basic slot with one reagent is `Fixed`; a Basic slot with more than one
  reagent is `Quality` (quality tiers of the same reagent); everything else is
  `Any`. This confirms that summing across `slot.reagents` is the correct
  "already owned" figure for basic slots.
- Required Modifying slots: display name is `slot.slotInfo.slotText`; the
  options are the slot's `reagents` (mutually exclusive choices).
- Variable-quantity reagents: official tracker shows a `min-max` range. For
  fixed totals SuppleCrafter stores the maximum of the range.
- SuppleCrafter also skips slots with `hiddenInCraftingForm == true` and
  currency-only entries (no `itemID`).
- `Professions.CanTrackRecipe(recipeInfo)` (`Blizzard_Professions.lua` lines
  1462-1476) returns false for recipes with no reagent cost, salvage, dummy,
  gathering and recraft recipes. SuppleCrafter uses the same gate for showing
  the Add button.

## 4. The Add button anchor

- `TrackRecipeCheckbox` is a `CheckButton` inheriting `CheckboxWithLabelTemplate`,
  size 26x26 (`Blizzard_ProfessionsTemplates/Blizzard_ProfessionsRecipeSchematicForm.xml`
  lines 55-57). `CheckboxWithLabelTemplate`
  (`Blizzard_SharedXML/Shared/Button/CheckButtonTemplates.xml` lines 78-89) puts
  the label `Text` to the right of the box (LEFT to RIGHT x=3).
- Default anchor (`Blizzard_ProfessionsRecipeSchematicForm.lua` line 130):
  `TOPRIGHT` at `-(Text:GetStringWidth() + 20), -16`.
- Forever (Camelot) override
  (`Blizzard_Professions/Camelot/Blizzard_ProfessionsCrafting.lua` lines 20-23):
  `BOTTOMRIGHT` at `-(Text:GetStringWidth() + 20), 11`; also sets
  `RecipeList:SetWidth(304)`, page width 782, schematic width 360 (500 when
  condensed) (lines 1-7, 25), and anchors `CreateAllButton` at
  `BOTTOMRIGHT -362, 7` and `CreateMultipleInputBox` at `BOTTOMRIGHT -185, 11`
  (lines 32-38). `Camelot/Blizzard_ProfessionsFrame.lua` line 1 sets
  `professionsFrameWidthOverride = 750`, so the visible frame is 750 wide; the
  design mockup uses 750.
- Show condition (`Blizzard_ProfessionsRecipeSchematicForm.lua` line 526):
  `InputUtil.IsMKBUIEnabled() and not (minimized or isInspection) and showTrackRecipe
  and transaction:HasReagentSlots() and Professions.CanTrackRecipe(recipeInfo)`.
- Placement decision: create `SuppleCrafterAddButton` as a child of the schematic
  form, `UIPanelButtonTemplate`, size 118x22, anchored
  `RIGHT` to `TrackRecipeCheckbox` `LEFT` at `(-10, 0)`. Visibility follows the
  same gate as the checkbox (re-evaluated in `RefreshProfessionsButton()`
  after the form updates); clicking reads `GetRecipeInfo()` and adds to the
  tracker. This keeps the button on the native "Track Recipe" row, inside the
  schematic inset, and never overlaps the Create button row.
- Overlap analysis (review follow-up): the Camelot schematic form has a fixed
  height of 484 (`Blizzard_ProfessionsTemplates/Camelot/
  Blizzard_ProfessionsRecipeSchematicForm.xml`, `<Size x="493" y="484"/>`; only
  the width is changed at runtime to 360/395/500). The checkbox row therefore
  sits about 27-56 px above the page bottom, while the Create/Create All row
  (`BOTTOMRIGHT -9/-362, 7`) sits 7-29 px above it: separate bands, so a button
  to the checkbox's left cannot collide in the normal or minimized layouts
  (minimized and inspection also hide the checkbox, and the button follows).
  Condensed NPC-crafting/runeforging mode widens the form to 500 and stays on
  the CHECK IN GAME list.
- `UIPanelButtonTemplate` (`Blizzard_UI.../Mainline/SharedUIPanelTemplates.xml`
  line 315); `BasicFrameTemplateWithInset` (line 602, has `TitleText`,
  `InsetBg`, `CloseButton`); `UIPanelCloseButton` (line 148).

## 5. Item data and inventory counts

- `C_Item.GetItemCount(itemInfo, includeBank, includeUses, includeReagentBank,
  includeAccountBank)` returns `count` (`ItemDocumentation.lua` lines 450-468).
- Blizzard's `ItemUtil.GetCraftingReagentCount(itemID, characterInventoryOnly)`
  (`Blizzard_FrameXMLUtil/ItemUtil.lua` lines 314-321) passes
  `includeBank/includeReagentBank = ReagentsFromBankAllowed()` and
  `includeAccountBank = that and not characterInventoryOnly`.
- Each item is counted twice per refresh: `C_Item.GetItemCount(itemID,
  false, false, false, false)` for the bags-only figure and
  `C_Item.GetItemCount(itemID, true, false, true, false)` for bags plus the
  bank. The row shows the two; the bank share is the difference, and the
  remaining Need is the batch total minus both. No "uses", no account bank.
  For the recipe's output item, `C_Item.GetItemCount(itemID, true, false,
  false, false)` uses the same bag + combined bank check; positive increases
  over the saved baseline drive craft progress, so no crafting events are
  needed. `TRADE_SKILL_ITEM_CRAFTED_RESULT` exists in 1.60.1 but carries
  `itemID` and `quantity` with no `recipeID`, so the addon reads bag and bank
  counts of the output item instead.
  WoW Forever (Camelot) has one combined bank: the Camelot `BankFrame` is
  tab-paged (`Enum.BankType.Character` / `.Account`) with no reagent-bank
  concept, so `includeBank` does the work and `includeReagentBank` is accepted
  but redundant. Both calls confirmed working in game.
- `C_Item.GetItemNameByID(itemID)` -> string or nil (lines 846-859);
  `C_Item.GetItemIconByID(itemID)` -> fileID or nil (lines 611-624);
  `C_Item.GetItemQualityByID(itemID)` -> quality or nil (lines 906-919);
  `C_Item.GetItemQualityColor(quality)` -> r, g, b, hex (lines 921-937);
  `C_Item.GetItemInfo(itemID)` may return nothing when the item is not cached
  (lines 626-657).

### Inventory and item-data events (registered on the addon event frame)

- `ITEM_COUNT_CHANGED` (payload `itemID`) - `ItemDocumentation.lua` lines
  1844-1853. Primary trigger for recounting.
- `BAG_UPDATE_DELAYED` - `ContainerDocumentation.lua` line 677.
- `PLAYERBANKSLOTS_CHANGED`, `BANK_TABS_CHANGED` -
  `BankDocumentation.lua` lines 382-414.
- `PLAYERBANKBAGSLOTS_CHANGED` does **not** exist in this client: it appears
  only in the Vanilla-era `BankFrame.lua` and is not in the event
  documentation. Confirmed in game (registration was rejected on first login);
  removed in 1.0.1. The loud registration guard is what surfaced it.
- `PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED` is deliberately **not** registered:
  counts exclude the account (warband) bank, so that event cannot change any
  number the tracker shows.
- `ITEM_DATA_LOAD_RESULT` (payload `itemID`, `success`) - lines 1854-1864; used
  to fill in missing names/icons.
- Refreshes are coalesced through `C_Timer.NewTimer(0.15, fn)` (timer object
  has `:Cancel()`, as used in `Blizzard_ProfessionsSpecializations.lua` line 568).

## 6. Saved variables

- TOC directive `## SavedVariablesPerCharacter: SuppleCrafterDB` (same form as
  Blizzard addons, e.g. `Blizzard_Professions.toc` line 7
  `## SavedVariablesPerCharacter: g_professionsSpecsSelectedTabs, ...`).
- The global `SuppleCrafterDB` is populated before `ADDON_LOADED` fires for
  `SuppleCrafter` and written back by the client on logout and `/reload`.
- Because it is per-character, the list, quantities, collapse flags and window
  settings are automatically per character; no character key is stored inside.
- `## SavedVariables` is **not** used.

## 7. Frame APIs used for the tracker window

- Native templates: `BasicFrameTemplateWithInset` (window chrome, title,
  close button), `UIPanelScrollFrameTemplate` (`ScrollBar` child with
  `ScrollUpButton`/`ScrollDownButton`; `SecureScrollTemplates.xml` lines 36-53,
  `SecureScrollTemplates.lua` lines 27-146), `UIPanelButtonTemplate`
  (buttons), `InputBoxTemplate` (`Shared/InputBox/InputBoxTemplates.xml` line
  70), `UICheckButtonTemplate` or `CheckboxWithLabelTemplate` (lock toggle).
- Move: `SetMovable(true)`, `RegisterForDrag("LeftButton")`,
  `SetScript("OnDragStart", frame.StartMoving)`,
  `SetScript("OnDragStop", frame.StopMovingOrSizing)`,
  `SetClampedToScreen(true)`.
- Resize: `SetResizable(true)`, `SetResizeBounds(minW, minH, maxW?, maxH?)`
  (`SimpleFrameAPIDocumentation.lua` lines 1436-1458), `StartSizing("BOTTOMRIGHT")`
  on the resize grip's `OnMouseDown`, `StopMovingOrSizing()` on `OnMouseUp`
  (`Blizzard_DamageMeter/DamageMeterSessionWindow.lua` lines 524-547). Resize grip
  cursor `SetCursor("UI_RESIZE_CURSOR")` on enter, `SetCursor(nil)` on leave
  (`SharedUIPanelTemplates.lua` lines 1681-1711).
- Sounds: `PlaySound(SOUNDKIT.UI_PROFESSION_TRACK_RECIPE_CHECKBOX)`
  (`Blizzard_ProfessionsRecipeSchematicForm.lua` line 137),
  `PlaySound(SOUNDKIT.UI_PROFESSIONS_WINDOW_OPEN)` (`Blizzard_ProfessionsFrame.lua`
  line 524). Standard checkbox/click kits exist for buttons; **CHECK IN GAME**
  that the chosen kit names resolve (`SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON`).
- Tooltips: `GameTooltip:SetOwner(frame, "ANCHOR_RIGHT")`,
  `GameTooltip:SetItemByID(itemID)` (used in e.g.
  `Blizzard_Collections/Mainline/Blizzard_MountCollection.lua` line 510),
  `GameTooltip:AddLine`, `GameTooltip:Show()`, `GameTooltip:Hide()`.
- Slash commands: standard `SLASH_SUPPLECRAFTER1 = "/sc"` and
  `SlashCmdList["SUPPLECRAFTER"] = handler`.

## 8. Open items that need the live client (CHECK IN GAME)

1. `C_Item.GetItemCount(itemID, true, false, true, false)` reflects personal
   bank and reagent bank contents (bank data is expected to be available after
   the bank has been opened once in the session; `ITEM_COUNT_CHANGED` and bank
   events trigger a refresh).
2. `ProfessionsFrame.CraftingPage.SchematicForm.TrackRecipeCheckbox` exists with
   that key in 1.60.1 and the Add button sits to its left without overlap in
   normal, condensed and minimized states.
3. The button appears for recipes with reagents and is hidden for recipes
   without trackable reagents, in inspection mode, and while minimized.
4. `BasicFrameTemplateWithInset` + `UIPanelScrollFrameTemplate` render and
   scroll correctly with the tracker's child frames.
5. Resize grip, lock toggle and saved window position behave after `/reload`.
6. Sound kit names resolve without Lua errors.
7. SavedVariables file `WTF\Account\<account>\<realm>\<character>\SavedVariables\SuppleCrafter.lua`
   is written per character.

## 9. Combined add-on loading and bridge

- `SuppleForever.toc` loads `Stonks_Engine.lua`, `Crafter_Core.lua`,
  `Crafter_UI.lua`, `Stonks_Core.lua`, `Stonks_Recipes.lua`,
  `Stonks_Scanner.lua`, `Stonks_UI.lua` and `Bridge.lua`.
- Two SavedVariables directives preserve both datasets: `## SavedVariables:
  SuppleStonksDB` (account prices, learned recipes and plans, window layout)
  and `## SavedVariablesPerCharacter: SuppleCrafterDB` (tracker list,
  quantities, craft progress and window state).
- Each file partitions the add-on's private table into `root.Crafter` or
  `root.Stonks`, so internal `ns.*` names cannot collide.
- `Bridge.TrackPlan(record)` builds SuppleCrafter recipe data from
  `ProfessionsUtil.GetRecipeSchematic` / `C_TradeSkillUI.GetRecipeSchematic`,
  sets the quantity to `record.targetCrafts` via `Core.SetQuantity`, and opens
  the tracker. SuppleStonks' duplicate buy-list tracker and its events are gone.
- Slash aliases: `SLASH_SUPPLEFOREVER1 = "/sf"`, `SLASH_SUPPLEFOREVER2 =
  "/suppleforever"`, plus the preserved `/ss` and `/sc` handlers.
