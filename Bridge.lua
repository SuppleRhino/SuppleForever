-- SuppleForever - Bridge.lua
-- Joins the SuppleStonks window and the SuppleCrafter tracker in one addon.
local _, root = ...
local Stonks = root.Stonks or {}
local Crafter = root.Crafter or {}
local Bridge = {}
root.Bridge = Bridge
Stonks.Bridge = Bridge

-- Called by the "Track plan" button in the SuppleStonks detail pane: add the
-- selected recipe to the SuppleForever tracker at the plan's target crafts.
function Bridge.TrackPlan(record)
	if type(record) ~= "table" or not record.recipeID then
		return nil
	end
	local CrafterUI = Crafter.UI
	if type(CrafterUI) ~= "table" or type(CrafterUI.AddFromPlan) ~= "function" then
		print("|cffffd100SuppleForever|r: tracker is not ready.")
		return nil
	end
	local quantity = tonumber(record.targetCrafts) or tonumber(record.crafts) or 1
	local recipeInfo = {
		recipeID = record.recipeID,
		name = record.recipeName,
		icon = record.icon,
		outputItemID = record.outputItemID,
		targetCrafts = record.targetCrafts,
	}
	return CrafterUI.AddFromPlan(record.recipeID, quantity, recipeInfo, record.lines)
end

-- Old add-ons still enabled would clobber globals and both write SuppleStonksDB.
local isLoaded = (type(C_AddOns) == "table" and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
if type(isLoaded) == "function" then
	local checkFrame = CreateFrame("Frame")
	checkFrame:RegisterEvent("PLAYER_LOGIN")
	checkFrame:SetScript("OnEvent", function()
		local version = root.Stonks and root.Stonks.VERSION
			or (root.Talents and root.Talents.UI and "")
		if version and version ~= "" then
			print("|cffffd100SuppleForever|r: v" .. version .. " loaded.")
		end
		if isLoaded("SuppleStonks") or isLoaded("SuppleCrafter") then
			print("|cffffd100SuppleForever|r: remove the old SuppleStonks and SuppleCrafter folders from Interface\\AddOns and /reload to avoid conflicts.")
		end
	end)
end

SLASH_SUPPLEFOREVER1 = "/sf"
SLASH_SUPPLEFOREVER2 = "/suppleforever"
SlashCmdList["SUPPLEFOREVER"] = function(input)
	local cmd = (input or ""):match("^%s*(%S*)")
	cmd = (cmd or ""):lower()
	local options = root.Options
	local auctionOn = not options or options.IsEnabled("auction")
	local trackerOn = not options or options.IsEnabled("tracker")
	local plannerOn = not options or options.IsEnabled("planner")
	if cmd == "status" then
		print("|cffffd100SuppleForever|r: status")
		print("  version: " .. tostring(root.Stonks and root.Stonks.VERSION))
		print("  BagMarkers_UI loaded: " .. tostring(root.BagMarkers ~= nil
			and root.BagMarkers.UI ~= nil))
		print("  /jm handler: " .. tostring(type(SlashCmdList.SUPPLEBAGMARKERS)))
		print("  cycle button: " .. tostring(_G.SuppleBagCycleButton ~= nil))
		print("  quick buttons: " .. tostring(_G.SuppleQuickActionReloadButton ~= nil))
		local bags = _G.SuppleBagsDB
		local marks = 0
		if bags and bags.marks then
			for _ in pairs(bags.marks) do marks = marks + 1 end
		end
		print("  marks saved: " .. tostring(marks) .. " key: " .. tostring(bags and bags.key))
		local frame1 = _G.ContainerFrame1
		print("  ContainerFrame1: " .. tostring(frame1 ~= nil)
			.. " shown=" .. tostring(frame1 and frame1:IsShown())
			.. " EnumerateItems=" .. tostring(frame1 and type(frame1.EnumerateItems))
			.. " tagHolder=" .. tostring(frame1 and frame1.SuppleTagButtons ~= nil))
		local combined = _G.ContainerFrameCombinedBags
		print("  CombinedBags: " .. tostring(combined ~= nil)
			.. " shown=" .. tostring(combined and combined:IsShown())
			.. " tagHolder=" .. tostring(combined and combined.SuppleTagButtons ~= nil))
		return
	elseif cmd == "scan" then
		if auctionOn and Stonks.UI and Stonks.UI.Show then Stonks.UI.Show() end
		if auctionOn and Stonks.Scanner and Stonks.Scanner.Start then Stonks.Scanner.Start() end
	elseif cmd == "list" then
		if trackerOn and Crafter.UI and Crafter.UI.ShowTracker then Crafter.UI.ShowTracker() end
	elseif cmd == "plan" then
		if plannerOn and root.Talents and root.Talents.UI and root.Talents.UI.OpenPlanner then
			root.Talents.UI.OpenPlanner()
		end
	elseif cmd == "help" or cmd == "?" then
		print("|cffffd100SuppleForever|r: /sf (toggle window), /sf scan (scan auction house), /sf plan (talent planner), /sc (toggle tracker), /sf help")
	else
		if auctionOn and Stonks.UI and Stonks.UI.Toggle then Stonks.UI.Toggle() end
	end
end

return Bridge
