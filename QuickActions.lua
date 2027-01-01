-- SuppleForever - QuickActions.lua
-- A small movable bar of native red/yellow buttons for /reload, /sit and /sleep.
local _, root = ...
local UI = {}
root.QuickActions = UI

local FRAME_NAME = "SuppleQuickActionsFrame"
local GOLD = { 1, 0.82, 0, 1 }
local BUTTON_W, BUTTON_H = 92, 24
local BUTTON_GAP = 6
local BAR_W = BUTTON_W * 3 + BUTTON_GAP * 2 + 20
local BAR_H = 50

local db
local enabled = true
local frame

local function LoadDB()
	if type(SuppleQuickActionsDB) ~= "table" then
		SuppleQuickActionsDB = {}
	end
	db = SuppleQuickActionsDB
	if type(db.x) ~= "number" then db.x = -380 end
	if type(db.y) ~= "number" then db.y = -280 end
end
LoadDB()
UI.LoadDB = LoadDB
UI.GetDB = function() return db end

local function SavePosition()
	if not frame then
		return
	end
	local point, relativeTo, relativePoint, x, y = frame:GetPoint(1)
	if type(point) == "string" and type(x) == "number" and type(y) == "number" then
		db.point = point
		db.relativePoint = relativePoint or point
		db.x = x
		db.y = y
	end
end

local function RestorePosition()
	if not frame then
		return
	end
	frame:ClearAllPoints()
	frame:SetPoint(db.point or "CENTER", UIParent, db.relativePoint or "CENTER", db.x, db.y)
	frame:SetClampedToScreen(true)
end

local function RunCommand(command, emote)
	if command == "RELOAD" then
		if type(ReloadUI) == "function" then
			ReloadUI()
		elseif type(SlashCmdList) == "table" and type(SlashCmdList.RELOADUI) == "function" then
			SlashCmdList.RELOADUI("")
		end
		return
	end
	if type(SlashCmdList) == "table" and type(SlashCmdList[command]) == "function" then
		SlashCmdList[command]("")
	elseif type(DoEmote) == "function" then
		DoEmote(emote)
	end
end
UI.RunCommand = RunCommand

local function CreateBar()
	if frame then
		return frame
	end
	frame = CreateFrame("Frame", FRAME_NAME, UIParent)
	frame:SetSize(BAR_W, BAR_H)
	frame:EnableMouse(true)
	frame:SetMovable(true)
	frame:SetToplevel(true)
	frame:SetClampedToScreen(true)

	local bg = frame:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(frame)
	bg:SetColorTexture(0.055, 0.051, 0.047, 0.92)
	local border = frame:CreateTexture(nil, "BORDER")
	border:SetAllPoints(frame)
	border:SetColorTexture(0.45, 0.34, 0.16, 0.85)
	local inset = frame:CreateTexture(nil, "ARTWORK")
	inset:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
	inset:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -1, 1)
	inset:SetColorTexture(0.086, 0.078, 0.071, 1)

	local handle = CreateFrame("Frame", nil, frame)
	handle:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
	handle:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -1, -1)
	handle:SetHeight(16)
	handle:RegisterForDrag("LeftButton")
	handle:SetScript("OnDragStart", function()
		if not InCombatLockdown or not InCombatLockdown() then
			frame:StartMoving()
		end
	end)
	handle:SetScript("OnDragStop", function()
		frame:StopMovingOrSizing()
		SavePosition()
	end)
	local strip = handle:CreateTexture(nil, "BACKGROUND")
	strip:SetAllPoints(handle)
	strip:SetColorTexture(0.22, 0.16, 0.08, 0.9)
	local title = handle:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	title:SetPoint("CENTER", handle, "CENTER", 0, 0)
	title:SetText("Quick Actions")
	title:SetTextColor(unpack(GOLD))
	frame.handle = handle

	local specs = {
		{ label = "Reload UI", command = "RELOAD", emote = nil },
		{ label = "Sit", command = "SIT", emote = "SIT" },
		{ label = "Sleep", command = "SLEEP", emote = "SLEEP" },
	}
	frame.buttons = {}
	for index, spec in ipairs(specs) do
		local button = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
		button:SetSize(BUTTON_W, BUTTON_H)
		button:SetText(spec.label)
		local fontString = type(button.GetFontString) == "function" and button:GetFontString() or nil
		if fontString then
			fontString:SetTextColor(unpack(GOLD))
		end
		button:SetPoint("BOTTOM", frame, "BOTTOM",
			(index - 2) * (BUTTON_W + BUTTON_GAP), 6)
		button:SetScript("OnClick", function()
			RunCommand(spec.command, spec.emote)
		end)
		frame.buttons[index] = button
	end
	RestorePosition()
	frame:SetShown(enabled)
	return frame
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self, event)
	if event == "PLAYER_LOGIN" then
		LoadDB()
		CreateBar()
		self:UnregisterEvent("PLAYER_LOGIN")
	end
end)

function UI.GetWidgets()
	return frame
end

function UI.SetEnabled(value)
	enabled = value and true or false
	if enabled then
		CreateBar()
		RestorePosition()
		frame:Show()
	elseif frame then
		frame:Hide()
	end
end

function UI.IsEnabled()
	return enabled
end

return UI
