-- Tests for Options.lua: AddOns settings groups, proxy checkboxes and
-- switching individual features off and back on.

local T, root = ...
local Fake = dofile(root .. "/tests/fake_wow.lua")

local FILES = {
	"Stonks_Engine.lua", "Crafter_Core.lua", "Crafter_UI.lua",
	"Stonks_Core.lua", "Stonks_Recipes.lua", "Stonks_Scanner.lua",
	"Stonks_UI.lua", "Talents_Core.lua", "Talents_UI.lua",
	"QuestSparkles_Core.lua", "QuestSparkles_UI.lua",
	"Options.lua", "Bridge.lua",
}

local function MakeSchematics()
	return {
		[100] = {
			name = "Runed Copper Rod", icon = 135139, outputItemID = 6218,
			reagentSlotSchematics = {
				{ reagentType = 1, required = true, quantityRequired = 1, reagents = { { itemID = 2840 } } },
			},
		},
	}
end

local function CountActive(UI)
	local count = 0
	for _ in pairs(UI.GetSparkles()) do
		count = count + 1
	end
	return count
end

local function Setup(opts)
	opts = opts or {}
	local world = Fake.New(opts)
	_G.SuppleStonksDB = opts.stonksDB or {}
	_G.SuppleCrafterDB = opts.crafterDB or nil
	_G.SuppleForeverSettings = opts.settings or nil
	Fake.InstallProfessions(world, opts.professions or {})
	Fake.InstallPlayerSpells(world)
	Fake.InstallTalents(world, opts.talentsFixture or {
		groups = { { groupID = 11, treeID = 501, orderIndex = 1, displayName = "Arms", icon = 1001 } },
		nodes = {
			[101] = { ID = 101, entryIDs = { 1001 }, groupIDs = { 11 }, maxRanks = 3,
				posX = 0, posY = 0, conditionIDs = {}, visibleEdges = {} },
		},
		entries = { [1001] = { definitionID = 1001 } },
		definitions = { [1001] = { spellID = 1001 } },
		spells = { [1001] = { name = "Strike", icon = 5001 } },
		activeRanks = {},
	})
	Fake.InstallQuestWorld(world, {
		questLog = {
			{ questID = 1, objectives = { { text = "Frostwolf Grunt: 0/5", finished = false } } },
		},
		unitInfo = {
			grunt = { name = "Frostwolf Grunt", guid = "Creature-1", hostile = true, related = true },
		},
	})
	local ns = {}
	for _, file in ipairs(FILES) do
		local chunk = assert(loadfile(root .. "/" .. file), "missing " .. file)
		chunk("SuppleForever", ns)
	end
	Fake.FireEvent(world, "ADDON_LOADED", "SuppleForever")
	Fake.FireEvent(world, "ADDON_LOADED", "Blizzard_PlayerSpells")
	Fake.FireEvent(world, "PLAYER_LOGIN")
	Fake.FireEvent(world, "PLAYER_ENTERING_WORLD")
	return world, ns
end

T.suite("Options: AddOns settings")

