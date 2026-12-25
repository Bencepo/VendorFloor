local wow = require("tests.helpers.wow")

-- Round 18 (Ben, Dec 25, 19:04): unit prices of items that do not stack (Green Silk Pack listed
-- "24, 66s 98c, 2s 79c each"), the Sell side's vendor decision on the live price and the 2 h
-- deposit, and the craft numbers of Enchanted Lute and Minor Wizard Oil against Auctionator's.
describe("round 18: unit prices, vendor decision, craft numbers", function()
	local ns, env, db, AH, bags, now, today
	local PACK = 5764 -- Green Silk Pack: a bag, does not stack
	local WOOD, DUST, SEED, VIAL = 4470, 10940, 17034, 3371
	local LUTE, OIL = 279976, 20744
	local atrVendor

	local function Bag(slot, id, count)
		bags[slot] = { itemID = id, stackCount = count, hyperlink = "item:" .. id, iconFileID = 1 }
	end

	local function Row(id)
		for _, r in ipairs(ns.SellScan()) do if r.id == id then return r end end
	end

	-- Ben's screenshot: ten rows of Green Silk Pack, each row equal auctions grouped by the game
	-- (quantity = how many auctions, buyoutAmount = the price of one of them)
	local PACK_ROWS = {
		{ 24, 6698 }, { 17, 6453 }, { 13, 6400 }, { 10, 6739 }, { 8, 6700 },
		{ 7, 6589 }, { 7, 6649 }, { 7, 6650 }, { 5, 6584 }, { 5, 6750 },
	}

	local function ItemResults(rows, id)
		rawset(AH, "GetNumCommoditySearchResults", function() return 0 end)
		rawset(AH, "GetNumItemSearchResults", function() return #rows end)
		rawset(AH, "GetItemSearchResultInfo", function(_, i)
			local r = rows[i]
			return r and { auctionID = i, quantity = r[1], buyoutAmount = r[2], itemLink = "item:" .. id }
		end)
	end

	before_each(function()
		now = 1798221720 -- Dec 25, 19:02 Berlin, the time of Ben's saved data
		bags, atrVendor = {}, {}
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sales.lua",
			"Sell.lua", "Craft.lua", "CraftPlan.lua", "CraftInfo.lua" }, function(e)
			e.VendorFloorDB = {}
			e.time = function() return now end
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			rawset(e.Enum, "ItemCommodityStatus", { Unknown = 0, Item = 1, Commodity = 2 })
			e.C_Container = {
				GetContainerNumSlots = function(bag) return bag == 0 and 8 or 0 end,
				GetContainerItemInfo = function(bag, slot) return bag == 0 and bags[slot] or nil end,
			}
			e.ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot, id = bags[slot] and bags[slot].itemID } end }
			-- Auctionator's API v1 (read only): its vendor price cache as in Ben's saved data
			e.Auctionator = { API = { v1 = {
				GetAuctionPriceByItemID = function() return nil end,
				GetAuctionAgeByItemID = function() return 0 end,
				GetVendorPriceByItemID = function(_, id) return atrVendor[id] end,
			} } }
		end)
		ns.test.Init()
		db = ns.db
		AH = env.C_AuctionHouse
		today = math.floor(now / 86400)
		rawset(AH, "GetItemCommodityStatus", function(loc) return (loc and loc.id == PACK) and 1 or 2 end)
		rawset(AH, "GetItemKeyFromItem", function(loc) return { itemID = loc.id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end)
		rawset(AH, "IsSellItemValid", function() return true end)
		rawset(AH, "SendSearchQuery", function() end)
		rawset(AH, "IsThrottledMessageSystemReady", function() return true end)
		rawset(AH, "GetAvailablePostCount", function() return 999 end)
		ns.ahOpen = true
		env.items[PACK] = { name = "Green Silk Pack", quality = 1, sell = 2500, stack = 1, classID = 1 }
		env.items[WOOD] = { name = "Simple Wood", sell = 9, stack = 20, classID = 7 }
		env.items[DUST] = { name = "Strange Dust", sell = 25, stack = 20, classID = 7 }
		env.items[SEED] = { name = "Maple Seed", sell = 45, stack = 20, classID = 5 }
		env.items[VIAL] = { name = "Empty Vial", sell = 1, stack = 20, classID = 7 }
		env.items[LUTE] = { name = "Enchanted Lute", sell = 50, stack = 1, classID = 15 }
		env.items[OIL] = { name = "Minor Wizard Oil", sell = 50, stack = 20, classID = 0 }
	end)

	describe("unit prices of item results", function()
		it("Green Silk Pack: the price each is one auction's buyout, the count the number of auctions", function()
			local S = ns.shop
			ItemResults(PACK_ROWS, PACK)
			S.sel = { key = { itemID = PACK, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, id = PACK, name = "Green Silk Pack" }
			S.ReadListings(false)
			local first = S.listings[1]
			assert.equal(6400, first.unit) -- was 6400 / 13 = 492
			assert.equal(13, first.qty)
			assert.equal(6400, first.buyout)
			for _, a in ipairs(S.listings) do assert.equal(a.buyout, a.unit) end
			-- the price you would pay now (crafting, Sell side) is a whole bag's price
			assert.equal(6400, ns.Lowest(PACK))
		end)

		it("a real stack of an item that stacks still divides its buyout", function()
			env.items[2589] = { name = "Linen Cloth", stack = 20, classID = 7 }
			local unit, units, per = ns.ItemResultUnit(2589, 2000, 20)
			assert.equal(100, unit)
			assert.equal(20, units)
			assert.equal(20, per)
			unit, units, per = ns.ItemResultUnit(PACK, 6698, 24)
			assert.equal(6698, unit)
			assert.equal(24, units)
			assert.equal(1, per)
			assert.equal(20, ns.StackOf(2589))
			assert.equal(1, ns.StackOf(PACK))
		end)

		it("price checks and own-auction checks record whole bags too", function()
			ItemResults(PACK_ROWS, PACK)
			ns.RecordListing(ns.PlainKey(PACK), (function()
				local a = {}
				for i = 1, #PACK_ROWS do
					local info = AH.GetItemSearchResultInfo(nil, i)
					local unit, q = ns.ItemResultUnit(info.itemLink, info.buyoutAmount, info.quantity)
					a[#a + 1] = { unit, q }
				end
				return a
			end)())
			assert.is_true(ns.LowValue(ns.PlainKey(PACK)) >= 6400)
		end)
	end)

	describe("the Sell side's vendor decision", function()
		it("Green Silk Pack at over twice the vendor price is posted, not vendored", function()
			Bag(1, PACK, 1)
			-- the daily lows as Ben's data had them after the wrong reading: 6000 yesterday, 279 today
			db.lowDays = { [ns.PlainKey(PACK)] = { [today - 1] = 6000, [today] = 279 } }
			local r = Row(PACK)
			assert.is_false(r.commodity)
			ns.SellSearch(r)
			ItemResults(PACK_ROWS, PACK)
			ns.sellTest.OnEvent(nil, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = PACK })
			local p = ns.SellPlan(r)
			assert.equal(6400, ns.sell.lows[r.key].low)
			assert.is_nil(p.vendor)
			assert.equal("low", p.rule)
			assert.equal(6400, p.price)
		end)

		it("a live low at least twice the vendor price wins over a history at the vendor level", function()
			Bag(1, PACK, 1)
			db.lowDays = { [ns.PlainKey(PACK)] = { [today - 3] = 2500, [today - 2] = 2550, [today - 1] = 2600 } }
			local r = Row(PACK)
			-- stored data only: the history decides, the verdict waits for a live search
			assert.equal("market", ns.SellPlan(r).vendor)
			ns.SellSearch(r)
			ItemResults({ { 3, 6400 } }, PACK)
			ns.sellTest.OnEvent(nil, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = PACK })
			local p = ns.SellPlan(r)
			assert.is_true(p.liveAbove)
			assert.is_nil(p.vendor)
			assert.equal(6400, p.price)
		end)

		it("weighs the vendor price against the deposit of the duration it posts with (2 h)", function()
			local durs = {}
			rawset(AH, "CalculateCommodityDeposit", function(_, dur) durs[#durs + 1] = dur return dur * 10 end)
			db.sellDuration = 1 -- 2 h, Ben's setting
			assert.equal(10, ns.UnitDeposit(DUST))
			assert.equal(1, durs[1])
			db.sellDuration = 3
			assert.equal(30, ns.UnitDeposit(DUST))
			assert.equal(3, durs[2])
			-- before a search the plan counts the estimate of that duration, not 0
			db.sellDuration = 1
			Bag(1, DUST, 20)
			local p = ns.SellPlan(Row(DUST))
			assert.equal(10 * 20, p.deposit)
		end)

		it("Post next stops at a row whose vendor verdict rests on stored prices only", function()
			Bag(1, DUST, 20)
			Bag(2, PACK, 1)
			db.lowDays = { [ns.PlainKey(PACK)] = { [today - 1] = 2500 } }
			local rows = ns.SellScan()
			local before, pack
			for i, r in ipairs(rows) do
				if r.id == PACK then pack = r before = rows[i - 1] end
			end
			assert.is_not_nil(pack)
			assert.equal("market", ns.SellPlan(pack).vendor)
			if before then assert.equal(pack, ns.SellNext(before)) end
		end)
	end)

	describe("craft numbers against Auctionator (same live listings)", function()
		-- Ben searched both recipes in a row. Auctionator: Enchanted Lute To Craft 1s 54c, Profit 79c;
		-- Minor Wizard Oil To Craft 3s, Profit 76c. Inputs: merchants (Auctionator's vendor cache):
		-- Simple Wood 38c, Empty Vial 4c, Maple Seed 1s 80c; listings: Strange Dust 116c,
		-- Enchanted Lute 2s 46c, Minor Wizard Oil 3s 96c.
		local function Listings(dust)
			ns.NoteLowest(DUST, dust, nil, { { dust, 405 }, { dust + 1, 117 } })
			ns.NoteLowest(SEED, 189, nil, { { 189, 25 }, { 193, 86 } })
			ns.NoteLowest(WOOD, 48, nil, { { 48, 172 } })
			ns.NoteLowest(VIAL, 50, nil, { { 50, 40 } })
			ns.NoteLowest(LUTE, 246, nil, { { 246, 168 }, { 247, 121 } })
			ns.NoteLowest(OIL, 396, nil, { { 396, 155 }, { 397, 17 } })
		end

		it("Enchanted Lute and Minor Wizard Oil give Auctionator's numbers", function()
			atrVendor = { [WOOD] = 38, [VIAL] = 4, [SEED] = 180 }
			Listings(116)
			local lute = ns.CraftPrice.Recipe({ { WOOD, 1 }, { DUST, 1 } }, LUTE, 1)
			assert.equal(154, lute.cost)
			assert.equal(246, lute.gross)
			assert.equal(233, lute.revenue) -- 246 x 0.95 = 233.7, whole copper down
			assert.equal(79, lute.profit)
			assert.equal("vendor", lute.parts[1].src)
			assert.equal("auctionator", lute.parts[1].how)
			local oil = ns.CraftPrice.Recipe({ { DUST, 1 }, { SEED, 1 }, { VIAL, 1 } }, OIL, 1)
			assert.equal(300, oil.cost)
			assert.equal(180, oil.parts[2].unit) -- the merchant, not the 189c listing
			assert.equal(376, oil.revenue)
			assert.equal(76, oil.profit)
		end)

		it("what VendorFloor showed before: the estimate for wood, no merchant for Maple Seed, the cut in fractions", function()
			-- nothing from Auctionator, no merchant read (WoW Forever has no GetMerchantItemInfo)
			Listings(115)
			local lute = ns.CraftPrice.Recipe({ { WOOD, 1 }, { DUST, 1 } }, LUTE, 1)
			assert.equal(36 + 115, lute.cost) -- 1s 51c as on the screenshot
			assert.equal("estimate", lute.parts[1].how)
			local oil = ns.CraftPrice.Recipe({ { DUST, 1 }, { SEED, 1 }, { VIAL, 1 } }, OIL, 1)
			assert.equal(115 + 189 + 4, oil.cost)
		end)

		it("reads merchant prices through C_MerchantFrame.GetItemInfo; a price read wins", function()
			local slots = {
				{ id = WOOD, info = { price = 38, stackCount = 1, numAvailable = -1, hasExtendedCost = false } },
				{ id = SEED, info = { price = 180, stackCount = 1, numAvailable = -1, hasExtendedCost = false } },
				{ id = 999, info = { price = 500, stackCount = 1, numAvailable = 3, hasExtendedCost = false } }, -- limited
			}
			rawset(env, "C_MerchantFrame", { GetItemInfo = function(i) return slots[i] and slots[i].info end })
			rawset(env, "GetMerchantNumItems", function() return #slots end)
			rawset(env, "GetMerchantItemID", function(i) return slots[i] and slots[i].id end)
			ns.ScanMerchant()
			assert.equal(38, db.vendorBuy[WOOD])
			assert.equal(180, db.vendorBuy[SEED])
			assert.is_nil(db.vendorBuy[999])
			atrVendor = { [WOOD] = 40 }
			local price, how = ns.VendorBuyPrice(WOOD)
			assert.equal(38, price)
			assert.equal("read", how)
		end)
	end)

	it("the scan API tells how many auctions a full scan left out", function()
		ns.full.pendN = 0
		ns.API.Begin()
		ns.API.Record("1:0:0:0", { itemID = 1 }, 1, "item:1", 500, 1, false)
		ns.full.pendN = 40
		ns.API.Done(20000)
		local info = (VendorFloorAPI or env.VendorFloorAPI).GetScanInfo()
		assert.is_false(info.complete)
		assert.equal(40, info.missing)
	end)
end)
