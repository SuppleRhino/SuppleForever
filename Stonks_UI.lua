------------------------------------------------------------------------
-- SuppleStonks UI: the main window, built from the approved native mock-up
-- (design/notes.md). Charcoal panels, bronze frame, gold labels, coin icons,
-- item icons, profession tabs, red scan button. Runs inside WoW only.
------------------------------------------------------------------------
local addonName, root = ...
local ns = _G.SuppleStonksNS or {}
if type(root) == "table" then root.Stonks = root.Stonks or {}; ns = root.Stonks end
_G.SuppleStonksNS = ns

ns.UI = {}
local M = ns.UI
local Engine = ns.Engine

-- WoW runs Lua 5.1 (global unpack); the offline test runner is 5.3 (table.unpack).
local unpack = unpack or (table and table.unpack)

local MIN_W, MIN_H = 800, 560
local DEFAULT_W, DEFAULT_H = 1000, 690
local ROW_H = 28
local HEADER_H = 22

local COLOR = {
  bg = { 0.106, 0.098, 0.086 },        -- #1b1916
  panel = { 0.086, 0.078, 0.071 },     -- #161412
  panelDark = { 0.055, 0.051, 0.047 }, -- #0e0d0c
  gold = { 1.0, 0.82, 0.0 },           -- #ffd100
  softGold = { 0.788, 0.643, 0.361 },  -- #c9a45c
  muted = { 0.659, 0.600, 0.498 },     -- #a8997f
  disabled = { 0.569, 0.525, 0.459 },  -- #918675
  green = { 0.220, 0.878, 0.298 },     -- #38e04c
  loss = { 1.0, 0.353, 0.322 },        -- #ff5a52
  amber = { 0.910, 0.682, 0.290 },     -- #e8ae4a
  white = { 1, 1, 1 },
  selectedRow = { 0.22, 0.196, 0.060 },
  border = { 0.300, 0.235, 0.120 },
  borderDim = { 0.220, 0.175, 0.100 },
  buttonRed = { 0.85, 0.32, 0.25 },
}
local QUALITY_COLORS = {
  [0] = { 0.616, 0.616, 0.616 },
  [1] = { 1, 1, 1 },
  [2] = { 0.118, 1, 0 },
  [3] = { 0, 0.44, 0.87 },
  [4] = { 0.64, 0.21, 0.93 },
  [5] = { 1, 0.5, 0 },
}
local function qualityColor(quality)
  return QUALITY_COLORS[tonumber(quality)] or QUALITY_COLORS[1]
end
local COIN = {
  g = "Interface\\MoneyFrame\\UI-GoldIcon",
  s = "Interface\\MoneyFrame\\UI-SilverIcon",
  c = "Interface\\MoneyFrame\\UI-CopperIcon",
}
local SORT_LABELS = {
  profit = "Sort: Profit per craft",
  total = "Sort: Total profit",
  cost = "Sort: Cost",
  margin = "Sort: Margin",
}

local state = {
  profession = nil,
  selectedId = nil,
  search = "",
  onlyProfitable = true,
  useOwned = false,
  useAllGold = true,
  budget = 0,
  sort = "profit",
  scanning = false,
  scanDone = 0,
  scanTotal = 0,
  scanPhase = nil,
  scanStoppedReason = nil,
  analysis = nil,
  cols = nil,
}

local frame, content, topRow, tabsRow, budgetBar, listPane, detailPane
local uiEnabled = true
local bottomBar, statusText, purseMoney, scanButton
local listScroll, listChild, listFooter
local detailScroll, detailChild
local rows = {}
local sortMenu, sortMenuCatcher, sortButton
local widgets = {}
-- EditBox:SetText fires OnTextChanged even for programmatic writes, so writing
-- the budget boxes must not be mistaken for the user editing the budget.
local syncingBudget = false

------------------------------------------------------------------------
-- Building helpers
------------------------------------------------------------------------
local function tint(texture, color, alpha)
  texture:SetColorTexture(color[1], color[2], color[3], alpha or 1)
end

-- Size a UIPanelButtonTemplate to its actual label so text never clips.
local function fitButton(button, minWidth)
  if not button then return end
  local width = minWidth or button:GetWidth() or 80
  local fontString = type(button.GetFontString) == "function" and button:GetFontString() or nil
  if fontString and type(fontString.GetStringWidth) == "function" then
    local textWidth = fontString:GetStringWidth() or 0
    if textWidth > 0 then
      width = math.max(width, math.ceil(textWidth + 18))
    end
  end
  button:SetWidth(width)
end

-- A flat dark panel with 1px bronze borders on all four sides.
local function CreatePanel(parent, bgColor, borderColor)
  local panel = CreateFrame("Frame", nil, parent)
  local bg = panel:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(panel)
  tint(bg, bgColor or COLOR.panel)
  local edges = {
    Top = panel:CreateTexture(nil, "BORDER"),
    Bottom = panel:CreateTexture(nil, "BORDER"),
    Left = panel:CreateTexture(nil, "BORDER"),
    Right = panel:CreateTexture(nil, "BORDER"),
  }
  for _, texture in pairs(edges) do
    tint(texture, borderColor or COLOR.borderDim)
  end
  edges.Top:SetHeight(1)
  edges.Top:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
  edges.Top:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, 0)
  edges.Bottom:SetHeight(1)
  edges.Bottom:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 0, 0)
  edges.Bottom:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", 0, 0)
  edges.Left:SetWidth(1)
  edges.Left:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
  edges.Left:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 0, 0)
  edges.Right:SetWidth(1)
  edges.Right:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, 0)
  edges.Right:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", 0, 0)
  return panel
end

-- Money readout: right-aligned number + coin icon per denomination; only
-- non-zero units are drawn (copper is always drawn when g and s are both 0).
local function CreateMoney(parent, fontObject, color)
  local holder = CreateFrame("Frame", nil, parent)
  holder:SetHeight(14)
  local minus = holder:CreateFontString(nil, "OVERLAY", fontObject)
  minus:SetText("-")
  minus:SetTextColor(unpack(color or COLOR.white))
  local slots = {}
  for index = 1, 3 do
    local fs = holder:CreateFontString(nil, "OVERLAY", fontObject)
    local icon = holder:CreateTexture(nil, "OVERLAY")
    icon:SetSize(12, 12)
    slots[index] = { fs = fs, icon = icon }
  end
  local function Set(copper, colorOverride)
    local parts = Engine.moneyParts(copper)
    local textColor = colorOverride or color or COLOR.white
    minus:SetTextColor(unpack(textColor))
    local startX = 0
    if parts.negative then
      minus:ClearAllPoints()
      minus:SetPoint("RIGHT", holder, "RIGHT", 0, 0)
      minus:Show()
      startX = minus:GetStringWidth() + 2
    else
      minus:Hide()
    end
    local width = startX
    local sizes = {}
    for index, part in ipairs(parts.parts) do
      local slot = slots[index]
      slot.fs:SetText(Engine.commas(part.value))
      slot.fs:SetTextColor(unpack(textColor))
      slot.icon:SetTexture(COIN[part.unit])
      local w = slot.fs:GetStringWidth() + 2
      sizes[index] = w
      width = width + w + 12 + 3
    end
    for index = #parts.parts + 1, 3 do
      slots[index].fs:SetText("")
      slots[index].fs:Hide()
      slots[index].icon:Hide()
    end
    holder:SetWidth(math.max(1, math.floor(width)))
    local x = startX
    for index = #parts.parts, 1, -1 do
      local slot = slots[index]
      slot.icon:ClearAllPoints()
      slot.icon:SetPoint("RIGHT", holder, "RIGHT", -x, -1)
      slot.icon:SetSize(12, 12)
      slot.icon:Show()
      slot.fs:ClearAllPoints()
      slot.fs:SetPoint("RIGHT", slot.icon, "LEFT", -2, 0)
      slot.fs:Show()
      x = x + sizes[index] + 12 + 3
    end
  end
  holder.Set = Set
  return holder
end

local function Font(parent, fontObject, text, color)
  local fs = parent:CreateFontString(nil, "OVERLAY", fontObject or "GameFontHighlight")
  if text then fs:SetText(text) end
  if color then fs:SetTextColor(unpack(color)) end
  fs:SetWordWrap(false)
  return fs
end

local function RightAnchor(fs, parent, x, y)
  fs:ClearAllPoints()
  fs:SetPoint("TOPRIGHT", parent, "TOPLEFT", x, y)
end

local function LeftAnchor(fs, parent, x, y)
  fs:ClearAllPoints()
  fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
end

