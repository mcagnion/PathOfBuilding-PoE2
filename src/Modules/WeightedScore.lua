-- Path of Building
--
-- Module: Weighted Score
-- Shared weighted stat score computation and weight management.
--

local WeightedScore = {}

local function hydrateWeightMetadata(weights)
	if not (data and data.powerStatList) then
		return weights
	end
	for _, weight in ipairs(weights) do
		if weight.stat then
			for _, stat in ipairs(data.powerStatList) do
				if stat.stat == weight.stat then
					weight.label = weight.label or stat.label
					if weight.transform == nil then
						weight.transform = stat.transform
					end
					break
				end
			end
		end
	end
	return weights
end

-- Default stat weight configuration used when no custom weights are saved.
function WeightedScore.defaultWeights()
	return hydrateWeightMetadata({
		{ stat = "FullDPS", label = "Full DPS", weightMult = 1.0 },
		{ stat = "TotalEHP", label = "Effective Hit Pool", weightMult = 0.5 },
	})
end

-- Returns the current stat weight list from the build's trade query settings,
-- falling back to defaults if none are configured or the build is not available.
function WeightedScore.getWeights(build)
	local tq = build and build.itemsTab and build.itemsTab.tradeQuery
	if tq and tq.statSortSelectionList and #tq.statSortSelectionList > 0 then
		return hydrateWeightMetadata(tq.statSortSelectionList)
	end
	return WeightedScore.defaultWeights()
end

-- Saving invalidates derived scores; cancelling keeps the current ranking.
function WeightedScore.editWeights(build, onSave)
	local tradeQuery = build and build.itemsTab and build.itemsTab.tradeQuery
	if tradeQuery then
		tradeQuery:SetStatWeights(nil, onSave)
	end
end

-- Returns true when any active weight targets FullDPS, so callers can route
-- through the FullDPS-aware calculation path.
function WeightedScore.weightsNeedFullDPS(weights)
	if not weights then
		return false
	end
	for _, statTable in ipairs(weights) do
		if statTable and statTable.stat == "FullDPS" and (statTable.weightMult == nil or statTable.weightMult ~= 0) then
			return true
		end
	end
	return false
end

local function hasFullDPS(output)
	return output and output.FullDPS ~= nil
end

-- Compute a weighted ratio score comparing newOutput to baseOutput.
-- Each stat contributes: weight * (newOutput[stat] / baseOutput[stat]).
-- A neutral candidate scores approximately sum(weights).
function WeightedScore.computeRatioScore(baseOutput, newOutput, weights)
	if not weights then
		return 0
	end
	weights = hydrateWeightMetadata(weights)
	local meanStatDiff = 0
	local function ratioModSums(...)
		local baseModSum = 0
		local newModSum = 0
		for _, statTable in ipairs({ ... }) do
			baseModSum = baseModSum + data.powerStatList.GetFromOutput(baseOutput, statTable, true)
			newModSum = newModSum + data.powerStatList.GetFromOutput(newOutput, statTable, true)
		end

		if baseModSum == math.huge then
			return 0
		elseif newModSum == math.huge then
			return data.misc.maxStatIncrease
		else
			return math.min(newModSum / ((baseModSum ~= 0) and baseModSum or 1), data.misc.maxStatIncrease)
		end
	end
	for _, statTable in ipairs(weights) do
		local weightMult = statTable.weightMult or 0
		if statTable.stat and weightMult ~= 0 then
			local modSumRatio
			if statTable.stat == "FullDPS" and not (hasFullDPS(baseOutput) and hasFullDPS(newOutput)) then
				modSumRatio = ratioModSums({ stat = "TotalDPS" }, { stat = "TotalDotDPS" }, { stat = "CombinedDPS" })
			else
				modSumRatio = ratioModSums(statTable)
			end
			if statTable.transform then
				modSumRatio = statTable.transform(modSumRatio)
			end
			meanStatDiff = meanStatDiff + (modSumRatio or 0) * weightMult
		end
	end
	return meanStatDiff
end

-- Append a contextual "Edit Weights..." action to a sort dropdown list when the
-- list contains the WeightedScore entry.
function WeightedScore.appendEditWeightsAction(sortDropList, openEditor)
	local hasWeightedScore = false
	for _, entry in ipairs(sortDropList) do
		if entry.isWeightedScore then
			hasWeightedScore = true
			break
		end
	end
	if not hasWeightedScore then
		return
	end
	table.insert(sortDropList, {
		label = colorCodes.TIP .. "Edit Weights...",
		isAction = true,
		action = openEditor,
	})
end

function WeightedScore.createSortHandler(sortDropList, controls, build, applySort, clearSortValues)
	local activeSort = sortDropList[1]
	WeightedScore.appendEditWeightsAction(sortDropList, function()
		controls.sort:SelByValue(activeSort.stat, "stat")
		WeightedScore.editWeights(build, function()
			clearSortValues()
			applySort(activeSort, true)
		end)
	end)
	return function(index, value)
		if value.isAction then
			value.action()
		else
			activeSort = value
			applySort(value, true)
		end
	end
end

return WeightedScore
