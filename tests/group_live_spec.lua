local wow = require("tests.helpers.wow")

-- Ben, Dec 26: a run's finds only showed after clicking the group or folder again.
describe("groups: finds show as they arrive", function()
	local ns, env, G, items, queries, browse

	local function Key(id, level, suffix) return { itemID = id, itemLevel = level, itemSuffix = suffix or 0, battlePetSpeciesID = 0 } end

	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sell.lua",
			"SellRows.lua", "Search.lua", "BuyKit.lua", "GroupList.lua", "Groups.lua", "Sales.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			rawset(e.Enum, "ItemCommodityStatus", { Unknown = 0, Item = 1, Commodity = 2 })
			require("tests.helpers.frames").FrameMock(e)
		end)
		ns.test.Init()
		G = ns.Groups
		env.items[901] = { name = "Gladius", sell = 200, classID = 2, subclassID = 7, equipLoc = "INVTYPE_WEAPON",
			minLevel = 8, ilvl = 8 }
		ns.ahOpen, queries, browse = true, 0, {}
		for i, price in ipairs({ 100, 800, 900, 1000, 4000 }) do
			browse[i] = { itemKey = Key(901, 7 + i, i), totalQuantity = 1, minPrice = price }
		end
		local AH = env.C_AuctionHouse
		AH.SendBrowseQuery = function() queries = queries + 1 end
		AH.HasFullBrowseResults = function() return true end
		AH.GetBrowseResults = function() return browse end
		AH.GetNumItemSearchResults = function() return 0 end
		AH.GetItemKeyInfo = function() return { itemName = "Gladius of the Monkey", quality = 2 } end
		rawset(env.Enum, "AuctionHouseFilter", { PoorQuality = 1, CommonQuality = 2, UncommonQuality = 3 })
		ns.RefreshWindow = function() G.Refresh() end
	end)

	local function New(name, folder)
		local g = G.Save(nil, { name = name, text = "of the Monkey", type = "1h", min = 0, max = 0 })
		g.folder = folder
		return g
	end

	local function Build()
		ns.BuyTabs.Groups.Build(env.CreateFrame("Frame"))
		G.page.items.SetRows = function(_, rows) items = rows end
		G.Refresh()
	end

	local function Answer() G.OnEvent(nil, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end

	for _, look in ipairs({ "compact", "classic" }) do
		it("shows them without a click, " .. look, function()
			ns.db.groupLook = look
			local a = New("A")
			Build()
			G.sel = a
			G.Search(a)
			assert.equal(0, #items)
			Answer()
			assert.equal(1, #items)
		end)

		it("shows those of the ticked groups when another group was on screen, " .. look, function()
			ns.db.groupLook = look
			local other, a, b = New("Other"), New("A", "X"), New("B", "X")
			other.type = "cloak"
			Build()
			G.sel = other
			a.ticked, b.ticked = true, true
			G.Search(G.Ticked())
			assert.equal(a, G.sel)
			Answer()
			assert.equal(1, #items)
		end)
	end

	it("shows the first 30 finds, a line opens the rest, the one picked always shows", function()
		local a, all = New("A"), {}
		Build()
		for i = 1, 40 do all[i] = { id = 100000 + i, name = "Item " .. i, unit = 100, de = true, profit = 1000 - i, price = 1100 - i, key = { itemID = 100000 + i }, group = a } end
		G.sel = a
		G.ViewNow = function() return all, 0, {} end
		G.Now = function(c) return c.unit end
		G.Own = G.Own or {}
		G.Own.DeUnits = function() return 1 end -- GroupScan.lua is not loaded here
		G.Refresh()
		local rows
		G.page.de.SetRows = function(_, r) rows = r end
		G.Refresh()
		assert.equal(31, #rows)
		assert.truthy(rows[31].cells[1]:find("Show all 40", 1, true))
		G.pick = all[35]
		assert.equal(35, G.Limit(all))
		G.pick = nil
		rows[31].onClick()
		assert.equal(41, #rows)
		rows[41].onClick()
		assert.equal(31, #rows)
		-- a few more are not worth a line
		all[36], all[37], all[38], all[39], all[40] = nil, nil, nil, nil, nil
		G.Refresh()
		assert.equal(35, #rows)
	end)

	it("keeps a selected folder that holds a searched group, and leaves one that does not", function()
		local a, b = New("A", "X"), New("B", "Y")
		Build()
		G.SelectFolder("X")
		G.Search(a)
		assert.equal("X", G.folderSel)
		Answer()
		assert.equal(1, #items)
		G.cache = {}
		G.Search(b)
		assert.is_nil(G.folderSel)
		assert.equal(b, G.sel)
	end)

	it("shows the first group's finds while the next one is still priced", function()
		local a, b = New("A"), New("B")
		Build()
		local seen = {}
		local refresh = G.Refresh
		ns.RefreshWindow = function()
			env.now = env.now + 1
			refresh()
seen[#seen + 1] = { run = G.run ~= nil, rows = #(items or {}) }
		end
		G.sel = a
		G.Search({ a, b })
		env.now = env.now + 1
		Answer()
		local early = false
		for _, x in ipairs(seen) do if x.run and x.rows == 1 then early = true end end
		assert.is_true(early)
		assert.equal(1, #items)
	end)

	it("a continuous round shows its finds, and later rounds leave your view alone", function()
		local a, other = New("A"), New("Other")
		other.type = "cloak"
		Build()
		G.sel, a.ticked = other, true
		env.C_Timer = { After = function() end }
		G.SetContinuous(true)
		G.LoopStep()
		assert.equal(a, G.sel)
		Answer()
		assert.equal(1, #items)
		G.sel, G.cache = other, {}
		G.Search({ a }, true)
		assert.equal(other, G.sel)
	end)
end)
