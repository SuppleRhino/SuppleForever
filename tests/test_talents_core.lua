-- Unit tests for Talents_Core.lua: trait model building from API data and
-- ordered planning rules (tiers, prerequisites, 51-point cap, next pick).

local T, root = ...
local namespaceRoot = {}
assert(loadfile(root .. "/Talents_Core.lua"))("SuppleForever", namespaceRoot)
local Core = assert(namespaceRoot.Talents and namespaceRoot.Talents.Core, "Talents_Core did not set Core")

local function Copy(tbl)
	local out = {}
	for key, value in pairs(tbl) do
		out[key] = value
	end
	return out
end

local function MakeFixture()
	local groups = {
		{ groupID = 13, treeID = 501, orderIndex = 3, displayName = "Protection", icon = 1003 },
		{ groupID = 11, treeID = 501, orderIndex = 1, displayName = "Arms", icon = 1001 },
		{ groupID = 12, treeID = 501, orderIndex = 2, displayName = "Fury", icon = 1002 },
	}
	-- Group 12 has no currency info on purpose; it must be inferred from the
	-- spend conditions used by the Fury talents.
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
		[10001] = { name = "Strike", icon = 5001 },
		[10002] = { name = "Deflect", icon = 5002 },
		[10003] = { name = "Rend", icon = 5003 },
		[10004] = { name = "Deep Wounds", icon = 5004 },
		[10005] = { name = "Capstone", icon = 5005 },
		[10006] = { name = "Lost", icon = 5006 },
		[10007] = { name = "Spell Name", icon = 5007 },
		[10008] = { name = "Hidden", icon = 5008 },
		[10009] = { name = "Subtree", icon = 5009 },
		[10010] = { name = "Zero", icon = 5010 },
		[12001] = { name = "Rage", icon = 5021 },
		[12002] = { name = "Blood Craze", icon = 5022 },
		[12003] = { name = "Bloodthirst", icon = 5023 },
		[13001] = { name = "Shield", icon = 5031 },
		[13002] = { name = "Slam", icon = 5032 },
		[13004] = { name = "Shield Bash", icon = 5034 },
	}
	local definitions = {}
	local entries = {}
	for spellID = 10001, 10010 do
		definitions[spellID] = { spellID = spellID }
		entries[spellID] = { definitionID = spellID }
	end
	for spellID = 12001, 12003 do
		definitions[spellID] = { spellID = spellID }
		entries[spellID] = { definitionID = spellID }
	end
	for spellID = 13001, 13002 do
		definitions[spellID] = { spellID = spellID }
		entries[spellID] = { definitionID = spellID }
	end
	definitions[13004] = { spellID = 13004 }
	entries[13004] = { definitionID = 13004 }
	definitions[10007] = { spellID = 10007, overrideName = "Override Name", overrideIcon = 777001 }
	entries[10007].conditionIDs = { 501 }
	-- Entry 1303 has no definition text or icon: the model must fall back.
	entries[1303] = { definitionID = 1303 }
	definitions[1303] = {}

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
		local entry = entries[entryID]
		if entry then
			entry.maxRanks = maxRanks
		end
		return node
	end

	local nodes = {
		[101] = Node(101, 10001, 11, 3, 600, 0, {
			visibleEdges = {
				{ targetNode = 103, type = 3 },
				{ targetNode = 201, type = 3 },
			},
		}),
		[102] = Node(102, 10002, 11, 5, 1200, 0, {
			visibleEdges = {
				{ targetNode = 104, type = 0 },
				{ targetNode = 104, type = 4 },
			},
		}),
		[103] = Node(103, 10003, 11, 3, 600, 600, {
			conditionIDs = { 501 },
			visibleEdges = { { targetNode = 104, type = 3 } },
		}),
		[104] = Node(104, 10004, 11, 3, 600, 1200, {
			conditionIDs = { 502 },
			visibleEdges = { { targetNode = 105, type = 2 } },
		}),
		[105] = Node(105, 10005, 11, 1, 1200, 1800, { conditionIDs = { 503 } }),
		[106] = Node(106, 10006, 11, 1, 50000, 600, { conditionIDs = { 501 } }),
		[107] = Node(107, 10007, 11, 2, 1200, 600, { conditionIDs = {} }),
		[108] = Node(108, 10008, 11, 1, 600, 0, { isVisible = false }),
		[109] = Node(109, 10009, 11, 1, 600, 0, { type = 3 }),
		[110] = Node(110, 10010, 11, 0, 600, 0),
		[201] = Node(201, 12001, 12, 5, 3000, 0),
		[202] = Node(202, 12002, 12, 2, 3000, 600, { conditionIDs = { 511 } }),
		[203] = Node(203, 12003, 12, 1, 3600, 1200, { conditionIDs = { 512 } }),
		[301] = Node(301, 13001, 13, 3, 6000, 0, {
			visibleEdges = { { targetNode = 302, type = 3 } },
		}),
		[302] = Node(302, 13002, 13, 1, 7800, 3600, { conditionIDs = { 521 } }),
		[303] = Node(303, 1303, 13, 1, 6020, 0),
		[304] = Node(304, 13004, 13, 1, 7800, 3000),
	}
	local treeNodes = {}
	for _, id in ipairs({
		108, 101, 102, 103, 104, 105, 106, 107, 109, 110,
		201, 202, 203, 301, 302, 303, 304, 101, 9999,
	}) do
		treeNodes[#treeNodes + 1] = id
	end

	local api = {
		configID = -3,
		treeID = 501,
		GetGroupDisplayInfoByTreeID = function(treeID)
			if treeID ~= 501 then
				return nil
			end
			local out = {}
			for i = 1, #groups do
				out[i] = Copy(groups[i])
			end
			return out
		end,
		GetGroupCurrencyInfo = function(configID, groupIDs)
			local seen = {}
			for _, id in ipairs(groupIDs or {}) do
				seen[id] = true
			end
			local out = {}
			for _, info in ipairs(groupCurrency) do
				if seen[info.traitNodeGroupID] then
					out[#out + 1] = info
				end
			end
			return out
		end,
		GetTreeNodes = function(treeID)
			if treeID ~= 501 then
				return nil
			end
			return treeNodes
		end,
		GetNodeInfo = function(configID, nodeID)
			local node = nodes[nodeID]
			return node and Copy(node) or nil
		end,
		GetEntryInfo = function(configID, entryID)
			local entry = entries[entryID]
			return entry and Copy(entry) or nil
		end,
		GetDefinitionInfo = function(definitionID)
			local definition = definitions[definitionID]
			return definition and Copy(definition) or nil
		end,
		GetConditionInfo = function(configID, condID)
			return conditions[condID]
		end,
		GetSpellName = function(spellID)
			local spell = spells[spellID]
			return spell and spell.name or nil
		end,
		GetSpellTexture = function(spellID)
			local spell = spells[spellID]
			return spell and spell.icon or nil
		end,
	}
	return api
end

local function CapModel(maxRank)
	return {
		trees = { { index = 1, nodeList = {} } },
		nodes = {
			[1] = { id = 1, nodeID = 1, name = "Dump", icon = 1, maxRank = maxRank or 99, treeIndex = 1, row = 1, column = 1, tier = 0, prereqs = {} },
		},
		nodeList = {},
	}
end

local function PlanList(plan)
	return table.concat(plan, ",")
end

T.suite("Talents core: model from C_Traits data")

T.test("builds trees, currencies, grid positions, names, icons, tiers and prerequisites", function()
	local model, reason = Core.BuildModel(MakeFixture())
	T.isTrue(model ~= nil, "model built: " .. tostring(reason))
	T.equal(#model.trees, 3)
	T.equal(model.trees[1].name, "Arms")
	T.equal(model.trees[2].name, "Fury")
	T.equal(model.trees[3].name, "Protection")
	T.equal(model.trees[1].icon, 1001)
	T.equal(model.trees[1].currencyID, 201)
	T.equal(model.trees[2].currencyID, 202, "missing group currency inferred from spend conditions")
	T.equal(model.trees[3].currencyID, 203)
	T.isTrue(model.hasTiers)
	T.equal(model.trees[1].groupID, 11)

	T.isNil(model.nodes[106], "outlier node skipped")
	T.equal(#model.skipped, 1)
	T.equal(model.skipped[1].nodeID, 106)
	T.equal(model.skipped[1].name, "Lost")
	T.isNil(model.nodes[108], "hidden node ignored")
	T.isNil(model.nodes[109], "subtree selection node ignored")
	T.isNil(model.nodes[110], "zero-rank node ignored")

	local strike = model.nodes[101]
	T.equal(strike.name, "Strike")
	T.equal(strike.icon, 5001)
	T.equal(strike.maxRank, 3)
	T.equal(strike.spellID, 10001)
	T.equal(strike.entryID, 10001)
	T.equal(strike.treeIndex, 1)
	T.equal(strike.row, 1)
	T.equal(strike.column, 1)
	T.equal(strike.tier, 0)
	T.equal(#strike.prereqs, 0)

	local rend = model.nodes[103]
	T.equal(rend.row, 2)
	T.equal(rend.column, 1)
	T.equal(rend.tier, 5)
	T.equal(#rend.prereqs, 1)
	T.equal(rend.prereqs[1].nodeID, 101)
	T.equal(rend.prereqs[1].ranks, 3)

	local deep = model.nodes[104]
	T.equal(deep.row, 3)
	T.equal(deep.tier, 10)
	T.equal(#deep.prereqs, 1, "visual-only and mutually-exclusive edges are not prerequisites")
	T.equal(deep.prereqs[1].nodeID, 103)
	T.equal(deep.prereqs[1].ranks, 3)

	local capstone = model.nodes[105]
	T.equal(capstone.row, 4)
	T.equal(capstone.column, 2)
	T.equal(capstone.tier, 15)
	T.equal(#capstone.prereqs, 1, "sufficient-for-availability edge counts as prerequisite")
	T.equal(capstone.prereqs[1].nodeID, 104)

	local override = model.nodes[107]
	T.equal(override.row, 2)
	T.equal(override.column, 2)
	T.equal(override.tier, 5, "entry-level spend condition sets tier")
	T.equal(override.name, "Override Name")
	T.equal(override.icon, 777001)

	local rage = model.nodes[201]
	T.equal(rage.row, 1)
	T.equal(rage.column, 1, "columns start at each tree's own left edge")
	T.equal(rage.tier, 0)
	T.equal(#rage.prereqs, 0, "cross-tree edge ignored")
	T.equal(model.nodes[202].tier, 5)
	T.equal(model.nodes[203].tier, 10)
	T.equal(model.nodes[203].row, 3)
	T.equal(model.nodes[203].column, 2)

	local slam = model.nodes[302]
	T.equal(slam.row, 7)
	T.equal(slam.column, 4)
	T.equal(slam.tier, 30)
	T.equal(slam.prereqs[1].nodeID, 301)
	local noisy = model.nodes[303]
	T.equal(noisy.row, 1)
	T.equal(noisy.column, 1, "positions within grid tolerance share a column")
	T.equal(noisy.name, "Node 303", "falls back to node id when no display name")
	T.equal(noisy.icon, Core.FALLBACK_ICON, "falls back to question mark icon")

	local expectedTree1 = { 101, 102, 103, 107, 104, 105 }
	for index, id in ipairs(expectedTree1) do
		T.equal(model.trees[1].nodeList[index].id, id, "tree node order " .. index)
	end
	T.equal(#model.trees[1].nodeList, #expectedTree1)
	local flat = {}
	for index, node in ipairs(model.nodeList) do
		flat[index] = node.id
	end
	T.equal(table.concat(flat, ","), "101,102,103,107,104,105,201,202,203,301,303,304,302")
end)

T.test("falls back to 5 points per row when the tree has no tier conditions", function()
	local api = {
		configID = 7,
		treeID = 8,
		GetGroupDisplayInfoByTreeID = function()
			return { { groupID = 21, orderIndex = 1, displayName = "Simple", icon = 55 } }
		end,
		GetTreeNodes = function()
			return { 401, 402 }
		end,
		GetNodeInfo = function(configID, nodeID)
			if nodeID == 401 then
				return { ID = 401, entryIDs = { 1401 }, groupIDs = { 21 }, maxRanks = 2, posX = 0, posY = 0 }
			elseif nodeID == 402 then
				return { ID = 402, entryIDs = { 1402 }, groupIDs = { 21 }, maxRanks = 1, posX = 0, posY = 600 }
			end
		end,
		GetEntryInfo = function(configID, entryID)
			return { definitionID = entryID, maxRanks = 1 }
		end,
		GetDefinitionInfo = function(definitionID)
			return { spellID = definitionID }
		end,
		GetSpellName = function(spellID)
			return "Spell " .. tostring(spellID)
		end,
		GetSpellTexture = function(spellID)
			return spellID + 1000
		end,
		GetConditionInfo = function()
			return nil
		end,
	}
	local model = assert(Core.BuildModel(api))
	T.isFalse(model.hasTiers)
	T.isNil(model.trees[1].currencyID)
	T.isNil(model.nodes[401].tier)
	T.equal(Core.GetTierRequirement(model.nodes[401]), 0)
	T.equal(Core.GetTierRequirement(model.nodes[402]), 5)
	T.equal(model.nodes[402].row, 2)
	local plan = {}
	T.isFalse(Core.CanAddRank(model, plan, 402))
	local ok, reason, detail = Core.CanAddRank(model, plan, 402)
	T.isFalse(ok)
	T.equal(reason, "tier")
	T.equal(detail.required, 5)
	T.equal(detail.have, 0)
end)

T.test("reports why a model cannot be built", function()
	local model, reason = Core.BuildModel(nil)
	T.isNil(model)
	T.equal(reason, "no_api")
	model, reason = Core.BuildModel({})
	T.isNil(model)
	T.equal(reason, "no_config")
	model, reason = Core.BuildModel({
		configID = 1,
		treeID = 2,
		GetGroupDisplayInfoByTreeID = function() return {} end,
	})
	T.isNil(model)
	T.equal(reason, "no_groups")
	model, reason = Core.BuildModel({
		configID = 1,
		treeID = 2,
		GetGroupDisplayInfoByTreeID = function()
			return { { groupID = 1, orderIndex = 1, displayName = "Empty" } }
		end,
		GetTreeNodes = function() return {} end,
	})
	T.isNil(model)
	T.equal(reason, "no_nodes")
end)

T.suite("Talents core: ordered planning")

T.test("enforces tier requirements, prerequisites, max ranks and tree separation", function()
	local model = assert(Core.BuildModel(MakeFixture()))
	local plan = {}
	local ok, reason, detail = Core.CanAddRank(model, plan, 103)
	T.isFalse(ok)
	T.equal(reason, "tier")
	T.equal(detail.required, 5)
	T.equal(detail.have, 0)

	T.isTrue(Core.AddRank(model, plan, 101))
	T.isTrue(Core.AddRank(model, plan, 101))
	T.isTrue(Core.AddRank(model, plan, 101))
	T.isFalse(Core.AddRank(model, plan, 101), "fourth rank exceeds max rank 3")
	local okMax, reasonMax, detailMax = Core.CanAddRank(model, plan, 101)
	T.isFalse(okMax)
	T.equal(reasonMax, "max_rank")
	T.equal(detailMax.maxRank, 3)

	-- Five points in Fury do not unlock an Arms row-2 talent, and five points
	-- in Arms do not unlock Fury's row-2 talent.
	T.isTrue(Core.AddRank(model, plan, 201))
	T.isTrue(Core.AddRank(model, plan, 201))
	T.isTrue(Core.AddRank(model, plan, 201))
	T.isTrue(Core.AddRank(model, plan, 201))
	T.isTrue(Core.AddRank(model, plan, 201))
	T.isFalse(Core.AddRank(model, plan, 103), "tier points are per tree")
	local okFury = Core.CanAddRank(model, plan, 202)
	T.isTrue(okFury, "five points in Fury unlock Fury's row 2, not Arms' row 2")

	-- Fill Arms tier 1 with Deflect only: tier met, but Rend needs Strike maxed.
	local plan2 = {}
	for _ = 1, 5 do
		T.isTrue(Core.AddRank(model, plan2, 102))
	end
	T.isFalse(Core.AddRank(model, plan2, 102), "Deflect maxed")
	local okPrereq, reasonPrereq, detailPrereq = Core.CanAddRank(model, plan2, 103)
	T.isFalse(okPrereq)
	T.equal(reasonPrereq, "prereq")
	T.equal(detailPrereq.nodeID, 101)
	T.equal(detailPrereq.ranks, 3)
	T.equal(detailPrereq.have, 0)
end)

T.test("enforces the 51-point cap", function()
	local model = CapModel(99)
	local plan = {}
	for i = 1, Core.MAX_POINTS do
		T.isTrue(Core.AddRank(model, plan, 1), "pick " .. i)
	end
	T.equal(#plan, 51)
	T.equal(Core.GetTotals(model, plan), 51)
	local ok, reason, detail = Core.CanAddRank(model, plan, 1)
	T.isFalse(ok)
	T.equal(reason, "plan_full")
	T.equal(detail.cap, 51)
	T.equal(detail.total, 51)
	T.isFalse(Core.AddRank(model, plan, 1))
	T.equal(#plan, 51)
	T.equal(Core.GetTotals(model, plan), 51)
end)

T.test("removes the last planned rank of a talent and prunes dependent picks", function()
	local model = assert(Core.BuildModel(MakeFixture()))
	local plan = {}
	for _ = 1, 3 do assert(Core.AddRank(model, plan, 101)) end
	for _ = 1, 4 do assert(Core.AddRank(model, plan, 102)) end
	for _ = 1, 3 do assert(Core.AddRank(model, plan, 103)) end
	for _ = 1, 3 do assert(Core.AddRank(model, plan, 104)) end
	T.equal(PlanList(plan), "101,101,101,102,102,102,102,103,103,103,104,104,104")
	-- Removing one Deflect rank drops Arms to 9 points; Deep Wounds needs 10,
	-- so its three ranks are pruned after Rend stays valid.
	local removed, dropped = Core.RemoveRank(model, plan, 102)
	T.isTrue(removed)
	T.equal(dropped, 3)
	T.equal(PlanList(plan), "101,101,101,102,102,102,103,103,103")
	T.equal(Core.GetTotals(model, plan), 9)

	-- Removing the last 101 leaves two Strike ranks; Rend now fails its
	-- prerequisite (Strike maxed), so the three Rend picks are pruned.
	removed, dropped = Core.RemoveRank(model, plan, 101)
	T.isTrue(removed)
	T.equal(dropped, 3)
	T.equal(PlanList(plan), "101,101,102,102,102")

	-- Removing a talent that is not planned does nothing.
	removed, dropped = Core.RemoveRank(model, plan, 105)
	T.isFalse(removed)
	T.equal(dropped, 0)
	T.equal(PlanList(plan), "101,101,102,102,102")
end)

T.test("removing one earlier rank keeps later picks that are still valid", function()
	local model = assert(Core.BuildModel(MakeFixture()))
	local plan = {}
	for _ = 1, 3 do assert(Core.AddRank(model, plan, 101)) end
	for _ = 1, 2 do assert(Core.AddRank(model, plan, 102)) end
	for _ = 1, 2 do assert(Core.AddRank(model, plan, 103)) end
	-- Extra Deflect rank after Rend is independent of Rend.
	assert(Core.AddRank(model, plan, 102))
	T.equal(PlanList(plan), "101,101,101,102,102,103,103,102")
	local removed, dropped = Core.RemoveRank(model, plan, 102)
	T.isTrue(removed)
	T.equal(dropped, 0)
	T.equal(PlanList(plan), "101,101,101,102,102,103,103")
end)

T.test("undo pops the last pick and clear empties the plan", function()
	local plan = { 101, 101, 103 }
	T.equal(Core.Undo(plan), 103)
	T.equal(PlanList(plan), "101,101")
	T.equal(Core.Undo(plan), 101)
	T.equal(PlanList(plan), "101")
	T.equal(Core.ClearPlan(plan), 1)
	T.equal(#plan, 0)
	T.isNil(Core.Undo(plan))
	T.equal(Core.ClearPlan(plan), 0)
end)

T.test("next pick skips planned ranks already learned in game", function()
	local plan = { 101, 101, 102, 103 }
	local nextPick = Core.NextPick(plan, {})
	T.equal(nextPick.index, 1)
	T.equal(nextPick.nodeID, 101)
	T.equal(nextPick.rank, 1)

	nextPick = Core.NextPick(plan, { [101] = 1 })
	T.equal(nextPick.index, 2)
	T.equal(nextPick.rank, 2)

	nextPick = Core.NextPick(plan, { [101] = 2 })
	T.equal(nextPick.index, 3)
	T.equal(nextPick.nodeID, 102)
	T.equal(nextPick.rank, 1)

	nextPick = Core.NextPick(plan, { [101] = 5, [102] = 1 })
	T.equal(nextPick.index, 4)
	T.equal(nextPick.nodeID, 103)
	T.equal(nextPick.rank, 1)

	T.isNil(Core.NextPick(plan, { [101] = 3, [102] = 1, [103] = 1 }), "complete plan has no next pick")
	T.isNil(Core.NextPick({}, {}))

	T.equal(Core.CountLearnedPicks(plan, {}), 0)
	T.equal(Core.CountLearnedPicks(plan, { [102] = 1 }), 1, "learned ranks count individually")
	T.equal(Core.CountLearnedPicks(plan, { [101] = 1 }), 1)
	T.equal(Core.CountLearnedPicks(plan, { [101] = 2, [102] = 1, [103] = 1 }), 4)
	T.equal(Core.PlannedRank(plan, 101), 2)
	T.equal(Core.PlannedRank(plan, 104), 0)
end)

T.test("normalizes saved plans in order and caps excess points", function()
	local model = assert(Core.BuildModel(MakeFixture()))
	local raw = {
		999, "junk", 101,
		103, -- invalid here: tier 5 not reached yet
		102, 102, 102, 102, 102,
		101, 101,
		103, 103, 103,
		104, 104, 104,
		104, -- max rank
	}
	local plan = Core.NormalizePlan(model, raw, Core.MAX_POINTS)
	T.equal(PlanList(plan), "101,102,102,102,102,102,101,101,103,103,103,104,104,104")
	T.deepEqual(Core.NormalizePlan(model, plan, Core.MAX_POINTS), plan, "valid plan round-trips")

	local capModel = CapModel(99)
	local rawLong = {}
	for i = 1, 70 do
		rawLong[i] = 1
	end
	local capped = Core.NormalizePlan(capModel, rawLong, Core.MAX_POINTS)
	T.equal(#capped, 51, "normalization enforces the 51 point cap")
	T.equal(Core.NormalizePlan(capModel, "not a plan", Core.MAX_POINTS) and #Core.NormalizePlan(capModel, "not a plan", Core.MAX_POINTS), 0)

	local copy = Core.CopyPlan(plan)
	table.insert(copy, 101)
	T.equal(#plan, 14, "copy is independent")
	T.equal(copy[#copy], 101)
	T.equal(PlanList(plan), "101,102,102,102,102,102,101,101,103,103,103,104,104,104")
end)
