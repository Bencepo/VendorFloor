local wow = require("tests.helpers.wow")

-- Prices from Auctionator (#62): a fallback where VendorFloor has no price of its own.
describe("Auctionator prices", function()
	local ns, env, db, atr

	before_each(function()
		atr = { prices = {}, ages = {} }
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua", "MarketHistory.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Auctionator = { API = { v1 = {
				GetAuctionPriceByItemID = function(caller, id)
					assert(caller == "VendorFloor")
					return atr.prices[id]
				end,
				GetAuctionAgeByItemID = function(_, id) return atr.ages[id] end,
			} } }
		end)
		ns.test.Init()
		db = ns.db
	end)

	local function key(id) return ns.PlainKey(id) end

	it("is used where VendorFloor has no price", function()
		atr.prices[100], atr.ages[100] = 5000, 1
		assert.equal(5000, ns.PriceLow(key(100)))
		local st = ns.FlipStats(key(100))
		assert.is_true(st.ready)
		assert.equal(5000, st.marketValue)
		assert.equal("Auctionator", st.confidence)
	end)

	it("never replaces VendorFloor's own low price", function()
		atr.prices[100], atr.ages[100] = 5000, 0
		ns.StoreLow(key(100), 3000)
		assert.equal(3000, ns.PriceLow(key(100)))
	end)

	it("skips prices older than 3 days, unknown ages and gear", function()
		atr.prices[100], atr.ages[100] = 5000, 4
		assert.is_nil(ns.PriceLow(key(100)))
		atr.prices[101] = 5000
		assert.is_nil(ns.PriceLow(key(101)))
		env.items[102] = { classID = 2 }
		atr.prices[102], atr.ages[102] = 5000, 0
		assert.is_nil(ns.PriceLow(key(102)))
	end)

	it("can be switched off", function()
		atr.prices[100], atr.ages[100] = 5000, 0
		db.useAuctionator = false
		assert.is_nil(ns.PriceLow(key(100)))
		assert.is_nil(ns.AuctionatorValue(key(100)))
	end)

	it("finds a flip against Auctionator's price", function()
		atr.prices[100], atr.ages[100] = 100000, 0
		local r = ns.Flip(key(100), 20000)
		assert.is_true(r.ready)
		assert.is_true(r.qualifying)
		assert.equal("Auctionator", r.confidence)
		assert.is_false(ns.Flip(key(100), 95000).qualifying)
	end)

	it("does nothing without Auctionator", function()
		env.Auctionator = nil
		assert.is_nil(ns.AuctionatorAPI())
		assert.is_nil(ns.PriceLow(key(100)))
	end)
end)
