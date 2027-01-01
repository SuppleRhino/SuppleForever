-- SuppleForever - BagPositioning.lua
-- Remembers Blizzard bag window positions per character with a lock and reset
-- control. Uses the native movable bag frames; no resizing or layout hacks.
local _, root = ...
local UI = {}
root.BagPositioning = UI

local BAG_NAMES = {
	"ContainerFrame1", "ContainerFrame2", "ContainerFrame3", "ContainerFrame4",
	"ContainerFrame5", "ContainerFrame6", "ContainerFrame7",
	"ContainerFrameCombinedBags",
}

local db
local enabled = true
local hooked = false

local function SafeCall(fn, ...)
	if type(fn) ~= "function" then
		return nil
	end
	local ok, result = pcall(fn, ...)
	if not ok then
		return nil
	end
	return result
end

local function LoadDB()
	if type(SuppleBagsDB) ~= "table" then
		SuppleBagsDB = {}
	end
	db = SuppleBagsDB
	if type(db.positions) ~= "table" then
		db.positions = {}
	end
	if db.bagsLocked == nil then
		db.bagsLocked = true
	end
end
LoadDB()
UI.LoadDB = LoadDB
UI.GetDB = function() return db end

local function SavePosition(frame)
	if not enabled or type(frame) ~= "table" or InCombatLockdown and InCombatLockdown() then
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
	if not enabled or db.bagsLocked or InCombatLockdown and InCombatLockdown() then
		return
	end
	for _, name in ipairs(BAG_NAMES) do
		local frame = _G[name]
		local saved = db.positions[name]
		if type(frame) == "table" and type(saved) == "table" and type(frame.SetPoint) == "function" then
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
		lock:SetText(db.bagsLocked and "Lock" or "Free")
	end
	RefreshText()
	lock:SetScript("OnClick", function()
		if InCombatLockdown and InCombatLockdown() then return end
		db.bagsLocked = not db.bagsLocked
		RefreshText()
		if not db.bagsLocked then
			RestorePositions()
		end
	end)

	holder.lock = lock
	holder.reset = reset
	frame.SuppleBagControls = holder
end

local function Install()
	if hooked then
		return
	end
	hooked = true
	if type(hooksecurefunc) == "function" and type(UpdateContainerFrameAnchors) == "function" then
		hooksecurefunc("UpdateContainerFrameAnchors", RestorePositions)
	end
	for _, name in ipairs(BAG_NAMES) do
		local frame = _G[name]
		if type(frame) == "table" then
			if type(frame.StopMovingOrSizing) == "function" then
				hooksecurefunc(frame, "StopMovingOrSizing", function(self)
					SavePosition(self)
				end)
			end
			if name == "ContainerFrame1" or name == "ContainerFrameCombinedBags" then
				EnsureControls(frame)
			end
		end
	end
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
	RestorePositions()
end)

function UI.SetEnabled(value)
	enabled = value and true or false
	if enabled then
		Install()
		RestorePositions()
	else
		for _, name in ipairs(BAG_NAMES) do
			local frame = _G[name]
			if type(frame) == "table" and frame.SuppleBagControls then
				frame.SuppleBagControls:Hide()
			end
		end
	end
end

function UI.IsEnabled()
	return enabled
end

return UI
