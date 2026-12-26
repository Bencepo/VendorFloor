local wow = require("tests.helpers.wow")

-- Round 14 (Ben, Dec 25): VendorFloor proposed Malachite and Scorpid Stinger at 1 silver, where
-- nobody buys them. Every price was rounded to whole silver with 1 silver as the minimum, and the
-- market of these items sits at 15-20 copper, Malachite right at its vendor price.
describe("Round 14: the sell price logic", function()
	local ns, env, db, AH, bags, posts, S, today

	local function Bag(slot, id, count)
		bags[slot] = { itemID = id, stackCount = count, hyperlink = "item:" .. id, iconFileID = 1 }
	end

	local function Row(id)
		for _, r in ipairs(ns.SellScan()) do if r.id == id then return r end end
	end

	-- the search answer of a commodity: { unit price, quantity } per row, cheapest first
	local function Answer(id, list)
		ns.SellSearch(Row(id))
		rawset(AH, "GetNumCommoditySearchResults", function() return #list end)
		rawset(AH, "GetCommoditySearchResultInfo", function(_, i)
			return { unitPrice = list[i][1], quantity = list[i][2], numOwnerItems = 0 }
		end)
		ns.sellTest.OnEvent(nil, "COMMODITY_SEARCH_RESULTS_UPDATED", id)
		return ns.SellPlan(Row(id))
	end

	-- daily lows for the last days, newest last
	local function Lows(id, values)
		db.lowDays = db.lowDays or {}
		local t = {}
		for i, v in ipairs(values) do t[today - #values + i] = v end
		db.lowDays[ns.PlainKey(id)] = t
	end

	-- what the proposal was before round 14: the low in whole silver, at least 1 silver
	local function OldPrice(low) return math.max(math.floor(low / 100) * 100, 100) end

	before_each(function()
		bags, posts = {}, {}
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sales.lua", "Sell.lua" },
			function(e)
				e.VendorFloorDB = {}
				e.Enum = e.Enum or {}
				rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
				rawset(e.Enum, "ItemCommodityStatus", { Unknown = 0, Item = 1, Commodity = 2 })
				e.C_Container = {
					GetContainerNumSlots = function(bag) return bag == 0 and 8 or 0 end,
					GetContainerItemInfo = function(bag, slot) return bag == 0 and bags[slot] or nil end,
				}
				e.ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot, id = bags[slot] and bags[slot].itemID } end }
			end)
		ns.test.Init()
		db = ns.db
		S = ns.sell
		AH = env.C_AuctionHouse
		today = math.floor(env.time() / 86400)
		rawset(AH, "GetItemCommodityStatus", function() return 2 end)
		rawset(AH, "IsSellItemValid", function() return true end)
		rawset(AH, "SendSearchQuery", function() end)
		rawset(AH, "IsThrottledMessageSystemReady", function() return true end)
		-- Ben's posts of Malachite and Scorpid Stinger cost 1 to 3 copper deposit
		rawset(AH, "CalculateCommodityDeposit", function() return 3 end)
		rawset(AH, "GetAvailablePostCount", function() return 999 end)
		rawset(AH, "PostCommodity", function(loc, dur, qty, unit) posts[#posts + 1] = { loc, dur, qty, unit } end)
		ns.ahOpen = true
		-- vendor prices from Wowhead (Classic): Malachite 15c, Scorpid Stinger 8c
		env.items[774] = { name = "Malachite", quality = 1, sell = 15, stack = 20 }
		env.items[5466] = { name = "Scorpid Stinger", quality = 1, sell = 8, stack = 20 }
		env.items[7000] = { name = "Silk Cloth", quality = 1, sell = 150, stack = 200 }
		env.items[7001] = { name = "Iron Ore", quality = 1, sell = 0, stack = 200 }
	end)

	it("Malachite (Ben's data): listed at the vendor price, so Vendor it, not 1 silver", function()
		Bag(1, 774, 20)
		-- Ben's saved data, Dec 25: daily lows 15c and 16c, daily medians 15-45c with one 214c day,
		-- 2 of 4 own auctions sold (once at 1 silver), the rest expired
		Lows(774, { 15, 16 })
		db.prices = { [ns.PlainKey(774)] = { 26, 20, 16, 15, 19, 16, 16, 22, 214, 45, 32 } }
		db.sales = { [774] = { posts = 5, firstN = 2, expired = 2, sold = 2, firstSum = 14927, units = 6,
			price = 100, priceAt = env.time() - 3600, from = today, days = { [today] = 4 } } }
		local p = Answer(774, { { 15, 1200 }, { 16, 629 }, { 100, 5 } })
		assert.equal(100, OldPrice(15)) -- before: 1 silver
		assert.equal(15, p.robust) -- median of the daily lows (today's search: 15)
		assert.equal(15, p.price) -- after: the vendor price
		assert.equal("vendor", p.rule)
		assert.equal("market", p.vendor)
		assert.equal(15, p.ahPrice) -- the auction house price left out
		assert.is_true(p.hold)
		assert.truthy(ns.SellHoldText(p):find("Vendor it", 1, true))
		S.sel = Row(774)
		local text, enabled = ns.SellActionState()
		assert.equal("Skip · vendor it", text) -- round 21: the button goes on to the next item
		assert.is_true(enabled)
		assert.is_false(ns.SellPost(Row(774)))
		assert.equal(0, #posts)
		local _, price = ns.SellColumns(Row(774))
		assert.truthy(price:find("vendor", 1, true))
	end)

	it("Scorpid Stinger (Ben's data): matched at its low of 20 copper, not 1 silver", function()
		Bag(1, 5466, 12)
		Lows(5466, { 17, 20 })
		db.prices = { [ns.PlainKey(5466)] = { 25, 36, 189, 40, 36, 34, 29, 135, 30, 20, 23 } }
		local p = Answer(5466, { { 20, 486 }, { 23, 300 } })
		assert.equal(100, OldPrice(20)) -- before: 1 silver
		assert.equal(20, p.price) -- after: the current low, in copper
		assert.equal("low", p.rule)
		assert.is_nil(p.vendor)
		assert.is_false(p.hold)
		assert.is_true(ns.SellPost(Row(5466)))
		assert.equal(20, posts[1][4])
	end)

	it("listings flooding at the vendor price give the Vendor proposal", function()
		Bag(1, 7000, 50)
		Lows(7000, { 150, 152, 150, 155, 151 })
		local p = Answer(7000, { { 150, 4000 }, { 151, 900 }, { 160, 300 }, { 900, 2 } })
		assert.equal("vendor", p.rule)
		assert.equal(150, p.price)
		assert.is_true(p.hold)
		-- 10% above the vendor price still counts as the vendor price
		p = Answer(7000, { { 165, 100 } })
		assert.equal("vendor", p.rule)
		-- an item whose market is clearly above it: posted at the low
		db.lowDays = nil
		p = Answer(7000, { { 400, 100 } })
		assert.equal(400, p.price)
		assert.equal("low", p.rule)
	end)

	it("the robust value alone at the vendor level also gives Vendor it", function()
		Bag(1, 7000, 50)
		Lows(7000, { 150, 151, 152 })
		local p = Answer(7000, {})
		assert.equal("vendor", p.rule)
		-- a live low above the vendor level wins over the history (Ben, Dec 26)
		p = Answer(7000, { { 260, 10 } })
		assert.equal("low", p.rule)
		assert.equal(260, p.price)
	end)

	it("an outlier low far below the market value is ignored, never matched", function()
		Bag(1, 7001, 10)
		Lows(7001, { 4900, 5000, 5100 })
		local p = Answer(7001, { { 1, 1 }, { 40, 2 }, { 4800, 50 } })
		assert.equal(4800, p.price) -- the cheapest plausible listing
		assert.equal(4800, p.low)
		assert.equal(1, p.ignored)
		assert.equal("low", p.rule)
		-- only the outlier listed: the robust value
		p = Answer(7001, { { 1, 1 } })
		-- today's low of 1 copper is left out of the daily lows too: median of 4900 and 5000
		assert.equal(4950, p.price)
		assert.equal("market", p.rule)
		assert.equal(1, p.ignored)
		-- a daily low far below the others does not pull the robust value down
		Lows(7001, { 5, 4900, 5000, 5100 })
		assert.equal(5000, ns.SellMarket.Robust(ns.PlainKey(7001)))
	end)

	it("never below the vendor price: a low under it is Vendor it", function()
		Bag(1, 7000, 20)
		Lows(7000, { 120, 130, 125 })
		local p = Answer(7000, { { 120, 500 } })
		assert.equal("vendor", p.rule)
		assert.equal(150, p.price) -- what a vendor pays, more than the auction house
	end)

	it("no buyers (under a fifth of your auctions sold) goes to the vendor", function()
		Bag(1, 7000, 20)
		Lows(7000, { 5000, 5000, 5000 })
		db.sales = { [7000] = { posts = 6, firstN = 1, expired = 5, sold = 1, firstSum = 100, units = 6 } }
		local p = Answer(7000, {})
		assert.equal("vendor", p.rule)
		assert.equal("slow", p.vendor)
		assert.truthy(ns.SellHoldText(p):find("under 20%", 1, true))
		-- without a vendor price there is nothing else to do: posted, marked slow
		Bag(1, 7001, 20)
		Lows(7001, { 5000, 5000, 5000 })
		db.sales[7001] = { posts = 6, firstN = 0, expired = 5, sold = 0, firstSum = 0, units = 6 }
		p = Answer(7001, { { 5000, 30 } })
		assert.equal("low", p.rule)
		assert.truthy(p.slow)
		assert.is_false(p.hold)
	end)

	it("your own sales above the vendor level are proof: your last sale price", function()
		Bag(1, 7000, 20)
		Lows(7000, { 150, 150, 150 })
		db.sales = { [7000] = { posts = 7, firstN = 6, expired = 1, sold = 6, firstSum = 100, units = 6,
			price = 300, priceAt = env.time() - 60 } }
		local p = Answer(7000, { { 150, 3000 } })
		assert.equal("sold", p.rule)
		assert.equal(300, p.price)
		assert.is_false(p.hold)
		-- two sales are no proof (Malachite once sold 2 at 1 silver)
		db.sales[7000].firstN, db.sales[7000].expired = 2, 2
		assert.equal("vendor", ns.SellPlan(Row(7000)).rule)
	end)

	it("your own price still wins over Vendor it", function()
		Bag(1, 774, 20)
		Lows(774, { 15, 16 })
		Answer(774, { { 15, 1200 } })
		ns.SellSetPrice(774, 95)
		local p = ns.SellPlan(Row(774))
		assert.equal("yours", p.rule)
		assert.equal(95, p.price)
		assert.is_nil(p.vendor)
		assert.is_true(ns.SellPost(Row(774)))
	end)
end)
