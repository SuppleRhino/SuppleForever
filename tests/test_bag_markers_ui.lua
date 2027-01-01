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
	"QuickActions.lua", "Options.lua", "Bridge.lua",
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

local function SpaceMark(world)
	world.now = (world.now or 0) + 1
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

T.test("fake bag frames match Forever's EnumerateItems() index, button iterator", function()
	local world, ns = Setup(MakeBags())
	local seen = 0
	for _, button in _G.ContainerFrame1:EnumerateItems() do
		T.equal(type(button), "table", "second iterator value is the ItemButton")
		T.isTrue(type(button.GetBagID) == "function" and type(button.GetID) == "function")
		seen = seen + 1
	end
	T.equal(seen, 4)
end)

T.test("hidden uninitialised bag frames do not break bag refresh", function()
	local world, ns = Setup(MakeBags())
	local hidden = _G.ContainerFrame7
	hidden:Hide()
	hidden.Items = nil
	hidden.EnumerateItems = function(self)
		return ipairs(self.Items)
	end
	ns.BagMarkers.UI.RefreshBags()
	Hover(world, 0, 1)
	SpaceMark(world)
	T.equal(_G.SuppleBagsDB.marks["Item-1"], "junk", "refresh and marking survive hidden frames")
end)

T.test("stale modifier-only key resets to SPACE on load", function()
	local world, ns = Setup({
		bagsDB = { key = "ALT", marks = {} },
	})
	T.equal(_G.SuppleBagsDB.key, "SPACE", "bare modifier key reset to SPACE")
	_G.SlashCmdList["SUPPLEBAGMARKERS"]("key ALT")
	T.equal(_G.SuppleBagsDB.key, "SPACE", "/jm key ALT rejected")
end)

