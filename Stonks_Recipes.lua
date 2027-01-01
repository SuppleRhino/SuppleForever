------------------------------------------------------------------------
-- SuppleStonks Recipes: captures the character's learned recipes for
-- Tailoring, Leatherworking, Blacksmithing, Alchemy and Engineering while a profession window
-- is open, and caches them in SavedVariables.
------------------------------------------------------------------------
local addonName, root = ...
local ns = _G.SuppleStonksNS or {}
if type(root) == "table" then root.Stonks = root.Stonks or {}; ns = root.Stonks end
_G.SuppleStonksNS = ns

ns.Recipes = {}
local M = ns.Recipes

local captureChainRunning = false

local function callOne(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, result = pcall(fn, ...)
  return ok and result or nil
end

-- The profession whose window is currently shown, if it is one of ours.
local function shownProfession()
  local c = _G.C_TradeSkillUI
  if type(c) ~= "table" or type(c.GetBaseProfessionInfo) ~= "function" then return nil end
  local info = callOne(c.GetBaseProfessionInfo)
  if type(info) ~= "table" then return nil end
  local name = info.professionName
  if type(name) == "string" and name ~= "" then
    for _, profession in ipairs(ns.PROFESSIONS) do
      if name == profession then
        return name, info
      end
    end
  end
  return ns.PROFESSION_IDS[info.professionID], info
end

-- One recipe -> { id, name, icon, outputItemID, yieldCount, cooldown, quality, reagents }
local function captureRecipe(c, id)
  local info = callOne(c.GetRecipeInfo, id)
  if type(info) ~= "table" then return nil end
  if info.learned ~= true or info.isDummyRecipe then return nil end

  local schematic = callOne(c.GetRecipeSchematic, id, false)
  if type(schematic) ~= "table" then return nil end
  local outputItemID = schematic.outputItemID
  if type(outputItemID) ~= "number" or outputItemID <= 0 then return nil end

  local reagents = {}
  local slots = schematic.reagentSlotSchematics
  if type(slots) == "table" then
    for _, slot in ipairs(slots) do
      if slot.required ~= false then
        local qty = math.max(1, math.floor(tonumber(slot.quantityRequired) or 0))
        local options = type(slot.reagents) == "table" and slot.reagents or nil
        local first = options and options[1] or nil
        if type(first) == "table" and type(first.itemID) == "number" and first.itemID > 0 then
          reagents[#reagents + 1] = { itemID = first.itemID, qty = qty }
        end
      end
    end
  end
  if #reagents == 0 then return nil end

  local cooldown = callOne(c.GetRecipeCooldown, id)
  local cooldownSeconds = type(cooldown) == "number" and cooldown > 0 and cooldown or nil

  -- Output quality: the recipe hyperlink carries |cnIQn:; fall back to item info.
  local quality = nil
  if type(info.hyperlink) == "string" then
    quality = tonumber(info.hyperlink:match("|cnIQ(%d+):"))
  end
  if not quality then
    quality = ns.ItemInfo(outputItemID).quality
  end

  local yieldMax = tonumber(schematic.quantityMax) or 1
  local yieldMin = tonumber(schematic.quantityMin) or 1
  return {
    id = id,
    name = info.name,
    icon = info.icon,
    outputItemID = outputItemID,
    yieldCount = math.max(yieldMax, yieldMin, 1),
    cooldown = cooldownSeconds,
    quality = quality,
    reagents = reagents,
  }
end

-- Captures the shown profession into SavedVariables. Returns true on success.
function M.Capture()
  local c = _G.C_TradeSkillUI
  if type(c) ~= "table" then return false end
  if not ns.IsProfessionOpen() then return false end

  local profession, baseInfo = shownProfession()
  if not profession then return false end

  -- GetAllRecipeIDs, not GetFilteredRecipeIDs: the filtered list reflects any
  -- search or category filter the user has set in the profession window.
  local ids = callOne(c.GetAllRecipeIDs)
  if type(ids) ~= "table" then return false end

  local recipes = {}
  for _, id in ipairs(ids) do
    local recipe = captureRecipe(c, id)
    if recipe then
      recipes[#recipes + 1] = recipe
    end
  end
  if #recipes == 0 then return false end

  local char = ns.CharacterData()
  if not char then return false end
  local firstCapture = not M.IsCaptured(profession)
  local data = {
    capturedAt = time(),
    recipes = recipes,
  }
  if type(baseInfo) == "table" then
    data.skillLevel = tonumber(baseInfo.skillLevel)
    data.maxSkillLevel = tonumber(baseInfo.maxSkillLevel)
  end
  char.recipes[profession] = data

  if firstCapture then
    ns.Print("Captured " .. #recipes .. " learned " .. profession .. " recipes. Type /ss to open.")
  end
  if type(ns.UI) == "table" and type(ns.UI.Refresh) == "function" then
    ns.UI.Refresh()
  end
  return true
end

-- The client fills the recipe list shortly after the window opens; retry for
-- up to ~5s so the first TRADE_SKILL_SHOW still captures everything.
local function scheduleCapture()
  if captureChainRunning then return end
  if type(C_Timer) ~= "table" or type(C_Timer.After) ~= "function" then return end
  captureChainRunning = true
  local attemptsLeft = 10
  local function attempt()
    if not ns.IsProfessionOpen() then
      captureChainRunning = false
      return
    end
    local c = _G.C_TradeSkillUI
    local ids = type(c) == "table" and callOne(c.GetFilteredRecipeIDs) or nil
    if (type(ids) ~= "table" or #ids == 0) and attemptsLeft > 0 then
      attemptsLeft = attemptsLeft - 1
      C_Timer.After(0.5, attempt)
      return
    end
    captureChainRunning = false
    if type(ids) == "table" and #ids > 0 then
      M.Capture()
    end
  end
  C_Timer.After(0.25, attempt)
end

local function maybeCapture()
  if not ns.ready then return end
  if not ns.IsProfessionOpen() then return end
  scheduleCapture()
end

function M.IsCaptured(profession)
  local char = ns.CharacterData()
  if not char then return false end
  local data = char.recipes[profession]
  return type(data) == "table" and type(data.recipes) == "table" and #data.recipes > 0
end

function M.Count(profession)
  local char = ns.CharacterData()
  if not char then return 0 end
  local data = char.recipes[profession]
  return type(data) == "table" and type(data.recipes) == "table" and #data.recipes or 0
end

function M.Init()
  ns.On("TRADE_SKILL_SHOW", maybeCapture)
  ns.On("TRADE_SKILL_LIST_UPDATE", maybeCapture)
  ns.On("TRADE_SKILL_DATA_SOURCE_CHANGED", maybeCapture)
  ns.On("NEW_RECIPE_LEARNED", maybeCapture)
end

return M
