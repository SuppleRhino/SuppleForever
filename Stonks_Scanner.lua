------------------------------------------------------------------------
-- SuppleStonks Scanner: prices every reagent and crafted output of the
-- character's learned recipes with read-only auction queries, while the
-- Auction House is open.
--
-- Path confirmed by the v0.5.0 probe run (docs/api-findings.md):
--   1. load item data, then MakeItemKey + GetItemKeyInfo per item;
--   2. SearchForItemKeys in batches of up to 100, one batch at a time,
--      waiting for the throttle and for the browse rows;
--   3. summary rows give minPrice (lowest per-unit price) and totalQuantity.
-- Nothing is bought, bid, posted or cancelled.
------------------------------------------------------------------------
local addonName, root = ...
local ns = _G.SuppleStonksNS or {}
if type(root) == "table" then root.Stonks = root.Stonks or {}; ns = root.Stonks end
_G.SuppleStonksNS = ns

ns.Scanner = {}
local M = ns.Scanner

local BATCH_SIZE = 100        -- SearchForItemKeys limit
local THROTTLE_WAIT = 15      -- seconds to wait for the server throttle
local RESULT_WAIT = 4         -- seconds to wait for one batch's rows
local LOAD_WAIT = 8           -- seconds to wait for item data to load
local POLL_STEP = 0.2
local MAX_BATCH_RETRIES = 1

local active = nil            -- the running scan, or nil

-- Forward declarations: nextBatch, sendWithThrottle and finish call each other.
local nextBatch, sendWithThrottle, finish

local function notifyUI(method, payload)
  local ui = ns.UI
  if type(ui) == "table" and type(ui[method]) == "function" then
    pcall(ui[method], payload)
  end
end

local function ahTable()
  local ah = _G.C_AuctionHouse
  return type(ah) == "table" and ah or nil
end

local function readyToQuery()
  local ah = ahTable()
  if not ah then return false end
  local ok, ready = pcall(ah.IsThrottledMessageSystemReady)
  return ok and ready and true or false
end

-- Polls a condition every POLL_STEP until it holds or the timeout passes.
-- Only calls done while this scan is still the active one.
local function poll(run, condition, timeout, done)
  local started = GetTime()
  local step
  step = function()
    if run ~= active or run.cancelled then return end
    local ok, value = pcall(condition)
    if ok and value then
      done(false)
      return
    end
    if GetTime() - started >= timeout then
      done(true)
      return
    end
    C_Timer.After(POLL_STEP, step)
  end
  C_Timer.After(POLL_STEP, step)
end

local function progress()
  local run = active
  if not run then return end
  notifyUI("OnScanProgress", {
    done = run.priced,
    total = run.total,
    phase = run.phase,
  })
end

-- Marks every catalogue item whose data is loaded; true when all are done.
-- Item data must be cached before MakeItemKey, or the key gets itemLevel 0
-- and matches nothing (seen in the v0.4.1 probe run).
local function refreshLoadState(run)
  local c = _G.C_Item
  for _, id in ipairs(run.items) do
    if not run.loadedSet[id] then
      local cached = false
      if type(c) == "table" and type(c.IsItemDataCachedByID) == "function" then
        local ok, result = pcall(c.IsItemDataCachedByID, id)
        cached = ok and result and true or false
      end
      if not cached then
        local name = GetItemInfo and GetItemInfo(id)
        cached = name ~= nil
      end
      if cached then
        run.loadedSet[id] = true
      end
    end
  end
  for _, id in ipairs(run.items) do
    if not run.loadedSet[id] then return false end
  end
  return true
end

