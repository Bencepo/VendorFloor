local wow = require("tests.helpers.wow")

-- Fixes from the review in issue #49.
describe("review fixes (#49)", function()
	local ns, env, T, db

	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Lists.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
		end)
		T = ns.test
		T.Init()
		db = ns.db
		env.items[6000] = { name = "Test Cloth", quality = 1, stack = 200, sell = 1000, classID = 7 }
	end)

	describe("ParseMoney", function()
		it("reads decimals", function()
			assert.equal(15000, T.ParseMoney("1.5g"))
			assert.equal(250, T.ParseMoney("2s 50c"))
		end)
		it("refuses negative amounts and text left over", function()
			assert.is_nil(T.ParseMoney("-5g"))
			assert.is_nil(T.ParseMoney("50k"))
			assert.is_nil(T.ParseMoney("1g 20"))
		end)
	end)

	describe("minimum profit per bag slot", function()
		local d
		before_each(function()
			db.minSlot, db.maxUnits, db.minProfit = 5000, 5, 100
			d = { k = "6000:0:0:0", id = 6000, vendor = 1000, price = 500, mode = "vendor", commodity = true }
		end)
		it("does not hold units per purchase to it, in the offer and the quote alike", function()
			assert.is_true(ns.SlotOK(d, 5, 2500, true))
			assert.is_false(ns.SlotOK(d, 5, 2500, false))
			local buy = T.Buy()
			buy.state, buy.deal, buy.qty = "quoting", d, 5
			T.handlers.COMMODITY_PRICE_UPDATED(nil, 2500)
			assert.equal("quote_ok", buy.state)
		end)
		it("still cancels a quote below it without the cap", function()
			db.maxUnits = 0
			local buy = T.Buy()
			buy.state, buy.deal, buy.qty = "quoting", d, 5
			T.handlers.COMMODITY_PRICE_UPDATED(nil, 2500)
			assert.is_nil(buy.state)
		end)
	end)

	describe("partial purchase of stackable goods", function()
		local function Bought(left)
			local d = { k = "6000:0:0:0", id = 6000, vendor = 1000, price = 500, count = 15, profit = 7500,
				mode = "vendor", commodity = true, name = "Test Cloth", key = { itemID = 6000 } }
			T.AddDeal(d)
			local buy = T.Buy()
			buy.state, buy.deal, buy.qty, buy.total, buy.left = "confirming", d, 5, 2500, left
			T.handlers.COMMODITY_PURCHASE_SUCCEEDED()
			return d
		end
		it("keeps the find with the units left", function()
			local d = Bought({ count = 10, profit = 5000 })
			assert.equal(d, T.Deals()[1])
			assert.equal(10, d.count)
			assert.equal(5000, d.profit)
		end)
		it("removes the find when nothing is left", function()
			Bought(nil)
			assert.is_nil(T.Deals()[1])
		end)
	end)

	it("a cheaper price for a known variant makes it the first one", function()
		local d = {}
		local a, b = { itemID = 1, itemLevel = 10 }, { itemID = 1, itemLevel = 20 }
		ns.AddVariant(d, a, 100)
		ns.AddVariant(d, b, 80)
		assert.equal(b, d.key)
		ns.AddVariant(d, a, 50)
		assert.equal(a, d.key)
		assert.equal(1, d.vi)
	end)

	it("sends a dropped query again at most three times", function()
		T.Scan().active = true
		ns.lastSend, ns.dropResends = function() end, 0
		local sent = {}
		for i = 1, 4 do
			ns.pendingSend = nil
			T.handlers.AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED()
			sent[i] = ns.pendingSend ~= nil
		end
		assert.same({ true, true, true, false }, sent)
	end)

	it("prunes watch list entries without a find for 60 days", function()
		local now = os.time()
		db.watch = { [1] = { hits = 1, last = now - 61 * 86400 }, [2] = { hits = 1, last = now }, [3] = { hits = 2 } }
		ns.PruneDB()
		assert.is_nil(db.watch[1])
		assert.truthy(db.watch[2])
		assert.truthy(db.watch[3])
	end)

	it("saves the finds once after a burst of changes, and when the auction house closes", function()
		T.handlers.AUCTION_HOUSE_SHOW()
		db.lastFinds = nil
		for i = 1, 3 do
			T.AddDeal({ k = "600" .. i .. ":0:0:0", id = 6000 + i, vendor = 1000, price = 500, count = 1, profit = 500,
				mode = "vendor", key = { itemID = 6000 + i } })
		end
		ns.SaveFinds()
		assert.is_nil(db.lastFinds) -- only marked
		env.now = env.now + 3
		T.Tick()
		assert.equal(3, #db.lastFinds.list)
		ns.RemoveDeal(T.Deals()[1])
		T.handlers.AUCTION_HOUSE_CLOSED()
		assert.equal(2, #db.lastFinds.list)
	end)
end)
