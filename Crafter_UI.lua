-- SuppleCrafter - UI.lua
-- WoW glue: saved data, events, the tracker window and the Professions window button.
-- Every API used here is listed in docs/api-findings.md with its source reference.

local _, root = ...
local ns = {}
if type(root) == "table" then root.Crafter = root.Crafter or {}; ns = root.Crafter end

local Core = ns.Core
if not Core then
	error("SuppleCrafter: Core.lua must load before UI.lua")
end

local UI = {}
ns.UI = UI

local ADDON_NAME = "SuppleForever"
local ICON_FALLBACK = "Interface\\Icons\\INV_Misc_QuestionMark"
local POPUP_CONFIRM_CLEAR = "SUPPLECRAFTER_CONFIRM_CLEAR"
local REFRESH_DELAY = 0.15

--------------------------------------------------------------------------------
-- Layout constants (match design/mockup.html)
--------------------------------------------------------------------------------

local PANEL_LEFT = 14
local PANEL_RIGHT = -16
local PANEL_TOP = -34
local PANEL_BOTTOM = 14

local SUMMARY_TOP = 0
local COLHEAD_TOP = 20
local COLHEAD_H = 18
local SCROLL_TOP = 40
local SCROLL_BOTTOM = 34
local SCROLLBAR_GUTTER = 20
local FOOTER_H = 28

local HEADER_H = 26
local MAT_H = 21
local MAT_LEFT = 22
local MATS_BOTTOM = 4
local CRAFT_ROW_H = 24
local CRAFT_BTN_W = 64
local CRAFT_BTN_H = 20
local BLOCK_GAP = 2

local LEFT_COL_W = 44
local COL_GAP = 6
local PAIR_RIGHT_OFFSET = -(LEFT_COL_W + COL_GAP)
local CHECK_RIGHT_OFFSET = -3

local COLOR_GOLD = { 1.00, 0.82, 0.00 }
local COLOR_SOFT_GOLD = { 0.79, 0.66, 0.36 }
local COLOR_MUTED = { 0.62, 0.57, 0.47 }
local COLOR_MUTED_LIGHT = { 0.663, 0.616, 0.522 }
local COLOR_BODY = { 0.95, 0.93, 0.87 }
local COLOR_SEPARATOR = { 0.50, 0.45, 0.36 }
local COLOR_READY = { 0.435, 0.886, 0.369 } -- #6fe25e from design/mockup.html
local COLOR_OWNED_DONE = { 0.55, 0.89, 0.49 } -- #8be07d
local COLOR_MISSING = { 1.00, 0.416, 0.341 } -- #ff6a57

local TRACKER_BUTTON_TEXT = "Add to Tracker"
local TOOLTIP_ADD_BUTTON = "Add this recipe to the SuppleCrafter tracker"

--------------------------------------------------------------------------------
-- State
--------------------------------------------------------------------------------

local db
local uiEnabled = true
local trackerFrame
local summaryText
local colHeader
local scrollFrame
local contentFrame
local emptyState
local clearBtn
local lockCheck
local grip
local widgets = {}

local recipeBlocks = {}
local refreshPending = false
local refreshTimer

-- Professions window integration
local addButton
local schematicForm
local trackCheckbox
local professionsCallbackTarget

--------------------------------------------------------------------------------
-- Small helpers
--------------------------------------------------------------------------------

local function Print(message)
	print("|cffffd100SuppleForever|r: " .. tostring(message))
end

local function SetColor(fontString, color)
	fontString:SetTextColor(color[1], color[2], color[3])
end

local function SetTextureColor(texture, color)
	texture:SetColorTexture(color[1], color[2], color[3], 1)
end

local function PlaySoundKit(name)
	if type(PlaySound) ~= "function" or type(SOUNDKIT) ~= "table" then
		return
	end
	local sound = SOUNDKIT[name]
	if sound and sound ~= 0 then
		PlaySound(sound)
	end
end

local function GetItemName(itemID)
	if not itemID or type(C_Item) ~= "table" or type(C_Item.GetItemNameByID) ~= "function" then
		return nil
	end
	local ok, name = pcall(C_Item.GetItemNameByID, itemID)
	if ok and type(name) == "string" and name ~= "" then
		return name
	end
	return nil
end

local function GetItemIcon(itemID)
	if not itemID or type(C_Item) ~= "table" or type(C_Item.GetItemIconByID) ~= "function" then
		return nil
	end
	local ok, icon = pcall(C_Item.GetItemIconByID, itemID)
	if ok and ((type(icon) == "number" and icon > 0) or (type(icon) == "string" and icon ~= "")) then
		return icon
	end
	return nil
end

-- Bags and the combined bank, per character: the first return is bags only,
-- the second adds the bank. No account bank, no "uses".
-- (WoW Forever has one combined bank; there is no separate reagent bank.)
local function GetItemCount(itemID)
	if not itemID or type(C_Item) ~= "table" or type(C_Item.GetItemCount) ~= "function" then
		return 0, 0
	end
	local okBags, bags = pcall(C_Item.GetItemCount, itemID, false, false, false, false)
	local okOwned, owned = pcall(C_Item.GetItemCount, itemID, true, false, true, false)
	bags = okBags and type(bags) == "number" and bags or 0
	owned = okOwned and type(owned) == "number" and owned or bags
	return bags, owned
end

-- Same bag + bank check for the crafted output item, used to measure progress
-- against the target. No "uses" or account bank, so progress stays per character.
local function GetOutputCount(itemID)
	if not itemID or type(C_Item) ~= "table" or type(C_Item.GetItemCount) ~= "function" then
		return 0
	end
	local ok, count = pcall(C_Item.GetItemCount, itemID, true, false, false, false)
	if ok and type(count) == "number" then
		return count
	end
	return 0
end

local ITEM_LOOKUP_OPTIONS = {
	getItemName = GetItemName,
	getItemIcon = GetItemIcon,
}

local function AttachTextTooltip(widget, text, anchor)
	widget:HookScript("OnEnter", function(self)
		if type(GameTooltip) ~= "table" and type(GameTooltip) ~= "userdata" then
			return
		end
		local message = type(text) == "function" and text() or text
		if not message then
			return
		end
		GameTooltip:SetOwner(self, anchor or "ANCHOR_RIGHT")
		GameTooltip:AddLine(message, 1, 1, 1)
		GameTooltip:Show()
	end)
	widget:HookScript("OnLeave", function()
		if GameTooltip then
			GameTooltip:Hide()
		end
	end)
end

