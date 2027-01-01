-- Smoke tests for UI.lua against tests/fake_wow.lua (plain Lua 5.1).

local T, root = ...
local Fake = dofile(root .. "/tests/fake_wow.lua")

local DOT = "\194\183"
local QUESTION_MARK = "Interface\\Icons\\INV_Misc_QuestionMark"

--------------------------------------------------------------------------------
-- Helpers
--------------------------------------------------------------------------------

local function Setup(opts, saved, noLogin)
	opts = opts or {}
	local world = Fake.New(opts)
	if opts.professions ~= false then
		Fake.InstallProfessions(world, opts.professions or {})
	end
	_G.SuppleCrafterDB = saved
	Fake.LoadAddon(world, root)
	Fake.FireEvent(world, "ADDON_LOADED", "SuppleForever")
	if not noLogin then
		Fake.FireEvent(world, "PLAYER_LOGIN")
		Fake.FireEvent(world, "PLAYER_ENTERING_WORLD")
	end
	return world, world.UI, world.UI.GetWidgets(), _G.SuppleCrafterFrame
end

local function BasicSlot(itemID, quantity)
	return {
		reagentType = 1,
		required = true,
		quantityRequired = quantity or 1,
		reagents = { { itemID = itemID } },
	}
end

local function MakeSchematics()
	return {
		[100] = {
			name = "Runed Copper Rod",
			icon = 135139,
			outputItemID = 6218,
			reagentSlotSchematics = { BasicSlot(2840, 1) },
		},
		[200] = {
			name = "Handstitched Linen Britches",
			icon = 134586,
			outputItemID = 2303,
			reagentSlotSchematics = { BasicSlot(2840, 1), BasicSlot(2589, 2) },
		},
	}
end

local function SeedItems(world)
	world.itemNames[2840] = "Copper Bar"
	world.itemNames[2589] = "Linen Cloth"
	world.itemNames[6218] = "Runed Copper Rod"
	world.itemIcons[2840] = 133214
	world.itemIcons[2589] = 132889
	world.itemIcons[6218] = 133160
end

local function SelectRecipe(world, recipeID)
	local prof = world.professions
	assert(prof, "the fake Professions window is not installed")
	local schematic = world.schematics[recipeID]
	prof.form.recipeInfo = {
		recipeID = recipeID,
		name = schematic and schematic.name or ("Recipe " .. tostring(recipeID)),
	}
	prof.checkbox:Show()
	world.UI.RefreshProfessionsButton()
	return _G.SuppleCrafterAddButton
end

local function AddRecipe(world, recipeID)
	local button = SelectRecipe(world, recipeID)
	T.isTrue(button ~= nil, "Add to Tracker button should exist")
	T.isTrue(button:IsShown(), "Add to Tracker button should be shown")
	button:Click()
	return world.UI.GetDB()
end

local function Block(UI, index)
	return UI.GetRecipeBlocks()[index]
end

