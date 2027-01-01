-- SuppleForever - QuestSparkles_Core.lua
-- Pure quest-target classification. Decides whether a visible hostile unit is
-- tied to an unfinished quest objective using an injected client API, so the
-- rules can be tested without WoW globals.
local _, root = ...
root.QuestSparkles = root.QuestSparkles or {}
local QuestSparkles = root.QuestSparkles
local Core = {}
QuestSparkles.Core = Core

Core.QUEST_OBJECTIVE_LINE_TYPE = 8
Core.MIN_OBJECTIVE_LEN = 4
Core.CACHE_LIMIT = 512

local lower = string.lower

local function Call(fn, ...)
	if type(fn) ~= "function" then
		return nil
	end
	local ok, result = pcall(fn, ...)
	if not ok then
		return nil
	end
	return result
end

-- Strips progress counters ("Frostwolf Grunt: 0/5") and surrounding punctuation
-- so an objective's target name can be compared with a unit's name.
function Core.NormalizeText(text)
	if type(text) ~= "string" then
		return ""
	end
	local s = text:lower()
	s = s:gsub("%s*%d+%s*/%s*%d+%s*", " ")
	s = s:gsub("[%s:%-]+", " ")
	s = s:gsub("^%+", "")
	s = s:gsub("^%s+", ""):gsub("%s+$", "")
	return s
end

-- Collects unfinished objective texts from the active quest log. Returns an
-- index table that the UI caches until a quest event invalidates it.
function Core.BuildObjectiveIndex(api)
	local index = { texts = {}, quests = {} }
	if type(api) ~= "table" then
		return index
	end
	local modern = type(api.GetNumQuestLogEntries) == "function"
		and type(api.GetQuestIDForLogIndex) == "function"
	local count = tonumber(Call(modern and api.GetNumQuestLogEntries or api.GetNumQuestLogEntriesLegacy))
		or 0
	local seen = {}
	for logIndex = 1, count do
		local questID
		if modern then
			questID = Call(api.GetQuestIDForLogIndex, logIndex)
		else
			local ok, _, _, _, isHeader, _, _, _, id = pcall(api.GetQuestLogTitle, logIndex)
			if ok and not isHeader then
				questID = id
			end
		end
		if type(questID) == "number" then
			local objectives = Call(api.GetQuestObjectives, questID)
			if type(objectives) == "table" then
				for _, objective in ipairs(objectives) do
					if type(objective) == "table" and not objective.finished then
						local text = Core.NormalizeText(objective.text)
						if #text >= Core.MIN_OBJECTIVE_LEN and not seen[text] then
							seen[text] = true
							index.texts[#index.texts + 1] = text
						end
					end
				end
			end
		end
	end
	return index
end

-- True when a unit's name appears in an unfinished objective or an objective
-- phrase appears in the unit's name (e.g. "Supplies" in "Crate of Supplies").
function Core.MatchesObjective(name, objectiveTexts)
	local unitText = Core.NormalizeText(name)
	if #unitText < Core.MIN_OBJECTIVE_LEN or type(objectiveTexts) ~= "table" then
		return false
	end
	for _, text in ipairs(objectiveTexts) do
		if text:find(unitText, 1, true)
			or (#text >= 5 and unitText:find(text, 1, true)) then
			return true
		end
	end
	return false
end

-- Returns true, reason when unit is a hostile quest target. Signal order:
--   related  - C_QuestLog.UnitIsRelatedToActiveQuest(unit)
--   tooltip  - C_TooltipInfo.GetUnit(unit) carries a QuestObjective line
--   objective - the unit's name matches an unfinished objective's text
-- Non-hostile units return false, "not_hostile" so quest givers are not lit up.
function Core.ShouldSparkle(api, index, unit)
	if type(api) ~= "table" or type(unit) ~= "string" or unit == "" then
		return false, "no_unit"
	end
	if api.UnitExists and not Call(api.UnitExists, unit) then
		return false, "no_unit"
	end
	if api.UnitIsDeadOrGhost and Call(api.UnitIsDeadOrGhost, unit) then
		return false, "dead"
	end
	if api.UnitCanAttack and not Call(api.UnitCanAttack, "player", unit) then
		return false, "not_hostile"
	end
	if api.UnitIsRelatedToActiveQuest and Call(api.UnitIsRelatedToActiveQuest, unit) == true then
		return true, "related"
	end
	local lineType = api.QuestObjectiveLineType or Core.QUEST_OBJECTIVE_LINE_TYPE
	if api.GetUnitTooltipData then
		local data = Call(api.GetUnitTooltipData, unit)
		local lines = type(data) == "table" and data.lines
		if type(lines) == "table" then
			for _, line in ipairs(lines) do
				if type(line) == "table" and line.type == lineType then
					return true, "tooltip"
				end
			end
		end
	end
	local name = Call(api.UnitName, unit)
	if Core.MatchesObjective(name, index and index.texts) then
		return true, "objective"
	end
	return false, "no_match"
end

return Core
