-- SuppleForever - QuestSparkles_UI.lua
-- Independent nameplate sparkles for hostile units tied to active quests.
-- Uses only native Blizzard textures and C_QuestLog / C_TooltipInfo /
-- C_NamePlate; does not touch soft-targeting or interact CVars.
local _, root = ...
local QuestSparkles = root.QuestSparkles or {}
local Core = assert(QuestSparkles.Core, "QuestSparkles_Core.lua must load first")
local UI = {}
QuestSparkles.UI = UI

local POOL_SIZE = 24
local GLINT_COUNT = 7
local GLINT_TEXTURE = "Interface\\Cooldown\\star4"
local GOLD = { 1, 0.88, 0.52 }
local SCAN_INTERVAL = 0.15
local PLATE_OFFSET_Y = -40
local SPREAD = 24
local GLINT_SIZE = 24

local source = {
	GetNumQuestLogEntries = function() return C_QuestLog.GetNumQuestLogEntries() end,
	GetNumQuestLogEntriesLegacy = function() return GetNumQuestLogEntries and GetNumQuestLogEntries() end,
	GetQuestIDForLogIndex = function(index) return C_QuestLog.GetQuestIDForLogIndex(index) end,
	GetQuestLogTitle = function(index) return GetQuestLogTitle and GetQuestLogTitle(index) end,
	GetQuestObjectives = function(questID) return C_QuestLog.GetQuestObjectives(questID) end,
	UnitIsRelatedToActiveQuest = function(unit)
		return C_QuestLog.UnitIsRelatedToActiveQuest and C_QuestLog.UnitIsRelatedToActiveQuest(unit) or nil
	end,
	GetUnitTooltipData = function(unit)
		return C_TooltipInfo and C_TooltipInfo.GetUnit and C_TooltipInfo.GetUnit(unit) or nil
	end,
	UnitExists = function(unit) return UnitExists and UnitExists(unit) end,
	UnitCanAttack = function(a, b) return UnitCanAttack and UnitCanAttack(a, b) end,
	UnitIsDeadOrGhost = function(unit) return UnitIsDeadOrGhost and UnitIsDeadOrGhost(unit) end,
	UnitName = function(unit) return UnitName and UnitName(unit) end,
	QuestObjectiveLineType = Enum and Enum.TooltipDataLineType
		and Enum.TooltipDataLineType.QuestObjective or Core.QUEST_OBJECTIVE_LINE_TYPE,
}

local function IsSecret(value)
	if issecretvalue and issecretvalue(value) then
		return true
	end
	if issecretdata and issecretdata(value) then
		return true
	end
	if issecrettable and issecrettable(value) then
		return true
	end
	return false
end

local function SafeCall(fn, ...)
	if type(fn) ~= "function" then
		return nil
	end
	local ok, result = pcall(fn, ...)
	if not ok or IsSecret(result) then
		return nil
	end
	return result
end

local state = {
	index = nil,
	dirty = true,
	cache = {},
	cacheSize = 0,
	plates = {},
	pool = {},
	active = {},
	driver = nil,
	elapsed = 0,
	created = 0,
}

local function CreateSparkleFrame()
	local frame = CreateFrame("Frame", nil, UIParent)
	frame:SetSize(GLINT_SIZE, GLINT_SIZE)
	frame:EnableMouse(false)
	frame:Hide()
	frame.glints = {}
	for i = 1, GLINT_COUNT do
		local texture = frame:CreateTexture(nil, "OVERLAY")
		texture:SetSize(14, 14)
		texture:SetTexture(GLINT_TEXTURE)
		texture:SetBlendMode("ADD")
		texture:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], 1)
		texture:SetPoint("CENTER", frame, "CENTER", 0, 0)
		frame.glints[i] = texture
	end
	frame.phase = (state.created % 7) * 0.9
	state.created = state.created + 1
	return frame
end

