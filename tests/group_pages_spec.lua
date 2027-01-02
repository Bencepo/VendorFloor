local wow = require("tests.helpers.wow")

-- Jan 2: the last page of a query handled all its rows (7,100) in one frame, 25 to 32 ms and 6 MB.
describe("groups: browse pages are read as they arrive", function()
	local ns, env, G, AH, list, full, sent, lists, group
	local UPDATED, ADDED = "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED"

	local function Row(n, price)
		return { itemKey = { itemID = 901, itemLevel = 8, itemSuffix = n, battlePetSpeciesID = 0 }, totalQuantity = 1, minPrice = price or 1000 + n }
	end

	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sell.lua",
			"SellRows.lua", "Search.lua", "BuyKit.lua", "GroupList.lua", "Groups.lua", "Sales.lua" }, function(e)
			e.VendorFloorDB = {}
			rawset(e, "Enum", { AuctionHouseFilter = {}, BagIndex = { ReagentBag = 5 }, ItemCommodityStatus = { Unknown = 0, Item = 1, Commodity = 2 } })
		end)
		ns.test.Init()
		G = ns.Groups
		env.items[901] = { name = "Gladius", sell = 200, classID = 2, subclassID = 7, equipLoc = "INVTYPE_WEAPON", minLevel = 8, ilvl = 8 }
		ns.ahOpen, list, full, sent, lists = true, {}, false, {}, 0
		AH = env.C_AuctionHouse
		AH.SendBrowseQuery = function() sent[#sent + 1] = "query" end
		AH.RequestMoreBrowseResults = function() sent[#sent + 1] = "more" end
		AH.HasFullBrowseResults = function() return full end
		AH.GetBrowseResults = function() lists = lists + 1 return list end
		AH.GetItemKeyInfo = function(k) return { itemName = "Gladius of the Monkey " .. k.itemSuffix, quality = 2 } end
		group = G.Save(nil, { name = "A", text = "of the Monkey", type = "1h", min = 0, max = 0 })
	end)

	-- The suffix numbers of a run's rows that count.
	local function Rows(run)
		local out = {}
		for i = 1, run.rows.n do if not run.rows.skip[i] then out[#out + 1] = run.rows.suffix[i] end end
		table.sort(out)
		return out
	end

	local function Event(event, rows) G.OnEvent(nil, event, rows) end

	-- A run up to its second page: rows 1 and 2, then 3.
	local function Two()
		G.Search(group)
		local run = G.run
		list = { Row(1), Row(2) }
		Event(UPDATED)
		Event(ADDED, { Row(3) })
		return run
	end

	it("takes each page's own rows and builds the whole list only once", function()
		local run = Two()
		assert.same({ 1, 2, 3 }, Rows(run))
		full = true
		Event(ADDED, { Row(4), Row(5) })
		assert.same({ 1, 2, 3, 4, 5 }, Rows(run))
		assert.equal(1, lists)
		assert.same({ "query", "more", "more" }, sent)
		assert.is_nil(G.run)
	end)

	it("asks for the next page before it works on this one", function()
		G.Search(group)
		local run, before = G.run, {}
		AH.RequestMoreBrowseResults = function() before[#before + 1] = run.rows.n end
		list = { Row(1), Row(2) }
		Event(UPDATED)
		Event(ADDED, { Row(3) })
		assert.same({ 0, 2 }, before)
		assert.equal(3, run.rows.n)
	end)

	it("keeps only a whole answer, and a later search reads it without a query", function()
		Two()
		assert.equal(0, #G.cache)
		full = true
		Event(ADDED, { Row(4) })
		assert.equal(1, #G.cache)
		assert.equal(4, G.cache[1].last)
		G.cache[1].rows.skip[2] = "gone" -- bought
		local copied
		local copy = G.rows.Copy
		G.rows.Copy = function(run, c) copy(run, c) copied = Rows(run) end
		sent = {}
		G.Search(group)
		assert.same({}, sent)
		assert.same({ 1, 3, 4 }, copied)
		assert.equal(1, #G.cache)
	end)

	it("ignores a late page of another query", function()
		G.Search(group)
		local run = G.run
		Event(ADDED, { Row(77) })
		assert.equal(0, run.rows.n)
		assert.equal(0, run.pages)
		assert.is_true(run.sent)
		list = { Row(1) }
		Event(UPDATED)
		assert.same({ 1 }, Rows(run))
	end)

	it("begins the query's rows anew with a new list, and leaves those of the queries before", function()
		local armour = G.Save(nil, { name = "B", text = "of the Monkey", type = "a:2", min = 0, max = 0 })
		G.Search({ group, armour })
		local run = G.run
		full, list = true, { Row(1), Row(2) }
		Event(UPDATED)
		full, list = false, { Row(2), Row(10), Row(11) }
		Event(UPDATED)
		assert.same({ 1, 2, 10, 11 }, Rows(run)) -- the same row twice counts once
		list = { Row(11), Row(12) }
		Event(UPDATED)
		assert.same({ 1, 2, 11, 12 }, Rows(run))
		full = true
		Event(ADDED, { Row(10) })
		assert.same({ 1, 2, 10, 11, 12 }, Rows(run))
		assert.equal(3, G.cache[2].first)
		assert.equal(5, G.cache[2].last)
	end)

	it("keeps the rows of a page that comes while the next request waits", function()
		local run = Two()
		run.sent = false
		Event(ADDED, { Row(4) })
		assert.same({ 1, 2, 3, 4 }, Rows(run))
		assert.equal(2, run.pages)
		-- a search of the player's came in between: its rows are not ours
		ns.browseGen = (ns.browseGen or 0) + 1
		Event(ADDED, { Row(5) })
		assert.same({ 1, 2, 3, 4 }, Rows(run))
	end)

	it("asks anew when a search of the player's came in between", function()
		G.Search(group)
		local run = G.run
		ns.browseGen = (ns.browseGen or 0) + 1
		list = { Row(1) }
		Event(UPDATED)
		assert.same({ "query", "query" }, sent)
		assert.is_false(run.open)
		Event(ADDED, { Row(50) })
		assert.equal(1, run.pages)
		full, list = true, { Row(1), Row(2) }
		Event(UPDATED)
		assert.same({ 1, 2 }, Rows(run))
	end)

	it("reads the whole list at the end when a page came without its rows", function()
		local run = Two()
		Event(ADDED)
		full, list = true, { Row(1), Row(2), Row(3), Row(4), Row(5) }
		Event(ADDED, { Row(5) })
		assert.equal(2, lists)
		assert.same({ 1, 2, 3, 4, 5 }, Rows(run))
	end)

	it("tells rows apart that do not fit into a number", function()
		G.Search(group)
		local run = G.run
		local odd, pet = Row(-5), Row(1)
		pet.itemKey.battlePetSpeciesID = 3
		list = { Row(1), pet, odd, Row(-5), Row(5) }
		Event(UPDATED)
		assert.same({ -5, 1, 1, 5 }, Rows(run))
		assert.same({ itemID = 901, itemLevel = 8, itemSuffix = 1, battlePetSpeciesID = 3 }, G.rows.Key(run.rows, 2))
	end)

	it("redraws the window once for the pages of a run, then only the status line", function()
		local drawn = 0
		ns.RefreshWindow = function() drawn = drawn + 1 end
		G.Search(group)
		list = { Row(1) }
		for i = 1, 5 do
			env.now = env.now + 1
			Event(i == 1 and UPDATED or ADDED, { Row(i) })
		end
		assert.equal(1, drawn)
		assert.truthy(ns.sideStatus.shop:find("6/", 1, true))
	end)

	it("writes a stored low over instead of making a new one", function()
		ns.StoreLow("901:8:1:0", 500)
		local low = ns.db.lows["901:8:1:0"]
		env.now = env.now + 60
		ns.StoreLow("901:8:1:0", 400)
		assert.equal(low, ns.db.lows["901:8:1:0"])
		assert.equal(400, low[1])
	end)
end)
