-- Offline tests for the Scanner state machine using a minimal WoW fake.
-- Covers >100 items (multiple batches), dropped batch retry, throttle waits,
-- the Auction House closing mid-scan, and items whose data never loads.
-- Run: node run.mjs ..\test_scanner.lua
local realPrint = print
local printed = {}
print = function(...)
  local parts = {}
  for i = 1, select("#", ...) do parts[#parts + 1] = tostring(select(i, ...)) end
  printed[#printed + 1] = table.concat(parts, " ")
end

local now = 1000
function GetTime() return now end
time = os.time
date = os.date
local timers = {}
C_Timer = { After = function(delay, fn) timers[#timers + 1] = { at = now + delay, fn = fn } end }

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
local function clearTimers()
  for index = #timers, 1, -1 do timers[index] = nil end
end

local frames = {}
function CreateFrame(frameType, name)
  local f = { scripts = {}, events = {} }
  function f:RegisterEvent(ev) self.events[ev] = true end
  function f:UnregisterEvent(ev) self.events[ev] = nil end
  function f:SetScript(kind, fn) self.scripts[kind] = fn end
  if name then _G[name] = f end
  frames[#frames + 1] = f
  return f
end
function fire(event, ...)
  for _, f in ipairs(frames) do
    if f.events[event] and f.scripts.OnEvent then
      f.scripts.OnEvent(f, event, ...)
    end
  end
end

UIParent = {}
SlashCmdList = {}
Enum = { AuctionHouseSortOrder = { Price = 0, Name = 1 } }
function UnitName() return "Tester", "Realm" end
function GetRealmName() return "Realm" end
function GetMoney() return 500000 end
function GetItemCount() return 0 end

------------------------------------------------------------------------
-- Configurable fixture
------------------------------------------------------------------------
local cfg = {}
local calls = {}

local function reset(overrides)
  clearTimers()
  for index = #printed, 1, -1 do printed[index] = nil end
  cfg = {
    ids = {},
    responses = {},          -- [batchIndex] = { delay, rows } ; nil = answered normally
    throttleReadyAt = now,
    dropFirstSearch = false,
    itemLevelFor = function(id) return 5 end,
    -- Like the real client: no key info until the item data is loaded.
    keyInfoFor = function(id) return cfg.cachedIDs and cfg.cachedIDs[id] == true end,
    ahOpen = true,
    searches = 0,
  }
  for key, value in pairs(overrides or {}) do cfg[key] = value end
  calls = { search = {}, batches = {} }
end

C_Item = {
  IsItemDataCachedByID = function(id) return cfg.cachedIDs and cfg.cachedIDs[id] or false end,
  RequestLoadItemDataByID = function(id)
    C_Timer.After(0.3, function()
      if not cfg.neverLoad or not cfg.neverLoad[id] then
        cfg.cachedIDs[id] = true
      end
    end)
  end,
}

AuctionHouseFrame = { IsShown = function() return cfg.ahOpen end }
ProfessionsFrame = { IsShown = function() return false end }

local function browseRowsFor(keys)
  local rows = {}
  for index, key in ipairs(keys) do
    local entry = cfg.prices[key.itemID] or { price = 0, qty = 0 }
    rows[index] = {
      itemKey = { itemID = key.itemID, itemLevel = key.itemLevel, itemSuffix = 0, battlePetSpeciesID = 0 },
      minPrice = entry.price,
      totalQuantity = entry.qty,
      containsOwnerItem = false,
    }
  end
  return rows
end

local browseRows = {}
C_AuctionHouse = {
  MakeItemKey = function(id)
    return { itemID = id, itemLevel = cfg.itemLevelFor(id), itemSuffix = 0, battlePetSpeciesID = 0 }
  end,
  GetItemKeyInfo = function(key)
    if not cfg.keyInfoFor(key.itemID) then return nil end
    return { itemID = key.itemID, itemName = "Item " .. key.itemID }
  end,
  IsThrottledMessageSystemReady = function() return now >= cfg.throttleReadyAt end,
  GetBrowseResults = function() return browseRows end,
  SearchForItemKeys = function(keys, sorts)
    cfg.searches = cfg.searches + 1
    local batchIndex = cfg.searches
    calls.search[#calls.search + 1] = { index = batchIndex, count = #keys }
    calls.batches[batchIndex] = keys
    local response = cfg.responses[batchIndex]
    if response and response.delay == nil then
      return -- dropped send: no event, no rows
    end
    local delay = response and response.delay or 0.3
    C_Timer.After(delay, function()
      browseRows = response and response.rows or browseRowsFor(keys)
      fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    end)
  end,
}

function GetItemInfo(id) return nil end

------------------------------------------------------------------------
-- Load Core + Recipes + Scanner with a stub UI (no frame tree needed)
------------------------------------------------------------------------
local uiEvents = {}
_G.SuppleStonksNS = {
  UI = {
    Init = function() end,
    Refresh = function() end,
    OnScanProgress = function(payload) uiEvents[#uiEvents + 1] = { kind = "progress", payload = payload } end,
    OnScanFinished = function(payload) uiEvents[#uiEvents + 1] = { kind = "finish", payload = payload } end,
  },
}
local base = ""
dofile(base .. "Stonks_Engine.lua")
dofile(base .. "Stonks_Core.lua")
dofile(base .. "Stonks_Recipes.lua")
dofile(base .. "Stonks_Scanner.lua")
fire("ADDON_LOADED", "SuppleForever")

local Scanner = SuppleStonksNS.Scanner
local Engine = SuppleStonksEngine
local function check(cond, msg)
  if not cond then error("FAIL: " .. tostring(msg), 2) end
end

-- Seed a recipe catalogue of `n` unique items (one output + one reagent each).
local function catalogue(n, startID)
  startID = startID or 10000
  local recipes = {}
  for index = 1, n do
    recipes[#recipes + 1] = {
      id = index,
      name = "Recipe " .. index,
      outputItemID = startID + index * 2,
      yieldCount = 1,
      reagents = { { itemID = startID + index * 2 + 1, qty = 1 } },
    }
  end
  return recipes
end

local function setCatalogue(recipes)
  local char = SuppleStonksNS.CharacterData()
  char.recipes.Tailoring = { capturedAt = time(), recipes = recipes }
end

local function text()
  return table.concat(printed, "\n")
end

------------------------------------------------------------------------
-- 1. 105 recipes (210 items) -> three batches (100 + 100 + 10), all priced
------------------------------------------------------------------------
do
  reset()
  local ids = {}
  local recipes = catalogue(105)
  cfg.cachedIDs = {}
  cfg.prices = {}
  for _, recipe in ipairs(recipes) do
    ids[#ids + 1] = recipe.outputItemID
    ids[#ids + 1] = recipe.reagents[1].itemID
    cfg.prices[recipe.outputItemID] = { price = 200, qty = 10 }
    cfg.prices[recipe.reagents[1].itemID] = { price = 50, qty = 100 }
  end
  setCatalogue(recipes)
  check(Scanner.Start(), "scan started")
  local steps = runTimers(5000)
  check(steps > 0 and #timers == 0, "all timers drained, steps=" .. steps)
  check(#calls.search == 3, "three batches, got " .. #calls.search)
  check(calls.search[1].count == 100 and calls.search[2].count == 100 and calls.search[3].count == 10,
    "batch sizes 100, 100 and 10")
  check(Scanner.IsRunning() == false, "scan finished")
  local priced = 0
  for _, id in ipairs(ids) do
    if SuppleStonksDB.prices[id] and SuppleStonksDB.prices[id].price > 0 then priced = priced + 1 end
  end
  check(priced == #ids, "all " .. #ids .. " items priced, got " .. priced)
  check(text():find("Scan finished: " .. #ids .. " of " .. #ids .. " items priced", 1, true), "finish line")
  check(uiEvents[#uiEvents].kind == "finish" and uiEvents[#uiEvents].payload.ok, "UI got ok finish")
end

------------------------------------------------------------------------
-- 2. Dropped batch: first send gets no answer, retry succeeds
------------------------------------------------------------------------
do
  -- First send returns no event at all; the scanner must retry it once.
  reset({ responses = { [1] = {} } })
  local recipes = catalogue(2, 20000)
  cfg.cachedIDs = {}
  cfg.prices = { [20002] = { price = 100, qty = 5 }, [20003] = { price = 25, qty = 50 },
                 [20004] = { price = 110, qty = 5 }, [20005] = { price = 30, qty = 50 } }
  setCatalogue(recipes)
  check(Scanner.Start(), "scan started with dropped first send")
  local steps = runTimers(5000)
  check(#timers == 0, "timers drained after retry, steps=" .. steps)
  check(#calls.search == 2, "one dropped send plus one retry, got " .. #calls.search)
  check(Scanner.IsRunning() == false, "scan finished after retry")
  check(text():find("Scan finished: 4 of 4 items priced", 1, true), "retry finish line")
end

------------------------------------------------------------------------
-- 3. Throttle busy for 1.2s: waits, then sends and finishes
------------------------------------------------------------------------
do
  reset({ throttleReadyAt = now + 1.2 })
  local recipes = catalogue(1, 30000)
  cfg.cachedIDs = {}
  cfg.prices = { [30002] = { price = 100, qty = 5 }, [30003] = { price = 25, qty = 50 } }
  setCatalogue(recipes)
  check(Scanner.Start(), "scan started while throttled")
  local steps = runTimers(5000)
  check(#timers == 0, "timers drained, steps=" .. steps)
  check(#calls.search == 1, "one batch sent after throttle")
  check(now >= 1001.2, "waited for throttle, now=" .. now)
  check(SuppleStonksDB.prices[30002].price == 100, "price committed after throttle")
end

------------------------------------------------------------------------
-- 4. Auction House closes mid-scan: stops, keeps old prices, no new writes
------------------------------------------------------------------------
do
  reset()
  local recipes = catalogue(2, 40000)
  cfg.cachedIDs = {}
  cfg.prices = { [40002] = { price = 100, qty = 5 }, [40003] = { price = 25, qty = 50 },
                 [40004] = { price = 110, qty = 5 }, [40005] = { price = 30, qty = 50 } }
  SuppleStonksDB.prices[40002] = { price = 999, qty = 1 }
  local oldTimestamp = SuppleStonksDB.priceScannedAt
  setCatalogue(recipes)
  check(Scanner.Start(), "scan started")
  -- Let item loads finish, then close before the search answers.
  runTimers(0)
  cfg.ahOpen = false
  fire("AUCTION_HOUSE_CLOSED")
  local steps = runTimers(5000)
  check(#timers == 0, "timers drained after close, steps=" .. steps)
  check(Scanner.IsRunning() == false, "scan stopped on AH close")
  check(SuppleStonksDB.prices[40002].price == 999, "old price preserved")
  check(SuppleStonksDB.priceScannedAt == oldTimestamp, "scan timestamp unchanged")
  local finished = nil
  for _, ev in ipairs(uiEvents) do
    if ev.kind == "finish" then finished = ev.payload end
  end
  check(finished and finished.ok == false, "UI notified of failed scan")
  check(finished.reason == "the Auction House was closed", "reason is AH closed")
end

------------------------------------------------------------------------
-- 5. One item never loads: its key is skipped, others still get priced
------------------------------------------------------------------------
do
  reset()
  local recipes = catalogue(2, 50000)
  cfg.cachedIDs = { [50002] = true, [50003] = true, [50004] = true }
  cfg.neverLoad = { [50005] = true }
  cfg.prices = { [50002] = { price = 100, qty = 5 }, [50003] = { price = 25, qty = 50 },
                 [50004] = { price = 110, qty = 5 }, [50005] = { price = 30, qty = 50 } }
  setCatalogue(recipes)
  check(Scanner.Start(), "scan started with one unloaded item")
  local steps = runTimers(5000)
  check(#timers == 0, "timers drained, steps=" .. steps)
  check(Scanner.IsRunning() == false, "scan finished despite unloaded item")
  check(SuppleStonksDB.prices[50002].price == 100, "cached item priced")
  check(SuppleStonksDB.prices[50005] == nil, "unloaded item not committed")
  check(text():find("Scan finished: 3 of 4 items priced", 1, true), "finish line reports one failure")
  check(text():find("(1 not priced.)", 1, true), "unloaded item is counted once, not twice: " ..
    tostring(text():match("Scan finished[^\n]*")))
end

------------------------------------------------------------------------
-- 6. Partial browse rows (user's own AH search mid-batch): do not commit zeros
------------------------------------------------------------------------
do
  reset()
  local recipes = catalogue(1, 60000)
  cfg.cachedIDs = { [60002] = true, [60003] = true }
  cfg.prices = { [60002] = { price = 100, qty = 5 }, [60003] = { price = 25, qty = 50 } }
  cfg.responses = {
    -- First send gets a partial row set, the retry gets the full two rows.
    [1] = { delay = 0.3, rows = { { itemKey = { itemID = 60002, itemLevel = 5 }, minPrice = 100, totalQuantity = 5 } } },
  }
  setCatalogue(recipes)
  check(Scanner.Start(), "scan started with partial response")
  local steps = runTimers(5000)
  check(#timers == 0, "timers drained, steps=" .. steps)
  check(#calls.search == 2, "partial batch retried once, got " .. #calls.search)
  check(SuppleStonksDB.prices[60002].price == 100 and SuppleStonksDB.prices[60003].price == 25,
    "full batch priced both items, no false zero for 60003")
end

------------------------------------------------------------------------
-- 7. Every batch fails: old prices stay and the timestamp is not bumped
------------------------------------------------------------------------
do
  reset({ responses = { [1] = {}, [2] = {} } })
  local recipes = catalogue(1, 80000)
  cfg.cachedIDs = { [80002] = true, [80003] = true }
  cfg.prices = { [80002] = { price = 100, qty = 5 }, [80003] = { price = 25, qty = 50 } }
  SuppleStonksDB.prices[80002] = { price = 777, qty = 1 }
  local oldTimestamp = SuppleStonksDB.priceScannedAt
  setCatalogue(recipes)
  check(Scanner.Start(), "scan started with both sends dropped")
  local steps = runTimers(5000)
  check(#timers == 0, "timers drained, steps=" .. steps)
  check(SuppleStonksDB.prices[80002].price == 777, "old price kept")
  check(SuppleStonksDB.priceScannedAt == oldTimestamp, "failed scan does not mark prices fresh")
  check(text():find("Scan finished: 0 of 2 items priced", 1, true), "zero-price finish line")
end

realPrint("scanner tests ok: 7 scenarios; searches=" .. cfg.searches)
