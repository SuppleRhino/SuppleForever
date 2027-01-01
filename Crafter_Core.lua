-- SuppleCrafter - Core.lua
-- Pure logic only: no WoW globals, no frames. Loaded by the addon and by the Lua 5.1 tests.

local _, root = ...
local ns = {}
if type(root) == "table" then root.Crafter = root.Crafter or {}; ns = root.Crafter end

local Core = {}
ns.Core = Core

Core.MIN_QUANTITY = 1
Core.MAX_QUANTITY = 999
Core.DB_VERSION = 1

Core.MIN_WIDTH = 270
Core.MIN_HEIGHT = 200
Core.MAX_WIDTH = 1200
Core.MAX_HEIGHT = 1000
Core.DEFAULT_WIDTH = 332
Core.DEFAULT_HEIGHT = 384

-- Enum.CraftingReagentType.Basic
Core.BASIC_REAGENT_TYPE = 1

Core.UNKNOWN_ITEM_NAME = "Unknown item"
Core.UNKNOWN_RECIPE_NAME = "Unknown Recipe"

local DOT = "\194\183" -- UTF-8 middle dot used between summary parts

local ANCHOR_POINTS = {
	TOPLEFT = true, TOP = true, TOPRIGHT = true,
	LEFT = true, CENTER = true, RIGHT = true,
	BOTTOMLEFT = true, BOTTOM = true, BOTTOMRIGHT = true,
}
Core.ANCHOR_POINTS = ANCHOR_POINTS

local function IsFiniteNumber(value)
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function NormalizePositiveInt(value)
	value = tonumber(value)
	if IsFiniteNumber(value) and value > 0 then
		return math.floor(value)
	end
	return nil
end

local function NormalizeIcon(value)
	if type(value) == "string" and value ~= "" then
		return value
	end
	local number = NormalizePositiveInt(value)
	if number then
		return number
	end
	return nil
end

local function SafeString(value)
	if type(value) == "string" and value ~= "" then
		return value
	end
	return nil
end

function Core.Clamp(value, low, high)
	value = tonumber(value)
	if not IsFiniteNumber(value) then
		return low
	end
	if value < low then
		return low
	elseif value > high then
		return high
	end
	return value
end

-- Whole number of crafts, 1..MAX_QUANTITY. Anything unusable becomes `default` (1).
function Core.NormalizeQuantity(value, default)
	local fallback = tonumber(default)
	if not IsFiniteNumber(fallback) then
		fallback = 1
	end
	fallback = Core.Clamp(math.floor(fallback), 1, Core.MAX_QUANTITY)

	value = tonumber(value)
	if not IsFiniteNumber(value) then
		return fallback
	end
	return Core.Clamp(math.floor(value), 1, Core.MAX_QUANTITY)
end

--------------------------------------------------------------------------------
-- Window state
--------------------------------------------------------------------------------

function Core.NewWindow()
	return {
		point = "CENTER",
		relativePoint = "CENTER",
		x = 0,
		y = 0,
		width = Core.DEFAULT_WIDTH,
		height = Core.DEFAULT_HEIGHT,
		locked = false,
		shown = true,
	}
end

function Core.NormalizeWindow(win)
	if type(win) ~= "table" then
		win = {}
	end

	local point = win.point
	if type(point) ~= "string" or not ANCHOR_POINTS[point] then
		point = "CENTER"
	end
	local relativePoint = win.relativePoint
	if type(relativePoint) ~= "string" or not ANCHOR_POINTS[relativePoint] then
		relativePoint = point
	end
	win.point = point
	win.relativePoint = relativePoint

	win.x = IsFiniteNumber(win.x) and win.x or 0
	win.y = IsFiniteNumber(win.y) and win.y or 0
	win.width = Core.Clamp(math.floor(tonumber(win.width) or Core.DEFAULT_WIDTH), Core.MIN_WIDTH, Core.MAX_WIDTH)
	win.height = Core.Clamp(math.floor(tonumber(win.height) or Core.DEFAULT_HEIGHT), Core.MIN_HEIGHT, Core.MAX_HEIGHT)
	if type(win.locked) ~= "boolean" then
		win.locked = false
	end
	if type(win.shown) ~= "boolean" then
		win.shown = true
	end
	return win