--------------------------------------------------------------------------------
-- Saved data
--------------------------------------------------------------------------------

local function LoadSavedData()
	if type(SuppleCrafterDB) ~= "table" then
		SuppleCrafterDB = {}
	end
	db = Core.NormalizeDB(SuppleCrafterDB)
	SuppleCrafterDB = db
end

local function SaveWindowPosition()
	if not trackerFrame or not db then
		return
	end
	local win = db.window
	local point, relativeTo, relativePoint, x, y = trackerFrame:GetPoint(1)
	if type(point) == "string" and Core.ANCHOR_POINTS[point]
		and (relativeTo == nil or relativeTo == UIParent)
		and type(relativePoint) == "string" and Core.ANCHOR_POINTS[relativePoint] then
		win.point = point
		win.relativePoint = relativePoint
		win.x = type(x) == "number" and x or 0
		win.y = type(y) == "number" and y or 0
	end
	win.width = Core.Clamp(math.floor(trackerFrame:GetWidth()), Core.MIN_WIDTH, Core.MAX_WIDTH)
	win.height = Core.Clamp(math.floor(trackerFrame:GetHeight()), Core.MIN_HEIGHT, Core.MAX_HEIGHT)
end

local function ApplyWindowState()
	if not trackerFrame or not db then
		return
	end
	local win = db.window
	trackerFrame:ClearAllPoints()
	trackerFrame:SetPoint(win.point, UIParent, win.relativePoint, win.x, win.y)
	trackerFrame:SetSize(win.width, win.height)
end

local function UpdateLockState()
	if not trackerFrame or not db then
		return
	end
	local locked = db.window.locked and true or false
	trackerFrame:SetMovable(not locked)
	if grip then
		grip:SetEnabled(not locked)
		grip:EnableMouse(not locked)
		grip:SetAlpha(locked and 0.25 or 1)
	end
	if lockCheck then
		lockCheck:SetChecked(locked)
	end
end

--------------------------------------------------------------------------------
-- Tracker window
--------------------------------------------------------------------------------

local RefreshTracker
local ShowTracker
local HideTracker
local ToggleTracker
local LayoutRecipeBlocks

-- The plain native red button art from "Clear list", with gold GameFontNormal
-- text and client-supplied hover, pushed and disabled states. No baked glyph.
local function CreateStepButton(parent, glyph, tooltipText, onClick)
	local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	button:SetSize(24, 22)
	button:SetText(glyph)
	button:SetScript("OnClick", onClick)

	if tooltipText then
		AttachTextTooltip(button, tooltipText)
	end
	return button
end

local function CreateMaterialRow(block)
	local row = CreateFrame("Frame", nil, block)
	row:SetHeight(MAT_H)
	row:EnableMouse(true)

	local icon = row:CreateTexture(nil, "ARTWORK")
	icon:SetSize(16, 16)
	icon:SetPoint("LEFT", row, "LEFT", 0, 0)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	row.icon = icon

	local name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	name:SetPoint("LEFT", icon, "RIGHT", 6, 0)
	name:SetJustifyH("LEFT")
	name:SetWordWrap(false)
	SetColor(name, COLOR_BODY)
	row.name = name

	-- "Bag / Bank" reads left to right: bags, then the bank share.
	local bank = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	bank:SetPoint("RIGHT", row, "RIGHT", PAIR_RIGHT_OFFSET, 0)
	bank:SetJustifyH("RIGHT")
	SetColor(bank, COLOR_BODY)
	row.bank = bank

	local separator = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	separator:SetPoint("RIGHT", bank, "LEFT", 0, 0)
	separator:SetJustifyH("RIGHT")
	separator:SetText(" / ")
	SetColor(separator, COLOR_SEPARATOR)
	row.separator = separator

	local bag = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	bag:SetPoint("RIGHT", separator, "LEFT", 0, 0)
	bag:SetJustifyH("RIGHT")
	SetColor(bag, COLOR_BODY)
	row.bag = bag

	-- The material name ends where the bag count begins, so long numbers
	-- shorten the name instead of overlapping it.
	name:SetPoint("RIGHT", bag, "LEFT", -6, 0)

	local need = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	need:SetPoint("RIGHT", row, "RIGHT", 0, 0)
	need:SetJustifyH("RIGHT")
	SetColor(need, COLOR_MISSING)
	row.need = need

	local check = row:CreateTexture(nil, "OVERLAY")
	check:SetSize(14, 14)
	check:SetPoint("RIGHT", row, "RIGHT", CHECK_RIGHT_OFFSET, 0)
	check:SetAtlas("ui-questtracker-tracker-check", false)
	check:SetVertexColor(COLOR_READY[1], COLOR_READY[2], COLOR_READY[3])
	check:Hide()
	row.check = check

	row:SetScript("OnEnter", function(self)
		local reagent = self.reagent
		if not reagent or not GameTooltip then
			return
		end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		local shown = false
		if reagent.displayItemID and type(GameTooltip.SetItemByID) == "function" then
			local ok = pcall(GameTooltip.SetItemByID, GameTooltip, reagent.displayItemID)
			shown = ok
		end
		if not shown then
			GameTooltip:AddLine(reagent.name or Core.UNKNOWN_ITEM_NAME, 1, 1, 1)
		end
		-- The columns show the split and the remainder; the hover carries the total.
		GameTooltip:AddLine("Need " .. tostring(reagent.needed) .. " in total - "
			.. tostring(reagent.bag) .. " in bags, " .. tostring(reagent.bank) .. " in bank",
			1, 0.82, 0)
		GameTooltip:Show()
	end)
	row:SetScript("OnLeave", function()
		if GameTooltip then
			GameTooltip:Hide()
		end
	end)

	return row
end

-- A quantity edit belongs to the recipe shown in the box when focus was
-- gained. Removing a recipe reuses blocks, so the recipe under a focused box
-- can change mid-edit; the typed value must not land on the new recipe.
local function CommitQuantity(block, box)
	if not db then
		return
	end
	local editingID = box.editRecipeID
	box.editRecipeID = nil
	local recipeID = block.recipeID
	local _, entry
	if recipeID then
		_, entry = Core.FindRecipe(db, recipeID)
	end
	if not entry then
		return
	end
	if editingID ~= recipeID then
		-- No edit in progress, or the edit belonged to a removed recipe:
		-- show the real value and change nothing.
		box:SetText(tostring(entry.quantity))
		return
	end
	local value = tonumber(box:GetText())
	if not value then
		box:SetText(tostring(entry.quantity))
		return
	end
	Core.SetQuantity(db, recipeID, value)
	RefreshTracker()
