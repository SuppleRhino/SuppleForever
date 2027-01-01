-- Unit tests for BagMarkers_Core.lua: category cycling and merchant safety.

local T, root = ...
local ns = {}
assert(loadfile(root .. "/BagMarkers_Core.lua"))("SuppleForever", ns)
local Core = assert(ns.BagMarkers and ns.BagMarkers.Core)

T.suite("Bag markers core")

T.test("cycles unmarked > junk > auction > crafting > unmarked", function()
	T.equal(Core.Cycle(nil), "junk")
	T.equal(Core.Cycle("junk"), "auction")
	T.equal(Core.Cycle("auction"), "crafting")
	T.equal(Core.Cycle("crafting"), nil)
	T.equal(Core.NextLabel("crafting"), "unmarked")
	T.equal(Core.ICONS.auction, "Interface\\Icons\\inv_misc_coin_01")
	T.equal(Core.ICONS.crafting, "Interface\\Icons\\Trade_BlackSmithing")
end)

T.test("only sells junk in a safe merchant context", function()
	local context = {
		autoSell = true, merchantOpen = true, merchantTab = 1,
		inCombat = false, cursorItem = false, inRepairMode = false,
	}
	local item = { isLocked = false, hasNoValue = false, hasLoot = false,
		isQuestItem = false, refundable = false }
	local ok, reason = Core.ShouldSell("junk", item, context)
	T.isTrue(ok)
	T.equal(reason, nil)
	T.isFalse(Core.ShouldSell("auction", item, context))
	T.isFalse(Core.ShouldSell("crafting", item, context))
	_, reason = Core.ShouldSell("junk", item, { autoSell = false })
	T.equal(reason, "autosell_off")
	_, reason = Core.ShouldSell("junk", item, { merchantOpen = false })
	T.equal(reason, "no_merchant")
	_, reason = Core.ShouldSell("junk", item, {
		autoSell = true, merchantOpen = true, merchantTab = 1, inCombat = true })
	T.equal(reason, "unsafe_context")
	_, reason = Core.ShouldSell("junk", {
		isLocked = true, hasNoValue = false, hasLoot = false }, context)
	T.equal(reason, "locked")
	_, reason = Core.ShouldSell("junk", {
		isFavorite = true, hasNoValue = false, hasLoot = false }, context)
	T.equal(reason, "locked")
	for _, field in ipairs({ "hasNoValue", "hasLoot", "isQuestItem", "refundable" }) do
		local blocked = {}
		for k, v in pairs(item) do blocked[k] = v end
		blocked[field] = true
		_, reason = Core.ShouldSell("junk", blocked, context)
		T.equal(reason, "protected", field .. " protects the item")
	end
end)
