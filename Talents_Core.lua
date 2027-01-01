-- SuppleForever - Talents_Core.lua
-- Pure talent planner logic. Builds a layout model from trait API data and
-- validates ordered picks against prerequisites, tier requirements and the
-- 51-point cap. No WoW globals are touched here so everything is testable in
-- plain Lua 5.1.
local _, root = ...
root.Talents = root.Talents or {}
local Talents = root.Talents
local Core = {}
Talents.Core = Core

Core.MAX_POINTS = 51
Core.FALLBACK_ICON = 134400
Core.GRID_TOLERANCE = 100
Core.OUTLIER_DISTANCE = 1500
Core.EDGE_SUFFICIENT = 2
Core.EDGE_REQUIRED = 3
Core.NODE_SUBTREE_SELECTION = 3
Core.DEFAULT_POINTS_PER_TIER = 5

local floor = math.floor
local abs = math.abs
local min = math.min

local function Call(fn, ...)
	if type(fn) ~= "function" then
		return nil
	end
	return fn(...)
end

-- Points required in a node's tree. Live "spend N points" conditions win; when
-- the tree has no tier conditions at all, fall back to the classic 5 points
-- per row.
function Core.GetTierRequirement(node)
	if type(node) ~= "table" then
		return 0
	end
	if node.tier ~= nil then
		return node.tier
	end
	return math.max(0, (node.row or 1) - 1) * Core.DEFAULT_POINTS_PER_TIER
end

local function AddSpendConditions(api, conditionIDs, result)
	for _, condID in ipairs(conditionIDs or {}) do
		local cond = Call(api.GetConditionInfo, api.configID, condID)
		local amount = cond and tonumber(cond.spentAmountRequired) or 0
		local currencyID = cond and cond.traitCurrencyID
		if amount > 0 and currencyID then
			if not result[currencyID] or amount > result[currencyID] then
				result[currencyID] = amount
			end
		end
	end
	return result
end

local function GetDisplay(api, entryID)
	local entryInfo = entryID and Call(api.GetEntryInfo, api.configID, entryID)
	local definition
	if entryInfo and entryInfo.definitionID then
		definition = Call(api.GetDefinitionInfo, entryInfo.definitionID)
	end
	local spellID = definition and definition.spellID
	local name = definition and definition.overrideName
	if type(name) ~= "string" or name == "" then
		name = nil
	end
	if not name and spellID then
		name = Call(api.GetSpellName, spellID)
	end
	if type(name) ~= "string" or name == "" then
		name = nil
	end
	local icon = definition and definition.overrideIcon
	if icon == 0 or icon == "" then
		icon = nil
	end
	if not icon and spellID then
		icon = Call(api.GetSpellTexture, spellID)
	end
	if icon == 0 or icon == "" then
		icon = nil
	end
	if not icon then
		icon = Core.FALLBACK_ICON
	end
	return entryInfo, spellID, name, icon
end

-- A misplaced node sits absurdly far from every other node on either axis.
local function IsOutlier(rawNodes, index)
	if #rawNodes <= 1 then
		return false
	end
	local node = rawNodes[index].node
	local x = tonumber(node.posX) or 0
	local y = tonumber(node.posY) or 0
	local nearX, nearY = false, false
	for otherIndex, other in ipairs(rawNodes) do
		if otherIndex ~= index then
			local ox = tonumber(other.node.posX) or 0
			local oy = tonumber(other.node.posY) or 0
			if abs(ox - x) <= Core.OUTLIER_DISTANCE then
				nearX = true
			end
			if abs(oy - y) <= Core.OUTLIER_DISTANCE then
				nearY = true
			end
		end
	end
	return (not nearX) or (not nearY)
end

