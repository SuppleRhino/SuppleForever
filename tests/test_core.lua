-- Unit and failure-path tests for Core.lua (pure Lua, Lua 5.1).

local T, root = ...

local function LoadCore()
	local namespaceRoot = {}
	local chunk, err = loadfile(root .. "/Crafter_Core.lua")
	assert(chunk, err)
	chunk("SuppleForever", namespaceRoot)
	assert(namespaceRoot.Crafter and namespaceRoot.Crafter.Core, "Crafter_Core.lua did not set Core")
	return namespaceRoot.Crafter.Core
end

local Core = LoadCore()

local function NewDB()
	return Core.NormalizeDB({})
end

local function BasicSlot(itemID, quantity, extra)
	local slot = {
		reagentType = 1,
		required = true,
		quantityRequired = quantity or 1,
		reagents = { { itemID = itemID } },
	}
	if extra then
		for key, value in pairs(extra) do
			slot[key] = value
		end
	end
	return slot
end

local function Names(map)
	return function(itemID)
		return map[itemID]
	end
end

local function Schematics(list)
	return { reagentSlotSchematics = list }
end

T.suite("Core.Clamp")

T.test("clamps into range", function()
	T.equal(Core.Clamp(5, 1, 10), 5)
	T.equal(Core.Clamp(-3, 1, 10), 1)
	T.equal(Core.Clamp(99, 1, 10), 10)
end)

T.test("non-numeric value returns the low bound", function()
	T.equal(Core.Clamp(nil, 2, 10), 2)
	T.equal(Core.Clamp("oops", 2, 10), 2)
	T.equal(Core.Clamp(0 / 0, 2, 10), 2)
end)

T.suite("Core.NormalizeQuantity")

T.test("defaults to 1 when missing or unusable", function()
	T.equal(Core.NormalizeQuantity(nil), 1)
	T.equal(Core.NormalizeQuantity("abc"), 1)
	T.equal(Core.NormalizeQuantity({}), 1)
	T.equal(Core.NormalizeQuantity(0 / 0), 1)
	T.equal(Core.NormalizeQuantity(math.huge), 1)
end)

T.test("accepts numeric strings and floors fractions", function()
	T.equal(Core.NormalizeQuantity("7"), 7)
	T.equal(Core.NormalizeQuantity(12.9), 12)
	T.equal(Core.NormalizeQuantity(" 42 "), 42)
end)

T.test("clamps to 1..999", function()
	T.equal(Core.NormalizeQuantity(0), 1)
	T.equal(Core.NormalizeQuantity(-5), 1)
	T.equal(Core.NormalizeQuantity(1), 1)
	T.equal(Core.NormalizeQuantity(999), 999)
	T.equal(Core.NormalizeQuantity(1000), 999)
	T.equal(Core.NormalizeQuantity(1e12), 999)
end)

T.test("uses the provided default for unusable input", function()
	T.equal(Core.NormalizeQuantity(nil, 5), 5)
	T.equal(Core.NormalizeQuantity("x", 5000), 999)
end)

T.suite("Core.NormalizeWindow")

T.test("builds defaults from nothing", function()
	local win = Core.NormalizeWindow(nil)
	T.deepEqual(win, Core.NewWindow())
	T.equal(win.width, 332)
	T.equal(win.height, 384)
	T.equal(win.shown, true)
	T.equal(win.locked, false)
end)

T.test("repairs garbage fields in place", function()
	local win = {
		point = "NOWHERE",
		relativePoint = 42,
		x = "left",
		y = 0 / 0,
		width = 10,
		height = 99999,
		locked = "yes",
		shown = "no",
	}
	local same = Core.NormalizeWindow(win)
	T.isTrue(same == win, "window table should be repaired in place")
	T.equal(win.point, "CENTER")
	T.equal(win.relativePoint, "CENTER")
	T.equal(win.x, 0)
	T.equal(win.y, 0)
	T.equal(win.width, Core.MIN_WIDTH)
	T.equal(win.height, Core.MAX_HEIGHT)
	T.equal(win.locked, false)
	T.equal(win.shown, true)
end)

T.test("keeps valid values", function()
	local win = Core.NormalizeWindow({
		point = "TOPRIGHT",
		relativePoint = "TOPRIGHT",
		x = -40,
		y = -80,
		width = 420,
		height = 300,
		locked = true,
		shown = false,
	})
	T.equal(win.point, "TOPRIGHT")
	T.equal(win.relativePoint, "TOPRIGHT")
	T.equal(win.x, -40)
	T.equal(win.y, -80)
	T.equal(win.width, 420)
	T.equal(win.height, 300)
	T.equal(win.locked, true)
	T.equal(win.shown, false)
end)

T.test("missing relativePoint follows a valid point", function()
	local win = Core.NormalizeWindow({ point = "BOTTOMLEFT" })
	T.equal(win.point, "BOTTOMLEFT")
	T.equal(win.relativePoint, "BOTTOMLEFT")
end)

T.suite("Core.NormalizeDB")

T.test("returns a usable table for non-table input", function()
	local db = Core.NormalizeDB("broken")
	T.equal(type(db), "table")
	T.equal(db.version, Core.DB_VERSION)
	T.deepEqual(db.recipes, {})
	T.deepEqual(db.window, Core.NewWindow())
	T.equal(db.hintShown, false)
end)

