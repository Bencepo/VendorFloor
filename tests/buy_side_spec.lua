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

	it("a fresh install opens on Buy, an update on Profit, a saved buy means Profit", function()
		Load(nil, nil)
		assert.equal("shop", ns.Side())
		Load(nil, { tab = "de" })
		assert.equal("buy", ns.Side())
		assert.equal("de", db.tab)
		Load("buy", { tab = "flips" })
		assert.equal("buy", ns.Side())
		Load("shop", { tab = "vendor" })
		assert.equal("shop", ns.Side())
		assert.equal("vendor", ns.BuyTab())
	end)

	it("Next side goes Buy, Profit, Sell, Buy; one key per side", function()
		Load(nil, { tab = "de" })
		ns.SetSide("shop")
		ns.ToggleSide()
		assert.equal("buy", ns.Side())
		assert.equal("de", db.tab)
		ns.ToggleSide()
		assert.equal("sell", ns.Side())
		ns.ToggleSide()
		assert.equal("shop", ns.Side())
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
		env.now = 5
		ns.shop.Tick(5)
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
end)
