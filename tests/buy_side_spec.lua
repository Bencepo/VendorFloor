local wow = require("tests.helpers.wow")

-- Three sides Buy | Profit | Sell, the Buy side's search queue and the statistics (#119).
describe("Buy | Profit | Sell (#119)", function()
	local ns, env, db, charDB

	local function Load(side, savedDB)
		charDB = { side = side }
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sales.lua", "Sell.lua", "Auctions.lua" },
			function(e)
				e.VendorFloorDB = savedDB or false -- false: nothing saved yet (the mock answers nil with a stub)
				e.VendorFloorCharDB = charDB
				e.Enum = e.Enum or {}
				rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			end)
		ns.test.Init()
		db = ns.db
	end

	it("without a saved side it opens on Snipe, a saved buy means Snipe", function()
		Load(nil, nil)
		assert.equal("buy", ns.Side())
		assert.equal("vendor", ns.db.tab)
		Load(nil, { tab = "de" })
		assert.equal("buy", ns.Side())
		assert.equal("vendor", db.tab)
		Load("buy", { tab = "flips" })
		assert.equal("buy", ns.Side())
		Load("shop", { tab = "vendor" })
		assert.equal("shop", ns.Side())
		assert.equal("vendor", ns.BuyTab())
	end)

	it("Next side goes Snipe, Buy, Sell, Snipe; one key per side", function()
		Load(nil, { tab = "de" })
		assert.equal("buy", ns.Side())
		ns.ToggleSide()
		assert.equal("shop", ns.Side())
		ns.ToggleSide()
		assert.equal("sell", ns.Side())
		ns.ToggleSide()
		assert.equal("buy", ns.Side())
		assert.equal("vendor", db.tab)
		env.VendorFloor_SideProfit()
		assert.equal("buy", ns.Side())
		env.VendorFloor_SideSell()
		assert.equal("sell", ns.Side())
		env.VendorFloor_SideBuy()
		assert.equal("shop", charDB.side)
	end)

	it("a Buy search pauses a running Profit scan and starts it again afterwards", function()
		Load(nil, { tab = "vendor" })
		ns.ahOpen = true
		ns.SetSide("shop")
		ns.scan.active = true
		local sent, started = 0, 0
		env.C_AuctionHouse.SendBrowseQuery = function() sent = sent + 1 end
		ns.StartScan = function() started = started + 1 end
		env.now = 10
		ns.shop.Search("Runecloth")
		assert.is_false(ns.scan.active)
		assert.is_true(ns.shop.resume)
		assert.equal(0, sent)
		env.now = 11
		ns.Tick()
		assert.equal(1, sent)
		assert.equal("browse", ns.shop.inflight)
		assert.same({ "Runecloth" }, db.recentSearches)
		env.C_AuctionHouse.GetBrowseResults = function() return {} end
		env.C_AuctionHouse.HasFullBrowseResults = function() return true end
		ns.shop.events.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
		assert.is_nil(ns.shop.inflight)
		env.now = 12
		ns.Tick()
		assert.equal(0, started)
		env.now = 14
		ns.Tick()
		assert.equal(1, started)
	end)

	it("a shopping list is searched term by term, results grouped, price limit applied", function()
		Load(nil, { tab = "vendor" })
		ns.ahOpen = true
		local queries = {}
		env.C_AuctionHouse.SendBrowseQuery = function(q) queries[#queries + 1] = q end
		env.C_AuctionHouse.HasFullBrowseResults = function() return true end
		local recent = {}
		ns.AddRecentSearch = function(t) recent[#recent + 1] = t end
		ns.BuySearchList({ { term = "Linen", filters = { maxPrice = 100 } }, { term = "Wool", filters = { exact = true, quality = 2 } } }, "Cloth")
		assert.equal(1, #queries)
		assert.equal("Linen", queries[1].searchString)
		env.C_AuctionHouse.GetBrowseResults = function()
			return { { itemKey = { itemID = 2589 }, totalQuantity = 5, minPrice = 80 }, { itemKey = { itemID = 2590 }, totalQuantity = 1, minPrice = 500 } }
		end
		ns.shop.events.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
		env.now = 1
		ns.shop.Tick(1)
		assert.equal(2, #queries)
		assert.equal("Wool", queries[2].searchString)
		assert.is_true(ns.shop.exact)
		assert.equal(3, ns.shop.rarity)
		env.C_AuctionHouse.GetBrowseResults = function() return {} end
		ns.shop.events.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
		local r = ns.shop.results
		assert.equal("Linen", r[1].header)
		assert.equal(2589, r[2].id)
		assert.equal("Wool", r[3].header)
		assert.equal(3, #r)
		assert.same({ "Linen", "Wool" }, recent)
	end)

	it("a result of a list opens with the amount still needed (a recipe's reagents)", function()
		local S = ns.shop
		local terms = { { term = "Bolt", filters = { id = 1, product = true } }, { term = "Strange Dust", filters = { id = 10940, qty = 3 } },
			{ term = "Wool Cloth", filters = { qty = 20 } } }
		S.batch = { name = "Boots", terms = terms, i = 4, out = {} }
		local function Click(id, name)
			S.RowClick({ result = { id = id, name = name, key = { itemID = id } } }, "LeftButton")
			return S.qty, S.requested
		end
		assert.same({ 3, 3 }, { Click(10940, "Strange Dust") })
		assert.same({ 20, 20 }, { Click(2592, "Wool Cloth") })
		assert.same({ 1 }, { Click(1, "Bolt") })
		S.Record({ id = 10940 }, 10940, "Strange Dust", 2, 200)
		assert.equal(1, (Click(10940, "Strange Dust")))
		S.Record({ id = 10940 }, 10940, "Strange Dust", 1, 100)
		assert.same({ 1 }, { Click(10940, "Strange Dust") })
	end)

	it("a Buy search waits for a Profit purchase", function()
		Load(nil, { tab = "vendor" })
		ns.ahOpen = true
		local sent = 0
		env.C_AuctionHouse.SendBrowseQuery = function() sent = sent + 1 end
		ns.buy.state = "item_ready"
		ns.shop.Search("Linen")
		assert.equal(0, sent)
		ns.buy.state = nil
		ns.shop.Tick(1)
		assert.equal(1, sent)
	end)

	it("the button shows the total of stackable goods, cheapest first, without own units", function()
		Load(nil, { tab = "vendor" })
		local S = ns.shop
		S.sel = { id = 1, name = "Runecloth", commodity = true, usual = 1000 }
		S.listings = { { unit = 900, qty = 3, own = 0 }, { unit = 950, qty = 4, own = 4 }, { unit = 1000, qty = 10, own = 0 } }
		S.qty = 5
		local total, units, enough = S.CommodityCost(5)
		assert.equal(3 * 900 + 2 * 1000, total)
		assert.equal(13, units)
		assert.is_true(enough)
		assert.is_nil(S.Over(1400))
		assert.equal(50, S.Over(1500))
		db.confirmOver = 0
		assert.is_nil(S.Over(5000))
	end)

	-- Ben, Dec 28: ADDON_ACTION_BLOCKED StartCommoditiesPurchase from the question's button
	it("far over the usual price: the yes buys nothing itself, the next click does, up to that price", function()
		Load(nil, { tab = "vendor" })
		ns.ahOpen = true
		env.GetMoney = function() return 1000000 end
		local S, asked, started = ns.shop, {}, 0
		env.LibStub = function() return { Confirm = function(_, _, o) asked[#asked + 1] = o end } end
		env.C_AuctionHouse.StartCommoditiesPurchase = function() started = started + 1 end
		S.sel = { id = 1, name = "Runecloth", commodity = true, usual = 1000 }
		S.listings, S.qty = { { unit = 5000, qty = 3, own = 0 }, { unit = 9000, qty = 9, own = 0 } }, 1
		S.loading, S.inflight, S.buying = false, nil, nil
		S.Action()
		assert.equal(1, #asked)
		asked[1].onAccept()
		assert.equal(0, started)
		S.Action()
		assert.equal(1, #asked)
		assert.equal(1, started)
		-- dearer than allowed: asked again
		S.buying, S.qty = nil, 12
		S.Action()
		assert.equal(2, #asked)
		assert.equal(1, started)
	end)

	it("statistics: net, comparison, flips and vendor finds per period", function()
		Load(nil, { tab = "vendor" })
		local now = os.time({ year = 2026, month = 12, day = 24, hour = 12 })
		local function key(daysAgo) return os.date("%Y-%m-%d", now - daysAgo * 86400) end
		db.days = {
			[key(0)] = { sold = 5000, soldCost = 3000, buys = 2, spent = 3000, sales = 1, fSold = 20000, fCost = 10000, fBuys = 3, fSpent = 30000, fSales = 2,
				it = { [7] = { net = 10000, n = 2, f = 1 }, [8] = { net = 2000, n = 1 } } },
			[key(8)] = { fSold = 10000, fCost = 9000, fSales = 1 },
		}
		local r = ns.Stats.Data("week", now)
		assert.equal(12000, r.net)
		assert.equal(1000, r.prev)
		assert.equal(25000, r.sold)
		assert.equal(3, r.sales)
		assert.equal(3, r.fBuys)
		assert.equal(2, r.vBuys)
		assert.equal(100, r.margin)
		assert.equal(7, #r.bars)
		assert.is_true(r.bars[7].now)
		assert.equal(12000, r.bars[7].net)
		assert.equal(7, r.best[1].id)
		assert.is_true(r.best[1].f)
		local m = ns.Stats.Data("month", now)
		assert.equal(5, #m.bars)
		assert.equal(13000, m.net)
	end)

	it("records flip sales and vendor sales per day for the statistics", function()
		Load(nil, { tab = "vendor" })
		ns.RecordBuy(7, 2, 1000, 3000, "flips")
		ns.RecordFlipSale(7, 2, 1000)
		local d = db.days[os.date("%Y-%m-%d")]
		assert.equal(1, d.fBuys)
		assert.equal(1, d.fSales)
		assert.equal(1900, d.fSold)
		assert.equal(1000, d.fCost)
		assert.equal(900, d.it[7].net)
	end)
	it("sorts results by required level and weapon DPS; the DPS column only with a weapon", function()
		Load(nil, { tab = "vendor" })
		ns.ahOpen = true
		env.C_AuctionHouse.SendBrowseQuery = function() end
		env.C_AuctionHouse.HasFullBrowseResults = function() return true end
		env.C_AuctionHouse.GetItemKeyInfo = function() return nil end
		local info = { [1] = { 30, 2 }, [2] = { 10, 2 }, [3] = { 20, 4 } } -- minLevel, classID
		ns.GetItemInfo = function(id)
			local i = info[id]
			if not i then return nil end
			return "Item " .. id, "item:" .. id, 2, 1, i[1], nil, nil, nil, nil, 134400, 1, i[2]
		end
		rawset(env.C_Item, "GetItemStats", function(link)
			local id = tonumber(link:match("item:(%d+)"))
			return ({ [1] = { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 12.5 }, [2] = { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 30 } })[id] or {}
		end)
		ns.shop.Search("Sword")
		env.C_AuctionHouse.GetBrowseResults = function()
			return { { itemKey = { itemID = 1 }, totalQuantity = 1, minPrice = 100 }, { itemKey = { itemID = 2 }, totalQuantity = 1, minPrice = 200 },
				{ itemKey = { itemID = 3 }, totalQuantity = 1, minPrice = 300 } }
		end
		ns.shop.events.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
		local function ids() local out = {} for i, r in ipairs(ns.shop.results) do out[i] = r.id end return out end
		ns.shop.SortBy("level")
		assert.same({ 2, 3, 1 }, ids())
		ns.shop.SortBy("level")
		assert.same({ 1, 3, 2 }, ids())
		ns.shop.SortBy("dps")
		assert.same({ 3, 1, 2 }, ids()) -- the armor piece has no DPS: first ascending
		assert.equal(12.5, ns.shop.results[2].dps)
		assert.is_nil(ns.shop.results[1].dps)
		assert.truthy(ns.shop.Columns(600, true).dps)
		assert.is_nil(ns.shop.Columns(600, false).dps)
		assert.is_nil(ns.shop.Columns(600, true, true).level) -- an item's listings: no level column
	end)

	it("reads DPS from the tooltip line when the stats have none, and caches it", function()
		Load(nil, { tab = "vendor" })
		rawset(env, "DPS_TEMPLATE", "(%s damage per second)")
		rawset(env.C_Item, "GetItemStats", function() return {} end)
		local calls = 0
		rawset(env, "C_TooltipInfo", { GetItemByID = function()
			calls = calls + 1
			return { lines = { { leftText = "Sword" }, { leftText = "(14,3 damage per second)" } } }
		end })
		assert.equal(14.3, ns.shop.ReadDps(77, "item:77"))
		assert.equal(14.3, ns.shop.ReadDps(77, "item:77"))
		assert.equal(1, calls)
	end)

	it("the rarity steps are drawn in their quality colour", function()
		Load(nil, { tab = "vendor" })
		rawset(env.C_Item, "GetItemQualityColor", function(q) if q == 2 then return 0.12, 1, 0 end return 1, 1, 1 end)
		assert.equal("|cff1fff00Uncommon or better|r", ns.shop.RarityText(3))
	end)

	it("another tab's query goes through the Buy queue: the Profit scan pauses and resumes", function()
		Load(nil, { tab = "vendor" })
		ns.ahOpen = true
		ns.scan.active = true
		local sent, started = 0, 0
		ns.StartScan = function() started = started + 1 end
		env.now = 10
		assert.is_true(ns.BuyAsk(function() sent = sent + 1 end))
		assert.is_false(ns.scan.active)
		env.now = 11
		ns.Tick()
		assert.equal(1, sent)
		assert.equal("ext", ns.shop.inflight)
		ns.BuyAnswered()
		assert.is_nil(ns.shop.inflight)
		env.now = 14
		ns.Tick()
		assert.equal(1, started)
	end)

	-- Ben, Jan 1: blue weapons had no DPS in the search: read while the game had forgotten their data, kept as "none"
	it("a weapon whose data the game has forgotten is asked for and read when it comes", function()
		local S, loaded, asked = ns.shop, false, {}
		env.items[2256] = { name = "Skeletal Club", sell = 100, classID = 2, subclassID = 4, equipLoc = "INVTYPE_WEAPONMAINHAND", minLevel = 19, ilvl = 24, quality = 3 }
		rawset(env, "DPS_TEMPLATE", "(%s damage per second)")
		rawset(env.C_Item, "GetItemStats", function() return loaded and { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 14.5 } or nil end)
		rawset(env.C_Item, "IsItemDataCachedByID", function() return loaded end)
		rawset(env.C_Item, "RequestLoadItemDataByID", function(id) asked[#asked + 1] = id end)
		rawset(env, "C_TooltipInfo", { GetItemByID = function() return { lines = { { leftText = "Retrieving item information" } } } end })
		env.C_AuctionHouse.HasFullBrowseResults = function() return true end
		env.C_AuctionHouse.GetBrowseResults = function()
			return { { itemKey = { itemID = 2256, itemLevel = 24, itemSuffix = 0, battlePetSpeciesID = 0 }, totalQuantity = 15, minPrice = 10595 } }
		end
		S.ReadBrowse()
		local r = S.results[1]
		assert.equal(19, r.level)
		assert.is_nil(r.dps)
		assert.same({ 2256 }, asked)
		loaded = true
		S.events.ITEM_DATA_LOAD_RESULT(2256, true)
		if S.flushAt then S.FlushArrived() end
		assert.equal(14.5, r.dps)
		assert.is_nil(r.dpsWait)
	end)

	-- Ben, Jan 1: "the search waits forever": a page of the results came while a click waited, the request for
	-- the page after it took the click's place, and the click was never sent
	describe("what the player asks for is never replaced by the next page", function()
		local S, sent, full
		local function Row(id) return { itemKey = { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, totalQuantity = 1, minPrice = 100 } end
		before_each(function()
			Load(nil, { tab = "vendor" })
			ns.ahOpen = true
			S, sent, full = ns.shop, {}, false
			env.now = 100
			local AH = env.C_AuctionHouse
			AH.SendBrowseQuery = function(q) sent[#sent + 1] = "browse " .. q.searchString end
			AH.RequestMoreBrowseResults = function() sent[#sent + 1] = "more" end
			AH.SendSearchQuery = function(key) sent[#sent + 1] = "item " .. key.itemID end
			AH.HasFullBrowseResults = function() return full end
			AH.GetBrowseResults = function() return { Row(7000), Row(7001) } end
			AH.GetItemKeyInfo = function(key) return { itemName = "Cloth " .. key.itemID, quality = 1 } end
			AH.GetNumItemSearchResults = function() return 0 end
			AH.GetNumCommoditySearchResults = function() return 0 end
			S.Search("cloth")
			S.events.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
			assert.same({ "browse cloth", "more" }, sent)
		end)

		it("an item clicked", function()
			S.Open(S.results[1])
			S.events.AUCTION_HOUSE_BROWSE_RESULTS_ADDED()
			ns.Tick()
			assert.equal("item 7000", sent[3])
			S.events.ITEM_SEARCH_RESULTS_UPDATED({ itemID = 7000 })
			assert.is_false(S.loading)
			-- back on the list the rest is read
			S.Back()
			assert.equal("more", sent[4])
		end)

		it("a new search: the old page is not shown as its answer", function()
			S.Search("bar")
			S.events.AUCTION_HOUSE_BROWSE_RESULTS_ADDED()
			assert.same({}, S.results)
			ns.Tick()
			assert.equal("browse bar", sent[3])
			full = true
			S.events.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
			assert.equal(2, #S.results)
		end)

		it("another tab's next query does not take its place either", function()
			S.inflight, S.pending = nil, nil
			local group = function() sent[#sent + 1] = "group" end
			ns.BuyAsk(group)
			S.Search("bar")
			ns.BuyAnswered()
			local more = function() sent[#sent + 1] = "group more" end
			ns.BuyAsk(more)
			assert.equal("browse bar", sent[#sent])
			-- it waits behind the search and goes out after it
			assert.is_true(ns.BuyWaiting(more))
			full = true
			S.events.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
			ns.Tick()
			assert.equal("group more", sent[#sent])
		end)

		it("no answer: asked again, and a dropped one at once", function()
			S.inflight, S.pending = nil, nil
			S.Search("bar")
			local n = #sent
			ns.test.handlers.AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED()
			ns.Tick()
			assert.equal(n + 1, #sent)
			env.now = env.now + 5
			ns.Tick()
			ns.Tick()
			assert.equal(n + 2, #sent)
			assert.equal("browse bar", sent[#sent])
			for _ = 1, 20 do env.now = env.now + 1 ns.Tick() end
			assert.is_nil(S.inflight)
			assert.is_false(S.searching)
			assert.is_true(#sent <= n + 4)
		end)

		it("the wait for an answer starts when the query goes out", function()
			S.inflight, S.pending = nil, nil
			local ready = false
			env.C_AuctionHouse.IsThrottledMessageSystemReady = function() return ready end
			local n = #sent
			S.Search("bar")
			assert.equal(n, #sent)
			env.now = env.now + 6
			ready = true
			ns.Tick()
			assert.equal(n + 1, #sent)
			assert.equal(env.now, S.sentAt)
		end)
	end)
end)
