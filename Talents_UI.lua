-- SuppleForever - Talents_UI.lua
-- Reads live talents from C_Traits / C_ClassTalents / C_Spell, draws the
-- talent planner window, and adds a Plan button to the Talents menu.
local _, root = ...
root.Talents = root.Talents or {}
local Talents = root.Talents
local Core = Talents.Core
local UI = {}
Talents.UI = UI

local unpack = unpack or (table and table.unpack)
local floor = math.floor
local max = math.max
local min = math.min

local FRAME_NAME = "SuppleTalentPlannerFrame"
local PLAN_BUTTON_NAME = "SuppleForeverTalentPlanButton"
local PLAN_BUTTON_ICON = "Interface\\Icons\\INV_Misc_Book_09"
local CONTENT_LEFT, CONTENT_RIGHT, CONTENT_TOP, CONTENT_BOTTOM = 16, -16, -34, 14
local OUTER_MARGIN = 16
local GAP = 10
local TOPBAR_H = 26
local FOOTER_H = 20
local NODE_SIZE = 40
local NODE_PITCH = 64
local VERT_PAD = 16
local TREE_HEADER_H = 48
local ROW_H = 20
local MAX_ROWS = Core.MAX_POINTS
-- Target full window size; capped to the viewport minus screen margins.
local TARGET_W, TARGET_H = 1400, 720
local FRAME_MARGIN = 32
local TREE_SHARE, SIDEBAR_SHARE = 0.27, 0.19
-- Leave room inside the sidebar for the 16px native scrollbar plus its 18px
-- up/down buttons, then leave a further gap before the sidebar's own border.
local SCROLL_RIGHT_PAD = -38
local SCROLL_BAR_X = -34

local FRAME_W, FRAME_H, CONTENT_W, CONTENT_H, BODY_H
local SIDEBAR_W, REMAINING_W, TREE_W, SCROLL_W

-- Fixed outer margin and 10px gaps; the remaining width is split 27% per tree
-- and 19% for Plan Order. Every section is derived from the outer frame.
local function ComputeLayout()
	local parentW = type(UIParent) == "table" and UIParent:GetWidth() or 1280
	local parentH = type(UIParent) == "table" and UIParent:GetHeight() or 800
	FRAME_W = min(TARGET_W, max(920, floor(parentW - 2 * FRAME_MARGIN)))
	FRAME_H = min(TARGET_H, max(540, floor(parentH - 2 * FRAME_MARGIN)))
	CONTENT_W = FRAME_W - 2 * OUTER_MARGIN
	CONTENT_H = FRAME_H - math.abs(CONTENT_TOP) - CONTENT_BOTTOM
	BODY_H = CONTENT_H - TOPBAR_H - 8 - FOOTER_H - 6
	REMAINING_W = CONTENT_W - 3 * GAP
	TREE_W = floor(REMAINING_W * TREE_SHARE)
	SIDEBAR_W = CONTENT_W - 3 * GAP - 3 * TREE_W
	SCROLL_W = SIDEBAR_W - 8 + SCROLL_RIGHT_PAD - 4
end
UI.ComputeLayout = ComputeLayout

-- Native talent button art from Blizzard_SharedTalentUI/TalentButtonArt.xml.
local ATLAS_SHADOW = "talents-node-square-shadow"
local ATLAS_GRAY = "talents-node-square-gray"
local ATLAS_GREEN = "talents-node-square-green"
local ATLAS_YELLOW = "talents-node-square-yellow"
local ATLAS_CIRCLE_BORDER = "talents-node-circle-yellow"
local ATLAS_CIRCLE_MASK = "talents-node-circle-mask"
local ATLAS_GLOW = "talents-node-square-greenglow"

local DEFAULT_STATUS = "Left-click a talent to add its next rank. Right-click a talent to remove a rank. Max 51 points."

local COLOR = {
	panel = { 0.086, 0.078, 0.071, 1 },
	panelDark = { 0.055, 0.051, 0.047, 1 },
	gold = { 1, 0.82, 0, 1 },
	muted = { 0.659, 0.6, 0.498, 1 },
	white = { 1, 1, 1, 1 },
	green = { 0.22, 0.878, 0.298, 1 },
	next = { 0.28, 0.62, 1, 1 },
	softGreen = { 0.45, 0.85, 0.55, 1 },
	red = { 1, 0.42, 0.36, 1 },
	bronze = { 0.3, 0.235, 0.12, 1 },
	bronzeDim = { 0.22, 0.175, 0.1, 1 },
	selectedRow = { 0.22, 0.196, 0.06, 0.85 },
	nodeBorder = { 0.42, 0.42, 0.42, 1 },
	nodeBorderDim = { 0.22, 0.22, 0.22, 1 },
	nodePlanned = { 0.25, 0.8, 0.35, 1 },
	nodeNext = { 1, 0.82, 0, 1 },
	rankMuted = { 0.68, 0.68, 0.68, 1 },
	rowLearned = { 0.55, 0.72, 0.58, 1 },
}

local SPEC_BY_CLASS = {
	MAGE = 1482,
	DRUID = 1484,
	HUNTER = 1485,
	PALADIN = 1486,
	PRIEST = 1487,
	ROGUE = 1488,
	SHAMAN = 1489,
	WARLOCK = 1490,
	WARRIOR = 1491,
}

local plannerEnabled = true

local state = {
	model = nil,
	key = nil,
	plan = {},
	learned = {},
	nextPick = nil,
	status = nil,
	statusError = false,
	lastError = nil,
	classToken = nil,
}
local widgets = nil

local function Call(fn, ...)
	if type(fn) ~= "function" then
		return false
	end
	return pcall(fn, ...)
end

local function First(fn, ...)
	local ok, result = Call(fn, ...)
	if ok then
		return result
	end
	return nil
end

local function GetViewConfigID()
	local constants = Constants
	local traitConsts = type(constants) == "table" and constants.TraitConsts
	local value = type(traitConsts) == "table" and traitConsts.VIEW_TRAIT_CONFIG_ID
	return tonumber(value) or -3
end

local function GetPlayerClassToken()
	local ok, _, token = Call(UnitClass, "player")
	if ok and type(token) == "string" and token ~= "" then
		return token
	end
	return nil
end

local function GetMaxLevel()
	return tonumber(First(GetMaxLevelForPlayerExpansion)) or 60
end

local function GetSpecID(classToken)
	if type(PlayerUtil) == "table" then
		local specID = First(PlayerUtil.GetCurrentSpecID)
		if specID then
			return specID
		end
	end
	return SPEC_BY_CLASS[classToken]
end

-- Reads the tree from an empty view loadout when possible: on the player's own
-- config, "spend N points" conditions report only the points still missing
-- instead of the full tier requirement. Falls back to the active config.
function UI.GetConfigAndTree()
	local classToken = GetPlayerClassToken()
	local specID = GetSpecID(classToken)
	if specID and type(C_ClassTalents) == "table" then
		local ok = Call(C_ClassTalents.InitializeViewLoadout, specID, GetMaxLevel())
		if ok then
			local treeOK, treeID = Call(C_ClassTalents.GetTraitTreeForSpec, specID)
			if treeOK and treeID then
				return GetViewConfigID(), treeID
			end
		end
	end
	if type(C_ClassTalents) == "table" then
		local activeID = First(C_ClassTalents.GetActiveConfigID)
		if activeID and type(C_Traits) == "table" then
			local info = First(C_Traits.GetConfigInfo, activeID)
			local treeID = info and info.treeIDs and info.treeIDs[1]
			if treeID then
				return activeID, treeID
			end
		end
	end
	return nil, nil