local function AcquireSparkle(plate)
	local frame = state.pool[#state.pool]
	if not frame then
		if state.created >= POOL_SIZE * 2 then
			return nil
		end
		frame = CreateSparkleFrame()
	end
	state.pool[#state.pool] = nil
	frame:ClearAllPoints()
	frame:SetParent(plate)
	frame:SetPoint("CENTER", plate, "CENTER", 0, PLATE_OFFSET_Y)
	if type(plate.GetFrameLevel) == "function" and type(frame.SetFrameLevel) == "function" then
		frame:SetFrameLevel(plate:GetFrameLevel() + 10)
	end
	frame:Show()
	return frame
end

local function ReleaseSparkle(frame)
	if not frame then
		return
	end
	frame:Hide()
	frame:ClearAllPoints()
	frame:SetParent(UIParent)
	state.pool[#state.pool + 1] = frame
end

local function Invalidate()
	state.dirty = true
	state.cache = {}
	state.cacheSize = 0
end
UI.Invalidate = Invalidate

local function EnsureIndex()
	if not state.dirty and state.index then
		return state.index
	end
	state.index = Core.BuildObjectiveIndex(source)
	state.dirty = false
	return state.index
end

local function Remember(guid, result, reason)
	if type(guid) ~= "string" or guid == "" or IsSecret(guid) then
		return
	end
	if state.cacheSize >= Core.CACHE_LIMIT then
		state.cache = {}
		state.cacheSize = 0
	end
	if state.cache[guid] == nil then
		state.cacheSize = state.cacheSize + 1
	end
	state.cache[guid] = { result = result, reason = reason }
end

local function ScanUnit(unit, plate)
	if type(unit) ~= "string" or unit == "" or type(plate) ~= "table" then
		return
	end
	local guid = SafeCall(UnitGUID, unit)
	local cached = guid and state.cache[guid]
	local result, reason
	if cached then
		result, reason = cached.result, cached.reason
	else
		local index = EnsureIndex()
		result, reason = Core.ShouldSparkle(source, index, unit)
		Remember(guid, result, reason)
	end

	local entry = state.plates[plate]
	if not entry then
		entry = { unit = unit, guid = guid, sparkle = nil }
		state.plates[plate] = entry
	end
	entry.unit, entry.guid = unit, guid

	if result then
		if not entry.sparkle then
			entry.sparkle = AcquireSparkle(plate)
		end
		if entry.sparkle then
			state.active[unit] = entry.sparkle
		end
	else
		if entry.sparkle then
			ReleaseSparkle(entry.sparkle)
			entry.sparkle = nil
		end
		state.active[unit] = nil
	end
end

local function ScanVisible()
	if type(C_NamePlate) ~= "table" or type(C_NamePlate.GetNamePlates) ~= "function" then
		return
	end
	local plates = SafeCall(C_NamePlate.GetNamePlates)
	if type(plates) ~= "table" then
		return
	end
	local seen = {}
	for _, plate in ipairs(plates) do
		if type(plate) == "table" then
			seen[plate] = true
			local unit = plate.namePlateUnitToken
			if type(unit) == "string" and unit ~= "" then
				ScanUnit(unit, plate)
			end
		end
	end
	for plate, entry in pairs(state.plates) do
		if not seen[plate] then
			if entry.sparkle then
				ReleaseSparkle(entry.sparkle)
			end
			if entry.unit then
				state.active[entry.unit] = nil
			end
			state.plates[plate] = nil
		end
	end
end
UI.Scan = ScanVisible

local function Animate(frame, now)
	local phase = frame.phase
	for i, texture in ipairs(frame.glints) do
		local angle = phase + i * (math.pi * 2 / GLINT_COUNT)
		local radius = SPREAD * (0.65 + 0.3 * math.sin(now * 2.4 + i))
		local x = math.cos(angle) * radius
		local y = math.sin(angle) * radius
		texture:SetPoint("CENTER", frame, "CENTER", x, y)
		texture:SetAlpha(0.35 + 0.55 * math.abs(math.sin(now * 3.1 + i * 0.8)))
	end
end

local function OnUpdate(self, elapsed)
	state.elapsed = state.elapsed + elapsed
	local now = state.elapsed
	for unit, frame in pairs(state.active) do
		Animate(frame, now)
	end
	if state.scanAt and now >= state.scanAt then
		state.scanAt = now + SCAN_INTERVAL
		ScanVisible()
	end
end

local EVENTS = {
	"PLAYER_LOGIN",
	"PLAYER_ENTERING_WORLD",
	"NAME_PLATE_UNIT_ADDED",
	"NAME_PLATE_UNIT_REMOVED",
	"UNIT_NAME_UPDATE",
	"QUEST_ACCEPTED",
	"QUEST_LOG_UPDATE",
	"QUEST_REMOVED",
	"QUEST_TURNED_IN",
	"QUEST_OBJECTIVES_CHANGED",
}

local function OnEvent(self, event, unit)
	if event == "NAME_PLATE_UNIT_ADDED" then
		local plate = type(C_NamePlate) == "table" and C_NamePlate.GetNamePlateForUnit
			and SafeCall(C_NamePlate.GetNamePlateForUnit, unit) or nil
		if plate then
			ScanUnit(unit, plate)
		end
	elseif event == "NAME_PLATE_UNIT_REMOVED" then
		for plate, entry in pairs(state.plates) do
			if entry.unit == unit then
				if entry.sparkle then
					ReleaseSparkle(entry.sparkle)
				end
				state.active[entry.unit] = nil
				state.plates[plate] = nil
			end
		end
	elseif event == "UNIT_NAME_UPDATE" then
		local plate = type(C_NamePlate) == "table" and C_NamePlate.GetNamePlateForUnit
			and SafeCall(C_NamePlate.GetNamePlateForUnit, unit) or nil
		if plate and state.plates[plate] then
			Invalidate()
			ScanUnit(unit, plate)
		end
	else
		Invalidate()
		ScanVisible()
	end
end

local driver = CreateFrame("Frame")
for _, event in ipairs(EVENTS) do
	pcall(driver.RegisterEvent, driver, event)
end
driver:SetScript("OnEvent", OnEvent)
driver:SetScript("OnUpdate", OnUpdate)
state.scanAt = SCAN_INTERVAL
state.driver = driver

function UI.GetState()
	return state
end

function UI.GetSparkles()
	return state.active
end

return UI
