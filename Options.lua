-- SuppleForever - Options.lua
-- Registers the add-on's toggles under Game Settings > AddOns > SuppleForever,
-- grouped as Auction + Crafting tracker, Highlights and Talent Tree.
local _, root = ...
local Options = {}
root.Options = Options

local DEFAULTS = {
	auction = true,
	tracker = true,
	sparkles = true,
	planner = true,
	bagMarkers = true,
	bagPositioning = true,
	quickActions = true,
}
local categoryID = nil

local db

local function LoadDB()
	if type(SuppleForeverSettings) ~= "table" then
		SuppleForeverSettings = {}
	end
	db = SuppleForeverSettings
	for key, value in pairs(DEFAULTS) do
		if db[key] == nil then
			db[key] = value
		end
	end
end
LoadDB()
Options.LoadDB = LoadDB

function Options.GetDB()
	return db
end

function Options.IsEnabled(key)
	if not DEFAULTS[key] then
		return false
	end
	return db[key] ~= false
end

local GROUPS = {
	{
		name = "Auction + Crafting tracker",
		settings = {
			{ key = "auction", variable = "SUPPLEFOREVER_AUCTION", label = "Auction scanner" },
			{ key = "tracker", variable = "SUPPLEFOREVER_TRACKER", label = "Crafting tracker" },
		},
	},
	{
		name = "Highlights",
		settings = {
			{ key = "sparkles", variable = "SUPPLEFOREVER_SPARKLES", label = "Quest enemy sparkles" },
		},
	},
	{
		name = "Talent Tree",
		settings = {
			{ key = "planner", variable = "SUPPLEFOREVER_PLANNER", label = "Talent planner" },
		},
	},
	{
		name = "Bag markers",
		settings = {
			{ key = "bagMarkers", variable = "SUPPLEFOREVER_BAG_MARKERS", label = "Bag item markers" },
		},
	},
	{
		name = "Bag Positioning",
		settings = {
			{ key = "bagPositioning", variable = "SUPPLEFOREVER_BAG_POSITIONING", label = "Remember bag positions" },
		},
	},
	{
		name = "Quick Actions",
		settings = {
			{ key = "quickActions", variable = "SUPPLEFOREVER_QUICK_ACTIONS", label = "Quick action buttons" },
		},
	},
}
Options.GROUPS = GROUPS

local function ApplyModule(key, value)
	if key == "auction" and root.Stonks and root.Stonks.UI and root.Stonks.UI.SetEnabled then
		root.Stonks.UI.SetEnabled(value)
	elseif key == "tracker" and root.Crafter and root.Crafter.UI and root.Crafter.UI.SetEnabled then
		root.Crafter.UI.SetEnabled(value)
	elseif key == "sparkles" and root.QuestSparkles and root.QuestSparkles.UI
		and root.QuestSparkles.UI.SetEnabled then
		root.QuestSparkles.UI.SetEnabled(value)
	elseif key == "planner" and root.Talents and root.Talents.UI and root.Talents.UI.SetEnabled then
		root.Talents.UI.SetEnabled(value)
	elseif key == "bagMarkers" and root.BagMarkers and root.BagMarkers.UI
		and root.BagMarkers.UI.SetEnabled then
		root.BagMarkers.UI.SetEnabled(value)
	elseif key == "bagPositioning" and root.BagPositioning and root.BagPositioning.SetEnabled then
		root.BagPositioning.SetEnabled(value)
	elseif key == "quickActions" and root.QuickActions and root.QuickActions.SetEnabled then
		root.QuickActions.SetEnabled(value)
	end
end

function Options.SetEnabled(key, value)
	if not DEFAULTS[key] then
		return false
	end
	local enabled = value and true or false
	db[key] = enabled
	ApplyModule(key, enabled)
	return true
end

-- Applies saved toggles once all modules have loaded.
function Options.ApplyAll()
	for key in pairs(DEFAULTS) do
		local ok, err = pcall(ApplyModule, key, Options.IsEnabled(key))
		if not ok then
			print("|cffff6a57SuppleForever|r: " .. key
				.. " failed to initialise: " .. tostring(err))
		end
	end
end

local registered = false

function Options.Register()
	if registered or type(Settings) ~= "table"
		or type(Settings.RegisterVerticalLayoutCategory) ~= "function" then
		return false
	end
	registered = true
	local category, layout = Settings.RegisterVerticalLayoutCategory("SuppleForever")
	for _, group in ipairs(GROUPS) do
		-- Section headers and checkboxes live on the one SuppleForever page;
		-- no expandable subcategories.
		if layout and type(layout.AddInitializer) == "function" then
			local initializer
			if type(CreateSettingsListSectionHeaderInitializer) == "function" then
				initializer = CreateSettingsListSectionHeaderInitializer(group.name)
			elseif type(Settings.CreateElementInitializer) == "function" then
				initializer = Settings.CreateElementInitializer(
					"SettingsListSectionHeaderTemplate", { name = group.name })
			end
			if initializer then
				layout:AddInitializer(initializer)
			end
		end
		for _, entry in ipairs(group.settings) do
			local key = entry.key
			local setting = Settings.RegisterProxySetting(
				category,
				entry.variable,
				Settings.VarType and Settings.VarType.Boolean,
				entry.label,
				Settings.Default and Settings.Default.True,
				function() return Options.IsEnabled(key) end,
				function(value) Options.SetEnabled(key, value) end
			)
			if type(Settings.CreateCheckbox) == "function" then
				Settings.CreateCheckbox(category, setting)
			end
		end
	end
	Settings.RegisterAddOnCategory(category)
	categoryID = category.ID or category
	Options.ApplyAll()
	return true
end

function Options.GetCategoryID()
	return categoryID
end

function Options.OpenSettings()
	if categoryID and type(Settings) == "table" and type(Settings.OpenToCategory) == "function" then
		pcall(Settings.OpenToCategory, categoryID)
		return true
	end
	return false
end

Options.Register()
local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self, event)
	if event == "PLAYER_LOGIN" then
		LoadDB()
		Options.Register()
		Options.ApplyAll()
		self:UnregisterEvent("PLAYER_LOGIN")
	end
end)

return Options
