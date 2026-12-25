local wow = require("tests.helpers.wow")

-- Round 21 (Ben, Dec 25): an item valued at the vendor price ("Vendor it") stopped the Sell list:
-- its button was greyed. Now it reads "Skip · vendor it", and a click marks the item as handled for
-- the session and selects and searches the next item, as Post next does after a post.
describe("Round 21: Skip · vendor it on the Sell tab", function()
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

	-- Malachite with Ben's data of round 14: the auction house sells it at the vendor price
	local function MalachiteData()
		Lows(774, { 15, 16 })
		db.prices = { [ns.PlainKey(774)] = { 26, 20, 16, 15, 19, 16, 16, 22, 214, 45, 32 } }
		db.sales = { [774] = { posts = 5, firstN = 2, expired = 2, sold = 2, firstSum = 14927, units = 6,
			price = 100, priceAt = env.time() - 3600, from = today, days = { [today] = 4 } } }
	end

	it("the button is enabled, skips the vendor item and searches the next one", function()
		Bag(1, 774, 20)
		Bag(2, 7000, 40)
		MalachiteData()
		db.prices[ns.PlainKey(7000)] = { 900, 1000, 1100 }
		local p = Answer(774, { { 15, 1200 }, { 16, 629 }, { 100, 5 } })
		assert.is_true(p.hold)
		assert.equal("market", p.vendor)
		S.sel = Row(774)
		-- the vendor item first, so the skip lands on Silk Cloth
		local rows, mal, silk = S.rows, nil, nil
		for _, r in ipairs(rows) do
			if r.id == 774 then mal = r elseif r.id == 7000 then silk = r end
		end
		for i = #rows, 1, -1 do rows[i] = nil end
		rows[1], rows[2] = mal, silk
		S.sel = mal
		local text, enabled = ns.SellActionState()
		assert.equal("Skip · vendor it", text)
		assert.is_true(enabled)
		local sent = 0
		rawset(AH, "SendSearchQuery", function() sent = sent + 1 end)
		ns.SellAction()
		assert.equal(0, #posts) -- nothing posted
		assert.is_true(S.handled[mal.key])
		assert.equal(silk, S.sel) -- the next item is selected
		assert.equal(1, sent) -- and searched
		assert.truthy(S.search)
	end)

	it("Post next passes by an item skipped this session", function()
		Bag(1, 7000, 40)
		Bag(2, 774, 20)
		Bag(3, 5466, 20)
		local rows = ns.SellScan()
		local silk, mal, sting
		for _, r in ipairs(rows) do
			if r.id == 7000 then silk = r elseif r.id == 774 then mal = r elseif r.id == 5466 then sting = r end
		end
		-- Silk Cloth, then Malachite (skipped), then Scorpid Stinger
		for i = #rows, 1, -1 do rows[i] = nil end
		rows[1], rows[2], rows[3] = silk, mal, sting
		S.handled[mal.key] = true
		S.lows[sting.key] = { low = 500, units = 10, auctions = 1, at = 0, list = { { 500, 10 } } }
		db.prices = { [ns.PlainKey(5466)] = { 500, 500, 500 } }
		local nextRow = ns.SellNext(silk)
		assert.equal(sting, nextRow)
	end)

	it("with nothing after it the selection clears and nothing posts", function()
		Bag(1, 774, 20)
		MalachiteData()
		local p = Answer(774, { { 15, 1200 }, { 16, 629 }, { 100, 5 } })
		assert.is_true(p.hold and p.vendor ~= nil)
		S.sel = Row(774)
		assert.is_nil(ns.SellSkip())
		assert.is_nil(S.sel)
		assert.equal(0, #posts)
	end)
end)
