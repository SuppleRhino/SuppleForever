-- Offline smoke test for the whole SuppleStonks add-on (Engine + Core +
-- Recipes + Scanner + UI): fakes the WoW Forever client, then drives
-- ADDON_LOADED, recipe capture and a full auction scan, and checks what lands
-- in SavedVariables and chat.
-- Run: node run.mjs ..\smoke_addon.lua
local realPrint = print
local printed = {}
print = function(...)
  local parts = {}
  for i = 1, select("#", ...) do
    parts[#parts + 1] = tostring(select(i, ...))
  end
  printed[#printed + 1] = table.concat(parts, " ")
end

local now = 1000
function GetTime() return now end
time = os.time
date = os.date
local timers = {}
C_Timer = {
  After = function(delay, fn)
    timers[#timers + 1] = { at = now + delay, fn = fn }
  end,
}
local function runTimers(limit)
  local steps = 0
  while #timers > 0 and steps < limit do
    table.sort(timers, function(a, b) return a.at < b.at end)
    local t = table.remove(timers, 1)
    if t.at > now then now = t.at end
    t.fn()
    steps = steps + 1
  end
  return steps
end

------------------------------------------------------------------------
-- Minimal WoW fakes
------------------------------------------------------------------------
local function newFontString(parent)
  local fs = {
    text = "",
    parent = parent,
  }
  function fs:SetText(text) fs.text = tostring(text or "") end
  function fs:GetText() return fs.text end
  function fs:SetTextColor() end
  function fs:SetShadowColor() end
  function fs:SetShadowOffset() end
  function fs:SetAlpha() end
  function fs:SetFontObject() end
  function fs:SetWordWrap() end
  function fs:SetJustifyH() end
  function fs:SetWidth(w) fs.w = w end
  function fs:SetHeight(h) fs.h = h end
  function fs:ClearAllPoints() end
  function fs:SetPoint() end
  function fs:Show() fs.shown = true end
  function fs:Hide() fs.shown = false end
  function fs:GetStringWidth() return #fs.text * 5 end
  function fs:GetStringHeight() return 10 end
  return fs
end

local function newTexture(parent)
  local tex = { parent = parent }
  function tex:SetColorTexture() end
  function tex:SetTexture() end
  function tex:SetTexCoord() end
  function tex:SetVertexColor() end
  function tex:SetAlpha() end
  function tex:SetVertexColor() end
  function tex:SetDrawLayer() end
  function tex:SetSize(w, h) tex.w, tex.h = w, h end
  function tex:SetWidth(w) tex.w = w end
  function tex:SetHeight(h) tex.h = h end
  function tex:ClearAllPoints() end
  function tex:SetPoint() end
  function tex:SetAllPoints() end
  function tex:Show() tex.shown = true end
  function tex:Hide() tex.shown = false end
  function tex:SetShown(v) if v then tex:Show() else tex:Hide() end end
  function tex:GetWidth() return tex.w or 0 end
  function tex:GetHeight() return tex.h or 0 end
  return tex
end

local createdFrames = {}
local function newFrame(frameType, name)
  local f = {
    frameType = frameType,
    name = name,
    scripts = {},
    events = {},
    children = {},
    shown = false,
    w = 100,
    h = 100,
    level = 0,
    text = "",
  }
  function f:SetScript(kind, fn) f.scripts[kind] = fn end
  function f:HookScript(kind, fn) f.scripts[kind] = fn end
  function f:GetScript(kind) return f.scripts[kind] end
  function f:RegisterEvent(ev) f.events[ev] = true end
  function f:UnregisterEvent(ev) f.events[ev] = nil end
  function f:SetSize(w, h) f.w, f.h = w or f.w, h or f.h end
  function f:SetWidth(w) f.w = w end
  function f:SetHeight(h) f.h = h end
  function f:GetWidth() return f.w end
  function f:GetHeight() return f.h end
  function f:GetSize() return f.w, f.h end
  function f:SetPoint(point, rel, relPoint, x, y)
    f.point, f.rel, f.relPoint, f.x, f.y = point, rel, relPoint, x, y
  end
  function f:GetPoint(index)
    return f.point or "CENTER", nil, f.relPoint or "CENTER", f.x or 0, f.y or 0
  end
  function f:GetNumPoints() return f.point and 1 or 0 end
  function f:ClearAllPoints() f.point = nil end
  function f:SetAllPoints() end
  function f:Show() f.shown = true; if f.scripts.OnShow then f.scripts.OnShow(f) end end
  function f:Hide() f.shown = false; if f.scripts.OnHide then f.scripts.OnHide(f) end end
  function f:SetShown(v) if v then f:Show() else f:Hide() end end
  function f:IsShown() return f.shown and true or false end
  function f:IsVisible() return f.shown and 1 or 0 end
  function f:IsMouseOver() return false end
  function f:CreateTexture(layer) local t = newTexture(f); f.children[#f.children + 1] = t; return t end
  function f:CreateFontString(layer, drawLayer, fontObject)
    local fs = newFontString(f)
    f.children[#f.children + 1] = fs
    return fs
  end
  function f:CreateFrame(t, n) local c = newFrame(t, n); c:SetParent(f); return c end
  function f:SetParent() end
  function f:GetParent() return UIParent end
  function f:GetObjectType() return f.frameType or "Frame" end
  function f:GetName() return f.name end
  function f:SetFrameStrata() end
  function f:GetFrameLevel() return f.level end
  function f:SetFrameLevel(level) f.level = level end
  function f:SetAlpha() end
  function f:SetToplevel() end
  function f:SetClampedToScreen() end
  function f:EnableMouse() end
  function f:EnableMouseWheel() end
  function f:SetMovable() end
  function f:SetResizable() end
  function f:SetResizeBounds() end
  function f:SetMinResize() end
  function f:SetMaxResize() end
  function f:RegisterForDrag() end
  function f:RegisterForClicks() end
  function f:SetBackdrop() end
  function f:SetScrollChild(child) f.scrollChild = child end
  function f:GetScrollChild() return f.scrollChild end
  function f:UpdateScrollChildRect() end
  function f:GetVerticalScroll() return 0 end
  function f:SetVerticalScroll() end
  function f:SetAutoFocus() end
  function f:SetNumeric() end
  function f:SetMaxLetters() end
  function f:SetFontObject() end
  function f:GetFontObject() return "GameFontHighlight" end
  function f:HasFocus() return false end
  function f:ClearFocus() end
  function f:SetText(text)
    local old = f.text
    f.text = tostring(text or "")
    -- WoW fires OnTextChanged for programmatic EditBox writes too; this is
    -- what makes the budget sync guard necessary.
    if f.frameType == "EditBox" and f.scripts.OnTextChanged and f.text ~= old then
      f.scripts.OnTextChanged(f, false)
    end
  end
  function f:GetText() return f.text end
  function f:GetTextWidth() return #f.text * 6 end
  function f:GetFontString()
    for _, child in ipairs(f.children or {}) do
      if type(child.GetStringWidth) == "function" then return child end
    end
    return nil
  end
  function f:GetNumber() return tonumber(f.text) or 0 end
  function f:SetChecked(v) f.checked = v and true or false end
  function f:GetChecked() return f.checked end
  function f:Disable() f.disabled = true end
  function f:Enable() f.disabled = false end
  function f:IsEnabled() return not f.disabled end
  function f:SetEnabled(v) f.disabled = not v end
  function f:StartMoving() end
  function f:StartSizing() end
  function f:StopMovingOrSizing() end
  function f:SetNormalTexture(asset)
    assert(type(asset) == "string" or type(asset) == "number",
      "SetNormalTexture expects an asset path or file ID, got " .. type(asset))
  end
  function f:SetHighlightTexture() end
  function f:SetPushedTexture() end
  function f:GetScale() return 1 end
  if name then _G[name] = f end
  createdFrames[#createdFrames + 1] = f
  return f
end

function CreateFrame(frameType, name, parent, template)
  return newFrame(frameType, name)
end

UIParent = newFrame("Frame", "UIParent")
UIParent.shown = true
UISpecialFrames = {}
GameTooltip = {
  SetOwner = function() end,
  SetText = function() end,
  AddLine = function() end,
  SetHyperlink = function() end,
  Show = function() end,
  Hide = function() end,
  IsVisible = function() return false end,
}
function SearchBoxTemplate_OnTextChanged() end
SlashCmdList = {}
Enum = { AuctionHouseSortOrder = { Price = 0, Name = 1 } }
function UnitName() return "Banshee", "Said" end
function GetRealmName() return "Forever" end
function UnitClass() return "Priest", "PRIEST", 5 end
function GetMoney() return 123456 end
function GetItemCount() return 7 end

------------------------------------------------------------------------
-- Item cache: 2996 starts uncached, everything else is cached.
------------------------------------------------------------------------
local itemInfo = {
  [2569] = { name = "Linen Boots", quality = 2, itemLevel = 13, icon = 132543, sell = 25 },
  [2568] = { name = "Brown Linen Vest", quality = 1, itemLevel = 8, icon = 135009, sell = 30 },
  [2996] = { name = "Bolt of Linen Cloth", quality = 1, itemLevel = 10, icon = 132890, sell = 25 },
  [6260] = { name = "Blue Thread", quality = 1, itemLevel = 0, icon = 133807, sell = 50 },
}
local cached = { [2569] = true, [2568] = true, [6260] = true }

function GetItemInfo(id)
  local info = itemInfo[id]
  if not info or not cached[id] then return nil end
  return info.name, "|cnIQ" .. info.quality .. ":|Hitem:" .. id .. "|h[" .. info.name .. "]|h|r", info.quality,
    info.itemLevel, 0, "Trade Goods", "Cloth", 20, "INVTYPE_NON_EQUIP_IGNORE", info.icon, info.sell
end

C_Item = {
  IsItemDataCachedByID = function(id) return cached[id] == true end,
  RequestLoadItemDataByID = function(id)
    C_Timer.After(0.5, function()
      cached[id] = true
    end)
  end,
  GetItemNameByID = function(id)
    local info = itemInfo[id]
    return info and info.name
  end,
  GetItemIconByID = function(id)
    local info = itemInfo[id]
    return info and info.icon
  end,
}

local ahOpen = false
AuctionHouseFrame = { IsShown = function() return ahOpen end }
ProfessionsFrame = { IsShown = function() return true end }

------------------------------------------------------------------------
-- Trade skill fake: 2385 not learned, 2386 Linen Boots, 2387 Vest.
------------------------------------------------------------------------
local recipeIDs = { 2385, 2386, 2387, 2388 }
C_TradeSkillUI = {
  GetBaseProfessionInfo = function()
    return { professionID = 197, professionName = "Tailoring", skillLevel = 118, maxSkillLevel = 150, isPrimaryProfession = true }
  end,
  -- GetFilteredRecipeIDs reflects the window's active search/category filter;
  -- the add-on must use GetAllRecipeIDs and filter on learned.
  GetFilteredRecipeIDs = function() return { 2387 } end,
  GetAllRecipeIDs = function() return recipeIDs end,
  GetRecipeInfo = function(id)
    if id == 2385 or id == 2388 then
      return { recipeID = id, name = "Fancy Vest", learned = false, icon = 1 }
    elseif id == 2386 then
      return { recipeID = id, name = "Linen Boots", learned = true, icon = 132543,
        hyperlink = "|cnIQ2:|Hitem:2569::::::::17:1487:::::::::|h[Linen Boots]|h|r" }
    else
      return { recipeID = id, name = "Brown Linen Vest", learned = true, icon = 135009,
        hyperlink = "|cnIQ1:|Hitem:2568::::::::17:1487:::::::::|h[Brown Linen Vest]|h|r" }
    end
  end,
  GetRecipeSchematic = function(id)
    if id == 2386 then
      return { recipeID = id, outputItemID = 2569, quantityMin = 1, quantityMax = 1,
        reagentSlotSchematics = { { required = true, quantityRequired = 3, reagents = { { itemID = 2996 } } } } }
    else
      return { recipeID = id, outputItemID = 2568, quantityMin = 1, quantityMax = 1,
        reagentSlotSchematics = {
          { required = true, quantityRequired = 1, reagents = { { itemID = 2996 } } },
          { required = true, quantityRequired = 1, reagents = { { itemID = 6260 } } },
        } }
    end
  end,
  GetRecipeCooldown = function() return nil end,
}

------------------------------------------------------------------------
-- Auction house fake: summary rows for every requested key.
------------------------------------------------------------------------
local summary = {
  [2569] = { price = 200, qty = 99 },
  [2568] = { price = 76, qty = 83 },
  [2996] = { price = 47, qty = 10273 },
  [6260] = { price = 5, qty = 40 },
}
local browseRows = {}
local sentSorts = nil
local ah = {
  MakeItemKey = function(id)
    return { itemID = id, itemLevel = (cached[id] and itemInfo[id] and itemInfo[id].itemLevel) or 0, itemSuffix = 0, battlePetSpeciesID = 0 }
  end,
  GetItemKeyInfo = function(key)
    local info = itemInfo[key.itemID]
    if not info then return nil end
    return { itemID = key.itemID, itemName = info.name, isCommodity = key.itemID == 2996, isEquipment = key.itemID == 2568 or key.itemID == 2569, isPet = false, iconFileID = info.icon, battlePetSpeciesID = 0, quality = info.quality }
  end,
  IsThrottledMessageSystemReady = function() return true end,
  GetQuoteDurationRemaining = function() return 0 end,
  HasFullBrowseResults = function() return true end,
  GetBrowseResults = function() return browseRows end,
  SearchForItemKeys = function(keys, sorts)
    assert(type(sorts) == "table" and sorts[1].sortOrder == 0 and sorts[1].reverseSort == false, "price sort missing")
    sentSorts = sorts
    C_Timer.After(0.3, function()
      browseRows = {}
      for _, key in ipairs(keys) do
        local s = summary[key.itemID]
        browseRows[#browseRows + 1] = {
          itemKey = { itemID = key.itemID, itemLevel = key.itemLevel, itemSuffix = 0, battlePetSpeciesID = 0 },
          totalQuantity = s and s.qty or 0,
          minPrice = s and s.price or 0,
          containsOwnerItem = false,
        }
      end
      fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    end)
  end,
  SearchForFavorites = function() end,
  GetFilterGroups = function() return {} end,
  GetTimeLeftBandInfo = function(band) return 0, 1800 end,
  PlaceBid = function() error("must not be called") end,
  PostItem = function() error("must not be called") end,
  PostCommodity = function() error("must not be called") end,
  CancelAuction = function() error("must not be called") end,
}
C_AuctionHouse = ah

-- Event dispatch to every registered frame.
function fire(event, ...)
  for _, f in ipairs(createdFrames) do
    if f.events[event] and f.scripts.OnEvent then
      f.scripts.OnEvent(f, event, ...)
    end
  end
end

------------------------------------------------------------------------
-- Load the add-on in TOC order
------------------------------------------------------------------------
local base = ""
dofile(base .. "Stonks_Engine.lua")
dofile(base .. "Stonks_Core.lua")
dofile(base .. "Stonks_Recipes.lua")
dofile(base .. "Stonks_Scanner.lua")
dofile(base .. "Stonks_UI.lua")

local function check(cond, msg)
  if not cond then
    error("FAIL: " .. tostring(msg), 2)
  end
end

local function clearPrinted()
  for index = #printed, 1, -1 do
    printed[index] = nil
  end
end

local function findButton(text)
  for _, f in ipairs(createdFrames) do
    if f.frameType == "Button" and f.text == text then return f end
  end
  return nil
end

local function findTextFrame(text)
  for _, f in ipairs(createdFrames) do
    for _, child in ipairs(f.children or {}) do
      if type(child.GetText) == "function" and child:GetText() == text then
        return f
      end
    end
  end
  return nil
end

------------------------------------------------------------------------
-- ADDON_LOADED + capture
------------------------------------------------------------------------
fire("ADDON_LOADED", "SuppleForever")
check(SuppleStonksDB and SuppleStonksDB.version == 1, "db initialised with version")
check(SuppleStonksNS and SuppleStonksNS.ready, "addon namespace ready after ADDON_LOADED")
local loadedText = table.concat(printed, "\n")
check(not loadedText:find("Error in", 1, true), "no handler errors on load: " .. loadedText)
local function hasRaisedChild(frame)
  if not frame then return false end
  for _, f in ipairs(createdFrames) do
    if f.level and f.level > frame:GetFrameLevel() then return true end
  end
  return false
end
check(hasRaisedChild(_G.SuppleForeverFrame), "main content raised above inset background")

fire("TRADE_SKILL_SHOW")
local steps = runTimers(300)
check(steps > 0, "capture timers ran")
local char = SuppleStonksDB.characters["Banshee-Forever"]
check(type(char) == "table", "character data saved")
check(type(char.recipes) == "table" and type(char.recipes.Tailoring) == "table", "Tailoring captured")
local captured = char.recipes.Tailoring.recipes
check(#captured == 2, "2 learned recipes captured (2385 skipped), got " .. #captured)
check(captured[1].id == 2386 and captured[2].id == 2387, "captured recipe ids")
check(captured[1].outputItemID == 2569 and captured[2].outputItemID == 2568, "output item ids")
check(#captured[1].reagents == 1 and captured[1].reagents[1].itemID == 2996 and captured[1].reagents[1].qty == 3, "boots reagents")
check(#captured[2].reagents == 2, "vest reagent slots")
check(captured[1].quality == 2, "quality from hyperlink")
check(not captured[1].cooldown, "no cooldown recorded")
check(char.recipes.Tailoring.skillLevel == 118, "skill level recorded")

local printedText = table.concat(printed, "\n")
check(printedText:find("Captured 2 learned Tailoring recipes", 1, true), "capture message printed")

------------------------------------------------------------------------
-- Scan: /ss scan with the auction house open
------------------------------------------------------------------------
clearPrinted()
ahOpen = true
SlashCmdList["SUPPLESTONKS"]("scan")
local scanBody = findTextFrame("Scanning the Auction House...")
check(scanBody and scanBody:IsShown(), "scan progress panel shown while scanning")
steps = runTimers(3000)
check(steps > 0 and #timers == 0, "scan timers all ran; pending=" .. #timers)
printedText = table.concat(printed, "\n")
check(printedText:find("Scan finished: 4 of 4 items priced", 1, true), "scan finished line: " ..
  tostring(printedText:match("Scan finished[^\n]*")))
-- Regression: the in-game v1.0.0 build left the scanning bar on screen forever
-- because M.Refresh never hid scanBody once the scan finished.
check(scanBody and not scanBody:IsShown(), "scan progress panel hidden after scan finishes")

local prices = SuppleStonksDB.prices
check(type(prices) == "table" and type(prices[2996]) == "table", "2996 priced")
check(prices[2996].price == 47, "2996 minPrice stored, got " .. tostring(prices[2996].price))
check(prices[2996].qty == 10273, "2996 supply stored")
check(prices[2569].price == 200 and prices[2568].price == 76 and prices[6260].price == 5, "other prices stored")
check(type(SuppleStonksDB.priceScannedAt) == "number", "scan timestamp stored")
check(sentSorts ~= nil, "SearchForItemKeys got a sort table")

-- The scan must have been possible only with the AH open.
check(not printedText:find("must not be called", 1, true), "no unsafe auction call was made")

------------------------------------------------------------------------
-- UI state after the scan: the frame was shown by /ss scan and refreshed.
------------------------------------------------------------------------
local mainFrame = _G.SuppleForeverFrame
check(type(mainFrame) == "table" and mainFrame:IsShown(), "main window shown by /ss scan")
-- H1 regression: writing the budget boxes on Show/MoneyChanged must not turn
-- off "Use all my gold", and must keep showing the current gold (12g 34s 56c).
check(SuppleStonksDB.ui.useAllGold == true, "Use all my gold survives showing the window")
local goldBoxUpdated = false
for _, f in ipairs(createdFrames) do
  if f.frameType == "EditBox" and f.text == "12" then goldBoxUpdated = true end
end
check(goldBoxUpdated, "budget gold box shows current gold")

-- Closing via the API saves the layout.
mainFrame:Hide()
check(type(SuppleStonksDB.ui.point) == "table", "window layout saved on hide")

-- Money event path.
mainFrame:Show()
fire("PLAYER_MONEY")
fire("BAG_UPDATE_DELAYED")
fire("AUCTION_HOUSE_CLOSED")

printedText = table.concat(printed, "\n")
check(not printedText:find("Error in", 1, true), "no handler errors: " .. tostring(printedText:match("Error in[^\n]*")))

-- Closed auction house refuses a scan with a friendly message.
clearPrinted()
ahOpen = false
SlashCmdList["SUPPLESTONKS"]("scan")
steps = runTimers(100)
printedText = table.concat(printed, "\n")
check(not printedText:find("Error in", 1, true), "no handler errors on closed AH")
check(not printedText:find("Scan finished:", 1, true), "no scan ran with the AH closed")

------------------------------------------------------------------------
-- H2 regression: a recipe needing 10 distinct bought reagents must render.
------------------------------------------------------------------------
do
  local reagents = {}
  for index = 1, 10 do
    local id = 70000 + index
    SuppleStonksDB.prices[id] = { price = 10 * index, qty = 100 }
    reagents[#reagents + 1] = { itemID = id, qty = 1 }
  end
  SuppleStonksDB.prices[71000] = { price = 100000, qty = 10 }
  char.recipes.Tailoring.recipes[#char.recipes.Tailoring.recipes + 1] = {
    id = 9999,
    name = "Many Reagents",
    outputItemID = 71000,
    yieldCount = 1,
    reagents = reagents,
    quality = 1,
  }
  SuppleStonksDB.ui.useOwned = false
  SuppleStonksDB.ui.onlyProfitable = true
  SuppleStonksDB.ui.budget = 100000
  SuppleStonksDB.ui.useAllGold = false
  clearPrinted()
  SuppleStonksNS.UI.Show()
  SuppleStonksNS.UI.Select(9999)
  printedText = table.concat(printed, "\n")
  check(not printedText:find("Error in", 1, true), "10-reagent recipe renders without errors: " .. printedText)
  -- Regression: first in-game build had an empty left table and overlapping top controls.
  local bigRow = findTextFrame("Many Reagents")
  check(bigRow and bigRow.point == "TOPLEFT" and bigRow:GetWidth() > 50,
    "recipe row is anchored and sized")
  local listScroll = _G.SuppleStonksListScroll
  check(listScroll and listScroll:GetFrameLevel() > 0, "list scroll raised above pane background")
end

------------------------------------------------------------------------
-- Alchemy (171) and Engineering (202) capture like the other professions.
------------------------------------------------------------------------
for _, case in ipairs({
  { profession = "Alchemy", id = 171, recipeID = 2330, name = "Minor Healing Potion", output = 118, icon = 134712 },
  { profession = "Engineering", id = 202, recipeID = 3871, name = "Copper Bolt", output = 4371, icon = 134744 },
}) do
  SuppleStonksNS.ready = true
  C_TradeSkillUI.GetBaseProfessionInfo = function()
    return { professionID = case.id, professionName = case.profession, skillLevel = 100, maxSkillLevel = 150, isPrimaryProfession = true }
  end
  C_TradeSkillUI.GetAllRecipeIDs = function() return { case.recipeID } end
  C_TradeSkillUI.GetRecipeInfo = function(id)
    return { recipeID = id, name = case.name, learned = true, icon = case.icon,
      hyperlink = "|cnIQ1:|Hitem:" .. case.output .. "::::::::17:1487:::::::::|h[" .. case.name .. "]|h|r" }
  end
  C_TradeSkillUI.GetRecipeSchematic = function(id)
    return { recipeID = id, outputItemID = case.output, quantityMin = 1, quantityMax = 1,
      reagentSlotSchematics = { { required = true, quantityRequired = 1, reagents = { { itemID = 2589 } } } } }
  end
  SuppleStonksDB.prices[case.output] = { price = 250, qty = 50 }
  SuppleStonksDB.prices[2589] = { price = 47, qty = 10273 }
  clearPrinted()
  fire("TRADE_SKILL_SHOW")
  local captureSteps = runTimers(100)
  check(captureSteps > 0, case.profession .. " capture timers ran")
  local data = char.recipes[case.profession]
  check(type(data) == "table" and #data.recipes == 1, case.profession .. " recipes captured")
  check(data.recipes[1].outputItemID == case.output and data.recipes[1].name == case.name, case.profession .. " recipe shape")
  check(data.skillLevel == 100, case.profession .. " skill level stored")
  local found = false
  for _, profession in ipairs(SuppleStonksNS.GetProfessionOrder()) do
    if profession == case.profession then found = true end
  end
  check(found, case.profession .. " appears in profession order / tabs")
  printedText = table.concat(printed, "\n")
  check(not printedText:find("Error in", 1, true), "no errors on " .. case.profession .. " capture: " .. printedText)
end

------------------------------------------------------------------------
-- Track plan: saves the plan and delegates to the SuppleForever tracker bridge.
------------------------------------------------------------------------
do
  SuppleStonksDB.ui.useOwned = true
  SuppleStonksDB.ui.budget = 100000
  SuppleStonksDB.ui.useAllGold = false
  SuppleStonksDB.ui.onlyProfitable = true
  SuppleStonksNS.UI.Show()
  SuppleStonksNS.UI.Select(9999)
  local trackBtn = findButton("Track plan")
  check(trackBtn and type(trackBtn.scripts.OnClick) == "function", "Track plan button wired")
  local bridged = nil
  SuppleStonksNS.Bridge = {
    TrackPlan = function(record) bridged = record end,
  }
  trackBtn.scripts.OnClick()
  local record = SuppleStonksDB.plans["Banshee-Forever"]
  check(type(record) == "table" and record.recipeID == 9999 and #record.lines == 10,
    "plan persisted with 10 buy lines")
  check(bridged == record, "Track plan delegates the saved plan to the SuppleForever bridge")
  check(type(record.targetCrafts) == "number" and record.targetCrafts > 0,
    "plan carries a positive target crafts quantity for tracking")
  SuppleStonksNS.UI.Hide()
  check(_G.SuppleForeverFrame and not _G.SuppleForeverFrame:IsShown(), "main window hides cleanly")
end

realPrint("addon smoke test ok; capture=2 recipes; priced=4; Track plan bridge green; steps=" .. steps)