end

local function MakeSource(configID, treeID)
	local traits = type(C_Traits) == "table" and C_Traits or nil
	local spells = type(C_Spell) == "table" and C_Spell or nil
	return {
		configID = configID,
		treeID = treeID,
		GetGroupDisplayInfoByTreeID = function(id)
			return First(traits and traits.GetGroupDisplayInfoByTreeID, id)
		end,
		GetGroupCurrencyInfo = function(config, groupIDs)
			return First(traits and traits.GetGroupCurrencyInfo, config, groupIDs)
		end,
		GetTreeNodes = function(id)
			return First(traits and traits.GetTreeNodes, id)
		end,
		GetNodeInfo = function(config, nodeID)
			return First(traits and traits.GetNodeInfo, config, nodeID)
		end,
		GetEntryInfo = function(config, entryID)
			return First(traits and traits.GetEntryInfo, config, entryID)
		end,
		GetDefinitionInfo = function(definitionID)
			return First(traits and traits.GetDefinitionInfo, definitionID)
		end,
		GetConditionInfo = function(config, condID)
			return First(traits and traits.GetConditionInfo, config, condID)
		end,
		GetSpellName = function(spellID)
			return First(spells and spells.GetSpellName, spellID)
		end,
		GetSpellTexture = function(spellID)
			return First(spells and spells.GetSpellTexture, spellID)
		end,
	}
end

function UI.ReadModel()
	local configID, treeID = UI.GetConfigAndTree()
	if not configID or not treeID then
		return nil, "no_config"
	end
	return Core.BuildModel(MakeSource(configID, treeID))
end

function UI.GetNodeDescription(node, rank)
	if type(node) ~= "table" then
		return nil
	end
	if node.entryID and rank and rank > 0 and type(C_Traits) == "table" then
		local ok, text = Call(C_Traits.GetTraitDescription, node.entryID, rank)
		if ok and type(text) == "string" and text ~= "" then
			return text
		end
	end
	if node.spellID and type(C_Spell) == "table" then
		local ok, text = Call(C_Spell.GetSpellDescription, node.spellID)
		if ok and type(text) == "string" and text ~= "" then
			return text
		end
	end
	return nil
end

local function ReadLearned(model)
	local learned = {}
	if not model or type(C_ClassTalents) ~= "table" or type(C_Traits) ~= "table" then
		return learned
	end
	local activeID = First(C_ClassTalents.GetActiveConfigID)
	if not activeID then
		return learned
	end
	for nodeID, node in pairs(model.nodes) do
		local info = First(C_Traits.GetNodeInfo, activeID, nodeID)
		if info then
			local rank = tonumber(info.activeRank) or 0
			if rank == 0 then
				rank = tonumber(info.ranksPurchased) or 0
			end
			if rank == 0 then
				rank = tonumber(info.currentRank) or 0
			end
			if rank > node.maxRank then
				rank = node.maxRank
			end
			if rank > 0 then
				learned[nodeID] = rank
			end
		end
	end
	return learned
end

local function GetDB()
	if type(SuppleTalentDB) ~= "table" then
		SuppleTalentDB = {}
	end
	local db = SuppleTalentDB
	if type(db.plans) ~= "table" then
		db.plans = {}
	end
	if type(db.version) ~= "number" then
		db.version = 1
	end
	return db
end

local function GetPlanKey(classToken, model)
	if not model or not model.treeID then
		return nil
	end
	return tostring(classToken or "UNKNOWN") .. ":" .. tostring(model.treeID)
end

local function SavePlan()
	if not state.key then
		return
	end
	local db = GetDB()
	if #state.plan > 0 then
		db.plans[state.key] = Core.CopyPlan(state.plan)
	else
		db.plans[state.key] = nil
	end
end

--------------------------------------------------------------------------------
-- UI helpers
--------------------------------------------------------------------------------

local function SetColor(texture, color)
	texture:SetColorTexture(unpack(color))
end

local function SetAtlas(texture, atlas)
	local ok = pcall(texture.SetAtlas, texture, atlas, true)
	if ok then
		return true
	end
	return false
end

local function SetBorder(button, atlas, color)
	SetAtlas(button.border, atlas)
	button.border:SetVertexColor(unpack(color or COLOR.white))
end

local function CreateFont(parent, template, text, color, wordWrap)
	local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontNormal")
	if text then
		fs:SetText(text)
	end
	if color then
		fs:SetTextColor(unpack(color))
	end
	fs:SetWordWrap(wordWrap and true or false)
	return fs
end

local function CreatePanel(parent, bgColor, borderColor)
	local panel = CreateFrame("Frame", nil, parent)
	local bg = panel:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(panel)
	SetColor(bg, bgColor or COLOR.panelDark)
	local border = borderColor or COLOR.bronzeDim
	local top = panel:CreateTexture(nil, "BORDER")
	SetColor(top, border)
	top:SetHeight(1)
	top:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
	top:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, 0)
	local bottom = panel:CreateTexture(nil, "BORDER")
	SetColor(bottom, border)
	bottom:SetHeight(1)
	bottom:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 0, 0)
	bottom:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", 0, 0)
	local left = panel:CreateTexture(nil, "BORDER")
	SetColor(left, border)
	left:SetWidth(1)
	left:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
	left:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 0, 0)
	local right = panel:CreateTexture(nil, "BORDER")
	SetColor(right, border)
	right:SetWidth(1)
	right:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, 0)
	right:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", 0, 0)
	panel.bg = bg
	return panel
end

local function AddSeparator(parent, y, width)
	local line = parent:CreateTexture(nil, "ARTWORK")
	SetColor(line, COLOR.bronzeDim)
	line:SetHeight(1)
	line:SetWidth(width)
	line:SetPoint("TOPLEFT", parent, "TOPLEFT", 12, y)
	return line
end

local function NodeName(nodeID)
	local model = state.model
	local node = model and model.nodes and model.nodes[nodeID]
	return node and node.name or ("Node " .. tostring(nodeID))
end

local function ShowNodeTooltip(owner, nodeID, anchor)
	if type(GameTooltip) ~= "table" or not state.model then
		return
	end
	local node = state.model.nodes[nodeID]
	if not node then
		return
	end
	local tree = state.model.trees[node.treeIndex]
	local planned = Core.PlannedRank(state.plan, nodeID)
	local learned = state.learned[nodeID] or 0
	GameTooltip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
	GameTooltip:AddLine(node.name, 1, 1, 1)
	GameTooltip:AddLine(("Planned rank: %d/%d"):format(planned, node.maxRank), 1, 0.82, 0)
	if learned > 0 then
		GameTooltip:AddLine(("Learned in game: %d/%d"):format(learned, node.maxRank), 0.3, 0.9, 0.3)
	end
	GameTooltip:AddLine(("%s - row %d, column %d"):format(tree and tree.name or "Tree", node.row, node.column), 0.7, 0.7, 0.7)
	local tier = Core.GetTierRequirement(node)
	if tier > 0 then
		GameTooltip:AddLine(("Requires %d points in %s"):format(tier, tree and tree.name or "this tree"), 1, 1, 1)
	end
	for _, req in ipairs(node.prereqs or {}) do
		local source = state.model.nodes[req.nodeID]
		local sourceName = source and source.name or ("Node " .. tostring(req.nodeID))
		if (req.ranks or 1) > 1 then
			GameTooltip:AddLine(("Requires %s (%d points)"):format(sourceName, req.ranks), 1, 1, 1)
		else
			GameTooltip:AddLine(("Requires %s"):format(sourceName), 1, 1, 1)
		end
	end
	local description = UI.GetNodeDescription(node, max(planned, 1))
	if description then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(description, 1, 0.82, 0, true)
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine("Left-click: add next rank. Right-click: remove a rank.", 0.65, 0.6, 0.5)
	GameTooltip:Show()