end

local function CreateRecipeBlock(parent)
	local block = CreateFrame("Frame", nil, parent)

	-- Matches the 1 px faint gold divider between recipes in design/mockup.html.
	local divider = block:CreateTexture(nil, "BORDER")
	divider:SetPoint("TOPLEFT", block, "TOPLEFT", 0, 0)
	divider:SetPoint("TOPRIGHT", block, "TOPRIGHT", 0, 0)
	divider:SetHeight(1)
	divider:SetColorTexture(0.78, 0.64, 0.29, 0.16)
	divider:Hide()
	block.divider = divider

	-- RedButton-Exit art gives a native x. It sits on the left next to the
	-- recipe icon, away from the +/- steppers to avoid accidental removal.
	local removeBtn = CreateFrame("Button", nil, block, "UIPanelCloseButtonNoScripts")
	removeBtn:SetSize(22, 22)
	removeBtn:SetPoint("TOPLEFT", block, "TOPLEFT", 20, -2)
	removeBtn:SetScript("OnClick", function()
		local recipeID = block.recipeID
		if not recipeID or not db then
			return
		end
		Core.RemoveRecipe(db, recipeID)
		RefreshTracker()
	end)
	AttachTextTooltip(removeBtn, "Remove from tracker")
	block.removeBtn = removeBtn

	local plusBtn = CreateStepButton(block, "+", "Increase craft quantity", function()
		local recipeID = block.recipeID
		if not recipeID or not db then
			return
		end
		Core.AdjustQuantity(db, recipeID, 1)
		RefreshTracker()
	end)
	-- Anchor to the block's TOPRIGHT with an explicit header-centre offset:
	-- block RIGHT is the centre of the whole block, which moves down as
	-- material rows are added. -13 keeps the steppers level with the icon,
	-- remove x and collapse arrow (all TOPLEFT y=-2, height 22).
	plusBtn:SetPoint("RIGHT", block, "TOPRIGHT", -2, -13)
	block.plusBtn = plusBtn

	-- InputBoxVisualTemplate's left border spills 5 px outside the EditBox
	-- (LEFT x=-5) while its right border sits inside (RIGHT x=0). Offsets of
	-- -4 on the right and -9 on the left leave the same 4 px visible gap.
	local qtyBox = CreateFrame("EditBox", nil, block, "InputBoxTemplate")
	qtyBox:SetSize(36, 20)
	qtyBox:SetPoint("RIGHT", plusBtn, "LEFT", -4, 0)
	qtyBox:SetAutoFocus(false)
	qtyBox:SetNumeric(true)
	qtyBox:SetMaxLetters(3)
	qtyBox:SetJustifyH("CENTER")
	qtyBox:SetFontObject(GameFontNormal)
	qtyBox:SetTextColor(COLOR_GOLD[1], COLOR_GOLD[2], COLOR_GOLD[3])
	qtyBox:SetTextInsets(2, 2, 0, 0)
	qtyBox:SetScript("OnEnterPressed", function(self)
		CommitQuantity(block, self)
		self:ClearFocus()
	end)
	qtyBox:SetScript("OnEscapePressed", function(self)
		-- Escape abandons the edit; clearing editRecipeID first stops the
		-- focus-lost handler from committing the reverted text.
		self.editRecipeID = nil
		local recipeID = block.recipeID
		local _, entry
		if recipeID then
			_, entry = Core.FindRecipe(db, recipeID)
		end
		if entry then
			self:SetText(tostring(entry.quantity))
		end
		self:ClearFocus()
	end)
	qtyBox:SetScript("OnEditFocusLost", function(self)
		-- InputBoxTemplate normally clears the highlight here; this script
		-- replaces that default, so clear it before committing.
		self:HighlightText(0, 0)
		CommitQuantity(block, self)
	end)
	qtyBox:SetScript("OnEditFocusGained", function(self)
		self.editRecipeID = block.recipeID
		self:HighlightText()
	end)
	AttachTextTooltip(qtyBox, "Craft quantity (1-999)")
	block.qtyBox = qtyBox

	local minusBtn = CreateStepButton(block, "-", "Decrease craft quantity", function()
		local recipeID = block.recipeID
		if not recipeID or not db then
			return
		end
		Core.AdjustQuantity(db, recipeID, -1)
		RefreshTracker()
	end)
	minusBtn:SetPoint("RIGHT", qtyBox, "LEFT", -9, 0)
	block.minusBtn = minusBtn

	local collapseBtn = CreateFrame("Button", nil, block)
	collapseBtn:SetSize(18, 22)
	collapseBtn:SetPoint("TOPLEFT", block, "TOPLEFT", 0, -2)
	local collapseIcon = collapseBtn:CreateTexture(nil, "ARTWORK")
	collapseIcon:SetSize(14, 14)
	collapseIcon:SetPoint("CENTER", collapseBtn, "CENTER", 0, 0)
	collapseIcon:SetAtlas("common-icon-minus")
	collapseBtn.icon = collapseIcon
	collapseBtn:SetScript("OnEnter", function(self)
		self.icon:SetAlpha(1)
	end)
	collapseBtn:SetScript("OnLeave", function(self)
		self.icon:SetAlpha(0.85)
	end)
	collapseBtn:SetScript("OnClick", function()
		local recipeID = block.recipeID
		if not recipeID or not db then
			return
		end
		Core.ToggleCollapsed(db, recipeID)
		PlaySoundKit("IG_MAINMENU_OPTION_CHECKBOX_ON")
		RefreshTracker()
	end)
	AttachTextTooltip(collapseBtn, function()
		local recipeView = block.view
		if recipeView and recipeView.collapsed then
			return "Expand materials"
		end
		return "Collapse materials"
	end)
	block.collapseBtn = collapseBtn

	local icon = block:CreateTexture(nil, "ARTWORK")
	icon:SetSize(20, 20)
	icon:SetPoint("TOPLEFT", block, "TOPLEFT", 46, -2)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	block.icon = icon

	-- Clickable craft progress: "2/5" while crafting, "Done" at the target.
	-- Clicking it resets progress and re-baselines the output count.
	local progressBtn = CreateFrame("Button", nil, block)
	progressBtn:SetSize(38, 20)
	progressBtn:SetPoint("RIGHT", minusBtn, "LEFT", -6, 0)
	local progressText = progressBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	progressText:SetPoint("RIGHT", progressBtn, "RIGHT", 0, 0)
	progressText:SetJustifyH("RIGHT")
	progressBtn.text = progressText
	progressBtn:SetScript("OnClick", function()
		local recipeID = block.recipeID
		if not recipeID or not db then
			return
		end
		Core.ResetCrafted(db, recipeID)
		RefreshTracker()
	end)
	AttachTextTooltip(progressBtn, function()
		local recipeView = block.view
		if not recipeView or (recipeView.crafted or 0) == 0 then
			return nil
		end
		if recipeView.done then
			return "Done - click to reset craft progress"
		end
		return "Crafted " .. recipeView.crafted .. " of " .. recipeView.quantity .. " - click to reset progress"
	end)
	progressBtn:Hide()
	block.progressBtn = progressBtn

	-- Opens the Professions window straight to this recipe so the player can
	-- start crafting without hunting through the recipe list.
	local craftBtn = CreateFrame("Button", nil, block, "UIPanelButtonTemplate")
	craftBtn:SetSize(CRAFT_BTN_W, CRAFT_BTN_H)
	craftBtn:SetText("Craft")
	craftBtn:SetScript("OnClick", function()
		local recipeID = block.recipeID
		if recipeID then
			UI.OpenRecipeInProfessions(recipeID)
		end
	end)
	AttachTextTooltip(craftBtn, "Open this recipe in the Professions window to craft it")
	block.craftBtn = craftBtn

	local name = block:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	name:SetPoint("LEFT", icon, "RIGHT", 5, 0)
	name:SetPoint("RIGHT", progressBtn, "LEFT", -6, 0)
	name:SetJustifyH("LEFT")
	name:SetWordWrap(false)
	SetColor(name, COLOR_GOLD)
	block.name = name

	-- FontStrings cannot receive mouse events, so a transparent button over
	-- the name shows the full recipe title when the header is narrow.
	local nameHit = CreateFrame("Button", nil, block)
	nameHit:SetPoint("TOPLEFT", icon, "TOPRIGHT", 2, 0)
	nameHit:SetPoint("TOPRIGHT", progressBtn, "TOPLEFT", -2, 0)
	nameHit:SetHeight(20)
	AttachTextTooltip(nameHit, function()
		return block.view and block.view.name or nil
	end)
	block.nameHit = nameHit

	block.mats = {}
	return block
