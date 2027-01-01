-- UI and integration tests for Talents_UI.lua against tests/fake_wow.lua.
-- Covers the Plan button in the Talents menu, live C_Traits rendering, ordered
-- clicks, next-pick highlighting, learned ranks, the 51-point cap, controls,
-- persistence and config fallback paths.

local T, root = ...
local Fake = dofile(root .. "/tests/fake_wow.lua")

local FILES = { "Talents_Core.lua", "Talents_UI.lua", "Bridge.lua" }
local PLAN_ICON = "Interface\\Icons\\INV_Misc_Book_09"

local function MakeFixture()
	local groups = {
		{ groupID = 13, treeID = 501, orderIndex = 3, displayName = "Protection", icon = 1003 },
		{ groupID = 11, treeID = 501, orderIndex = 1, displayName = "Arms", icon = 1001 },
		{ groupID = 12, treeID = 501, orderIndex = 2, displayName = "Fury", icon = 1002 },
	}
	local groupCurrency = {
		{ traitNodeGroupID = 11, currencyInfos = { { traitCurrencyID = 201 } } },
		{ traitNodeGroupID = 13, currencyInfos = { { traitCurrencyID = 203 } } },
	}
	local conditions = {
		[501] = { spentAmountRequired = 5, traitCurrencyID = 201 },
		[502] = { spentAmountRequired = 10, traitCurrencyID = 201 },
		[503] = { spentAmountRequired = 15, traitCurrencyID = 201 },
		[511] = { spentAmountRequired = 5, traitCurrencyID = 202 },
		[512] = { spentAmountRequired = 10, traitCurrencyID = 202 },
		[521] = { spentAmountRequired = 30, traitCurrencyID = 203 },
	}
	local spells = {
		[10001] = { name = "Mortal Strike", icon = 5001, description = "A brutal strike." },
		[10002] = { name = "Deflection", icon = 5002, description = "Increases parry chance." },
		[10003] = { name = "Rend", icon = 5003, description = "Causes bleeding." },
		[10004] = { name = "Deep Wounds", icon = 5004, description = "Bleed damage on crits." },
		[10005] = { name = "Capstone", icon = 5005, description = "Finishing blow." },
		[12001] = { name = "Rage", icon = 5021, description = "Boosts rage generation." },
		[12002] = { name = "Blood Craze", icon = 5022, description = "Regenerate health." },
		[12003] = { name = "Bloodthirst", icon = 5023, description = "Instant attack." },
		[13001] = { name = "Shield Specialization", icon = 5031, description = "More block chance." },
		[13002] = { name = "Slam", icon = 5032, description = "Heavy shield bash." },
		[13004] = { name = "Shield Bash", icon = 5034, description = "Stuns the target." },
	}
	local definitions, entries = {}, {}
	for spellID in pairs(spells) do
		definitions[spellID] = { spellID = spellID }
		entries[spellID] = { definitionID = spellID }
	end
	definitions[10007] = { spellID = 10007, overrideName = "Overpower", overrideIcon = 777001 }
	entries[10007] = { definitionID = 10007, conditionIDs = { 501 } }

	local function Node(id, entryID, groupID, maxRanks, posX, posY, extra)
		local node = {
			ID = id,
			entryIDs = { entryID },
			groupIDs = { groupID },
			maxRanks = maxRanks,
			posX = posX,
			posY = posY,
			isVisible = true,
			type = 0,
			conditionIDs = {},
			visibleEdges = {},
		}
		for key, value in pairs(extra or {}) do
			node[key] = value
		end
		return node
	end

	local nodes = {
		[101] = Node(101, 10001, 11, 3, 600, 0, { visibleEdges = { { targetNode = 103, type = 3 } } }),
		[102] = Node(102, 10002, 11, 5, 1200, 0),
		[103] = Node(103, 10003, 11, 3, 600, 600, {
			conditionIDs = { 501 },
			visibleEdges = { { targetNode = 104, type = 3 } },
		}),
		[107] = Node(107, 10007, 11, 2, 1200, 600, { conditionIDs = { 501 } }),
		[104] = Node(104, 10004, 11, 3, 600, 1200, {
			conditionIDs = { 502 },
			visibleEdges = { { targetNode = 105, type = 2 } },
		}),
		[105] = Node(105, 10005, 11, 1, 1200, 1800, { conditionIDs = { 503 } }),
		[201] = Node(201, 12001, 12, 5, 3000, 0),
		[202] = Node(202, 12002, 12, 2, 3000, 600, { conditionIDs = { 511 } }),
		[203] = Node(203, 12003, 12, 1, 3600, 1200, { conditionIDs = { 512 } }),
		[301] = Node(301, 13001, 13, 3, 6000, 0, { visibleEdges = { { targetNode = 302, type = 3 } } }),
		[302] = Node(302, 13002, 13, 1, 7800, 3600, { conditionIDs = { 521 } }),
		[303] = Node(303, 13004, 13, 1, 6020, 0),
		[304] = Node(304, 13004, 13, 1, 7800, 3000, { conditionIDs = { 521 } }),
	}
	return {
		classToken = "WARRIOR",
		className = "Warrior",
		specID = 1491,
		treeID = 501,
		activeConfigID = 1,
		viewConfigID = -3,
		groups = groups,
		groupCurrency = groupCurrency,
		conditions = conditions,
		nodes = nodes,
		entries = entries,
		definitions = definitions,
		spells = spells,
		descriptions = {
			[10001] = "A brutal strike.",
			[10003] = "Causes bleeding.",
		},
		activeRanks = {},
	}
