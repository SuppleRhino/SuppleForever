-- SuppleForever - BagMarkers_UI.lua
-- Ctrl+click bag items to cycle Junk / Auction / Crafting markers, overlay
-- native icons on those slots, and auto-sell only Junk at merchants while
-- leaving favourites and protected items alone.
--
-- Primary trigger is a HookScript on each bag item button's OnMouseDown with
-- a short debounce, so Alt+click works regardless of Forever's modified-click
-- handling. A hover-tracked secure ALT-BUTTON1 binding is kept as a backup
-- (CTRL-BUTTON1 is Blizzard's DRESSUP modified click).
local _, root = ...
local BagMarkers = root.BagMarkers or {}
local Core = assert(BagMarkers.Core, "BagMarkers_Core.lua must load first")
local UI = {}
BagMarkers.UI = UI

local JUNK_GREY = { 0.25, 0.25, 0.25, 0.3 }
local MARKER_SIZE = 14
local REFRESH_INTERVAL = 0.15

local db
local enabled = true
local installed = false
local merchantOpen = false
local ticker = nil
local sale = nil
local bindingOwner, cycleButton, hoveredButton, refreshTicker
local registeredButtons = setmetatable({}, { __mode = "k" })
local lastCycle = {}
local CycleMark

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
	if db.key ~= "CTRL" and db.key ~= "ALT" then
		db.key = "ALT"
	end
end
LoadDB()
UI.LoadDB = LoadDB
UI.GetDB = function() return db end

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

local function EachButton(callback)
	for _, container in ipairs(Containers()) do
		if container:IsShown() then
			if type(container.EnumerateItems) == "function" then
				for button in container:EnumerateItems() do
					callback(button)
				end
			elseif type(container.Items) == "table" then
				for _, button in ipairs(container.Items) do
					callback(button)
				end
			end
		end
	end
end

local function GetIdentity(button)
	if type(button) ~= "table" or type(button.GetBagID) ~= "function"
		or type(button.GetID) ~= "function" then
		return nil
	end
	local bag, slot = button:GetBagID(), button:GetID()
	local info = type(C_Container) == "table" and C_Container.GetContainerItemInfo
		and SafeCall(C_Container.GetContainerItemInfo, bag, slot) or nil
	if type(info) ~= "table" or not info.itemID then
		return nil
	end
	local location = ItemLocation and SafeCall(ItemLocation.CreateFromBagAndSlot, bag, slot) or nil
	local guid = location and C_Item and SafeCall(C_Item.GetItemGUID, location) or nil
	return bag, slot, info, guid, location
end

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
	local _, _, info, guid = GetIdentity(button)
	local mark = guid and db.marks[guid] or nil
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
	local _, _, _, guid = GetIdentity(hoveredButton)
	if guid then
		local key = db.key == "CTRL" and "CTRL-BUTTON1" or "ALT-BUTTON1"
		pcall(SetOverrideBindingClick, bindingOwner, true, key, "SuppleBagCycleButton", "LeftButton")
	end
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
	-- Primary trigger: fires on the actual Alt/Ctrl+click on a bag slot
	-- before Blizzard's modified-click handling can consume it.
	button:HookScript("OnMouseDown", function(owner, mouseButton)
		if mouseButton ~= "LeftButton" or not ModifierHeld() then
			return
		end
		local _, _, _, guid = GetIdentity(owner)
		if guid then
			CycleMark(guid)
		end
	end)
	-- If the click picked the stack up onto the cursor, put it back.
	button:HookScript("OnClick", function()
		if ModifierHeld() and GetCursorInfo and GetCursorInfo() then
			ClearCursor()
		end
	end)
end

local function RefreshBags()
	if not enabled then
		return
	end
	EachButton(function(button)
		RegisterButton(button)
		UpdateButton(button)
	end)
	UpdateHoverBinding()
end
UI.RefreshBags = RefreshBags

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

local function Install()
	if installed or InCombatLockdown and InCombatLockdown() then
		return
	end
	installed = true
	if type(RegisterStateDriver) == "function" then
		bindingOwner = CreateFrame("Frame", nil, UIParent, "SecureHandlerStateTemplate")
		bindingOwner:SetAttribute("_onstate-combat", "if newstate == 'combat' then self:ClearBindings() end")
		RegisterStateDriver(bindingOwner, "combat", "[combat] combat; peace")
	end
	cycleButton = CreateFrame("Button", "SuppleBagCycleButton", UIParent)
	cycleButton:RegisterForClicks("AnyUp")
	cycleButton:SetScript("OnClick", function()
		if not enabled or not hoveredButton or not hoveredButton:IsMouseOver() then
			return
		end
		local _, _, _, guid = GetIdentity(hoveredButton)
		if guid then
			CycleMark(guid)
		end
	end)
	refreshTicker = C_Timer and C_Timer.NewTicker
		and C_Timer.NewTicker(REFRESH_INTERVAL, RefreshBags)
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
	local context = Context()
	if not sale or not context.merchantOpen or not context.autoSell then
		StopSelling()
		return
	end
	sale.ticks = sale.ticks + 1
	if sale.ticks > 120 then
		StopSelling()
		return
	end
	if context.inCombat or context.cursorItem or context.inRepairMode or context.merchantTab ~= 1 then
		return
	end
	local selected
	EachButton(function(button)
		local bag, slot, info, guid = GetIdentity(button)
		if bag and sale.candidates[guid] and db.marks[guid] == "junk"
			and (sale.tries[guid] or 0) < 3 then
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
						local ok = Core.ShouldSell(db.marks[guid], item, context)
						if ok then
							selected = { bag = bag, slot = slot, guid = guid }
						elseif item.isQuestItem or item.refundable or info.hasNoValue then
							sale.candidates[guid] = nil
						end
					else
						sale.candidates[guid] = nil
					end
				end
			end
		end
	end)
	if selected then
		sale.tries[selected.guid] = (sale.tries[selected.guid] or 0) + 1
		C_Container.UseContainerItem(selected.bag, selected.slot)
		RefreshBags()
	elseif not sale.found then
		StopSelling()
	end
end

local function StartSelling()
	StopSelling()
	if not enabled or not db.autoSell or not merchantOpen or InCombatLockdown and InCombatLockdown() then
		return
	end
	local context = Context()
	if not context.merchantOpen then
		return
	end
	local candidates = {}
	EachButton(function(button)
		local _, _, _, guid = GetIdentity(button)
		if guid and db.marks[guid] == "junk" then
			candidates[guid] = true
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
	"BAG_UPDATE",
	"BAG_UPDATE_DELAYED",
	"MERCHANT_SHOW",
	"MERCHANT_CLOSED",
	"PLAYER_REGEN_ENABLED",
}

local function OnEvent(self, event)
	if event == "MERCHANT_SHOW" then
		merchantOpen = true
	elseif event == "MERCHANT_CLOSED" then
		merchantOpen = false
		StopSelling()
	elseif event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
		LoadDB()
		Install()
		RefreshBags()
	else
		RefreshBags()
	end
	if event == "MERCHANT_SHOW" or event == "PLAYER_REGEN_ENABLED" then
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

SLASH_SUPPLEBAGMARKERS1 = "/jm"
SLASH_SUPPLEBAGMARKERS2 = "/junkmarker"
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
			print("|cffffd100SuppleForever|r: Usage: /jm autosell on|off")
		end
	elseif action == "key" then
		local value = (input or ""):lower():match("key%s+(%a+)")
		if value == "alt" or value == "ctrl" then
			db.key = value:upper()
			UpdateHoverBinding()
			print("|cffffd100SuppleForever|r: Bag marker modifier: " .. db.key .. "+click.")
		else
			print("|cffffd100SuppleForever|r: Usage: /jm key alt|ctrl (default ALT).")
		end
	elseif action == "settings" or action == "options" then
		if root.Options and root.Options.OpenSettings then
			root.Options.OpenSettings()
		else
			print("|cffffd100SuppleForever|r: Open Options > AddOns > SuppleForever.")
		end
	else
		print("|cffffd100SuppleForever|r: " .. db.key .. "+click a bag item: unmarked > Junk > Auction > Crafting > unmarked.")
		print("|cffffd100SuppleForever|r: /jm key alt|ctrl, /jm autosell on|off, /jm settings (auto-sell is "
			.. (db.autoSell and "on" or "off") .. ").")
	end
end

return UI