------------------------------------------------------------------------
-- Frame construction
------------------------------------------------------------------------
local function buildFrame()
  -- Same native grey textured inset background as SuppleCrafter.
  local ok, f = pcall(CreateFrame, "Frame", "SuppleForeverFrame", UIParent, "BasicFrameTemplateWithInset")
  if not ok or type(f) ~= "table" then
    f = CreateFrame("Frame", "SuppleForeverFrame", UIParent)
  end
  frame = f
  f:SetSize(DEFAULT_W, DEFAULT_H)
  f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  f:SetToplevel(true)
  f:EnableMouse(true)
  f:SetMovable(true)
  f:RegisterForDrag("LeftButton")
  pcall(function() f:SetResizable(true) end)
  pcall(function() f:SetResizeBounds(MIN_W, MIN_H) end)
  pcall(function() f:SetMinResize(MIN_W, MIN_H) end)
  f:SetClampedToScreen(true)
  f:Hide()

  if f.TitleText then
    f.TitleText:SetText("SuppleForever")
  end
  -- Keep the template's stone inset strictly behind our content.
  if f.InsetBg and type(f.InsetBg.SetDrawLayer) == "function" then
    pcall(f.InsetBg.SetDrawLayer, f.InsetBg, "BACKGROUND")
  end
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    ns.SaveWindowLayout()
  end)

  if UISpecialFrames then
    UISpecialFrames[#UISpecialFrames + 1] = "SuppleForeverFrame"
  end

  if f.CloseButton then
    if type(f.CloseButton.HookScript) == "function" then
      f.CloseButton:HookScript("OnClick", function() M.Hide() end)
    else
      f.CloseButton:SetScript("OnClick", function() M.Hide() end)
    end
  end

  -- Bottom-right resize grip, same native template as SuppleCrafter.
  local okGrip, grip = pcall(CreateFrame, "Button", nil, f, "PanelResizeButtonTemplate")
  if not okGrip or type(grip) ~= "table" then
    grip = CreateFrame("Button", nil, f)
  end
  grip:SetSize(16, 16)
  grip:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -2, 2)
  if type(grip.Init) == "function" then
    pcall(grip.Init, grip, f, MIN_W, MIN_H, 1400, 1000)
  end
  grip.resizeStoppedCallback = function() ns.SaveWindowLayout() end
end

