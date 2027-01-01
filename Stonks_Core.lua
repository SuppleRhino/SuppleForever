------------------------------------------------------------------------
-- SuppleStonks Core: SavedVariables, helpers, events, slash command.
------------------------------------------------------------------------
local addonName, root = ...
local ns = _G.SuppleStonksNS or {}
if type(root) == "table" then root.Stonks = root.Stonks or {}; ns = root.Stonks end
_G.SuppleStonksNS = ns

local ADDON = "SuppleForever"
local PREFIX = "|cffffd100SuppleForever|r"

ns.name = ADDON
ns.VERSION = "1.4.1"
ns.Engine = _G.SuppleStonksEngine
ns.PROFESSIONS = { "Tailoring", "Leatherworking", "Blacksmithing", "Alchemy", "Engineering" }
ns.PROFESSION_IDS = {
  [197] = "Tailoring", [165] = "Leatherworking", [164] = "Blacksmithing",
  [171] = "Alchemy", [202] = "Engineering",
}
ns.handlers = {}
ns.ready = false

------------------------------------------------------------------------
-- SavedVariables
------------------------------------------------------------------------
local function defaultDB()
  return {
    version = 1,
    prices = {},            -- [itemID] = { price = copper, qty = supply }
    priceScannedAt = nil,   -- time() of the last completed scan
    characters = {},        -- [charKey] = { recipes = { [profName] = { ... } } }
    plans = {},             -- [charKey] = saved crafting plan / buy list
    ui = {
      useOwned = false,
      onlyProfitable = true,
      sort = "profit",
      useAllGold = true,
      budget = 0,
      profession = nil,
      width = 1000,
      height = 690,
      point = nil,
    },
  }
end

local function fillDefaults(target, defaults)
  for key, value in pairs(defaults) do
    if target[key] == nil then
      if type(value) == "table" then
        target[key] = {}
        fillDefaults(target[key], value)
      else
        target[key] = value
      end
    elseif type(value) == "table" and type(target[key]) == "table" then
      fillDefaults(target[key], value)
    end
  end
end

function ns.InitDB()
  SuppleStonksDB = type(SuppleStonksDB) == "table" and SuppleStonksDB or {}
  fillDefaults(SuppleStonksDB, defaultDB())
  if type(SuppleStonksDB.prices) ~= "table" then SuppleStonksDB.prices = {} end
  if type(SuppleStonksDB.characters) ~= "table" then SuppleStonksDB.characters = {} end
  if type(SuppleStonksDB.plans) ~= "table" then SuppleStonksDB.plans = {} end
  if type(SuppleStonksDB.ui) ~= "table" then SuppleStonksDB.ui = defaultDB().ui end
  -- SavedVariables are account-wide. AH prices from another realm are stale
  -- for this character, so drop them when logging into a different realm.
  local realm = (GetRealmName and GetRealmName()) or ""
  if SuppleStonksDB.priceRealm and SuppleStonksDB.priceRealm ~= realm and next(SuppleStonksDB.prices) then
    SuppleStonksDB.prices = {}
    SuppleStonksDB.priceScannedAt = nil
    ns.Print("Cleared auction prices from " .. SuppleStonksDB.priceRealm .. " for " .. realm .. ". Run a scan.")
  end
  SuppleStonksDB.priceRealm = realm
  ns.db = SuppleStonksDB
  ns.ready = true
end

function ns.Print(...)
  local parts = {}
  for index = 1, select("#", ...) do
    parts[#parts + 1] = tostring((select(index, ...)))
  end
  print(PREFIX .. " " .. table.concat(parts, " "))
end

function ns.CharacterKey()
  local name = UnitName and UnitName("player") or "Unknown"
  local realm = GetRealmName and GetRealmName() or ""
  return tostring(name) .. "-" .. tostring(realm)
end

function ns.CharacterData()
  if not ns.db then return nil end
  local key = ns.CharacterKey()
  local char = ns.db.characters[key]
  if type(char) ~= "table" then
    char = {}
    ns.db.characters[key] = char
  end
  if type(char.recipes) ~= "table" then
    char.recipes = {}
  end
  return char
end

function ns.GetGold()
  local ok, money = pcall(GetMoney)
  return ok and math.max(0, math.floor(tonumber(money) or 0)) or 0
end

-- Persists the window's position and size (called from the frame's OnHide).
-- Persist the selected recipe's plan and buy list for the current character.
-- WoW writes SuppleStonks.lua on /reload or logout; SaveAddOnData asks for an
-- immediate write when the client supports it.
function ns.SavePlan(entry, plan, options)
  if not ns.ready or not ns.db or not entry or not plan then return nil end
  options = options or {}
  local lines = {}
  for _, line in ipairs(plan.lines or {}) do
    lines[#lines + 1] = {
      itemID = line.itemID,
      name = line.name or ns.ItemName(line.itemID),
      qty = line.qty,
      price = line.price,
    }
  end
  local okBaseline, baseline = pcall(GetItemCount, entry.recipe.outputItemID, true)
  local record = {
    version = 1,
    craftedBaseline = (okBaseline and tonumber(baseline)) or 0,
    crafted = 0,
    manualCrafted = false,
    savedAt = time(),
    priceScannedAt = ns.db.priceScannedAt,
    profession = options.profession or "",
    recipeID = entry.recipe.id,
    recipeName = entry.recipe.name,
    quality = entry.recipe.quality,
    icon = entry.recipe.icon or ns.ItemIcon(entry.recipe.outputItemID),
    outputItemID = entry.recipe.outputItemID,
    yieldCount = entry.econ.yieldCount,
    crafts = plan.n,
    targetCrafts = plan.n,
    budget = options.budget or 0,
    useOwned = options.useOwned == true,
    feePerCraft = entry.econ.fee,
    profitPerCraft = entry.econ.profit,
    expectedProfit = plan.profit,
    totalCost = plan.cost,
    goldLeft = plan.remainder,
    lines = lines,
  }
  ns.db.plans[ns.CharacterKey()] = record
  if type(C_AddOns) == "table" and type(C_AddOns.SaveAddOnData) == "function" then
    pcall(C_AddOns.SaveAddOnData, ADDON)
  end
  return record