T.test("puts the three sections and checkboxes directly on the SuppleForever page", function()
	local world, ns = Setup()
	local ui = world.settingsUI
	T.equal(#ui.registered, 1, "one AddOns category registered")
	T.equal(ui.registered[1].name, "SuppleForever")
	T.equal(#ui.subcategories, 0, "no expandable subcategories")
	T.equal(#ui.layouts, 1)
	local headers = {}
	for _, initializer in ipairs(ui.layouts[1].initializers) do
		T.equal(initializer.template, "SettingsListSectionHeaderTemplate")
		headers[#headers + 1] = initializer.data.name
	end
	T.deepEqual(headers, {
		"Auction + Crafting tracker",
		"Highlights",
		"Talent Tree",
		"Bag markers",
		"Bag Positioning",
		"Quick Actions",
	})
	T.equal(#ui.checkboxes, 7)
	local labels = {}
	for _, entry in ipairs(ui.checkboxes) do
		T.isTrue(entry.category == ui.registered[1], "checkbox on the main category")
		labels[#labels + 1] = entry.setting.label
	end
	T.deepEqual(labels, {
		"Auction scanner", "Crafting tracker", "Quest enemy sparkles", "Talent planner",
		"Bag item markers", "Remember bag positions", "Quick action buttons",
	})
	T.isTrue(ns.Options.IsEnabled("auction"))
	T.isTrue(ns.Options.IsEnabled("tracker"))
	T.isTrue(ns.Options.IsEnabled("sparkles"))
	T.isTrue(ns.Options.IsEnabled("planner"))
	T.isTrue(ns.Options.IsEnabled("bagMarkers"))
	T.isTrue(ns.Options.IsEnabled("bagPositioning"))
	T.isTrue(ns.Options.IsEnabled("quickActions"))
end)

T.test("checkbox callbacks disable and re-enable their feature", function()
	local world, ns = Setup({ schematics = MakeSchematics() })
	local byLabel = {}
	for _, entry in ipairs(world.settingsUI.checkboxes) do
		byLabel[entry.setting.label] = entry.setting
	end

	-- Auction scanner off.
	byLabel["Auction scanner"].setValue(false)
	T.isFalse(ns.Options.IsEnabled("auction"))
	T.isFalse(_G.SuppleForeverSettings.auction)
	_G.SlashCmdList["SUPPLEFOREVER"]("")
	T.isFalse(_G.SuppleForeverFrame:IsShown(), "/sf does not open the auction window")
	byLabel["Auction scanner"].setValue(true)
	_G.SlashCmdList["SUPPLEFOREVER"]("")
	T.isTrue(_G.SuppleForeverFrame:IsShown(), "re-enabling restores /sf")

	-- Crafting tracker off.
	ns.Crafter.UI.AddFromPlan(100, 1, { recipeID = 100, name = "Runed Copper Rod", icon = 135139 })
	byLabel["Crafting tracker"].setValue(false)
	T.isFalse(_G.SuppleCrafterFrame:IsShown(), "tracker hidden when disabled")
	_G.SlashCmdList["SUPPLEFOREVER"]("list")
	T.isFalse(_G.SuppleCrafterFrame:IsShown(), "/sf list blocked when disabled")
	_G.SlashCmdList["SUPPLECRAFTER"]()
	T.isFalse(_G.SuppleCrafterFrame:IsShown(), "/sc blocked when disabled")
	byLabel["Crafting tracker"].setValue(true)
	_G.SlashCmdList["SUPPLEFOREVER"]("list")
	T.isTrue(_G.SuppleCrafterFrame:IsShown(), "re-enabling restores /sf list")

	-- Quest enemy sparkles off.
	Fake.AddNamePlate(world, "grunt")
	T.isTrue(ns.QuestSparkles.UI.IsEnabled())
	T.isTrue(ns.QuestSparkles.UI.GetSparkles().grunt ~= nil, "sparkle active before toggle")
	byLabel["Quest enemy sparkles"].setValue(false)
	T.isFalse(ns.QuestSparkles.UI.IsEnabled())
	T.equal(CountActive(ns.QuestSparkles.UI), 0, "active sparkles released")
	byLabel["Quest enemy sparkles"].setValue(true)
	T.isTrue(ns.QuestSparkles.UI.GetSparkles().grunt ~= nil, "sparkle restored on re-enable")

	-- Talent planner off.
	local button = world.playerSpells.talents.SupplePlanButton
	T.isTrue(button ~= nil)
	byLabel["Talent planner"].setValue(false)
	T.isFalse(button:IsShown(), "Plan button hidden")
	_G.SlashCmdList["SUPPLEFOREVER"]("plan")
	T.isFalse(ns.Talents.UI.IsOpen(), "/sf plan blocked")
	byLabel["Talent planner"].setValue(true)
	T.isTrue(button:IsShown(), "Plan button restored")
	_G.SlashCmdList["SUPPLEFOREVER"]("plan")
	T.isTrue(ns.Talents.UI.IsOpen(), "/sf plan restored")
end)

T.test("saved settings survive reload and register once", function()
	local world, ns = Setup({ settings = { auction = false, sparkles = false } })
	local ui = world.settingsUI
	T.isFalse(ns.Options.IsEnabled("auction"))
	T.isFalse(ns.Options.IsEnabled("sparkles"))
	T.isTrue(ns.Options.IsEnabled("tracker"))
	T.isTrue(ns.Options.IsEnabled("planner"))
	T.equal(#ui.registered, 1, "category registered exactly once")
	Fake.FireEvent(world, "PLAYER_LOGIN")
	T.equal(#ui.registered, 1, "still one category after another login")
end)