T.test("hover + SPACE cycles junk, auction and crafting with native icons", function()
	local opts = MakeBags()
	local world, ns = Setup(opts)
	local button = Button(world, 0, 1)
	T.isTrue(button ~= nil)
	local overlay = button.SuppleBagMarker
	T.isTrue(overlay ~= nil, "overlay created on bag button")

	Hover(world, 0, 1)
	SpaceMark(world)
	T.equal(_G.SuppleBagsDB.marks["Item-1"], "junk")
	T.isTrue(overlay.grey:IsShown(), "junk grey overlay")
	T.isTrue(overlay.line:IsShown(), "junk diagonal strike")
	T.isFalse(overlay.icon:IsShown())
	T.equal(#world.buttonClicks, 0, "normal click handler was not used")
	T.equal(#world.usedItems, 0, "item was not moved or used")

	Hover(world, 0, 1)
	SpaceMark(world)
	T.equal(_G.SuppleBagsDB.marks["Item-1"], "auction")
	T.isFalse(overlay.grey:IsShown())
	T.equal(overlay.icon:GetTexture(), "Interface\\Icons\\inv_misc_coin_01", "auction coin icon")
	T.isTrue(overlay.icon:IsShown())

	Hover(world, 0, 1)
	SpaceMark(world)
	T.equal(_G.SuppleBagsDB.marks["Item-1"], "crafting")
	T.equal(overlay.icon:GetTexture(), "Interface\\Icons\\Trade_BlackSmithing", "crafting anvil icon")

	Hover(world, 0, 1)
	SpaceMark(world)
	T.equal(_G.SuppleBagsDB.marks["Item-1"], nil, "cycles back to unmarked")
	T.isFalse(overlay.icon:IsShown(), "marker cleared")

	local binding = nil
	for _, entry in pairs(world.overrideBindings) do
		binding = entry
	end
	T.isTrue(binding ~= nil, "SPACE secure override binding installed")
	T.equal(binding.key, "SPACE")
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
	Hover(world, 0, 1)
	SpaceMark(world)
	T.equal(_G.SuppleBagsDB.marks["Item-1"], "junk", "re-enabled")
end)

T.test("bag title handle uses explicit mouse drag and restores saved position", function()
	local world, ns = Setup(MakeBags())
	local frame = _G.ContainerFrame1
	local handle = frame.SuppleBagHandle
	T.isTrue(handle ~= nil, "drag handle created")
	local controls = frame.SuppleBagControls
	T.isTrue(controls ~= nil, "lock/reset controls created")
	T.equal(controls.lock:GetText(), "Lock", "unlocked by default")
	T.isTrue(handle:IsMouseEnabled())

	world.cursorX, world.cursorY = 400, 400
	handle:_invoke("OnMouseDown", handle, "LeftButton")
	world.cursorX, world.cursorY = 450, 430
	frame:SetPoint("BOTTOMRIGHT", _G.UIParent, "BOTTOMRIGHT", -40, 120)
	handle:_invoke("OnUpdate", handle)
	T.isTrue(frame:IsMoving(), "bag started moving on cursor move")
	handle:_invoke("OnMouseUp", handle, "LeftButton")
	T.isFalse(frame:IsMoving())
	T.equal(_G.SuppleBagsDB.positions.ContainerFrame1.x, -40)
	T.equal(_G.SuppleBagsDB.positions.ContainerFrame1.y, 120)

	-- Blizzard anchor updates must not snap the bag back while dragging.
	frame:ClearAllPoints()
	world.cursorX, world.cursorY = 400, 400
	handle:_invoke("OnMouseDown", handle, "LeftButton")
	world.cursorX, world.cursorY = 460, 440
	handle:_invoke("OnUpdate", handle)
	Fake.FireEvent(world, "BAG_UPDATE_DELAYED")
	local _, _, _, x, y = frame:GetPoint(1)
	T.isTrue(x == nil, "no snap-back while dragging")
	handle:_invoke("OnMouseUp", handle, "LeftButton")
	Fake.FireEvent(world, "BAG_UPDATE_DELAYED")
	local _, _, _, rx, ry = frame:GetPoint(1)
	T.equal(rx, -40, "position restored after drag")
	T.equal(ry, 120)

	controls.lock:Click()
	T.equal(controls.lock:GetText(), "Free", "locked")
	T.isFalse(handle:IsMouseEnabled(), "drag disabled when locked")
	controls.lock:Click()
	T.equal(controls.lock:GetText(), "Lock", "unlocked again")
	controls.reset:Click()
	T.equal(next(_G.SuppleBagsDB.positions), nil, "reset clears saved positions")
end)

T.test("/jm key switches the hover binding key", function()
	local world, ns = Setup(MakeBags())
	Hover(world, 0, 1)
	_G.SlashCmdList["SUPPLEBAGMARKERS"]("key CTRL-G")
	T.equal(_G.SuppleBagsDB.key, "CTRL-G")
	local binding = nil
	for _, entry in pairs(world.overrideBindings) do
		binding = entry
	end
	T.equal(binding.key, "CTRL-G", "modifier switch updates secure binding")
	Hover(world, 0, 1)
	SpaceMark(world)
	T.equal(_G.SuppleBagsDB.marks["Item-1"], "junk", "cycling still works on the new key")
end)

T.test("identity falls back to the secure bagid attribute for combined bags", function()
	local world, ns = Setup(MakeBags())
	local button = Button(world, 0, 1)
	-- Simulate Forever's combined bag: GetBagID/GetID are unreliable.
	button.GetBagID = function() return nil end
	button.bagID = nil
	button.GetAttribute = function(self, name)
		if name == "bagid" then return 0 end
	end
	-- RefreshBags must still resolve the slot through the attribute fallback.
	ns.BagMarkers.UI.RefreshBags()
	T.isTrue(button.SuppleBagMarker ~= nil, "overlay created via attribute fallback")
end)

T.test("backpack tag buttons arm direct click-to-tag without any keybind", function()
	local world, ns = Setup(MakeBags())
	world.keepItemsOnUse = true
	local holder = _G.ContainerFrame1.SuppleTagButtons
	T.isTrue(holder ~= nil, "tag buttons created on backpack title bar")
	T.isTrue(holder.buttons.junk ~= nil)
	T.equal(holder.buttons.auction.icon:GetTexture(), "Interface\\Icons\\inv_misc_coin_01")
	T.equal(holder.buttons.crafting.icon:GetTexture(), "Interface\\Icons\\Trade_BlackSmithing")

	local function DirectClick(bag, slot)
		local b = Button(world, bag, slot)
		world.now = (world.now or 0) + 1
		b:_invoke("OnMouseDown", b, "LeftButton")
		b:_invoke("OnClick", b, "LeftButton")
	end

	holder.buttons.auction:Click()
	T.equal(ns.BagMarkers.UI.GetPendingTag(), "auction", "auction tag armed")
	DirectClick(0, 1)
	T.equal(_G.SuppleBagsDB.marks["Item-1"], "auction")
	T.isNil(ns.BagMarkers.UI.GetPendingTag(), "tag mode ends after one item")
	T.equal(Button(world, 0, 1).SuppleBagMarker.icon:GetTexture(),
		"Interface\\Icons\\inv_misc_coin_01", "coin marker shown")

	holder.buttons.junk:Click()
	DirectClick(0, 2)
	T.equal(_G.SuppleBagsDB.marks["Item-2"], "junk")
	T.isTrue(Button(world, 0, 2).SuppleBagMarker.line:IsShown(), "junk strike shown")

	holder.buttons.crafting:Click()
	DirectClick(0, 3)
	T.equal(_G.SuppleBagsDB.marks["Item-3"], "crafting")
	T.equal(Button(world, 0, 3).SuppleBagMarker.icon:GetTexture(),
		"Interface\\Icons\\Trade_BlackSmithing", "anvil marker shown")

	Fake.WithPrintCapture(world, function()
		_G.SlashCmdList["SUPPLEBAGMARKERS"]("debug")
	end)
	local output = table.concat(world.prints, "\n")
	T.contains(output, "bag debug:")
	T.contains(output, "ContainerFrameCombinedBags")
	T.contains(output, "buttons=")
	T.contains(output, "withItem=")
end)