end

local function UpdateRecipeBlock(block, recipeView)
	block.recipeID = recipeView.recipeID
	block.view = recipeView

	local collapsed = recipeView.collapsed == true
	local hideRows = collapsed or recipeView.done == true
	block.collapseBtn.icon:SetAtlas(collapsed and "common-icon-plus" or "common-icon-minus")
	block.collapseBtn.icon:SetAlpha(0.85)

	local crafted = recipeView.crafted or 0
	if recipeView.done then
		block.progressBtn.text:SetText("Done")
		SetColor(block.progressBtn.text, COLOR_READY)
		block.progressBtn:Show()
	elseif crafted > 0 then
		block.progressBtn.text:SetText(crafted .. "/" .. recipeView.quantity)
		SetColor(block.progressBtn.text, COLOR_OWNED_DONE)
		block.progressBtn:Show()
	else
		block.progressBtn:Hide()
	end
	if crafted > 0 then
		block.name:SetPoint("RIGHT", block.progressBtn, "LEFT", -6, 0)
	else
		block.name:SetPoint("RIGHT", block.minusBtn, "LEFT", -6, 0)
	end

	block.icon:SetTexture(recipeView.icon or ICON_FALLBACK)
	block.name:SetText(recipeView.name)

	local qtyBox = block.qtyBox
	if qtyBox:HasFocus() and qtyBox.editRecipeID == recipeView.recipeID then
		-- The player is typing a new quantity for this recipe; keep their text.
	elseif qtyBox:HasFocus() then
		-- The block was reused for another recipe mid-edit. Abandon the edit
		-- instead of letting it commit to the recipe now in this block.
		qtyBox.editRecipeID = nil
		qtyBox:SetText(tostring(recipeView.quantity))
		qtyBox:ClearFocus()
	else
		qtyBox:SetText(tostring(recipeView.quantity))
	end
	block.minusBtn:SetEnabled(recipeView.quantity > Core.MIN_QUANTITY)
	block.plusBtn:SetEnabled(recipeView.quantity < Core.MAX_QUANTITY)

	local mats = block.mats
	for index, reagent in ipairs(recipeView.reagents) do
		local row = mats[index]
		if not row then
			row = CreateMaterialRow(block)
			mats[index] = row
			local offsetY = -(HEADER_H + (index - 1) * MAT_H)
			row:SetPoint("TOPLEFT", block, "TOPLEFT", MAT_LEFT, offsetY)
			row:SetPoint("TOPRIGHT", block, "TOPRIGHT", 0, offsetY)
		end
		row.reagent = reagent
		row.icon:SetTexture(reagent.icon or ICON_FALLBACK)
		row.name:SetText(reagent.name)
		row.bag:SetText(tostring(reagent.bag))
		row.bank:SetText(tostring(reagent.bank))
		if reagent.ready then
			SetColor(row.bag, COLOR_OWNED_DONE)
			SetColor(row.bank, COLOR_OWNED_DONE)
			row.need:Hide()
			row.check:Show()
		else
			SetColor(row.bag, COLOR_BODY)
			SetColor(row.bank, COLOR_BODY)
			row.need:SetText(tostring(reagent.left))
			row.need:Show()
			row.check:Hide()
		end
		if hideRows then
			row:Hide()
		else
			row:Show()
		end
	end
	for index = #recipeView.reagents + 1, #mats do
		mats[index]:Hide()
	end

	local rowsHeight = hideRows and 0 or (#recipeView.reagents * MAT_H)
	block.craftBtn:SetPoint("TOPRIGHT", block, "TOPRIGHT", -4, -(HEADER_H + rowsHeight + 2))

	block:Show()
end

function LayoutRecipeBlocks()
	if not trackerFrame or not contentFrame or not scrollFrame then
		return
	end
	local width = math.max(1, scrollFrame:GetWidth())
	contentFrame:SetWidth(width)

	local y = 0
	local view = trackerFrame.view
	if view then
		for index, recipeView in ipairs(view.recipes) do
			local block = recipeBlocks[index]
			if block then
				local height = HEADER_H + CRAFT_ROW_H + BLOCK_GAP
				if not recipeView.collapsed and not recipeView.done then
					height = height + #recipeView.reagents * MAT_H + MATS_BOTTOM
				end
				block:ClearAllPoints()
				block:SetPoint("TOPLEFT", contentFrame, "TOPLEFT", 0, -y)
				block:SetSize(width, height)
				y = y + height
			end
		end
	end

	contentFrame:SetHeight(math.max(1, y))
	scrollFrame:UpdateScrollChildRect()
end

-- Unknown names/icons picked up at add time are retried against live item data
-- once items finish loading, and patched back into saved data.
local function ResolveMissingNames(view)
	if not db or type(db.recipes) ~= "table" then
		return
	end
	for index, recipeView in ipairs(view.recipes) do
		local recipeEntry = db.recipes[index]
		if recipeEntry and recipeEntry.recipeID == recipeView.recipeID then
			-- A recipe whose name was not cached at add time keeps "Recipe <id>"
			-- until the output item loads, then take the real name.
			if recipeView.name == "Recipe " .. recipeView.recipeID
				and recipeView.outputItemID then
				local name = GetItemName(recipeView.outputItemID)
				if name then
					recipeView.name = name
					recipeEntry.name = name
				end
			end
			if not recipeView.icon and recipeView.outputItemID then
				local icon = GetItemIcon(recipeView.outputItemID)
				if icon then
					recipeView.icon = icon
					recipeEntry.icon = icon
				end
			end
			if type(recipeEntry.reagents) == "table" then
				for reagentIndex, reagentView in ipairs(recipeView.reagents) do
					local reagentEntry = recipeEntry.reagents[reagentIndex]
					if reagentEntry then
						if reagentView.name == Core.UNKNOWN_ITEM_NAME and reagentView.displayItemID then
							local liveName = GetItemName(reagentView.displayItemID)
							if liveName then
								reagentView.name = liveName
								reagentEntry.name = liveName
							end
						end
						if not reagentView.icon and reagentView.displayItemID then
							local liveIcon = GetItemIcon(reagentView.displayItemID)
							if liveIcon then
								reagentView.icon = liveIcon
								reagentEntry.icon = liveIcon
							end
						end
					end
				end
			end
		end
	end
end

function RefreshTracker()
	if not trackerFrame or not db then
		return
	end
	local view = Core.Summarize(db, GetItemCount, GetOutputCount)
	ResolveMissingNames(view)
	trackerFrame.view = view

	summaryText:SetText(view.summaryText)
	if view.allReady or view.allDone then
		SetColor(summaryText, COLOR_READY)
	else
		SetColor(summaryText, COLOR_SOFT_GOLD)
	end

	if view.recipeCount == 0 then
		scrollFrame:Hide()
		colHeader:Hide()
		emptyState:Show()
		for index = 1, #recipeBlocks do
			recipeBlocks[index]:Hide()
			recipeBlocks[index].divider:Hide()
		end
	else
		emptyState:Hide()
		colHeader:Show()
		scrollFrame:Show()
		for index, recipeView in ipairs(view.recipes) do
			local block = recipeBlocks[index]
			if not block then
				block = CreateRecipeBlock(contentFrame)
				recipeBlocks[index] = block
			end
			block.divider:SetShown(index > 1)
			UpdateRecipeBlock(block, recipeView)
		end
		for index = view.recipeCount + 1, #recipeBlocks do
			recipeBlocks[index]:Hide()
			recipeBlocks[index].divider:Hide()
		end
	end

	clearBtn:SetEnabled(view.recipeCount > 0)
	LayoutRecipeBlocks()
end

function ShowTracker()
	if not uiEnabled or not trackerFrame then
		return
	end
	if db then
		db.window.shown = true
	end
	trackerFrame:Show()
	RefreshTracker()
end

function HideTracker()
	if not trackerFrame then
		return
	end
	if db then
		db.window.shown = false
	end
	trackerFrame:Hide()
end

local function ShowClearConfirmation()
	if not db or #db.recipes == 0 then
		return
	end
	if type(StaticPopup_Show) == "function" then
		StaticPopup_Show(POPUP_CONFIRM_CLEAR)
	end
end

local function RegisterPopup()
	if type(StaticPopupDialogs) ~= "table" then
		return
	end
	StaticPopupDialogs[POPUP_CONFIRM_CLEAR] = {
		text = "Remove all tracked recipes?",
		button1 = YES,
		button2 = NO,
		OnAccept = function()
			if not db then
				return
			end
			Core.ClearRecipes(db)
			RefreshTracker()
		end,
		timeout = 0,
		whileDead = true,
		hideOnEscape = true,
		preferredIndex = 3,
	}
end

local function CreateTrackerFrame()
	if trackerFrame then
		return trackerFrame
	end
	local win = db.window

	local frame = CreateFrame("Frame", "SuppleCrafterFrame", UIParent, "BasicFrameTemplateWithInset")
	trackerFrame = frame
	frame:SetSize(win.width, win.height)
	frame:SetPoint(win.point, UIParent, win.relativePoint, win.x, win.y)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetClampedToScreen(true)
	frame:SetResizable(true)
	frame:SetResizeBounds(Core.MIN_WIDTH, Core.MIN_HEIGHT, Core.MAX_WIDTH, Core.MAX_HEIGHT)
	frame:Hide()

	if frame.TitleText then
		frame.TitleText:SetText(ADDON_NAME)
	end

	frame:SetScript("OnDragStart", function(self)
		if db.window.locked then
			return
		end
		self:StartMoving()
	end)
	frame:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		SaveWindowPosition()
	end)

	if frame.CloseButton then
		frame.CloseButton:HookScript("OnClick", function()
			HideTracker()
		end)
	end

	local panel = CreateFrame("Frame", nil, frame)
	panel:SetPoint("TOPLEFT", frame, "TOPLEFT", PANEL_LEFT, PANEL_TOP)
	panel:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", PANEL_RIGHT, PANEL_BOTTOM)

	summaryText = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	summaryText:SetPoint("TOPLEFT", panel, "TOPLEFT", 2, -SUMMARY_TOP)
	summaryText:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -2, -SUMMARY_TOP)
	summaryText:SetJustifyH("LEFT")
	summaryText:SetWordWrap(false)
	summaryText:SetText("No recipes tracked")
	SetColor(summaryText, COLOR_SOFT_GOLD)

	colHeader = CreateFrame("Frame", nil, panel)
	colHeader:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -COLHEAD_TOP)
	colHeader:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -SCROLLBAR_GUTTER, -COLHEAD_TOP)
	colHeader:SetHeight(COLHEAD_H)

	local matHead = colHeader:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	matHead:SetPoint("LEFT", colHeader, "LEFT", MAT_LEFT + 22, 0)
	matHead:SetJustifyH("LEFT")
	matHead:SetText("Material")
	SetColor(matHead, COLOR_MUTED)

	local pairHead = colHeader:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	pairHead:SetPoint("RIGHT", colHeader, "RIGHT", PAIR_RIGHT_OFFSET, 0)
	pairHead:SetJustifyH("RIGHT")
	pairHead:SetText("Bag / Bank")
	SetColor(pairHead, COLOR_MUTED)

	local needHead = colHeader:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	needHead:SetPoint("RIGHT", colHeader, "RIGHT", 0, 0)
	needHead:SetJustifyH("RIGHT")
	needHead:SetText("Need")
	SetColor(needHead, COLOR_MUTED)

	local headerLine = colHeader:CreateTexture(nil, "BORDER")
	headerLine:SetPoint("BOTTOMLEFT", colHeader, "BOTTOMLEFT", 0, 0)
	headerLine:SetPoint("BOTTOMRIGHT", colHeader, "BOTTOMRIGHT", 0, 0)
	headerLine:SetHeight(1)
	headerLine:SetColorTexture(0.78, 0.64, 0.29, 0.20)

	scrollFrame = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
	scrollFrame:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -SCROLL_TOP)
	scrollFrame:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -SCROLLBAR_GUTTER, SCROLL_BOTTOM)

	contentFrame = CreateFrame("Frame", nil, scrollFrame)
	contentFrame:SetSize(1, 1)
	scrollFrame:SetScrollChild(contentFrame)
	scrollFrame:HookScript("OnSizeChanged", function()
		if trackerFrame and trackerFrame.view then
			LayoutRecipeBlocks()
		end
	end)

	emptyState = CreateFrame("Frame", nil, panel)
	emptyState:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, SCROLL_TOP)
	emptyState:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", 0, SCROLL_BOTTOM)

	local emptyLead = emptyState:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	emptyLead:SetPoint("CENTER", emptyState, "CENTER", 0, 12)
	emptyLead:SetJustifyH("CENTER")
	emptyLead:SetText("Nothing tracked yet")
	SetColor(emptyLead, COLOR_SOFT_GOLD)

	local emptySub = emptyState:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	emptySub:SetPoint("TOP", emptyLead, "BOTTOM", 0, -6)
	emptySub:SetWidth(220)
	emptySub:SetJustifyH("CENTER")
	emptySub:SetWordWrap(true)
	emptySub:SetText("Open Professions, select a recipe, then click Add to Tracker.")
	SetColor(emptySub, COLOR_MUTED_LIGHT)
	emptyState:Hide()

	local footer = CreateFrame("Frame", nil, panel)
	footer:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 0, 0)
	footer:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", 0, 0)
	footer:SetHeight(FOOTER_H)

	local footerLine = footer:CreateTexture(nil, "BORDER")
	footerLine:SetPoint("TOPLEFT", footer, "TOPLEFT", 0, 0)
	footerLine:SetPoint("TOPRIGHT", footer, "TOPRIGHT", 0, 0)
	footerLine:SetHeight(1)
	footerLine:SetColorTexture(0.78, 0.64, 0.29, 0.20)

	lockCheck = CreateFrame("CheckButton", nil, footer, "CheckboxWithLabelTemplate")
	lockCheck:SetPoint("LEFT", footer, "LEFT", -2, -3)
	if lockCheck.Text then
		lockCheck.Text:SetText("Lock")
		SetColor(lockCheck.Text, COLOR_GOLD)
	end
	lockCheck:SetScript("OnClick", function(self)
		if not db then
			return
		end
		db.window.locked = self:GetChecked() and true or false
		PlaySoundKit("IG_MAINMENU_OPTION_CHECKBOX_ON")
		UpdateLockState()
	end)

	clearBtn = CreateFrame("Button", nil, footer, "UIPanelButtonTemplate")
	clearBtn:SetSize(78, 22)
	clearBtn:SetPoint("RIGHT", footer, "RIGHT", 0, -3)
	clearBtn:SetText("Clear list")
	clearBtn:SetScript("OnClick", ShowClearConfirmation)

	grip = CreateFrame("Button", nil, frame, "PanelResizeButtonTemplate")
	grip:SetSize(16, 16)
	grip:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -2, 2)
	if type(grip.Init) == "function" then
		grip:Init(frame, Core.MIN_WIDTH, Core.MIN_HEIGHT, Core.MAX_WIDTH, Core.MAX_HEIGHT)
	end
	-- LayoutRecipeBlocks runs from scrollFrame's OnSizeChanged hook, so no
	-- separate resizeCallback is needed here.
	grip.resizeStoppedCallback = function()
		SaveWindowPosition()
	end

	widgets.frame = frame
	widgets.panel = panel
	widgets.summary = summaryText
	widgets.colHeader = colHeader
	widgets.scrollFrame = scrollFrame
	widgets.content = contentFrame
	widgets.emptyState = emptyState
	widgets.clearBtn = clearBtn
	widgets.lockCheck = lockCheck
	widgets.grip = grip

	return frame