local function buildTopRow(parent)
  topRow = CreateFrame("Frame", nil, parent)
  topRow:SetHeight(34)

  tabsRow = CreateFrame("Frame", nil, topRow)
  tabsRow:SetHeight(26)
  tabsRow:SetPoint("LEFT", topRow, "LEFT", 0, 0)
  widgets.tabs = {}

  -- Horizontal rule under the tab row, like the game's sub-tab line.
  widgets.tabRule = topRow:CreateTexture(nil, "BACKGROUND")
  tint(widgets.tabRule, COLOR.borderDim)
  widgets.tabRule:SetHeight(1)
  widgets.tabRule:SetPoint("TOPLEFT", tabsRow, "BOTTOMLEFT", 0, 0)
  widgets.tabRule:SetPoint("TOPRIGHT", tabsRow, "BOTTOMRIGHT", 0, 0)

  -- Search box (native search template with magnifier, when available).
  local searchOK, search = pcall(CreateFrame, "EditBox", nil, topRow, "SearchBoxTemplate")
  if not searchOK or type(search) ~= "table" then
    search = CreateFrame("EditBox", nil, topRow)
  end
  search:SetSize(170, 22)
  search:SetAutoFocus(false)
  search:SetFontObject("GameFontHighlightSmall")
  if search.Instructions then
    pcall(function() search.Instructions:SetText("Search recipes") end)
  end
  search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  search:SetScript("OnTextChanged", function(self)
    pcall(function()
      if SearchBoxTemplate_OnTextChanged then SearchBoxTemplate_OnTextChanged(self) end
    end)
    local text = self:GetText() or ""
    if text ~= state.search then
      state.search = text
      M.Refresh()
    end
  end)
  widgets.search = search

  -- "Profitable only" checkbox.
  local check = CreateFrame("CheckButton", "SuppleStonksProfitCheck", topRow, "UICheckButtonTemplate")
  check:SetSize(22, 22)
  local checkText = _G.SuppleStonksProfitCheckText or check.Text
  if type(checkText) == "table" then
    checkText:SetText("Profitable only")
    checkText:ClearAllPoints()
    checkText:SetPoint("LEFT", check, "RIGHT", 2, 0)
    checkText:SetFontObject("GameFontHighlightSmall")
    checkText:SetTextColor(unpack(COLOR.white))
  end
  check:SetScript("OnClick", function(self)
    state.onlyProfitable = self:GetChecked() and true or false
    ns.db.ui.onlyProfitable = state.onlyProfitable
    M.Refresh()
  end)
  widgets.onlyProfitable = check
  widgets.onlyProfitableText = checkText

  -- Sort dropdown: button + popup list.
  sortButton = CreateFrame("Button", nil, topRow, "UIPanelButtonTemplate")
  sortButton:SetSize(150, 22)
  sortButton:SetText(SORT_LABELS[state.sort])
  local font = _G.GameFontHighlightSmall
  if sortButton.SetFontObject and font then pcall(sortButton.SetFontObject, sortButton, font) end
  fitButton(sortButton, 150)
  sortButton:SetScript("OnClick", function() M.ToggleSortMenu() end)
  sortButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
    GameTooltip:SetText("Sort recipes", 1, 0.82, 0)
    GameTooltip:AddLine("Rank by profit per craft, total expected profit, cost or margin.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  sortButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
  widgets.sortButton = sortButton
end

local function buildBudgetBar(parent)
  budgetBar = CreatePanel(parent, COLOR.panelDark, COLOR.borderDim)
  budgetBar:SetHeight(34)

  local label = Font(budgetBar, "GameFontHighlightSmall", "Gold to spend", COLOR.gold)
  label:SetPoint("LEFT", budgetBar, "LEFT", 10, 0)
  widgets.budgetLabel = label

  local inputs = {}
  local previous = label
  for _, unit in ipairs({ "g", "s", "c" }) do
    local box = CreateFrame("EditBox", nil, budgetBar, "InputBoxTemplate")
    box:SetSize(56, 22)
    box:SetNumeric(true)
    box:SetAutoFocus(false)
    box:SetMaxLetters(7)
    box:SetFontObject("GameFontHighlight")
    box:SetPoint("LEFT", previous, "LEFT", 68, 0)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    box:SetScript("OnTextChanged", function(self)
      if syncingBudget then return end
      local value = tonumber(self:GetText()) or 0
      state.useAllGold = false
      ns.db.ui.useAllGold = false
      local budget
      if unit == "g" then
        budget = value * 10000 + widgets.budgetS:GetNumber() * 100 + widgets.budgetC:GetNumber()
      elseif unit == "s" then
        budget = widgets.budgetG:GetNumber() * 10000 + value * 100 + widgets.budgetC:GetNumber()
      else
        budget = widgets.budgetG:GetNumber() * 10000 + widgets.budgetS:GetNumber() * 100 + value
      end
      state.budget = math.max(0, math.floor(budget))
      ns.db.ui.budget = state.budget
      M.Refresh()
    end)
    local icon = budgetBar:CreateTexture(nil, "OVERLAY")
    icon:SetSize(12, 12)
    icon:SetTexture(COIN[unit])
    icon:SetPoint("RIGHT", box, "RIGHT", 4, 0)
    inputs[unit] = box
    previous = box
  end
  widgets.budgetG = inputs.g
  widgets.budgetS = inputs.s
  widgets.budgetC = inputs.c

  local useAll = CreateFrame("Button", nil, budgetBar, "UIPanelButtonTemplate")
  useAll:SetSize(104, 20)
  useAll:SetText("Use all my gold")
  if useAll.SetFontObject and _G.GameFontHighlightSmall then pcall(useAll.SetFontObject, useAll, _G.GameFontHighlightSmall) end
  fitButton(useAll, 104)
  useAll:SetPoint("LEFT", previous, "LEFT", 68, 0)
  useAll:SetScript("OnClick", function()
    state.useAllGold = true
    ns.db.ui.useAllGold = true
    M.Refresh()
  end)
  widgets.useAll = useAll

  local ownedCheck = CreateFrame("CheckButton", "SuppleStonksOwnedCheck", budgetBar, "UICheckButtonTemplate")
  ownedCheck:SetSize(22, 22)
  local ownedText = _G.SuppleStonksOwnedCheckText or ownedCheck.Text
  if type(ownedText) == "table" then
    ownedText:SetText("Use reagents I already own")
    ownedText:ClearAllPoints()
    ownedText:SetPoint("LEFT", ownedCheck, "RIGHT", 2, 0)
    ownedText:SetFontObject("GameFontHighlightSmall")
    ownedText:SetTextColor(unpack(COLOR.white))
  end
  ownedCheck:SetScript("OnClick", function(self)
    state.useOwned = self:GetChecked() and true or false
    ns.db.ui.useOwned = state.useOwned
    M.Refresh()
  end)
  ownedCheck:SetPoint("LEFT", useAll, "RIGHT", 8, 0)
  widgets.ownedCheck = ownedCheck
  widgets.ownedCheckText = ownedText

  local feeNote = Font(budgetBar, "GameFontHighlightSmall", "Every cost includes the 5% listing fee, paid upfront", COLOR.muted)
  feeNote:SetPoint("RIGHT", budgetBar, "RIGHT", -10, 0)
  widgets.feeNote = feeNote
end

local function buildListPane(parent)
  listPane = CreatePanel(parent, COLOR.panel, COLOR.borderDim)

  listScroll = CreateFrame("ScrollFrame", "SuppleStonksListScroll", listPane, "UIPanelScrollFrameTemplate")
  listScroll:EnableMouseWheel(true)
  listScroll:SetScript("OnMouseWheel", function(self, delta)
    local current = self:GetVerticalScroll()
    local maxScroll = math.max(0, (listChild and listChild:GetHeight() or 0) - self:GetHeight())
    local step = ROW_H * 3
    local target = current + (delta > 0 and -step or step)
    target = math.max(0, math.min(maxScroll, target))
    self:SetVerticalScroll(target)
  end)

  listChild = CreateFrame("Frame", nil, listScroll)
  listChild:SetPoint("TOPLEFT", 0, 0)
  listScroll:SetScrollChild(listChild)

  -- Header strip.
  widgets.listHeader = CreateFrame("Frame", nil, listPane)
  widgets.listHeader:SetHeight(HEADER_H)
  widgets.headerName = Font(widgets.listHeader, "GameFontHighlightSmall", "Recipe", COLOR.gold)
  widgets.headerCost = Font(widgets.listHeader, "GameFontHighlightSmall", "Cost", COLOR.gold)
  widgets.headerSale = Font(widgets.listHeader, "GameFontHighlightSmall", "Sale", COLOR.gold)
  widgets.headerProfit = Font(widgets.listHeader, "GameFontHighlightSmall", "Profit", COLOR.gold)
  widgets.headerCrafts = Font(widgets.listHeader, "GameFontHighlightSmall", "Crafts", COLOR.gold)
  widgets.headerRule = listPane:CreateTexture(nil, "BORDER")
  tint(widgets.headerRule, COLOR.borderDim)
  widgets.headerRule:SetHeight(1)

  listFooter = Font(listPane, "GameFontHighlightSmall", "", COLOR.muted)
  listFooter:SetWordWrap(true)
  widgets.listFooter = listFooter
  widgets.footerRule = listPane:CreateTexture(nil, "BORDER")
  tint(widgets.footerRule, COLOR.borderDim)
  widgets.footerRule:SetHeight(1)
end

local function buildRow(row)
  row:SetHeight(ROW_H)
  row:RegisterForClicks("LeftButtonUp")
  row.highlight = row:CreateTexture(nil, "BACKGROUND")
  row.highlight:SetAllPoints(row)
  tint(row.highlight, COLOR.gold, 0)
  row.selectedBar = row:CreateTexture(nil, "BACKGROUND")
  tint(row.selectedBar, COLOR.gold)
  row.selectedBar:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
  row.selectedBar:SetSize(2, ROW_H)
  row.selectedBar:Hide()
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(20, 20)
  row.icon:SetPoint("LEFT", row, "LEFT", 6, 0)
  row.name = Font(row, "GameFontHighlight", "", COLOR.white)
  row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
  row.cost = CreateMoney(row, "GameFontHighlight")
  row.sale = CreateMoney(row, "GameFontHighlight")
  row.profit = CreateMoney(row, "GameFontHighlight")
  row.crafts = Font(row, "GameFontHighlight", "", COLOR.white)
  row.crafts:SetJustifyH("RIGHT")
  row:SetScript("OnMouseWheel", function(self, delta)
    listScroll:GetScript("OnMouseWheel")(listScroll, delta)
  end)
  return row
end

------------------------------------------------------------------------
-- Detail pane widgets
------------------------------------------------------------------------
-- Reagent and buy-list rows grow on demand; Blacksmithing recipes can need
-- more than eight distinct reagents, so fixed pools would crash DrawDetail.
local function makeReagentRow(index)
  local d = widgets.detail
  local row = d.reagentRows[index]
  if row then return row end
  row = CreateFrame("Frame", nil, detailChild)
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(16, 16)
  row.icon:SetPoint("LEFT", row, "LEFT", 0, 0)
  row.name = Font(row, "GameFontHighlight", "", COLOR.white)
  row.name:SetPoint("LEFT", row.icon, "RIGHT", 5, 0)
  row.own = Font(row, "GameFontHighlightSmall", "", COLOR.softGold)
  row.own:SetPoint("LEFT", row.name, "RIGHT", 6, 0)
  row.cost = CreateMoney(row, "GameFontHighlight")
  row:SetHeight(20)
  d.reagentRows[index] = row
  return row
end

local function makeBuyRow(index)
  local d = widgets.detail
  local row = d.buyRows[index]
  if row then return row end
  row = CreateFrame("Frame", nil, d.buyPanel)
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(16, 16)
  row.icon:SetPoint("LEFT", row, "LEFT", 4, 0)
  row.name = Font(row, "GameFontHighlight", "", COLOR.white)
  row.name:SetPoint("LEFT", row.icon, "RIGHT", 5, 0)
  row.cost = CreateMoney(row, "GameFontHighlight")
  row:SetHeight(20)
  d.buyRows[index] = row
  return row
end

local function buildDetailPane(parent)
  detailPane = CreatePanel(parent, COLOR.panel, COLOR.borderDim)

  detailScroll = CreateFrame("ScrollFrame", "SuppleStonksDetailScroll", detailPane, "UIPanelScrollFrameTemplate")
  detailScroll:EnableMouseWheel(true)
  detailScroll:SetScript("OnMouseWheel", function(self, delta)
    local current = self:GetVerticalScroll()
    local maxScroll = math.max(0, (detailChild and detailChild:GetHeight() or 0) - self:GetHeight())
    local step = ROW_H * 3
    local target = current + (delta > 0 and -step or step)
    target = math.max(0, math.min(maxScroll, target))
    self:SetVerticalScroll(target)
  end)

  detailChild = CreateFrame("Frame", nil, detailScroll)
  detailChild:SetPoint("TOPLEFT", 0, 0)
  detailScroll:SetScrollChild(detailChild)
  widgets.detail = {}

  local d = widgets.detail
  d.icon = detailChild:CreateTexture(nil, "ARTWORK")
  d.icon:SetSize(36, 36)
  d.name = Font(detailChild, "GameFontNormalLarge", "", COLOR.white)
  d.meta = Font(detailChild, "GameFontHighlightSmall", "", COLOR.muted)

  d.capReagents = Font(detailChild, "GameFontHighlightSmall", "Reagents", COLOR.gold)
  d.capCostEach = Font(detailChild, "GameFontHighlightSmall", "Cost each", COLOR.softGold)
  d.reagentRule = detailChild:CreateTexture(nil, "BORDER")
  tint(d.reagentRule, COLOR.borderDim)
  d.reagentRule:SetHeight(1)
  d.reagentRows = {}
  for index = 1, 8 do
    makeReagentRow(index)
  end

  d.kvRows = {}
  for index = 1, 4 do
    local row = CreateFrame("Frame", nil, detailChild)
    row.label = Font(row, "GameFontHighlightSmall", "", COLOR.gold)
    row.valueMoney = CreateMoney(row, "GameFontHighlight")
    row.valueText = Font(row, "GameFontHighlight", "", COLOR.white)
    row.hint = Font(row, "GameFontHighlightSmall", "", COLOR.softGold)
    row:SetHeight(18)
    d.kvRows[index] = row
  end

  d.divider = detailChild:CreateTexture(nil, "BORDER")
  tint(d.divider, COLOR.borderDim)
  d.divider:SetHeight(1)

  d.planCaption = Font(detailChild, "GameFontHighlightSmall", "", COLOR.gold)
  d.planNote = Font(detailChild, "GameFontHighlightSmall", "", COLOR.softGold)
  d.planRows = {}
  for index = 1, 4 do
    local row = CreateFrame("Frame", nil, detailChild)
    row.label = Font(row, "GameFontHighlightSmall", "", COLOR.gold)
    row.valueMoney = CreateMoney(row, "GameFontHighlight")
    row.valueText = Font(row, "GameFontHighlight", "", COLOR.white)
    row:SetHeight(index == 1 and 22 or 18)
    d.planRows[index] = row
  end
  d.planEmpty = Font(detailChild, "GameFontHighlightSmall", "", COLOR.white)
  d.planEmpty:SetWordWrap(true)

  d.buyPanel = CreatePanel(detailChild, COLOR.panelDark, COLOR.borderDim)
  d.capBuy = Font(d.buyPanel, "GameFontHighlightSmall", "Buy list", COLOR.gold)
  d.capBuyCost = Font(d.buyPanel, "GameFontHighlightSmall", "Cost", COLOR.softGold)
  d.buyRows = {}
  for index = 1, 8 do
    makeBuyRow(index)
  end

  d.bagsLine = Font(detailChild, "GameFontHighlightSmall", "", COLOR.softGold)
  d.bagsLine:SetWordWrap(true)
  d.lossLine = Font(detailChild, "GameFontHighlightSmall", "", COLOR.loss)
  d.lossLine:SetWordWrap(true)

  d.trackButton = CreateFrame("Button", nil, detailChild, "UIPanelButtonTemplate")
  d.trackButton:SetSize(110, 20)
  d.trackButton:SetText("Track plan")
  if d.trackButton.SetFontObject and _G.GameFontHighlightSmall then
    pcall(d.trackButton.SetFontObject, d.trackButton, _G.GameFontHighlightSmall)
  end
  fitButton(d.trackButton, 110)
  d.sendButton = CreateFrame("Button", nil, detailChild, "UIPanelButtonTemplate")
  d.sendButton:SetSize(116, 20)
  d.sendButton:SetText("Send to chat")
  if d.sendButton.SetFontObject and _G.GameFontHighlightSmall then
    pcall(d.sendButton.SetFontObject, d.sendButton, _G.GameFontHighlightSmall)
  end
  fitButton(d.sendButton, 116)
  d.sentNote = Font(detailChild, "GameFontHighlightSmall", "", COLOR.green)

  d.fineprint = Font(detailChild, "GameFontHighlightSmall", "", COLOR.muted)
  d.fineprint:SetWordWrap(true)

  d.placeholder = Font(detailChild, "GameFontHighlight", "", COLOR.muted)
  d.placeholder:SetWordWrap(true)
end

local function buildBottomBar(parent)
  bottomBar = CreateFrame("Frame", nil, parent)
  bottomBar:SetHeight(30)
  bottomBar:SetFrameLevel(parent:GetFrameLevel() + 2)

  local purseLabel = Font(bottomBar, "GameFontHighlightSmall", "Your gold", COLOR.muted)
  purseLabel:SetPoint("LEFT", bottomBar, "LEFT", 0, 0)
  purseMoney = CreateMoney(bottomBar, "GameFontHighlight")
  purseMoney:SetPoint("LEFT", purseLabel, "RIGHT", 8, -1)
  widgets.purseLabel = purseLabel
  widgets.purseMoney = purseMoney

  statusText = Font(bottomBar, "GameFontHighlightSmall", "", COLOR.muted)
  statusText:SetPoint("LEFT", purseMoney, "RIGHT", 16, 0)
  widgets.statusText = statusText

  scanButton = CreateFrame("Button", nil, bottomBar, "UIPanelButtonTemplate")
  scanButton:SetSize(150, 24)
  scanButton:SetText("Scan Auction House")
  if scanButton.SetFontObject and _G.GameFontHighlightSmall then
    pcall(scanButton.SetFontObject, scanButton, _G.GameFontHighlightSmall)
  end
  fitButton(scanButton, 150)
  scanButton:SetPoint("RIGHT", bottomBar, "RIGHT", 0, 0)
  scanButton:SetScript("OnClick", function()
    M.StartScan()
  end)
  scanButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
    GameTooltip:SetText("Scan Auction House", 1, 0.82, 0)
    GameTooltip:AddLine("Records the lowest price for every material and every recipe you can make. The Auction House must be open while scanning.", 1, 1, 1, true)
    GameTooltip:AddLine("SuppleForever only reads listings; it never buys or lists items for you.", 0.659, 0.6, 0.498, true)
    GameTooltip:Show()
  end)
  scanButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
  widgets.scanButton = scanButton
