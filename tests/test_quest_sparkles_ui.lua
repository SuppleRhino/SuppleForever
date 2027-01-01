-- UI/integration tests for QuestSparkles_UI.lua against tests/fake_wow.lua.

local T, root = ...
local Fake = dofile(root .. "/tests/fake_wow.lua")

local FILES = { "QuestSparkles_Core.lua", "QuestSparkles_UI.lua" }

local function Setup(opts)
	opts = opts or {}
	local world = Fake.New(opts)
	Fake.InstallQuestWorld(world, opts)
	local ns = {}
	for _, file in ipairs(FILES) do
		local chunk = assert(loadfile(root .. "/" .. file), "missing " .. file)
		chunk("SuppleForever", ns)
	end
	Fake.FireEvent(world, "PLAYER_LOGIN")
	return world, ns.QuestSparkles.UI, ns.QuestSparkles.Core
end

local function HasSparkle(UI, unit)
	return UI.GetSparkles()[unit] ~= nil
end

local function GlintTexture(sparkle)
	return sparkle.glints[1].texture:GetTexture()
end

local function CountSparkles(UI)
	local count = 0
	for _ in pairs(UI.GetSparkles()) do
		count = count + 1
	end
	return count
end

T.suite("Quest sparkles UI")

T.test("lights up hostile quest-related nameplates with native sparkles", function()
	local world, UI = Setup({
		questLog = {
			{ questID = 101, objectives = {
				{ text = "Frostwolf Grunt slain: 0/5", finished = false },
				{ text = "Krill Supplies: 0/3", finished = false },
			} },
		},
		unitInfo = {
			grunt = { name = "Frostwolf Grunt", guid = "Creature-1", hostile = true, related = true },
			boar = { name = "Rabid Boar", guid = "Creature-2", hostile = true },
			scout = { name = "Krill Scout", guid = "Creature-3", hostile = false, related = true },
		},
		tooltipUnits = {
			boar = { lines = { { type = 8, text = "Quest Objective" } } },
		},
	})
	local gruntPlate = Fake.AddNamePlate(world, "grunt")
	local boarPlate = Fake.AddNamePlate(world, "boar")
	local scoutPlate = Fake.AddNamePlate(world, "scout")
	T.isTrue(HasSparkle(UI, "grunt"), "related hostile unit sparkles")
	T.isTrue(HasSparkle(UI, "boar"), "tooltip quest objective sparkles")
	T.isFalse(HasSparkle(UI, "scout"), "friendly quest giver does not sparkle")
	T.equal(CountSparkles(UI), 2)

	local sparkle = UI.GetSparkles().grunt
	T.equal(sparkle:GetParent(), gruntPlate)
	T.equal(#sparkle.glints, 7, "seven independent twinkling glints")
	T.equal(GlintTexture(sparkle), "Interface\\COMMON\\StreamSpark", "native Blizzard spark texture")
	T.equal(sparkle.glints[1].texture:_getBlendMode(), "ADD")
	T.equal(sparkle.glints[1].tint:GetTexture(), "Interface\\COMMON\\StreamSpark")
	T.equal(sparkle.glints[1].tint:_getBlendMode(), "BLEND", "tint layer under additive glow")
	T.deepEqual({ sparkle.glints[1].texture._vertexColor[1], sparkle.glints[1].texture._vertexColor[2],
		sparkle.glints[1].texture._vertexColor[3] }, { 1, 0.82, 0 }, "Blizzard's quest gold")
	T.isTrue(sparkle:IsShown())
	T.isTrue(UI.GetSparkles().boar:GetParent() == boarPlate)
	T.isFalse(scoutPlate == gruntPlate)
end)

T.test("picks up objective-text matches and refreshes when quests change", function()
	local world, UI = Setup({
		questLog = {
			{ questID = 201, objectives = {
				{ text = "River Crocolisk: 0/2", finished = false },
			} },
		},
		unitInfo = {
			croc = { name = "River Crocolisk", guid = "Creature-10", hostile = true },
			wolf = { name = "Timber Wolf", guid = "Creature-11", hostile = true },
		},
	})
	Fake.AddNamePlate(world, "croc")
	Fake.AddNamePlate(world, "wolf")
	T.isTrue(HasSparkle(UI, "croc"), "objective name match sparkles")
	T.isFalse(HasSparkle(UI, "wolf"), "unrelated mob does not sparkle")

	-- Finishing the objective removes the sparkle on the next scan.
	world.questLog[1].objectives[1].finished = true
	Fake.FireEvent(world, "QUEST_LOG_UPDATE")
	T.isFalse(HasSparkle(UI, "croc"), "completed objective stops sparkling")
end)

T.test("releases sparkles when nameplates disappear and animates without CVar writes", function()
	local world, UI = Setup({
		questLog = {
			{ questID = 301, objectives = { { text = "Defias Bandit: 0/4", finished = false } } },
		},
		unitInfo = {
			bandit = { name = "Defias Bandit", guid = "Creature-20", hostile = true },
		},
	})
	local plate = Fake.AddNamePlate(world, "bandit")
	T.isTrue(HasSparkle(UI, "bandit"))
	local sparkle = UI.GetSparkles().bandit
	world.now = 1.25
	-- Run one animation tick via the driver's OnUpdate script.
	local update = UI.GetState().driver:GetScript("OnUpdate")
	update(UI.GetState().driver, 0.2)
	local glint = sparkle.glints[1]
	T.isTrue(type(glint.texture._rotation) == "number", "glints rotate")
	T.isTrue(type(glint.texture._vertexColor[4]) == "number", "glints fade")
	T.isTrue(sparkle.appear > 0, "sparkle fades in")

	Fake.RemoveNamePlate(world, "bandit")
	T.isFalse(HasSparkle(UI, "bandit"))
	T.isFalse(sparkle:IsShown(), "sparkle frame released to pool")
	T.equal(sparkle:GetParent(), _G.UIParent, "released sparkle reparented")
	T.equal(#UI.GetState().pool, 1, "sparkle returned to the pool")
	T.isNil(_G.C_CVar, "no soft-targeting or interact CVars touched")
	T.equal(#world.invalidEvents, 0, "all events registered are known")
end)