end

function ns.GetSavedPlan()
  if not ns.db then return nil end
  return ns.db.plans[ns.CharacterKey()]
end

-- Number of crafts already completed for the saved plan. Auto-detected from
-- the increase in the output item in bags and bank since the plan was saved,
-- unless the player set it by hand with the tracker's +/- or input box.
function ns.GetCraftedCount(record, target)
  if type(record) ~= "table" then return 0 end
  local value
  if record.manualCrafted then
    value = tonumber(record.crafted) or 0
  else
    local okCount, current = pcall(GetItemCount, record.outputItemID, true)
    local gained = (okCount and tonumber(current) or (record.craftedBaseline or 0)) - (record.craftedBaseline or 0)
    local yieldCount = math.max(1, tonumber(record.yieldCount) or 1)
    value = math.floor(gained / yieldCount)
  end
  value = math.max(0, math.floor(value))
  if type(target) == "number" then
    value = math.min(value, math.max(0, target))
  end
  return value
end

function ns.SaveWindowLayout()
  if not ns.db or type(ns.UI) ~= "table" or type(ns.UI.GetLayout) ~= "function" then return end
  local ok, layout = pcall(ns.UI.GetLayout)
  if ok and type(layout) == "table" then
    ns.db.ui.width = layout.width
    ns.db.ui.height = layout.height
    ns.db.ui.point = layout.point
  end
end

function ns.IsAuctionHouseOpen()
  local frame = _G.AuctionHouseFrame
  return type(frame) == "table" and type(frame.IsShown) == "function" and frame:IsShown() and true or false
end

function ns.IsProfessionOpen()
  local frame = _G.ProfessionsFrame
  return type(frame) == "table" and type(frame.IsShown) == "function" and frame:IsShown() and true or false
end

