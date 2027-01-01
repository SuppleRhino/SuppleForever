-- SuppleForever - BagMarkers_Core.lua
-- Pure bag-marker state machine and merchant-sale eligibility rules. No WoW
-- globals are touched here.
local _, root = ...
root.BagMarkers = root.BagMarkers or {}
local BagMarkers = root.BagMarkers
local Core = {}
BagMarkers.Core = Core

Core.CATEGORIES = { "junk", "auction", "crafting" }
Core.ICONS = {
	auction = "Interface\\Icons\\inv_misc_coin_01",
	crafting = "Interface\\Icons\\Trade_BlackSmithing",
}

-- Ctrl+click cycles unmarked > junk > auction > crafting > unmarked.
function Core.Cycle(mark)
	for index, category in ipairs(Core.CATEGORIES) do
		if mark == category then
			return Core.CATEGORIES[index + 1] or nil
		end
	end
	return Core.CATEGORIES[1]
end

function Core.NextLabel(mark)
	local nextMark = Core.Cycle(mark)
	return nextMark or "unmarked"
end

-- Returns true only for a junk-marked stack that is safe to vendor-sell.
-- Favourites are locked while a merchant is open, so isLocked protects them.
function Core.ShouldSell(mark, item, context)
	if mark ~= "junk" then
		return false, "not_junk"
	end
	if type(context) ~= "table" or context.autoSell == false then
		return false, "autosell_off"
	end
	if not context.merchantOpen or context.merchantTab ~= 1 then
		return false, "no_merchant"
	end
	if context.inCombat or context.cursorItem or context.inRepairMode then
		return false, "unsafe_context"
	end
	if type(item) ~= "table" then
		return false, "no_item"
	end
	if item.isLocked or item.isFavorite then
		return false, "locked"
	end
	if item.hasNoValue or item.hasLoot or item.isQuestItem or item.refundable then
		return false, "protected"
	end
	return true
end

return Core