end

--------------------------------------------------------------------------------
-- Refresh coalescing
--------------------------------------------------------------------------------

local function RefreshTrackerIfShown()
	if trackerFrame and trackerFrame:IsShown() then
		RefreshTracker()
	end
end

local function ScheduleRefresh()
	if not trackerFrame then
		return
	end
	if refreshPending then
		return
	end
	refreshPending = true
	if type(C_Timer) == "table" and type(C_Timer.NewTimer) == "function" then
		refreshTimer = C_Timer.NewTimer(REFRESH_DELAY, function()
			refreshPending = false
			refreshTimer = nil
			RefreshTrackerIfShown()
		end)
	else
		refreshPending = false
		RefreshTrackerIfShown()
	end
end

--------------------------------------------------------------------------------
-- Professions window: "Add to Tracker" button
--------------------------------------------------------------------------------

local function GetRecipeSchematic(recipeID)
	if type(ProfessionsUtil) == "table" and type(ProfessionsUtil.GetRecipeSchematic) == "function" then
		local ok, schematic = pcall(ProfessionsUtil.GetRecipeSchematic, recipeID, false)
		if ok and type(schematic) == "table" then
			return schematic
		end
	end
	if type(C_TradeSkillUI) == "table" and type(C_TradeSkillUI.GetRecipeSchematic) == "function" then
		local ok, schematic = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeID, false)
		if ok and type(schematic) == "table" then
			return schematic
		end
	end
	return nil
