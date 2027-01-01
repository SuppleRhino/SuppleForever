-- Integration tests for BagMarkers_UI.lua and BagPositioning.lua against the
-- fake bag and merchant APIs.

local T, root = ...
local Fake = dofile(root .. "/tests/fake_wow.lua")

local FILES = {
	"Stonks_Engine.lua", "Crafter_Core.lua", "Crafter_UI.lua",
	"Stonks_Core.lua", "Stonks_Recipes.lua", "Stonks_Scanner.lua",
	"Stonks_UI.lua", "Talents_Core.lua", "Talents_UI.lua",
	"QuestSparkles_Core.lua", "QuestSparkles_UI.lua",
	"BagMarkers_Core.lua", "BagMarkers_UI.lua", "BagPositioning.lua",
	"Options.lua", "Bridge.lua",
}

local function Setup(opts)
	opts = opts or {}
	local world = Fake.New(opts)
	_G.SuppleStonksDB = {}
	_G.SuppleBagsDB = opts.bagsDB or nil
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

local function Button(world, bag, slot)
	local frame = world.ContainerFrameContainer
		and world.ContainerFrameContainer.ContainerFrames[bag + 1]
	return frame and frame.Items[slot] or nil
end

local function Hover(world, bag, slot)
	local button = Button(world, bag, slot)
	button:_invoke("OnEnter", button)
end

local function CtrlClick(world, bag, slot)
	Hover(world, bag, slot)
	local owner = _G.SuppleBagCycleButton
	T.isTrue(owner ~= nil, "secure cycle button exists")
	_G.SuppleBagCycleButton:_invoke("OnClick", _G.SuppleBagCycleButton, "LeftButton")
end

local function MakeBags()
	return {
		bagSlots = { [0] = 4 },
		bagItems = {
			[0] = {
				[1] = { itemID = 1001, name = "Broken Blade", price = 12 },
				[2] = { itemID = 1002, name = "Copper Ore", price = 50 },
				[3] = { itemID = 1003, name = "Linen Cloth", price = 20 },
				[4] = { itemID = 1004, name = "Quest Token", price = 1, isQuestItem = true },
			},
		},
		bagGUIDs = {
			["0:1"] = "Item-1", ["0:2"] = "Item-2",
			["0:3"] = "Item-3", ["0:4"] = "Item-4",
		},
	}
end

T.suite("Bag markers UI")

