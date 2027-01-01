-- SuppleForever - BagMarkers_UI.lua
-- Ctrl+click bag items to cycle Junk / Auction / Crafting markers, overlay
-- native icons on those slots, and auto-sell only Junk at merchants while
-- leaving favourites and protected items alone.
--
-- Two ways to tag:
--  1. Click one of the three small tag buttons on the backpack title bar,
--     then click a bag item to apply that tag directly (no keybind).
--  2. Hover a bag item and press the mark key (default SPACE, change with
--     /mark key <KEY>) to cycle tags.
-- Both use HookScript on the bag item buttons' mouse-down/click events,
-- registered from container:EnumerateItems() as bags open.
local _, root = ...
local BagMarkers = root.BagMarkers or {}
local Core = assert(BagMarkers.Core, "BagMarkers_Core.lua must load first")
local UI = {}
BagMarkers.UI = UI

local JUNK_GREY = { 0.25, 0.25, 0.25, 0.3 }
local GOLD = { 1, 0.82, 0, 1 }
local MARKER_SIZE = 14
local REFRESH_INTERVAL = 0.15
local projection = {}

local db
local enabled = true
local installed = false
local merchantOpen = false
local ticker = nil
local sale = nil
local bindingOwner, cycleButton, hoveredButton, refreshTicker
local loginSeen = false
local registeredButtons = setmetatable({}, { __mode = "k" })
local lastCycle = {}
local CycleMark, RefreshBags, GetKeyForSlot, UpdateProjection

local function ModifierHeld()
	if not enabled or InCombatLockdown and InCombatLockdown() then
		return false
	end
	if db.key == "CTRL" then
		return IsControlKeyDown and IsControlKeyDown() == true
	end
	return IsAltKeyDown and IsAltKeyDown() == true
end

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
	if type(db.marks) ~= "table" then
		db.marks = {}
	end
	if db.autoSell == nil then
		db.autoSell = true
	end
	if type(db.key) ~= "string" or db.key == ""
		or db.key == "ALT" or db.key == "CTRL" then
		-- "ALT"/"CTRL" alone are bare modifiers, invalid for
		-- SetOverrideBindingClick; stale values from older builds reset here.
		db.key = "SPACE"
	end
end
LoadDB()
UI.LoadDB = LoadDB
UI.GetDB = function() return db end

local function CountMarks()
	local count = 0
	for _ in pairs(db.marks) do
		count = count + 1
	end
	return count
end