end

-- Opens the native Professions window on a specific recipe so the player can
-- craft it directly from the tracker. Uses Blizzard's own helper first, with a
-- direct OpenTradeSkill + SelectRecipe fallback for clients without it.
function UI.OpenRecipeInProfessions(recipeID)
	if not recipeID then
		return false
	end
	if type(ProfessionsUtil) == "table" and type(ProfessionsUtil.OpenProfessionFrameToRecipe) == "function" then
		local ok, opened = pcall(ProfessionsUtil.OpenProfessionFrameToRecipe, recipeID)
		if ok and opened then
			return true
		end
	end
	if type(C_TradeSkillUI) == "table" then
		local lineOK, tradeSkillID
		if type(C_TradeSkillUI.GetTradeSkillLineForRecipe) == "function" then
			lineOK, tradeSkillID = pcall(C_TradeSkillUI.GetTradeSkillLineForRecipe, recipeID)
		end
		if lineOK and tradeSkillID and type(C_TradeSkillUI.OpenTradeSkill) == "function" then
			local openOK = pcall(C_TradeSkillUI.OpenTradeSkill, tradeSkillID)
			if openOK then
				local frame = type(ProfessionsFrame) == "table" and ProfessionsFrame or nil
				local page = frame and frame.CraftingPage
				if page and type(page.SelectRecipe) == "function" then
					local recipeInfo = type(C_TradeSkillUI.GetRecipeInfo) == "function"
						and C_TradeSkillUI.GetRecipeInfo(recipeID) or nil
					pcall(page.SelectRecipe, page, recipeInfo or { recipeID = recipeID })
				end
				return true
			end
		end
	end
	Print("Could not open this recipe in Professions. Learn it first.")
	return false