end

local function HideTooltip()
	if type(GameTooltip) == "table" then
		GameTooltip:Hide()
	end
end

local function CreateNodeButton(parent, node)
	local button = CreateFrame("Button", nil, parent)
	button:SetSize(NODE_SIZE, NODE_SIZE)
	button:EnableMouse(true)
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")

	local shadow = button:CreateTexture(nil, "BACKGROUND")
	shadow:SetSize(48, 48)
	shadow:SetPoint("CENTER", button, "CENTER")
	SetAtlas(shadow, ATLAS_SHADOW)

	local icon = button:CreateTexture(nil, "BORDER")
	icon:SetSize(36, 36)
	icon:SetPoint("CENTER", button, "CENTER")
	icon:SetTexture(node.icon or Core.FALLBACK_ICON)

	local disabledOverlay = button:CreateTexture(nil, "BORDER", nil, 1)
	disabledOverlay:SetSize(36, 36)
	disabledOverlay:SetPoint("CENTER", button, "CENTER")
	SetColor(disabledOverlay, { 0, 0, 0, 0.45 })
	disabledOverlay:Hide()

	local border = button:CreateTexture(nil, "ARTWORK")
	border:SetSize(46, 46)
	border:SetPoint("CENTER", button, "CENTER")
	SetAtlas(border, ATLAS_GRAY)

	local nextLabel = CreateFont(button, "GameFontNormalSmall", "Next", COLOR.next)
	nextLabel:SetPoint("TOP", button, "TOP", 0, -1)
	nextLabel:SetShadowColor(0, 0, 0, 1)
	nextLabel:SetShadowOffset(0, -1)
	nextLabel:Hide()

	local rankText = CreateFont(button, "SystemFont16_Shadow_ThickOutline", "", COLOR.gold)
	rankText:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 6, 2)
	rankText:SetJustifyH("RIGHT")
	rankText:SetShadowColor(0, 0, 0, 1)
	rankText:SetShadowOffset(0, -1)

	button.nodeID = node.id
	button.node = node
	button.shadow = shadow
	button.disabledOverlay = disabledOverlay
	button.border = border
	button.icon = icon
	button.nextLabel = nextLabel
	button.rankText = rankText

	button:SetScript("OnClick", function(self, mouseButton)
		if mouseButton == "RightButton" then
			UI.RemoveRank(self.nodeID)
		else
			UI.AddRank(self.nodeID)
		end
	end)
	button:SetScript("OnEnter", function(self)
		ShowNodeTooltip(self, self.nodeID, "ANCHOR_RIGHT")
	end)
	button:SetScript("OnLeave", HideTooltip)
	return button
end

local function CreateSidebarRow(parent, index)
	local row = CreateFrame("Frame", nil, parent)
	row:SetSize(SCROLL_W, ROW_H)
	row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(index - 1) * ROW_H)
	row:EnableMouse(true)

	local highlight = row:CreateTexture(nil, "BACKGROUND")
	highlight:SetAllPoints(row)
	SetColor(highlight, COLOR.selectedRow)
	highlight:Hide()

	local indexText = CreateFont(row, "GameFontNormalSmall", tostring(index), COLOR.muted)
	indexText:SetPoint("LEFT", row, "LEFT", 2, 0)
	indexText:SetWidth(20)
	indexText:SetJustifyH("RIGHT")

	local icon = row:CreateTexture(nil, "ARTWORK")
	icon:SetSize(16, 16)
	icon:SetPoint("LEFT", row, "LEFT", 27, 0)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

	local nameText = CreateFont(row, "GameFontHighlightSmall", "", COLOR.white)
	nameText:SetPoint("LEFT", row, "LEFT", 47, 0)
	nameText:SetWidth(SCROLL_W - 47 - 38)

	local rankText = CreateFont(row, "GameFontNormalSmall", "", COLOR.gold)
	rankText:SetPoint("RIGHT", row, "RIGHT", -2, 0)
	rankText:SetWidth(34)
	rankText:SetJustifyH("RIGHT")

	row.rowIndex = index
	row.highlight = highlight
	row.indexText = indexText
	row.icon = icon
	row.nameText = nameText
	row.rankText = rankText
	row.nodeID = nil

	row:SetScript("OnEnter", function(self)
		if self.nodeID then
			ShowNodeTooltip(self, self.nodeID, "ANCHOR_LEFT")
		end
	end)
	row:SetScript("OnLeave", HideTooltip)
	row:Hide()
	return row
end

--------------------------------------------------------------------------------
-- Frame construction
--------------------------------------------------------------------------------

local EnsureTreePanels
local ApplyStatus

local function EnsureSidebarRow(index)
	local sidebar = widgets.sidebar
	local row = sidebar.rows[index]
	if not row then
		row = CreateSidebarRow(sidebar.scrollChild, index)
		sidebar.rows[index] = row
	end
	return row
end

