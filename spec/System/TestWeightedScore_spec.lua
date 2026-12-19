local function findOption(control, stat)
	for index, entry in ipairs(control.list) do
		if entry.stat == stat then
			return index, entry
		end
	end
end

describe("Weighted Score selectors", function()
	local originalCalculator
	local originalCorruptions
	local originalCompareCalcs
	local originalConfigOptions
	local originalUniqueDB
	local originalItemFilter
	local originalItemSort

	before_each(function()
		newBuild()
		originalCalculator = build.calcsTab.GetMiscCalculator
		originalCorruptions = data.itemMods.Corruption
		originalCompareCalcs = build.compareTab.calcs
		originalConfigOptions = build.compareTab.configOptions
		originalUniqueDB = build.itemsTab.controls.uniqueDB.db
		originalItemFilter = build.itemsTab.controls.uniqueDB.DoesItemMatchFilters
		originalItemSort = build.itemsTab.controls.uniqueDB.sortDetail
		build.itemsTab.tradeQuery.statSortSelectionList = {
			{ stat = "FullDPS", label = "Full DPS", weightMult = 1 },
			{ stat = "TotalEHP", label = "Effective Hit Pool", weightMult = 1 },
		}
	end)

	after_each(function()
		build.calcsTab.GetMiscCalculator = originalCalculator
		data.itemMods.Corruption = originalCorruptions
		build.compareTab.calcs = originalCompareCalcs
		build.compareTab.configOptions = originalConfigOptions
		build.itemsTab.controls.uniqueDB.db = originalUniqueDB
		build.itemsTab.controls.uniqueDB.DoesItemMatchFilters = originalItemFilter
		build.itemsTab.controls.uniqueDB.sortDetail = originalItemSort
		while main.popups[1] do
			main:ClosePopup()
		end
	end)

	local function createItem(crafted)
		build.itemsTab:CreateDisplayItemFromRaw([[
Rarity: RARE
Weighted Sort Robe
Elementalist Robe
Item Level: 86
]] .. (crafted and [[
Crafted: true
Prefix: None
Prefix: None
Prefix: None
Suffix: None
Suffix: None
Suffix: None
]] or "") .. [[
Quality: 20
Implicits: 0
]])
	end

	local function installCalculator(modField)
		local calls = { }
		build.calcsTab.GetMiscCalculator = function()
			return function(params, useFullDPS)
				local item = params and params.repItem
				if item then
					table.insert(calls, { item = item, fullDPS = useFullDPS })
				end
				if item == build.itemsTab.displayItem then
					return { FullDPS = 200, TotalEHP = 100 }
				elseif item and #item[modField] > 1 then
					return { FullDPS = 180, TotalEHP = 120 }
				end
				return { FullDPS = 150, TotalEHP = 140 }
			end, { FullDPS = 1, TotalEHP = 5000 }
		end
		return calls
	end

	local function selectWeighted(control)
		local index = findOption(control, "WeightedScore")
		assert.is_not_nil(index, "Weighted Score must be available in this selector")
		control:SetSel(index)
		return index
	end

	local function editWeights(control, index, save)
		assert.is_function(control.list[index + 1].action, "weight editing belongs beside Weighted Score")
		control:SetSel(index + 1)
		local editor = main.popups[1].controls
		assert.is_not_nil(editor.ListControl, "the real weight editor must open")
		for row, entry in ipairs(editor.ListControl.list) do
			editor.ListControl:OnSelClick(row, entry)
			editor.Slider:SetVal(entry.stat.stat == "FullDPS" and 1 or 0)
		end
		if save then editor.finalise:Click() else editor.cancel:Click() end
		assert.are.equal("WeightedScore", control:GetSelValue().stat)
	end

	local function tooltipText(tooltip)
		local lines = { }
		for _, line in ipairs(tooltip.lines) do
			table.insert(lines, line.text)
		end
		return table.concat(lines, "\n")
	end

	it("shows the Trader breakdown for each pasted ring replacement and skips unrelated tooltips", function()
		local tab = build.itemsTab
		tab.tradeQuery.statSortSelectionList[2].weightMult = 0.5
		build.calcsTab.GetMiscCalculator = function()
			return function(params)
				return { FullDPS = params.repSlotName == "Ring 1" and 120 or 80, TotalEHP = 90 }
			end, { FullDPS = 100, TotalEHP = 100 }
		end
		tab:CreateDisplayItemFromRaw([[
Item Class: Rings
Rarity: Rare
Test Band
Iron Ring
--------
Item Level: 10
--------
+10 to maximum Life
]], true)
		local text = tooltipText(tab.displayItemTooltip)
		assert.is_truthy(text:find("Score Breakdown:", 1, true))
		assert.is_truthy(text:find("Full DPS: +20.0%^7 (weight: 1.00)", 1, true))
		assert.is_truthy(text:find("Effective Hit Pool: -10.0%^7 (weight: 0.50)", 1, true))
		assert.is_truthy(text:find("Overall: +10.0%", 1, true))
		assert.is_truthy(text:find("Overall: -16.7%", 1, true))

		local hover = new("Tooltip"):Tooltip()
		tab:AddItemTooltip(hover, tab.displayItem)
		assert.is_nil(tooltipText(hover):find("Score Breakdown:", 1, true))
	end)

	it("scores replacement and removal with the current build weights", function()
		local tab = build.itemsTab
		local trade = tab.tradeQuery
		local lifeWeights = { { stat = "Life", label = "Life", weightMult = 1 } }
		trade.statSortSelectionList = lifeWeights
		local scores = { }
		function trade:AddScoreBreakdown(tooltip, evaluation)
			table.insert(scores, self:GetResultScorePercent(evaluation))
		end
		tab:CreateDisplayItemFromRaw("Rarity: MAGIC\nIron Ring\nImplicits: 0\n+20 to maximum Life", true)
		local ring = tab.displayItem
		local gain = scores[1]
		assert.is_true(gain > 0)

		tab:AddDisplayItem(true)
		scores = { }
		local hover = new("Tooltip"):Tooltip()
		tab.controls.itemList:AddValueTooltip(hover, 1, ring.id)
		assert.are.equal(gain, scores[1])
		trade.statSortSelectionList = { { stat = "Mana", label = "Mana", weightMult = 1 } }
		scores = { }
		tab.controls.itemList:AddValueTooltip(hover, 1, ring.id)
		assert.are.equal(0, scores[1])

		local slot = tab.slots["Ring 1"]
		slot:SetSelItemId(ring.id)
		tab:PopulateSlots()
		build.buildFlag = true
		runCallback("OnFrame")
		trade.statSortSelectionList = lifeWeights
		scores = { }
		slot.tooltipFunc(new("Tooltip"):Tooltip(), "IN", slot.selIndex)
		assert.is_true(scores[1] < 0)
	end)

	it("updates a visible preview after saving weights or hiding comparisons", function()
		local tab = build.itemsTab
		build.viewMode = "ITEMS"
		createItem(false)
		local control = tab.controls.craftingSorting
		local index = selectWeighted(control)
		local function hasEHPWeight()
			return tooltipText(tab.displayItemTooltip):find("Effective Hit Pool:", 1, true) ~= nil
		end
		editWeights(control, index, false)
		runCallback("OnFrame")
		assert.is_true(hasEHPWeight())
		editWeights(control, index, true)
		runCallback("OnFrame")
		assert.is_false(hasEHPWeight())
		assert.is_truthy(tooltipText(tab.displayItemTooltip):find("Overall:", 1, true))
		tab.showStatDifferences = false
		build.buildFlag = true
		runCallback("OnFrame")
		assert.is_nil(tooltipText(tab.displayItemTooltip):find("Score Breakdown:", 1, true))
	end)

	it("evaluates contextual power stats and Full DPS requirements", function()
		local weighted
		for _, stat in ipairs(data.powerStatList) do
			if stat.stat == "WeightedScore" then weighted = stat end
		end
		assert.is_true(data.powerStatList.RequiresFullDPS(weighted, build))
		assert.is_true(data.powerStatList.RequiresFullDPS({ stat = "FullDPS", requiresFullDPS = true }, build))
		assert.is_false(data.powerStatList.RequiresFullDPS({ stat = "Life" }, build))
		assert.are.equal(2150, data.powerStatList.GetValue({ FullDPS = 150, TotalEHP = 140 }, weighted, build, { FullDPS = 200, TotalEHP = 100 }))
		assert.near(150, build.calcsTab:CalculatePowerStat(weighted, { FullDPS = 150, TotalEHP = 140 }, { FullDPS = 200, TotalEHP = 100 }), 0.0001)
		assert.are.equal(-37, data.powerStatList.GetValue({ PhysicalTakenHit = 37 }, { stat = "PhysicalTakenHit", transform = function(value) return -value end }, build))
		build.itemsTab.tradeQuery.statSortSelectionList[1].weightMult = 0
		assert.is_false(data.powerStatList.RequiresFullDPS(weighted, build))
	end)

	it("ranks crafted affixes against the displayed item and refreshes after editing weights", function()
		createItem(true)
		local calls = installCalculator("explicitModLines")
		local control = build.itemsTab.controls.craftingSorting
		local index = selectWeighted(control)
		local affixControl = build.itemsTab.controls.displayItemAffix1
		assert.are.equal(2150, affixControl.list[2].sortValue)
		assert.is_true(#calls > 1)
		for _, call in ipairs(calls) do assert.is_true(call.fullDPS) end
		editWeights(control, index, false)
		assert.are.equal(2150, affixControl.list[2].sortValue)
		editWeights(control, index, true)
		assert.are.equal(900, affixControl.list[2].sortValue)
	end)

	for _, case in ipairs({
		{ name = "custom modifiers", open = "AddCustomModifierToDisplayItem", field = "explicitModLines", list = "modSelect" },
		{ name = "corruptions", open = "CorruptDisplayItem", field = "enchantModLines", list = "enchant1" },
	}) do
		it("ranks " .. case.name .. " and invalidates cached scores only when weights are saved", function()
			createItem(false)
			if case.list == "enchant1" then
				data.itemMods.Corruption = {
					Life = { "+10 to maximum Life", type = "Corrupted", modTags = { }, statOrder = { 1 }, group = "Life", level = 1 },
					Damage = { "10% increased Damage", "5% increased Attack Speed", type = "Corrupted", modTags = { }, statOrder = { 2, 3 }, group = "Damage", level = 1 },
				}
				build.itemsTab.displayItem.GetModSpawnWeight = function() return 1 end
			end
			local calls = installCalculator(case.field)
			build.itemsTab[case.open](build.itemsTab)
			local controls = main.popups[1].controls
			local index = selectWeighted(controls.sort)
			local function bestScore()
				for _, option in ipairs(controls[case.list].list) do
					if type(option) == "table" and option.sortValue then return option.sortValue end
				end
				return nil
			end
			local function checkRanking(afterSave)
				if case.list == "enchant1" then
					local best = controls.enchant1.list[2].mod
					assert.is_not_nil(best)
					if afterSave then assert.is_true(#best > 1) else assert.are.equal(1, #best) end
				else
					assert.are.equal(afterSave and 900 or 2150, bestScore())
				end
			end
			checkRanking(false)
			assert.is_true(#calls > 1)
			for _, call in ipairs(calls) do assert.is_true(call.fullDPS) end
			local previousCalls = #calls
			editWeights(controls.sort, index, false)
			assert.are.equal(previousCalls, #calls, "Cancel leaves the existing ranking intact")
			checkRanking(false)
			editWeights(controls.sort, index, true)
			assert.is_true(#calls > previousCalls, "Save recalculates candidates instead of using stale scores")
			checkRanking(true)
		end)
	end

	it("refreshes unique item scores when weights are saved from crafting", function()
		createItem(true)
		local control = build.itemsTab.controls.uniqueDB
		local item = build.itemsTab.displayItem
		local _, weighted = findOption(build.itemsTab.controls.craftingSorting, "WeightedScore")
		control.db = { list = { item } }
		control.DoesItemMatchFilters = function() return true end
		control.sortDetail = weighted
		build.calcsTab.GetMiscCalculator = function()
			return function(params, useFullDPS)
				assert.is_true(useFullDPS)
				return params and { FullDPS = 150, TotalEHP = 140 } or { FullDPS = 200, TotalEHP = 100 }
			end, { FullDPS = 1, TotalEHP = 5000 }
		end
		control:ListBuilder()
		assert.are.equal(item, control.list[1])
		assert.near(150, item.measuredPower, 0.0001)
		control.listBuildFlag = false
		control.listOutputRevision = build.outputRevision
		local sorting = build.itemsTab.controls.craftingSorting
		local index = selectWeighted(sorting)
		editWeights(sorting, index, true)
		build.itemsTab.maxY = main.screenH
		control:Draw(main.viewPort)
		assert.near(-250, item.measuredPower, 0.0001, "the existing unique list must use weights saved from crafting")
	end)

	it("compares changed configurations using full DPS on both sides", function()
		local compareTab = build.compareTab
		local _, weighted = findOption(compareTab.controls.comparePowerStatSelect, "WeightedScore")
		local fullDPSCalls = 0
		compareTab.configOptions = { { var = "weightedScoreTest", type = "check", label = "Test", apply = function() end } }
		compareTab.calcs = {
			getMiscCalculator = function(owner)
				local changed = owner.configTab.input.weightedScoreTest
				return function(_, useFullDPS)
					assert.is_true(useFullDPS)
					fullDPSCalls = fullDPSCalls + 1
					return { FullDPS = changed and 300 or 200, TotalEHP = 100 }
				end, { FullDPS = 1, TotalEHP = 5000 }
			end,
		}
		local entry = { configTab = { input = { weightedScoreTest = true } } }
		compareTab.comparePowerStat = weighted
		compareTab.comparePowerCategories = { config = true }
		compareTab:RunComparePowerReport(entry)
		assert.are.equal(2, fullDPSCalls)
		assert.are.equal(1, #compareTab.comparePowerResults)
		assert.are.equal(500, compareTab.comparePowerResults[1].impact)
		assert.are.equal(25, compareTab.comparePowerResults[1].impactPercent)
		assert.is_nil(build.configTab.input.weightedScoreTest)
		createItem(true)
		installCalculator("explicitModLines")
		local sorting = build.itemsTab.controls.craftingSorting
		local index = selectWeighted(sorting)
		build.calcsTab.powerBuildFlag = false
		editWeights(sorting, index, false)
		assert.is_false(build.calcsTab.powerBuildFlag)
		compareTab:RunComparePowerReport(entry)
		assert.are.equal(25, compareTab.comparePowerResults[1].impactPercent)
		editWeights(sorting, index, true)
		compareTab:RunComparePowerReport(entry)
		assert.are.equal(500, compareTab.comparePowerResults[1].impact)
		assert.are.equal(50, compareTab.comparePowerResults[1].impactPercent, "the existing compare report must use weights saved from crafting")
		assert.is_true(build.calcsTab.powerBuildFlag, "the existing tree report must also be recalculated")
	end)
end)