end

------------------------------------------------------------------------
-- Scan / empty states
------------------------------------------------------------------------
local function buildScanBody(parent)
  local body = CreateFrame("Frame", nil, parent)
  widgets.scanBody = body
  local title = Font(body, "GameFontNormalLarge", "Scanning the Auction House...", COLOR.gold)
  title:SetPoint("TOP", body, "TOP", 0, -60)
  local label = Font(body, "GameFontHighlight", "", COLOR.white)
  label:SetPoint("TOP", title, "BOTTOM", 0, -18)
  local bar = CreatePanel(body, COLOR.panelDark, COLOR.borderDim)
  bar:SetSize(420, 18)
  bar:SetPoint("TOP", label, "BOTTOM", 0, -14)
  local fill = bar:CreateTexture(nil, "BORDER")
  tint(fill, COLOR.gold)
  fill:SetPoint("TOPLEFT", bar, "TOPLEFT", 1, -1)
  fill:SetHeight(16)
  local note = Font(body, "GameFontHighlightSmall",
    "Keep the Auction House window open until the scan finishes. Prices from the previous scan stay in place while this one runs.",
    COLOR.muted)
  note:SetWordWrap(true)
  note:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -10)
  note:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, -10)
  local cancel = CreateFrame("Button", nil, body, "UIPanelButtonTemplate")
  cancel:SetSize(90, 20)
  cancel:SetText("Cancel scan")
  cancel:SetPoint("TOP", note, "BOTTOM", 0, -14)
  cancel:SetScript("OnClick", function() ns.Scanner.Cancel() end)
  widgets.scanTitle = title
  widgets.scanLabel = label
  widgets.scanFill = fill
  widgets.scanBar = bar
end

local function buildEmptyBody(parent)
  local body = CreateFrame("Frame", nil, parent)
  widgets.emptyBody = body
  local icon = body:CreateTexture(nil, "ARTWORK")
  icon:SetSize(48, 48)
  icon:SetTexture("Interface\\Icons\\INV_Misc_Coin_01")
  icon:SetPoint("TOP", body, "TOP", 0, -60)
  local title = Font(body, "GameFontNormalLarge", "No auction prices yet", COLOR.gold)
  title:SetPoint("TOP", icon, "BOTTOM", 0, -14)
  local lead = Font(body, "GameFontHighlightSmall",
    "Open the Auction House in game, then press |cffffd100Scan Auction House|r. SuppleForever records the lowest price for every material and every recipe you can make.",
    COLOR.white)
  lead:SetWordWrap(true)
  lead:SetPoint("TOPLEFT", title, "BOTTOMLEFT", -105, -12)
  lead:SetPoint("TOPRIGHT", title, "BOTTOMRIGHT", 105, -12)
  local line1 = Font(body, "GameFontHighlightSmall", "- Profit per craft for each learned recipe, with the 5% listing fee taken out.", COLOR.muted)
  line1:SetWordWrap(true)
  line1:SetPoint("TOPLEFT", lead, "BOTTOMLEFT", 24, -8)
  line1:SetPoint("RIGHT", lead, "RIGHT", -24, 0)
  local line2 = Font(body, "GameFontHighlightSmall", "- How many you can craft with your gold, and what to buy.", COLOR.muted)
  line2:SetWordWrap(true)
  line2:SetPoint("TOPLEFT", line1, "BOTTOMLEFT", 0, -4)
  line2:SetPoint("RIGHT", line1, "RIGHT", 0, 0)
  local hint = Font(body, "GameFontHighlightSmall",
    "The Auction House must be open while scanning. SuppleForever only reads listings; it never buys or lists items for you.",
    COLOR.disabled)
  hint:SetWordWrap(true)
  hint:SetPoint("TOPLEFT", line2, "BOTTOMLEFT", -24, -14)
  hint:SetPoint("RIGHT", line2, "RIGHT", 24, 0)
end

------------------------------------------------------------------------