local function buildFrame()
	ComputeLayout()
	local ok, f = pcall(CreateFrame, "Frame", FRAME_NAME, UIParent, "BasicFrameTemplateWithInset")
	if not ok or type(f) ~= "table" then
		f = CreateFrame("Frame", FRAME_NAME, UIParent)
	end
	widgets = {
		frame = f,
		treePanels = {},
		sidebar = { rows = {} },
	}
	f:SetSize(FRAME_W, FRAME_H)
	f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
	f:SetToplevel(true)
	f:EnableMouse(true)
	f:SetMovable(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function(self)
		self:StartMoving()
	end)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
	end)
	f:SetScript("OnHide", HideTooltip)
	f:SetClampedToScreen(true)
	if f.TitleText then
		f.TitleText:SetText("Talent Planner")
	end
	if f.InsetBg then
		pcall(f.InsetBg.SetDrawLayer, f.InsetBg, "BACKGROUND")
	end
	if type(UISpecialFrames) == "table" then
		local listed = false
		for _, name in ipairs(UISpecialFrames) do
			if name == FRAME_NAME then
				listed = true
				break
			end
		end
		if not listed then
			UISpecialFrames[#UISpecialFrames + 1] = FRAME_NAME
		end
	end

	local content = CreateFrame("Frame", nil, f)
	content:SetPoint("TOPLEFT", f, "TOPLEFT", CONTENT_LEFT, CONTENT_TOP)
	content:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", CONTENT_RIGHT, CONTENT_BOTTOM)
	widgets.content = content

	-- Top bar: totals, next pick, undo/clear.
	local topBar = CreateFrame("Frame", nil, content)
	topBar:SetSize(CONTENT_W, TOPBAR_H)
	topBar:SetPoint("TOPLEFT", content, "TOPLEFT", 0, 0)
	widgets.topBar = topBar

	widgets.pointsText = CreateFont(topBar, "GameFontNormalLarge", "Planned: 0 / 51", COLOR.gold)
	widgets.pointsText:SetPoint("LEFT", topBar, "LEFT", 0, 0)

	widgets.learnedText = CreateFont(topBar, "GameFontNormal", "Learned: 0 / 0", COLOR.muted)
	widgets.learnedText:SetPoint("LEFT", widgets.pointsText, "RIGHT", 18, 0)

	widgets.nextText = CreateFont(topBar, "GameFontNormal", "No talents planned yet", COLOR.muted)
	widgets.nextText:SetPoint("LEFT", widgets.learnedText, "RIGHT", 24, 0)

	local clearButton = CreateFrame("Button", nil, topBar, "UIPanelButtonTemplate")
	clearButton:SetSize(84, 22)
	clearButton:SetText("Clear")
	clearButton:SetPoint("RIGHT", topBar, "RIGHT", 0, 0)
	clearButton:SetScript("OnClick", function()
		UI.Clear()
	end)
	clearButton:SetScript("OnEnter", function(self)
		if type(GameTooltip) == "table" then
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:AddLine("Clear Plan")
			GameTooltip:AddLine("Removes every planned talent point.", 1, 1, 1, true)
			GameTooltip:Show()
		end
	end)
	clearButton:SetScript("OnLeave", HideTooltip)
	widgets.clearButton = clearButton

	local undoButton = CreateFrame("Button", nil, topBar, "UIPanelButtonTemplate")
	undoButton:SetSize(84, 22)
	undoButton:SetText("Undo")
	undoButton:SetPoint("RIGHT", clearButton, "LEFT", -8, 0)
	undoButton:SetScript("OnClick", function()
		UI.Undo()
	end)
	undoButton:SetScript("OnEnter", function(self)
		if type(GameTooltip) == "table" then
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:AddLine("Undo Last Pick")
			GameTooltip:AddLine("Removes the last talent point added to the plan.", 1, 1, 1, true)
			GameTooltip:Show()
		end
	end)
	undoButton:SetScript("OnLeave", HideTooltip)
	widgets.undoButton = undoButton

	-- Body: three talent tree panels on the left, plan order on the right.
	local body = CreateFrame("Frame", nil, content)
	body:SetSize(CONTENT_W, BODY_H)
	body:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(TOPBAR_H + 8))
	widgets.body = body

	local sidebar = CreatePanel(body, COLOR.panel, COLOR.bronzeDim)
	sidebar:SetSize(SIDEBAR_W, BODY_H)
	sidebar:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, 0)
	widgets.sidebar.panel = sidebar

	local sidebarTitle = CreateFont(sidebar, "GameFontNormal", "Plan Order", COLOR.gold)
	sidebarTitle:SetPoint("TOPLEFT", sidebar, "TOPLEFT", 12, -10)
	widgets.sidebar.title = sidebarTitle

	widgets.sidebar.countText = CreateFont(sidebar, "GameFontNormalSmall", "0 picks", COLOR.muted)
	widgets.sidebar.countText:SetPoint("TOPRIGHT", sidebar, "TOPRIGHT", -12, -13)
	widgets.sidebar.countText:SetJustifyH("RIGHT")

	local sidebarLine = sidebar:CreateTexture(nil, "ARTWORK")
	SetColor(sidebarLine, COLOR.bronzeDim)
	sidebarLine:SetHeight(1)
	sidebarLine:SetWidth(SIDEBAR_W - 20)
	sidebarLine:SetPoint("TOPLEFT", sidebar, "TOPLEFT", 10, -32)

	local scrollFrame = CreateFrame("ScrollFrame", nil, sidebar, "UIPanelScrollFrameTemplate")
	scrollFrame:SetPoint("TOPLEFT", sidebar, "TOPLEFT", 8, -38)
	scrollFrame:SetPoint("BOTTOMRIGHT", sidebar, "BOTTOMRIGHT", SCROLL_RIGHT_PAD, 10)
	-- Pin the native scrollbar itself inside the sidebar so its up/down buttons
	-- cannot spill past the sidebar or window border at any UI scale.
	if scrollFrame.ScrollBar then
		scrollFrame.ScrollBar:ClearAllPoints()
		scrollFrame.ScrollBar:SetPoint("TOPLEFT", sidebar, "TOPRIGHT", SCROLL_BAR_X, -44)
		scrollFrame.ScrollBar:SetPoint("BOTTOMLEFT", sidebar, "BOTTOMRIGHT", SCROLL_BAR_X, 26)
	end
	local scrollChild = CreateFrame("Frame", nil, scrollFrame)
	scrollChild:SetSize(SCROLL_W, 1)
	scrollFrame:SetScrollChild(scrollChild)
	widgets.sidebar.scrollFrame = scrollFrame
	widgets.sidebar.scrollChild = scrollChild

	local emptyText = CreateFont(scrollChild, "GameFontHighlightSmall",
		"No talents planned yet.\nClick a talent to add it in order.", COLOR.muted, true)
	emptyText:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 4, -4)
	emptyText:SetWidth(SCROLL_W - 8)
	emptyText:SetJustifyH("LEFT")
	widgets.sidebar.emptyText = emptyText

	widgets.dataErrorText = CreateFont(body, "GameFontHighlight",
		"Talent data is not available yet.\nOpen the Talents menu and try again.", COLOR.muted, true)
	widgets.dataErrorText:SetPoint("CENTER", body, "CENTER", -((SIDEBAR_W + GAP) / 2), 0)
	widgets.dataErrorText:SetWidth(TREE_W * 3 + 2 * GAP)
	widgets.dataErrorText:SetJustifyH("CENTER")
	widgets.dataErrorText:Hide()

	widgets.statusText = CreateFont(content, "GameFontNormalSmall", DEFAULT_STATUS, COLOR.muted)
	widgets.statusText:SetPoint("BOTTOMLEFT", content, "BOTTOMLEFT", 0, 0)
	widgets.statusText:SetWidth(CONTENT_W)
	widgets.statusText:SetJustifyH("LEFT")

	f:Hide()
	return f
end

