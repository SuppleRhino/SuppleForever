-- Unit tests for QuestSparkles_Core.lua: quest objective indexing and hostile
-- quest-target classification with an injected client API.

local T, root = ...
local ns = {}
assert(loadfile(root .. "/QuestSparkles_Core.lua"))("SuppleForever", ns)
local Core = assert(ns.QuestSparkles and ns.QuestSparkles.Core)

local function MakeApi(overrides)
	local api = {}
	api.quests = {
		{ questID = 101, objectives = {
			{ text = "Frostwolf Grunt slain: 0/5", type = "monster", finished = false },
			{ text = "Supplies", type = "item", finished = false },
			{ text = "Talk to Archmage", type = "event", finished = true },
		} },
	}
	api.units = {
		["target"] = { name = "Frostwolf Grunt", hostile = true, related = false },
		["mouseover"] = { name = "Crate of Supplies", hostile = true, related = false },
		["tooltipunit"] = { name = "Rare Boar", hostile = true, related = false, tooltip = true },
		["related"] = { name = "Rogue Scout", hostile = true, related = true },
		["friendly"] = { name = "Friendly Guard", hostile = false, related = true },
		["dead"] = { name = "Frostwolf Grunt", hostile = true, dead = true, related = true },
		["civilian"] = { name = "Village Farmer", hostile = false },
	}
	api.GetNumQuestLogEntries = function() return #api.quests end
	api.GetQuestIDForLogIndex = function(index)
		return api.quests[index] and api.quests[index].questID
	end
	api.GetQuestObjectives = function(questID)
		for _, q in ipairs(api.quests) do
			if q.questID == questID then return q.objectives end
		end
	end
	api.UnitIsRelatedToActiveQuest = function(unit)
		return api.units[unit] and api.units[unit].related == true
	end
	api.GetUnitTooltipData = function(unit)
		local u = api.units[unit]
		if u and u.tooltip then
			return { lines = { { type = Core.QUEST_OBJECTIVE_LINE_TYPE, text = "Quest" } } }
		end
		return { lines = { { type = 1, text = "Level 12" } } }
	end
	api.UnitExists = function(unit) return api.units[unit] ~= nil end
	api.UnitCanAttack = function(a, b)
		return a == "player" and api.units[b] ~= nil and api.units[b].hostile == true
	end
	api.UnitIsDeadOrGhost = function(unit)
		return api.units[unit] ~= nil and api.units[unit].dead == true
	end
	api.UnitName = function(unit)
		return api.units[unit] and api.units[unit].name or nil
	end
	api.QuestObjectiveLineType = Core.QUEST_OBJECTIVE_LINE_TYPE
	for key, value in pairs(overrides or {}) do
		api[key] = value
	end
	return api
end
T.suite("Quest sparkles core")

T.test("normalizes objective text", function()
	T.equal(Core.NormalizeText("  Frostwolf Grunt slain: 0/5  "), "frostwolf grunt slain")
	T.equal(Core.NormalizeText("Supplies - 2/4"), "supplies")
	T.equal(Core.NormalizeText(nil), "")
end)

T.test("indexes only unfinished objectives", function()
	local index = Core.BuildObjectiveIndex(MakeApi())
	T.equal(#index.texts, 2)
	T.equal(index.texts[1], "frostwolf grunt slain")
	T.equal(index.texts[2], "supplies")
	T.isTrue(Core.MatchesObjective("Frostwolf Grunt", index.texts), "objective phrase contains unit name")
	T.isTrue(Core.MatchesObjective("Crate of Supplies", index.texts), "unit name contains objective phrase")
	T.isFalse(Core.MatchesObjective("Village Farmer", index.texts))
	T.isFalse(Core.MatchesObjective("A", index.texts), "short names ignored")
end)

T.test("classifies hostile quest targets by related, tooltip and objective text", function()
	local api = MakeApi()
	local index = Core.BuildObjectiveIndex(api)
	local ok, reason = Core.ShouldSparkle(api, index, "related")
	T.isTrue(ok)
	T.equal(reason, "related")
	ok, reason = Core.ShouldSparkle(api, index, "tooltipunit")
	T.isTrue(ok)
	T.equal(reason, "tooltip")
	ok, reason = Core.ShouldSparkle(api, index, "target")
	T.isTrue(ok)
	T.equal(reason, "objective")
	ok, reason = Core.ShouldSparkle(api, index, "mouseover")
	T.isTrue(ok)
	T.equal(reason, "objective")
end)

T.test("ignores friendly, dead, missing and unrelated units", function()
	local api = MakeApi()
	local index = Core.BuildObjectiveIndex(api)
	T.isFalse(Core.ShouldSparkle(api, index, "friendly"))
	local _, reason = Core.ShouldSparkle(api, index, "friendly")
	T.equal(reason, "not_hostile")
	T.isFalse(Core.ShouldSparkle(api, index, "dead"))
	_, reason = Core.ShouldSparkle(api, index, "dead")
	T.equal(reason, "dead")
	T.isFalse(Core.ShouldSparkle(api, index, "civilian"))
	T.isFalse(Core.ShouldSparkle(api, index, "missing"))
	_, reason = Core.ShouldSparkle(api, index, "missing")
	T.equal(reason, "no_unit")
	T.isFalse(Core.ShouldSparkle(api, index))
end)

T.test("supports legacy GetQuestLogTitle and fresh objective indexes after quest changes", function()
	local api = MakeApi({
		GetNumQuestLogEntries = nil,
		GetNumQuestLogEntriesLegacy = function() return 2 end,
		GetQuestLogTitle = function(index)
			if index == 1 then return nil end
			return "Quest Title", nil, nil, nil, false, nil, nil, nil, 101
		end,
	})
	local index = Core.BuildObjectiveIndex(api)
	T.equal(#index.texts, 2, "legacy quest log entries indexed")

	api.quests = {}
	index = Core.BuildObjectiveIndex(api)
	T.equal(#index.texts, 0, "finished/removed quests clear the index")
	T.isFalse(Core.ShouldSparkle(api, index, "target"))
end)