end

--------------------------------------------------------------------------------
-- Saved data
--------------------------------------------------------------------------------

local function NormalizeReagent(reagent)
	if type(reagent) ~= "table" then
		return nil
	end

	local itemIDs, seen = {}, {}
	if type(reagent.itemIDs) == "table" then
		for _, raw in ipairs(reagent.itemIDs) do
			local itemID = NormalizePositiveInt(raw)
			if itemID and not seen[itemID] then
				seen[itemID] = true
				itemIDs[#itemIDs + 1] = itemID
			end
		end
	end
	if #itemIDs == 0 then
		return nil
	end

	return {
		name = SafeString(reagent.name) or Core.UNKNOWN_ITEM_NAME,
		icon = NormalizeIcon(reagent.icon),
		quantity = Core.NormalizeQuantity(reagent.quantity),
		itemIDs = itemIDs,
	}
end

function Core.NormalizeRecipe(recipe)
	if type(recipe) ~= "table" then
		return nil
	end
	local recipeID = NormalizePositiveInt(recipe.recipeID)
	if not recipeID then
		return nil
	end

	local reagents = {}
	if type(recipe.reagents) == "table" then
		for _, raw in ipairs(recipe.reagents) do
			local reagent = NormalizeReagent(raw)
			if reagent then
				reagents[#reagents + 1] = reagent
			end
		end
	end
	if #reagents == 0 then
		return nil
	end

	local quantity = Core.NormalizeQuantity(recipe.quantity)
	local crafted = Core.Clamp(math.floor(tonumber(recipe.crafted) or 0), 0, quantity)
	local lastOutputCount = tonumber(recipe.lastOutputCount)
	if not IsFiniteNumber(lastOutputCount) or lastOutputCount < 0 then
		lastOutputCount = nil
	end

	return {
		recipeID = recipeID,
		name = SafeString(recipe.name) or Core.UNKNOWN_RECIPE_NAME,
		icon = NormalizeIcon(recipe.icon),
		outputItemID = NormalizePositiveInt(recipe.outputItemID),
		quantity = quantity,
		crafted = crafted,
		lastOutputCount = lastOutputCount and math.floor(lastOutputCount) or nil,
		collapsed = recipe.collapsed == true,
		reagents = reagents,
	}
end

-- Repairs saved data in place where possible and returns the usable table.
-- Anything unusable is dropped or reset to a safe default.
function Core.NormalizeDB(db)
	if type(db) ~= "table" then
		db = {}
	end
	db.version = Core.DB_VERSION

	local recipes, seen = {}, {}
	if type(db.recipes) == "table" then
		for _, raw in ipairs(db.recipes) do
			local recipe = Core.NormalizeRecipe(raw)
			if recipe and not seen[recipe.recipeID] then
				seen[recipe.recipeID] = true
				recipes[#recipes + 1] = recipe
			end
		end
	end
	db.recipes = recipes
	db.window = Core.NormalizeWindow(db.window)
	if type(db.hintShown) ~= "boolean" then
		db.hintShown = false
	end
	return db
end

--------------------------------------------------------------------------------
-- Recipe list changes
--------------------------------------------------------------------------------

function Core.FindRecipe(db, recipeID)
	if type(db) ~= "table" or type(db.recipes) ~= "table" then
		return nil
	end
	for index, recipe in ipairs(db.recipes) do
		if recipe.recipeID == recipeID then
			return index, recipe
		end
	end
	return nil
end

-- Adds a recipe, or increments the quantity when it is already tracked.
-- Returns the stored entry and true when it was newly added.
function Core.AddRecipe(db, data)
	if type(db) ~= "table" or type(db.recipes) ~= "table" then
		return nil, false
	end
	local recipe = Core.NormalizeRecipe(data)
	if not recipe then
		return nil, false
	end

	local _, existing = Core.FindRecipe(db, recipe.recipeID)
	if existing then
		existing.name = recipe.name
		existing.icon = recipe.icon or existing.icon
		existing.outputItemID = recipe.outputItemID or existing.outputItemID
		existing.reagents = recipe.reagents
		existing.quantity = Core.NormalizeQuantity((tonumber(existing.quantity) or 1) + 1)
		return existing, false
	end

	recipe.quantity = 1
	recipe.collapsed = false
	db.recipes[#db.recipes + 1] = recipe
	return recipe, true
end

function Core.RemoveRecipe(db, recipeID)
	if type(db) ~= "table" or type(db.recipes) ~= "table" then
		return 0
	end
	local removed = 0
	for index = #db.recipes, 1, -1 do
		if db.recipes[index].recipeID == recipeID then
			table.remove(db.recipes, index)
			removed = removed + 1
		end
	end
	return removed
end

function Core.ClearRecipes(db)
	if type(db) ~= "table" or type(db.recipes) ~= "table" then
		return 0
	end
	local removed = #db.recipes
	db.recipes = {}
	return removed
end

function Core.SetQuantity(db, recipeID, quantity)
	local _, recipe = Core.FindRecipe(db, recipeID)
	if not recipe then
		return nil
	end
	recipe.quantity = Core.NormalizeQuantity(quantity)
	recipe.crafted = Core.Clamp(math.floor(tonumber(recipe.crafted) or 0), 0, recipe.quantity)
	return recipe
end

function Core.AdjustQuantity(db, recipeID, delta)
	local _, recipe = Core.FindRecipe(db, recipeID)
	if not recipe then
		return nil
	end
	delta = tonumber(delta)
	if not IsFiniteNumber(delta) then
		delta = 0
	end
	-- Keep the step an integer (0.4 up counts as +1, -0.4 counts as -1).
	if delta > 0 then
		delta = math.ceil(delta)
	elseif delta < 0 then
		delta = math.floor(delta)
	end
	local quantity = Core.NormalizeQuantity((tonumber(recipe.quantity) or 1) + delta)
	recipe.quantity = quantity
	recipe.crafted = Core.Clamp(math.floor(tonumber(recipe.crafted) or 0), 0, quantity)
	return recipe, quantity
end

-- Clears craft progress and re-baselines the output count on the next refresh.
function Core.ResetCrafted(db, recipeID)
	local _, recipe = Core.FindRecipe(db, recipeID)
	if not recipe then
		return nil
	end
	recipe.crafted = 0
	recipe.lastOutputCount = nil
	return recipe
end

-- Flips collapsed when `collapsed` is nil or not a boolean.
function Core.ToggleCollapsed(db, recipeID, collapsed)
	local _, recipe = Core.FindRecipe(db, recipeID)
	if not recipe then
		return nil
	end
	if type(collapsed) == "boolean" then
		recipe.collapsed = collapsed
	else
		recipe.collapsed = not recipe.collapsed
	end
	return recipe, recipe.collapsed
end

--------------------------------------------------------------------------------
-- Schematic -> stored recipe
--------------------------------------------------------------------------------

local function CallItemName(opts, itemID)
	local getter = opts.getItemName
	if type(getter) ~= "function" or not itemID then
		return nil
	end
	local ok, name = pcall(getter, itemID)
	if ok then
		return SafeString(name)
	end
	return nil
end

local function CallItemIcon(opts, itemID)
	local getter = opts.getItemIcon
	if type(getter) ~= "function" or not itemID then
		return nil
	end
	local ok, icon = pcall(getter, itemID)
	if ok then
		return NormalizeIcon(icon)
	end
	return nil
end

local function ReagentMatches(lhs, rhs)
	if type(lhs) ~= "table" or type(rhs) ~= "table" then
		return false
	end
	if lhs.itemID and lhs.itemID ~= 0 and lhs.itemID == rhs.itemID then
		return true
	end
	if lhs.currencyID and lhs.currencyID ~= 0 and lhs.currencyID == rhs.currencyID then
		return true
	end
	return false
end

local function IsVariableQuantityReagent(slot, reagent)
	if type(slot.IsVariableQuantityReagent) == "function" then
		local ok, result = pcall(slot.IsVariableQuantityReagent, slot, reagent)
		if ok then
			return result == true
		end
	end
	if type(slot.variableQuantities) == "table" then
		for _, variableQuantity in ipairs(slot.variableQuantities) do
			if type(variableQuantity) == "table" and ReagentMatches(reagent, variableQuantity.reagent) then
				return true
			end
		end
	end
	return false
end

-- Uses the same helpers ProfessionsUtil attaches to real slots when they are
-- present, and falls back to the plain schematic fields otherwise.
local function GetSlotQuantity(slot, reagent)
	local quantity

	if IsVariableQuantityReagent(slot, reagent) then
		if type(slot.GetVariableQuantityRange) == "function" then
			local ok, _, maxQuantity = pcall(slot.GetVariableQuantityRange, slot, reagent)
			if ok and IsFiniteNumber(maxQuantity) then
				quantity = maxQuantity
			end
		end
		if not quantity and type(slot.variableQuantities) == "table" then
			for _, variableQuantity in ipairs(slot.variableQuantities) do
				local value = type(variableQuantity) == "table" and variableQuantity.quantity
				if IsFiniteNumber(value) and (not quantity or value > quantity) then
					quantity = value
				end
			end
		end
	end

	if not quantity and type(slot.GetQuantityRequired) == "function" then
		local ok, required = pcall(slot.GetQuantityRequired, slot, reagent)
		if ok and IsFiniteNumber(required) then
			quantity = required
		end
	end
	if not quantity and IsFiniteNumber(slot.quantityRequired) then
		quantity = slot.quantityRequired
	end
	if not quantity then
		quantity = 1
	end
	return Core.Clamp(math.floor(quantity), 1, Core.MAX_QUANTITY)
end

-- Converts a recipe + schematic into the plain table stored in saved data.
-- Returns nil plus a reason when the recipe cannot be tracked.
-- Reasons: "no_recipe", "no_schematic", "no_reagents".
function Core.BuildRecipeData(recipeInfo, schematic, opts)
	if type(recipeInfo) ~= "table" then
		return nil, "no_recipe"
	end
	local recipeID = NormalizePositiveInt(recipeInfo.recipeID)
	if not recipeID then
		return nil, "no_recipe"
	end
	if type(schematic) ~= "table" then
		return nil, "no_schematic"
	end
	if type(opts) ~= "table" then
		opts = {}
	end

	local name = SafeString(recipeInfo.name) or SafeString(schematic.name) or ("Recipe " .. recipeID)
	local outputItemID = NormalizePositiveInt(schematic.outputItemID)
	local icon = NormalizeIcon(schematic.icon) or NormalizeIcon(recipeInfo.icon)
	if not icon and outputItemID then
		icon = CallItemIcon(opts, outputItemID)
	end

	local basicType = opts.basicReagentType
	if not IsFiniteNumber(basicType) then
		basicType = Core.BASIC_REAGENT_TYPE
	end

	local reagents = {}
	if type(schematic.reagentSlotSchematics) == "table" then
		for _, slot in ipairs(schematic.reagentSlotSchematics) do
			if type(slot) == "table" and slot.hiddenInCraftingForm ~= true and slot.required == true and type(slot.reagents) == "table" then
				local itemIDs, seen = {}, {}
				local displayReagent
				for _, reagent in ipairs(slot.reagents) do
					if type(reagent) == "table" then
						local itemID = NormalizePositiveInt(reagent.itemID)
						if itemID then
							displayReagent = displayReagent or reagent
							if not seen[itemID] then
								seen[itemID] = true
								itemIDs[#itemIDs + 1] = itemID
							end
						end
					end
				end

				if displayReagent then
					local itemName = CallItemName(opts, itemIDs[1])
					local reagentName
					local isBasic = slot.reagentType == nil or slot.reagentType == basicType
					if isBasic then
						reagentName = itemName
					else
						local slotInfo = slot.slotInfo
						if type(slotInfo) == "table" then
							reagentName = SafeString(slotInfo.slotText)
						end
						reagentName = reagentName or itemName
					end

					reagents[#reagents + 1] = {
						name = reagentName or Core.UNKNOWN_ITEM_NAME,
						icon = CallItemIcon(opts, itemIDs[1]),
						quantity = GetSlotQuantity(slot, displayReagent),
						itemIDs = itemIDs,
					}
				end
			end
		end
	end

	if #reagents == 0 then
		return nil, "no_reagents"
	end

	return {
		recipeID = recipeID,
		name = name,
		icon = icon,
		outputItemID = outputItemID,
		reagents = reagents,
	}
end

--------------------------------------------------------------------------------
-- Live totals
--------------------------------------------------------------------------------

-- Sums the bag-only count and the bag+bank count across every item that
-- satisfies the reagent (quality tiers or alternatives). A failing or nonsense
-- count contributes zero; a getter returning a single number uses it for both.
function Core.CountOwned(itemIDs, getItemCount)
	local bagTotal = 0
	local ownedTotal = 0
	if type(itemIDs) ~= "table" or type(getItemCount) ~= "function" then
		return 0, 0
	end
	for _, itemID in ipairs(itemIDs) do
		if type(itemID) == "number" and itemID > 0 then
			local ok, bag, owned = pcall(getItemCount, itemID)
			bag = ok and tonumber(bag) or 0
			owned = ok and tonumber(owned) or bag
			if IsFiniteNumber(bag) and bag > 0 then
				bagTotal = bagTotal + math.floor(bag)
			end
			if IsFiniteNumber(owned) and owned > 0 then
				ownedTotal = ownedTotal + math.floor(owned)
			end
		end
	end
	return bagTotal, ownedTotal
end

function Core.GetSummaryText(view)
	if type(view) ~= "table" or not view.recipeCount or view.recipeCount < 1 then
		return "No recipes tracked"
	end
	local countText = view.recipeCount == 1 and "1 recipe" or (view.recipeCount .. " recipes")
	if view.doneCount == view.recipeCount then
		return countText .. " " .. DOT .. " all done"
	end
	local materialsText
	if view.totalReagents and view.totalReagents > 0 and (view.readyReagents or 0) >= view.totalReagents then
		materialsText = "all materials ready"
	else
		materialsText = tostring(view.readyReagents or 0) .. "/" .. tostring(view.totalReagents or 0) .. " materials ready"
	end
	if (view.doneCount or 0) > 0 then
		return countText .. " " .. DOT .. " " .. view.doneCount .. " done, " .. materialsText
	end
	return countText .. " " .. DOT .. " " .. materialsText
end

-- Counts the crafted output in bags + bank, the same inventory check used for
-- reagents. A positive increase over the saved baseline is added to crafted;
-- selling or consuming output lowers the baseline without erasing progress.
-- Deltas are attributed to incomplete recipes in list order so two recipes
-- that share an output item do not both claim the same craft.
local function ReconcileCrafted(recipes, getOutputCount)
	if type(getOutputCount) ~= "function" then
		return
	end
	local seenItem, currentCount, deltaByItem = {}, {}, {}
	for _, recipe in ipairs(recipes) do
		local itemID = recipe.outputItemID
		if itemID then
			if not seenItem[itemID] then
				seenItem[itemID] = true
				local ok, count = pcall(getOutputCount, itemID)
				count = ok and tonumber(count) or nil
				if count and IsFiniteNumber(count) and count >= 0 then
					count = math.floor(count)
					currentCount[itemID] = count
					local previous = recipe.lastOutputCount
					recipe.lastOutputCount = count
					if previous ~= nil and count > previous then
						deltaByItem[itemID] = count - previous
					end
				end
			elseif currentCount[itemID] ~= nil then
				recipe.lastOutputCount = currentCount[itemID]
			end
		end
	end
	for _, recipe in ipairs(recipes) do
		local itemID = recipe.outputItemID
		local delta = itemID and deltaByItem[itemID] or nil
		if delta and delta > 0 then
			local quantity = Core.NormalizeQuantity(recipe.quantity)
			local crafted = Core.Clamp(math.floor(tonumber(recipe.crafted) or 0), 0, quantity)
			local add = math.min(quantity - crafted, delta)
			if add > 0 then
				recipe.crafted = crafted + add
				deltaByItem[itemID] = delta - add
			end
		end
	end
end

-- Builds the display model: materials needed = perCraft * (quantity - crafted),
-- owned = live inventory count, left = still missing, ready = owned >= needed.
function Core.Summarize(db, getItemCount, getOutputCount)
	local view = {
		recipes = {},
		recipeCount = 0,
		readyReagents = 0,
		totalReagents = 0,
		doneCount = 0,
		allReady = false,
		allDone = false,
	}

	local recipes = type(db) == "table" and type(db.recipes) == "table" and db.recipes or nil
	if recipes then
		ReconcileCrafted(recipes, getOutputCount)
		for _, recipe in ipairs(recipes) do
			local quantity = Core.NormalizeQuantity(recipe.quantity)
			local crafted = Core.Clamp(math.floor(tonumber(recipe.crafted) or 0), 0, quantity)
			local remaining = quantity - crafted
			local done = remaining == 0
			local recipeView = {
				recipeID = recipe.recipeID,
				name = recipe.name,
				icon = recipe.icon,
				outputItemID = recipe.outputItemID,
				quantity = quantity,
				crafted = crafted,
				remaining = remaining,
				done = done,
				collapsed = recipe.collapsed == true,
				reagents = {},
				readyCount = 0,
				totalCount = 0,
				allReady = false,
			}

			if type(recipe.reagents) == "table" then
				for _, reagent in ipairs(recipe.reagents) do
					local perCraft = Core.NormalizeQuantity(reagent.quantity)
					local needed = perCraft * remaining
					local bag, owned = Core.CountOwned(reagent.itemIDs, getItemCount)
					local bank = owned - bag
					if bank < 0 then
						bank = 0
					end
					local left = needed - owned
					if left < 0 then
						left = 0
					end
					local ready = owned >= needed

					recipeView.reagents[#recipeView.reagents + 1] = {
						name = reagent.name,
						icon = reagent.icon,
						itemIDs = reagent.itemIDs,
						displayItemID = type(reagent.itemIDs) == "table" and reagent.itemIDs[1] or nil,
						quantityPerCraft = perCraft,
						needed = needed,
						bag = bag,
						bank = bank,
						owned = owned,
						left = left,
						ready = ready,
					}
					recipeView.totalCount = recipeView.totalCount + 1
					if ready then
						recipeView.readyCount = recipeView.readyCount + 1
					end
				end
			end

			recipeView.allReady = recipeView.totalCount > 0 and recipeView.readyCount == recipeView.totalCount
			view.recipes[#view.recipes + 1] = recipeView
			view.recipeCount = view.recipeCount + 1
			view.readyReagents = view.readyReagents + recipeView.readyCount
			view.totalReagents = view.totalReagents + recipeView.totalCount
			if done then
				view.doneCount = view.doneCount + 1
			end
		end
	end

	view.allReady = view.totalReagents > 0 and view.readyReagents == view.totalReagents
	view.allDone = view.recipeCount > 0 and view.doneCount == view.recipeCount
	view.summaryText = Core.GetSummaryText(view)
	return view
end