EnsureTreePanels = function()
	if widgets.builtModel == state.model and state.model ~= nil then
		return
	end
	if widgets.treePanels then
		for _, treePanel in ipairs(widgets.treePanels) do
			treePanel.panel:Hide()
		end
	end
	widgets.treePanels = {}
	widgets.builtModel = state.model
	local model = state.model
	if not model then
		return
	end
	local body = widgets.body
	for index, tree in ipairs(model.trees) do
		local panel = CreatePanel(body, COLOR.panelDark, COLOR.bronzeDim)
		panel:SetSize(TREE_W, BODY_H)
		panel:SetPoint("TOPLEFT", body, "TOPLEFT", (index - 1) * (TREE_W + GAP), 0)

		local iconBorder = panel:CreateTexture(nil, "BACKGROUND")
		iconBorder:SetSize(46, 46)
		iconBorder:SetPoint("CENTER", panel, "TOPLEFT", 34, -26)
		SetAtlas(iconBorder, ATLAS_CIRCLE_BORDER)

		local icon = panel:CreateTexture(nil, "ARTWORK")
		icon:SetSize(34, 34)
		icon:SetPoint("CENTER", iconBorder, "CENTER")
		icon:SetTexture(tree.icon or Core.FALLBACK_ICON)
		if type(panel.CreateMaskTexture) == "function" then
			local mask = panel:CreateMaskTexture()
			mask:SetSize(34, 34)
			mask:SetPoint("CENTER", icon, "CENTER")
			local ok = pcall(mask.SetAtlas, mask, ATLAS_CIRCLE_MASK, true)
			if ok and type(icon.AddMaskTexture) == "function" then
				icon:AddMaskTexture(mask)
			end
		end

		local nameText = CreateFont(panel, "GameFontNormal", tree.name, COLOR.gold)
		nameText:SetPoint("TOPLEFT", panel, "TOPLEFT", 64, -14)
		nameText:SetWidth(TREE_W - 64 - 62)

		local pointsText = CreateFont(panel, "GameFontNormal", "0/51", COLOR.muted)
		pointsText:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -12, -14)
		pointsText:SetWidth(52)
		pointsText:SetJustifyH("RIGHT")

		AddSeparator(panel, -TREE_HEADER_H, TREE_W - 20)

		local maxCol, maxRow = 1, 1
		for _, node in ipairs(tree.nodeList) do
			if node.column > maxCol then maxCol = node.column end
			if node.row > maxRow then maxRow = node.row end
		end
		-- Tile spacing is also the horizontal padding inside the tree section:
		-- (maxCol - 1) * pitch + NODE_SIZE + 2 * pitch <= TREE_W.
		local colPitch = NODE_PITCH
		if maxCol > 1 then
			colPitch = min(NODE_PITCH, floor((TREE_W - NODE_SIZE) / (maxCol + 1)))
		end
		local padX = colPitch
		local usableH = BODY_H - TREE_HEADER_H - 2 * VERT_PAD
		local rowPitch = colPitch
		if maxRow > 1 then
			rowPitch = min(rowPitch, floor((usableH - NODE_SIZE) / (maxRow - 1)))
		end
		local gridW = NODE_SIZE + (maxCol - 1) * colPitch
		local gridH = NODE_SIZE + (maxRow - 1) * rowPitch
		local startX = padX + max(0, floor((TREE_W - 2 * padX - gridW) / 2))
		local startY = TREE_HEADER_H + VERT_PAD + max(0, floor((usableH - gridH) / 2))

		local buttons = {}
		for _, node in ipairs(tree.nodeList) do
			local button = CreateNodeButton(panel, node)
			local x = startX + (node.column - 1) * colPitch
			local y = -(startY + (node.row - 1) * rowPitch)
			button:SetPoint("TOPLEFT", panel, "TOPLEFT", x, y)
			buttons[node.id] = button
		end

		widgets.treePanels[index] = {
			panel = panel,
			icon = icon,
			nameText = nameText,
			pointsText = pointsText,
			buttons = buttons,
			colPitch = colPitch,
			rowPitch = rowPitch,
			padX = padX,
			maxCol = maxCol,
			maxRow = maxRow,
		}
	end
end