------------------------------------------------------------------------
-- Sort popup
------------------------------------------------------------------------
function M.ToggleSortMenu()
  if sortMenu and sortMenu:IsShown() then
    sortMenu:Hide()
    sortMenuCatcher:Hide()
    return
  end
  if not sortMenu then
    sortMenu = CreatePanel(UIParent, COLOR.panel, COLOR.border)
    sortMenu:SetFrameStrata("TOOLTIP")
    sortMenu:SetWidth(160)
    sortMenu.options = {}
    for index, sort in ipairs(Engine.SORTS) do
      local option = CreateFrame("Button", nil, sortMenu)
      option:SetHeight(20)
      option:SetPoint("TOPLEFT", sortMenu, "TOPLEFT", 2, -2 - (index - 1) * 20)
      option:SetPoint("TOPRIGHT", sortMenu, "TOPRIGHT", -2, -2 - (index - 1) * 20)
      option.text = Font(option, "GameFontHighlightSmall", SORT_LABELS[sort] or sort, COLOR.softGold)
      option.text:SetPoint("LEFT", option, "LEFT", 6, 0)
      option:SetScript("OnClick", function()
        state.sort = sort
        ns.db.ui.sort = sort
        widgets.sortButton:SetText(SORT_LABELS[sort] or sort)
        fitButton(widgets.sortButton, 150)
        M.ToggleSortMenu()
        M.Refresh()
      end)
      option:SetScript("OnEnter", function(self) self.text:SetTextColor(unpack(COLOR.gold)) end)
      option:SetScript("OnLeave", function(self) self.text:SetTextColor(unpack(COLOR.softGold)) end)
      sortMenu.options[index] = option
    end
    sortMenuCatcher = CreateFrame("Button", nil, UIParent)
    sortMenuCatcher:SetFrameStrata("TOOLTIP")
    sortMenuCatcher:SetFrameLevel(sortMenu:GetFrameLevel() - 1)
    sortMenuCatcher:SetAllPoints(UIParent)
    sortMenuCatcher:SetScript("OnMouseDown", function() M.ToggleSortMenu() end)
  end
  sortMenu:SetPoint("TOPLEFT", sortButton, "BOTTOMLEFT", 0, -2)
  sortMenu:SetHeight(#Engine.SORTS * 20 + 4)
  sortMenu:Show()
  sortMenuCatcher:Show()
end

------------------------------------------------------------------------
-- Tabs
------------------------------------------------------------------------
local function makeTab(index)
  local tab = CreateFrame("Button", nil, tabsRow)
  tab:SetSize(110, 26)
  tab.bg = tab:CreateTexture(nil, "BACKGROUND")
  tab.bg:SetAllPoints(tab)
  tab.text = Font(tab, "GameFontHighlightSmall", "", COLOR.softGold)
  tab.text:SetPoint("CENTER", tab, "CENTER", 0, 0)
  tab:SetScript("OnClick", function(self)
    state.profession = self.profession
    ns.db.ui.profession = self.profession
    state.selectedId = nil
    M.Refresh()
  end)
  widgets.tabs[index] = tab
  return tab
end

local function layoutTabs(order)
  local x = 0
  for index, profession in ipairs(order) do
    local tab = widgets.tabs[index] or makeTab(index)
    tab.profession = profession
    tab.text:SetText(profession)
    tab.selected = profession == state.profession
    if tab.selected then
      tint(tab.bg, COLOR.selectedRow, 1)
      tab.text:SetTextColor(unpack(COLOR.gold))
    else
      tint(tab.bg, COLOR.panelDark, 0.9)
      tab.text:SetTextColor(unpack(COLOR.softGold))
    end
    tab:SetWidth(math.max(70, tab.text:GetStringWidth() + 26))
    tab:ClearAllPoints()
    tab:SetPoint("TOPLEFT", tabsRow, "TOPLEFT", x, 0)
    tab:Show()
    x = x + tab:GetWidth() + 2
  end
  for index = #order + 1, #widgets.tabs do
    widgets.tabs[index]:Hide()
  end
end

------------------------------------------------------------------------
-- Layout
------------------------------------------------------------------------
local function computeColumns(childW)
  local craftsW, profitW, saleW, costW = 44, 84, 84, 88
  if childW < 390 then
    craftsW, profitW, saleW, costW = 38, 74, 74, 78
  end
  local craftsR = childW - 6
  local profitR = craftsR - craftsW - 6
  local saleR = profitR - profitW - 8
  local costR = saleR - saleW - 8
  return {
    crafts = craftsR,
    profit = profitR,
    sale = saleR,
    cost = costR,
    nameRight = costR - costW - 8,
  }
end

local function layoutHeader(cols, childW)
  widgets.headerName:SetPoint("TOPLEFT", widgets.listHeader, "TOPLEFT", 30, 0)
  RightAnchor(widgets.headerCost, widgets.listHeader, cols.cost, 0)
  RightAnchor(widgets.headerSale, widgets.listHeader, cols.sale, 0)
  RightAnchor(widgets.headerProfit, widgets.listHeader, cols.profit, 0)
  RightAnchor(widgets.headerCrafts, widgets.listHeader, cols.crafts, 0)
end

local function layoutRow(row, cols, childW)
  row.name:SetWidth(math.max(20, cols.nameRight - 30))
  row.cost:SetPoint("TOPRIGHT", row, "TOPLEFT", cols.cost, -1)
  row.sale:SetPoint("TOPRIGHT", row, "TOPLEFT", cols.sale, -1)
  row.profit:SetPoint("TOPRIGHT", row, "TOPLEFT", cols.profit, -1)
  RightAnchor(row.crafts, row, cols.crafts, 0)
end

local function layout()
  if not frame then return end
  local w, h = frame:GetWidth(), frame:GetHeight()
  if not w or w < 50 then return end
  content = widgets.content
  content:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -38)
  content:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -18, 44)
  local contentW = content:GetWidth() - 2
  local contentH = content:GetHeight()

  -- Top row: tabs left, search / checkbox / sort right.
  topRow:ClearAllPoints()
  topRow:SetPoint("TOPLEFT", content, "TOPLEFT", 0, 0)
  topRow:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, 0)
  tabsRow:ClearAllPoints()
  tabsRow:SetPoint("TOPLEFT", topRow, "TOPLEFT", 0, 6)
  local narrow = contentW < 900
  tabsRow:SetWidth(math.max(10, contentW * (narrow and 0.36 or 0.45)))
  widgets.search:SetWidth(narrow and 130 or 170)
  widgets.sortButton:SetWidth(narrow and 128 or 150)
  widgets.search:ClearAllPoints()
  widgets.search:SetPoint("TOPRIGHT", topRow, "TOPRIGHT", 0, -6)
  -- UICheckButtonTemplate's label sits to the RIGHT of the 22px box, so anchor
  -- the checkbox by its LEFT edge and leave room for the label before search.
  widgets.onlyProfitable:ClearAllPoints()
  widgets.onlyProfitable:SetPoint("LEFT", widgets.search, "LEFT", narrow and -122 or -132, 0)
  widgets.sortButton:ClearAllPoints()
  widgets.sortButton:SetPoint("RIGHT", widgets.onlyProfitable, "LEFT", -8, -2)
  widgets.tabRule:ClearAllPoints()
  widgets.tabRule:SetPoint("TOPLEFT", tabsRow, "BOTTOMLEFT", 0, 0)
  widgets.tabRule:SetPoint("TOPRIGHT", topRow, "TOPRIGHT", 0, 0)

  -- Budget bar.
  budgetBar:ClearAllPoints()
  budgetBar:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -38)
  budgetBar:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, -38)
  local shortNote = contentW < 900
  widgets.feeNote:SetText(shortNote and "5% listing fee included" or "Every cost includes the 5% listing fee, paid upfront")

  -- Content panes.
  local panesTop = -78
  local panesBottom = -4
  local listW = math.floor(contentW * 0.525)
  local detailW = contentW - listW - 10
  listPane:ClearAllPoints()
  listPane:SetPoint("TOPLEFT", content, "TOPLEFT", 0, panesTop)
  listPane:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", -(detailW + 10), panesBottom)
  detailPane:ClearAllPoints()
  detailPane:SetPoint("TOPLEFT", content, "TOPLEFT", listW + 10, panesTop)
  detailPane:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", 0, panesBottom)

  local listInnerW = listPane:GetWidth()
  local listInnerH = listPane:GetHeight()
  local cols = computeColumns(listInnerW - 24)
  state.cols = cols
  widgets.listHeader:ClearAllPoints()
  widgets.listHeader:SetPoint("TOPLEFT", listPane, "TOPLEFT", 10, -2)
  widgets.listHeader:SetPoint("TOPRIGHT", listPane, "TOPRIGHT", -10, -2)
  layoutHeader(cols, listInnerW - 24)
  widgets.headerRule:ClearAllPoints()
  widgets.headerRule:SetPoint("TOPLEFT", widgets.listHeader, "BOTTOMLEFT", 0, 0)
  widgets.headerRule:SetPoint("TOPRIGHT", widgets.listHeader, "BOTTOMRIGHT", 0, 0)

  listScroll:SetFrameLevel(listPane:GetFrameLevel() + 2)
  detailScroll:SetFrameLevel(detailPane:GetFrameLevel() + 2)
  listScroll:ClearAllPoints()
  listScroll:SetPoint("TOPLEFT", widgets.headerRule, "BOTTOMLEFT", 0, -2)
  listScroll:SetPoint("BOTTOMRIGHT", listPane, "BOTTOMRIGHT", -8, 28)
  local listChildW = listScroll:GetWidth() - 16
  listChild:SetPoint("TOPLEFT", listScroll, "TOPLEFT", 0, 0)
  listChild:SetWidth(math.max(50, listChildW))
  state.listChildW = listChildW
  for _, row in ipairs(rows) do
    row:SetWidth(math.max(50, listChildW))
    layoutRow(row, cols, listChildW)
  end

  listFooter:ClearAllPoints()
  listFooter:SetPoint("BOTTOMLEFT", listPane, "BOTTOMLEFT", 10, 5)
  listFooter:SetPoint("BOTTOMRIGHT", listPane, "BOTTOMRIGHT", -10, 5)
  widgets.footerRule:ClearAllPoints()
  widgets.footerRule:SetPoint("BOTTOMLEFT", listPane, "BOTTOMLEFT", 0, 24)
  widgets.footerRule:SetPoint("BOTTOMRIGHT", listPane, "BOTTOMRIGHT", 0, 24)

  detailScroll:ClearAllPoints()
  detailScroll:SetPoint("TOPLEFT", detailPane, "TOPLEFT", 10, -10)
  detailScroll:SetPoint("BOTTOMRIGHT", detailPane, "BOTTOMRIGHT", -10, 10)
  local detailChildW = detailScroll:GetWidth() - 16
  detailChild:SetPoint("TOPLEFT", detailScroll, "TOPLEFT", 0, 0)
  detailChild:SetWidth(math.max(50, detailChildW))
  widgets.detail.childW = detailChildW

  -- Bottom bar.
  bottomBar:ClearAllPoints()
  bottomBar:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 18, 14)
  bottomBar:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -18, 14)

  -- Scan / empty bodies fill the content area.
  for _, body in ipairs({ widgets.scanBody, widgets.emptyBody }) do
    body:ClearAllPoints()
    body:SetPoint("TOPLEFT", content, "TOPLEFT", 0, panesTop)
    body:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", 0, panesBottom)
  end

  layoutTabs(ns.GetProfessionOrder())
  pcall(function() listScroll:UpdateScrollChildRect() end)
  pcall(function() detailScroll:UpdateScrollChildRect() end)
end

------------------------------------------------------------------------
-- List rendering
------------------------------------------------------------------------
local function updateRowSelection()
  for _, row in ipairs(rows) do
    local selected = row.entry and row.entry.recipe.id == state.selectedId
    if selected then
      row.selectedBar:Show()
      tint(row.highlight, COLOR.gold, 0.15)
    else
      row.selectedBar:Hide()
      if not row:IsMouseOver() then
        tint(row.highlight, COLOR.gold, 0)
      end
    end
  end
end

local function clearList()
  for _, row in ipairs(rows) do
    row:Hide()
    row.entry = nil
  end
end

local function addMessageRow(text, color)
  clearList()
  local row = rows[1] or buildRow(CreateFrame("Button", nil, listChild))
  row.entry = nil
  local childW = state.listChildW or 300
  row:SetWidth(math.max(50, childW))
  row:SetPoint("TOPLEFT", listChild, "TOPLEFT", 0, 0)
  row.name:SetWidth(math.max(20, childW - 30))
  row:Show()
  row.name:SetText(text)
  row.name:SetTextColor(unpack(color or COLOR.muted))
  row.icon:Hide()
  row.cost.Set(0, { 0, 0, 0, 0 })
  row.cost:Hide()
  row.sale:Hide()
  row.profit:Hide()
  row.crafts:SetText("")
  row:SetScript("OnEnter", nil)
  row:SetScript("OnLeave", nil)
  row:SetScript("OnClick", nil)
  listChild:SetHeight(ROW_H * 2)
  pcall(function() listScroll:UpdateScrollChildRect() end)