local function LastPrint(world)
	return world.prints[#world.prints] or ""
end

local function RefreshInventory(world)
	Fake.FireEvent(world, "BAG_UPDATE_DELAYED")
	Fake.RunTimers(world)
end

local function TooltipFor(world, widget)
	widget:_invoke("OnEnter", widget)
	T.isTrue(world.tooltip.shown, "tooltip should be shown")
	local tip = world.tooltip
	widget:_invoke("OnLeave", widget)
	T.isFalse(world.tooltip.shown, "tooltip should hide on leave")
	return tip
end

--------------------------------------------------------------------------------
-- Login and window chrome
--------------------------------------------------------------------------------

T.suite("UI smoke: login and chrome")

T.test("first login creates the tracker, shows the empty state and prints the hint once", function()
	local world, UI, w, tracker = Setup({})
	T.isTrue(tracker ~= nil, "SuppleCrafterFrame should exist")
	T.equal(tracker:GetName(), "SuppleCrafterFrame")
	T.isTrue(tracker:IsShown())
	T.equal(tracker:GetWidth(), 332)
	T.equal(tracker:GetHeight(), 384)
	local point, relativeTo, relativePoint, x, y = tracker:GetPoint(1)
	T.equal(point, "CENTER")
	T.isTrue(relativeTo == _G.UIParent)
	T.equal(relativePoint, "CENTER")
	T.equal(x, 0)
	T.equal(y, 0)
	T.equal(tracker.TitleText:GetText(), "SuppleForever")
	T.equal(tracker._minResizeWidth, 270)
	T.equal(tracker._minResizeHeight, 200)
	T.equal(tracker._maxResizeWidth, 1200)
	T.equal(tracker._maxResizeHeight, 1000)
	T.equal(tracker._clamped, true)
	T.isTrue(tracker:IsResizable())
	T.equal(table.concat(tracker._dragButtons, ","), "LeftButton")

	T.equal(w.summary:GetText(), "No recipes tracked")
	T.deepEqual(w.summary._textColor, { 0.79, 0.66, 0.36, 1 })
	T.isTrue(w.emptyState:IsShown())
	T.isFalse(w.colHeader:IsShown())
	T.isFalse(w.scrollFrame:IsShown())
	T.isFalse(w.clearBtn:IsEnabled())
	T.equal(w.clearBtn:GetText(), "Clear list")
	T.equal(w.lockCheck:GetChecked(), false)
	T.equal(w.lockCheck.Text:GetText(), "Lock")
	T.equal(w.lockCheck:GetWidth(), 30)
	T.equal(w.lockCheck:GetHeight(), 29)

	local lead, sub = w.emptyState._children[1], w.emptyState._children[2]
	T.equal(lead:GetText(), "Nothing tracked yet")
	T.equal(sub:GetText(), "Open Professions, select a recipe, then click Add to Tracker.")
	T.equal(sub._wordWrap, true)

	local matHead, pairHead, needHead = w.colHeader._children[1], w.colHeader._children[2], w.colHeader._children[3]
	T.equal(matHead:GetText(), "Material")
	T.equal(pairHead:GetText(), "Bag / Bank")
	T.equal(needHead:GetText(), "Need")

	T.equal(w.scrollFrame._scrollChild, w.content)
	T.equal(w.content._width, 282, "content frame is laid out to the scroll frame width")

	T.equal(#world.prints, 1)
	T.contains(world.prints[1], "SuppleForever")
	T.contains(world.prints[1], "loaded")
	T.contains(world.prints[1], "/sc")
	T.equal(UI.GetDB().hintShown, true)
	T.equal(UI.GetDB().window.shown, true)
	T.isTrue(_G.SuppleCrafterDB == UI.GetDB())
	T.equal(#world.sounds, 0)
	T.equal(#world.invalidEvents, 0)
end)

T.test("registers every event it needs and no unknown event", function()
	local world, UI, w, tracker = Setup({})
	T.deepEqual(world.invalidEvents, {})
	local eventFrame = Fake.FindFrame(world, function(frame)
		return frame._scripts.OnEvent ~= nil
	end)
	T.isTrue(eventFrame ~= nil, "event frame should exist")
	local expected = {
		"ADDON_LOADED",
		"PLAYER_LOGIN",
		"PLAYER_ENTERING_WORLD",
		"TRADE_SKILL_SHOW",
		"TRADE_SKILL_CLOSE",
		"TRADE_SKILL_LIST_UPDATE",
		"TRADE_SKILL_NAME_UPDATE",
		"ITEM_COUNT_CHANGED",
		"ITEM_DATA_LOAD_RESULT",
		"BAG_UPDATE_DELAYED",
		"PLAYERBANKSLOTS_CHANGED",
		"BANK_TABS_CHANGED",
	}
	for _, event in ipairs(expected) do
		T.isTrue(eventFrame._events[event], "missing event " .. event)
	end
	T.isTrue(_G.SuppleCrafterAddButton ~= nil, "professions button should already exist")
end)

T.test("/sc toggles the tracker and the close button hides and saves it", function()
	local world, UI, w, tracker = Setup({ schematics = MakeSchematics() })
	T.equal(_G.SLASH_SUPPLECRAFTER1, "/sc")
	T.equal(type(_G.SlashCmdList.SUPPLECRAFTER), "function")

	_G.SlashCmdList.SUPPLECRAFTER("")
	T.isFalse(tracker:IsShown())
	T.equal(UI.GetDB().window.shown, false)
	_G.SlashCmdList.SUPPLECRAFTER("")
	T.isTrue(tracker:IsShown())
	T.equal(UI.GetDB().window.shown, true)

	tracker.CloseButton:Click()
	T.isFalse(tracker:IsShown())
	T.equal(UI.GetDB().window.shown, false)

	-- Adding a recipe brings the tracker back even while hidden.
	local button = SelectRecipe(world, 100)
	button:Click()
	T.isTrue(tracker:IsShown())
	T.equal(UI.GetDB().window.shown, true)
	T.equal(#UI.GetDB().recipes, 1)
end)

T.test("load hint is printed once even after the tracker was hidden before login", function()
	local world = Fake.New({})
	Fake.InstallProfessions(world)
	_G.SuppleCrafterDB = {
		hintShown = true,
		recipes = {},
		window = { point = "CENTER", relativePoint = "CENTER", x = 0, y = 0, width = 360, height = 420, locked = false, shown = false },
	}
	Fake.LoadAddon(world, root)
	Fake.FireEvent(world, "ADDON_LOADED", "SuppleForever")
	Fake.FireEvent(world, "PLAYER_LOGIN")
	local tracker = _G.SuppleCrafterFrame
	T.isFalse(tracker:IsShown())
	T.equal(tracker:GetWidth(), 360)
	T.equal(tracker:GetHeight(), 420)
	T.equal(#world.prints, 0)
end)

--------------------------------------------------------------------------------
-- Professions window integration
--------------------------------------------------------------------------------

T.suite("UI smoke: Professions window")

T.test("Add to Tracker appears only while a trackable recipe is selected and the checkbox is shown", function()
	local world, UI, w, tracker = Setup({ professions = {} })
	local prof = world.professions
	local button = _G.SuppleCrafterAddButton
	T.isTrue(button ~= nil)
	T.equal(button:GetText(), "Add to Tracker")
	T.isFalse(button:IsShown())
	local point, relativeTo, relativePoint, x, y = button:GetPoint(1)
	T.equal(point, "RIGHT")
	T.isTrue(relativeTo == prof.checkbox)
	T.equal(relativePoint, "LEFT")
	T.equal(x, -10)
	T.equal(y, 0)

	local tip = TooltipFor(world, button)
	T.equal(tip.anchor, "ANCHOR_TOP")
	T.equal(tip.lines[1].text, "Add this recipe to the SuppleCrafter tracker")

	-- A recipe is selected but the Track checkbox is hidden.
	prof.form.recipeInfo = { recipeID = 100, name = "Runed Copper Rod" }
	prof.page:Refresh()
	T.isFalse(button:IsShown())

	-- Showing the checkbox fires the OnShow hook.
	prof.checkbox:Show()
	T.isTrue(button:IsShown())

	-- Hiding the checkbox fires the OnHide hook.
	prof.checkbox:Hide()
	T.isFalse(button:IsShown())
	prof.checkbox:Show()
	T.isTrue(button:IsShown())

	-- Secure hooks on form/page refresh methods.
	button:Hide()
	prof.form:Update()
	T.isTrue(button:IsShown(), "form.Update hook should refresh the button")
	button:Hide()
	prof.form:Refresh()
	T.isTrue(button:IsShown(), "form.Refresh hook should refresh the button")
	button:Hide()
	prof.page:Refresh()
	T.isTrue(button:IsShown(), "page.Refresh hook should refresh the button")

	-- EventRegistry callbacks.
	button:Hide()
	Fake.TriggerEvent(world, "Professions.RecipeSelected", 100)
	T.isTrue(button:IsShown())
	for _, eventName in ipairs({
		"ProfessionsRecipeListMixin.Event.OnRecipeSelected",
		"Professions.ProfessionSelected",
		"Professions.CraftingDisplayRefresh",
		"ProfessionsFrame.Show",
		"ProfessionsFrame.Hide",
	}) do
		button:Hide()
		Fake.TriggerEvent(world, eventName)
		T.isTrue(button:IsShown(), "callback " .. eventName .. " should refresh the button")
	end
	T.equal(#world.secureHooks, 5, "one secure hook per existing form/page method")

	-- Without recipe info the button hides again.
	prof.form.recipeInfo = nil
	prof.page:Refresh()
	T.isFalse(button:IsShown())

	-- Untrackable recipes (Professions.CanTrackRecipe returns false) hide it.
	prof.form.recipeInfo = { recipeID = 100, name = "Runed Copper Rod" }
	world.opts.canTrack = false
	prof.page:Refresh()
	T.isFalse(button:IsShown())
	world.opts.canTrack = true
	prof.page:Refresh()
	T.isTrue(button:IsShown())

	-- CanTrackRecipe errors are treated as trackable.
	world.opts.canTrack = function()
		error("boom")
	end
	prof.page:Refresh()
	T.isTrue(button:IsShown())
	world.opts.canTrack = true

	-- Reopening the Professions window refreshes the button as well.
	button:Hide()
	prof.frame:Hide()
	T.isTrue(button:IsShown(), "ProfessionsFrame OnHide hook should refresh the button")
	button:Hide()
	prof.frame:Show()
	T.isTrue(button:IsShown(), "ProfessionsFrame OnShow hook should refresh the button")
end)

T.test("Professions loaded after login is picked up and TRADE_SKILL events refresh it", function()
	local world, UI, w, tracker = Setup({ professions = false })
	T.isNil(_G.SuppleCrafterAddButton)
	T.isNil(UI.GetWidgets().addButton)

	local prof = Fake.InstallProfessions(world)
	Fake.FireEvent(world, "ADDON_LOADED", "Blizzard_Professions")
	local button = _G.SuppleCrafterAddButton
	T.isTrue(button ~= nil)
	T.isFalse(button:IsShown())

	prof.form.recipeInfo = { recipeID = 100, name = "Runed Copper Rod" }
	prof.checkbox:Show()
	T.isTrue(button:IsShown())

	button:Hide()
	Fake.FireEvent(world, "TRADE_SKILL_SHOW")
	T.isTrue(button:IsShown())

	button:Hide()
	Fake.FireEvent(world, "TRADE_SKILL_LIST_UPDATE")
	T.isTrue(button:IsShown())

	button:Hide()
	Fake.FireEvent(world, "TRADE_SKILL_NAME_UPDATE")
	T.isTrue(button:IsShown())

	button:Hide()
	Fake.FireEvent(world, "TRADE_SKILL_CLOSE")
	T.isTrue(button:IsShown())

	-- A second ADDON_LOADED (for example Blizzard_Professions) does not duplicate the button.
	Fake.FireEvent(world, "ADDON_LOADED", "Blizzard_Professions")
	T.equal(_G.SuppleCrafterAddButton, button)
	T.equal(#world.secureHooks, 5)
end)

T.test("form without TrackRecipeCheckbox gets a button anchored to the form", function()
	local world, UI, w, tracker = Setup({ professions = { noCheckbox = true }, schematics = MakeSchematics() })
	local prof = world.professions
	local button = _G.SuppleCrafterAddButton
	T.isTrue(button ~= nil)
	local point, relativeTo, relativePoint, x, y = button:GetPoint(1)
	T.equal(point, "BOTTOMRIGHT")
	T.isTrue(relativeTo == prof.form)
	T.equal(relativePoint, "BOTTOMRIGHT")
	T.equal(x, -190)
	T.equal(y, 36)
	T.isFalse(button:IsShown())

	prof.form.recipeInfo = { recipeID = 100, name = "Runed Copper Rod" }
	Fake.TriggerEvent(world, "Professions.RecipeSelected", 100)
	T.isTrue(button:IsShown())
	prof.form.recipeInfo = nil
	Fake.TriggerEvent(world, "Professions.RecipeSelected", nil)
	T.isFalse(button:IsShown())
end)

T.test("addon loads cleanly when ProfessionsFrame never appears", function()
	local world, UI, w, tracker = Setup({ professions = false })
	T.isNil(_G.SuppleCrafterAddButton)
	Fake.FireEvent(world, "TRADE_SKILL_SHOW")
	Fake.FireEvent(world, "TRADE_SKILL_CLOSE")
	Fake.FireEvent(world, "ADDON_LOADED", "Blizzard_Professions")
	T.isNil(_G.SuppleCrafterAddButton)
	T.isTrue(tracker:IsShown())
	T.isNil(UI.EnsureProfessionsButton())
	T.isTrue(w.emptyState:IsShown())
end)

T.test("clicking Add tracks the recipe, shows the tracker, plays the sound and fills the row", function()
	local world, UI, w, tracker = Setup({ schematics = MakeSchematics() })
	SeedItems(world)
	local button = SelectRecipe(world, 100)
	T.isTrue(button:IsShown())
	button:Click()

	local db = UI.GetDB()
	T.equal(#db.recipes, 1)
	local entry = db.recipes[1]
	T.equal(entry.recipeID, 100)
	T.equal(entry.name, "Runed Copper Rod")
	T.equal(entry.icon, 135139)
	T.equal(entry.outputItemID, 6218)
	T.equal(entry.quantity, 1)
	T.equal(entry.collapsed, false)
	T.equal(#entry.reagents, 1)
	T.equal(entry.reagents[1].name, "Copper Bar")
	T.equal(entry.reagents[1].icon, 133214)
	T.equal(entry.reagents[1].quantity, 1)
	T.deepEqual(entry.reagents[1].itemIDs, { 2840 })

	-- Schematic lookup used the raw recipe ID and asked for a non-recrawl schematic.
	T.equal(#world.schematicCalls, 1)
	T.equal(world.schematicCalls[1].recipeID, 100)
	T.equal(world.schematicCalls[1].isRecraft, false)

	-- Each reagent is counted twice (bags only, then bags + bank), and the
	-- crafted output is checked once in bags + bank to baseline progress.
	-- No "uses", no account bank.
	T.equal(#world.countCalls, 3)
	T.deepEqual(world.countCalls[1], {
		itemID = 6218,
		includeBank = true,
		includeUses = false,
		includeReagentBank = false,
		includeAccountBank = false,
	})
	T.deepEqual(world.countCalls[2], {
		itemID = 2840,
		includeBank = false,
		includeUses = false,
		includeReagentBank = false,
		includeAccountBank = false,
	})
	T.deepEqual(world.countCalls[3], {
		itemID = 2840,
		includeBank = true,
		includeUses = false,
		includeReagentBank = true,
		includeAccountBank = false,
	})

	T.isTrue(tracker:IsShown())
	T.equal(w.summary:GetText(), "1 recipe " .. DOT .. " 0/1 materials ready")
	T.isFalse(w.emptyState:IsShown())
	T.isTrue(w.colHeader:IsShown())
	T.isTrue(w.scrollFrame:IsShown())
	T.isTrue(w.clearBtn:IsEnabled())

	T.equal(#world.sounds, 1)
	T.equal(world.sounds[1], 206497)

	local blocks = UI.GetRecipeBlocks()
	local block = blocks[1]
	T.isTrue(block:IsShown())
	T.equal(block.name:GetText(), "Runed Copper Rod")
	T.equal(block.icon._texture, 135139)
	T.equal(block.icon._width, 20)
	T.equal(block.icon._height, 20)
	T.equal(block.qtyBox:GetText(), "1")
	T.isFalse(block.minusBtn:IsEnabled())
	T.isTrue(block.plusBtn:IsEnabled())
	T.equal(block.collapseBtn.icon._atlas, "common-icon-minus")
	T.equal(#block.mats, 1)

	local row = block.mats[1]
	T.isTrue(row:IsShown())
	T.equal(row.icon._texture, 133214)
	T.equal(row.icon._width, 16)
	T.equal(row.icon._height, 16)
	T.equal(row.name:GetText(), "Copper Bar")
	T.equal(row.bag:GetText(), "0")
	T.equal(row.bank:GetText(), "0")
	T.equal(row.need:GetText(), "1")
	T.isTrue(row.need:IsShown())
	T.isFalse(row.check:IsShown())

	-- Layout: 26 header + 2 gap + 21 material + 4 bottom padding.
	T.equal(block:GetHeight(), 77)
	T.equal(block._width, 282)
	T.equal(w.content:GetHeight(), 77)
	T.equal(w.content._width, 282)
	local point, relativeTo, relativePoint, x, y = block:GetPoint(1)
	T.equal(point, "TOPLEFT")
	T.isTrue(relativeTo == w.content)
	T.equal(x, 0)
	T.equal(y, 0)

	-- Adding the same recipe again increments the quantity and refreshes the row.
	button:Click()
	T.equal(#UI.GetDB().recipes, 1)
	T.equal(UI.GetDB().recipes[1].quantity, 2)
	T.equal(#UI.GetRecipeBlocks(), 1)
	T.equal(block.qtyBox:GetText(), "2")
	T.equal(row.bag:GetText(), "0")
	T.equal(row.need:GetText(), "2")
	T.isTrue(block.minusBtn:IsEnabled())
	T.equal(#world.sounds, 2)
	T.equal(world.sounds[2], 206497)
end)

T.test("multiple recipes stack in order, share pooled blocks and total materials", function()
	local world, UI, w, tracker = Setup({ schematics = MakeSchematics() })
	SeedItems(world)
	AddRecipe(world, 100)
	AddRecipe(world, 200)
	AddRecipe(world, 100)
	local db = UI.GetDB()
	T.equal(#db.recipes, 2)
	T.equal(db.recipes[1].recipeID, 100)
	T.equal(db.recipes[1].quantity, 2)
	T.equal(db.recipes[2].recipeID, 200)
	T.equal(db.recipes[2].quantity, 1)

	world.itemCounts[2840] = 3
	world.itemCounts[2589] = 1
	RefreshInventory(world)

	T.equal(w.summary:GetText(), "2 recipes " .. DOT .. " 2/3 materials ready")
	T.deepEqual(w.summary._textColor, { 0.79, 0.66, 0.36, 1 })

	local blocks = UI.GetRecipeBlocks()
	T.equal(#blocks, 2)
	-- Taller two-reagent block keeps the steppers at the same header height.
	T.equal(blocks[2].plusBtn._pointsById.RIGHT.relativePoint, "TOPRIGHT")
	T.equal(blocks[2].plusBtn._pointsById.RIGHT.y, -13)
	local art = Fake.TEMPLATE_ART
	T.equal(-blocks[2].qtyBox._pointsById.RIGHT.x - art.InputBoxRightSpill,
		-blocks[2].minusBtn._pointsById.RIGHT.x - art.InputBoxLeftSpill,
		"visible input gaps stay equal on the taller block")
	-- A faint 1 px gold divider sits above every recipe after the first.
	T.isFalse(blocks[1].divider:IsShown())
	T.isTrue(blocks[2].divider:IsShown())
	T.equal(blocks[2].divider:GetHeight(), 1)
	T.deepEqual(blocks[2].divider._colorTexture, { 0.78, 0.64, 0.29, 0.16 })
	T.equal(blocks[1]:GetHeight(), 77)
	T.equal(blocks[2]:GetHeight(), 98)
	T.equal(w.content:GetHeight(), 175)
	local point, relativeTo, relativePoint, x, y = blocks[2]:GetPoint(1)
	T.equal(point, "TOPLEFT")
	T.isTrue(relativeTo == w.content)
	T.equal(x, 0)
	T.equal(y, -77)

	-- Recipe 100: copper bag 3 / bank 0, needed 2 -> ready.
	local copperA = blocks[1].mats[1]
	T.equal(copperA.bag:GetText(), "3")
	T.equal(copperA.bank:GetText(), "0")
	T.equal(copperA.need:IsShown(), false)
	T.isTrue(copperA.check:IsShown())
	T.equal(copperA.bag._textColor[1], 0.55)
	T.deepEqual(copperA.bag._textColor, { 0.55, 0.89, 0.49, 1 })

	-- Recipe 200 row 1: copper ready.
	local copperB = blocks[2].mats[1]
	T.equal(copperB.bag:GetText(), "3")
	T.equal(copperB.bank:GetText(), "0")
	T.equal(copperB.need:IsShown(), false)
	T.isTrue(copperB.check:IsShown())

	-- Recipe 200 row 2: linen bag 1 / bank 0, needed 2 -> 1 still needed.
	local clothB = blocks[2].mats[2]
	T.equal(clothB.name:GetText(), "Linen Cloth")
	T.equal(clothB.bag:GetText(), "1")
	T.equal(clothB.bank:GetText(), "0")
	T.equal(clothB.need:GetText(), "1")
	T.isTrue(clothB.need:IsShown())
	T.isFalse(clothB.check:IsShown())
	T.deepEqual(clothB.bag._textColor, { 0.95, 0.93, 0.87, 1 })
	T.deepEqual(clothB.need._textColor, { 1.00, 0.416, 0.341, 1 })
	T.equal(clothB.separator:GetText(), " / ")
	T.equal(clothB.icon._texture, 132889)
	T.equal(clothB.icon._width, 16)
	T.equal(clothB.icon._height, 16)
	-- The row spans the block width minus the 22px indent on the left.
	local left = clothB._pointsById.TOPLEFT
	T.equal(left.x, 22)
	T.equal(clothB._pointsById.TOPRIGHT.x, 0)
	T.equal(left.y, -(26 + 21))
end)

--------------------------------------------------------------------------------
-- Quantity controls
--------------------------------------------------------------------------------

T.suite("UI smoke: quantity controls")

T.test("typing a quantity commits on Enter, clamps and reverts bad input", function()
	local world, UI, w, tracker = Setup({ schematics = MakeSchematics() })
	SeedItems(world)
	AddRecipe(world, 100)
	local db = UI.GetDB()
	local block = Block(UI, 1)
	local box = block.qtyBox
	T.equal(box._maxLetters, 3)
	T.equal(box._numeric, true)
	T.equal(box._autoFocus, false)
	T.equal(box._justifyH, "CENTER")
	T.equal(box._font, "GameFontNormal")

	-- 12
	box:SetFocus()
	box:SetText("12")
	T.equal(db.recipes[1].quantity, 1, "typing alone does not change the quantity")
	box:_invoke("OnEnterPressed", box)
	T.equal(db.recipes[1].quantity, 12)
	T.equal(box:GetText(), "12")
	T.isFalse(box:HasFocus())
	T.equal(block.mats[1].need:GetText(), "12")

	-- 0 clamps to 1
	box:SetFocus()
	box:SetText("0")
	box:_invoke("OnEnterPressed", box)
	T.equal(db.recipes[1].quantity, 1)
	T.equal(box:GetText(), "1")
	T.isFalse(block.minusBtn:IsEnabled())

	-- 5000 clamps to 999
	box:SetFocus()
	box:SetText("5000")
	box:_invoke("OnEnterPressed", box)
	T.equal(db.recipes[1].quantity, 999)
	T.equal(box:GetText(), "999")
	T.isFalse(block.plusBtn:IsEnabled())

	-- Junk reverts to the current value
	box:SetFocus()
	box:SetText("abc")
	box:_invoke("OnEnterPressed", box)
	T.equal(db.recipes[1].quantity, 999)
	T.equal(box:GetText(), "999")
	T.isFalse(box:HasFocus())

	-- Empty reverts
	box:SetFocus()
	box:SetText("")
	box:_invoke("OnEnterPressed", box)
	T.equal(db.recipes[1].quantity, 999)
	T.equal(box:GetText(), "999")

	-- Escape reverts without committing
	box:SetFocus()
	box:SetText("55")
	box:_invoke("OnEscapePressed", box)
	T.isFalse(box:HasFocus())
	T.equal(box:GetText(), "999")
	T.equal(db.recipes[1].quantity, 999)

	-- Losing focus commits
	box:SetFocus()
	T.isTrue(box._highlighted >= 1, "focusing should highlight the text")
	box:SetText("7")
	box:ClearFocus()
	T.equal(db.recipes[1].quantity, 7)
	T.equal(box:GetText(), "7")

	-- A refresh while typing must not overwrite the text being edited
	box:SetFocus()
	box:SetText("45")
	RefreshInventory(world)
	T.equal(box:GetText(), "45")
	T.equal(db.recipes[1].quantity, 7)
	box:_invoke("OnEnterPressed", box)
	T.equal(db.recipes[1].quantity, 45)
	T.equal(box:GetText(), "45")

	-- Fractional input floors
	box:SetFocus()
	box:SetText("3.9")
	box:_invoke("OnEnterPressed", box)
	T.equal(db.recipes[1].quantity, 3)
	T.equal(block.mats[1].need:GetText(), "3")
end)

T.test("minus and plus buttons step the quantity and disable at the bounds", function()
	local world, UI, w, tracker = Setup({ schematics = MakeSchematics() })
	SeedItems(world)
	AddRecipe(world, 100)
	local db = UI.GetDB()
	local block = Block(UI, 1)

	T.isFalse(block.minusBtn:IsEnabled())
	T.isTrue(block.plusBtn:IsEnabled())
	block.minusBtn:Click()
	T.equal(db.recipes[1].quantity, 1, "disabled minus does nothing")

	block.plusBtn:Click()
	T.equal(db.recipes[1].quantity, 2)
	T.equal(block.qtyBox:GetText(), "2")
	T.isTrue(block.minusBtn:IsEnabled())

	block.minusBtn:Click()
	T.equal(db.recipes[1].quantity, 1)
	T.isFalse(block.minusBtn:IsEnabled())

	block.qtyBox:SetFocus()
	block.qtyBox:SetText("999")
	block.qtyBox:_invoke("OnEnterPressed", block.qtyBox)
	T.isFalse(block.plusBtn:IsEnabled())
	T.isTrue(block.minusBtn:IsEnabled())
	block.plusBtn:Click()
	T.equal(db.recipes[1].quantity, 999, "disabled plus does nothing")

	block.minusBtn:Click()
	T.equal(db.recipes[1].quantity, 998)
	T.isTrue(block.plusBtn:IsEnabled())
end)

T.test("quantity stepper uses the plain native red button with gold text and clear spacing", function()
	local world, UI, w, tracker = Setup({ schematics = MakeSchematics() })
	SeedItems(world)
	AddRecipe(world, 100)
	local block = Block(UI, 1)
	local plus, minus, box = block.plusBtn, block.minusBtn, block.qtyBox

	-- Same plain native red button as "Clear list"; the template has no baked
	-- glyph (unlike UIPanelHideButtonNoScripts, which carries a minus).
	T.equal(Fake.BakedGlyph[plus._template], nil)
	T.equal(plus._template, "UIPanelButtonTemplate")
	T.equal(minus._template, "UIPanelButtonTemplate")
	T.equal(w.clearBtn._template, "UIPanelButtonTemplate")
	T.equal(plus:GetText(), "+")
	T.equal(minus:GetText(), "-")
	T.equal(plus._width, 24)
	T.equal(plus._height, 22)

	-- Remove uses the native baked x (RedButton-Exit) on the left next to the
	-- icon, away from the +/- steppers.
	T.equal(Fake.BakedGlyph[block.removeBtn._template], "x")
	T.equal(block.removeBtn._template, "UIPanelCloseButtonNoScripts")
	T.equal(block.removeBtn._pointsById.TOPLEFT.relativeTo, block)
	T.equal(block.removeBtn._pointsById.TOPLEFT.x, 20)
	T.equal(block.icon._pointsById.TOPLEFT.x, 46)

	-- Visible gaps computed from the mirror's template art, not copied offsets:
	-- the input's right art sits inside its frame, left art spills 5 px out.
	local art = Fake.TEMPLATE_ART
	local gapRight = -box._pointsById.RIGHT.x - art.InputBoxRightSpill
	local gapLeft = -minus._pointsById.RIGHT.x - art.InputBoxLeftSpill
	T.equal(gapRight, gapLeft, "equal visible gaps on both sides of the input")
	T.equal(gapRight, 4)

	-- block RIGHT is the centre of the whole block, so the steppers anchor to
	-- TOPRIGHT with a fixed header-centre offset (-13) that stays level with
	-- the icon and name no matter how many material rows the block has.
	T.equal(plus._pointsById.RIGHT.x, -2)
	T.equal(plus._pointsById.RIGHT.relativePoint, "TOPRIGHT")
	T.equal(plus._pointsById.RIGHT.y, -13)

	-- Disabled minus at quantity 1, then enabled again after clicking plus.
	T.isFalse(minus:IsEnabled())
	plus:Click()
	T.isTrue(minus:IsEnabled())
end)

T.test("pressing Enter commits the quantity exactly once", function()
	local world, UI, w, tracker = Setup({ schematics = MakeSchematics() })
	SeedItems(world)
	AddRecipe(world, 200)
	local block = Block(UI, 1)
	local box = block.qtyBox
	-- Recipe 200 has two reagents (two calls each) plus one output count,
	-- so one refresh costs five count calls.
	local before = #world.countCalls
	box:SetFocus()
	box:SetText("3")
	box:_invoke("OnEnterPressed", box)
	T.equal(UI.GetDB().recipes[1].quantity, 3)
	T.equal(#world.countCalls - before, 5, "one refresh, not one per commit path")
	T.isFalse(box:HasFocus())
	T.equal(box:GetText(), "3")
end)

T.test("a focused quantity box is abandoned when its block is reused for another recipe", function()
	local world, UI, w, tracker = Setup({ schematics = MakeSchematics() })
	SeedItems(world)
	AddRecipe(world, 100)
	AddRecipe(world, 200)
	local blocks = UI.GetRecipeBlocks()
	local box = blocks[1].qtyBox
	box:SetFocus()
	box:SetText("45")
	T.equal(UI.GetDB().recipes[1].quantity, 1, "typing alone does not commit")

	-- Removing recipe 100 reuses block 1 for recipe 200 while the box is
	-- focused and showing "45".
	blocks[1].removeBtn:Click()
	local db = UI.GetDB()
	T.equal(#db.recipes, 1)
	T.equal(db.recipes[1].recipeID, 200)
	T.equal(db.recipes[1].quantity, 1, "the typed value must not land on recipe 200")
	T.isFalse(box:HasFocus(), "the stale edit loses focus")
	T.equal(box:GetText(), "1")
	T.equal(blocks[1].name:GetText(), "Handstitched Linen Britches")

	-- A late Enter on the abandoned box changes nothing.
	box:_invoke("OnEnterPressed", box)
	T.equal(db.recipes[1].quantity, 1)
	T.equal(box:GetText(), "1")
end)

T.test("crafting the output reduces remaining materials and shows Done", function()
	local world, UI, w, tracker = Setup({ schematics = MakeSchematics() })
	SeedItems(world)
	-- Pre-existing output in bags is the baseline, never counted as crafted.
	world.itemCounts[6218] = 10
	local button = SelectRecipe(world, 100)
	button:Click()
	local db = UI.GetDB()
	local block = Block(UI, 1)
	block.qtyBox:SetFocus()
	block.qtyBox:SetText("5")
	block.qtyBox:_invoke("OnEnterPressed", block.qtyBox)
	T.equal(db.recipes[1].quantity, 5)
	T.equal(db.recipes[1].crafted, 0)
	T.isFalse(block.progressBtn:IsShown())
	T.equal(block.mats[1].need:GetText(), "5")

	-- Two crafts made: output 10 -> 12, only 3 crafts of copper remain.
	world.itemCounts[6218] = 12
	RefreshInventory(world)
	T.equal(db.recipes[1].crafted, 2)
	T.isTrue(block.progressBtn:IsShown())
	T.equal(block.progressBtn.text:GetText(), "2/5")
	T.equal(block.mats[1].need:GetText(), "3")
	T.equal(TooltipFor(world, block.progressBtn).lines[1].text,
		"Crafted 2 of 5 - click to reset progress")

	-- Selling or using the output does not erase progress; the new count is
	-- the baseline for the next increase.
	world.itemCounts[6218] = 0
	RefreshInventory(world)
	T.equal(db.recipes[1].crafted, 2)
	T.equal(block.mats[1].need:GetText(), "3")

	-- Three more crafts reach the target.
	world.itemCounts[6218] = 3
	RefreshInventory(world)
	T.equal(db.recipes[1].crafted, 5)
	T.equal(block.progressBtn.text:GetText(), "Done")
	T.isFalse(block.mats[1]:IsShown())
	T.equal(block:GetHeight(), 52)
	T.equal(w.summary:GetText(), "1 recipe " .. DOT .. " all done")
	T.deepEqual(w.summary._textColor, { 0.435, 0.886, 0.369, 1 })

	-- Clicking Done resets progress and re-baselines at the current count.
	block.progressBtn:Click()
	T.equal(db.recipes[1].crafted, 0)
	T.equal(db.recipes[1].lastOutputCount, 3)
	T.isTrue(block.mats[1]:IsShown())
	T.equal(block.mats[1].need:GetText(), "5")
	T.equal(block:GetHeight(), 77)
end)

--------------------------------------------------------------------------------
-- Remove, clear and collapse
--------------------------------------------------------------------------------

T.suite("UI smoke: remove, clear and collapse")

T.test("remove drops one recipe instantly and Clear list asks for confirmation", function()
	local world, UI, w, tracker = Setup({ schematics = MakeSchematics() })
	SeedItems(world)
	AddRecipe(world, 100)
	AddRecipe(world, 200)
	AddRecipe(world, 200)
	local db = UI.GetDB()
	T.equal(#db.recipes, 2)
	T.equal(db.recipes[1].recipeID, 100)
	T.equal(db.recipes[2].quantity, 2)

	local blocks = UI.GetRecipeBlocks()
	blocks[1].removeBtn:Click()
	T.equal(#UI.GetDB().recipes, 1)
	T.equal(UI.GetDB().recipes[1].recipeID, 200)
	T.equal(blocks[1].recipeID, 200)
	T.equal(blocks[1].name:GetText(), "Handstitched Linen Britches")
	T.equal(blocks[1].qtyBox:GetText(), "2")
	T.equal(blocks[1].mats[2].name:GetText(), "Linen Cloth")
	T.isTrue(blocks[1]:IsShown())
	T.isFalse(blocks[2]:IsShown())
	T.equal(w.content:GetHeight(), 98)
	T.equal(w.summary:GetText(), "1 recipe " .. DOT .. " 0/2 materials ready")

	-- Clear list opens the confirmation popup and does not clear yet.
	T.equal(world.popupsShown, 0)
	w.clearBtn:Click()
	T.equal(world.popupsShown, 1)
	local popup = world.lastPopup
	T.equal(popup.which, "SUPPLECRAFTER_CONFIRM_CLEAR")
	T.equal(popup.dialog.text, "Remove all tracked recipes?")
	T.equal(popup.dialog.button1, "Yes")
	T.equal(popup.dialog.button2, "No")
	T.equal(popup.dialog.timeout, 0)
	T.equal(popup.dialog.whileDead, true)
	T.equal(popup.dialog.hideOnEscape, true)
	T.equal(popup.dialog.preferredIndex, 3)
	T.equal(#UI.GetDB().recipes, 1, "nothing is removed until Yes is pressed")

	Fake.AcceptPopup(world)
	T.equal(#UI.GetDB().recipes, 0)
	T.equal(w.summary:GetText(), "No recipes tracked")
	T.deepEqual(w.summary._textColor, { 0.79, 0.66, 0.36, 1 })
	T.isTrue(w.emptyState:IsShown())
	T.isFalse(w.colHeader:IsShown())
	T.isFalse(w.scrollFrame:IsShown())
	T.isFalse(w.clearBtn:IsEnabled())
	T.isFalse(blocks[1]:IsShown())

	-- The disabled Clear list button does nothing.
	w.clearBtn:Click()
	T.equal(world.popupsShown, 1)

	-- Add again, open the popup and leave it unanswered: the list must stay.
	AddRecipe(world, 100)
	w.clearBtn:Click()
	T.equal(world.popupsShown, 2)
	T.equal(#UI.GetDB().recipes, 1)
	T.isTrue(blocks[1]:IsShown())
	T.equal(blocks[1].recipeID, 100)
	T.equal(blocks[1].name:GetText(), "Runed Copper Rod")
end)

T.test("collapsing a recipe hides its materials, plays a sound and reflows the list", function()
	local world, UI, w, tracker = Setup({ schematics = MakeSchematics() })
	SeedItems(world)
	AddRecipe(world, 200)
	local db = UI.GetDB()
	local block = Block(UI, 1)
	T.equal(block:GetHeight(), 98)
	T.isTrue(block.mats[1]:IsShown())
	T.isTrue(block.mats[2]:IsShown())

	local sounds = #world.sounds
	block.collapseBtn:Click()
	T.equal(db.recipes[1].collapsed, true)
	T.isFalse(block.mats[1]:IsShown())
	T.isFalse(block.mats[2]:IsShown())
	T.equal(block:GetHeight(), 52)
	T.equal(w.content:GetHeight(), 52)
	T.equal(block.collapseBtn.icon._atlas, "common-icon-plus")
	T.equal(#world.sounds, sounds + 1)
	T.equal(world.sounds[#world.sounds], 856)

	-- A second recipe stacks below the collapsed first one.
	AddRecipe(world, 100)
	local blocks = UI.GetRecipeBlocks()
	T.equal(blocks[1]:GetHeight(), 52)
	T.equal(blocks[2]:GetHeight(), 77)
	local point, relativeTo, relativePoint, x, y = blocks[2]:GetPoint(1)
	T.equal(point, "TOPLEFT")
	T.isTrue(relativeTo == w.content)
	T.equal(x, 0)
	T.equal(y, -52)
	T.equal(w.content:GetHeight(), 52 + 77)
	T.equal(blocks[1].collapseBtn.icon._atlas, "common-icon-plus")
	T.equal(blocks[2].collapseBtn.icon._atlas, "common-icon-minus")

	-- Collapse the second one too.
	blocks[2].collapseBtn:Click()
	T.equal(UI.GetDB().recipes[2].collapsed, true)
	T.equal(w.content:GetHeight(), 104)

	-- Expand the first one again; the second moves down.
	blocks[1].collapseBtn:Click()
	T.equal(UI.GetDB().recipes[1].collapsed, false)
	T.equal(blocks[1]:GetHeight(), 98)
	T.isTrue(blocks[1].mats[1]:IsShown())
	T.isTrue(blocks[1].mats[2]:IsShown())
	local _, _, _, x2, y2 = blocks[2]:GetPoint(1)
	T.equal(x2, 0)
	T.equal(y2, -98)
	T.equal(w.content:GetHeight(), 98 + 52)
end)

--------------------------------------------------------------------------------
-- Lock, drag and resize
--------------------------------------------------------------------------------

T.suite("UI smoke: lock, drag and resize")

T.test("lock stops dragging and resizing, dims the grip, plays a sound and persists", function()
	local world, UI, w, tracker = Setup({ schematics = MakeSchematics() })
	T.equal(w.grip:IsEnabled(), true)
	T.equal(w.grip:IsMouseEnabled(), true)
	T.equal(w.grip:GetAlpha(), 1)
	T.isTrue(tracker:IsMovable())

	-- Always unlocked while so.
	tracker:_invoke("OnDragStart", tracker)
	T.isTrue(tracker:IsMoving())
	tracker:StopMovingOrSizing()

	local sounds = #world.sounds
	w.lockCheck:Click()
	T.equal(UI.GetDB().window.locked, true)
	T.equal(w.lockCheck:GetChecked(), true)
	T.isFalse(tracker:IsMovable())
	T.isFalse(w.grip:IsEnabled())
	T.isFalse(w.grip:IsMouseEnabled())
	T.equal(w.grip:GetAlpha(), 0.25)
	T.equal(#world.sounds, sounds + 1)
	T.equal(world.sounds[#world.sounds], 856)

	-- Dragging is refused while locked.
	tracker:_invoke("OnDragStart", tracker)
	T.isFalse(tracker:IsMoving())
	-- The grip refuses to start sizing while disabled.
	w.grip:_invoke("OnMouseDown", w.grip)
	T.isFalse(w.grip.isActive == true)
	T.isFalse(tracker._sizing == true)

	-- Reload: still locked.
	local saved = _G.SuppleCrafterDB
	local world2, UI2, w2, tracker2 = Setup({ schematics = MakeSchematics() }, saved)
	T.equal(UI2.GetDB().window.locked, true)
	T.equal(w2.lockCheck:GetChecked(), true)
	T.isFalse(tracker2:IsMovable())
	T.isFalse(w2.grip:IsEnabled())
	T.isFalse(w2.grip:IsMouseEnabled())
	T.equal(w2.grip:GetAlpha(), 0.25)

	-- Unlocking restores everything.
	w2.lockCheck:Click()
	T.equal(UI2.GetDB().window.locked, false)
	T.equal(w2.lockCheck:GetChecked(), false)
	T.isTrue(tracker2:IsMovable())
	T.isTrue(w2.grip:IsEnabled())
	T.isTrue(w2.grip:IsMouseEnabled())
	T.equal(w2.grip:GetAlpha(), 1)
	tracker2:_invoke("OnDragStart", tracker2)
	T.isTrue(tracker2:IsMoving())
end)

T.test("dragging and resizing save position and size and restore after reload", function()
	local world, UI, w, tracker = Setup({ schematics = MakeSchematics() })
	SeedItems(world)
	AddRecipe(world, 100)

	-- Drag.
	tracker:_invoke("OnDragStart", tracker)
	T.isTrue(tracker:IsMoving())
	-- WoW leaves a single anchor after a drag; mirror that here.
	tracker:ClearAllPoints()
	tracker:SetPoint("TOPLEFT", _G.UIParent, "TOPLEFT", 120, -80)
	tracker:_invoke("OnDragStop", tracker)
	T.isFalse(tracker:IsMoving())
	local win = UI.GetDB().window
	T.equal(win.point, "TOPLEFT")
	T.equal(win.relativePoint, "TOPLEFT")
	T.equal(win.x, 120)
	T.equal(win.y, -80)
	T.equal(win.width, 332)
	T.equal(win.height, 384)

	-- Resize: size saves on release, not while the mouse is held.
	w.grip:_invoke("OnMouseDown", w.grip)
	T.isTrue(w.grip.isActive)
	tracker:SetSize(460, 520)
	T.equal(tracker:GetWidth(), 460)
	T.equal(tracker:GetHeight(), 520)
	T.equal(w.content:GetWidth(), 410)
	T.equal(win.width, 332)
	w.grip:_invoke("OnMouseUp", w.grip)
	T.equal(w.grip.isActive, false)
	T.equal(win.width, 460)
	T.equal(win.height, 520)
	T.equal(w.content:GetWidth(), 410)
	T.equal(w.content._width, 410)

	-- Clamps to the resize bounds.
	w.grip:_invoke("OnMouseDown", w.grip)
	tracker:SetSize(100, 50)
	T.equal(tracker:GetWidth(), 270)
	T.equal(tracker:GetHeight(), 200)
	T.equal(w.content:GetWidth(), 220)
	tracker:SetSize(5000, 5000)
	T.equal(tracker:GetWidth(), 1200)
	T.equal(tracker:GetHeight(), 1000)
	T.equal(w.content:GetWidth(), 1150)
	tracker:SetSize(400, 450)
	w.grip:_invoke("OnMouseUp", w.grip)
	T.equal(win.width, 400)
	T.equal(win.height, 450)
	T.equal(w.content:GetWidth(), 350)

	-- Reload restores size, position and the recipes.
	local saved = _G.SuppleCrafterDB
	local world2, UI2, w2, tracker2 = Setup({ schematics = MakeSchematics() }, saved)
	local point, relativeTo, relativePoint, x, y = tracker2:GetPoint(1)
	T.equal(point, "TOPLEFT")
	T.isTrue(relativeTo == _G.UIParent)
	T.equal(relativePoint, "TOPLEFT")
	T.equal(x, 120)
	T.equal(y, -80)
	T.equal(tracker2:GetWidth(), 400)
	T.equal(tracker2:GetHeight(), 450)
	T.equal(w2.content:GetWidth(), 350)
	T.equal(#UI2.GetDB().recipes, 1)
	T.isTrue(Block(UI2, 1):IsShown())
end)

--------------------------------------------------------------------------------
-- Inventory refresh and item data
--------------------------------------------------------------------------------

T.suite("UI smoke: inventory and item data")

T.test("inventory events debounce one refresh that updates bag, bank, need, checks and summary", function()
	local world, UI, w, tracker = Setup({ schematics = MakeSchematics() })
	SeedItems(world)
	AddRecipe(world, 200)
	local block = Block(UI, 1)
	local copper, cloth = block.mats[1], block.mats[2]
	T.equal(copper.bag:GetText(), "0")
	T.equal(copper.bank:GetText(), "0")
	T.equal(copper.need:GetText(), "1")
	T.equal(cloth.bag:GetText(), "0")
	T.equal(cloth.bank:GetText(), "0")
	T.equal(cloth.need:GetText(), "2")
	T.equal(w.summary:GetText(), "1 recipe " .. DOT .. " 0/2 materials ready")

	-- Four inventory events in a row produce a single timer.
	world.itemCounts[2840] = 1
	world.itemCounts[2589] = 1
	local timersBefore = #world.timers
	Fake.FireEvent(world, "BAG_UPDATE_DELAYED")
	Fake.FireEvent(world, "PLAYERBANKSLOTS_CHANGED")
	Fake.FireEvent(world, "ITEM_COUNT_CHANGED", 2840)
	Fake.FireEvent(world, "BANK_TABS_CHANGED")
	T.equal(#world.timers - timersBefore, 1, "events share one pending timer")
	T.equal(world.timers[timersBefore + 1].seconds, 0.15)
	T.equal(copper.bag:GetText(), "0", "display waits for the timer")

	Fake.RunTimers(world)
	T.equal(world.timersRun, 1)
	T.equal(copper.bag:GetText(), "1")
	T.equal(copper.bank:GetText(), "0")
	T.isFalse(copper.need:IsShown())
	T.isTrue(copper.check:IsShown())
	T.equal(copper.check._atlas, "ui-questtracker-tracker-check")
	T.equal(copper.check._width, 14)
	T.deepEqual(copper.check._vertexColor, { 0.435, 0.886, 0.369, 1 })
	T.deepEqual(copper.bag._textColor, { 0.55, 0.89, 0.49, 1 })

	T.equal(cloth.bag:GetText(), "1")
	T.equal(cloth.need:GetText(), "1")
	T.isTrue(cloth.need:IsShown())
	T.isFalse(cloth.check:IsShown())
	T.deepEqual(cloth.bag._textColor, { 0.95, 0.93, 0.87, 1 })
	T.equal(w.summary:GetText(), "1 recipe " .. DOT .. " 1/2 materials ready")
	T.deepEqual(w.summary._textColor, { 0.79, 0.66, 0.36, 1 })

	-- All materials ready turns the summary green; the last linen sits in the bank.
	world.itemCounts[2589] = 1
	world.itemBankCounts[2589] = 1
	RefreshInventory(world)
	T.equal(cloth.bag:GetText(), "1")
	T.equal(cloth.bank:GetText(), "1")
	T.isFalse(cloth.need:IsShown())
	T.isTrue(cloth.check:IsShown())
	T.equal(w.summary:GetText(), "1 recipe " .. DOT .. " all materials ready")
	T.deepEqual(w.summary._textColor, { 0.435, 0.886, 0.369, 1 })

	-- Surplus shows the real bag count and never a negative remainder.
	world.itemCounts[2840] = 50
	RefreshInventory(world)
	T.equal(copper.bag:GetText(), "50")
	T.equal(copper.need:IsShown(), false)
	T.isTrue(copper.check:IsShown())
	T.equal(w.summary:GetText(), "1 recipe " .. DOT .. " all materials ready")

	-- Losing materials goes back to red remainders.
	world.itemCounts[2840] = 0
	world.itemCounts[2589] = 0
	world.itemBankCounts[2589] = 0
	RefreshInventory(world)
	T.equal(copper.bag:GetText(), "0")
	T.equal(copper.need:GetText(), "1")
	T.isTrue(copper.need:IsShown())
	T.isFalse(copper.check:IsShown())
	T.equal(w.summary:GetText(), "1 recipe " .. DOT .. " 0/2 materials ready")

	-- PLAYER_ENTERING_WORLD refreshes at once without a timer.
	world.itemCounts[2840] = 1
	local timersAfter = #world.timers
	Fake.FireEvent(world, "PLAYER_ENTERING_WORLD")
	T.equal(#world.timers, timersAfter)
	T.equal(copper.bag:GetText(), "1")

	-- Failing count lookups count as zero owned instead of erroring.
	world.opts.throwItemCounts = true
	RefreshInventory(world)
	T.equal(copper.bag:GetText(), "0")
	T.equal(w.summary:GetText(), "1 recipe " .. DOT .. " 0/2 materials ready")
	world.opts.throwItemCounts = false
end)

T.test("unknown names and icons are filled in when item data arrives later", function()
	local schematic = {
		outputItemID = 6218,
		reagentSlotSchematics = { BasicSlot(2840, 1) },
	}
	local world, UI, w, tracker = Setup({ schematics = { [100] = schematic } })
	local button = SelectRecipe(world, 100)
	button:Click()
	local db = UI.GetDB()
	local entry = db.recipes[1]
	T.equal(entry.name, "Recipe 100")
	T.equal(entry.icon, nil)
	T.equal(entry.outputItemID, 6218)
	T.equal(entry.reagents[1].name, "Unknown item")
	T.equal(entry.reagents[1].icon, nil)

	local block = Block(UI, 1)
	T.equal(block.name:GetText(), "Recipe 100")
	T.equal(block.icon._texture, QUESTION_MARK)
	T.equal(block.mats[1].name:GetText(), "Unknown item")
	T.equal(block.mats[1].icon._texture, QUESTION_MARK)

	-- Without a display item ID the tooltip falls back to the plain name line.
	local row = block.mats[1]
	row.reagent.displayItemID = nil
	row:_invoke("OnEnter", row)
	T.isTrue(world.tooltip.shown)
	T.isNil(world.tooltip.itemID)
	T.equal(world.tooltip.lines[1].text, "Unknown item")
	row:_invoke("OnLeave", row)
	T.isFalse(world.tooltip.shown)

	-- Item data arrives; the next refresh repairs names, icons and the saved data.
	world.itemNames[2840] = "Copper Bar"
	world.itemNames[6218] = "Runed Copper Rod"
	world.itemIcons[2840] = 133214
	world.itemIcons[6218] = 133160
	Fake.FireEvent(world, "ITEM_DATA_LOAD_RESULT", 2840, true)
	Fake.RunTimers(world)
	T.equal(block.icon._texture, 133160)
	T.equal(block.mats[1].name:GetText(), "Copper Bar")
	T.equal(block.mats[1].icon._texture, 133214)
	T.equal(db.recipes[1].icon, 133160)
	T.equal(db.recipes[1].reagents[1].name, "Copper Bar")
	T.equal(db.recipes[1].reagents[1].icon, 133214)

	-- Now the row tooltip uses the item tooltip.
	row:_invoke("OnEnter", row)
	T.isTrue(world.tooltip.shown)
	T.equal(world.tooltip.itemID, 2840)
	T.equal(world.tooltip.owner, row)
	T.equal(world.tooltip.anchor, "ANCHOR_RIGHT")
	row:_invoke("OnLeave", row)
	T.isFalse(world.tooltip.shown)
end)

T.test("item data arriving while the tracker is hidden is applied on the next show", function()
	local schematic = {
		outputItemID = 6218,
		reagentSlotSchematics = { BasicSlot(2840, 1) },
	}
	local world, UI, w, tracker = Setup({ schematics = { [100] = schematic } })
	local button = SelectRecipe(world, 100)
	button:Click()
	local db = UI.GetDB()
	T.equal(db.recipes[1].reagents[1].name, "Unknown item")

	_G.SlashCmdList.SUPPLECRAFTER("")
	T.isFalse(tracker:IsShown())

	world.itemNames[2840] = "Copper Bar"
	world.itemIcons[2840] = 133214
	world.itemNames[6218] = "Runed Copper Rod"
	world.itemIcons[6218] = 133160
	Fake.FireEvent(world, "ITEM_DATA_LOAD_RESULT", 2840, true)
	Fake.RunTimers(world)
	T.equal(db.recipes[1].reagents[1].name, "Unknown item", "no refresh runs while hidden")

	_G.SlashCmdList.SUPPLECRAFTER("")
	T.isTrue(tracker:IsShown())
	T.equal(db.recipes[1].reagents[1].name, "Copper Bar")
	T.equal(db.recipes[1].reagents[1].icon, 133214)
	T.equal(db.recipes[1].icon, 133160)
	local block = Block(UI, 1)
	T.equal(block.icon._texture, 133160)
	T.equal(block.mats[1].name:GetText(), "Copper Bar")
	T.equal(block.mats[1].icon._texture, 133214)
end)

T.test("throwing item lookups at add time fall back to unknown names and the question mark", function()
	local world, UI, w, tracker = Setup({ schematics = MakeSchematics() })
	SeedItems(world)
	world.opts.throwItemLookups = true
	local button = SelectRecipe(world, 100)
	button:Click()
	local entry = UI.GetDB().recipes[1]
	T.equal(entry.name, "Runed Copper Rod")
	T.equal(entry.icon, 135139, "schematic icon is used without an item lookup")
	T.equal(entry.reagents[1].name, "Unknown item")
	T.equal(entry.reagents[1].icon, nil)
	local row = Block(UI, 1).mats[1]
	T.equal(row.name:GetText(), "Unknown item")
	T.equal(row.icon._texture, QUESTION_MARK)
	world.opts.throwItemLookups = false
	RefreshInventory(world)
	T.equal(Block(UI, 1).mats[1].name:GetText(), "Copper Bar")
	T.equal(Block(UI, 1).mats[1].icon._texture, 133214)
end)

--------------------------------------------------------------------------------
-- Failure paths for the Add button
--------------------------------------------------------------------------------

T.suite("UI smoke: Add button failure paths")

T.test("missing, throwing and reagentless schematics print a message and add nothing", function()
	local world, UI, w, tracker = Setup({ schematics = MakeSchematics() })
	local button = SelectRecipe(world, 100)
	local prints = #world.prints

	-- Missing schematic.
	world.schematics[100] = nil
	button:Click()
	T.equal(#UI.GetDB().recipes, 0)
	T.equal(#world.prints, prints + 1)
	T.contains(LastPrint(world), "Could not read this recipe's reagents.")
	T.equal(#world.sounds, 0)

	-- A recipe whose only slot is optional has no trackable reagents.
	world.schematics[100] = {
		name = "Runed Copper Rod",
		reagentSlotSchematics = {
			{ reagentType = 1, required = false, quantityRequired = 1, reagents = { { itemID = 2840 } } },
		},
	}
	button:Click()
	T.equal(#UI.GetDB().recipes, 0)
	T.contains(LastPrint(world), "no trackable reagents")
	T.equal(#world.sounds, 0)

	-- Both lookups throwing.
	world.schematics[100] = { name = "Runed Copper Rod", reagentSlotSchematics = { BasicSlot(2840, 1) } }
	world.opts.schematicError = true
	button:Click()
	T.equal(#UI.GetDB().recipes, 0)
	T.contains(LastPrint(world), "Could not read this recipe's reagents.")
	world.opts.schematicError = false

	-- Recipe info vanished between showing the button and clicking it.
	prints = #world.prints
	world.professions.form.recipeInfo = nil
	button:Click()
	T.equal(#UI.GetDB().recipes, 0)
	T.equal(#world.prints, prints)
	T.equal(#world.sounds, 0)
end)

T.test("falls back to C_TradeSkillUI when ProfessionsUtil is unavailable", function()
	local world, UI, w, tracker = Setup({ schematics = MakeSchematics(), noProfessionsUtil = true })
	T.isNil(_G.ProfessionsUtil)
	SeedItems(world)
	local schematic = world.schematics[100]
	world.tradeSkillSchematics[100] = schematic
	local button = SelectRecipe(world, 100)
	button:Click()
	T.equal(#UI.GetDB().recipes, 1)
	T.equal(world.tradeSkillSchematicCalls[1].recipeID, 100)
	T.equal(world.tradeSkillSchematicCalls[1].isRecraft, false)
	T.equal(#world.schematicCalls, 0)
	T.equal(UI.GetDB().recipes[1].name, "Runed Copper Rod")
	T.equal(UI.GetDB().recipes[1].reagents[1].name, "Copper Bar")
	T.equal(#world.sounds, 1)
end)

--------------------------------------------------------------------------------
-- Persistence
--------------------------------------------------------------------------------

T.suite("UI smoke: persistence")

T.test("recipes, quantities, collapse, lock, position and size survive a reload", function()
	local world, UI, w, tracker = Setup({ schematics = MakeSchematics() })
	SeedItems(world)
	AddRecipe(world, 100)
	AddRecipe(world, 200)
	AddRecipe(world, 100) -- recipe 100 -> quantity 2, recipe 200 -> quantity 1

	local blocks = UI.GetRecipeBlocks()
	-- Collapse the second recipe (200) and set its quantity to 4.
	blocks[2].collapseBtn:Click()
	blocks[2].qtyBox:SetFocus()
	blocks[2].qtyBox:SetText("4")
	blocks[2].qtyBox:_invoke("OnEnterPressed", blocks[2].qtyBox)
	-- Move, resize and lock.
	tracker:_invoke("OnDragStart", tracker)
	tracker:SetPoint("CENTER", _G.UIParent, "CENTER", -40, 25)
	tracker:_invoke("OnDragStop", tracker)
	w.grip:_invoke("OnMouseDown", w.grip)
	tracker:SetSize(440, 480)
	w.grip:_invoke("OnMouseUp", w.grip)
	w.lockCheck:Click()

	local db = UI.GetDB()
	T.equal(db.recipes[1].quantity, 2)
	T.equal(db.recipes[2].quantity, 4)
	T.equal(db.recipes[2].collapsed, true)
	T.equal(db.window.locked, true)

	local saved = _G.SuppleCrafterDB
	local world2, UI2, w2, tracker2 = Setup({ schematics = MakeSchematics() }, saved)
	local db2 = UI2.GetDB()
	T.isTrue(db2 == saved, "reload reuses the saved table")
	T.equal(#db2.recipes, 2)
	T.equal(db2.recipes[1].recipeID, 100)
	T.equal(db2.recipes[1].quantity, 2)
	T.equal(db2.recipes[2].recipeID, 200)
	T.equal(db2.recipes[2].quantity, 4)
	T.equal(db2.recipes[2].collapsed, true)
	T.equal(db2.hintShown, true)
	T.equal(#world2.prints, 0, "the load hint is not repeated")
	T.equal(#world2.invalidEvents, 0)

	T.isTrue(tracker2:IsShown())
	T.equal(tracker2:GetWidth(), 440)
	T.equal(tracker2:GetHeight(), 480)
	local point, relativeTo, relativePoint, x, y = tracker2:GetPoint(1)
	T.equal(point, "CENTER")
	T.isTrue(relativeTo == _G.UIParent)
	T.equal(relativePoint, "CENTER")
	T.equal(x, -40)
	T.equal(y, 25)
	T.equal(w2.lockCheck:GetChecked(), true)
	T.equal(w2.grip:GetAlpha(), 0.25)
	T.equal(w2.content:GetWidth(), 390)

	local blocks2 = UI2.GetRecipeBlocks()
	T.equal(blocks2[1].qtyBox:GetText(), "2")
	T.equal(blocks2[2].qtyBox:GetText(), "4")
	T.equal(blocks2[2].collapseBtn.icon._atlas, "common-icon-plus")
	T.isFalse(blocks2[2].mats[1]:IsShown())
	T.isTrue(blocks2[1].mats[1]:IsShown())
	-- Totals use the restored quantities: 100 needs 2 copper; 200 needs 4 copper + 8 cloth.
	T.equal(w2.summary:GetText(), "2 recipes " .. DOT .. " 0/3 materials ready")
	T.equal(blocks2[1].mats[1].need:GetText(), "2")
	T.equal(blocks2[2].mats[2].need:GetText(), "8")
	-- Collapsed height: (26 + 2 + 21 + 4) + (26 + 2) = 81.
	T.equal(w2.content:GetHeight(), 77 + 52)
end)

T.test("a hidden tracker stays hidden across reload until /sc or an add", function()
	local world, UI, w, tracker = Setup({ schematics = MakeSchematics() })
	SeedItems(world)
	AddRecipe(world, 100)
	_G.SlashCmdList.SUPPLECRAFTER("")
	T.equal(UI.GetDB().window.shown, false)

	local saved = _G.SuppleCrafterDB
	local world2, UI2, w2, tracker2 = Setup({ schematics = MakeSchematics() }, saved)
	T.isFalse(tracker2:IsShown())
	T.equal(UI2.GetDB().window.shown, false)
	T.equal(#UI2.GetDB().recipes, 1)
	-- State was still built while hidden.
	local block = Block(UI2, 1)
	T.isTrue(block ~= nil)
	T.equal(block.name:GetText(), "Runed Copper Rod")
	T.equal(w2.summary:GetText(), "1 recipe " .. DOT .. " 0/1 materials ready")

	-- /sc brings it back without losing anything.
	_G.SlashCmdList.SUPPLECRAFTER("")
	T.isTrue(tracker2:IsShown())
	T.equal(UI2.GetDB().window.shown, true)
	T.isTrue(block:IsShown())

	-- Hiding again and adding shows it.
	_G.SlashCmdList.SUPPLECRAFTER("")
	T.isFalse(tracker2:IsShown())
	AddRecipe(world2, 100)
	T.isTrue(tracker2:IsShown())
	T.equal(UI2.GetDB().recipes[1].quantity, 2)
end)

T.test("corrupt saved variables are repaired in place without errors", function()
	-- Non-table saved variable.
	local world = Fake.New({ schematics = MakeSchematics() })
	Fake.InstallProfessions(world)
	_G.SuppleCrafterDB = "garbage"
	Fake.LoadAddon(world, root)
	Fake.FireEvent(world, "ADDON_LOADED", "SuppleForever")
	T.equal(type(_G.SuppleCrafterDB), "table")
	Fake.FireEvent(world, "PLAYER_LOGIN")
	Fake.FireEvent(world, "PLAYER_ENTERING_WORLD")
	local tracker = _G.SuppleCrafterFrame
	T.isTrue(tracker:IsShown())
	T.equal(tracker:GetWidth(), 332)
	T.equal(tracker:GetHeight(), 384)
	T.isTrue(world.UI.GetWidgets().emptyState:IsShown())
	T.equal(#world.invalidEvents, 0)

	-- Junk fields inside a table are repaired in place.
	local junk = {
		version = 99,
		hintShown = "yes",
		recipes = {
			"junk",
			{ recipeID = "bad" },
			{
				recipeID = 100,
				name = "Runed Copper Rod",
				quantity = "lots",
				collapsed = "yes",
				icon = false,
				reagents = {
					{ name = 5, quantity = -3, itemIDs = { "2840", 0, -1, "nope" } },
					"junk",
				},
			},
			{
				recipeID = 100,
				name = "Duplicate",
				quantity = 5,
				reagents = { { name = "Dup", itemIDs = { 1 } } },
			},
		},
		window = {
			point = "EVERYWHERE",
			relativePoint = 12,
			x = "a",
			y = "b",
			width = -5,
			height = 99999,
			locked = "y",
			shown = "n",
		},
	}
	local world2, UI2, w2, tracker2 = Setup({ schematics = MakeSchematics() }, junk)
	local db = UI2.GetDB()
	T.isTrue(db == junk, "the saved table is repaired in place")
	T.equal(#db.recipes, 1)
	T.equal(db.recipes[1].recipeID, 100)
	T.equal(db.recipes[1].name, "Runed Copper Rod")
	T.equal(db.recipes[1].quantity, 1)
	T.equal(db.recipes[1].collapsed, false)
	T.deepEqual(db.recipes[1].reagents[1].itemIDs, { 2840 })
	T.equal(db.recipes[1].reagents[1].name, "Unknown item")
	T.equal(db.recipes[1].reagents[1].quantity, 1)
	T.equal(db.window.point, "CENTER")
	T.equal(db.window.relativePoint, "CENTER")
	T.equal(db.window.x, 0)
	T.equal(db.window.y, 0)
	T.equal(db.window.width, 270)
	T.equal(db.window.height, 1000)
	T.equal(db.window.locked, false)
	T.equal(db.window.shown, true)
	T.equal(db.hintShown, true, "non-boolean hintShown was reset and the hint shown once")
	T.equal(#world2.prints, 1)
	T.isTrue(tracker2:IsShown())
	T.equal(tracker2:GetWidth(), 270)
	T.equal(tracker2:GetHeight(), 1000)
	T.equal(w2.summary:GetText(), "1 recipe " .. DOT .. " 0/1 materials ready")
	T.equal(w2.content:GetWidth(), 220)
	T.equal(#world2.invalidEvents, 0)
end)

T.test("events before login are ignored safely", function()
	local world, UI, w, tracker = Setup({ schematics = MakeSchematics() }, nil, true)
	T.isNil(tracker)
	Fake.FireEvent(world, "PLAYER_ENTERING_WORLD")
	Fake.FireEvent(world, "BAG_UPDATE_DELAYED")
	Fake.FireEvent(world, "TRADE_SKILL_SHOW")
	Fake.FireEvent(world, "ITEM_COUNT_CHANGED", 2840)
	Fake.RunTimers(world)
	T.isNil(_G.SuppleCrafterFrame)
	T.equal(#world.invalidEvents, 0)
	-- Now log in.
	Fake.FireEvent(world, "PLAYER_LOGIN")
	Fake.FireEvent(world, "PLAYER_ENTERING_WORLD")
	tracker = _G.SuppleCrafterFrame
	T.isTrue(tracker ~= nil)
	T.isTrue(tracker:IsShown())
	T.isTrue(UI.GetWidgets().emptyState:IsShown())
	T.equal(#world.prints, 1)
end)

T.test("login hint mentions the /sc toggle and appears before any refresh noise", function()
	local world, UI, w, tracker = Setup({})
	T.equal(#world.prints, 1)
	T.contains(world.prints[1], "|cffffd100SuppleForever|r")
	T.contains(world.prints[1], "|cffffd100/sf|r")
end)

T.test("tooltips explain every tracker control and material rows show the item tooltip", function()
	local world, UI, w, tracker = Setup({ schematics = MakeSchematics() })
	SeedItems(world)
	AddRecipe(world, 100)
	local block = Block(UI, 1)

	T.equal(TooltipFor(world, block.plusBtn).lines[1].text, "Increase craft quantity")
	T.equal(TooltipFor(world, block.minusBtn).lines[1].text, "Decrease craft quantity")
	T.equal(TooltipFor(world, block.removeBtn).lines[1].text, "Remove from tracker")
	T.equal(TooltipFor(world, block.qtyBox).lines[1].text, "Craft quantity (1-999)")
	T.equal(TooltipFor(world, block.collapseBtn).lines[1].text, "Collapse materials")
	T.equal(TooltipFor(world, block.collapseBtn).anchor, "ANCHOR_RIGHT")
	block.collapseBtn:Click()
	T.equal(TooltipFor(world, block.collapseBtn).lines[1].text, "Expand materials")
	block.collapseBtn:Click()
	T.equal(TooltipFor(world, block.collapseBtn).lines[1].text, "Collapse materials")

	local row = block.mats[1]
	local tip = TooltipFor(world, row)
	T.equal(tip.itemID, 2840)
	T.equal(tip.owner, row)
	T.equal(tip.anchor, "ANCHOR_RIGHT")
	T.equal(#tip.lines, 1, "the item tooltip gains only the totals line")
	T.equal(tip.lines[1].text, "Need 1 in total - 0 in bags, 0 in bank")
end)

T.test("a late-loaded recipe name is repaired and the full name is available on hover", function()
	local schematic = {
		outputItemID = 6218,
		reagentSlotSchematics = { BasicSlot(2840, 1) },
	}
	local world, UI, w, tracker = Setup({ schematics = { [100] = schematic } })
	local button = SelectRecipe(world, 100)
	button:Click()
	local db = UI.GetDB()
	local block = Block(UI, 1)
	T.equal(db.recipes[1].name, "Recipe 100")
	T.equal(block.name:GetText(), "Recipe 100")

	world.itemNames[6218] = "Runed Copper Rod"
	world.itemNames[2840] = "Copper Bar"
	Fake.FireEvent(world, "ITEM_DATA_LOAD_RESULT", 6218, true)
	Fake.RunTimers(world)
	T.equal(db.recipes[1].name, "Runed Copper Rod")
	T.equal(block.name:GetText(), "Runed Copper Rod")
	T.equal(TooltipFor(world, block.nameHit).lines[1].text, "Runed Copper Rod")
end)

T.suite("Fake fidelity")

T.test("programmatic SetText fires OnTextChanged with userInput false", function()
	local world = Fake.New({})
	local box = _G.CreateFrame("EditBox", nil, _G.UIParent, "InputBoxTemplate")
	local seen = {}
	box:SetScript("OnTextChanged", function(self, text, userInput)
		seen[#seen + 1] = { text = text, userInput = userInput }
	end)
	box:SetText("42")
	T.equal(#seen, 1)
	T.equal(seen[1].text, "42")
	T.equal(seen[1].userInput, false)
	box:SetText(nil)
	T.equal(#seen, 2)
	T.equal(seen[2].text, "")
end)

--------------------------------------------------------------------------------
-- Craft button in the tracker
--------------------------------------------------------------------------------

T.suite("UI smoke: Craft button")

T.test("Craft opens the native Professions window on that recipe", function()
	local world, UI = Setup({ schematics = MakeSchematics() })
	AddRecipe(world, 100)
	local block = Block(UI, 1)
	T.isTrue(block.craftBtn ~= nil, "Craft button exists")
	T.equal(block.craftBtn:GetText(), "Craft")
	T.equal(block.craftBtn._template, "UIPanelButtonTemplate")
	T.isTrue(block.craftBtn:IsShown())
	local tip = TooltipFor(world, block.craftBtn)
	local found = false
	for _, line in ipairs(tip.lines) do
		if line.text:find("Open this recipe in the Professions window to craft it", 1, true) then
			found = true
		end
	end
	T.isTrue(found, "Craft button tooltip")
	block.craftBtn:Click()
	T.deepEqual(world.openProfessionCalls, { 100 })
	T.equal(world.openedRecipeID, 100)
	T.equal(world.lastSelectedRecipe, 100, "CraftingPage selected the recipe")
end)

T.test("Craft falls back to OpenTradeSkill and SelectRecipe", function()
	local world, UI = Setup({
		schematics = MakeSchematics(), tradeSkillSchematics = MakeSchematics(),
		noProfessionsUtil = true,
	})
	AddRecipe(world, 100)
	Block(UI, 1).craftBtn:Click()
	T.deepEqual(world.openTradeSkillCalls, { 197 })
	T.equal(world.lastSelectedRecipe, 100)
end)

T.test("Craft reports failure when the recipe cannot be opened", function()
	local world, UI = Setup({ schematics = MakeSchematics(), openRecipeFails = true, unknownRecipe = true })
	AddRecipe(world, 100)
	Block(UI, 1).craftBtn:Click()
	T.contains(LastPrint(world), "Could not open this recipe in Professions.")
end)
