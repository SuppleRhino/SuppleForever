-- Integration tests for the combined SuppleForever addon: both namespaces,
-- slash aliases, and the "Track plan" -> SuppleForever tracker bridge.

local T, root = ...
local Fake = dofile(root .. "/tests/fake_wow.lua")

local FILES = {
	"Stonks_Engine.lua", "Crafter_Core.lua", "Crafter_UI.lua",
	"Stonks_Core.lua", "Stonks_Recipes.lua", "Stonks_Scanner.lua",
	"Stonks_UI.lua", "Talents_Core.lua", "Talents_UI.lua",
	"QuestSparkles_Core.lua", "QuestSparkles_UI.lua",
	"BagMarkers_Core.lua", "BagMarkers_UI.lua", "BagPositioning.lua",
	"QuickActions.lua", "Options.lua", "Bridge.lua",
}

local function Setup(opts)
	opts = opts or {}
	local world = Fake.New(opts)
	_G.SuppleStonksDB = opts.stonksDB or {}
	_G.SuppleCrafterDB = opts.crafterDB or nil
	local namespaceRoot = {}
	for _, file in ipairs(FILES) do
		local chunk = assert(loadfile(root .. "/" .. file), "missing " .. file)
		chunk("SuppleForever", namespaceRoot)
	end
	Fake.FireEvent(world, "ADDON_LOADED", "SuppleForever")
	Fake.FireEvent(world, "PLAYER_LOGIN")
	Fake.FireEvent(world, "PLAYER_ENTERING_WORLD")
	return world, namespaceRoot
end

local function BasicSlot(itemID, quantity)
	return {
		reagentType = 1,
		required = true,
		quantityRequired = quantity or 1,
		reagents = { { itemID = itemID } },
	}
end

local function MakeSchematics()
	return {
		[100] = {
			name = "Runed Copper Rod",
			icon = 135139,
			outputItemID = 6218,
			reagentSlotSchematics = { BasicSlot(2840, 1) },
		},
		[9999] = {
			name = "Many Reagents",
			icon = 135139,
			outputItemID = 71000,
			reagentSlotSchematics = { BasicSlot(70001, 2) },
		},
	}
end

T.suite("SuppleForever integration")