local function buildKeys(run)
  if run ~= active or run.cancelled then return end
  local ah = ahTable()
  if not ah then
    ns.Scanner.Stop("auction house API missing")
    return
  end
  run.keys = {}
  run.keyById = {}
  for _, id in ipairs(run.items) do
    local okKey, key = pcall(ah.MakeItemKey, id)
    if okKey and type(key) == "table" then
      local okInfo, info = pcall(ah.GetItemKeyInfo, key)
      if okInfo and type(info) == "table" then
        run.keys[#run.keys + 1] = key
        run.keyById[id] = key
      elseif run.failedReason[id] == nil then
        run.failedReason[id] = "item data"
        run.failedCount = run.failedCount + 1
      end
    elseif run.failedReason[id] == nil then
      run.failedReason[id] = "item data"
      run.failedCount = run.failedCount + 1
    end
  end

  run.batches = {}
  local batch = nil
  for _, key in ipairs(run.keys) do
    if not batch or #batch.keys >= BATCH_SIZE then
      batch = { keys = {}, idSet = {} }
      run.batches[#run.batches + 1] = batch
    end
    batch.keys[#batch.keys + 1] = key
    batch.idSet[key.itemID] = true
  end

  run.phase = "pricing"
  run.batchIndex = 0
  progress()
  nextBatch(run)
end

-- Quick count only (no writes) used while waiting for a batch's own rows.
local function harvestCount(run, batch)
  local ah = ahTable()
  if not ah then return 0 end
  local ok, rows = pcall(ah.GetBrowseResults)
  if not ok or type(rows) ~= "table" then return 0 end
  local matched = 0
  for _, row in ipairs(rows) do
    local key = type(row) == "table" and row.itemKey or nil
    local id = key and tonumber(key.itemID) or nil
    if id and batch.idSet[id] then
      matched = matched + 1
    end
  end
  return matched
end

-- Records the batch's summary rows into the pending table. Rows are one per
-- requested key; anything absent has no listings (price 0).
local function harvestBatch(run, batch)
  local ah = ahTable()
  if not ah then return end
  local ok, rows = pcall(ah.GetBrowseResults)
  if not ok or type(rows) ~= "table" then return end
  for _, row in ipairs(rows) do
    local key = type(row) == "table" and row.itemKey or nil
    local id = key and tonumber(key.itemID) or nil
    if id and batch.idSet[id] and not run.pendingSet[id] then
      run.pendingSet[id] = true
      run.priced = run.priced + 1
      local minPrice = tonumber(row.minPrice) or 0
      local qty = tonumber(row.totalQuantity) or 0
      run.pending[id] = { price = minPrice > 0 and minPrice or 0, qty = qty }
    end
  end
  for id in pairs(batch.idSet) do
    if not run.pendingSet[id] then
      run.pendingSet[id] = true
      run.pending[id] = { price = 0, qty = 0 }
      run.priced = run.priced + 1
    end
  end
end

local function markBatchFailed(run, batch, reason)
  for id in pairs(batch.idSet) do
    run.failedReason[id] = reason
    run.failedCount = run.failedCount + 1
  end
end

local function sendBatch(run, batch)
  if run ~= active or run.cancelled then return end
  local ah = ahTable()
  if not ah then
    ns.Scanner.Stop("auction house API missing")
    return
  end
  local sorts = { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } }
  run.browseSeen = false
  local ok, err = pcall(ah.SearchForItemKeys, batch.keys, sorts)
  if not ok then
    markBatchFailed(run, batch, "query error: " .. tostring(err))
    nextBatch(run)
    return
  end
  progress()
  -- SearchForItemKeys returns one row per requested key. Accepting a partial
  -- browse bucket would mean the user searched in the AH mid-scan, and every
  -- unmatched item would be committed as "no listings". Wait for the full set.
  poll(run, function()
    if not run.browseSeen then return false end
    return harvestCount(run, batch) >= #batch.keys
  end, RESULT_WAIT, function(timedOut)
    if run ~= active or run.cancelled then return end
    if timedOut then
      local retries = run.batchRetries[run.batchIndex] or 0
      if retries < MAX_BATCH_RETRIES then
        run.batchRetries[run.batchIndex] = retries + 1
        sendWithThrottle(run, batch)
        return
      end
      markBatchFailed(run, batch, "no results")
      nextBatch(run)
      return
    end
    harvestBatch(run, batch)
    progress()
    nextBatch(run)
  end)
end

nextBatch = function(run)
  if run ~= active or run.cancelled then return end
  run.batchIndex = run.batchIndex + 1
  local batch = run.batches[run.batchIndex]
  if not batch then
    finish(run)
    return
  end
  sendWithThrottle(run, batch)
end

-- Waits for the server throttle, then sends the batch. Covers retries too;
-- back-to-back sends get dropped on this client (v0.5.0 probe run).
sendWithThrottle = function(run, batch)
  if run ~= active or run.cancelled then return end
  poll(run, readyToQuery, THROTTLE_WAIT, function(timedOut)
    if run ~= active or run.cancelled then return end
    if timedOut then
      markBatchFailed(run, batch, "throttled")
      nextBatch(run)
      return
    end
    sendBatch(run, batch)
  end)
end

-- Commits the pending prices and reports. A cancelled scan keeps old prices.
finish = function(run)
  if run ~= active then return end
  active = nil
  for id, entry in pairs(run.pending) do
    ns.db.prices[id] = entry
  end
  if run.priced > 0 then
    ns.db.priceScannedAt = time()
    ns.db.priceRealm = (GetRealmName and GetRealmName()) or ""
  end
  local duration = GetTime() - run.startedAt
  notifyUI("OnScanFinished", {
    ok = true,
    stats = {
      priced = run.priced,
      failed = run.failedCount,
      total = run.total,
      duration = duration,
    },
  })
  local message = string.format("Scan finished: %d of %d items priced in %.0fs.",
    run.priced, run.total, duration)
  if run.failedCount > 0 then
    message = message .. " (" .. run.failedCount .. " not priced.)"
  end
  ns.Print(message)
end

function M.Start()
  if active then return false end
  if not ns.ready or not ns.db then return false end
  if type(C_Timer) ~= "table" or type(C_Timer.After) ~= "function" then
    notifyUI("OnScanFinished", { ok = false, reason = "timer API missing" })
    return false
  end
  if not ns.IsAuctionHouseOpen() then
    notifyUI("OnScanFinished", { ok = false, reason = "the Auction House is not open" })
    return false
  end
  local ah = ahTable()
  if not ah or type(ah.SearchForItemKeys) ~= "function" or type(ah.MakeItemKey) ~= "function" then
    notifyUI("OnScanFinished", { ok = false, reason = "auction search API missing" })
    return false
  end
  local items = ns.GetCatalogueItemIDs()
  if #items == 0 then
    notifyUI("OnScanFinished", { ok = false, reason = "no recipes captured yet - open your profession window once" })
    return false
  end

  active = {
    items = items,
    total = #items,
    loadedSet = {},
    pending = {},
    pendingSet = {},
    priced = 0,
    failedCount = 0,
    failedReason = {},
    batches = nil,
    batchIndex = 0,
    batchRetries = {},
    phase = "items",
    startedAt = GetTime(),
  }
  notifyUI("OnScanProgress", { done = 0, total = active.total, phase = "items" })

  ns.RequestItemData(items)
  poll(active, function() return refreshLoadState(active) end, LOAD_WAIT, function(timedOut)
    local run = active
    if run == nil or run.cancelled then return end
    if timedOut then
      for _, id in ipairs(run.items) do
        if not run.loadedSet[id] then
          run.failedReason[id] = "item data"
          run.failedCount = run.failedCount + 1
        end
      end
    end
    buildKeys(run)
  end)
  return true
end

function M.Stop(reason)
  local run = active
  if not run then return end
  run.cancelled = true
  active = nil
  notifyUI("OnScanFinished", { ok = false, reason = reason or "cancelled" })
end

function M.Cancel()
  M.Stop("cancelled")
end

function M.OnAuctionHouseClosed()
  M.Stop("the Auction House was closed")
end

function M.IsRunning()
  return active ~= nil
end

function M.GetProgress()
  local run = active
  if not run then return nil end
  return { done = run.priced, total = run.total, phase = run.phase }
end

function M.Init()
  ns.On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", function()
    local run = active
    if run and run.browseSeen == false then
      run.browseSeen = true
    end
  end)
end

return M