end

function ToggleTracker()
	if not uiEnabled or not trackerFrame then
		return
	end
	if trackerFrame:IsShown() then
		HideTracker()
	else
		ShowTracker()
	end
end

local function OnAddButtonClick()
	if not uiEnabled or not db then
		return
	end
	local form = schematicForm
	local recipeInfo = form and type(form.GetRecipeInfo) == "function" and form:GetRecipeInfo() or nil
	if type(recipeInfo) ~= "table" or recipeInfo.recipeID == nil then
		return
	end

	local schematic = GetRecipeSchematic(recipeInfo.recipeID)
	local data, reason = Core.BuildRecipeData(recipeInfo, schematic, ITEM_LOOKUP_OPTIONS)
	if not data then
		if reason == "no_reagents" then
			Print("This recipe has no trackable reagents.")
		else
			Print("Could not read this recipe's reagents.")
		end
		return
	end

	Core.AddRecipe(db, data)
	PlaySoundKit("UI_PROFESSION_TRACK_RECIPE_CHECKBOX")
	ShowTracker()
end

local function CanTrackRecipe(recipeInfo)
	if type(Professions) == "table" and type(Professions.CanTrackRecipe) == "function" then
		local ok, canTrack = pcall(Professions.CanTrackRecipe, recipeInfo)
		if ok then
			return canTrack == true
		end
	end
	return true
end

local function RefreshProfessionsButton()
	local button = addButton
	if not button then
		return
	end
	if not uiEnabled then
		button:Hide()
		return
	end
	local form = schematicForm
	if not form then
		button:Hide()
		return
	end
	local recipeInfo = type(form.GetRecipeInfo) == "function" and form:GetRecipeInfo() or nil
	local hasRecipe = type(recipeInfo) == "table" and recipeInfo.recipeID ~= nil
	local show
	if trackCheckbox then
		show = hasRecipe and trackCheckbox:IsShown() and CanTrackRecipe(recipeInfo)
	else
		show = hasRecipe and CanTrackRecipe(recipeInfo)
	end
	button:SetShown(show == true)
end

local function EnsureProfessionsButton()
	if addButton then
		RefreshProfessionsButton()
		return
	end
	if type(ProfessionsFrame) ~= "table" then
		return
	end
	local page = ProfessionsFrame.CraftingPage
	local form = type(page) == "table" and page.SchematicForm or nil
	if type(form) ~= "table" then
		return
	end

	schematicForm = form
	trackCheckbox = form.TrackRecipeCheckbox

	local button = CreateFrame("Button", "SuppleCrafterAddButton", form, "UIPanelButtonTemplate")
	button:SetSize(118, 22)
	if trackCheckbox then
		button:SetPoint("RIGHT", trackCheckbox, "LEFT", -10, 0)
	else
		button:SetPoint("BOTTOMRIGHT", form, "BOTTOMRIGHT", -190, 36)
	end
	button:SetText(TRACKER_BUTTON_TEXT)
	button:SetScript("OnClick", OnAddButtonClick)
	button:Hide()
	AttachTextTooltip(button, TOOLTIP_ADD_BUTTON, "ANCHOR_TOP")
	addButton = button
	widgets.addButton = button

	if trackCheckbox then
		trackCheckbox:HookScript("OnShow", function()
			RefreshProfessionsButton()
		end)
		trackCheckbox:HookScript("OnHide", function()
			RefreshProfessionsButton()
		end)
	end
	-- The window can be reopened with a different recipe selected while hidden.
	ProfessionsFrame:HookScript("OnShow", function()
		RefreshProfessionsButton()
	end)
	ProfessionsFrame:HookScript("OnHide", function()
		RefreshProfessionsButton()
	end)

	local function HookMethod(target, methodName)
		if type(target) == "table" and type(target[methodName]) == "function" then
			hooksecurefunc(target, methodName, function()
				RefreshProfessionsButton()
			end)
		end
	end
	HookMethod(page, "SelectRecipe")
	HookMethod(page, "Refresh")
	HookMethod(form, "Update")
	HookMethod(form, "Refresh")
	HookMethod(form, "Init")

	if type(EventRegistry) == "table" and type(EventRegistry.RegisterCallback) == "function" then
		professionsCallbackTarget = {}
		local events = {
			"Professions.RecipeSelected",
			"ProfessionsRecipeListMixin.Event.OnRecipeSelected",
			"Professions.ProfessionSelected",
			"Professions.CraftingDisplayRefresh",
			"ProfessionsFrame.Show",
			"ProfessionsFrame.Hide",
		}
		for _, eventName in ipairs(events) do
			EventRegistry:RegisterCallback(eventName, function()
				RefreshProfessionsButton()
			end, professionsCallbackTarget)
		end
	end

	RefreshProfessionsButton()
end

--------------------------------------------------------------------------------
-- Event handling
--------------------------------------------------------------------------------

