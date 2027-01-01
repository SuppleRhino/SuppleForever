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
-- Blizzard's own classic gold spark (SecureUIPanelTemplates.xml). Each glint
-- twinkles independently: random position in a flattened disc, lifetime,
-- rotation, scale pulse and upward drift, like the game's quest loot effect.
local SPARK_TEXTURE = "Interface\\COMMON\\StreamSpark"
local GOLD = { 1, 0.82, 0 }
local FADE_IN = 0.3
local SCAN_INTERVAL = 0.15
local PLATE_OFFSET_Y = -40
local SPREAD = 40
local GLINT_SIZE = 18
local TINT_SCALE = 1.15
local TINT_ALPHA = 0.35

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

local enabled = true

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

local function Respawn(glint, now)
	local angle = math.random() * math.pi * 2
	local reach = math.sqrt(math.random())
	glint.x = math.cos(angle) * reach * SPREAD
	glint.y = math.sin(angle) * reach * SPREAD * 0.75
	glint.life = 0.6 + 0.8 * math.random()
	glint.scale = 0.5 + 0.7 * math.random()
	glint.angle = math.random() * math.pi * 2
	glint.turn = (math.random() - 0.5) * 2
	glint.age = now and 0 or (-0.4 * math.random())
end

local function CreateSparkleFrame()
	local frame = CreateFrame("Frame", nil, UIParent)
	frame:SetSize(1, 1)
	frame:EnableMouse(false)
	frame:Hide()
	frame.appear = 0
	frame.glints = {}
	for i = 1, GLINT_COUNT do
		local texture = frame:CreateTexture(nil, "OVERLAY")
		texture:SetTexture(SPARK_TEXTURE)
		texture:SetBlendMode("ADD")
		texture:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], 0)
		if texture.SetSnapToPixelGrid then
			texture:SetSnapToPixelGrid(false)
		end
		if texture.SetTexelSnappingBias then
			texture:SetTexelSnappingBias(0)
		end

		local tint = frame:CreateTexture(nil, "ARTWORK")
		tint:SetTexture(SPARK_TEXTURE)
		tint:SetBlendMode("BLEND")
		tint:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], 0)
		tint:SetPoint("CENTER", texture, "CENTER", 0, 0)

		local glint = { texture = texture, tint = tint }
		Respawn(glint, false)
		frame.glints[i] = glint
	end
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
	if not enabled or type(unit) ~= "string" or unit == "" or type(plate) ~= "table" then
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

local function Animate(frame, elapsed)
	if elapsed > 0.1 then
		elapsed = 0.1
	end
	frame.appear = math.min(frame.appear + elapsed / FADE_IN, 1)
	local alpha = frame.appear
	for _, glint in ipairs(frame.glints) do
		glint.age = glint.age + elapsed
		if glint.age >= glint.life then
			Respawn(glint, true)
		end
		local shine = glint.age > 0 and math.sin(math.pi * glint.age / glint.life) or 0
		local texture = glint.texture
		texture:SetPoint("CENTER", frame, "CENTER", glint.x, glint.y + 8 * math.max(glint.age, 0))
		local size = math.max(GLINT_SIZE * glint.scale * (0.35 + 0.65 * shine), 0.01)
		texture:SetSize(size, size)
		local rotation = glint.angle + glint.turn * math.max(glint.age, 0)
		if texture.SetRotation then
			texture:SetRotation(rotation)
		end
		texture:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], math.min(alpha * shine, 1))

		local tint = glint.tint
		tint:SetSize(size * TINT_SCALE, size * TINT_SCALE)
		if tint.SetRotation then
			tint:SetRotation(rotation)
		end
		tint:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], math.min(alpha * shine * TINT_ALPHA, 1))
	end
end

local function OnUpdate(self, elapsed)
	state.elapsed = state.elapsed + elapsed
	for _, frame in pairs(state.active) do
		Animate(frame, elapsed)
	end
	if state.scanAt and state.elapsed >= state.scanAt then
		state.scanAt = state.elapsed + SCAN_INTERVAL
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
	if not enabled then
		return
	end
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

function UI.SetEnabled(value)
	enabled = value and true or false
	if not enabled then
		for plate, entry in pairs(state.plates) do
			if entry.sparkle then
				ReleaseSparkle(entry.sparkle)
				entry.sparkle = nil
			end
		end
		for unit in pairs(state.active) do
			state.active[unit] = nil
		end
	else
		Invalidate()
		ScanVisible()
	end
end

function UI.IsEnabled()
	return enabled
end

function UI.GetState()
	return state
end

function UI.GetSparkles()
	return state.active
end

return UI