end

local function updateList()
  if not state.analysis then return end
  clearList()
  local entries = state.analysis.entries
  if #entries == 0 then
    if state.search ~= "" and state.search:match("%S") then
      addMessageRow("No learned recipes match \"" .. state.search .. "\".", COLOR.muted)
    elseif state.onlyProfitable then
      addMessageRow("No profitable recipes at the current prices. Untick \"Profitable only\" to see them all.", COLOR.muted)
    else
      addMessageRow("No recipes with auction data yet.", COLOR.muted)
    end
  else
    local childW = state.listChildW or 300
    for index, entry in ipairs(entries) do
      if index > 200 then break end
      local row = rows[index] or buildRow(CreateFrame("Button", nil, listChild))
      rows[index] = row
      row.entry = entry
      row:SetWidth(math.max(50, childW))
      row:Show()
      row.icon:SetTexture(ns.ItemIcon(entry.recipe.outputItemID))
      row.icon:Show()
      row.cost:Show()
      row.sale:Show()
      row.profit:Show()
      row.name:SetText(entry.recipe.name or "?")
      local qc = qualityColor(entry.recipe.quality)
      row.name:SetTextColor(unpack(qc))
      local color = entry.econ.profit < 0 and COLOR.loss or COLOR.white
      row.cost.Set(entry.econ.cost, COLOR.white)
      row.sale.Set(entry.econ.sale, COLOR.white)
      row.profit.Set(entry.econ.profit, entry.econ.profit < 0 and COLOR.loss or COLOR.green)
      row.crafts:SetText(Engine.commas(entry.plan.n))
      row.crafts:SetTextColor(unpack(COLOR.white))
      row:SetScript("OnEnter", function(self)
        tint(row.highlight, COLOR.gold, 0.07)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. (entry.recipe.outputItemID or 0))
        if not GameTooltip:IsVisible() then
          GameTooltip:SetText(entry.recipe.name or "", 1, 1, 1)
        end
        GameTooltip:AddLine(string.format("Profit %s per craft | %s crafts affordable",
          Engine.formatMoney(entry.econ.profit), Engine.commas(entry.plan.n)), 0.659, 0.6, 0.498, true)
        GameTooltip:Show()
      end)
      row:SetScript("OnLeave", function()
        tint(row.highlight, COLOR.gold, 0)
        GameTooltip:Hide()
      end)
      row:SetScript("OnClick", function(self)
        if self.entry then
          M.Select(self.entry.recipe.id)
        end
      end)
      row:SetPoint("TOPLEFT", listChild, "TOPLEFT", 0, -(index - 1) * ROW_H)
      row:SetHeight(ROW_H)
      if state.cols then
        layoutRow(row, state.cols, childW)
      end
      if entry.recipe.id == state.selectedId then
        row.selectedBar:Show()
        tint(row.highlight, COLOR.gold, 0.15)
      else
        row.selectedBar:Hide()
      end
    end
    listChild:SetHeight(math.max(math.min(#entries, 200), 1) * ROW_H)
    pcall(function() listScroll:UpdateScrollChildRect() end)
  end

  local hidden = state.analysis.hidden
  widgets.listFooter:SetText(Engine.hiddenSummary(hidden))
  updateRowSelection()
end

------------------------------------------------------------------------
-- Detail rendering
------------------------------------------------------------------------
local function hideReagentRows(from)
  for index = from, #widgets.detail.reagentRows do
    widgets.detail.reagentRows[index]:Hide()
  end
end

local function hideBuyRows(from)
  for index = from, #widgets.detail.buyRows do
    widgets.detail.buyRows[index]:Hide()
  end
end

local function nameOf(itemID, fallback)
  return fallback or ns.ItemName(itemID)
end

local function drawPlaceholder(title, text)
  local d = widgets.detail
  d.icon:Hide()
  d.name:Hide()
  d.meta:Hide()
  d.capReagents:Hide()
  d.capCostEach:Hide()
  d.reagentRule:Hide()
  hideReagentRows(1)
  for _, row in ipairs(d.kvRows) do row:Hide() end
  d.divider:Hide()
  d.planCaption:Hide()
  d.planNote:Hide()
  for _, row in ipairs(d.planRows) do row:Hide() end
  d.planEmpty:Hide()
  d.buyPanel:Hide()
  hideBuyRows(1)
  d.bagsLine:Hide()
  d.lossLine:Hide()
  d.trackButton:Hide()
  d.sendButton:Hide()
  d.sentNote:Hide()
  d.fineprint:Hide()
  d.placeholder:SetWidth(widgets.detail.childW - 20)
  d.placeholder:SetText(title .. "\n" .. (text or ""))
  LeftAnchor(d.placeholder, detailChild, 14, -16)
  d.placeholder:Show()
  detailChild:SetHeight(80)
  pcall(function() detailScroll:UpdateScrollChildRect() end)
end

function M.DrawDetail()
  local d = widgets.detail
  local entry = nil
  if state.analysis then
    for _, item in ipairs(state.analysis.entries) do
      if item.recipe.id == state.selectedId then
        entry = item
        break
      end
    end
  end
  if not entry then
    if state.analysis and #state.analysis.entries == 0 and #state.analysis.hidden == 0 then
      drawPlaceholder("Nothing to show",
        "No recipe matches the current search and filter. Clear the search or untick \"Profitable only\" to see more.")
    else
      drawPlaceholder("Nothing to show", "")
    end
    return
  end

  local recipe = entry.recipe
  local econ = entry.econ
  local plan = entry.plan
  local childW = widgets.detail.childW
  local labelR = math.min(170, math.floor(childW * 0.52))
  local valueL = labelR + 10
  local y = 14

  -- Heading
  d.icon:SetTexture(ns.ItemIcon(recipe.outputItemID))
  d.icon:Show()
  d.icon:ClearAllPoints()
  d.icon:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 0, -y)
  d.name:SetText(recipe.name or "?")
  d.name:SetTextColor(unpack(qualityColor(recipe.quality)))
  d.name:ClearAllPoints()
  d.name:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 46, -y - 2)
  d.meta:SetText((state.profession or "Crafting") .. " - makes " .. Engine.commas(econ.yieldCount))
  d.meta:ClearAllPoints()
  d.meta:SetPoint("TOPLEFT", d.name, "BOTTOMLEFT", 0, -3)
  y = y + 46

  -- Reagents
  LeftAnchor(d.capReagents, detailChild, 0, -y)
  RightAnchor(d.capCostEach, detailChild, childW, -y)
  d.reagentRule:ClearAllPoints()
  d.reagentRule:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 0, -y - 15)
  d.reagentRule:SetPoint("TOPRIGHT", detailChild, "TOPLEFT", childW, -y - 15)
  y = y + 20

  local usedOwned = state.useOwned
  local ownBags = state.owned and state.owned.bags or {}
  local ownBank = state.owned and state.owned.bank or {}
  local rowIndex = 0
  for _, line in ipairs(econ.lines) do
    rowIndex = rowIndex + 1
    local row = makeReagentRow(rowIndex)
    row:Show()
    row.icon:SetTexture(ns.ItemIcon(line.itemID))
    row.name:SetText(line.qty .. " x " .. nameOf(line.itemID, line.name))
    local own = ""
    local bags = ownBags[line.itemID] or 0
    local bank = ownBank[line.itemID] or 0
    if usedOwned and (bags > 0 or bank > 0) then
      if bank > 0 then
        own = (bags > 0 and (bags .. " in bags, ") or "") .. bank .. " in bank"
      else
        own = bags .. " in bags"
      end
    end
    row.own:SetText(own)
    if own == "" then
      row.own:Hide()
    else
      row.own:Show()
    end
    row:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 0, -y - 3)
    row:SetPoint("TOPRIGHT", detailChild, "TOPRIGHT", 0, -y - 3)
    row.cost.Set(line.qty * line.price, COLOR.white)
    row.cost:ClearAllPoints()
    row.cost:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, -3)
    y = y + 20
  end
  hideReagentRows(rowIndex + 1)
  y = y + 6

  -- Key/value readout
  local kvData = {
    { label = "Sale price", money = econ.sale, hint = Engine.commas(econ.supply) .. " on AH", color = COLOR.white },
    { label = "Reagent cost", money = econ.reagent, hint = "", color = COLOR.white },
    { label = "Listing fee (5%, upfront)", money = econ.fee, hint = "", color = COLOR.white },
    { label = "Profit per craft", money = econ.profit,
      hint = Engine.formatPercent(econ.margin) .. " margin",
      color = econ.profit < 0 and COLOR.loss or (econ.profit > 0 and COLOR.green or COLOR.white) },
  }
  for index, data in ipairs(kvData) do
    local row = d.kvRows[index]
    row:Show()
    row:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 0, -y)
    row:SetPoint("TOPRIGHT", detailChild, "TOPRIGHT", 0, -y)
    RightAnchor(row.label, row, labelR, 0)
    row.valueMoney:ClearAllPoints()
    row.valueMoney:SetPoint("TOPLEFT", row, "TOPLEFT", valueL, 0)
    row.valueMoney.Set(data.money, data.color)
    row.valueMoney:Show()
    row.valueText:Hide()
    if data.hint ~= "" then
      row.hint:SetText(data.hint)
      row.hint:ClearAllPoints()
      row.hint:SetPoint("LEFT", row.valueMoney, "RIGHT", 6, 0)
      row.hint:Show()
    else
      row.hint:Hide()
    end
    y = y + 19
  end

  -- Divider + plan
  d.divider:ClearAllPoints()
  d.divider:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 0, -y - 2)
  d.divider:SetPoint("TOPRIGHT", detailChild, "TOPRIGHT", 0, -y - 2)
  y = y + 10

  LeftAnchor(d.planCaption, detailChild, 0, -y)
  d.planCaption:SetText("Plan for " .. Engine.formatCompact(state.budgetShown or state.budget))
  RightAnchor(d.planNote, detailChild, childW, -y)
  d.planNote:SetText(state.useOwned and "your reagents first" or "auction prices")
  y = y + 20

  if plan.n == 0 then
    for _, row in ipairs(d.planRows) do row:Hide() end
    d.planEmpty:SetText("No crafts fit " .. Engine.formatCompact(state.budget) ..
      " once reagents and fees are paid. Raise the budget or tick \"Use reagents I already own\".")
    d.planEmpty:ClearAllPoints()
    d.planEmpty:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 0, -y)
    d.planEmpty:SetPoint("RIGHT", detailChild, "RIGHT", 0, 0)
    d.planEmpty:SetWidth(childW - 4)
    d.planEmpty:Show()
    y = y + d.planEmpty:GetStringHeight() + 10
  else
    d.planEmpty:Hide()
    local profitColor = plan.profit < 0 and COLOR.loss or (plan.profit > 0 and COLOR.green or COLOR.white)
    local planData = {
      { label = "Crafts affordable", text = Engine.commas(plan.n), big = true },
      { label = "Expected profit", money = plan.profit, color = profitColor },
      { label = "Total cost, fees included", money = plan.cost, color = COLOR.white },
      { label = "Gold left", money = plan.remainder, color = COLOR.white },
    }
    for index, data in ipairs(planData) do
      local row = d.planRows[index]
      row:Show()
      row:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 0, -y)
      row:SetPoint("TOPRIGHT", detailChild, "TOPRIGHT", 0, -y)
      RightAnchor(row.label, row, labelR, 0)
      if data.text then
        row.valueText:SetText(data.text)
        if data.big then
          row.valueText:SetFontObject("GameFontNormalLarge")
        else
          row.valueText:SetFontObject("GameFontHighlight")
        end
        row.valueText:SetTextColor(unpack(COLOR.white))
        row.valueText:ClearAllPoints()
        row.valueText:SetPoint("TOPLEFT", row, "TOPLEFT", valueL, 0)
        row.valueText:Show()
        row.valueMoney:Hide()
        y = y + (data.big and 24 or 19)
      else
        row.valueMoney:ClearAllPoints()
        row.valueMoney:SetPoint("TOPLEFT", row, "TOPLEFT", valueL, 0)
        row.valueMoney.Set(data.money, data.color)
        row.valueMoney:Show()
        row.valueText:Hide()
        y = y + 19
      end
    end
  end
  y = y + 8

  -- Buy list
  local buys = Engine.buyList(plan)
  if plan.n > 0 and #buys > 0 then
    local rowH = 20
    local panelH = 22 + #buys * rowH + 8
    d.buyPanel:Show()
    d.buyPanel:ClearAllPoints()
    d.buyPanel:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 0, -y)
    d.buyPanel:SetPoint("TOPRIGHT", detailChild, "TOPRIGHT", 0, -y)
    d.buyPanel:SetHeight(panelH)
    LeftAnchor(d.capBuy, d.buyPanel, 8, -6)
    RightAnchor(d.capBuyCost, d.buyPanel, childW - 10, -6)
    for index, item in ipairs(buys) do
      local row = makeBuyRow(index)
      row:Show()
      row.icon:SetTexture(ns.ItemIcon(item.itemID))
      row.name:SetText(item.qty .. " x " .. nameOf(item.itemID, item.name))
      row:SetPoint("TOPLEFT", d.buyPanel, "TOPLEFT", 8, -22 - (index - 1) * rowH)
      row:SetPoint("TOPRIGHT", d.buyPanel, "TOPRIGHT", -10, -22 - (index - 1) * rowH)
      row.cost:ClearAllPoints()
      row.cost:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, -3)
      row.cost.Set(item.cost, COLOR.white)
    end
    hideBuyRows(#buys + 1)
    y = y + panelH + 8
  else
    d.buyPanel:Hide()
    hideBuyRows(1)
  end

  -- Bags note
  local bagsText = nil
  if plan.n > 0 and state.useOwned then
    if #buys == 0 then
      bagsText = "Your bags and bank cover every reagent for these crafts, so the only cost is " ..
        Engine.formatCompact(plan.cost) .. " in listing fees."
    elseif plan.savings > 0 then
      local parts = {}
      for _, line in ipairs(plan.lines) do
        if line.free > 0 then
          parts[#parts + 1] = line.free .. " x " .. nameOf(line.itemID, line.name)
        end
      end
      if #parts > 0 then
        bagsText = "From your bags and bank: " .. table.concat(parts, ", ") ..
          " (worth " .. Engine.formatCompact(plan.savings) .. ")."
      end
    end
  end
  if bagsText then
    d.bagsLine:SetText(bagsText)
    d.bagsLine:ClearAllPoints()
    d.bagsLine:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 0, -y)
    d.bagsLine:SetPoint("RIGHT", detailChild, "RIGHT", 0, 0)
    d.bagsLine:SetWidth(childW - 4)
    d.bagsLine:Show()
    y = y + d.bagsLine:GetStringHeight() + 8
  else
    d.bagsLine:Hide()
  end

  -- Loss warning
  if econ.profit < 0 then
    d.lossLine:SetText("This recipe loses " .. Engine.formatCompact(-econ.profit) .. " per craft at current prices.")
    d.lossLine:ClearAllPoints()
    d.lossLine:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 0, -y)
    d.lossLine:SetPoint("RIGHT", detailChild, "RIGHT", 0, 0)
    d.lossLine:SetWidth(childW - 4)
    d.lossLine:Show()
    y = y + d.lossLine:GetStringHeight() + 8
  else
    d.lossLine:Hide()
  end

  -- Actions + fine print (only when there is a plan)
  if plan.n > 0 then
    local function saveCurrentPlan()
      return ns.SavePlan(entry, plan, {
        profession = state.profession,
        budget = state.budgetShown,
        useOwned = state.useOwned,
      })
    end
    d.trackButton:ClearAllPoints()
    d.trackButton:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 0, -y)
    d.trackButton:SetScript("OnClick", function()
      local record = saveCurrentPlan()
      if not record or not ns.Bridge or not ns.Bridge.TrackPlan then
        return
      end
      local entry = ns.Bridge.TrackPlan(record)
      local message = entry and "Added to the SuppleForever tracker."
        or "Could not add this recipe to the SuppleForever tracker."
      d.sentNote:SetText(message)
      d.sentNote:Show()
      C_Timer.After(3, function()
        if d.sentNote:GetText() == message then
          d.sentNote:Hide()
        end
      end)
    end)
    d.trackButton:Show()
    d.sendButton:ClearAllPoints()
    d.sendButton:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 116, -y)
    d.sendButton:SetScript("OnClick", function()
      local message = Engine.buyListMessage(recipe.name, plan)
      if message then
        saveCurrentPlan()
        print(message)
        d.sentNote:SetText("Buy list sent to chat and saved.")
        d.sentNote:Show()
        C_Timer.After(3, function()
          if d.sentNote:GetText() == "Buy list sent to chat and saved." then
            d.sentNote:Hide()
          end
        end)
      end
    end)
    d.sendButton:Show()
    d.sentNote:ClearAllPoints()
    d.sentNote:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 0, -y - 22)
    y = y + 44

    d.fineprint:SetText("Assumes every item sells at " .. Engine.formatCompact(econ.sale) ..
      ". An unsold listing loses the " .. Engine.formatCompact(econ.fee) .. " fee.")
    d.fineprint:ClearAllPoints()
    d.fineprint:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 0, -y)
    d.fineprint:SetPoint("RIGHT", detailChild, "RIGHT", 0, 0)
    d.fineprint:SetWidth(childW - 4)
    d.fineprint:Show()
    y = y + d.fineprint:GetStringHeight() + 10
  else
    d.trackButton:Hide()
    d.sendButton:Hide()
    d.sentNote:Hide()
    d.fineprint:Hide()
  end

  d.placeholder:Hide()
  detailChild:SetHeight(y + 12)
  pcall(function() detailScroll:UpdateScrollChildRect() end)