T.test("Ctrl+click cycles junk, auction and crafting with native icons", function()
	local opts = MakeBags()
	local world, ns = Setup(opts)
	local button = Button(world, 0, 1)
	T.isTrue(button ~= nil)
	local overlay = button.SuppleBagMarker
	T.isTrue(overlay ~= nil, "overlay created on bag button")

	CtrlClick(world, 0, 1)
	T.equal(_G.SuppleBagsDB.marks["Item-1"], "junk")
	T.isTrue(overlay.grey:IsShown(), "junk grey overlay")
	T.isTrue(overlay.line:IsShown(), "junk diagonal strike")
	T.isFalse(overlay.icon:IsShown())
	T.equal(#world.buttonClicks, 0, "normal click handler was not used")
	T.equal(#world.usedItems, 0, "item was not moved or used")

	CtrlClick(world, 0, 1)
	T.equal(_G.SuppleBagsDB.marks["Item-1"], "auction")
	T.isFalse(overlay.grey:IsShown())
	T.equal(overlay.icon:GetTexture(), "Interface\\Icons\\inv_misc_coin_01", "auction coin icon")
	T.isTrue(overlay.icon:IsShown())

	CtrlClick(world, 0, 1)
	T.equal(_G.SuppleBagsDB.marks["Item-1"], "crafting")
	T.equal(overlay.icon:GetTexture(), "Interface\\Icons\\Trade_BlackSmithing", "crafting anvil icon")

	CtrlClick(world, 0, 1)
	T.equal(_G.SuppleBagsDB.marks["Item-1"], nil, "cycles back to unmarked")
	T.isFalse(overlay.icon:IsShown(), "marker cleared")

	local binding = nil
	for _, entry in pairs(world.overrideBindings) do
		binding = entry
	end
	T.isTrue(binding ~= nil, "CTRL-BUTTON1 secure override binding installed")
	T.equal(binding.key, "CTRL-BUTTON1")
	T.equal(binding.buttonName, "SuppleBagCycleButton")

	button:_invoke("OnLeave", button)
	_G.ContainerFrameItemButtonMixin.OnClick(button, "LeftButton")
	T.equal(#world.usedItems, 1, "ordinary left-click still works")
end)

T.test("auto-sells only junk at a merchant and protects favourites and quest items", function()
	local opts = MakeBags()
	opts.bagsDB = {
		marks = {
			["Item-1"] = "junk",
			["Item-2"] = "auction",
			["Item-3"] = "crafting",
			["Item-4"] = "junk",
		},
		autoSell = true,
	}
	local world, ns = Setup(opts)
	-- A native favourite is locked while the merchant is open.
	world.bagItems[0][2].isLocked = true
	_G.MerchantFrame:Show()
	Fake.FireEvent(world, "MERCHANT_SHOW")
	for _ = 1, 10 do
		local before = #world.usedItems
		Fake.RunTimers(world)
		if #world.usedItems == before then break end
	end
	T.equal(#world.usedItems, 1, "only the safe junk stack was sold")
	T.equal(world.usedItems[1].bag, 0)
	T.equal(world.usedItems[1].slot, 1)
	T.isTrue(world.bagItems[0][1] == nil, "junk sold")
	T.isTrue(world.bagItems[0][2] ~= nil, "locked favourite kept")
	T.isTrue(world.bagItems[0][3] ~= nil, "crafting marker not sold")
	T.isTrue(world.bagItems[0][4] ~= nil, "quest item not sold")

	_G.SlashCmdList["SUPPLEBAGMARKERS"]("autosell off")
	T.isFalse(_G.SuppleBagsDB.autoSell)
	_G.SlashCmdList["SUPPLEBAGMARKERS"]("settings")
	T.equal(world.settingsUI.openedCategory, 1, "/jm settings opens SuppleForever options")
end)

T.test("settings toggle disables marking and selling", function()
	local opts = MakeBags()
	local world, ns = Setup(opts)
	local byLabel = {}
	for _, entry in ipairs(world.settingsUI.checkboxes) do
		byLabel[entry.setting.label] = entry.setting
	end
	byLabel["Bag item markers"].setValue(false)
	local overlay = Button(world, 0, 1).SuppleBagMarker
	T.isFalse(overlay:IsShown(), "overlay hidden")
	byLabel["Bag item markers"].setValue(true)
	CtrlClick(world, 0, 1)
	T.equal(_G.SuppleBagsDB.marks["Item-1"], "junk", "re-enabled")
end)

T.test("bag drag handle saves, restores and resets positions", function()
	local opts = MakeBags()
	local world, ns = Setup(opts)
	local frame = _G.ContainerFrame1
	local handle = frame.SuppleBagHandle
	T.isTrue(handle ~= nil, "drag handle created")
	local controls = frame.SuppleBagControls
	T.isTrue(controls ~= nil, "lock/reset controls created")
	T.equal(controls.lock:GetText(), "Lock", "unlocked by default")
	T.isTrue(handle:IsMouseEnabled(), "drag handle active when unlocked")

	handle:_invoke("OnDragStart", handle)
	frame:SetPoint("BOTTOMRIGHT", _G.UIParent, "BOTTOMRIGHT", -40, 120)
	handle:_invoke("OnDragStop", handle)
	T.equal(_G.SuppleBagsDB.positions.ContainerFrame1.x, -40)
	T.equal(_G.SuppleBagsDB.positions.ContainerFrame1.y, 120)

	frame:ClearAllPoints()
	Fake.FireEvent(world, "BAG_UPDATE_DELAYED")
	local _, _, _, x, y = frame:GetPoint(1)
	T.equal(x, -40, "position restored")
	T.equal(y, 120)

	controls.lock:Click()
	T.equal(controls.lock:GetText(), "Free", "locked")
	T.isFalse(handle:IsMouseEnabled(), "drag handle disabled when locked")
	controls.lock:Click()
	T.equal(controls.lock:GetText(), "Lock", "unlocked again")

	controls.reset:Click()
	T.equal(next(_G.SuppleBagsDB.positions), nil, "reset clears saved positions")
	T.isTrue(world.anchorsUpdated > 0, "default anchors reapplied")
end)