local function UpdateSidebar(total, nodeCounts, nextPick)
	local sidebar = widgets.sidebar
	local plan = state.plan
	local learned = state.learned
	sidebar.emptyText:SetShown(#plan == 0)
	sidebar.countText:SetText(#plan == 1 and "1 pick" or tostring(#plan) .. " picks")
	sidebar.countText:SetTextColor(unpack(#plan > 0 and COLOR.gold or COLOR.muted))

	local seen = {}
	local nextIndex = nextPick and nextPick.index or nil
	for index = 1, #plan do
		local nodeID = plan[index]
		local node = state.model.nodes[nodeID]
		seen[nodeID] = (seen[nodeID] or 0) + 1
		local row = EnsureSidebarRow(index)
		if node then
			local rank = seen[nodeID]
			local isNext = nextIndex == index
			local isLearned = (learned[nodeID] or 0) >= rank
			row.nodeID = nodeID
			row.icon:SetTexture(node.icon or Core.FALLBACK_ICON)
			row.indexText:SetText(tostring(index))
			row.nameText:SetText(node.name)
			row.rankText:SetText(rank .. "/" .. tostring(node.maxRank))
			if isNext then
				row.highlight:Show()
				row.indexText:SetTextColor(unpack(COLOR.gold))
				row.nameText:SetTextColor(unpack(COLOR.gold))
				row.rankText:SetTextColor(unpack(COLOR.gold))
				row:SetAlpha(1)
			elseif isLearned then
				row.highlight:Hide()
				row.indexText:SetTextColor(unpack(COLOR.rowLearned))
				row.nameText:SetTextColor(unpack(COLOR.rowLearned))
				row.rankText:SetTextColor(unpack(COLOR.rowLearned))
				row:SetAlpha(0.75)
			else
				row.highlight:Hide()
				row.indexText:SetTextColor(unpack(COLOR.muted))
				row.nameText:SetTextColor(unpack(COLOR.white))
				row.rankText:SetTextColor(unpack(COLOR.gold))
				row:SetAlpha(1)
			end
			row:Show()
		else
			row:Hide()
		end
	end
	for index = #plan + 1, MAX_ROWS do
		local row = sidebar.rows[index]
		if row then
			row:Hide()
			row.nodeID = nil
		end
	end
	sidebar.scrollChild:SetHeight(max(1, #plan * ROW_H))
	if type(sidebar.scrollFrame.UpdateScrollChildRect) == "function" then
		sidebar.scrollFrame:UpdateScrollChildRect()
	end
end

local function UpdateTopBar(total, nodeCounts, nextPick)
	local maxPoints = Core.MAX_POINTS
	widgets.pointsText:SetText(("Planned: %d / %d"):format(total, maxPoints))
	if total >= maxPoints then
		widgets.pointsText:SetTextColor(unpack(COLOR.green))
	else
		widgets.pointsText:SetTextColor(unpack(COLOR.gold))
	end
	local learnedCount = Core.CountLearnedPicks(state.plan, state.learned)
	widgets.learnedText:SetText(("Learned: %d / %d"):format(learnedCount, #state.plan))
	if #state.plan > 0 and learnedCount >= #state.plan then
		widgets.learnedText:SetTextColor(unpack(COLOR.green))
	elseif learnedCount > 0 then
		widgets.learnedText:SetTextColor(unpack(COLOR.softGreen))
	else
		widgets.learnedText:SetTextColor(unpack(COLOR.muted))
	end

	if not state.model then
		widgets.nextText:SetText("Talent data unavailable")
		widgets.nextText:SetTextColor(unpack(COLOR.red))
	elseif #state.plan == 0 then
		widgets.nextText:SetText("No talents planned yet")
		widgets.nextText:SetTextColor(unpack(COLOR.muted))
	elseif nextPick then
		local node = state.model.nodes[nextPick.nodeID]
		widgets.nextText:SetText(("Next: %s (rank %d/%d)"):format(
			node and node.name or ("Node " .. tostring(nextPick.nodeID)),
			nextPick.rank, node and node.maxRank or nextPick.rank))
		widgets.nextText:SetTextColor(unpack(COLOR.gold))
	else
		widgets.nextText:SetText("Plan complete - all picks learned")
		widgets.nextText:SetTextColor(unpack(COLOR.green))
	end
	widgets.undoButton:SetEnabled(#state.plan > 0)
	widgets.clearButton:SetEnabled(#state.plan > 0)
end

local function UpdateNodes(total, nodeCounts, nextPick)
	local model = state.model
	if not model then
		return
	end
	local nextNodeID = nextPick and nextPick.nodeID or nil
	for index, treePanel in ipairs(widgets.treePanels) do
		for nodeID, button in pairs(treePanel.buttons) do
			local node = model.nodes[nodeID]
			if node then
				local planned = nodeCounts[nodeID] or 0
				local learned = state.learned[nodeID] or 0
				local isNext = nextNodeID == nodeID
				local canAdd = Core.CanAddRank(model, state.plan, nodeID, Core.MAX_POINTS)
				button.plannedRank = planned
				button.learnedRank = learned
				button.isNext = isNext
				button.canAdd = canAdd
				button.rankText:SetText(planned > 0 and (planned .. "/" .. tostring(node.maxRank)) or "")
				if isNext then
					SetBorder(button, ATLAS_GRAY, COLOR.next)
					button.icon:SetAlpha(1)
					pcall(button.icon.SetDesaturated, button.icon, false)
					button.disabledOverlay:Hide()
					button.rankText:SetTextColor(unpack(COLOR.next))
					button.nextLabel:SetTextColor(unpack(COLOR.next))
					button.nextLabel:Show()
				elseif planned > 0 then
					SetBorder(button, ATLAS_GREEN, COLOR.white)
					button.icon:SetAlpha(1)
					pcall(button.icon.SetDesaturated, button.icon, false)
					button.disabledOverlay:Hide()
					if learned >= planned then
						button.rankText:SetTextColor(unpack(COLOR.softGreen))
					else
						button.rankText:SetTextColor(unpack(COLOR.white))
					end
					button.nextLabel:Hide()
				elseif canAdd then
					SetBorder(button, ATLAS_GRAY, COLOR.white)
					button.icon:SetAlpha(1)
					pcall(button.icon.SetDesaturated, button.icon, false)
					button.disabledOverlay:Hide()
					button.rankText:SetTextColor(unpack(COLOR.rankMuted))
					button.nextLabel:Hide()
				else
					SetBorder(button, ATLAS_GRAY, COLOR.white)
					button.icon:SetAlpha(0.7)
					pcall(button.icon.SetDesaturated, button.icon, true)
					button.disabledOverlay:Show()
					button.rankText:SetTextColor(unpack(COLOR.rankMuted))
					button.nextLabel:Hide()
				end
			end
		end
	end
end

ApplyStatus = function()
	if not widgets or not widgets.statusText then
		return
	end
	local text, isError
	if state.status then
		text, isError = state.status, state.statusError
	elseif not state.model then
		text, isError = "Talent data is not available yet. Open the Talents menu and try again.", true
	else
		text, isError = DEFAULT_STATUS, false
	end
	widgets.statusText:SetText(text)
	widgets.statusText:SetTextColor(unpack(isError and COLOR.red or COLOR.muted))
end

local function UpdateUI()
	EnsureTreePanels()
	local model = state.model
	local total, treeCounts, nodeCounts = 0, {}, {}
	if model then
		total, treeCounts, nodeCounts = Core.GetTotals(model, state.plan)
	end
	UpdateTopBar(total, nodeCounts, state.nextPick)
	UpdateSidebar(total, nodeCounts, state.nextPick)
	if model then
		for index, treePanel in ipairs(widgets.treePanels) do
			local points = treeCounts[index] or 0
			treePanel.pointsText:SetText(("%d/%d"):format(points, Core.MAX_POINTS))
			treePanel.pointsText:SetTextColor(unpack(points > 0 and COLOR.gold or COLOR.muted))
		end
	end
	widgets.dataErrorText:SetShown(model == nil)
	UpdateNodes(total, nodeCounts, state.nextPick)
	ApplyStatus()
end

local function SetStatus(text, isError)
	state.status = text
	state.statusError = isError and true or false
	ApplyStatus()
end

local function FormatAddError(nodeID, reason, detail)
	local model = state.model
	if reason == "unknown_node" then
		return "That talent is not available."
	end
	if reason == "plan_full" then
		return ("Your plan already has %d points (the maximum)."):format(detail and detail.cap or Core.MAX_POINTS)
	end
	if reason == "max_rank" then
		local node = model.nodes[nodeID]
		return ("%s is already at max rank (%d/%d)."):format(NodeName(nodeID), node and node.maxRank or 0, node and node.maxRank or 0)
	end
	if reason == "tier" then
		local node = model.nodes[nodeID]
		local tree = node and model.trees[node.treeIndex]
		return ("Requires %d points in %s (%d planned)."):format(detail.required, tree and tree.name or "this tree", detail.have)
	end
	if reason == "prereq" then
		local source = model.nodes[detail.nodeID]
		local sourceName = source and source.name or ("Node " .. tostring(detail.nodeID))
		if (detail.ranks or 1) > 1 then
			return ("Requires %s (%d ranks; %d/%d planned)."):format(
				sourceName, detail.ranks, detail.have, detail.ranks)
		end
		return ("Requires %s."):format(sourceName)
	end
	return "That talent cannot be added right now."
end

--------------------------------------------------------------------------------
-- Planner actions
--------------------------------------------------------------------------------

function UI.AddRank(nodeID)
	if not state.model then
		SetStatus("Talent data is not available yet. Open the Talents menu and try again.", true)
		return false
	end
	local ok, reason, detail = Core.AddRank(state.model, state.plan, nodeID, Core.MAX_POINTS)
	if not ok then
		SetStatus(FormatAddError(nodeID, reason, detail), true)
		return false
	end
	SavePlan()
	state.nextPick = Core.NextPick(state.plan, state.learned)
	state.status = nil
	state.statusError = false
	if widgets and widgets.frame then
		UpdateUI()
	end
	UI.SyncTalentWindow()
	return true
end

function UI.RemoveRank(nodeID)
	if not state.model then
		return false
	end
	local name = NodeName(nodeID)
	local removed, dropped = Core.RemoveRank(state.model, state.plan, nodeID, Core.MAX_POINTS)
	if not removed then
		SetStatus(("No ranks of %s are planned."):format(name), true)
		return false
	end
	SavePlan()
	state.nextPick = Core.NextPick(state.plan, state.learned)
	if widgets and widgets.frame then
		UpdateUI()
	end
	UI.SyncTalentWindow()
	if dropped and dropped > 0 then
		SetStatus(("Removed a rank of %s and %d later pick%s that depended on it."):format(
			name, dropped, dropped == 1 and "" or "s"), false)
	else
		SetStatus(("Removed a rank of %s."):format(name), false)
	end
	return true
end

function UI.Undo()
	if not state.model then
		return false
	end
	local nodeID = Core.Undo(state.plan)
	if not nodeID then
		SetStatus("Nothing to undo.", true)
		return false
	end
	SavePlan()
	state.nextPick = Core.NextPick(state.plan, state.learned)
	if widgets and widgets.frame then
		UpdateUI()
	end
	UI.SyncTalentWindow()
	SetStatus(("Undid %s."):format(NodeName(nodeID)), false)
	return true
end

function UI.Clear()
	if not state.model or #state.plan == 0 then
		SetStatus("The plan is already empty.", true)
		return false
	end
	local cleared = Core.ClearPlan(state.plan)
	SavePlan()
	state.nextPick = nil
	if widgets and widgets.frame then
		UpdateUI()
	end
	UI.SyncTalentWindow()
	SetStatus(("Cleared %d planned point%s."):format(cleared, cleared == 1 and "" or "s"), false)
	return true
end

function UI.Refresh(forceRebuild)
	if forceRebuild or not state.model then
		local model, reason = UI.ReadModel()
		if not model then
			state.model = nil
			state.key = nil
			state.plan = {}
			state.learned = {}
			state.nextPick = nil
			state.lastError = reason or "no_data"
			if widgets and widgets.frame then
				UpdateUI()
			end
			UI.SyncTalentWindow()
			return false
		end
		state.model = model
		state.classToken = GetPlayerClassToken()
		state.key = GetPlanKey(state.classToken, model)
		local db = GetDB()
		local saved = state.key and db.plans[state.key]
		state.plan = Core.NormalizePlan(model, saved, Core.MAX_POINTS)
		state.status = nil
		state.statusError = false
		state.lastError = nil
		SavePlan()
	end
	state.learned = ReadLearned(state.model)
	state.nextPick = Core.NextPick(state.plan, state.learned)
	if widgets and widgets.frame then
		UpdateUI()
	end
	UI.SyncTalentWindow()
	return true
end

function UI.SetEnabled(enabled)
	plannerEnabled = enabled and true or false
	if not plannerEnabled then
		if widgets and widgets.frame then
			widgets.frame:Hide()
		end
		local talentsFrame = type(PlayerSpellsFrame) == "table" and PlayerSpellsFrame.TalentsFrame or nil
		local button = talentsFrame and talentsFrame.SupplePlanButton
		if button then
			button:Hide()
		end
	end
	if plannerEnabled then
		UI.AttachPlanButton()
		UI.Refresh(false)
	else
		UI.SyncTalentWindow()
	end
end

function UI.IsEnabled()
	return plannerEnabled
end

function UI.OpenPlanner()
	if not plannerEnabled then
		return nil
	end
	if not widgets then
		buildFrame()
	else
		-- Re-fit the window and all derived sections if the viewport changed.
		ComputeLayout()
		widgets.frame:SetSize(FRAME_W, FRAME_H)
	end
	widgets.frame:Show()
	if type(widgets.frame.Raise) == "function" then
		widgets.frame:Raise()
	end
	UI.Refresh(true)
	return widgets.frame
end

function UI.ClosePlanner()
	if widgets and widgets.frame then
		widgets.frame:Hide()
	end
end

function UI.TogglePlanner()
	if widgets and widgets.frame and widgets.frame:IsShown() then
		UI.ClosePlanner()
	else
		UI.OpenPlanner()
	end
end

function UI.IsOpen()
	return widgets ~= nil and widgets.frame ~= nil and widgets.frame:IsShown()
end

function UI.GetWidgets()
	return widgets
end

function UI.GetState()
	return state
end

function UI.GetLayout()
	return {
		frameW = FRAME_W,
		frameH = FRAME_H,
		contentW = CONTENT_W,
		bodyH = BODY_H,
		sidebarW = SIDEBAR_W,
		treeW = TREE_W,
		scrollW = SCROLL_W,
		scrollRightPad = SCROLL_RIGHT_PAD,
		scrollBarX = SCROLL_BAR_X,
		outerMargin = OUTER_MARGIN,
		gap = GAP,
		remainingW = REMAINING_W,
		tilePitch = NODE_PITCH,
		nodeSize = NODE_SIZE,
	}
end

--------------------------------------------------------------------------------
-- Highlight the next pick directly on Blizzard's native Talent buttons
--------------------------------------------------------------------------------

local nativeOverlays = setmetatable({}, { __mode = "k" })

local function ButtonNodeID(button)
	if type(button) ~= "table" then
		return nil
	end
	if type(button.GetNodeID) == "function" then
		local ok, id = pcall(button.GetNodeID, button)
		if ok and id then
			return tonumber(id)
		end
	end
	return tonumber(button.nodeID)
end

local function EnsureNativeOverlay(button)
	local overlay = nativeOverlays[button]
	if overlay then
		return overlay
	end
	local ok, marker = pcall(CreateFrame, "Frame", nil, button)
	if not ok or type(marker) ~= "table" then
		return nil
	end
	marker:SetSize(button:GetWidth(), button:GetHeight())
	marker:SetPoint("CENTER", button, "CENTER")
	marker:EnableMouse(false)

	-- Blue stands out from Blizzard's yellow/gold "already learned" border.
	-- Use the neutral gray frame tinted blue rather than tinting the gold atlas.
	local glow = marker:CreateTexture(nil, "OVERLAY")
	glow:SetSize(56, 56)
	glow:SetPoint("CENTER", marker, "CENTER")
	SetAtlas(glow, ATLAS_GLOW)
	glow:SetVertexColor(0.2, 0.5, 1, 0.7)
	if type(glow.SetBlendMode) == "function" then
		glow:SetBlendMode("ADD")
	end

	local border = marker:CreateTexture(nil, "OVERLAY")
	border:SetSize(46, 46)
	border:SetPoint("CENTER", marker, "CENTER")
	SetAtlas(border, ATLAS_GRAY)
	border:SetVertexColor(unpack(COLOR.next))

	local label = CreateFont(marker, "GameFontNormalSmall", "Next", COLOR.next)
	label:SetPoint("TOP", marker, "TOP", 0, -1)
	label:SetShadowColor(0, 0, 0, 1)
	label:SetShadowOffset(0, -1)
	marker.label = label
	marker.border = border
	marker.glow = glow
	marker:Hide()
	overlay = { frame = marker, border = border, label = label }
	nativeOverlays[button] = overlay
	button.SuppleNextOverlay = marker
	return overlay
end

local function DecorateNativeButton(button, isNext)
	if type(button) ~= "table" then
		return
	end
	if isNext then
		local overlay = EnsureNativeOverlay(button)
		if overlay then
			overlay.frame:SetSize(button:GetWidth(), button:GetHeight())
			overlay.frame:Show()
		end
	else
		local overlay = nativeOverlays[button]
		if overlay then
			overlay.frame:Hide()
		end
	end
end

local function NativeTalentButtons(talentsFrame)
	local list = {}
	if type(talentsFrame) ~= "table" then
		return list
	end
	if type(talentsFrame.EnumerateAllTalentButtons) == "function" then
		local ok, iterator, iterState, initial = pcall(function()
			return talentsFrame:EnumerateAllTalentButtons()
		end)
		if ok and type(iterator) == "function" then
			for button in iterator, iterState, initial do
				if type(button) == "table" then
					list[#list + 1] = button
				end
			end
			return list
		end
	end
	if type(talentsFrame.nodeIDToButton) == "table" then
		for _, button in pairs(talentsFrame.nodeIDToButton) do
			list[#list + 1] = button
		end
	end
	return list
end

function UI.SyncTalentWindow()
	local talentsFrame = type(PlayerSpellsFrame) == "table" and PlayerSpellsFrame.TalentsFrame or nil
	if not talentsFrame then
		return
	end
	local nextID = (plannerEnabled and state.nextPick and state.nextPick.nodeID) or nil
	for _, button in ipairs(NativeTalentButtons(talentsFrame)) do
		DecorateNativeButton(button, nextID ~= nil and ButtonNodeID(button) == nextID)
	end
	-- Some buttons may be acquired lazily outside the active iterator.
	if nextID and type(talentsFrame.GetTalentButtonByNodeID) == "function" then
		local ok, button = pcall(talentsFrame.GetTalentButtonByNodeID, talentsFrame, nextID)
		DecorateNativeButton(button, button ~= nil)
	end
end

local hookedNativeButtons = false
local function HookNativeTalentButtons()
	if hookedNativeButtons or type(hooksecurefunc) ~= "function" then
		return
	end
	local buttonMixin = TalentButtonBaseMixin
	if type(buttonMixin) ~= "table" or type(buttonMixin.UpdateVisualState) ~= "function" then
		return
	end
	hookedNativeButtons = true
	hooksecurefunc(buttonMixin, "UpdateVisualState", function(button)
		local nextID = state.nextPick and state.nextPick.nodeID
		if nextID ~= nil and ButtonNodeID(button) == nextID then
			DecorateNativeButton(button, true)
		else
			DecorateNativeButton(button, false)
		end
	end)
	local frameMixin = TalentFrameBaseMixin
	if type(frameMixin) == "table" and type(frameMixin.AcquireTalentButton) == "function" then
		hooksecurefunc(frameMixin, "AcquireTalentButton", function(frame, nodeInfo)
			local id = nodeInfo and nodeInfo.ID
			if id and type(frame.GetTalentButtonByNodeID) == "function" then
				local ok, button = pcall(frame.GetTalentButtonByNodeID, frame, id)
				DecorateNativeButton(button, state.nextPick ~= nil and state.nextPick.nodeID == id)
			end
		end)
	end
end
UI.HookNativeTalentButtons = HookNativeTalentButtons

--------------------------------------------------------------------------------
-- Plan button in the Talents menu
--------------------------------------------------------------------------------

local hookedTalentsMixin = false

local function UpdatePlanButtonVisibility(talentsFrame)
	local button = talentsFrame and talentsFrame.SupplePlanButton
	if not button then
		return
	end
	local inspecting = false
	if type(talentsFrame.IsInspecting) == "function" then
		local ok, value = pcall(talentsFrame.IsInspecting, talentsFrame)
		inspecting = ok and value and true or false
	end
	button:SetShown(not inspecting)
end

local function HookTalentsFrameShow()
	if hookedTalentsMixin then
		return
	end
	local mixin = ClassTalentsFrameMixin
	if type(mixin) ~= "table" or type(mixin.OnShow) ~= "function" then
		return
	end
	if type(hooksecurefunc) ~= "function" then
		return
	end
	hookedTalentsMixin = true
	HookNativeTalentButtons()
	hooksecurefunc(mixin, "OnShow", function(self)
		UI.AttachPlanButton(self)
		UpdatePlanButtonVisibility(self)
		UI.SyncTalentWindow()
	end)
end

function UI.AttachPlanButton(talentsFrame)
	local frame = talentsFrame
	if not frame and type(PlayerSpellsFrame) == "table" then
		frame = PlayerSpellsFrame.TalentsFrame
	end
	if not frame then
		return nil
	end
	HookNativeTalentButtons()
	if frame.SupplePlanButton then
		frame.SupplePlanButton:SetShown(plannerEnabled and not (type(frame.IsInspecting) == "function" and frame:IsInspecting()))
		UI.SyncTalentWindow()
		return frame.SupplePlanButton
	end
	if not plannerEnabled then
		return nil
	end
	local button = CreateFrame("Button", PLAN_BUTTON_NAME, frame, "UIPanelButtonTemplate")
	button:SetSize(104, 22)
	button:SetText("Plan")
	local anchor = frame.ApplyButton or frame.ResetButton
	if anchor then
		button:SetPoint("RIGHT", anchor, "LEFT", -14, 0)
	else
		button:SetPoint("BOTTOM", frame, "BOTTOM", -160, 8)
	end

	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetSize(16, 16)
	icon:SetPoint("LEFT", button, "LEFT", 10, 0)
	icon:SetTexture(PLAN_BUTTON_ICON)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	button.icon = icon

	local fontString
	if type(button.GetFontString) == "function" then
		fontString = button:GetFontString()
	end
	if fontString and type(fontString.SetPoint) == "function" then
		fontString:ClearAllPoints()
		fontString:SetPoint("CENTER", button, "CENTER", 8, 0)
	end

	button:RegisterForClicks("LeftButtonUp")
	button:SetScript("OnClick", function()
		UI.OpenPlanner()
	end)
	button:SetScript("OnEnter", function(self)
		if type(GameTooltip) == "table" then
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:AddLine("Talent Planner")
			GameTooltip:AddLine("Plan talent points in levelling order and see the next talent to pick.", 1, 1, 1, true)
			GameTooltip:Show()
		end
	end)
	button:SetScript("OnLeave", HideTooltip)

	frame.SupplePlanButton = button
	UpdatePlanButtonVisibility(frame)
	UI.SyncTalentWindow()
	return button
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------

local EVENTS = {
	"ADDON_LOADED",
	"PLAYER_LOGIN",
	"PLAYER_ENTERING_WORLD",
	"TRAIT_CONFIG_UPDATED",
	"TRAIT_TREE_CHANGED",
	"PLAYER_TALENT_UPDATE",
	"ACTIVE_TALENT_GROUP_CHANGED",
	"PLAYER_SPECIALIZATION_CHANGED",
	"PLAYER_LEVEL_UP",
}

local function RegisterEventSafe(frame, eventName)
	local ok = pcall(frame.RegisterEvent, frame, eventName)
	if not ok then
		print("|cffffd100SuppleForever|r: could not register event " .. tostring(eventName))
	end
end

local function OnEvent(self, event, arg1)
	if not plannerEnabled then
		return
	end
	if event == "ADDON_LOADED" then
		if arg1 == "Blizzard_PlayerSpells" then
			HookNativeTalentButtons()
			UI.AttachPlanButton()
			HookTalentsFrameShow()
			UI.Refresh(false)
		end
	elseif event == "PLAYER_LOGIN" then
		HookNativeTalentButtons()
		UI.AttachPlanButton()
		HookTalentsFrameShow()
		UI.Refresh(false)
	elseif event == "PLAYER_ENTERING_WORLD" then
		UI.Refresh(false)
	elseif event == "ACTIVE_TALENT_GROUP_CHANGED" or event == "PLAYER_SPECIALIZATION_CHANGED" or event == "PLAYER_LEVEL_UP" then
		UI.Refresh(true)
	elseif event == "TRAIT_CONFIG_UPDATED" or event == "TRAIT_TREE_CHANGED" or event == "PLAYER_TALENT_UPDATE" then
		UI.Refresh(false)
	end
end

local eventFrame = CreateFrame("Frame")
for _, eventName in ipairs(EVENTS) do
	RegisterEventSafe(eventFrame, eventName)
end
eventFrame:SetScript("OnEvent", OnEvent)
UI.eventFrame = eventFrame

return UI