local function Containers()
	local list = {}
	local combined = _G.ContainerFrameCombinedBags
	if type(combined) == "table" then
		list[#list + 1] = combined
	end
	local count = NUM_CONTAINER_FRAMES or NUM_BAG_SLOTS or 6
	for index = 1, count do
		local frame = _G["ContainerFrame" .. index]
		if type(frame) == "table" then
			list[#list + 1] = frame
		end
	end
	return list
end
UI.GetContainers = Containers

-- Pure bag data iteration (JunkMarker-style): works with the bags closed,
-- unlike button enumeration, which only sees open bags.
local function ForEachBagItem(callback)
	local bagLimit = NUM_BAG_SLOTS or 4
	for bag = 0, bagLimit do
		local numSlots = type(C_Container) == "table" and C_Container.GetContainerNumSlots
			and SafeCall(C_Container.GetContainerNumSlots, bag) or 0
		for slot = numSlots, 1, -1 do
			local info, key = GetKeyForSlot(bag, slot)
			if info and key then
				callback(bag, slot, info, key)
			end
		end
	end
end
UI.ForEachBagItem = ForEachBagItem

local function EachButton(callback, shownOnly)
	for _, container in ipairs(Containers()) do
		-- JunkMarker only enumerates shown bags; hidden frames may not have
		-- initialised Items yet and ipairs(nil) would kill the refresh ticker.
		if not shownOnly or container:IsShown() then
			if type(container.EnumerateItems) == "function" then
				local ok, iter, state, initial = pcall(container.EnumerateItems, container)
				if ok and type(iter) == "function" then
					for _, button in iter, state, initial do
						if type(button) == "table" then
							callback(button)
						end
					end
				end
			elseif type(container.Items) == "table" then
				for _, button in ipairs(container.Items) do
					callback(button)
				end
			end
		end
	end
end

GetKeyForSlot = function(bag, slot)
	local info = type(C_Container) == "table" and C_Container.GetContainerItemInfo
		and SafeCall(C_Container.GetContainerItemInfo, bag, slot) or nil
	if type(info) ~= "table" or not info.itemID then
		return nil
	end
	local location = ItemLocation and SafeCall(function()
				return ItemLocation:CreateFromBagAndSlot(bag, slot)
			end) or nil
	local guid = location and C_Item and SafeCall(C_Item.GetItemGUID, location) or nil
	if type(guid) ~= "string" or guid == "" then
		-- Forever can withhold item GUIDs from addons; fall back to a
		-- per-character bag:slot key so tagging still works.
		guid = "bag:" .. bag .. ":" .. slot
	end
	return info, guid
end

local function GetIdentity(button)
	if type(button) ~= "table" then
		return nil
	end
	-- Forever's ContainerFrameItemButtonMixin:SetBagID only sets a secure
	-- attribute, and the combined bag frame itself has no bag ID, so
	-- GetBagID()/GetID() are not reliable there. Try every source and keep
	-- the first candidate whose slot actually holds an item.
	local slot
	if button.GetID then
		slot = SafeCall(button.GetID, button)
	end
	if type(slot) ~= "number" and button.GetAttribute then
		slot = SafeCall(button.GetAttribute, button, "slotid")
	end
	if type(slot) ~= "number" or slot < 1 then
		return nil
	end
	-- The bagid attribute is the only per-button truth on the combined bag
	-- frame: GetBagID() falls back to the parent's ID, which is identical for
	-- every pooled button, and fallback bags would make empty slots inherit
	-- the mark of whatever item sits at the same slot index in another bag.
	local attrBag = button.GetAttribute and SafeCall(button.GetAttribute, button, "bagid") or nil
	if attrBag ~= nil then
		local info = type(C_Container) == "table" and C_Container.GetContainerItemInfo
			and SafeCall(C_Container.GetContainerItemInfo, attrBag, slot) or nil
		if type(info) ~= "table" or not info.itemID then
			return nil
		end
		local location = ItemLocation and SafeCall(function()
			return ItemLocation:CreateFromBagAndSlot(attrBag, slot)
		end) or nil
		local guid = location and C_Item and SafeCall(C_Item.GetItemGUID, location) or nil
		if type(guid) ~= "string" or guid == "" then
			-- Forever can withhold item GUIDs from addons; fall back to a
			-- per-character bag:slot key so tagging still works.
			guid = "bag:" .. attrBag .. ":" .. slot
		end
		return attrBag, slot, info, guid, location, guid
	end
	-- Attribute unavailable (should not happen on Forever's bag frames):
	-- legacy fallback, keeping the first candidate whose slot holds an item.
	local candidates, seen = {}, {}
	local function addBag(value)
		if type(value) == "number" and value >= -2
			and value <= (NUM_CONTAINER_FRAMES or 7)
			and not seen[value] then
			seen[value] = true
			candidates[#candidates + 1] = value
		end
	end
	-- The bagid attribute is the only per-button truth on the combined bag
	-- frame: GetBagID() falls back to the parent's ID, which is identical for
	-- every pooled button and used to link whole columns together.
	addBag(SafeCall(button.GetAttribute, button, "bagid"))
	addBag(SafeCall(button.GetBagID, button))
	addBag(button.bagID)
	local parent = button.GetParent and SafeCall(button.GetParent, button) or nil
	if parent then
		addBag(SafeCall(parent.GetID, parent))
	end
	for _, bag in ipairs(candidates) do
		local info = type(C_Container) == "table" and C_Container.GetContainerItemInfo
			and SafeCall(C_Container.GetContainerItemInfo, bag, slot) or nil
		if type(info) == "table" and info.itemID then
			local location = ItemLocation and SafeCall(function()
				return ItemLocation:CreateFromBagAndSlot(bag, slot)
			end) or nil
			local guid = location and C_Item and SafeCall(C_Item.GetItemGUID, location) or nil
			if type(guid) ~= "string" or guid == "" then
				-- Forever can withhold item GUIDs from addons; fall back to a
				-- per-character bag:slot key so tagging still works.
				guid = "bag:" .. bag .. ":" .. slot
			end
			return bag, slot, info, guid, location, guid
		end
	end
	return nil
end

UI.GetIdentity = GetIdentity

local function EnsureOverlay(button)
	local overlay = button.SuppleBagMarker
	if overlay then
		return overlay
	end
	overlay = CreateFrame("Frame", nil, button)
	overlay:SetAllPoints(button)
	overlay:EnableMouse(false)

	local grey = overlay:CreateTexture(nil, "OVERLAY")
	grey:SetAllPoints(button.icon or button.Icon or button)
	grey:SetColorTexture(unpack(JUNK_GREY))
	grey:Hide()

	local line = overlay:CreateLine(nil, "OVERLAY", nil, 2)
	line:SetColorTexture(0.85, 0.85, 0.85, 1)
	line:SetThickness(2)
	line:SetStartPoint("BOTTOMLEFT", button, 3, 3)
	line:SetEndPoint("TOPRIGHT", button, -3, -3)
	line:Hide()

	local icon = overlay:CreateTexture(nil, "OVERLAY", nil, 3)
	icon:SetSize(MARKER_SIZE, MARKER_SIZE)
	icon:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -2, 2)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	icon:Hide()

	overlay.grey = grey
	overlay.line = line
	overlay.icon = icon
	button.SuppleBagMarker = overlay
	return overlay
end

local function UpdateButton(button)
	if not enabled or type(button) ~= "table" then
		return
	end
	local _, _, info, guid, _, key = GetIdentity(button)
	local mark = key and db.marks[key] or nil
	local overlay = guid and EnsureOverlay(button) or button.SuppleBagMarker
	if overlay then
		overlay.grey:SetShown(mark == "junk")
		overlay.line:SetShown(mark == "junk")
		if Core.ICONS[mark] then
			overlay.icon:SetTexture(Core.ICONS[mark])
			overlay.icon:Show()
		else
			overlay.icon:Hide()
		end
	end
	local icon = button.icon or button.Icon
	if icon and type(icon.SetDesaturation) == "function" then
		icon:SetDesaturation(mark == "junk" and 0.3 or (info and info.isLocked and 1 or 0))
	end
end

local function UpdateHoverBinding()
	if not enabled or InCombatLockdown and InCombatLockdown() or not bindingOwner then
		return
	end
	ClearOverrideBindings(bindingOwner)
	if not hoveredButton or not hoveredButton:IsShown() or not hoveredButton:IsMouseOver() then
		return
	end
	if GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus() then
		return
	end
	local _, _, _, _, _, key = GetIdentity(hoveredButton)
	if key then
		pcall(SetOverrideBindingClick, bindingOwner, true, db.key,
			"SuppleBagCycleButton", "LeftButton")
	end
end

local function ApplyTag(guid, category)
	if not guid then
		return
	end
	db.marks[guid] = category
	lastCycle[guid] = GetTime and GetTime() or 0
	RefreshBags()
end

local function RegisterButton(button)
	if not button or registeredButtons[button] then
		return
	end
	registeredButtons[button] = true
	button:HookScript("OnEnter", function(owner)
		hoveredButton = owner
		UpdateButton(owner)
		UpdateHoverBinding()
	end)
	button:HookScript("OnLeave", function(owner)
		if hoveredButton == owner then
			hoveredButton = nil
		end
		UpdateHoverBinding()
	end)
	button:HookScript("OnHide", function(owner)
		if hoveredButton == owner then
			hoveredButton = nil
		end
		UpdateHoverBinding()
	end)
end

RefreshBags = function()
	if not enabled then
		return
	end
	EachButton(function(button)
		RegisterButton(button)
		UpdateButton(button)
	end, true)
	UpdateHoverBinding()
	UpdateProjection()
end
UI.RefreshBags = RefreshBags

-- Projected balance: what your gold becomes after selling everything marked
-- Junk, anchored just left of the bag's money display.
local function FormatMoney(copper)
	if type(GetMoneyString) == "function" then
		return GetMoneyString(copper)
	end
	local gold = floor(copper / 10000)
	local silver = floor((copper % 10000) / 100)
	local part = copper % 100
	return string.format("%dg %ds %dc", gold, silver, part)
end

UpdateProjection = function()
	if not enabled then
		return
	end
	local junkTotal, pending = 0, false
	ForEachBagItem(function(bag, slot, info, key)
		if db.marks[key] == "junk" then
			local price = select(11, C_Item.GetItemInfo(info.hyperlink or info.itemID))
			if type(price) == "number" then
				junkTotal = junkTotal + price * (info.stackCount or 1)
			else
				pending = true
				if type(C_Item) == "table" and C_Item.RequestLoadItemDataByID then
					pcall(C_Item.RequestLoadItemDataByID, info.itemID)
				end
			end
		end
	end)
	for _, name in ipairs({ "ContainerFrame1", "ContainerFrameCombinedBags" }) do
		local bagFrame = _G[name]
		if type(bagFrame) == "table" and bagFrame:IsShown() then
			local text = projection[bagFrame]
			if not text then
				text = bagFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
				text:SetPoint("BOTTOMLEFT", bagFrame, "BOTTOMLEFT", 10, 2)
				text:SetPoint("BOTTOMRIGHT", bagFrame.MoneyFrame, "BOTTOMLEFT", -8, 2)
				text:SetTextColor(1, 0.82, 0, 1)
				text:SetShadowColor(0, 0, 0, 1)
				text:SetShadowOffset(1, -1)
				text:SetJustifyH("LEFT")
				projection[bagFrame] = text
			end
			text:SetText("After junk: " .. FormatMoney(GetMoney() + junkTotal)
				.. (pending and " *" or ""))
			bagFrame.SuppleProjection = text
		end
	end
end
UI.UpdateProjection = UpdateProjection

CycleMark = function(guid)
	local now = GetTime and GetTime() or 0
	if lastCycle[guid] and now - lastCycle[guid] < 0.04 then
		return db.marks[guid]
	end
	lastCycle[guid] = now
	local nextMark = Core.Cycle(db.marks[guid])
	if nextMark then
		db.marks[guid] = nextMark
	else
		db.marks[guid] = nil
	end
	RefreshBags()
	return nextMark
end
UI.CycleMark = CycleMark
UI.ApplyTag = ApplyTag



-- JunkMarker creates its secure binding pieces at PLAYER_LOGIN, not during
-- file load; mirror that lifecycle so early secure calls cannot fail silently.
local function InstallSecure()
	if not loginSeen or InCombatLockdown and InCombatLockdown() then
		return
	end
	if not bindingOwner and type(RegisterStateDriver) == "function" then
		bindingOwner = CreateFrame("Frame", nil, UIParent, "SecureHandlerStateTemplate")
		bindingOwner:SetAttribute("_onstate-combat", "if newstate == 'combat' then self:ClearBindings() end")
		RegisterStateDriver(bindingOwner, "combat", "[combat] combat; peace")
	end
	if not cycleButton then
		cycleButton = CreateFrame("Button", "SuppleBagCycleButton", UIParent)
		cycleButton:RegisterForClicks("AnyUp")
		cycleButton:SetScript("OnClick", function()
			if not enabled or not hoveredButton or not hoveredButton:IsMouseOver() then
				return
			end
			local _, _, _, _, _, key = GetIdentity(hoveredButton)
			if key then
				CycleMark(key)
			end
		end)
	end
	if not refreshTicker and C_Timer and C_Timer.NewTicker then
		refreshTicker = C_Timer.NewTicker(REFRESH_INTERVAL, function()
			RefreshBags()
			UpdateHoverBinding()
		end)
	end
end

local function Install()
	InstallSecure()
	RefreshBags()
end

local function StopSelling()
	if ticker then
		ticker:Cancel()
		ticker = nil
	end
	sale = nil
end
UI.StopSelling = StopSelling

local function Context()
	local merchant = _G.MerchantFrame
	return {
		autoSell = db.autoSell,
		merchantOpen = merchantOpen and type(merchant) == "table" and merchant:IsShown(),
		merchantTab = type(merchant) == "table" and merchant.selectedTab or 1,
		inCombat = InCombatLockdown and InCombatLockdown(),
		cursorItem = GetCursorInfo and GetCursorInfo() ~= nil,
		inRepairMode = InRepairMode and InRepairMode(),
	}
end

local function SellNext()
	if not sale or not merchantOpen or not db.autoSell then
		StopSelling()
		return
	end
	-- The merchant frame may not be shown yet on MERCHANT_SHOW; wait for the
	-- next tick instead of tearing the sale down.
	local merchant = _G.MerchantFrame
	if not merchant or not merchant:IsShown() then
		return
	end
	sale.ticks = sale.ticks + 1
	if sale.ticks > 120 then
		StopSelling()
		return
	end
	if Context().inCombat or Context().cursorItem or Context().inRepairMode
		or Context().merchantTab ~= 1 then
		return
	end
	local context = Context()
	local selected
	ForEachBagItem(function(bag, slot, info, key)
		if sale.candidates[key] and db.marks[key] == "junk"
			and (sale.tries[key] or 0) < 3 then
			sale.found = true
			if not selected and not info.isLocked then
				local price = select(11, C_Item.GetItemInfo(info.hyperlink or info.itemID))
				if price then
					if price > 0 then
						local purchase = C_Container.GetContainerItemPurchaseInfo
							and SafeCall(C_Container.GetContainerItemPurchaseInfo, bag, slot, false)
						local quest = C_Container.GetContainerItemQuestInfo
							and SafeCall(C_Container.GetContainerItemQuestInfo, bag, slot)
						local item = {
							isLocked = info.isLocked,
							hasNoValue = info.hasNoValue,
							hasLoot = info.hasLoot,
							isQuestItem = quest and (quest.isQuestItem or quest.questID ~= nil),
							refundable = purchase and purchase.refundSeconds and purchase.refundSeconds > 0,
						}
						local ok = Core.ShouldSell(db.marks[key], item, context)
						if ok then
							selected = { bag = bag, slot = slot, key = key }
						elseif item.isQuestItem or item.refundable or info.hasNoValue then
							sale.candidates[key] = nil
						end
					else
						sale.candidates[key] = nil
					end
				end
			end
		end
	end)
	if selected then
		sale.tries[selected.key] = (sale.tries[selected.key] or 0) + 1
		C_Container.UseContainerItem(selected.bag, selected.slot)
	elseif not sale.found then
		StopSelling()
	end
end

local function StartSelling()
	StopSelling()
	if not enabled or not db.autoSell or not merchantOpen
		or InCombatLockdown and InCombatLockdown() then
		return
	end
	local candidates = {}
	ForEachBagItem(function(bag, slot, info, key)
		if db.marks[key] == "junk" then
			candidates[key] = true
		end
	end)
	if not next(candidates) then
		return
	end
	sale = { candidates = candidates, tries = {}, ticks = 0, found = false }
	ticker = C_Timer and C_Timer.NewTicker and C_Timer.NewTicker(0.25, SellNext)
end

local EVENTS = {
	"PLAYER_LOGIN",
	"PLAYER_ENTERING_WORLD",
	"BAG_OPEN",
	"BAG_UPDATE",
	"BAG_UPDATE_DELAYED",
	"PLAYER_MONEY",
	"GET_ITEM_INFO_RECEIVED",
	"MERCHANT_SHOW",
	"MERCHANT_CLOSED",
	"PLAYER_REGEN_ENABLED",
}

local function OnEvent(self, event)
	if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
		loginSeen = true
		LoadDB()
	elseif event == "MERCHANT_SHOW" then
		merchantOpen = true
	elseif event == "MERCHANT_CLOSED" then
		merchantOpen = false
		StopSelling()
	end
	if not installed then
		Install()
	end
	if event == "MERCHANT_SHOW" or event == "PLAYER_REGEN_ENABLED" then
		InstallSecure()
		StartSelling()
	end
end

local driver = CreateFrame("Frame")
for _, event in ipairs(EVENTS) do
	pcall(driver.RegisterEvent, driver, event)
end
driver:SetScript("OnEvent", OnEvent)

function UI.SetEnabled(value)
	enabled = value and true or false
	if not enabled then
		StopSelling()
		merchantOpen = false
		hoveredButton = nil
		if bindingOwner then
			ClearOverrideBindings(bindingOwner)
		end
		EachButton(function(button)
			if button.SuppleBagMarker then
				button.SuppleBagMarker:Hide()
			end
		end)
	else
		Install()
		RefreshBags()
	end
end

function UI.IsEnabled()
	return enabled
end

SLASH_SUPPLEBAGMARKERS1 = "/mark"
SLASH_SUPPLEBAGMARKERS2 = "/marks"
SlashCmdList["SUPPLEBAGMARKERS"] = function(input)
	local action = (input or ""):match("^%s*(%S*)")
	action = (action or ""):lower()
	if action == "autosell" then
		local value = (input or ""):lower():match("autosell%s+(%a+)")
		if value == "on" or value == "off" then
			db.autoSell = value == "on"
			if not db.autoSell then StopSelling() end
			print("|cffffd100SuppleForever|r: Junk auto-sell " .. value .. ".")
		else
			print("|cffffd100SuppleForever|r: Usage: /mark autosell on|off")
		end
	elseif action == "key" then
		local key = (input or ""):upper():match("KEY%s+(%S+)")
		if key and not key:find("%s") and key ~= "ESCAPE" and key ~= "UNKNOWN"
			and key ~= "ALT" and key ~= "CTRL" and key ~= "SHIFT"
			and (not GetBindingText or GetBindingText(key, "KEY_", true) ~= "") then
			local previous = db.key
			db.key = key
			UpdateHoverBinding()
			print("|cffffd100SuppleForever|r: Hover key: " .. key .. ".")
		else
			print("|cffffd100SuppleForever|r: Usage: /mark key SPACE (or CTRL-G, SHIFT-J, etc.)")
		end
	elseif action == "debug" then
		print("|cffffd100SuppleForever|r: bag debug: NUM_CONTAINER_FRAMES=" .. tostring(NUM_CONTAINER_FRAMES)
			.. " ContainerFrame1=" .. tostring(_G.ContainerFrame1 ~= nil)
			.. " Combined=" .. tostring(_G.ContainerFrameCombinedBags ~= nil)
			.. " key=" .. tostring(db.key)
			.. " marks=" .. tostring(CountMarks()))
		for _, container in ipairs(Containers()) do
			-- Enumerate only this container's own buttons so the per-frame
			-- counts are accurate.
			local seen, withItem, samples = 0, 0, {}
			if type(container.EnumerateItems) == "function" then
				local ok, iter, state, initial = pcall(container.EnumerateItems, container)
				if ok and type(iter) == "function" then
					for _, button in iter, state, initial do
						if type(button) == "table" then
							seen = seen + 1
							local bag, slot, info, guid = GetIdentity(button)
							if bag then
								withItem = withItem + 1
								if #samples < 3 then
									samples[#samples + 1] = string.format(
										"bag=%s slot=%s item=%s guid=%s GetBagID=%s GetID=%s attr=%s",
										tostring(bag), tostring(slot), tostring(info.itemID),
										tostring(guid),
										tostring(SafeCall(button.GetBagID, button)),
										tostring(SafeCall(button.GetID, button)),
										tostring(button.GetAttribute and SafeCall(button.GetAttribute, button, "bagid")))
								end
							end
						end
					end
				end
			end
			print("|cffffd100SuppleForever|r: " .. tostring(container:GetName())
				.. " shown=" .. tostring(container:IsShown())
				.. " buttons=" .. tostring(seen) .. " withItem=" .. tostring(withItem))
			for _, sample in ipairs(samples) do
				print("|cffffd100SuppleForever|r:   " .. sample)
			end
		end
		if type(C_Container) == "table" and C_Container.GetContainerNumSlots then
			print("|cffffd100SuppleForever|r: C_Container slots(0)="
				.. tostring(SafeCall(C_Container.GetContainerNumSlots, 0)))
		end
	elseif action == "settings" or action == "options" then
		if root.Options and root.Options.OpenSettings then
			root.Options.OpenSettings()
		else
			print("|cffffd100SuppleForever|r: Open Options > AddOns > SuppleForever.")
		end
	else
		print("|cffffd100SuppleForever|r: Hover a bag item and press " .. db.key
			.. ", or click a backpack tag button: unmarked > Junk > Auction > Crafting > unmarked.")
		print("|cffffd100SuppleForever|r: /mark key SPACE, /mark autosell on|off, /mark settings (auto-sell is "
			.. (db.autoSell and "on" or "off") .. ").")
	end
end

return UI