T.test("all modules load together with isolated namespaces and slash aliases", function()
	local world, ns = Setup({ schematics = MakeSchematics() })
	T.equal(ns.Crafter.Core.MIN_QUANTITY, 1)
	T.equal(ns.Stonks.Engine.GOLD, 10000)
	T.isTrue(ns.Stonks.ready)
	T.isTrue(ns.Bridge == ns.Stonks.Bridge)
	T.equal(_G.SLASH_SUPPLEFOREVER1, "/sf")
	T.equal(_G.SLASH_SUPPLECRAFTER1, "/sc")
	T.equal(_G.SLASH_SUPPLESTONKS1, "/ss")
	T.isTrue(_G.SuppleForeverFrame ~= nil, "combined main window exists")
	T.isTrue(_G.SuppleCrafterFrame ~= nil, "tracker window exists")
	local errors = {}
	for _, message in ipairs(world.prints) do
		if message:find("Error in", 1, true) then errors[#errors + 1] = message end
	end
	T.deepEqual(errors, {}, "no load errors: " .. table.concat(world.prints, " | "))
end)

T.test("/sf opens the main window and /sf scan, /sf list and /ss list work", function()
	local world, ns = Setup({ schematics = MakeSchematics() })
	local main = _G.SuppleForeverFrame
	local tracker = _G.SuppleCrafterFrame
	T.isFalse(main:IsShown())
	_G.SlashCmdList["SUPPLEFOREVER"]("")
	T.isTrue(main:IsShown(), "/sf toggles the main window on")
	_G.SlashCmdList["SUPPLEFOREVER"]("")
	T.isFalse(main:IsShown(), "/sf toggles the main window off")

	local scans = 0
	local originalStart = ns.Stonks.Scanner.Start
	ns.Stonks.Scanner.Start = function()
		scans = scans + 1
	end
	_G.SlashCmdList["SUPPLEFOREVER"]("scan")
	T.isTrue(main:IsShown(), "/sf scan opens the main window")
	T.equal(scans, 1, "/sf scan starts an auction scan")
	ns.Stonks.Scanner.Start = originalStart

	_G.SlashCmdList["SUPPLEFOREVER"]("list")
	T.isTrue(tracker:IsShown(), "/sf list opens the SuppleForever tracker")
	tracker:Hide()
	_G.SlashCmdList["SUPPLESTONKS"]("list")
	T.isTrue(tracker:IsShown(), "/ss list also opens the SuppleForever tracker")
end)

T.test("Bridge.TrackPlan adds the recipe at the plan's target crafts", function()
	local world, ns = Setup({
		schematics = MakeSchematics(),
		itemNames = { [2840] = "Copper Bar", [6218] = "Runed Copper Rod" },
		itemIcons = { [2840] = 133214, [6218] = 133160 },
	})
	local record = {
		recipeID = 100,
		recipeName = "Runed Copper Rod",
		icon = 135139,
		outputItemID = 6218,
		targetCrafts = 4,
		crafts = 4,
	}
	local entry = ns.Bridge.TrackPlan(record)
	T.isTrue(entry ~= nil, "bridge returned the tracked entry")
	T.equal(entry.recipeID, 100)
	T.equal(entry.quantity, 4, "target crafts became the craft quantity")
	T.equal(entry.crafted, 0)
	T.equal(#ns.Crafter.UI.GetDB().recipes, 1)
	T.isTrue(_G.SuppleCrafterFrame:IsShown(), "tracker opened")

	local block = ns.Crafter.UI.GetRecipeBlocks()[1]
	T.equal(block.name:GetText(), "Runed Copper Rod")
	T.equal(block.qtyBox:GetText(), "4")
	T.equal(block.mats[1].bag:GetText(), "0")
	T.equal(block.mats[1].need:GetText(), "4")

	-- A new target for the same recipe replaces the quantity without duplicating.
	record.targetCrafts = 6
	ns.Bridge.TrackPlan(record)
	T.equal(#ns.Crafter.UI.GetDB().recipes, 1)
	T.equal(ns.Crafter.UI.GetDB().recipes[1].quantity, 6)
	T.equal(block.qtyBox:GetText(), "6")
	T.equal(block.mats[1].need:GetText(), "6")
end)

T.test("the Track plan button in the main window feeds the bridge end to end", function()
	local charKey = "Banshee-Forever"
	local stonksDB = {
		version = 1,
		prices = { [70001] = { price = 10, qty = 100 }, [71000] = { price = 100000, qty = 10 } },
		priceScannedAt = 1000,
		characters = {
			[charKey] = {
				recipes = {
					Tailoring = {
						capturedAt = 1000,
						recipes = {
							{
								id = 9999,
								name = "Many Reagents",
								outputItemID = 71000,
								yieldCount = 1,
								reagents = { { itemID = 70001, qty = 2 } },
								quality = 1,
							},
						},
					},
				},
			},
		},
		plans = {},
		ui = { useOwned = false, onlyProfitable = true, budget = 100000, useAllGold = false },
	}
	local world, ns = Setup({ schematics = MakeSchematics(), stonksDB = stonksDB })
	ns.Stonks.UI.Show()
	ns.Stonks.UI.Select(9999)

	-- Locate the Track plan button among the main window's descendants.
	local trackButton
	local function walk(widget)
		if widget:GetText() == "Track plan" then
			trackButton = widget
			return
		end
		for _, child in ipairs(widget._children or {}) do
			walk(child)
		end
	end
	walk(_G.SuppleForeverFrame)
	T.isTrue(trackButton ~= nil, "Track plan button is present")
	trackButton:Click()

	local record = _G.SuppleStonksDB.plans[charKey]
	T.isTrue(type(record) == "table", "plan saved")
	T.equal(record.recipeID, 9999)
	T.isTrue(record.targetCrafts > 0, "plan has a positive target crafts count")

	local tracked = ns.Crafter.UI.GetDB().recipes[1]
	T.isTrue(tracked ~= nil, "recipe added to the SuppleForever tracker")
	T.equal(tracked.recipeID, 9999)
	T.equal(tracked.quantity, record.targetCrafts, "tracker quantity matches the plan")
	T.isTrue(_G.SuppleCrafterFrame:IsShown(), "tracker opened by Track plan")
	local block = ns.Crafter.UI.GetRecipeBlocks()[1]
	T.equal(block.qtyBox:GetText(), tostring(record.targetCrafts))
	T.equal(block.mats[1].need:GetText(), tostring(record.targetCrafts * 2))
end)

T.test("Track plan falls back to saved plan reagent lines when no schematic is loaded", function()
	local world, ns = Setup({ schematics = {} })
	local record = {
		recipeID = 9999,
		recipeName = "Many Reagents",
		icon = 135139,
		outputItemID = 71000,
		targetCrafts = 3,
		crafts = 3,
		lines = { { itemID = 70001, name = "Bolt of Linen Cloth", qty = 2, price = 10 } },
	}
	local entry = ns.Bridge.TrackPlan(record)
	T.isTrue(entry ~= nil, "plan lines supply the reagents when trade-skill data is absent")
	T.equal(entry.quantity, 3)
	local block = ns.Crafter.UI.GetRecipeBlocks()[1]
	T.equal(block.name:GetText(), "Many Reagents")
	T.equal(block.mats[1].name:GetText(), "Bolt of Linen Cloth")
	T.equal(block.mats[1].need:GetText(), "6")

	-- With neither a schematic nor plan lines, add fails cleanly and reports why.
	local failed
	Fake.WithPrintCapture(world, function()
		failed = ns.Bridge.TrackPlan({
			recipeID = 8888, recipeName = "No Data", targetCrafts = 2,
		})
	end)
	T.isNil(failed, "no silent success when there is no reagent data")
	T.equal(#ns.Crafter.UI.GetDB().recipes, 1, "no broken entry added")
	local containsWarning = false
	for _, message in ipairs(world.prints) do
		if message:find("Could not read this recipe's reagents.", 1, true) then
			containsWarning = true
		end
	end
	T.isTrue(containsWarning, "failure is reported in chat")
end)

T.test("a plan above 999 crafts warns and clamps the tracker target", function()
	local world, ns = Setup({ schematics = MakeSchematics() })
	local entry
	Fake.WithPrintCapture(world, function()
		entry = ns.Bridge.TrackPlan({
			recipeID = 100,
			recipeName = "Runed Copper Rod",
			outputItemID = 6218,
			targetCrafts = 1500,
			crafts = 1500,
		})
	end)
	T.equal(entry.quantity, 999, "target clamped to the add-on limit")
	local warned = false
	for _, message in ipairs(world.prints) do
		if message:find("caps targets at 999", 1, true) then warned = true end
	end
	T.isTrue(warned, "clamping is announced instead of silent")
end)

T.test("old add-ons still enabled produce a collision warning", function()
	_G.IsAddOnLoaded = function(name)
		return name == "SuppleStonks"
	end
	local world = Setup({ schematics = MakeSchematics() })
	_G.IsAddOnLoaded = nil
	local warned = false
	for _, message in ipairs(world.prints) do
		if message:find("remove the old SuppleStonks", 1, true) then warned = true end
	end
	T.isTrue(warned, "coexistence with old add-ons is called out")
end)