T.test("repairs the table in place", function()
	local original = { version = 0, recipes = "nope", window = 7 }
	local db = Core.NormalizeDB(original)
	T.isTrue(db == original, "should keep the same table reference")
	T.equal(db.version, 1)
	T.deepEqual(db.recipes, {})
	T.deepEqual(db.window, Core.NewWindow())
end)

T.test("drops unusable recipes and keeps valid ones", function()
	local db = Core.NormalizeDB({
		recipes = {
			"not a recipe",
			{ name = "no id", reagents = { { name = "x", itemIDs = { 1 } } } },
			{ recipeID = 0, name = "zero id", reagents = { { name = "x", itemIDs = { 1 } } } },
			{ recipeID = -5, name = "negative id", reagents = { { name = "x", itemIDs = { 1 } } } },
			{ recipeID = 10, name = "no reagents", reagents = {} },
			{ recipeID = 11, name = "bad reagent ids", reagents = { { name = "x", itemIDs = { "a", -1, 0 } } } },
			{ recipeID = 12, name = "Good Recipe", quantity = 3, reagents = { { name = "Copper Bar", quantity = 2, itemIDs = { 2840 } } } },
		},
	})
	T.equal(#db.recipes, 1)
	T.equal(db.recipes[1].recipeID, 12)
	T.equal(db.recipes[1].name, "Good Recipe")
	T.equal(db.recipes[1].quantity, 3)
	T.equal(db.recipes[1].collapsed, false)
	T.equal(db.recipes[1].reagents[1].name, "Copper Bar")
	T.equal(db.recipes[1].reagents[1].quantity, 2)
	T.deepEqual(db.recipes[1].reagents[1].itemIDs, { 2840 })
end)

T.test("deduplicates recipes by recipeID, keeping the first", function()
	local reagent = { name = "Copper Bar", quantity = 1, itemIDs = { 2840 } }
	local db = Core.NormalizeDB({
		recipes = {
			{ recipeID = 7, name = "First", quantity = 2, reagents = { reagent } },
			{ recipeID = 7, name = "Second", quantity = 9, reagents = { reagent } },
		},
	})
	T.equal(#db.recipes, 1)
	T.equal(db.recipes[1].name, "First")
	T.equal(db.recipes[1].quantity, 2)
end)

T.test("fills safe names, clamps numbers and cleans reagent item IDs", function()
	local db = Core.NormalizeDB({
		recipes = {
			{
				recipeID = "55",
				name = 123,
				quantity = 5000,
				collapsed = "yes",
				icon = false,
				outputItemID = -4,
				reagents = {
					{ quantity = -2, itemIDs = { "100", 100, 0, -1, 101.9 } },
					{ name = "", itemIDs = {} },
					"junk",
				},
			},
		},
	})
	local recipe = db.recipes[1]
	T.equal(recipe.recipeID, 55)
	T.equal(recipe.name, Core.UNKNOWN_RECIPE_NAME)
	T.equal(recipe.quantity, 999)
	T.equal(recipe.collapsed, false)
	T.equal(recipe.icon, nil)
	T.equal(recipe.outputItemID, nil)
	T.equal(#recipe.reagents, 1)
	T.equal(recipe.reagents[1].name, Core.UNKNOWN_ITEM_NAME)
	T.equal(recipe.reagents[1].quantity, 1)
	T.deepEqual(recipe.reagents[1].itemIDs, { 100, 101 })
end)

T.test("is idempotent", function()
	local first = Core.NormalizeDB({
		recipes = {
			{ recipeID = 1, name = "A", quantity = 2, collapsed = true, reagents = { { name = "R", itemIDs = { 5 } } } },
		},
		window = { point = "TOPLEFT", relativePoint = "TOPLEFT", x = 10, y = -10, width = 400, height = 500, locked = true, shown = false },
		hintShown = true,
	})
	local snapshot = Core.NormalizeDB(first)
	local second = Core.NormalizeDB(snapshot)
	T.deepEqual(second, first)
	T.deepEqual(second.window, first.window)
	T.equal(second.hintShown, true)
end)

T.suite("Recipe list operations")

T.test("AddRecipe adds new recipes with quantity 1 and collapsed false", function()
	local db = NewDB()
	local added, isNew = Core.AddRecipe(db, {
		recipeID = 100,
		name = "Runed Copper Rod",
		icon = 12345,
		outputItemID = 6218,
		reagents = { { name = "Copper Bar", quantity = 1, itemIDs = { 2840 } } },
	})
	T.isTrue(added ~= nil, "entry should be returned")
	T.equal(isNew, true)
	T.equal(added.quantity, 1)
	T.equal(added.collapsed, false)
	T.equal(#db.recipes, 1)
	T.equal(db.recipes[1], added)
end)

T.test("AddRecipe increments an existing recipe and refreshes its data", function()
	local db = NewDB()
	Core.AddRecipe(db, {
		recipeID = 100,
		name = "Old Name",
		reagents = { { name = "Old Reagent", quantity = 1, itemIDs = { 1 } } },
	})
	local entry, isNew = Core.AddRecipe(db, {
		recipeID = 100,
		name = "New Name",
		icon = 77,
		outputItemID = 88,
		reagents = { { name = "New Reagent", quantity = 4, itemIDs = { 2, 3 } } },
	})
	T.equal(isNew, false)
	T.equal(#db.recipes, 1)
	T.equal(entry.quantity, 2)
	T.equal(entry.name, "New Name")
	T.equal(entry.icon, 77)
	T.equal(entry.outputItemID, 88)
	T.equal(entry.reagents[1].name, "New Reagent")
	T.equal(entry.reagents[1].quantity, 4)
end)

T.test("AddRecipe keeps collapse state of an existing recipe", function()
	local db = NewDB()
	Core.AddRecipe(db, { recipeID = 1, name = "A", reagents = { { name = "R", itemIDs = { 5 } } } })
	Core.ToggleCollapsed(db, 1, true)
	Core.AddRecipe(db, { recipeID = 1, name = "A", reagents = { { name = "R", itemIDs = { 5 } } } })
	T.equal(db.recipes[1].collapsed, true)
	T.equal(db.recipes[1].quantity, 2)
end)

T.test("AddRecipe caps the incremented quantity at 999", function()
	local db = NewDB()
	Core.AddRecipe(db, { recipeID = 1, name = "A", quantity = 998, reagents = { { name = "R", itemIDs = { 5 } } } })
	Core.SetQuantity(db, 1, 999)
	local entry = Core.AddRecipe(db, { recipeID = 1, name = "A", reagents = { { name = "R", itemIDs = { 5 } } } })
	T.equal(entry.quantity, 999)
end)

T.test("AddRecipe rejects unusable input", function()
	local db = NewDB()
	T.equal(Core.AddRecipe(db, nil), nil)
	T.equal(Core.AddRecipe(db, { name = "No ID", reagents = { { name = "R", itemIDs = { 1 } } } }), nil)
	T.equal(Core.AddRecipe(db, { recipeID = 5, reagents = {} }), nil)
	T.equal(Core.AddRecipe("not a db", { recipeID = 5, reagents = { { name = "R", itemIDs = { 1 } } } }), nil)
	T.equal(#db.recipes, 0)
end)

T.test("FindRecipe returns index and entry, or nil", function()
	local db = NewDB()
	Core.AddRecipe(db, { recipeID = 5, name = "A", reagents = { { name = "R", itemIDs = { 1 } } } })
	local index, entry = Core.FindRecipe(db, 5)
	T.equal(index, 1)
	T.equal(entry.recipeID, 5)
	T.isNil(Core.FindRecipe(db, 6))
	T.isNil(Core.FindRecipe(nil, 5))
end)

T.test("RemoveRecipe removes only the matching recipe", function()
	local db = NewDB()
	for _, id in ipairs({ 1, 2, 3 }) do
		Core.AddRecipe(db, { recipeID = id, name = "R" .. id, reagents = { { name = "R", itemIDs = { id } } } })
	end
	T.equal(Core.RemoveRecipe(db, 2), 1)
	T.equal(Core.RemoveRecipe(db, 2), 0)
	T.equal(Core.RemoveRecipe(db, 999), 0)
	T.equal(#db.recipes, 2)
	T.equal(db.recipes[1].recipeID, 1)
	T.equal(db.recipes[2].recipeID, 3)
	T.equal(Core.RemoveRecipe(nil, 1), 0)
end)

T.test("ClearRecipes empties the list and reports how many were removed", function()
	local db = NewDB()
	Core.AddRecipe(db, { recipeID = 1, name = "A", reagents = { { name = "R", itemIDs = { 1 } } } })
	Core.AddRecipe(db, { recipeID = 2, name = "B", reagents = { { name = "R", itemIDs = { 2 } } } })
	T.equal(Core.ClearRecipes(db), 2)
	T.equal(#db.recipes, 0)
	T.equal(Core.ClearRecipes(db), 0)
	T.equal(Core.ClearRecipes(nil), 0)
end)

T.test("SetQuantity clamps and ignores unknown recipes", function()
	local db = NewDB()
	T.isNil(Core.SetQuantity(db, 1, 5))
	Core.AddRecipe(db, { recipeID = 1, name = "A", reagents = { { name = "R", itemIDs = { 1 } } } })
	T.equal(Core.SetQuantity(db, 1, 7).quantity, 7)
	T.equal(Core.SetQuantity(db, 1, 0).quantity, 1)
	T.equal(Core.SetQuantity(db, 1, 5000).quantity, 999)
	T.equal(Core.SetQuantity(db, 1, "12").quantity, 12)
	T.equal(Core.SetQuantity(db, 1, "junk").quantity, 1)
	T.equal(db.recipes[1].quantity, 1)
end)

T.test("AdjustQuantity steps and clamps at both ends", function()
	local db = NewDB()
	T.isNil(Core.AdjustQuantity(db, 1, 1))
	Core.AddRecipe(db, { recipeID = 1, name = "A", reagents = { { name = "R", itemIDs = { 1 } } } })
	local entry, value = Core.AdjustQuantity(db, 1, 1)
	T.equal(value, 2)
	T.equal(entry.quantity, 2)
	Core.SetQuantity(db, 1, 1)
	T.equal(Core.AdjustQuantity(db, 1, -1).quantity, 1, "stays at 1")
	Core.SetQuantity(db, 1, 999)
	T.equal(Core.AdjustQuantity(db, 1, 1).quantity, 999, "stays at 999")
	T.equal(Core.AdjustQuantity(db, 1, "junk").quantity, 999, "junk delta is ignored")
	T.equal(Core.AdjustQuantity(db, 1, -0.4).quantity, 998)
	T.equal(Core.AdjustQuantity(db, 1, 0.4).quantity, 999)
end)

T.test("ToggleCollapsed flips or sets the flag", function()
	local db = NewDB()
	T.isNil(Core.ToggleCollapsed(db, 1))
	Core.AddRecipe(db, { recipeID = 1, name = "A", reagents = { { name = "R", itemIDs = { 1 } } } })
	local entry, collapsed = Core.ToggleCollapsed(db, 1)
	T.equal(collapsed, true)
	T.equal(entry.collapsed, true)
	collapsed = select(2, Core.ToggleCollapsed(db, 1))
	T.equal(collapsed, false)
	collapsed = select(2, Core.ToggleCollapsed(db, 1, true))
	T.equal(collapsed, true)
	collapsed = select(2, Core.ToggleCollapsed(db, 1, "not a boolean"))
	T.equal(collapsed, false, "non-boolean argument flips the flag")
end)

T.suite("Core.BuildRecipeData")

T.test("rejects missing recipe info or recipeID", function()
	local data, reason = Core.BuildRecipeData(nil, Schematics({}))
	T.isNil(data)
	T.equal(reason, "no_recipe")
	data, reason = Core.BuildRecipeData({ name = "No ID" }, Schematics({}))
	T.isNil(data)
	T.equal(reason, "no_recipe")
end)

T.test("rejects missing schematic", function()
	local data, reason = Core.BuildRecipeData({ recipeID = 1, name = "A" }, nil)
	T.isNil(data)
	T.equal(reason, "no_schematic")
end)

T.test("rejects schematics with no trackable reagents", function()
	local recipeInfo = { recipeID = 1, name = "A" }
	local data, reason = Core.BuildRecipeData(recipeInfo, { reagentSlotSchematics = {} })
	T.isNil(data)
	T.equal(reason, "no_reagents")
	data, reason = Core.BuildRecipeData(recipeInfo, { reagentSlotSchematics = { BasicSlot(100, 1, { required = false }) } })
	T.isNil(data)
	T.equal(reason, "no_reagents")
	data, reason = Core.BuildRecipeData(recipeInfo, { reagentSlotSchematics = { BasicSlot(100, 1, { hiddenInCraftingForm = true }) } })
	T.isNil(data)
	T.equal(reason, "no_reagents")
	data, reason = Core.BuildRecipeData(recipeInfo, { reagentSlotSchematics = { { required = true, reagents = { { currencyID = 3000 } } } } })
	T.isNil(data)
	T.equal(reason, "no_reagents")
	data, reason = Core.BuildRecipeData(recipeInfo, { reagentSlotSchematics = { { required = true, reagents = "none" } } })
	T.isNil(data)
	T.equal(reason, "no_reagents")
end)

T.test("keeps only required, visible, item-bearing slots and reads names and icons", function()
	local schematic = {
		name = "Lesser Magic Wand",
		icon = 135139,
		outputItemID = 11287,
		reagentSlotSchematics = {
			BasicSlot(11291, 1, { reagentType = 1 }),
			BasicSlot(11288, 1, { required = false }),
			BasicSlot(11289, 1, { hiddenInCraftingForm = true }),
			{ reagentType = 0, required = true, quantityRequired = 1, slotInfo = { slotText = "Modifying" }, reagents = { { itemID = 6218 } } },
			{ reagentType = 2, required = true, quantityRequired = 1, slotInfo = { slotText = "Finishing" }, reagents = { { currencyID = 99 } } },
		},
	}
	local names = { [11291] = "Star Wood", [6218] = "Runed Copper Rod" }
	local icons = { [11291] = 132123, [6218] = 133214 }
	local data, reason = Core.BuildRecipeData({ recipeID = 42, name = "Lesser Magic Wand" }, schematic, {
		getItemName = Names(names),
		getItemIcon = Names(icons),
	})
	T.isTrue(data ~= nil, tostring(reason))
	T.equal(data.recipeID, 42)
	T.equal(data.name, "Lesser Magic Wand")
	T.equal(data.icon, 135139)
	T.equal(data.outputItemID, 11287)
	T.equal(#data.reagents, 2)

	T.equal(data.reagents[1].name, "Star Wood")
	T.equal(data.reagents[1].icon, 132123)
	T.equal(data.reagents[1].quantity, 1)
	T.deepEqual(data.reagents[1].itemIDs, { 11291 })

	T.equal(data.reagents[2].name, "Modifying")
	T.equal(data.reagents[2].icon, 133214)
	T.deepEqual(data.reagents[2].itemIDs, { 6218 })
end)

T.test("one line per slot; quality tiers and alternatives share it", function()
	local schematic = Schematics({
		{
			reagentType = 1,
			required = true,
			quantityRequired = 3,
			reagents = { { itemID = 100 }, { itemID = 101 }, { itemID = 102 } },
		},
		{
			reagentType = 0,
			required = true,
			quantityRequired = 1,
			slotInfo = { slotText = "Optional Reagent" },
			reagents = { { itemID = 200 }, { itemID = 201 } },
		},
	})
	local data = Core.BuildRecipeData({ recipeID = 5, name = "Tiered" }, schematic, {
		getItemName = Names({ [100] = "Tier One", [200] = "Choice A" }),
	})
	T.equal(#data.reagents, 2)
	T.deepEqual(data.reagents[1].itemIDs, { 100, 101, 102 })
	T.equal(data.reagents[1].name, "Tier One")
	T.equal(data.reagents[1].quantity, 3)
	T.deepEqual(data.reagents[2].itemIDs, { 200, 201 })
	T.equal(data.reagents[2].name, "Optional Reagent")
end)

T.test("modifying slot without slotText falls back to the item name", function()
	local schematic = Schematics({
		{
			reagentType = 0,
			required = true,
			quantityRequired = 2,
			reagents = { { itemID = 300 } },
		},
	})
	local data = Core.BuildRecipeData({ recipeID = 5, name = "Mod" }, schematic, {
		getItemName = Names({ [300] = "Copper Rod" }),
	})
	T.equal(data.reagents[1].name, "Copper Rod")
	T.equal(data.reagents[1].quantity, 2)
end)

T.test("uses ProfessionsUtil-style helper methods when present", function()
	local slot = {
		reagentType = 1,
		required = true,
		quantityRequired = 2,
		variableQuantities = { { reagent = { itemID = 100 }, quantity = 4 }, { reagent = { itemID = 999 }, quantity = 6 } },
		reagents = { { itemID = 100 } },
		GetQuantityRequired = function(self, reagent)
			for _, vq in ipairs(self.variableQuantities) do
				if vq.reagent.itemID == reagent.itemID then
					return vq.quantity
				end
			end
			return self.quantityRequired
		end,
		IsVariableQuantityReagent = function(self, reagent)
			for _, vq in ipairs(self.variableQuantities) do
				if vq.reagent.itemID == reagent.itemID then
					return true
				end
			end
			return false
		end,
		GetVariableQuantityRange = function(self)
			local min, max = math.huge, 0
			for _, vq in ipairs(self.variableQuantities) do
				min = math.min(min, vq.quantity)
				max = math.max(max, vq.quantity)
			end
			return min, max
		end,
	}
	local data = Core.BuildRecipeData({ recipeID = 5, name = "Variable" }, Schematics({ slot }), {
		getItemName = Names({ [100] = "Dust" }),
	})
	T.equal(data.reagents[1].quantity, 6, "variable quantity uses the range maximum")
end)

T.test("variable quantities work without helper methods", function()
	local schematic = Schematics({
		{
			reagentType = 1,
			required = true,
			quantityRequired = 1,
			variableQuantities = { { reagent = { itemID = 100 }, quantity = 2 }, { reagent = { itemID = 100 }, quantity = 5 } },
			reagents = { { itemID = 100 } },
		},
		BasicSlot(200, 3),
	})
	local data = Core.BuildRecipeData({ recipeID = 6, name = "Plain" }, schematic)
	T.equal(data.reagents[1].quantity, 5)
	T.equal(data.reagents[2].quantity, 3)
end)

T.test("plain quantityRequired works and bad helper output falls back", function()
	local schematic = Schematics({
		BasicSlot(100, 4),
		BasicSlot(200, 2, {
			GetQuantityRequired = function()
				return "garbage"
			end,
		}),
		BasicSlot(300, 0, {
			GetQuantityRequired = function()
				error("boom")
			end,
		}),
	})
	local data = Core.BuildRecipeData({ recipeID = 6, name = "Plain" }, schematic)
	T.equal(data.reagents[1].quantity, 4)
	T.equal(data.reagents[2].quantity, 2)
	T.equal(data.reagents[3].quantity, 1, "zero and failing helper results become 1")
end)

T.test("missing names and throwing lookups fall back safely", function()
	local schematic = Schematics({
		BasicSlot(100, 1),
		BasicSlot(200, 1),
	})
	local data, reason = Core.BuildRecipeData({ recipeID = 7 }, schematic, {
		getItemName = function(itemID)
			if itemID == 200 then
				error("item data not ready")
			end
			return nil
		end,
		getItemIcon = function()
			error("item data not ready")
		end,
	})
	T.isTrue(data ~= nil, tostring(reason))
	T.equal(data.name, "Recipe 7")
	T.equal(data.reagents[1].name, Core.UNKNOWN_ITEM_NAME)
	T.equal(data.reagents[2].name, Core.UNKNOWN_ITEM_NAME)
	T.equal(data.reagents[1].icon, nil)
	T.isNil(data.icon)
	T.isNil(data.outputItemID)
end)

T.test("recipe icon falls back to the output item icon and to schematic.name", function()
	local data = Core.BuildRecipeData({ recipeID = 8 }, {
		name = "Schematic Name",
		outputItemID = 555,
		reagentSlotSchematics = { BasicSlot(100, 1) },
	}, {
		getItemIcon = Names({ [555] = 999888 }),
	})
	T.equal(data.name, "Schematic Name")
	T.equal(data.icon, 999888)
	T.equal(data.outputItemID, 555)
end)

T.test("skips currency entries inside a slot and uses the item entries", function()
	local slot = {
		reagentType = 1,
		required = true,
		quantityRequired = 2,
		reagents = { { currencyID = 3000 }, { itemID = 700 }, { itemID = 701 } },
	}
	local data = Core.BuildRecipeData({ recipeID = 9, name = "Mixed" }, Schematics({ slot }), {
		getItemName = Names({ [700] = "Honor Token" }),
	})
	T.equal(#data.reagents, 1)
	T.deepEqual(data.reagents[1].itemIDs, { 700, 701 })
	T.equal(data.reagents[1].name, "Honor Token")
	T.equal(data.reagents[1].quantity, 2)
end)

T.test("a non-table reagent or slot entry is ignored", function()
	local schematic = Schematics({
		"junk",
		{ required = true, reagents = { "junk", { currencyID = 1 } } },
		BasicSlot(100, 1),
	})
	local data = Core.BuildRecipeData({ recipeID = 10, name = "Mixed" }, schematic)
	T.equal(#data.reagents, 1)
	T.deepEqual(data.reagents[1].itemIDs, { 100 })
end)

T.suite("Core.CountOwned and Core.Summarize")

T.test("CountOwned sums bag and bank counts across item IDs", function()
	local counts = { [1] = 3, [2] = 4, [3] = -5, [4] = "lots" }
	local function stock(id)
		return counts[id]
	end
	local bag, owned = Core.CountOwned({ 1, 2 }, stock)
	T.equal(bag, 7)
	T.equal(owned, 7, "a single return is used for both bag and bank")
	local bag2, owned2 = Core.CountOwned({ 1, 3, 4, 5 }, stock)
	T.equal(bag2, 3)
	T.equal(owned2, 3)
	local bag3, owned3 = Core.CountOwned({ 1, 1 }, function()
		return 2, 5
	end)
	T.equal(bag3, 4, "duplicates are summed as given")
	T.equal(owned3, 10)
	local bagErr, ownedErr = Core.CountOwned({ 1, 2 }, function()
		error("api down")
	end)
	T.equal(bagErr, 0)
	T.equal(ownedErr, 0)
	local bagNil, ownedNil = Core.CountOwned(nil, function()
		return 1
	end)
	T.equal(bagNil, 0)
	T.equal(ownedNil, 0)
	local bagNoFn, ownedNoFn = Core.CountOwned({ 1 }, nil)
	T.equal(bagNoFn, 0)
	T.equal(ownedNoFn, 0)
end)

T.test("Summarize splits bag and bank and never shows a negative bank", function()
	local db = NewDB()
	Core.AddRecipe(db, {
		recipeID = 1,
		name = "A",
		reagents = {
			{ name = "R", quantity = 1, itemIDs = { 5 } },
			{ name = "T", quantity = 1, itemIDs = { 6, 7 } },
		},
	})
	local bank = { [5] = 2, [6] = 1 }
	local view = Core.Summarize(db, function(id)
		return 1, 1 + (bank[id] or 0)
	end)
	local r = view.recipes[1].reagents[1]
	T.equal(r.bag, 1)
	T.equal(r.bank, 2)
	T.equal(r.owned, 3)
	local t = view.recipes[1].reagents[2]
	T.equal(t.bag, 2)
	T.equal(t.bank, 1, "bank is summed across quality tiers")
	T.equal(t.owned, 3)
	-- A nonsense owned total below the bag count cannot create a negative bank.
	local neg = Core.Summarize(db, function()
		return 5, 3
	end)
	T.equal(neg.recipes[1].reagents[1].bank, 0)
	T.equal(neg.recipes[1].reagents[1].bag, 5)
end)

T.test("empty tracker summary", function()
	local view = Core.Summarize(NewDB(), function() return 0 end)
	T.equal(view.recipeCount, 0)
	T.equal(view.summaryText, "No recipes tracked")
	T.equal(view.allReady, false)
	local broken = Core.Summarize(nil, nil)
	T.equal(broken.summaryText, "No recipes tracked")
end)

T.test("needed, owned, left and summary text across recipes", function()
	local db = NewDB()
	Core.AddRecipe(db, {
		recipeID = 1,
		name = "Lesser Magic Wand",
		reagents = {
			{ name = "Simple Wood", quantity = 1, itemIDs = { 10 } },
			{ name = "Lesser Magic Essence", quantity = 1, itemIDs = { 20, 21 } },
		},
	})
	Core.SetQuantity(db, 1, 3)
	Core.AddRecipe(db, {
		recipeID = 2,
		name = "Runed Copper Rod",
		reagents = {
			{ name = "Copper Rod", quantity = 1, itemIDs = { 30 } },
			{ name = "Strange Dust", quantity = 1, itemIDs = { 40 } },
		},
	})
	local counts = { [10] = 2, [20] = 2, [21] = 2, [30] = 1, [40] = 0 }
	local view = Core.Summarize(db, function(id) return counts[id] end)

	T.equal(view.recipeCount, 2)
	T.equal(view.readyReagents, 2)
	T.equal(view.totalReagents, 4)
	T.equal(view.allReady, false)
	T.equal(view.summaryText, "2 recipes " .. "\194\183" .. " 2/4 materials ready")

	local first = view.recipes[1]
	T.equal(first.quantity, 3)
	T.equal(first.allReady, false)
	T.equal(first.readyCount, 1)
	T.equal(first.totalCount, 2)
	local wood = first.reagents[1]
	T.equal(wood.needed, 3)
	T.equal(wood.bag, 2)
	T.equal(wood.bank, 0)
	T.equal(wood.owned, 2)
	T.equal(wood.left, 1)
	T.equal(wood.ready, false)
	T.equal(wood.displayItemID, 10)
	T.equal(wood.quantityPerCraft, 1)
	local essence = first.reagents[2]
	T.equal(essence.needed, 3)
	T.equal(essence.owned, 4, "owned is summed across quality tiers")
	T.equal(essence.left, 0)
	T.equal(essence.ready, true)
end)

T.test("surplus materials never show a negative remainder", function()
	local db = NewDB()
	Core.AddRecipe(db, { recipeID = 1, name = "A", reagents = { { name = "R", quantity = 2, itemIDs = { 5 } } } })
	local view = Core.Summarize(db, function() return 1000 end)
	T.equal(view.recipes[1].reagents[1].needed, 2)
	T.equal(view.recipes[1].reagents[1].owned, 1000)
	T.equal(view.recipes[1].reagents[1].left, 0)
	T.equal(view.recipes[1].reagents[1].ready, true)
end)

T.test("all-ready summary is singular for one recipe and counts collapsed recipes", function()
	local db = NewDB()
	Core.AddRecipe(db, {
		recipeID = 1,
		name = "Runed Copper Rod",
		reagents = {
			{ name = "Copper Rod", quantity = 1, itemIDs = { 30 } },
			{ name = "Strange Dust", quantity = 1, itemIDs = { 40 } },
		},
	})
	Core.ToggleCollapsed(db, 1, true)
	local view = Core.Summarize(db, function() return 5 end)
	T.equal(view.recipes[1].collapsed, true)
	T.equal(view.allReady, true)
	T.equal(view.recipes[1].allReady, true)
	T.equal(view.summaryText, "1 recipe " .. "\194\183" .. " all materials ready")
end)

T.test("getItemCount errors count as zero owned", function()
	local db = NewDB()
	Core.AddRecipe(db, { recipeID = 1, name = "A", reagents = { { name = "R", quantity = 1, itemIDs = { 5 } } } })
	local view = Core.Summarize(db, function() error("inventory not ready") end)
	T.equal(view.recipes[1].reagents[1].bag, 0)
	T.equal(view.recipes[1].reagents[1].bank, 0)
	T.equal(view.recipes[1].reagents[1].owned, 0)
	T.equal(view.recipes[1].reagents[1].left, 1)
	T.equal(view.allReady, false)
	T.equal(view.summaryText, "1 recipe " .. "\194\183" .. " 0/1 materials ready")
end)

T.test("raw out-of-range quantity is normalized for totals", function()
	local db = {
		recipes = {
			{ recipeID = 1, name = "A", quantity = 5000, reagents = { { name = "R", quantity = 2, itemIDs = { 5 } } } },
		},
	}
	local view = Core.Summarize(db, function() return 0 end)
	T.equal(view.recipes[1].quantity, 999)
	T.equal(view.recipes[1].reagents[1].needed, 1998)
end)

T.test("craft progress counts output increases and computes materials for remaining crafts", function()
	local db = NewDB()
	Core.AddRecipe(db, {
		recipeID = 1,
		name = "Runed Copper Rod",
		outputItemID = 6218,
		quantity = 5,
		reagents = { { name = "Copper Bar", quantity = 2, itemIDs = { 2840 } } },
	})
	Core.SetQuantity(db, 1, 5)
	local output = 10
	local function getOutputCount()
		return output
	end
	local function getItemCount()
		return 20
	end

	-- Existing output in bags is the baseline, not progress.
	local view = Core.Summarize(db, getItemCount, getOutputCount)
	T.equal(db.recipes[1].crafted, 0)
	T.equal(db.recipes[1].lastOutputCount, 10)
	T.equal(view.recipes[1].remaining, 5)
	T.equal(view.recipes[1].done, false)
	T.equal(view.recipes[1].reagents[1].needed, 10)
	T.equal(view.summaryText, "1 recipe " .. "\194\183" .. " all materials ready")

	-- Two crafts made: output 10 -> 12, only 3 crafts (6 copper) left.
	output = 12
	view = Core.Summarize(db, getItemCount, getOutputCount)
	T.equal(db.recipes[1].crafted, 2)
	T.equal(view.recipes[1].remaining, 3)
	T.equal(view.recipes[1].reagents[1].needed, 6)

	-- Selling or using the crafted output does not erase progress.
	output = 0
	view = Core.Summarize(db, getItemCount, getOutputCount)
	T.equal(db.recipes[1].crafted, 2)
	T.equal(view.recipes[1].reagents[1].needed, 6)

	-- Three more crafts reach the target.
	output = 3
	view = Core.Summarize(db, getItemCount, getOutputCount)
	T.equal(db.recipes[1].crafted, 5)
	T.equal(view.recipes[1].remaining, 0)
	T.equal(view.recipes[1].done, true)
	T.equal(view.doneCount, 1)
	T.equal(view.allDone, true)
	T.equal(view.summaryText, "1 recipe " .. "\194\183" .. " all done")

	-- Reset clears progress and re-baselines against the current output.
	Core.ResetCrafted(db, 1)
	view = Core.Summarize(db, getItemCount, getOutputCount)
	T.equal(db.recipes[1].crafted, 0)
	T.equal(db.recipes[1].lastOutputCount, 3)
	T.equal(view.recipes[1].reagents[1].needed, 10)
end)

T.test("recipes sharing an output item split one crafted delta in order", function()
	local db = NewDB()
	Core.AddRecipe(db, {
		recipeID = 1,
		name = "A",
		outputItemID = 99,
		quantity = 2,
		reagents = { { name = "R", quantity = 1, itemIDs = { 1 } } },
	})
	Core.AddRecipe(db, {
		recipeID = 2,
		name = "B",
		outputItemID = 99,
		quantity = 3,
		reagents = { { name = "R", quantity = 1, itemIDs = { 1 } } },
	})
	Core.SetQuantity(db, 1, 2)
	Core.SetQuantity(db, 2, 3)
	local output = 5
	local function getOutputCount()
		return output
	end
	local function getItemCount()
		return 0
	end
	Core.Summarize(db, getItemCount, getOutputCount)
	output = 7
	local view = Core.Summarize(db, getItemCount, getOutputCount)
	T.equal(db.recipes[1].crafted, 2, "the first incomplete recipe absorbs the delta")
	T.equal(db.recipes[2].crafted, 0)
	T.equal(view.doneCount, 1)
	T.equal(view.summaryText, "2 recipes " .. "\194\183" .. " 1 done, 1/2 materials ready")
end)

T.test("changing the target clamps existing craft progress", function()
	local db = NewDB()
	Core.AddRecipe(db, {
		recipeID = 1,
		name = "A",
		outputItemID = 99,
		quantity = 5,
		reagents = { { name = "R", quantity = 1, itemIDs = { 1 } } },
	})
	db.recipes[1].crafted = 4
	Core.SetQuantity(db, 1, 2)
	T.equal(db.recipes[1].crafted, 2)
	T.equal(Core.Summarize(db, function() return 0 end).recipes[1].done, true)
end)

T.suite("End to end")

T.test("add, increment, adjust, summarize and clear", function()
	local db = NewDB()
	local schematic = {
		icon = 135139,
		outputItemID = 11287,
		reagentSlotSchematics = {
			BasicSlot(11291, 1),
			BasicSlot(11288, 1),
		},
	}
	local opts = {
		getItemName = Names({ [11291] = "Simple Wood", [11288] = "Lesser Magic Essence" }),
		getItemIcon = Names({ [11291] = 132912, [11288] = 132886 }),
	}
	local recipeInfo = { recipeID = 100, name = "Lesser Magic Wand" }

	local data = Core.BuildRecipeData(recipeInfo, schematic, opts)
	local entry, isNew = Core.AddRecipe(db, data)
	T.equal(isNew, true)
	T.equal(entry.quantity, 1)

	Core.AddRecipe(db, Core.BuildRecipeData(recipeInfo, schematic, opts))
	T.equal(db.recipes[1].quantity, 2)

	Core.AdjustQuantity(db, 100, -1)
	T.equal(db.recipes[1].quantity, 1)

	local stock = { [11291] = 1, [11288] = 0 }
	local view = Core.Summarize(db, function(id) return stock[id] or 0 end)
	T.equal(view.summaryText, "1 recipe " .. "\194\183" .. " 1/2 materials ready")
	T.equal(view.recipes[1].reagents[1].owned, 1)
	T.equal(view.recipes[1].reagents[1].left, 0)
	T.equal(view.recipes[1].reagents[2].left, 1)

	-- Survives a save/load round trip through normalization.
	local restored = Core.NormalizeDB(db)
	T.equal(#restored.recipes, 1)
	T.deepEqual(restored.recipes[1].reagents, db.recipes[1].reagents)
	T.equal(restored.recipes[1].quantity, 1)

	-- Still works after normalization.
	T.equal(Core.AddRecipe(restored, data).quantity, 2)
	T.equal(Core.ClearRecipes(restored), 1)
	T.equal(Core.Summarize(restored, function() return 0 end).summaryText, "No recipes tracked")
end)

T.test("GetSummaryText handles a single missing-material recipe", function()
	T.equal(Core.GetSummaryText({ recipeCount = 1, readyReagents = 0, totalReagents = 2 }), "1 recipe " .. "\194\183" .. " 0/2 materials ready")
	T.equal(Core.GetSummaryText(nil), "No recipes tracked")
end)