local function OnPlayerLogin()
	if not db then
		LoadSavedData()
	end
	CreateTrackerFrame()
	ApplyWindowState()
	UpdateLockState()
	if db.window.shown then
		ShowTracker()
	else
		trackerFrame:Hide()
		RefreshTracker()
	end
	if not db.hintShown then
		db.hintShown = true
		Print("loaded. Type |cffffd100/sf|r to open, or |cffffd100/sc|r to toggle the tracker.")
	end
	EnsureProfessionsButton()
end

local INVENTORY_EVENTS = {
	"ITEM_COUNT_CHANGED",
	"ITEM_DATA_LOAD_RESULT",
	"BAG_UPDATE_DELAYED",
	"PLAYERBANKSLOTS_CHANGED",
	"BANK_TABS_CHANGED",
}

local OTHER_EVENTS = {
	"ADDON_LOADED",
	"PLAYER_LOGIN",
	"PLAYER_ENTERING_WORLD",
	"TRADE_SKILL_SHOW",
	"TRADE_SKILL_CLOSE",
	"TRADE_SKILL_LIST_UPDATE",
	"TRADE_SKILL_NAME_UPDATE",
}

local function RegisterEventSafe(frame, eventName)
	local ok = pcall(frame.RegisterEvent, frame, eventName)
	if not ok then
		-- The real client errors on unknown event names. Everything the addon
		-- registers was verified against the 1.60.1 API docs; if this ever
		-- fires, a name was mistyped and the event is silently dead otherwise.
		Print("could not register event " .. tostring(eventName))
	end
end

local function OnEvent(self, event, ...)
	if event == "ADDON_LOADED" then
		local loadedAddon = ...
		if loadedAddon == ADDON_NAME then
			LoadSavedData()
		elseif loadedAddon == "Blizzard_Professions" then
			EnsureProfessionsButton()
		end
	elseif event == "PLAYER_LOGIN" then
		OnPlayerLogin()
	elseif event == "PLAYER_ENTERING_WORLD" then
		if trackerFrame and trackerFrame:IsShown() then
			RefreshTracker()
		end
		RefreshProfessionsButton()
	elseif event == "TRADE_SKILL_SHOW" then
		EnsureProfessionsButton()
		RefreshProfessionsButton()
	elseif event == "TRADE_SKILL_CLOSE" or event == "TRADE_SKILL_LIST_UPDATE" or event == "TRADE_SKILL_NAME_UPDATE" then
		RefreshProfessionsButton()
	else
		ScheduleRefresh()
	end
end

local eventFrame = CreateFrame("Frame")
for _, eventName in ipairs(OTHER_EVENTS) do
	RegisterEventSafe(eventFrame, eventName)
end
for _, eventName in ipairs(INVENTORY_EVENTS) do
	RegisterEventSafe(eventFrame, eventName)
end
eventFrame:SetScript("OnEvent", OnEvent)

SLASH_SUPPLECRAFTER1 = "/sc"
SlashCmdList["SUPPLECRAFTER"] = function()
	ToggleTracker()
end

RegisterPopup()

--------------------------------------------------------------------------------
-- Exports for tests and debugging
--------------------------------------------------------------------------------

-- Adds a recipe from a SuppleForever plan at its target craft quantity.
-- `fallbackLines` are the plan's persisted reagent lines ({ itemID, name, qty }),
-- used when trade-skill data for that profession is not loaded this session.
function UI.AddFromPlan(recipeID, quantity, recipeInfo, fallbackLines)
	if not db then
		return nil
	end
	local info = recipeInfo or { recipeID = recipeID }
	local schematic = GetRecipeSchematic(recipeID)
	local data, reason = Core.BuildRecipeData(info, schematic, ITEM_LOOKUP_OPTIONS)
	if not data and type(fallbackLines) == "table" and #fallbackLines > 0 then
		local reagents = {}
		for _, line in ipairs(fallbackLines) do
			local itemID = tonumber(line.itemID)
			if itemID and itemID > 0 then
				local lineName = line.name
				if type(lineName) ~= "string" or lineName == "" then
					lineName = nil
				end
				reagents[#reagents + 1] = {
					name = lineName or GetItemName(itemID) or Core.UNKNOWN_ITEM_NAME,
					icon = GetItemIcon(itemID),
					quantity = Core.NormalizeQuantity(line.qty),
					itemIDs = { itemID },
				}
			end
		end
		if #reagents > 0 then
			data = {
				recipeID = recipeID,
				name = (type(info.name) == "string" and info.name ~= "")
					and info.name or ("Recipe " .. tostring(recipeID)),
				icon = info.icon or GetItemIcon(info.outputItemID),
				outputItemID = tonumber(info.outputItemID),
				reagents = reagents,
			}
		end
	end
	if not data then
		if reason == "no_reagents" then
			Print("This recipe has no trackable reagents.")
		else
			Print("Could not read this recipe's reagents.")
		end
		return nil
	end
	quantity = Core.NormalizeQuantity(quantity)
	if tonumber(recipeInfo and recipeInfo.targetCrafts) and tonumber(recipeInfo.targetCrafts) > Core.MAX_QUANTITY then
		Print("The plan asks for " .. tostring(recipeInfo.targetCrafts)
			.. " crafts; the tracker caps targets at " .. Core.MAX_QUANTITY .. ".")
	end
	Core.AddRecipe(db, data)
	Core.SetQuantity(db, recipeID, quantity)
	PlaySoundKit("UI_PROFESSION_TRACK_RECIPE_CHECKBOX")
	ShowTracker()
	local _, entry = Core.FindRecipe(db, recipeID)
	return entry
end

UI.RefreshTracker = RefreshTracker
UI.ShowTracker = ShowTracker
UI.HideTracker = HideTracker
UI.ToggleTracker = ToggleTracker
UI.EnsureProfessionsButton = EnsureProfessionsButton
UI.RefreshProfessionsButton = RefreshProfessionsButton
UI.OnAddButtonClick = OnAddButtonClick
UI.UpdateLockState = UpdateLockState
UI.SaveWindowPosition = SaveWindowPosition
UI.ApplyWindowState = ApplyWindowState
UI.ScheduleRefresh = ScheduleRefresh
UI.GetWidgets = function()
	return widgets
end
UI.GetRecipeBlocks = function()
	return recipeBlocks
end
UI.GetDB = function()
	return db
end

function UI.SetEnabled(enabled)
	uiEnabled = enabled and true or false
	if not uiEnabled then
		HideTracker()
		if addButton then
			addButton:Hide()
		end
	else
		RefreshProfessionsButton()
	end
end

function UI.IsEnabled()
	return uiEnabled
end