-- Groups nearly equal positions into clusters and returns the smallest gap
-- between neighbouring cluster centres. This turns raw tenths-of-a-pixel
-- coordinates into a clean grid metric.
local function GridStep(values)
	table.sort(values)
	local centers, sum, count, last = {}, 0, 0, nil
	for _, value in ipairs(values) do
		if last and value - last > Core.GRID_TOLERANCE then
			centers[#centers + 1] = sum / count
			sum, count = 0, 0
		end
		sum, count, last = sum + value, count + 1, value
	end
	if count > 0 then
		centers[#centers + 1] = sum / count
	end
	local step
	for i = 2, #centers do
		local delta = centers[i] - centers[i - 1]
		if delta > 0 and (not step or delta < step) then
			step = delta
		end
	end
	if not step or step <= 0 then
		return 1
	end
	return step
end

-- Builds the planner model from a trait source:
--   api = { configID, treeID, GetGroupDisplayInfoByTreeID, GetGroupCurrencyInfo,
--           GetTreeNodes, GetNodeInfo, GetEntryInfo, GetDefinitionInfo,
--           GetConditionInfo, GetSpellName, GetSpellTexture }
-- Returns model or nil, reason.
function Core.BuildModel(api)
	if type(api) ~= "table" then
		return nil, "no_api"
	end
	local configID, treeID = api.configID, api.treeID
	if not configID or not treeID then
		return nil, "no_config"
	end
	local groups = Call(api.GetGroupDisplayInfoByTreeID, treeID)
	if type(groups) ~= "table" or #groups == 0 then
		return nil, "no_groups"
	end
	local sortedGroups = {}
	for i = 1, #groups do
		sortedGroups[i] = groups[i]
	end
	table.sort(sortedGroups, function(a, b)
		local ao, bo = tonumber(a.orderIndex) or 0, tonumber(b.orderIndex) or 0
		if ao ~= bo then
			return ao < bo
		end
		return (tonumber(a.groupID) or 0) < (tonumber(b.groupID) or 0)
	end)

	local model = {
		configID = configID,
		treeID = treeID,
		trees = {},
		nodes = {},
		nodeList = {},
		skipped = {},
		hasTiers = false,
	}
	local tabByGroup, groupIDs = {}, {}
	for index, group in ipairs(sortedGroups) do
		local name = group.displayName
		if type(name) ~= "string" or name == "" then
			name = "Tree " .. tostring(index)
		end
		model.trees[index] = {
			index = index,
			groupID = group.groupID,
			treeID = group.treeID or treeID,
			name = name,
			icon = group.icon,
			currencyID = nil,
			nodes = {},
			nodeList = {},
		}
		if group.groupID then
			tabByGroup[group.groupID] = index
			groupIDs[#groupIDs + 1] = group.groupID
		end
	end

	local currencyInfos
	if #groupIDs > 0 then
		currencyInfos = Call(api.GetGroupCurrencyInfo, configID, groupIDs)
	end
	for _, info in ipairs(currencyInfos or {}) do
		local tabIndex = tabByGroup[info.traitNodeGroupID]
		local tree = tabIndex and model.trees[tabIndex]
		local currency = info.currencyInfos and info.currencyInfos[1]
		local currencyID = currency and currency.traitCurrencyID or info.traitCurrencyID
		if tree and currencyID then
			tree.currencyID = currencyID
		end
	end

	local candidates = {}
	local seen = {}
	for _, listedID in ipairs(Call(api.GetTreeNodes, treeID) or {}) do
		if not seen[listedID] then
			seen[listedID] = true
			local node = Call(api.GetNodeInfo, configID, listedID)
			if node then
				local id = tonumber(node.ID or listedID)
				local maxRanks = tonumber(node.maxRanks) or 0
				if id and id ~= 0 and node.isVisible ~= false and maxRanks > 0
					and node.entryIDs and node.entryIDs[1]
					and node.type ~= Core.NODE_SUBTREE_SELECTION then
					local tabIndex
					for _, groupID in ipairs(node.groupIDs or {}) do
						tabIndex = tabIndex or tabByGroup[groupID]
					end
					if tabIndex then
						candidates[#candidates + 1] = { node = node, tab = tabIndex, nodeID = id }
					end
				end
			end
		end
	end
	if #candidates == 0 then
		return nil, "no_nodes"
	end

	local kept, skipped = {}, {}
	for index, entry in ipairs(candidates) do
		if IsOutlier(candidates, index) then
			skipped[#skipped + 1] = entry
		else
			kept[#kept + 1] = entry
		end
	end
	if #kept == 0 then
		kept, skipped = candidates, {}
	end

	local xs, ys, minY, minX = {}, {}, nil, {}
	for _, entry in ipairs(kept) do
		local x = tonumber(entry.node.posX) or 0
		local y = tonumber(entry.node.posY) or 0
		entry.x, entry.y = x, y
		xs[#xs + 1] = x
		ys[#ys + 1] = y
		minY = minY and min(minY, y) or y
		local tab = entry.tab
		minX[tab] = minX[tab] and min(minX[tab], x) or x
	end
	local stepX, stepY = GridStep(xs), GridStep(ys)

	local votes = {}
	for _, entry in ipairs(kept) do
		local node = entry.node
		local entryID = node.entryIDs[1]
		local entryInfo, spellID, name, icon = GetDisplay(api, entryID)
		entry.entryID = entryID
		entry.entryInfo = entryInfo
		entry.spellID = spellID
		entry.name = name
		entry.icon = icon
		local spend = {}
		AddSpendConditions(api, node.conditionIDs, spend)
		AddSpendConditions(api, entryInfo and entryInfo.conditionIDs, spend)
		entry.spend = spend
		votes[entry.tab] = votes[entry.tab] or {}
		for currencyID in pairs(spend) do
			votes[entry.tab][currencyID] = (votes[entry.tab][currencyID] or 0) + 1
		end
	end

	-- The client can report a tree's currency only after points were spent in
	-- it, so when it is missing use the currency most spend conditions name.
	for index, tree in ipairs(model.trees) do
		if not tree.currencyID then
			local bestID, bestCount
			for currencyID, count in pairs(votes[index] or {}) do
				if not bestCount or count > bestCount
					or (count == bestCount and currencyID < bestID) then
					bestID, bestCount = currencyID, count
				end
			end
			tree.currencyID = bestID
		end
		if tree.currencyID then
			model.hasTiers = true
		end
	end

	local byNode = {}
	for _, entry in ipairs(kept) do
		local node = entry.node
		local tree = model.trees[entry.tab]
		local row = floor((entry.y - minY) / stepY + 0.5) + 1
		local column = floor((entry.x - minX[entry.tab]) / stepX + 0.5) + 1
		if row < 1 then row = 1 end
		if column < 1 then column = 1 end
		local tier
		if model.hasTiers then
			tier = (tree.currencyID and entry.spend[tree.currencyID]) or 0
		end
		local maxRank = tonumber(node.maxRanks)
			or tonumber(entry.entryInfo and entry.entryInfo.maxRanks) or 1
		if maxRank < 1 then maxRank = 1 end
		local object = {
			id = entry.nodeID,
			nodeID = entry.nodeID,
			entryID = entry.entryID,
			spellID = entry.spellID,
			name = entry.name or ("Node " .. tostring(entry.nodeID)),
			icon = entry.icon or Core.FALLBACK_ICON,
			maxRank = maxRank,
			treeIndex = entry.tab,
			row = row,
			column = column,
			tier = tier,
			prereqs = {},
		}
		tree.nodes[object.id] = object
		tree.nodeList[#tree.nodeList + 1] = object
		model.nodes[object.id] = object
		model.nodeList[#model.nodeList + 1] = object
		byNode[object.id] = object
	end

	-- Outgoing edges live on the source node. Only the two availability edge
	-- types are prerequisites; visual and mutually-exclusive edges are ignored.
	for _, entry in ipairs(kept) do
		local source = byNode[entry.nodeID]
		for _, edge in ipairs(entry.node.visibleEdges or {}) do
			local target = byNode[edge.targetNode]
			local edgeType = edge.type
			if source and target and target ~= source and target.treeIndex == source.treeIndex
				and (edgeType == Core.EDGE_REQUIRED or edgeType == Core.EDGE_SUFFICIENT) then
				local duplicate = false
				for _, req in ipairs(target.prereqs) do
					if req.nodeID == source.id then
						duplicate = true
						break
					end
				end
				if not duplicate then
					target.prereqs[#target.prereqs + 1] = {
						nodeID = source.id,
						ranks = source.maxRank,
					}
				end
			end
		end
	end

	for _, tree in ipairs(model.trees) do
		table.sort(tree.nodeList, function(a, b)
			if a.row ~= b.row then
				return a.row < b.row
			end
			if a.column ~= b.column then
				return a.column < b.column
			end
			return a.id < b.id
		end)
	end
	for _, node in ipairs(model.nodeList) do
		table.sort(node.prereqs, function(a, b)
			return a.nodeID < b.nodeID
		end)
	end
	table.sort(model.nodeList, function(a, b)
		if a.treeIndex ~= b.treeIndex then
			return a.treeIndex < b.treeIndex
		end
		if a.row ~= b.row then
			return a.row < b.row
		end
		if a.column ~= b.column then
			return a.column < b.column
		end
		return a.id < b.id
	end)

	for _, entry in ipairs(skipped) do
		local entryID = entry.node.entryIDs and entry.node.entryIDs[1]
		local _, _, name = GetDisplay(api, entryID)
		model.skipped[#model.skipped + 1] = {
			nodeID = entry.nodeID,
			treeIndex = entry.tab,
			name = name or ("Node " .. tostring(entry.nodeID)),
		}
	end

	return model
end

-- Counts how many times a node appears in the ordered pick list.
function Core.PlannedRank(plan, nodeID)
	local count = 0
	for i = 1, #plan do
		if plan[i] == nodeID then
			count = count + 1
		end
	end
	return count
end

-- Returns total planned points, points per tree and ranks per node.
function Core.GetTotals(model, plan)
	local total = 0
	local treeCounts, nodeCounts = {}, {}
	for i = 1, #model.trees do
		treeCounts[i] = 0
	end
	for i = 1, #plan do
		local nodeID = plan[i]
		local node = model.nodes[nodeID]
		if node then
			total = total + 1
			treeCounts[node.treeIndex] = (treeCounts[node.treeIndex] or 0) + 1
			nodeCounts[nodeID] = (nodeCounts[nodeID] or 0) + 1
		end
	end
	return total, treeCounts, nodeCounts
end

-- Checks whether one more rank of nodeID may be appended to the plan.
function Core.CanAddRank(model, plan, nodeID, maxPoints)
	if type(model) ~= "table" or type(model.nodes) ~= "table" or type(plan) ~= "table" then
		return false, "unknown_node"
	end
	local node = model.nodes[nodeID]
	if not node then
		return false, "unknown_node"
	end
	local cap = tonumber(maxPoints) or Core.MAX_POINTS
	local total, treeCounts, nodeCounts = Core.GetTotals(model, plan)
	if total >= cap then
		return false, "plan_full", { total = total, cap = cap }
	end
	local rank = nodeCounts[nodeID] or 0
	if rank >= (node.maxRank or 1) then
		return false, "max_rank", { rank = rank, maxRank = node.maxRank }
	end
	local treePoints = treeCounts[node.treeIndex] or 0
	local required = Core.GetTierRequirement(node)
	if treePoints < required then
		return false, "tier", {
			have = treePoints,
			required = required,
			treeIndex = node.treeIndex,
		}
	end
	for _, req in ipairs(node.prereqs or {}) do
		local have = nodeCounts[req.nodeID] or 0
		local needed = req.ranks or 1
		if have < needed then
			return false, "prereq", {
				nodeID = req.nodeID,
				ranks = needed,
				have = have,
			}
		end
	end
	return true
end

function Core.AddRank(model, plan, nodeID, maxPoints)
	local ok, reason, detail = Core.CanAddRank(model, plan, nodeID, maxPoints)
	if not ok then
		return false, reason, detail
	end
	plan[#plan + 1] = nodeID
	return true
end

-- Removes the latest planned rank of nodeID, then replays the rest so picks
-- that depended on the removed rank are dropped too.
function Core.RemoveRank(model, plan, nodeID, maxPoints)
	if type(plan) ~= "table" then
		return false, 0
	end
	local index
	for i = #plan, 1, -1 do
		if plan[i] == nodeID then
			index = i
			break
		end
	end
	if not index then
		return false, 0
	end
	table.remove(plan, index)
	local kept = {}
	local remaining = #plan
	for i = 1, remaining do
		local id = plan[i]
		if Core.CanAddRank(model, kept, id, maxPoints) then
			kept[#kept + 1] = id
		end
	end
	local dropped = remaining - #kept
	for i = remaining, 1, -1 do
		plan[i] = nil
	end
	for i = 1, #kept do
		plan[i] = kept[i]
	end
	return true, dropped
end

function Core.Undo(plan)
	if type(plan) ~= "table" or #plan == 0 then
		return nil
	end
	return table.remove(plan)
end

function Core.ClearPlan(plan)
	if type(plan) ~= "table" then
		return 0
	end
	local count = #plan
	for i = count, 1, -1 do
		plan[i] = nil
	end
	return count
end

-- Returns the next planned pick that is not learned yet, or nil when every
-- planned rank is already known. learnedRanks maps nodeID -> learned rank.
function Core.NextPick(plan, learnedRanks)
	local seen = {}
	for index, nodeID in ipairs(plan or {}) do
		seen[nodeID] = (seen[nodeID] or 0) + 1
		local learned = (learnedRanks and learnedRanks[nodeID]) or 0
		if learned < seen[nodeID] then
			return {
				index = index,
				nodeID = nodeID,
				rank = seen[nodeID],
			}
		end
	end
	return nil
end

-- How many planned picks are already learned in game.
function Core.CountLearnedPicks(plan, learnedRanks)
	local seen, done = {}, 0
	for index = 1, #(plan or {}) do
		local nodeID = plan[index]
		seen[nodeID] = (seen[nodeID] or 0) + 1
		if ((learnedRanks and learnedRanks[nodeID]) or 0) >= seen[nodeID] then
			done = done + 1
		end
	end
	return done
end

-- Replays raw picks and keeps only the valid ones, capped at maxPoints.
function Core.NormalizePlan(model, rawPlan, maxPoints)
	local plan = {}
	if type(model) ~= "table" or type(rawPlan) ~= "table" then
		return plan
	end
	for i = 1, #rawPlan do
		local nodeID = rawPlan[i]
		if type(nodeID) == "number" and Core.CanAddRank(model, plan, nodeID, maxPoints) then
			plan[#plan + 1] = nodeID
		end
	end
	return plan
end

function Core.CopyPlan(plan)
	local copy = {}
	for i = 1, #(plan or {}) do
		copy[i] = plan[i]
	end
	return copy
end

return Core
