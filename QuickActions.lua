-- SuppleForever - QuickActions.lua
-- Three independent, movable native red/yellow buttons for /reload, /sit and
-- /sleep. Each button keeps its own position per character.
local _, root = ...
local UI = {}
root.QuickActions = UI

local GOLD = { 1, 0.82, 0, 1 }
local BUTTON_W, BUTTON_H = 92, 24

local SPECS = {
	{ key = "reload", name = "SuppleQuickActionReloadButton", label = "Reload UI", command = "RELOAD", emote = nil, x = -380, y = -240 },
	{ key = "sit", name = "SuppleQuickActionSitButton", label = "Sit", command = "SIT", emote = "SIT", x = -380, y = -270 },
	{ key = "sleep", name = "SuppleQuickActionSleepButton", label = "Sleep", command = "SLEEP", emote = "SLEEP", x = -380, y = -300 },
}

local db
local enabled = true
local buttons = {}

local function LoadDB()
	if type(SuppleQuickActionsDB) ~= "table" then
		SuppleQuickActionsDB = {}
	end
	db = SuppleQuickActionsDB
	if type(db.positions) ~= "table" then
		db.positions = {}
	end
end
LoadDB()
UI.LoadDB = LoadDB
UI.GetDB = function() return db end

local function SavePosition(key, button)
	local point, relativeTo, relativePoint, x, y = button:GetPoint(1)
	if type(point) ~= "string" or type(x) ~= "number" or type(y) ~= "number" then
		return
	end
	db.positions[key] = {
		point = point,
		relativeTo = relativeTo and relativeTo:GetName() or "UIParent",
		relativePoint = relativePoint or point,
		x = x,
		y = y,
	}
end

local function RestorePosition(key, button, spec)
	local saved = db.positions[key]
	button:ClearAllPoints()
	if type(saved) == "table" then
		local parent = _G[saved.relativeTo] or UIParent
		button:SetPoint(saved.point or "CENTER", parent, saved.relativePoint or "CENTER", saved.x, saved.y)
	else
		button:SetPoint("CENTER", UIParent, "CENTER", spec.x, spec.y)
	end
	button:SetClampedToScreen(true)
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

local function CreateButtons()
	for _, spec in ipairs(SPECS) do
		if buttons[spec.key] then
			RestorePosition(spec.key, buttons[spec.key], spec)
		else
			local button = CreateFrame("Button", spec.name, UIParent, "UIPanelButtonTemplate")
			button:SetSize(BUTTON_W, BUTTON_H)
			button:SetText(spec.label)
			local fontString = type(button.GetFontString) == "function" and button:GetFontString() or nil
			if fontString then
				fontString:SetTextColor(unpack(GOLD))
			end
			button:SetMovable(true)
			button:EnableMouse(true)
			button:SetToplevel(true)
			-- Explicit mouse-down / move / mouse-up dragging: does not depend
			-- on RegisterForDrag or OnDragStart, which did not fire in Forever.
			button:SetScript("OnMouseDown", function(self, mouseButton)
				if mouseButton ~= "LeftButton" or InCombatLockdown and InCombatLockdown() then
					return
				end
				local x, y = GetCursorPosition()
				self._dragStartX, self._dragStartY = x, y
				self._dragging = false
			end)
			button:SetScript("OnUpdate", function(self)
				if not self._dragStartX or self._dragging then
					return
				end
				local x, y = GetCursorPosition()
				if math.abs(x - self._dragStartX) > 3 or math.abs(y - self._dragStartY) > 3 then
					self._dragging = true
					self:StartMoving()
				end
			end)
			button:SetScript("OnMouseUp", function(self, mouseButton)
				if mouseButton ~= "LeftButton" then
					return
				end
				if self._dragging then
					self:StopMovingOrSizing()
					SavePosition(spec.key, self)
				end
				self._dragStartX, self._dragStartY, self._dragging = nil, nil, false
			end)
			button:SetScript("OnClick", function()
				RunCommand(spec.command, spec.emote)
			end)
			buttons[spec.key] = button
			RestorePosition(spec.key, button, spec)
		end
		buttons[spec.key]:SetShown(enabled)
	end
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self, event)
	if event == "PLAYER_LOGIN" then
		LoadDB()
		CreateButtons()
		self:UnregisterEvent("PLAYER_LOGIN")
	end
end)

function UI.GetButtons()
	return buttons
end

function UI.SetEnabled(value)
	enabled = value and true or false
	if enabled then
		CreateButtons()
	else
		for _, button in pairs(buttons) do
			button:Hide()
		end
	end
end

function UI.IsEnabled()
	return enabled
end

return UI