end

------------------------------------------------------------------------
-- Status bar
------------------------------------------------------------------------
local function updatePurse()
  widgets.purseMoney.Set(ns.GetGold(), COLOR.white)
end

local function updateStatusText()
  local text, color = "", COLOR.muted
  if state.scanning then
    local total = state.scanTotal or 0
    if state.scanPhase == "items" then
      text = "Scanning: preparing item data"
    else
      text = "Scanning: " .. Engine.commas(state.scanDone or 0) .. " of " .. Engine.commas(total) .. " items checked"
    end
    color = COLOR.muted
  elseif state.scanStoppedReason then
    local reason = state.scanStoppedReason
    if reason == "the Auction House is not open" then
      text = "Open the Auction House first."
      color = COLOR.loss
    elseif reason == "cancelled" then
      text = "Scan cancelled." .. (ns.db.priceScannedAt and (" Showing prices from " ..
        Engine.formatAge(time() - ns.db.priceScannedAt) .. ".") or "")
      color = COLOR.amber
    else
      text = "Scan stopped: " .. reason .. ". Showing prices from " ..
        Engine.formatAge(time() - (ns.db.priceScannedAt or time())) .. "."
      color = COLOR.loss
    end
  elseif ns.db.priceScannedAt then
    local age = time() - ns.db.priceScannedAt
    text = "Prices scanned " .. Engine.formatAge(age)
    color = Engine.isStale(age) and COLOR.amber or COLOR.muted
  else
    text = "No prices recorded yet"
    color = COLOR.muted
  end
  widgets.statusText:SetText(text)
  widgets.statusText:SetTextColor(unpack(color))