end

local function SimpleFixture(maxRank)
	local fixture = MakeFixture()
	fixture.groups = { { groupID = 11, treeID = 501, orderIndex = 1, displayName = "Arms", icon = 1001 } }
	fixture.groupCurrency = {}
	fixture.conditions = {}
	fixture.nodes = {
		[101] = {
			ID = 101, entryIDs = { 10001 }, groupIDs = { 11 }, maxRanks = maxRank or 51,
			posX = 600, posY = 0, isVisible = true, type = 0, conditionIDs = {}, visibleEdges = {},
		},
	}
	return fixture
end

local function Setup(opts, db, fixture)
	opts = opts or {}
	local world = Fake.New(opts)
	_G.SuppleTalentDB = db or nil
	if opts.talents ~= false then
		Fake.InstallTalents(world, fixture or MakeFixture())
	end
	if opts.playerSpells ~= false then
		Fake.InstallPlayerSpells(world)
	end
	local namespaceRoot = {}
	for _, file in ipairs(FILES) do
		local chunk = assert(loadfile(root .. "/" .. file), "missing " .. file)
		chunk("SuppleForever", namespaceRoot)
	end
	Fake.FireEvent(world, "ADDON_LOADED", "SuppleForever")
	Fake.FireEvent(world, "ADDON_LOADED", "Blizzard_PlayerSpells")
	Fake.FireEvent(world, "PLAYER_LOGIN")
	Fake.FireEvent(world, "PLAYER_ENTERING_WORLD")
	return world, namespaceRoot.Talents.UI, namespaceRoot.Talents.Core, namespaceRoot
end

local function PlanString(plan)
	return table.concat(plan, ",")
end

