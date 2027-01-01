-- Tests for QuickActions.lua: red/yellow Reload UI, Sit and Sleep buttons,
-- movable bar with saved position and settings toggle.

local T, root = ...
local Fake = dofile(root .. "/tests/fake_wow.lua")

local FILES = {
	"Stonks_Engine.lua", "Crafter_Core.lua", "Crafter_UI.lua",
	"Stonks_Core.lua", "Stonks_Recipes.lua", "Stonks_Scanner.lua",
	"Stonks_UI.lua", "Talents_Core.lua", "Talents_UI.lua",
	"QuestSparkles_Core.lua", "QuestSparkles_UI.lua",
	"BagMarkers_Core.lua", "BagMarkers_UI.lua",
	"QuickActions.lua", "Options.lua", "Bridge.lua",
}

local function Setup(opts)
	opts = opts or {}
	local world = Fake.New(opts)
	_G.SuppleStonksDB = {}
	_G.SuppleBagsDB = opts.bagsDB or nil
	_G.SuppleQuickActionsDB = opts.quickDB or nil
	Fake.InstallProfessions(world)
	Fake.InstallPlayerSpells(world)
	Fake.InstallBags(world, opts)
	local ns = {}
	for _, file in ipairs(FILES) do
		local chunk = assert(loadfile(root .. "/" .. file), "missing " .. file)
		chunk("SuppleForever", ns)
	end
	Fake.FireEvent(world, "ADDON_LOADED", "SuppleForever")
	Fake.FireEvent(world, "ADDON_LOADED", "Blizzard_PlayerSpells")
	Fake.FireEvent(world, "PLAYER_LOGIN")
	return world, ns
end

T.suite("Quick Actions")

T.test("creates three native red buttons with yellow text triggering /reload, /sit and /sleep", function()
	local world, ns = Setup()
	local bar = _G.SuppleQuickActionsFrame
	T.isTrue(bar ~= nil, "bar created")
	T.isTrue(bar:IsShown(), "visible by default")
	T.isTrue(bar:IsMovable())
	T.isTrue(bar:IsMouseEnabled())
	T.equal(#bar.buttons, 3)
	local labels = {}
	for _, button in ipairs(bar.buttons) do
		T.equal(button._template, "UIPanelButtonTemplate", "native red button")
		local color = button:GetFontString():GetTextColor()
		T.deepEqual({ color[1], color[2], color[3] }, { 1, 0.82, 0 }, "yellow text")
		labels[#labels + 1] = button:GetText()
	end
	T.deepEqual(labels, { "Reload UI", "Sit", "Sleep" })

	bar.buttons[1]:Click()
	T.equal(world.reloaded, 1, "Reload UI runs /reload")
	bar.buttons[2]:Click()
	bar.buttons[3]:Click()
	T.deepEqual(world.emotes, { "SIT", "SLEEP" }, "Sit and Sleep trigger their emotes")
end)

T.test("bar can be dragged and its position survives a reload", function()
	local world, ns = Setup({ quickDB = { x = -200, y = -120 } })
	local bar = _G.SuppleQuickActionsFrame
	local _, _, _, startX, startY = bar:GetPoint(1)
	T.equal(startX, -200)
	T.equal(startY, -120)

	local handle = bar.handle
	handle:_invoke("OnDragStart", handle)
	bar:SetPoint("CENTER", _G.UIParent, "CENTER", 150, 90)
	handle:_invoke("OnDragStop", handle)
	T.equal(_G.SuppleQuickActionsDB.x, 150)
	T.equal(_G.SuppleQuickActionsDB.y, 90)
end)

T.test("settings toggle hides and restores the bar", function()
	local world, ns = Setup()
	local byLabel = {}
	for _, entry in ipairs(world.settingsUI.checkboxes) do
		byLabel[entry.setting.label] = entry.setting
	end
	byLabel["Quick action buttons"].setValue(false)
	T.isFalse(_G.SuppleQuickActionsFrame:IsShown())
	byLabel["Quick action buttons"].setValue(true)
	T.isTrue(_G.SuppleQuickActionsFrame:IsShown())
end)
