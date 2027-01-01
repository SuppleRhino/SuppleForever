-- SuppleForever - BagPositioning.lua
-- Remembers Blizzard bag window positions per character. Uses explicit
-- mouse-down / cursor-move / mouse-up dragging on a title-bar handle rather
-- than RegisterForDrag, and suspends native anchor restores while dragging.
local _, root = ...
local UI = {}
root.BagPositioning = UI

local db
local enabled = true
local registered = setmetatable({}, { __mode = "k" })
local hookedAnchors = false
local ticker = nil
local dragging = nil

local function LoadDB()
	if type(SuppleBagsDB) ~= "table" then
		SuppleBagsDB = {}
	end
	db = SuppleBagsDB
	if type(db.positions) ~= "table" then
		db.positions = {}
	end
	if db.bagsLocked == nil then
		db.bagsLocked = false
	end
end
LoadDB()
UI.LoadDB = LoadDB
UI.GetDB = function() return db end

local function BagNames()
	local names = {}
	local count = NUM_CONTAINER_FRAMES or NUM_BAG_SLOTS or 6
	for index = 1, count do
		names[#names + 1] = "ContainerFrame" .. index
	end
	names[#names + 1] = "ContainerFrameCombinedBags"
	return names
end

local function SavePosition(frame)
	if type(frame) ~= "table" then
		return
	end
	local point, relativeTo, relativePoint, x, y = frame:GetPoint(1)
	if type(point) ~= "string" or type(x) ~= "number" or type(y) ~= "number" then
		return
	end
	db.positions[frame:GetName()] = {
		point = point,
		relativeTo = relativeTo and relativeTo:GetName() or "UIParent",
		relativePoint = relativePoint or point,
		x = x,
		y = y,
	}
end
UI.SavePosition = SavePosition

local function RestorePositions()
	if not enabled or db.bagsLocked or dragging
		or InCombatLockdown and InCombatLockdown() then
		return
	end
	for _, name in ipairs(BagNames()) do
		local frame = _G[name]
		local saved = db.positions[name]
		if type(frame) == "table" and type(saved) == "table"
			and type(frame.SetPoint) == "function" then
			local parent = _G[saved.relativeTo] or UIParent
			frame:ClearAllPoints()
			pcall(frame.SetPoint, frame, saved.point, parent, saved.relativePoint, saved.x, saved.y)
		end
	end
end
UI.RestorePositions = RestorePositions

local function EnsureControls(frame)
	if frame.SuppleBagControls then
		return
	end
	local holder = CreateFrame("Frame", nil, frame)
	holder:SetSize(92, 20)
	holder:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -8, -6)
	holder:SetFrameLevel(frame:GetFrameLevel() + 32)

	local reset = CreateFrame("Button", nil, holder, "UIPanelButtonTemplate")
	reset:SetSize(44, 18)
	reset:SetText("Reset")
	reset:SetPoint("RIGHT", holder, "RIGHT", 0, 0)
	reset:SetScript("OnClick", function()
		if InCombatLockdown and InCombatLockdown() then return end
		db.positions = {}
		if type(UpdateContainerFrameAnchors) == "function" then
			UpdateContainerFrameAnchors()
		end
	end)

	local lock = CreateFrame("Button", nil, holder, "UIPanelButtonTemplate")
	lock:SetSize(42, 18)
	lock:SetPoint("RIGHT", reset, "LEFT", -4, 0)
	local function RefreshText()
		lock:SetText(db.bagsLocked and "Free" or "Lock")
	end
	RefreshText()
	lock:SetScript("OnClick", function()
		if InCombatLockdown and InCombatLockdown() then return end
		db.bagsLocked = not db.bagsLocked
		RefreshText()
		for bagFrame in pairs(registered) do
			if bagFrame.SuppleBagHandle then
				bagFrame.SuppleBagHandle:EnableMouse(not db.bagsLocked)
			end
		end
		if not db.bagsLocked then
			RestorePositions()
		end
	end)

	holder.lock = lock
	holder.reset = reset
	frame.SuppleBagControls = holder
end

local function RegisterBag(frame)
	if not enabled or type(frame) ~= "table" or registered[frame]
		or InCombatLockdown and InCombatLockdown() then
		return
	end
	registered[frame] = true
	frame:SetMovable(true)
	frame:SetClampedToScreen(true)

	local handle = CreateFrame("Frame", nil, frame)
	handle:SetPoint("TOPLEFT", frame, "TOPLEFT", 35, -3)
	handle:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", -35, -28)
	handle:SetFrameLevel(frame:GetFrameLevel() + 30)
	handle:EnableMouse(not db.bagsLocked)
	handle:SetScript("OnMouseDown", function(self, mouseButton)
		if mouseButton ~= "LeftButton" or db.bagsLocked
			or InCombatLockdown and InCombatLockdown() then
			return
		end
		local x, y = GetCursorPosition()
		self._dragStartX, self._dragStartY = x, y
		self._dragging = false
	end)
	handle:SetScript("OnUpdate", function(self)
		if not self._dragStartX or self._dragging or db.bagsLocked then
			return
		end
		local x, y = GetCursorPosition()
		if math.abs(x - self._dragStartX) > 3 or math.abs(y - self._dragStartY) > 3 then
			-- Save neighbouring bag positions before moving so Blizzard does
			-- not drag stacked bags along with this one.
			for _, name in ipairs(BagNames()) do
				local other = _G[name]
				if other and other ~= frame then
					SavePosition(other)
				end
			end
			self._dragging = true
			dragging = frame
			frame:StartMoving()
		end
	end)
	handle:SetScript("OnMouseUp", function(self, mouseButton)
		if mouseButton ~= "LeftButton" then
			return
		end
		if self._dragging then
			frame:StopMovingOrSizing()
			SavePosition(frame)
			dragging = nil
		end
		self._dragStartX, self._dragStartY, self._dragging = nil, nil, false
	end)
	frame.SuppleBagHandle = handle

	frame:HookScript("OnShow", RestorePositions)
	local name = frame:GetName()
	if name == "ContainerFrame1" or name == "ContainerFrameCombinedBags" then
		EnsureControls(frame)
	end
end

local function Refresh()
	if not enabled then
		return
	end
	for _, name in ipairs(BagNames()) do
		local frame = _G[name]
		if type(frame) == "table" then
			RegisterBag(frame)
			if registered[frame] and frame.SuppleBagHandle then
				frame.SuppleBagHandle:EnableMouse(not db.bagsLocked)
			end
		end
	end
	RestorePositions()
end
UI.Refresh = Refresh

local function Install()
	Refresh()
	if hookedAnchors then
		return
	end
	if type(hooksecurefunc) == "function" and type(UpdateContainerFrameAnchors) == "function" then
		hookedAnchors = true
		hooksecurefunc("UpdateContainerFrameAnchors", Refresh)
	end
	ticker = C_Timer and C_Timer.NewTicker and C_Timer.NewTicker(0.5, Refresh)
end

local EVENTS = {
	"PLAYER_LOGIN",
	"PLAYER_ENTERING_WORLD",
	"BAG_UPDATE_DELAYED",
	"PLAYER_REGEN_ENABLED",
}

local driver = CreateFrame("Frame")
for _, event in ipairs(EVENTS) do
	pcall(driver.RegisterEvent, driver, event)
end
driver:SetScript("OnEvent", function(self, event)
	if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
		LoadDB()
		Install()
	end
	Refresh()
end)

function UI.SetEnabled(value)
	enabled = value and true or false
	if enabled then
		Install()
	else
		for frame in pairs(registered) do
			if frame.SuppleBagHandle then
				frame.SuppleBagHandle:EnableMouse(false)
			end
			if frame.SuppleBagControls then
				frame.SuppleBagControls:Hide()
			end
		end
	end
end

function UI.IsEnabled()
	return enabled
end

return UI