local function TooltipLines(world, button)
	button:_invoke("OnEnter", button)
	local lines = {}
	for _, line in ipairs(world.tooltip.lines) do
		lines[#lines + 1] = line.text
	end
	world.tooltip:Hide()
	return lines
end

local function ContainsLine(lines, needle)
	for _, line in ipairs(lines) do
		if line:find(needle, 1, true) then
			return true
		end
	end
	return false
end

T.suite("Talents UI: Plan button in the Talents menu")

T.test("Plan button uses the book icon, anchors to ApplyButton and opens the planner", function()
	local world, UI = Setup()
	local talents = world.playerSpells.talents
	local button = talents.SupplePlanButton
	T.isTrue(button ~= nil, "Plan button attached to TalentsFrame")
	T.equal(button:GetName(), "SuppleForeverTalentPlanButton")
	T.equal(button:GetText(), "Plan")
	T.equal(button._template, "UIPanelButtonTemplate")
	T.equal(button.icon._texture, PLAN_ICON)
	T.equal(button.icon:GetWidth(), 16)
	T.equal(button.icon:GetHeight(), 16)
	local point, relativeTo, relativePoint, x, y = button:GetPoint(1)
	T.equal(point, "RIGHT")
	T.equal(relativeTo, talents.ApplyButton, "anchored beside the Apply button")
	T.equal(relativePoint, "LEFT")
	T.equal(x, -14)
	T.equal(y, 0)
	local fontString = button:GetFontString()
	T.isTrue(fontString ~= nil, "button has a font string")
	local fsPoint, _, _, fsX = fontString:GetPoint(1)
	T.equal(fsPoint, "CENTER")
	T.equal(fsX, 8, "label shifted clear of the icon")

	local tip = TooltipLines(world, button)
	T.isTrue(ContainsLine(tip, "Talent Planner"), "button has a tooltip")
	T.isTrue(ContainsLine(tip, "Plan talent points in levelling order"), "tooltip explains the planner")

	T.isNil(_G.SuppleTalentPlannerFrame, "planner is created lazily")
	button:Click()
	T.isTrue(_G.SuppleTalentPlannerFrame ~= nil, "click creates the planner")
	T.isTrue(UI.IsOpen(), "click opens the planner")
	T.isTrue(UI.GetState().model ~= nil, "model loaded from live C_Traits data")

	UI.ClosePlanner()
	_G.SlashCmdList["SUPPLEFOREVER"]("plan")
	T.isTrue(UI.IsOpen(), "/sf plan opens the planner")
	Fake.WithPrintCapture(world, function()
		_G.SlashCmdList["SUPPLEFOREVER"]("help")
	end)
	T.isTrue(ContainsLine({ table.concat(world.prints, "\n") }, "/sf plan"), "help lists /sf plan")
end)

T.test("OnShow hook attaches the button after Blizzard_PlayerSpells loads and hides it while inspecting", function()
	local world = Setup({ playerSpells = false })
	Fake.InstallPlayerSpells(world)
	Fake.FireEvent(world, "ADDON_LOADED", "Blizzard_PlayerSpells")
	T.isTrue(#world.secureHooks > 0, "ClassTalentsFrameMixin.OnShow was hooked")
	T.isTrue(world.playerSpells.talents.SupplePlanButton ~= nil, "attached when the LoD addon loads")
	world.playerSpells.talents:_invoke("OnShow", world.playerSpells.talents)
	T.equal(world.playerSpells.talents._onShowCalls, 1, "original OnShow still ran")

	world.inspecting = true
	world.playerSpells.talents:_invoke("OnShow", world.playerSpells.talents)
	T.isFalse(world.playerSpells.talents.SupplePlanButton:IsShown(), "hidden while inspecting another player")
	world.inspecting = false
	world.playerSpells.talents:_invoke("OnShow", world.playerSpells.talents)
	T.isTrue(world.playerSpells.talents.SupplePlanButton:IsShown(), "shown again when not inspecting")
end)

T.test("Plan button falls back to ResetButton and frame bottom when ApplyButton is absent", function()
	local world = Setup({ playerSpells = false })
	Fake.InstallPlayerSpells(world, { noApply = true })
	Fake.FireEvent(world, "ADDON_LOADED", "Blizzard_PlayerSpells")
	local button = world.playerSpells.talents.SupplePlanButton
	T.isTrue(button ~= nil)
	local _, relativeTo, relativePoint = button:GetPoint(1)
	T.equal(relativeTo, world.playerSpells.talents.ResetButton)
	T.equal(relativePoint, "LEFT")

	local world2 = Setup({ playerSpells = false })
	Fake.InstallPlayerSpells(world2, { noApply = true, noReset = true })
	Fake.FireEvent(world2, "ADDON_LOADED", "Blizzard_PlayerSpells")
	local point, _, _, _, y = world2.playerSpells.talents.SupplePlanButton:GetPoint(1)
	T.equal(point, "BOTTOM")
	T.equal(y, 8)
end)

T.suite("Talents UI: live talent layout and information")

T.test("reads live C_Traits view loadout for icons, names, ranks and positions", function()
	local world, UI = Setup()
	UI.OpenPlanner()
	local w = UI.GetWidgets()
	T.equal(w.frame:GetName(), "SuppleTalentPlannerFrame")
	local L = UI.GetLayout()
	T.isTrue(L.frameW <= _G.UIParent:GetWidth() - 64, "frame fits viewport with margins")
	T.isTrue(L.frameH <= _G.UIParent:GetHeight() - 64, "frame fits viewport height with margins")
	T.equal(w.frame:GetWidth(), L.frameW)
	T.equal(w.frame:GetHeight(), L.frameH)
	T.equal(w.frame:GetScale(), 1, "no scaling shrink needed")
	T.equal(w.frame.TitleText:GetText(), "Talent Planner")
	T.isTrue(w.frame:IsMovable())
	T.isTrue(ContainsLine(UISpecialFrames, "SuppleTalentPlannerFrame"), "Escape closes the planner")
	local _, _, _, scrollX = w.sidebar.scrollFrame:GetPoint(2)
	T.equal(scrollX, L.scrollRightPad, "scroll frame inset from sidebar right edge")
	T.equal(w.sidebar.scrollChild:GetWidth(), L.scrollW)
	local barPoint, barRelative, _, barX = w.sidebar.scrollFrame.ScrollBar:GetPoint(1)
	T.equal(barPoint, "TOPLEFT")
	T.equal(barRelative, w.sidebar.panel, "scrollbar is anchored to the sidebar itself")
	T.equal(barX, L.scrollBarX)
	-- 16px slider plus 18px up/down buttons centred on it: 9px half-button.
	T.isTrue(-L.scrollBarX >= 9 + 16, "scrollbar buttons clear the sidebar border")
	T.equal(L.outerMargin, 16, "outer margin around the whole window")
	T.equal(L.gap, 10, "fixed 10px gap between sections")
	T.equal(L.remainingW, L.contentW - 3 * L.gap)
	T.equal(L.treeW, math.floor(L.remainingW * 0.27), "each tree is 27% of remaining width")
	T.isTrue(math.abs(L.sidebarW - math.floor(L.remainingW * 0.19)) <= 3,
		"sidebar is 19% of remaining width")
	T.equal(3 * L.treeW + L.sidebarW + 3 * L.gap, L.contentW,
		"trees, gaps and sidebar fill the content width exactly")

	local called = {}
	for _, call in ipairs(world.talentCalls) do
		called[call.name] = call
	end
	T.isTrue(called.InitializeViewLoadout ~= nil, "initialize view loadout called")
	T.equal(called.InitializeViewLoadout.specID, 1491)
	T.equal(called.InitializeViewLoadout.level, 60)
	T.equal(called.GetGroupCurrencyInfo.configID, -3, "reads tree from the view config")

	T.equal(#w.treePanels, 3)
	T.equal(w.treePanels[1].nameText:GetText(), "Arms")
	T.equal(w.treePanels[2].nameText:GetText(), "Fury")
	T.equal(w.treePanels[3].nameText:GetText(), "Protection")
	T.equal(w.treePanels[1].icon._texture, 1001)
	T.equal(w.treePanels[2].icon._texture, 1002)
	T.equal(w.treePanels[3].icon._texture, 1003)

	local strike = w.treePanels[1].buttons[101]
	T.isTrue(strike ~= nil)
	T.deepEqual(strike._clickButtons, { "LeftButtonUp", "RightButtonUp" }, "left adds, right removes")
	T.equal(strike.icon._texture, 5001, "live spell icon")
	T.equal(strike.icon:GetWidth(), 36, "native 36x36 icon")
	T.equal(strike.border._atlas, "talents-node-square-gray", "native talent button border art")
	T.equal(strike.shadow._atlas, "talents-node-square-shadow", "native talent button shadow")
	T.equal(strike.rankText:GetText(), "", "unplanned talents show no rank badge")
	local _, _, _, x1, y1 = strike:GetPoint(1)
	local deflect = w.treePanels[1].buttons[102]
	local _, _, _, x2, y2 = deflect:GetPoint(1)
	local rend = w.treePanels[1].buttons[103]
	local _, _, _, _, y3 = rend:GetPoint(1)
	local slam = w.treePanels[3].buttons[302]
	local _, _, _, sx, sy = slam:GetPoint(1)
	local shield = w.treePanels[3].buttons[301]
	local _, _, _, shx, shy = shield:GetPoint(1)
	T.equal(x2 - x1, w.treePanels[1].colPitch, "column pitch from panel layout")
	T.equal(y1 - y3, w.treePanels[1].rowPitch, "row pitch from panel layout")
	local tree1 = w.treePanels[1]
	T.equal(tree1.padX, tree1.colPitch, "tree horizontal padding equals tile spacing")
	T.equal(tree1.colPitch, math.min(L.tilePitch, math.floor((L.treeW - L.nodeSize) / (tree1.maxCol + 1))),
		"tile spacing capped to fit padding inside tree")
	T.isTrue(x1 >= tree1.padX and x1 + L.nodeSize <= L.treeW - tree1.padX,
		"first column stays inside tree panel padding")
	local lastColX = x1 + (tree1.maxCol - 1) * tree1.colPitch
	T.isTrue(lastColX + L.nodeSize <= L.treeW - tree1.padX,
		"last column stays inside tree panel padding")
	local lastRowY = -y3 + (tree1.maxRow - 1) * tree1.rowPitch
	T.isTrue(lastRowY + L.nodeSize <= L.bodyH - 16,
		"last row stays inside tree panel padding")
	T.isTrue(x2 > x1, "row 1 columns increase left to right")
	T.isTrue(y1 > y3, "row 2 sits below row 1")
	T.isTrue(sy < shy, "row 7 sits below row 1 in Protection")
	T.isTrue(sx > shx, "column 4 sits right of column 1")

	local override = w.treePanels[1].buttons[107]
	T.isTrue(override ~= nil)
	local lines = TooltipLines(world, override)
	T.isTrue(ContainsLine(lines, "Overpower"), "overrideName used in tooltip")
	T.isTrue(ContainsLine(lines, "Requires 5 points in Arms"), "tier requirement shown")

	local tip = TooltipLines(world, strike)
	T.isTrue(ContainsLine(tip, "Mortal Strike"), "live spell name")
	T.isTrue(ContainsLine(tip, "Planned rank: 0/3"), "planned rank")
	T.isTrue(ContainsLine(tip, "Arms - row 1, column 1"), "tree, row and column")
	T.isTrue(ContainsLine(tip, "A brutal strike."), "trait description")
	T.isTrue(ContainsLine(tip, "Left-click: add next rank. Right-click: remove a rank."), "instructions")
end)

T.test("inner sections stay inside their parents across viewport sizes", function()
	local world, UI = Setup()
	local sizes = {
		{ 1440, 900 },
		{ 1280, 720 },
		{ 1224, 632 },
		{ 1024, 768 },
	}
	for _, size in ipairs(sizes) do
		_G.UIParent._width, _G.UIParent._height = size[1], size[2]
		UI.GetState().model = nil
		UI.OpenPlanner()
		local w = UI.GetWidgets()
		local L = UI.GetLayout()
		local label = size[1] .. "x" .. size[2]
		T.isTrue(w.frame:GetWidth() <= size[1] - 64, label .. " frame fits with margins")
		T.isTrue(w.frame:GetHeight() <= size[2] - 64, label .. " frame height fits with margins")
		T.equal(w.frame:GetScale(), 1, label .. " no scale shrink")
		T.equal(L.treeW, math.floor(L.remainingW * 0.27), label .. " 27% tree share")
		T.isTrue(math.abs(L.sidebarW - math.floor(L.remainingW * 0.19)) <= 3,
			label .. " 19% sidebar share")
		T.equal(3 * L.treeW + L.sidebarW + 3 * L.gap, L.contentW, label .. " sections fit content")
		T.isTrue(-L.scrollBarX >= 25, label .. " scrollbar buttons clear sidebar border")
		local tree1 = w.treePanels[1]
		T.equal(tree1.padX, tree1.colPitch, label .. " padding equals tile spacing")
		T.isTrue(tree1.colPitch >= 44 and tree1.rowPitch >= 44,
			label .. " grid is not compressed")
		local first = tree1.buttons[101]
		local _, _, _, fx = first:GetPoint(1)
		T.isTrue(fx >= tree1.padX and fx + L.nodeSize <= L.treeW - tree1.padX,
			label .. " tree grid fits panel padding")
		local _, _, _, tree3X = w.treePanels[3].panel:GetPoint(1)
		local sidebarLeft = L.contentW - L.sidebarW
		T.isTrue(tree3X + L.treeW <= sidebarLeft - L.gap, label .. " tree panels end before sidebar")
		local barPoint, barRelative, _, barX = w.sidebar.scrollFrame.ScrollBar:GetPoint(1)
		T.equal(barRelative, w.sidebar.panel, label .. " scrollbar anchored inside sidebar")
		T.equal(barX, L.scrollBarX, label .. " scrollbar inset")
	end
end)

T.suite("Talents UI: ordered planning and controls")

T.test("left clicks build the plan in order, highlight the next pick and track learned ranks", function()
	local fixture = MakeFixture()
	fixture.activeRanks[101] = 3
	local world, UI = Setup(nil, nil, fixture)
	UI.OpenPlanner()
	local w = UI.GetWidgets()
	T.equal(w.pointsText:GetText(), "Planned: 0 / 51")
	T.equal(w.nextText:GetText(), "No talents planned yet")
	T.isTrue(w.sidebar.emptyText:IsShown())

	-- 3x Mortal Strike and 2x Deflection unlock Arms row 2 (5 points).
	for _ = 1, 3 do
		T.isTrue(UI.AddRank(101))
	end
	for _ = 1, 2 do
		T.isTrue(UI.AddRank(102))
	end
	T.equal(PlanString(UI.GetState().plan), "101,101,101,102,102")
	T.equal(w.pointsText:GetText(), "Planned: 5 / 51")
	T.equal(w.treePanels[1].pointsText:GetText(), "5/51")
	T.equal(w.learnedText:GetText(), "Learned: 3 / 5")
	T.equal(w.nextText:GetText(), "Next: Deflection (rank 1/5)")
	T.equal(w.sidebar.countText:GetText(), "5 picks")
	T.isFalse(w.sidebar.emptyText:IsShown())
	T.equal(w.sidebar.rows[4].highlight:IsShown(), true, "next pick row highlighted")
	T.equal(w.sidebar.rows[4].nameText:GetText(), "Deflection")
	T.equal(w.sidebar.rows[4].rankText:GetText(), "1/5")
	T.equal(w.sidebar.rows[5].highlight:IsShown(), false, "later picks not highlighted")
	T.isTrue(w.treePanels[1].buttons[102].nextLabel:IsShown(), "next talent labelled on the tree")
	local nextButton = w.treePanels[1].buttons[102]
	T.equal(nextButton.border._atlas, "talents-node-square-gray")
	T.isTrue(nextButton.border._vertexColor[3] > nextButton.border._vertexColor[1], "planner next border is blue")
	T.isTrue(nextButton.nextLabel:GetTextColor()[3] > nextButton.nextLabel:GetTextColor()[1], "planner Next label is blue")
	T.isTrue(w.treePanels[1].buttons[101].plannedRank == 3)
	T.equal(w.treePanels[1].buttons[101].rankText:GetText(), "3/3")

	T.isTrue(UI.AddRank(103))
	T.equal(PlanString(UI.GetState().plan), "101,101,101,102,102,103")
	T.equal(w.nextText:GetText(), "Next: Deflection (rank 1/5)", "new pick does not jump the queue")

	-- Learning the first five picks moves the highlight to Rend (pick 6).
	fixture.activeRanks[102] = 2
	Fake.FireEvent(world, "TRAIT_CONFIG_UPDATED")
	T.equal(w.learnedText:GetText(), "Learned: 5 / 6")
	T.equal(w.nextText:GetText(), "Next: Rend (rank 1/3)")
	T.equal(w.sidebar.rows[4].highlight:IsShown(), false)
	T.equal(w.sidebar.rows[6].highlight:IsShown(), true)
	T.equal(w.sidebar.rows[1].nameText:GetTextColor()[1], 0.55, "learned rows dimmed green")
	local readLearned = {}
	for _, call in ipairs(world.talentCalls) do
		if call.name == "GetNodeInfo" then
			readLearned[call.configID] = true
		end
	end
	T.isTrue(readLearned[1] == true, "active config queried for learned ranks")

	fixture.activeRanks[103] = 1
	Fake.FireEvent(world, "PLAYER_TALENT_UPDATE")
	T.equal(w.learnedText:GetText(), "Learned: 6 / 6")
	T.equal(w.nextText:GetText(), "Plan complete - all picks learned")
	T.isTrue(ContainsLine(UISpecialFrames, "SuppleTalentPlannerFrame"))
end)

T.test("invalid clicks report tier, max rank, prerequisite and cap errors in the status bar", function()
	local world, UI = Setup()
	UI.OpenPlanner()
	local w = UI.GetWidgets()
	local buttons = w.treePanels[1].buttons

	buttons[103]:Click()
	T.isTrue(w.statusText:IsShown())
	T.contains(w.statusText:GetText(), "Requires 5 points in Arms (0 planned).")

	for _ = 1, 3 do
		buttons[101]:Click()
	end
	buttons[101]:Click()
	T.contains(w.statusText:GetText(), "Mortal Strike is already at max rank (3/3).")

	-- Five points in Deflection meet the tier, but Mortal Strike is not maxed.
	T.isTrue(UI.Clear())
	for _ = 1, 5 do
		T.isTrue(UI.AddRank(102))
	end
	T.isFalse(UI.AddRank(103))
	T.contains(w.statusText:GetText(), "Requires Mortal Strike (3 ranks; 0/3 planned).")

	-- A click in another tree does not spend tree points for the tier check.
	T.isTrue(UI.AddRank(201))
	T.equal(#UI.GetState().plan, 6)
end)

T.test("right-click removes a rank and prunes dependent picks, undo and clear update the plan", function()
	local world, UI = Setup()
	UI.OpenPlanner()
	local w = UI.GetWidgets()
	local buttons = w.treePanels[1].buttons

	for _ = 1, 3 do buttons[101]:Click() end
	for _ = 1, 4 do buttons[102]:Click() end
	for _ = 1, 3 do buttons[103]:Click() end
	for _ = 1, 3 do buttons[104]:Click() end
	T.equal(PlanString(UI.GetState().plan), "101,101,101,102,102,102,102,103,103,103,104,104,104")
	T.equal(w.pointsText:GetText(), "Planned: 13 / 51")

	-- Removing one Deflection rank leaves 9 points before Deep Wounds needs 10,
	-- so its three ranks are pruned while Rend stays valid.
	buttons[102]:Click("RightButton")
	T.equal(PlanString(UI.GetState().plan), "101,101,101,102,102,102,103,103,103")
	T.contains(w.statusText:GetText(), "Removed a rank of Deflection and 3 later picks that depended on it.")
	T.equal(w.pointsText:GetText(), "Planned: 9 / 51")

	w.undoButton:Click()
	T.equal(PlanString(UI.GetState().plan), "101,101,101,102,102,102,103,103")
	T.contains(w.statusText:GetText(), "Undid Rend.")
	w.clearButton:Click()
	T.equal(#UI.GetState().plan, 0)
	T.contains(w.statusText:GetText(), "Cleared 8 planned points.")
	T.isTrue(w.sidebar.emptyText:IsShown())
	T.equal(w.nextText:GetText(), "No talents planned yet")
	T.isNil(_G.SuppleTalentDB.plans["WARRIOR:501"], "empty plan removed from saved data")

	buttons[101]:Click("RightButton")
	T.contains(w.statusText:GetText(), "No ranks of Mortal Strike are planned.")
	UI.Undo()
	T.contains(w.statusText:GetText(), "Nothing to undo.")
	UI.Clear()
	T.contains(w.statusText:GetText(), "The plan is already empty.")
end)

T.test("caps the plan at 51 points", function()
	local world, UI = Setup(nil, nil, SimpleFixture(51))
	UI.OpenPlanner()
	local w = UI.GetWidgets()
	local button = w.treePanels[1].buttons[101]
	for i = 1, 51 do
		button:Click()
	end
	T.equal(#UI.GetState().plan, 51)
	T.equal(w.pointsText:GetText(), "Planned: 51 / 51")
	T.equal(w.treePanels[1].pointsText:GetText(), "51/51")
	button:Click()
	T.equal(#UI.GetState().plan, 51, "52nd point rejected")
	T.contains(w.statusText:GetText(), "Your plan already has 51 points (the maximum).")
	T.equal(#_G.SuppleTalentDB.plans["WARRIOR:501"], 51)
end)

T.suite("Talents UI: persistence and fallback paths")

T.test("saves plans per class and tree, normalizes invalid saved data and preserves plans across refresh", function()
	local saved = {
		version = 1,
		plans = {
			["WARRIOR:501"] = { 99999, "bad", 101, 103, 102, 102, 102, 102, 102, 101, 101, 103, 103, 103 },
		},
	}
	local world, UI = Setup(nil, saved)
	UI.OpenPlanner()
	T.equal(PlanString(UI.GetState().plan), "101,102,102,102,102,102,101,101,103,103,103")
	T.equal(#_G.SuppleTalentDB.plans["WARRIOR:501"], 11)

	UI.AddRank(104)
	Fake.FireEvent(world, "PLAYER_SPECIALIZATION_CHANGED")
	T.equal(PlanString(UI.GetState().plan), "101,102,102,102,102,102,101,101,103,103,103,104", "plan preserved on spec change")
	T.equal(_G.SuppleTalentDB.version, 1)
end)

T.test("falls back to the active config when the view loadout is unavailable", function()
	local fixture = MakeFixture()
	fixture.noViewTree = true
	local world, UI = Setup(nil, nil, fixture)
	UI.OpenPlanner()
	T.isTrue(UI.GetState().model ~= nil)
	local found = false
	for _, call in ipairs(world.talentCalls) do
		if call.name == "GetConfigInfo" and call.configID == 1 then
			found = true
		end
	end
	T.isTrue(found, "active config info read")
	T.isTrue(UI.GetWidgets().treePanels[1].buttons[101] ~= nil)

	local fixture2 = MakeFixture()
	fixture2.initializeError = true
	fixture2.activeConfigID = false
	local _, UI2 = Setup(nil, nil, fixture2)
	UI2.OpenPlanner()
	T.isNil(UI2.GetState().model)
	T.isTrue(UI2.GetWidgets().dataErrorText:IsShown(), "data unavailable notice shown")
	T.isTrue(UI2.GetWidgets().dataErrorText:GetWidth() > 0, "notice has a valid width")
	T.isFalse(UI2.AddRank(101))
	T.contains(UI2.GetWidgets().statusText:GetText(), "Talent data is not available yet.")
end)

T.test("works when talent data and the PlayerSpells frame are both absent", function()
	local world, UI = Setup({ talents = false, playerSpells = false })
	T.isNil(world.playerSpells)
	T.isNil(_G.PlayerSpellsFrame)
	T.isNil(UI.AttachPlanButton())
	UI.OpenPlanner()
	T.isTrue(UI.IsOpen())
	T.isTrue(UI.GetWidgets().dataErrorText:IsShown())
	T.equal(UI.GetWidgets().nextText:GetText(), "Talent data unavailable")
	T.equal(#world.invalidEvents, 0, "all registered events are known")
end)

T.suite("Talents UI: next pick on the native Talents window")

T.test("marks the next pick on Blizzard's talent buttons without opening the planner", function()
	local fixture = MakeFixture()
	fixture.activeRanks[101] = 3
	local world, UI = Setup(nil, nil, fixture)
	T.isFalse(UI.IsOpen(), "planner stays closed")
	T.isTrue(ContainsLine(world.secureHooks, "UpdateVisualState"), "native button visual hook installed")
	T.isTrue(ContainsLine(world.secureHooks, "AcquireTalentButton"), "native button acquire hook installed")

	local buttons = world.playerSpells.talents.nodeIDToButton
	T.isTrue(buttons[101].SuppleNextOverlay == nil, "no overlay before planning")

	for _ = 1, 3 do
		T.isTrue(UI.AddRank(101))
	end
	for _ = 1, 2 do
		T.isTrue(UI.AddRank(102))
	end
	T.isTrue(UI.AddRank(103))
	T.isFalse(UI.IsOpen(), "adding to the plan does not open the planner")
	T.isTrue(buttons[102].SuppleNextOverlay:IsShown(), "next pick highlighted on the native button")
	T.equal(buttons[102].SuppleNextOverlay.label:GetText(), "Next")
	T.equal(buttons[102].SuppleNextOverlay.border._atlas, "talents-node-square-gray", "neutral border tinted blue instead of gold")
	T.isTrue(buttons[102].SuppleNextOverlay.border._vertexColor[3] > buttons[102].SuppleNextOverlay.border._vertexColor[1], "blue border")
	T.equal(buttons[102].SuppleNextOverlay.glow._atlas, "talents-node-square-greenglow", "blue glow layer")
	T.equal(buttons[102].SuppleNextOverlay.glow._blendMode, "ADD")
	T.isTrue(buttons[102].SuppleNextOverlay.label:GetTextColor()[3] > buttons[102].SuppleNextOverlay.label:GetTextColor()[1], "blue Next label")
	T.isTrue(buttons[101].SuppleNextOverlay == nil or not buttons[101].SuppleNextOverlay:IsShown(),
		"learned pick is not highlighted")

	-- A native visual refresh or button acquisition keeps the marker in place.
	_G.TalentButtonBaseMixin.UpdateVisualState(buttons[102])
	T.isTrue(buttons[102].SuppleNextOverlay:IsShown(), "overlay survives UpdateVisualState")
	_G.TalentFrameBaseMixin.AcquireTalentButton(world.playerSpells.talents, { ID = 102 })
	T.isTrue(buttons[102].SuppleNextOverlay:IsShown(), "overlay survives AcquireTalentButton")

	-- Learning the two Deflection picks advances the native highlight to Rend.
	fixture.activeRanks[102] = 2
	Fake.FireEvent(world, "TRAIT_CONFIG_UPDATED")
	T.isFalse(buttons[102].SuppleNextOverlay:IsShown())
	T.isTrue(buttons[103].SuppleNextOverlay:IsShown(), "highlight advances to the new next pick")

	-- Showing the Talents menu reapplies the highlight, and clearing removes it.
	world.playerSpells.talents:_invoke("OnShow", world.playerSpells.talents)
	T.isTrue(buttons[103].SuppleNextOverlay:IsShown())
	T.isTrue(UI.Clear())
	T.isFalse(buttons[103].SuppleNextOverlay:IsShown(), "clearing removes the native highlight")
end)