function ns.GetProfessionOrder()
  local owned = ns.CharacterData() and ns.CharacterData().recipes or {}
  local list = {}
  for _, name in ipairs(ns.PROFESSIONS) do
    local data = owned[name]
    if type(data) == "table" and type(data.recipes) == "table" and #data.recipes > 0 then
      list[#list + 1] = name
    end
  end
  return list
end

-- Returns every learned recipe of this character across the three professions.
function ns.GetAllRecipes()
  local char = ns.CharacterData()
  local byProfession, all = {}, {}
  if char then
    for _, name in ipairs(ns.PROFESSIONS) do
      local data = char.recipes[name]
      local list = type(data) == "table" and type(data.recipes) == "table" and data.recipes or {}
      byProfession[name] = list
      for _, recipe in ipairs(list) do
        all[#all + 1] = recipe
      end
    end
  end
  return { byProfession = byProfession, all = all }
end

-- Every reagent and output item ID in the character's recipe catalogue.
function ns.GetCatalogueItemIDs()
  local seen, ids = {}, {}
  for _, recipe in ipairs(ns.GetAllRecipes().all) do
    if recipe.outputItemID and recipe.outputItemID > 0 and not seen[recipe.outputItemID] then
      seen[recipe.outputItemID] = true
      ids[#ids + 1] = recipe.outputItemID
    end
    for _, reagent in ipairs(recipe.reagents or {}) do
      if reagent.itemID and reagent.itemID > 0 and not seen[reagent.itemID] then
        seen[reagent.itemID] = true
        ids[#ids + 1] = reagent.itemID
      end
    end
  end
  return ids
end

------------------------------------------------------------------------
-- Item info, owned counts, vendor prices
------------------------------------------------------------------------
function ns.RequestItemData(ids)
  local c = _G.C_Item
  if type(c) ~= "table" or type(c.RequestLoadItemDataByID) ~= "function" then return end
  for _, id in ipairs(ids or {}) do
    if type(id) == "number" and id > 0 then
      local cached = false
      if type(c.IsItemDataCachedByID) == "function" then
        local ok, result = pcall(c.IsItemDataCachedByID, id)
        cached = ok and result and true or false
      end
      if not cached then
        pcall(c.RequestLoadItemDataByID, id)
      end
    end
  end
end

function ns.ItemInfo(id)
  local name, link, quality, itemLevel, _, _, _, _, _, icon, sellPrice = GetItemInfo(id)
  return {
    name = name,
    link = link,
    quality = quality,
    itemLevel = itemLevel,
    icon = icon,
    sellPrice = sellPrice,
  }
end

function ns.ItemIcon(id)
  if type(id) ~= "number" or id <= 0 then
    return "Interface\\Icons\\INV_Misc_QuestionMark"
  end
  local c = _G.C_Item
  if type(c) == "table" and type(c.GetItemIconByID) == "function" then
    local ok, icon = pcall(c.GetItemIconByID, id)
    if ok and icon and icon ~= "" and icon ~= 0 then
      return icon
    end
  end
  local info = ns.ItemInfo(id)
  if info.icon and info.icon ~= "" and info.icon ~= 0 then
    return info.icon
  end
  return "Interface\\Icons\\INV_Misc_QuestionMark"
end

function ns.ItemName(id, fallback)
  local c = _G.C_Item
  if type(c) == "table" and type(c.GetItemNameByID) == "function" then
    local ok, name = pcall(c.GetItemNameByID, id)
    if ok and type(name) == "string" and name ~= "" then
      return name
    end
  end
  local info = ns.ItemInfo(id)
  return info.name or fallback or ("Item " .. tostring(id))
end

-- GetItemCount(ids) gives bag/reagent-bag counts; the second argument adds the
-- bank. Per-item calls avoid scanning container slots (the old globals are nil
-- on WoW Forever).
function ns.GetOwnedCounts(ids)
  local bags, bank, combined = {}, {}, {}
  for _, id in ipairs(ids or {}) do
    if type(id) == "number" and id > 0 then
      local okBag, bagCount = pcall(GetItemCount, id)
      bagCount = okBag and math.max(0, math.floor(tonumber(bagCount) or 0)) or 0
      local okAll, allCount = pcall(GetItemCount, id, true)
      allCount = okAll and math.max(0, math.floor(tonumber(allCount) or 0)) or bagCount
      if allCount < bagCount then allCount = bagCount end
      bags[id] = bagCount
      bank[id] = allCount - bagCount
      combined[id] = allCount
    end
  end
  return { bags = bags, bank = bank, combined = combined }
end

------------------------------------------------------------------------
-- Event dispatch
------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame", "SuppleStonksEventFrame")
ns.eventFrame = eventFrame

function ns.On(event, fn)
  if not ns.handlers[event] then
    ns.handlers[event] = {}
    local ok = pcall(eventFrame.RegisterEvent, eventFrame, event)
    if not ok then
      ns.Print("could not register event " .. tostring(event))
    end
  end
  ns.handlers[event][#ns.handlers[event] + 1] = fn
end

eventFrame:SetScript("OnEvent", function(self, event, ...)
  local handlers = ns.handlers[event]
  if not handlers then return end
  for index = 1, #handlers do
    local ok, err = pcall(handlers[index], ...)
    if not ok then
      ns.Print("|cffff5a52Error in " .. tostring(event) .. " handler:|r " .. tostring(err))
    end
  end
end)

ns.On("ADDON_LOADED", function(loadedAddon)
  if loadedAddon ~= ADDON then return end
  ns.InitDB()
  ns.Recipes.Init()
  ns.Scanner.Init()
  ns.UI.Init()
end)

ns.On("PLAYER_ENTERING_WORLD", function()
  if not ns.ready then
    ns.InitDB()
  end
  ns.UI.Refresh()
end)

ns.On("PLAYER_MONEY", function()
  if not ns.ready then return end
  ns.UI.OnMoneyChanged()
end)

ns.On("BAG_UPDATE_DELAYED", function()
  if not ns.ready then return end
  ns.UI.Refresh()
end)

ns.On("BANKFRAME_OPENED", function()
  if not ns.ready then return end
end)

ns.On("AUCTION_HOUSE_SHOW", function()
  if not ns.ready then return end
  ns.UI.Refresh()
end)

ns.On("AUCTION_HOUSE_CLOSED", function()
  if not ns.ready then return end
  ns.Scanner.OnAuctionHouseClosed()
  ns.UI.Refresh()
end)

------------------------------------------------------------------------
-- Slash commands: WoW resolves aliases as SLASH_<SlashCmdList key><n>.
------------------------------------------------------------------------
SLASH_SUPPLESTONKS1 = "/ss"
SLASH_SUPPLESTONKS2 = "/supplestonks"
SlashCmdList["SUPPLESTONKS"] = function(input)
  local cmd = (input or ""):match("^%s*(%S*)")
  cmd = (cmd or ""):lower()
  if cmd == "help" or cmd == "?" then
    ns.Print("commands: /sf (toggle), /ss scan (scan auction house), /sc (toggle tracker), /sf help")
  elseif cmd == "scan" then
    ns.UI.Show()
    ns.Scanner.Start()
  elseif cmd == "list" then
    if root.Crafter and root.Crafter.UI then
      root.Crafter.UI.ShowTracker()
    end
  else
    ns.UI.Toggle()
  end
end

return ns
