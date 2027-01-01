-- Tests for QuickActions.lua: three independent movable red/yellow buttons
-- triggering /reload, /sit and /sleep.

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

T.test("creates three independent native red/yellow buttons triggering /reload, /sit and /sleep", function()
	local world, ns = Setup()
	T.isNil(_G.SuppleQuickActionsFrame, "no container frame")
	local buttons = ns.QuickActions.GetButtons()
	local expected = {
		{ key = "reload", label = "Reload UI" },
		{ key = "sit", label = "Sit" },
		{ key = "sleep", label = "Sleep" },
	}
	for _, spec in ipairs(expected) do
		local button = buttons[spec.key]
		T.isTrue(button ~= nil, spec.key .. " button exists")
		T.equal(button:GetParent(), _G.UIParent, "parented directly to UIParent")
		T.equal(button._template, "UIPanelButtonTemplate", "native red button")
		T.equal(button:GetText(), spec.label)
		local color = button:GetFontString():GetTextColor()
		T.deepEqual({ color[1], color[2], color[3] }, { 1, 0.82, 0 }, "yellow text")
		T.isTrue(button:IsMovable(), "individually movable")
		T.isTrue(button:IsMouseEnabled())
	end

	buttons.reload:Click()
	T.equal(world.reloaded, 1, "Reload UI runs /reload")
	buttons.sit:Click()
	buttons.sleep:Click()
	T.deepEqual(world.emotes, { "SIT", "SLEEP" }, "Sit and Sleep trigger their emotes")
end)

T.test("each button stores and restores its own position", function()
	local world, ns = Setup({
		quickDB = {
			positions = {
				reload = { point = "CENTER", relativeTo = "UIParent", relativePoint = "CENTER", x = -200, y = -120 },
			},
		},
	})
	local buttons = ns.QuickActions.GetButtons()
	local _, _, _, rx, ry = buttons.reload:GetPoint(1)
	T.equal(rx, -200)
	T.equal(ry, -120)
	local _, _, _, sx, sy = buttons.sit:GetPoint(1)
	T.equal(sx, -380, "Sit uses its own default")
	T.equal(sy, -270)

	world.cursorX, world.cursorY = 500, 500
	buttons.sleep:_invoke("OnMouseDown", buttons.sleep, "LeftButton")
	world.cursorX, world.cursorY = 650, 590
	buttons.sleep:SetPoint("CENTER", _G.UIParent, "CENTER", 150, 90)
	buttons.sleep:_invoke("OnUpdate", buttons.sleep)
	T.isTrue(buttons.sleep:IsMoving(), "button started moving after cursor moved")
	buttons.sleep:_invoke("OnMouseUp", buttons.sleep, "LeftButton")
	T.isFalse(buttons.sleep:IsMoving(), "button stopped moving on mouse up")
	T.equal(_G.SuppleQuickActionsDB.positions.sleep.x, 150)
	T.equal(_G.SuppleQuickActionsDB.positions.sleep.y, 90)
	T.equal(_G.SuppleQuickActionsDB.positions.reload.x, -200, "other buttons untouched")

	-- A plain click does not start a drag and still triggers its command.
	buttons.reload:Click()
	T.equal(world.reloaded, 1, "clicking the button still works")
	T.isFalse(buttons.reload:IsMoving())
end)

T.test("settings toggle hides and restores all three buttons", function()
	local world, ns = Setup()
	local byLabel = {}
	for _, entry in ipairs(world.settingsUI.checkboxes) do
		byLabel[entry.setting.label] = entry.setting
	end
	byLabel["Quick action buttons"].setValue(false)
	for _, button in pairs(ns.QuickActions.GetButtons()) do
		T.isFalse(button:IsShown())
	end
	byLabel["Quick action buttons"].setValue(true)
	for _, button in pairs(ns.QuickActions.GetButtons()) do
		T.isTrue(button:IsShown())
	end
end)