end

local function updateScanButton()
  if state.scanning then
    widgets.scanButton:Disable()
    widgets.scanButton:SetText("Scanning...")
  else
    widgets.scanButton:Enable()
    widgets.scanButton:SetText("Scan Auction House")
  end
  fitButton(widgets.scanButton, 150)
end

------------------------------------------------------------------------
-- Refresh
------------------------------------------------------------------------
local function resolveProfession()
  local order = ns.GetProfessionOrder()
  if #order == 0 then
    state.profession = nil
    return order
  end
  local found = nil
  for _, profession in ipairs(order) do
    if profession == state.profession then found = profession end
  end
  if not found then
    state.profession = order[1]
  end
  return order
end

function M.Refresh()
  if not frame or not ns.ready then return end
  if not frame:IsShown() then return end
  updatePurse()
  updateStatusText()
  updateScanButton()

  local order = resolveProfession()
  layoutTabs(order)

  if state.scanning then
    widgets.scanBody:Show()
    widgets.emptyBody:Hide()
    topRow:Hide()
    budgetBar:Hide()
    listPane:Hide()
    detailPane:Hide()
    M.DrawProgress()
    return
  end

  widgets.scanBody:Hide()
  topRow:Show()
  budgetBar:Show()

  if not ns.db.priceScannedAt then
    widgets.emptyBody:Show()
    listPane:Hide()
    detailPane:Hide()
    return
  end
  widgets.emptyBody:Hide()
  listPane:Show()
  detailPane:Show()

  if #order == 0 then
    state.analysis = nil
    addMessageRow("Open a profession window (Tailoring, Leatherworking, Blacksmithing, Alchemy, Engineering) to capture your recipes.", COLOR.muted)
    widgets.listFooter:SetText("")
    drawPlaceholder("No recipes captured yet",
      "Open your profession window in game once and SuppleForever records every recipe your character has learned.")
    return
  end

  -- Recompute the analysis for the selected profession.
  local all = ns.GetAllRecipes()
  local recipes = all.byProfession[state.profession] or {}
  local itemIDs = ns.GetCatalogueItemIDs()
  local owned = ns.GetOwnedCounts(itemIDs)
  state.owned = owned
  state.budgetShown = state.useAllGold and ns.GetGold() or state.budget
  -- No vendor-price fallback: GetItemInfo returns what a vendor pays you,
  -- roughly a quarter of what they charge, so it would overstate profit.
  -- Reagents with no listing hide the recipe instead.
  state.analysis = Engine.analyze(recipes, ns.db.prices, owned.combined, state.budgetShown, {
    useOwned = state.useOwned,
    onlyProfitable = state.onlyProfitable,
    search = state.search,
    sort = state.sort,
  })

  -- Keep a valid selection.
  local found = nil
  for _, entry in ipairs(state.analysis.entries) do
    if entry.recipe.id == state.selectedId then found = true end
  end
  if not found then
    state.selectedId = state.analysis.entries[1] and state.analysis.entries[1].recipe.id or nil
  end

  updateList()
  M.DrawDetail()
end

------------------------------------------------------------------------
-- Scan hooks
------------------------------------------------------------------------
function M.DrawProgress()
  if not widgets.scanBody then return end
  widgets.scanBody:Show()
  local total = math.max(1, state.scanTotal or 1)
  local done = state.scanDone or 0
  if state.scanPhase == "items" then
    widgets.scanLabel:SetText("Preparing item data...")
  else
    widgets.scanLabel:SetText(Engine.commas(done) .. " of " .. Engine.commas(total) .. " items checked")
  end
  local pct = math.min(1, done / total)
  widgets.scanFill:SetWidth(math.max(2, math.floor((widgets.scanBar:GetWidth() - 2) * pct)))
end

function M.OnScanProgress(payload)
  payload = payload or {}
  state.scanning = true
  state.scanDone = payload.done or state.scanDone
  state.scanTotal = payload.total or state.scanTotal
  state.scanPhase = payload.phase or state.scanPhase
  if frame and frame:IsShown() then
    M.Refresh()
  end
end

function M.OnScanFinished(result)
  result = result or {}
  local wasScanning = state.scanning
  state.scanning = false
  if result.ok then
    state.scanStoppedReason = nil
    M.Refresh()
    return
  end
  if wasScanning or result.reason then
    state.scanStoppedReason = result.reason
  end
  M.Refresh()
end

function M.StartScan()
  if state.scanning then return end
  state.scanning = true
  state.scanStoppedReason = nil
  state.scanDone = 0
  local started = ns.Scanner.Start()
  if not started then
    -- Scanner reported the reason via OnScanFinished already.
    return
  end
  M.Refresh()
end

------------------------------------------------------------------------
-- Window plumbing
------------------------------------------------------------------------
function M.SetEnabled(enabled)
  uiEnabled = enabled and true or false
  if not uiEnabled then
    M.Hide()
  end
end

function M.IsEnabled()
  return uiEnabled
end

function M.Show()
  if not uiEnabled or not frame or not ns.ready then return end
  local ui = ns.db.ui
  state.onlyProfitable = ui.onlyProfitable ~= false
  state.useOwned = ui.useOwned == true
  state.sort = ui.sort or "profit"
  state.useAllGold = ui.useAllGold ~= false
  state.budget = ui.budget or 0
  state.profession = ui.profession
  widgets.onlyProfitable:SetChecked(state.onlyProfitable)
  widgets.ownedCheck:SetChecked(state.useOwned)
  widgets.sortButton:SetText(SORT_LABELS[state.sort] or state.sort)
  fitButton(widgets.sortButton, 150)
  M.SyncBudgetBoxes()
  local point = ui.point
  if type(point) == "table" and point.point then
    frame:ClearAllPoints()
    frame:SetPoint(point.point, UIParent, point.relativePoint or point.relative or "CENTER", point.x or 0, point.y or 0)
  end
  frame:SetSize(ui.width or DEFAULT_W, ui.height or DEFAULT_H)
  frame:Show()
  M.Refresh()
end

function M.Hide()
  if not frame then return end
  if sortMenu then
    sortMenu:Hide()
    sortMenuCatcher:Hide()
  end
  frame:Hide()
end

function M.Toggle()
  if not uiEnabled then return end
  if frame and frame:IsShown() then
    M.Hide()
  else
    M.Show()
  end
end

function M.Select(id)
  state.selectedId = id
  updateRowSelection()
  M.DrawDetail()
end

function M.SyncBudgetBoxes()
  if not widgets.budgetG then return end
  local budget = state.useAllGold and ns.GetGold() or state.budget
  state.budgetShown = budget
  local m = Engine.moneyParts(budget)
  syncingBudget = true
  widgets.budgetG:SetText(tostring(m.gold))
  widgets.budgetS:SetText(tostring(m.silver))
  widgets.budgetC:SetText(tostring(m.copper))
  -- WoW may dispatch OnTextChanged after SetText returns, so release the guard
  -- on the next tick rather than immediately.
  C_Timer.After(0.1, function() syncingBudget = false end)
end

function M.OnMoneyChanged()
  if not frame or not frame:IsShown() then return end
  if state.useAllGold then
    M.SyncBudgetBoxes()
  end
  M.Refresh()
end

-- Position/size snapshot for SavedVariables (called by ns.SaveWindowLayout).
function M.GetLayout()
  if not frame then return nil end
  local point, relativeTo, relativePoint, x, y = frame:GetPoint(1)
  return {
    width = math.floor(frame:GetWidth() or DEFAULT_W),
    height = math.floor(frame:GetHeight() or DEFAULT_H),
    point = {
      point = point,
      relativePoint = relativePoint,
      x = math.floor(x or 0),
      y = math.floor(y or 0),
    },
  }
end

function M.Init()
  if frame then return end
  buildFrame()
  widgets.content = CreateFrame("Frame", nil, frame)
  widgets.content:SetFrameLevel(frame:GetFrameLevel() + 5)
  content = widgets.content
  buildTopRow(content)
  buildBudgetBar(content)
  buildListPane(content)
  buildDetailPane(content)
  buildBottomBar(content)
  buildScanBody(content)
  buildEmptyBody(content)

  frame:SetScript("OnShow", function()
    M.SyncBudgetBoxes()
    M.Refresh()
  end)
  frame:SetScript("OnHide", function()
    if sortMenu then
      sortMenu:Hide()
      sortMenuCatcher:Hide()
    end
    ns.SaveWindowLayout()
  end)
  frame:SetScript("OnSizeChanged", function(_, w, h)
    if w and w > 50 and ns.ready then
      ns.db.ui.width = math.floor(w)
      ns.db.ui.height = math.floor(h)
    end
    layout()
    M.Refresh()
  end)
  layout()
end
