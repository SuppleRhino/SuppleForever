------------------------------------------------------------------------
-- SuppleStonks profit engine.
--
-- Plain Lua with no WoW calls, so the maths can be tested outside the game
-- (tests/test_engine.lua). All money is integer copper.
--
-- Recipe shape:
--   { id, name, outputItemID, yieldCount, cooldown,
--     reagents = { { itemID, qty }, ... } }
-- Price book shape (one entry per item ID):
--   { [itemID] = { price = copper, qty = supply } }  -- price 0 = no listings
-- Owned shape: { [itemID] = count }  -- bags plus bank, from GetItemCount
------------------------------------------------------------------------
local M = {}

local GOLD = 10000
local SILVER = 100

M.GOLD = GOLD
M.SILVER = SILVER
M.FEE_PERCENT = 5
M.SORTS = { "profit", "total", "cost", "margin" }

local function roundCopper(value)
  if value >= 0 then
    return math.floor(value + 0.5)
  end
  return -math.floor(-value + 0.5)
end

-- Adds thousands separators to a non-negative integer.
local function commas(value)
  local text = tostring(value)
  local result = text
  while true do
    local replaced
    result, replaced = result:gsub("^(%d+)(%d%d%d)", "%1,%2")
    if replaced == 0 then
      break
    end
  end
  return result
end
M.commas = commas

