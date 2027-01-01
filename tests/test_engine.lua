-- Unit tests for addon/SuppleStonks/Engine.lua (pure Lua, no WoW needed).
-- Run: node run.mjs ..\..\tests\test_engine.lua ..\..\addon\SuppleStonks\Engine.lua
local E = dofile(assert(arg and arg[1] or "addon/SuppleStonks/Engine.lua"))

local passed = 0
local function check(condition, message)
  if not condition then
    error("FAIL: " .. tostring(message), 2)
  end
  passed = passed + 1
end
local function eq(actual, expected, label)
  if actual ~= expected then
    error("FAIL: " .. tostring(label) .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
  end
  passed = passed + 1
end

------------------------------------------------------------------------
-- Money formatting
------------------------------------------------------------------------
eq(E.formatMoney(0), "0c", "zero")
eq(E.formatMoney(7), "7c", "copper only")
eq(E.formatMoney(99), "99c", "99c")
eq(E.formatMoney(100), "1s 00c", "padded copper")
eq(E.formatMoney(105), "1s 05c", "padded copper 2")
eq(E.formatMoney(9999), "99s 99c", "silver only")
eq(E.formatMoney(10000), "1g 00s 00c", "gold only")
eq(E.formatMoney(16000), "1g 60s 00c", "1g 60s")
eq(E.formatMoney(12345678), "1,234g 56s 78c", "thousands")
eq(E.formatMoney(2500000), "250g 00s 00c", "250g")
eq(E.formatMoney(1234567890), "123,456g 78s 90c", "millions")
eq(E.formatMoney(-4300), "-43s 00c", "negative money")
eq(E.formatMoney(-7), "-7c", "negative copper")

eq(E.formatCompact(0), "0c", "compact zero")
eq(E.formatCompact(2500000), "250g", "compact 250g")
eq(E.formatCompact(16000), "1g 60s", "compact 1g 60s")
eq(E.formatCompact(10001), "1g 1c", "compact skips empty unit")
eq(E.formatCompact(800), "8s", "compact 8s")
eq(E.formatCompact(9920), "99s 20c", "compact 99s 20c")
eq(E.formatCompact(5), "5c", "compact 5c")
eq(E.formatCompact(500), "5s", "compact 5s")
eq(E.formatCompact(-4300), "-43s", "compact negative")
eq(E.formatCompact(100), "1s", "compact 1s")

local parts = E.moneyParts(16000)
eq(parts.negative, false, "parts sign")
eq(parts.gold, 1, "parts gold")
eq(parts.silver, 60, "parts silver")
eq(parts.copper, 0, "parts copper")
eq(#parts.parts, 2, "parts count drops zero copper")
eq(parts.parts[1].unit, "g", "parts unit 1")
eq(parts.parts[1].value, 1, "parts value 1")
eq(parts.parts[2].unit, "s", "parts unit 2")
eq(parts.parts[2].value, 60, "parts value 2")

parts = E.moneyParts(0)
eq(#parts.parts, 1, "zero shows one coin")
eq(parts.parts[1].unit, "c", "zero shows copper")
eq(parts.parts[1].value, 0, "zero copper value")

parts = E.moneyParts(-4300)
eq(parts.negative, true, "negative sign")
eq(#parts.parts, 1, "negative parts count")
eq(parts.parts[1].unit, "s", "negative unit")
eq(parts.parts[1].value, 43, "negative value")

parts = E.moneyParts(10101)
eq(#parts.parts, 3, "all three coins")
eq(parts.parts[1].unit, "g", "all coins g")
eq(parts.parts[2].unit, "s", "all coins s")
eq(parts.parts[2].value, 1, "all coins s value")
eq(parts.parts[3].unit, "c", "all coins c")
eq(parts.parts[3].value, 1, "all coins c value")

eq(E.commas(1234567), "1,234,567", "commas")
eq(E.commas(999), "999", "commas short")
eq(E.formatPercent(0.29875), "29.9%", "percent")
eq(E.formatPercent(0), "0.0%", "percent zero")
eq(E.formatPercent(-0.119444), "-11.9%", "percent negative")
eq(E.formatPercent(-0.0001), "0.0%", "percent negative zero")

------------------------------------------------------------------------
-- Listing fee: 5% of total sale price, rounded to the nearest copper
------------------------------------------------------------------------
eq(E.listingFee(16000), 800, "fee 16000")
eq(E.listingFee(29000), 1450, "fee 29000")
eq(E.listingFee(100), 5, "fee 100")
eq(E.listingFee(110), 6, "fee rounds half up")
eq(E.listingFee(10), 1, "fee 10c rounds up")
eq(E.listingFee(9), 0, "fee under 10c rounds to 0")
eq(E.listingFee(1001), 50, "fee 1001")
eq(E.listingFee(1010), 51, "fee 1010")
eq(E.listingFee(0), 0, "fee zero")
eq(E.listingFee(-500), 0, "fee negative sale")

------------------------------------------------------------------------
-- Sample data copied from the approved mock-up so the numbers match it
------------------------------------------------------------------------
local function R(id, name, outputID, yieldCount, mats)
  local reagents = {}
  for _, pair in ipairs(mats) do
    reagents[#reagents + 1] = { itemID = pair[1], qty = pair[2], name = pair[3] }
  end
  return { id = id, name = name, outputItemID = outputID, yieldCount = yieldCount, reagents = reagents }
end

-- item IDs here are arbitrary labels; only consistency matters. Bolts are both
-- crafted outputs and reagents, so they have one ID each (the *Mat names are
-- aliases for readability when a bolt is used as a reagent).
local ITEM = {
  bag = 1001, belt = 1002, gloves = 1003, boltRune = 1004, boltMage = 1005, cloak = 1006,
  mageCloth = 2001, runeCloth = 2002, silkThread = 2006, redDye = 2007, runeThread = 2008,
}
ITEM.boltMageMat = ITEM.boltMage
ITEM.boltRuneMat = ITEM.boltRune

local function p(price, qty)
  return { price = price, qty = qty or 1 }
end

local samplePrices = {
  [ITEM.bag] = p(16000, 14), [ITEM.belt] = p(29000, 6), [ITEM.gloves] = p(11200, 9),
  [ITEM.boltRune] = p(7600, 22), [ITEM.boltMage] = p(2480, 31), [ITEM.cloak] = p(36000, 3),
  [ITEM.mageCloth] = p(950, 500), [ITEM.runeCloth] = p(1420, 300),
  [ITEM.silkThread] = p(500, 100), [ITEM.redDye] = p(400, 50), [ITEM.runeThread] = p(500, 50),
}

local bag = R(1, "Mageweave Bag", ITEM.bag, 1, { { ITEM.boltMageMat, 4, "Bolt of Mageweave" }, { ITEM.silkThread, 1, "Heavy Silken Thread" } })
local belt = R(2, "Runecloth Belt", ITEM.belt, 1, { { ITEM.boltRuneMat, 3, "Bolt of Runecloth" }, { ITEM.runeThread, 1, "Rune Thread" } })
local gloves = R(3, "Red Mageweave Gloves", ITEM.gloves, 1, { { ITEM.boltMageMat, 3, "Bolt of Mageweave" }, { ITEM.redDye, 1, "Red Dye" } })
local boltRune = R(4, "Bolt of Runecloth", ITEM.boltRune, 1, { { ITEM.runeCloth, 4, "Runecloth" } })
local boltMage = R(5, "Bolt of Mageweave", ITEM.boltMage, 1, { { ITEM.mageCloth, 2, "Mageweave Cloth" } })
local cloak = R(6, "Cindercloth Cloak", ITEM.cloak, 1, { { ITEM.boltRuneMat, 5, "Bolt of Runecloth" }, { ITEM.runeThread, 1, "Rune Thread" } })
local noData = R(7, "Runecloth Gloves", 1999, 1, { { ITEM.runeCloth, 3, "Runecloth" }, { ITEM.runeThread, 1, "Rune Thread" } })
local cooldown = R(8, "Mooncloth", 1998, 1, { { ITEM.runeCloth, 4, "Runecloth" } })
cooldown.cooldown = 14400
local allRecipes = { bag, belt, gloves, boltRune, boltMage, cloak, noData, cooldown }

local sampleOwned = {
  [ITEM.mageCloth] = 20, [ITEM.boltMageMat] =12, [ITEM.runeCloth] = 40, [ITEM.silkThread] = 3,
}
local BUDGET = 250 * 10000 -- 250g

------------------------------------------------------------------------
-- economics()
------------------------------------------------------------------------
local econ = E.economics(bag, samplePrices)
check(econ.ok, "bag priced")
eq(econ.sale, 16000, "bag sale")
eq(econ.reagent, 4 * 2480 + 500, "bag reagent cost")
eq(econ.fee, 800, "bag fee")
eq(econ.cost, 11220, "bag cost")
eq(econ.profit, 4780, "bag profit")
eq(econ.margin, 4780 / 16000, "bag margin")
eq(econ.supply, 14, "bag supply")

eq(E.economics(belt, samplePrices).cost, 3 * 7600 + 500 + 1450, "belt cost")
eq(E.economics(gloves, samplePrices).profit, 11200 - (3 * 2480 + 400 + 560), "gloves profit")
eq(E.economics(boltRune, samplePrices).profit, 7600 - (4 * 1420 + 380), "bolt of runecloth profit")
eq(E.economics(boltMage, samplePrices).profit, 2480 - (2 * 950 + 124), "bolt of mageweave profit")
eq(E.economics(cloak, samplePrices).profit, 36000 - (5 * 7600 + 500 + 1800), "cloak profit")

local miss = E.economics(noData, samplePrices)
eq(miss.ok, false, "no listing is not priced")
eq(miss.reason, "no_sale", "no listing reason")
miss = E.economics(cooldown, samplePrices)
eq(miss.ok, false, "cooldown recipe has no output price")
eq(miss.reason, "no_sale", "reason for missing output")

-- Missing reagent price, no vendor fallback: not priced.
local noReagentPrices = { [ITEM.bag] = p(16000) }
local econ2 = E.economics(bag, noReagentPrices)
eq(econ2.ok, false, "missing reagent is not priced")
eq(econ2.reason, "no_reagent", "missing reagent reason")
eq(econ2.detail, "Bolt of Mageweave", "missing reagent name")

-- A reagent with no listing is never treated as free or vendor-priced.
local noReagent = E.economics(bag, { [ITEM.bag] = p(16000), [ITEM.boltMageMat] = p(0, 0), [ITEM.silkThread] = p(500) })
eq(noReagent.ok, false, "no auction listing for a reagent hides the recipe")
eq(noReagent.reason, "no_reagent", "zero-price reagent reason")
eq(noReagent.lines[1].source, "none", "unpriced reagent source")

-- A price of 0 means no listings, never a free reagent.
local free = E.economics(bag, { [ITEM.bag] = p(16000), [ITEM.boltMageMat] = p(0), [ITEM.silkThread] = p(500) })
eq(free.ok, false, "zero price is not free")

-- Multi-yield recipe: 3 reagents make 2 items.
local multi = R(10, "Multi", 3001, 2, { { 3002, 3, "Cloth" } })
local me = E.economics(multi, { [3001] = p(600), [3002] = p(100) })
check(me.ok, "multi priced")
eq(me.sale, 1200, "multi sale is unit price x yield")
eq(me.reagent, 300, "multi reagent cost")
eq(me.fee, 60, "multi fee")
eq(me.profit, 840, "multi profit")
eq(me.margin, 0.7, "multi margin")

-- Yield below 1 or missing is treated as 1.
eq(E.economics(R(11, "Odd", 3001, 0, { { 3002, 1, "x" } }), { [3001] = p(100), [3002] = p(10) }).sale, 100, "yield 0 is 1")
eq(E.economics(R(12, "NoYield", 3001, nil, { { 3002, 1, "x" } }), { [3001] = p(100), [3002] = p(10) }).sale, 100, "nil yield is 1")

------------------------------------------------------------------------
-- plan(): mock-up numbers
------------------------------------------------------------------------
local bagEcon = E.economics(bag, samplePrices)
local plan = E.plan(bagEcon, bag, sampleOwned, BUDGET, false)
eq(plan.n, 222, "bag crafts without owned reagents")
eq(plan.cost, 222 * 11220, "bag total cost")
eq(plan.cost, 2490840, "bag total cost copper")
eq(E.formatMoney(plan.cost), "249g 08s 40c", "bag total cost text")
eq(plan.revenue, 222 * 16000, "bag revenue")
eq(plan.profit, 222 * 4780, "bag expected profit")
eq(plan.profit, 1061160, "bag expected profit copper")
eq(plan.remainder, BUDGET - 2490840, "bag gold left")
eq(plan.savings, 0, "no savings without owned toggle")
eq(plan.lines[1].bought, 888, "buys all bolts")
eq(plan.lines[2].bought, 222, "buys all thread")

local bagPlanWithMats = E.plan(bagEcon, bag, sampleOwned, BUDGET, true)
eq(bagPlanWithMats.n, 225, "bag crafts with owned reagents")
eq(bagPlanWithMats.cost, 2493240, "bag total cost with mats")
eq(E.formatMoney(bagPlanWithMats.cost), "249g 32s 40c", "bag cost text with mats")
eq(bagPlanWithMats.profit, 1106760, "bag expected profit with mats")
eq(E.formatMoney(bagPlanWithMats.profit), "110g 67s 60c", "bag profit text with mats")
eq(bagPlanWithMats.remainder, 6760, "bag gold left with mats")
eq(bagPlanWithMats.savings, 12 * 2480 + 3 * 500, "savings from owned reagents")
eq(bagPlanWithMats.savings, 31260, "savings copper")
eq(E.formatCompact(bagPlanWithMats.savings), "3g 12s 60c", "savings text")
eq(bagPlanWithMats.lines[1].need, 900, "bolt need")
eq(bagPlanWithMats.lines[1].free, 12, "bolt free")
eq(bagPlanWithMats.lines[1].bought, 888, "bolt bought")
eq(bagPlanWithMats.lines[1].cost, 888 * 2480, "bolt line cost")
eq(bagPlanWithMats.lines[2].free, 3, "thread free")
eq(bagPlanWithMats.lines[2].bought, 222, "thread bought")
eq(bagPlanWithMats.lines[2].cost, 222 * 500, "thread line cost")

local buys = E.buyList(bagPlanWithMats)
eq(#buys, 2, "two buy lines")
eq(buys[1].qty, 888, "buy line 1 qty")
eq(buys[2].qty, 222, "buy line 2 qty")
eq(E.formatMoney(buys[1].cost), "220g 22s 40c", "buy line 1 cost")
eq(E.formatMoney(buys[2].cost), "11g 10s 00c", "buy line 2 cost")
eq(E.buyListMessage("Mageweave Bag", bagPlanWithMats),
  "SuppleStonks buy list for Mageweave Bag (225 crafts): 888 x Bolt of Mageweave, 222 x Heavy Silken Thread.",
  "buy list chat message")

-- Owned reagents stored in the bank also count (any positive count is used).
local bankOnly = { [ITEM.boltMageMat] = 4, [ITEM.silkThread] = 1 }
local oneFree = E.plan(bagEcon, bag, bankOnly, 100000, true)
eq(oneFree.n, 9, "one craft of owned mats then paid crafts")
eq(oneFree.cost, 1 * 800 + 8 * 11220, "first craft costs only the fee")
eq(oneFree.savings, 4 * 2480 + 500, "owned mats savings")

-- Budget 0: nothing affordable, no negative numbers.
local zero = E.plan(bagEcon, bag, sampleOwned, 0, true)
eq(zero.n, 0, "zero budget crafts")
eq(zero.cost, 0, "zero budget cost")
eq(zero.profit, 0, "zero budget profit")
eq(zero.remainder, 0, "zero budget left")
eq(zero.lines[1].need, 0, "zero budget need")
eq(zero.lines[1].free, 0, "zero budget free")
eq(zero.lines[1].bought, 0, "zero budget bought")

-- Negative budget is treated as 0, nil as 0.
eq(E.plan(bagEcon, bag, sampleOwned, -500, true).n, 0, "negative budget")
eq(E.plan(bagEcon, bag, sampleOwned, nil, true).n, 0, "nil budget")

-- Owned reagents cover every craft the budget allows: only fees are paid.
local cheap = R(20, "Cheap", 4001, 1, { { 4002, 1, "Mat" } })
local cheapEcon = E.economics(cheap, { [4001] = p(1000), [4002] = p(100) })
local covered = E.plan(cheapEcon, cheap, { [4002] = 50 }, 2500, true)
eq(covered.n, 50, "all crafts covered by owned mats")
eq(covered.cost, 50 * 50, "covered crafts pay only the fee")
eq(covered.remainder, 0, "covered crafts gold left")
eq(covered.savings, 50 * 100, "covered crafts savings")
-- With a bigger budget the plan keeps buying mats and crafting past the owned ones.
local pastOwned = E.plan(cheapEcon, cheap, { [4002] = 50 }, 5000, true)
eq(pastOwned.n, 66, "plan continues past owned mats")
eq(pastOwned.cost, 16 * 100 + 66 * 50, "past-owned cost")
eq(pastOwned.lines[1].free, 50, "only 50 reagents are free")
eq(pastOwned.lines[1].bought, 16, "the rest are bought")
eq(#E.buyList(covered), 0, "nothing to buy when owned covers all")
eq(E.buyListMessage("Cheap", covered), nil, "no chat message without a buy list")

-- Zero fee (sale under 10c) still terminates and finds the right count.
local tiny = R(21, "Tiny", 4101, 1, { { 4102, 1, "Scrap" } })
local tinyEcon = E.economics(tiny, { [4101] = p(9), [4102] = p(1) })
eq(tinyEcon.fee, 0, "tiny sale has zero fee")
local tinyPlan = E.plan(tinyEcon, tiny, {}, 100, false)
eq(tinyPlan.n, 100, "zero-fee plan buys 100 crafts")
eq(tinyPlan.cost, 100, "zero-fee plan cost")
eq(tinyPlan.profit, 800, "zero-fee plan profit")
local tinyOwned = E.plan(tinyEcon, tiny, { [4102] = 10 }, 50, true)
eq(tinyOwned.n, 60, "zero-fee plan with owned mats crafts 10 free then 50 bought")
eq(tinyOwned.cost, 50, "zero-fee owned cost")
eq(tinyOwned.savings, 10, "zero-fee owned savings")

-- Loss-making recipe still gets a plan.
local cloakEcon = E.economics(cloak, samplePrices)
local cloakPlan = E.plan(cloakEcon, cloak, sampleOwned, BUDGET, false)
eq(cloakEcon.profit, -4300, "cloak loses 43s per craft")
eq(cloakPlan.n, 62, "cloak crafts affordable")
eq(cloakPlan.profit, 62 * -4300, "cloak expected loss")

------------------------------------------------------------------------
-- plan(): binary search equals a brute-force count across many budgets
------------------------------------------------------------------------
local bruteRecipes = { bag, belt, gloves, boltRune, boltMage, multi, tiny }
local brutePrices = {
  [ITEM.bag] = p(16000), [ITEM.belt] = p(29000), [ITEM.gloves] = p(11200), [ITEM.cloak] = p(36000),
  [ITEM.boltRune] = p(7600), [ITEM.boltMage] = p(2480), [ITEM.mageCloth] = p(950), [ITEM.runeCloth] = p(1420),
  [ITEM.silkThread] = p(500), [ITEM.redDye] = p(400), [ITEM.runeThread] = p(500),
  [3001] = p(600), [3002] = p(100), [4101] = p(9), [4102] = p(1),
}
for _, recipe in ipairs(bruteRecipes) do
  local e2 = E.economics(recipe, brutePrices)
  check(e2.ok, "brute economics ok " .. recipe.name)
  for _, useOwned in ipairs({ false, true }) do
    for _, budget in ipairs({ 0, 1, 50, 99, 100, 101, 500, 2024, 11220, 24750, 100000, 777777, 2500000 }) do
      local got = E.plan(e2, recipe, sampleOwned, budget, useOwned)
      -- Brute force: cost of k crafts never decreases in k, so count up.
      local function costFor(n)
        local buy = 0
        for _, line in ipairs(e2.lines) do
          local own = useOwned and (sampleOwned[line.itemID] or 0) or 0
          local need = line.qty * n
          local free = math.min(need, own)
          buy = buy + (need - free) * line.price
        end
        return buy + e2.fee * n
      end
      -- Small budgets: count up one craft at a time. Every budget: the answer
      -- is the largest n that fits, which holds exactly when n fits and n+1 not.
      if budget <= 100000 then
        local best = 0
        while costFor(best + 1) <= budget do
          best = best + 1
        end
        eq(got.n, best, "binary search vs brute force for " .. recipe.name .. " budget " .. budget .. " owned " .. tostring(useOwned))
      end
      check(costFor(got.n + 1) > budget, "one more craft must not fit: " .. recipe.name .. " budget " .. budget .. " owned " .. tostring(useOwned))
      eq(got.cost, costFor(got.n), "plan cost matches costFor(" .. got.n .. ") for " .. recipe.name .. " budget " .. budget)
      check(got.cost <= budget, "plan never exceeds budget")
      check(got.remainder >= 0, "remainder never negative")
      check(got.profit == got.revenue - got.cost, "profit is revenue minus cost")
    end
  end
end

------------------------------------------------------------------------
-- analyze(): ranking, filters, hidden list
------------------------------------------------------------------------
local result = E.analyze(allRecipes, samplePrices, sampleOwned, BUDGET,
  { useOwned = false, onlyProfitable = true, sort = "profit" })
eq(#result.entries, 5, "five profitable recipes")
local expectedOrder = { "Mageweave Bag", "Runecloth Belt", "Red Mageweave Gloves", "Bolt of Runecloth", "Bolt of Mageweave" }
for index, name in ipairs(expectedOrder) do
  eq(result.entries[index].recipe.name, name, "rank " .. index)
  eq(result.entries[index].econ.profit, ({ 4780, 4250, 2800, 1540, 456 })[index], "profit rank " .. index)
  eq(result.entries[index].plan.n, ({ 222, 101, 297, 412, 1235 })[index], "crafts rank " .. index)
end
eq(#result.hidden, 2, "two hidden recipes (no data + cooldown)")
eq(result.hidden[1].recipe.name, "Runecloth Gloves", "hidden no data name")
eq(result.hidden[1].reason, "no_sale", "hidden no data reason")
eq(result.hidden[2].recipe.name, "Mooncloth", "hidden cooldown name")
eq(result.hidden[2].reason, "cooldown", "hidden cooldown reason")
eq(E.hiddenSummary(result.hidden), "2 recipes hidden: Runecloth Gloves (no auction data), Mooncloth (on cooldown)", "hidden summary")

-- Profitable-only off lists the loss-maker too, at the bottom.
result = E.analyze(allRecipes, samplePrices, sampleOwned, BUDGET, { useOwned = false, onlyProfitable = false, sort = "profit" })
eq(#result.entries, 6, "all priced recipes listed")
eq(result.entries[6].recipe.name, "Cindercloth Cloak", "loss maker last")
eq(result.entries[6].econ.profit, -4300, "loss maker profit")
eq(E.formatCompact(-result.entries[6].econ.profit), "43s", "loss text")
eq(#result.hidden, 2, "hidden list unchanged by profitable-only")

-- Owned reagents change affordable crafts and totals.
result = E.analyze(allRecipes, samplePrices, sampleOwned, BUDGET, { useOwned = true, onlyProfitable = true, sort = "profit" })
eq(result.entries[1].recipe.name, "Mageweave Bag", "bag still first with owned mats")
eq(result.entries[1].plan.n, 225, "bag 225 with owned mats")
local byName = {}
for _, entry in ipairs(result.entries) do
  byName[entry.recipe.name] = entry
end
eq(byName["Red Mageweave Gloves"].plan.n, 301, "gloves crafts with owned bolts")
eq(byName["Bolt of Runecloth"].plan.n, 421, "bolt of runecloth crafts with owned runecloth")
eq(byName["Bolt of Mageweave"].plan.n, 1244, "bolt of mageweave crafts with owned cloth")
eq(byName["Runecloth Belt"].plan.n, 101, "runecloth belt has no owned reagents in this sample")
eq(byName["Mageweave Bag"].plan.savings, 31260, "bag savings")

-- Sort: total profit (with owned mats).
result = E.analyze(allRecipes, samplePrices, sampleOwned, BUDGET, { useOwned = true, onlyProfitable = true, sort = "total" })
local total = {}
for _, entry in ipairs(result.entries) do
  total[#total + 1] = entry.recipe.name
  if #total > 1 then
    check(result.entries[#total - 1].plan.profit >= entry.plan.profit, "total sort descending")
  end
end
eq(total[1], "Mageweave Bag", "best total profit first")
eq(total[2], "Red Mageweave Gloves", "second best total profit")
eq(total[5], "Runecloth Belt", "lowest total profit last")

-- Sort: cost ascending.
result = E.analyze(allRecipes, samplePrices, sampleOwned, BUDGET, { sort = "cost" })
for index = 2, #result.entries do
  check(result.entries[index - 1].econ.cost <= result.entries[index].econ.cost, "cost sort ascending")
end
eq(result.entries[1].recipe.name, "Bolt of Mageweave", "cheapest recipe first")

-- Sort: margin descending.
result = E.analyze(allRecipes, samplePrices, sampleOwned, BUDGET, { sort = "margin" })
for index = 2, #result.entries do
  check(result.entries[index - 1].econ.margin >= result.entries[index].econ.margin, "margin sort descending")
end

-- Search: case-insensitive substring, ignores surrounding spaces.
result = E.analyze(allRecipes, samplePrices, sampleOwned, BUDGET, { search = "  BOLT " })
eq(#result.entries, 2, "search bolt")
eq(result.entries[1].recipe.name, "Bolt of Runecloth", "search bolt 1")
eq(result.entries[2].recipe.name, "Bolt of Mageweave", "search bolt 2")
result = E.analyze(allRecipes, samplePrices, sampleOwned, BUDGET, { search = "zzz" })
eq(#result.entries, 0, "search no match")
result = E.analyze(allRecipes, samplePrices, sampleOwned, BUDGET, { search = "cloak", onlyProfitable = true })
eq(#result.entries, 0, "loss maker filtered by search + profitable only")
result = E.analyze(allRecipes, samplePrices, sampleOwned, BUDGET, { search = "cloak", onlyProfitable = false })
eq(#result.entries, 1, "loss maker found with profitable only off")
-- Search does not change the hidden list.
eq(#result.hidden, 2, "hidden list independent of search")

-- Sort ties fall back to name, then id.
local tieA = R(50, "Zebra", 5001, 1, { { 5002, 1, "m" } })
local tieB = R(51, "Alpha", 5001, 1, { { 5002, 1, "m" } })
local tieC = R(52, "Alpha", 5001, 1, { { 5002, 1, "m" } })
local tiePrices = { [5001] = p(1000), [5002] = p(100) }
result = E.analyze({ tieA, tieC, tieB }, tiePrices, {}, 100000, { sort = "profit" })
eq(result.entries[1].recipe.id, 51, "tie sorted by name then id (first)")
eq(result.entries[2].recipe.id, 52, "tie sorted by name then id (second)")
eq(result.entries[3].recipe.id, 50, "tie sorted by name then id (third)")

-- A missing reagent price hides the recipe through analyze too.
result = E.analyze({ bag }, { [ITEM.bag] = p(16000), [ITEM.silkThread] = p(500) }, {}, 100000, {})
eq(#result.entries, 0, "missing reagent hides recipe")
eq(#result.hidden, 1, "missing reagent counted as hidden")
eq(result.hidden[1].reason, "no_reagent", "hidden reason")

-- Empty recipe list and nil opts pieces do not error.
result = E.analyze({}, samplePrices, {}, 100000, {})
eq(#result.entries, 0, "empty recipe list")
eq(#result.hidden, 0, "empty hidden list")
eq(E.hiddenSummary({}), "", "empty hidden summary")
result = E.analyze(nil, nil, nil, nil, nil)
eq(#result.entries, 0, "nil inputs survive")

-- Hidden summary with several names.
eq(E.hiddenSummary({ { recipe = { name = "A" }, reason = "no_sale" } }), "1 recipe hidden: A (no auction data)", "single hidden")
eq(E.hiddenSummary({ { recipe = { name = "A" }, reason = "no_sale" }, { recipe = { name = "B" }, reason = "no_reagent", detail = "Cloth" } }),
  "2 recipes hidden: A (no auction data), B (no auction data for Cloth)", "two hidden")
eq(E.hiddenSummary({ { recipe = { name = "A" } }, { recipe = { name = "B" } }, { recipe = { name = "C" } }, { recipe = { name = "D" } }, { recipe = { name = "E" } } }),
  "5 recipes hidden: A (no auction data), B (no auction data), C (no auction data) +2 more", "many hidden")

------------------------------------------------------------------------
-- Price age
------------------------------------------------------------------------
eq(E.formatAge(-50), "just now", "negative age")
eq(E.formatAge(0), "just now", "age 0")
eq(E.formatAge(44), "just now", "age 44")
eq(E.formatAge(45), "1 min ago", "age 45")
eq(E.formatAge(89), "1 min ago", "age 89")
eq(E.formatAge(90), "1 min ago", "age 90")
eq(E.formatAge(120), "2 min ago", "age 2 min")
eq(E.formatAge(240), "4 min ago", "age 4 min")
eq(E.formatAge(3599), "59 min ago", "age 59 min")
eq(E.formatAge(3600), "1 hr ago", "age 1 hr")
eq(E.formatAge(7200), "2 hrs ago", "age 2 hrs")
eq(E.formatAge(86399), "23 hrs ago", "age 23 hrs")
eq(E.formatAge(86400), "1 day ago", "age 1 day")
eq(E.formatAge(172800), "2 days ago", "age 2 days")
eq(E.isStale(1799), false, "fresh under 30 min")
eq(E.isStale(1800), true, "stale at 30 min")
eq(E.isStale(nil), false, "nil age is not stale")

print("engine tests ok: " .. passed .. " checks")