-- Splits copper into sign and g/s/c. `parts` lists only the units worth showing
-- (copper is always shown when gold and silver are both zero).
function M.moneyParts(copper)
  copper = tonumber(copper) or 0
  local negative = copper < 0
  local total = math.floor(math.abs(copper) + 0.5)
  local g = math.floor(total / GOLD)
  local s = math.floor((total % GOLD) / SILVER)
  local c = total % SILVER
  local parts = {}
  if g > 0 then
    parts[#parts + 1] = { unit = "g", value = g }
  end
  if s > 0 then
    parts[#parts + 1] = { unit = "s", value = s }
  end
  if c > 0 or #parts == 0 then
    parts[#parts + 1] = { unit = "c", value = c }
  end
  return { negative = negative, gold = g, silver = s, copper = c, parts = parts }
end

-- "1,234g 56s 78c", "56s 78c", "78c". Silver and copper are padded to two digits.
function M.formatMoney(copper)
  local m = M.moneyParts(copper)
  local text
  if m.gold > 0 then
    text = commas(m.gold) .. "g " .. string.format("%02ds %02dc", m.silver, m.copper)
  elseif m.silver > 0 then
    text = string.format("%ds %02dc", m.silver, m.copper)
  else
    text = m.copper .. "c"
  end
  if m.negative then
    text = "-" .. text
  end
  return text
end

-- Compact money for sentences: "250g", "1g 60s", "8s", "99s 20c", "-43s".
function M.formatCompact(copper)
  local m = M.moneyParts(copper)
  local parts = {}
  if m.gold > 0 then
    parts[#parts + 1] = commas(m.gold) .. "g"
  end
  if m.silver > 0 then
    parts[#parts + 1] = m.silver .. "s"
  end
  if m.copper > 0 or #parts == 0 then
    parts[#parts + 1] = m.copper .. "c"
  end
  return (m.negative and "-" or "") .. table.concat(parts, " ")
end

-- Margin fraction to one decimal percent: 0.29875 -> "29.9%".
function M.formatPercent(fraction)
  local percent = (tonumber(fraction) or 0) * 100
  if math.abs(percent) < 0.05 then
    percent = 0
  end
  return string.format("%.1f%%", percent)
end

-- 5% of the sale price, paid upfront, rounded to the nearest copper.
function M.listingFee(sale)
  sale = tonumber(sale) or 0
  if sale <= 0 then
    return 0
  end
  return math.floor((sale + 10) / 20)
end

------------------------------------------------------------------------
-- Per-craft economics.
--   prices[id] = { price, qty }; price <= 0 or missing means no auction listing.
-- Returns { ok = false, reason = "no_sale" | "no_reagent", detail } when the
-- recipe cannot be priced.
------------------------------------------------------------------------
function M.economics(recipe, prices)
  local outputID = recipe.outputItemID
  local outputEntry = outputID and prices and prices[outputID] or nil
  local unitSale = outputEntry and tonumber(outputEntry.price) or 0
  if unitSale <= 0 then
    return { ok = false, reason = "no_sale", detail = recipe.name }
  end

  local yieldCount = math.max(1, math.floor(tonumber(recipe.yieldCount) or 1))
  local sale = unitSale * yieldCount
  local lines = {}
  local reagentCost = 0
  local missing = nil
  for _, reagent in ipairs(recipe.reagents or {}) do
    local itemID = reagent.itemID
    local qty = tonumber(reagent.qty) or 0
    local entry = prices and prices[itemID] or nil
    local unit = entry and tonumber(entry.price) or 0
    local source = "ah"
    if unit <= 0 then
      source = "none"
      missing = missing or reagent.name or tostring(itemID)
    else
      reagentCost = reagentCost + qty * unit
    end
    lines[#lines + 1] = {
      itemID = itemID,
      name = reagent.name,
      qty = qty,
      price = unit,
      cost = qty * unit,
      source = source,
    }
  end
  if missing then
    return { ok = false, reason = "no_reagent", detail = missing, lines = lines }
  end

  local fee = M.listingFee(sale)
  local cost = reagentCost + fee
  local profit = sale - cost
  return {
    ok = true,
    saleUnit = unitSale,
    yieldCount = yieldCount,
    sale = sale,
    reagent = reagentCost,
    fee = fee,
    cost = cost,
    profit = profit,
    margin = sale > 0 and (profit / sale) or 0,
    supply = tonumber(outputEntry.qty) or 0,
    lines = lines,
  }
end

------------------------------------------------------------------------
-- Budget plan: the largest number of crafts whose total cost fits the
-- budget. Reagents already owned are consumed first (when useOwned), then
-- the rest is bought at the scanned prices. Every craft also pays the fee.
------------------------------------------------------------------------
function M.plan(econ, recipe, owned, budget, useOwned)
  budget = math.max(0, math.floor(tonumber(budget) or 0))
  local fee = econ.fee
  local lines = {}
  for index, line in ipairs(econ.lines) do
    local have = 0
    if useOwned and owned then
      have = math.max(0, math.floor(tonumber(owned[line.itemID]) or 0))
    end
    lines[index] = {
      itemID = line.itemID,
      name = line.name,
      qty = line.qty,
      price = line.price,
      source = line.source,
      owned = have,
    }
  end

  local function costFor(n)
    local buy = 0
    for _, line in ipairs(lines) do
      local need = line.qty * n
      local free = need < line.owned and need or line.owned
      buy = buy + (need - free) * line.price
    end
    return buy + fee * n
  end

  -- Upper bound for the binary search: every craft costs at least the fee.
  -- With a zero fee (sales under 10c), double until the cost passes the budget;
  -- owned reagents are finite and priced reagents positive, so it always will.
  local high
  if fee > 0 then
    high = math.floor(budget / fee)
  else
    high = 1
    local guard = 0
    while costFor(high) <= budget and guard < 48 do
      high = high * 2
      guard = guard + 1
    end
    if costFor(high) <= budget then
      high = high - 1
    end
  end

  local low = 0
  while low < high do
    local mid = math.ceil((low + high) / 2)
    if costFor(mid) <= budget then
      low = mid
    else
      high = mid - 1
    end
  end

  local n = low
  local totalCost = costFor(n)
  local revenue = econ.sale * n
  local plan = {
    n = n,
    cost = totalCost,
    revenue = revenue,
    profit = revenue - totalCost,
    remainder = budget - totalCost,
    fee = fee,
    feeTotal = fee * n,
    lines = lines,
    savings = 0,
  }
  for _, line in ipairs(lines) do
    local need = line.qty * n
    local free = need < line.owned and need or line.owned
    line.need = need
    line.free = free
    line.bought = need - free
    line.cost = line.bought * line.price
    line.savings = free * line.price
    plan.savings = plan.savings + line.savings
  end
  return plan
end

-- Reagents still to buy for a plan: { { itemID, name, qty, cost, price }, ... }
function M.buyList(plan)
  local list = {}
  for _, line in ipairs(plan.lines or {}) do
    if line.bought > 0 then
      list[#list + 1] = {
        itemID = line.itemID,
        name = line.name,
        qty = line.bought,
        cost = line.cost,
        price = line.price,
      }
    end
  end
  return list
end

local function nameOf(recipe)
  return (recipe.name or ""):lower()
end

local function compareEntries(a, b, sort)
  local first, second
  if sort == "total" then
    first, second = b.plan.profit, a.plan.profit
  elseif sort == "cost" then
    first, second = a.econ.cost, b.econ.cost
  elseif sort == "margin" then
    first, second = b.econ.margin, a.econ.margin
  else
    first, second = b.econ.profit, a.econ.profit
  end
  if first ~= second then
    return first < second
  end
  local nameA, nameB = nameOf(a.recipe), nameOf(b.recipe)
  if nameA ~= nameB then
    return nameA < nameB
  end
  return (a.recipe.id or 0) < (b.recipe.id or 0)
end

------------------------------------------------------------------------
-- Analyses every learned recipe of one profession.
--   opts = { budget, useOwned, onlyProfitable, search, sort }
-- Returns { entries = { { recipe, econ, plan }, ... }, hidden = { { recipe, reason, detail } } }
-- `hidden` only lists recipes that could not be priced (no auction data, or
-- a cooldown recipe); entries removed by the search box or the profitable-only
-- tick are simply not listed.
------------------------------------------------------------------------
function M.analyze(recipes, prices, owned, budget, opts)
  opts = opts or {}
  local query = tostring(opts.search or ""):lower():match("^%s*(.-)%s*$") or ""
  local entries = {}
  local hidden = {}
  for _, recipe in ipairs(recipes or {}) do
    if recipe.cooldown then
      hidden[#hidden + 1] = { recipe = recipe, reason = "cooldown" }
    else
      local econ = M.economics(recipe, prices)
      if not econ.ok then
        hidden[#hidden + 1] = { recipe = recipe, reason = econ.reason, detail = econ.detail }
      else
        local matches = query == "" or nameOf(recipe):find(query, 1, true) ~= nil
        if matches and (not opts.onlyProfitable or econ.profit > 0) then
          entries[#entries + 1] = {
            recipe = recipe,
            econ = econ,
            plan = M.plan(econ, recipe, owned, budget, opts.useOwned),
          }
        end
      end
    end
  end
  local sort = opts.sort or "profit"
  table.sort(entries, function(a, b)
    return compareEntries(a, b, sort)
  end)
  return { entries = entries, hidden = hidden }
end

-- "1 recipe hidden: Runecloth Gloves (no auction data)"
function M.hiddenSummary(hidden, maxShown)
  if not hidden or #hidden == 0 then
    return ""
  end
  maxShown = maxShown or 3
  local parts = {}
  for index = 1, math.min(#hidden, maxShown) do
    local item = hidden[index]
    local reason
    if item.reason == "cooldown" then
      reason = "on cooldown"
    elseif item.reason == "no_reagent" and item.detail then
      reason = "no auction data for " .. tostring(item.detail)
    else
      reason = "no auction data"
    end
    parts[#parts + 1] = tostring(item.recipe.name or "?") .. " (" .. reason .. ")"
  end
  local text = (#hidden == 1 and "1 recipe hidden: " or (#hidden .. " recipes hidden: ")) ..
    table.concat(parts, ", ")
  if #hidden > maxShown then
    text = text .. " +" .. (#hidden - maxShown) .. " more"
  end
  return text
end

-- "just now", "4 min ago", "2 hrs ago", "1 day ago".
function M.formatAge(seconds)
  seconds = math.max(0, math.floor(tonumber(seconds) or 0))
  if seconds < 45 then
    return "just now"
  elseif seconds < 90 then
    return "1 min ago"
  elseif seconds < 3600 then
    return math.floor(seconds / 60) .. " min ago"
  elseif seconds < 5400 then
    return "1 hr ago"
  elseif seconds < 86400 then
    return math.floor(seconds / 3600) .. " hrs ago"
  elseif seconds < 172800 then
    return "1 day ago"
  end
  return math.floor(seconds / 86400) .. " days ago"
end

M.STALE_AFTER_SECONDS = 30 * 60

function M.isStale(seconds)
  return (tonumber(seconds) or 0) >= M.STALE_AFTER_SECONDS
end

------------------------------------------------------------------------
-- Buy list as a printable chat message, e.g.
-- "SuppleStonks buy list for Mageweave Bag (222 crafts): 888 x Bolt of Mageweave, 222 x Heavy Silken Thread."
-- Returns nil when there is nothing to buy.
------------------------------------------------------------------------
function M.buyListMessage(recipeName, plan, list)
  list = list or M.buyList(plan)
  if #list == 0 then
    return nil
  end
  local parts = {}
  for _, item in ipairs(list) do
    parts[#parts + 1] = item.qty .. " x " .. (item.name or ("item " .. tostring(item.itemID)))
  end
  return "SuppleStonks buy list for " .. tostring(recipeName) .. " (" .. plan.n ..
    (plan.n == 1 and " craft" or " crafts") .. "): " .. table.concat(parts, ", ") .. "."
end

_G.SuppleStonksEngine = M
_G.SuppleForeverEngine = M
return M
