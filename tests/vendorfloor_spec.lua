local wow = require("tests.helpers.wow")

local DUST, GMAGIC, SGLIM = 10940, 10939, 10978

describe("VendorFloor", function()
	local ns, env, T, db

	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua", "Sales.lua" }, function(e)
			e.VendorFloorDB = {}
		end)
		T = ns.test
		T.Init()
		db = ns.db
		env.items[5000] = { name = "Test Bracers", quality = 2, ilvl = 18, minLevel = 13, classID = 4 }
		env.items[5001] = { name = "Test Blade", quality = 3, ilvl = 30, minLevel = 25, classID = 2 }
		env.items[5002] = { name = "Gray Gloves", quality = 0, ilvl = 18, minLevel = 13, classID = 4 }
		env.items[11288] = { name = "Greater Magic Wand", quality = 2, ilvl = 23, minLevel = 18, classID = 2 }
	end)

	-- #85 (CurseForge requests): profit columns and the minimum net profit
	describe("profit columns and minimum net profit", function()
		local function Finds()
			return {
				{ k = "a", name = "A", mode = "vendor", price = 50, vendor = 100, count = 1, profit = 50 },  -- 50 per unit
				{ k = "b", name = "B", mode = "vendor", price = 90, vendor = 100, count = 20, profit = 200 }, -- 10 per unit
				{ k = "c", name = "C", mode = "vendor", price = 70, vendor = 100, count = 4, profit = 120 },  -- 30 per unit
			}
		end
		local function Keys(list)
			local out = {}
			for i, d in ipairs(list) do out[i] = d.k end
			return table.concat(out)
		end

		it("profit per unit spreads the net profit over the units", function()
			assert.equal(30, ns.UnitProfit({ count = 4, profit = 120, vendor = 100, price = 70 }))
			assert.equal(25, ns.UnitProfit({ vendor = 100, price = 75 })) -- not counted yet: the cheapest price
		end)

		it("sorts by profit per unit and by net profit, a second click reverses", function()
			db.minNet, db.minProfit, db.minPercent = 0, 1, 0
			ns.Refresh = function() end
			db.sort = nil
			ns.SortBy("unit")
			local list = Finds()
			ns.SortList(list)
			assert.equal("acb", Keys(list))
			ns.SortBy("profit")
			ns.SortList(list)
			assert.equal("bca", Keys(list))
			ns.SortBy("profit")
			ns.SortList(list)
			assert.equal("acb", Keys(list))
		end)

		it("hides finds below the minimum net profit, all units together", function()
			db.minProfit, db.minPercent = 1, 0
			ns.SetMinNet(150)
			assert.equal(150, db.minNet)
			local a, b, c = (table.unpack or unpack)(Finds())
			assert.is_false(T.Shown(a)) -- 50 net, though 50 per unit
			assert.is_true(T.Shown(b))  -- 200 net from 10 per unit
			assert.is_false(T.Shown(c))
			-- the watchlist keeps its own price limit
			db.wishlist = { [5000] = { max = 100 } }
			assert.is_true(T.Shown({ id = 5000, mode = "wish", price = 99, vendor = 100, count = 1, profit = 1 }))
			ns.SetMinNet(0)
			assert.is_true(T.Shown(a))
		end)
	end)

	describe("check queue order", function()
		it("treats nil and false commodity alike and stays a strict order", function()
			local a = { k = "1:0:0:0", vendor = 100, price = 50, commodity = nil }
			local b = { k = "2:0:0:0", vendor = 100, price = 50, commodity = false }
			assert.is_false(ns.CmpQueue(a, b) and ns.CmpQueue(b, a))
			assert.is_true(ns.CmpQueue(a, b) ~= ns.CmpQueue(b, a))
			assert.is_false(ns.CmpQueue(a, a))
		end)
		it("sorts finds without a vendor price instead of failing", function()
			local list = {
				{ k = "a", mode = "flips", price = 10 },
				{ k = "b", vendor = 90, price = 10, commodity = true },
				{ k = "c", vendor = 90, price = 10 },
				{ k = "d", vendor = 50, price = 10, commodity = false },
			}
			table.sort(list, ns.CmpQueue)
			assert.are.equal("c", list[1].k)
			assert.are.equal("d", list[2].k)
			assert.are.equal("b", list[3].k)
			assert.are.equal("a", list[4].k)
		end)
	end)

	describe("share text", function()
		before_each(function()
			ns, env = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua", "Trade.lua", "Sales.lua" }, function(e)
				e.VendorFloorDB = {}
				e.Enum = e.Enum or {}
				rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			end)
			ns.test.Init()
			db = ns.db
		end)
		it("shows today's and all-time profit without colour codes, with the addon link", function()
			ns.Unsold = function() return 0, 152500 end
			db.days = { [os.date("%Y-%m-%d")] = { buys = 12, spent = 50000, value = 500000, sold = 4123456, soldCost = 1000000 } }
			db.total = { buys = 345, sold = 98765432, soldCost = 12345678 }
			local text = ns.ShareText()
			assert.truthy(text:find("today: +45g 0s from 12 buys, 15g 25s still to sell", 1, true))
			assert.truthy(text:find("345 buys, profit 8641g", 1, true))
			assert.truthy(text:find("curseforge.com/wow/addons/vendorfloor", 1, true))
			assert.falsy(text:find("|c", 1, true))
		end)
		it("says so when nothing was bought today", function()
			db.days, db.total = {}, nil
			ns.Unsold = function() return 0, 0 end
			assert.truthy(ns.ShareText():find("no purchases today", 1, true))
		end)
		it("shows sales profit on a day without purchases", function()
			db.days = { [os.date("%Y-%m-%d")] = { sold = 300, soldCost = 100 } }
			ns.Unsold = function() return 0, 0 end
			assert.truthy(ns.ShareText():find("today: profit 2s from sales", 1, true))
		end)
		it("the window line shows today's gain over the price, before anything is sold", function()
			db.days = { [os.date("%Y-%m-%d")] = { buys = 3, spent = 12000, value = 40000 } }
			ns.Unsold = function() return 3, 40000 end
			ns.Money = function(c) return tostring(c) end
			assert.are.equal("Today: +28000 from 3 buys, 40000 still to sell", ns.LedgerLine())
			db.days = {}
			ns.Unsold = function() return 0, 0 end
			assert.are.equal("Today: no purchases yet", ns.LedgerLine())
		end)
	end)

	describe("ready sound", function()
		it("plays when the action button becomes clickable, not right after a click", function()
			local played = 0
			env.PlaySound = function() played = played + 1 end
			local shown = true
			T.SetUI({ IsVisible = function() return shown end })
			env.now = 100
			ns.ReadyCue(false)
			ns.ReadyCue(true)
			assert.equal(1, played)
			ns.ReadyCue(true) -- still clickable: no repeat
			assert.equal(1, played)
			ns.ReadyCue(false)
			ns.cueClick = env.now -- the player just clicked
			env.now = env.now + 1
			ns.ReadyCue(true)
			assert.equal(1, played)
			ns.ReadyCue(false)
			env.now = env.now + 5
			db.readySound = false
			ns.ReadyCue(true)
			assert.equal(1, played)
			db.readySound = true
			ns.ReadyCue(false)
			shown = false
			ns.ReadyCue(false)
			shown = true -- window just opened: quiet
			ns.ReadyCue(true)
			assert.equal(1, played)
		end)
	end)

	describe("watchlist and limits", function()
		it("a watchlist find only needs to stay within the limit", function()
			db.minProfit, db.minPercent = 100, 50
			db.wishlist = { [5000] = { max = 1000 } }
			assert.is_true(ns.Fits({ mode = "wish", id = 5000 }, 1000, 1000))
			assert.is_false(ns.Fits({ mode = "wish", id = 5000 }, 1000, 1001))
			assert.is_false(ns.Fits({ mode = "vendor" }, 1000, 1000))
		end)
		it("a watchlist find follows the watchlist entry, not the limit it was found under (#68)", function()
			local d = { mode = "wish", id = 5000, vendor = 1000, price = 900 }
			db.wishlist = { [5000] = { max = 1000 } }
			assert.is_true(T.Shown(d))
			db.wishlist[5000].max = 800 -- added again with a lower limit
			assert.is_false(ns.Fits(d, d.vendor, 900))
			assert.is_true(ns.Fits(d, d.vendor, 800))
			db.wishlist[5000] = nil -- removed or complete
			assert.is_false(ns.Fits(d, d.vendor, 800))
			assert.is_false(T.Shown(d))
		end)
		it("a commodity watchlist find no longer on the watchlist offers nothing to buy (#68)", function()
			local AH = env.C_AuctionHouse
			AH.GetNumCommoditySearchResults = function() return 1 end
			AH.GetCommoditySearchResultInfo = function() return { unitPrice = 500, quantity = 50, numOwnerItems = 0 } end
			local d = { k = "5000:0:0:0", id = 5000, vendor = 1000, price = 500, mode = "wish", commodity = true }
			db.wishlist = { [5000] = { max = 1000, qty = 5 } }
			assert.equal(5, T.CommodityOffer(d).count)
			db.wishlist = {}
			assert.is_nil(T.CommodityOffer(d))
		end)
		it("drops the finds of an item and lets go of its purchase waiting for the click (#68)", function()
			db.wishlist = { [5000] = { max = 1000 } }
			local wish = { k = "5000:0:0:0", id = 5000, vendor = 1000, price = 500, mode = "wish", name = "Test Bracers" }
			local vendor = { k = "5000:0:0:0v", id = 5000, vendor = 300, price = 100, mode = "vendor", name = "Test Bracers" }
			T.AddDeal(wish)
			T.AddDeal(vendor)
			local buy = T.Buy()
			buy.state, buy.deal = "item_ready", wish
			db.wishlist[5000] = nil
			ns.DropFinds(5000, "wish")
			assert.is_nil(buy.state)
			assert.equal(1, #T.Deals())
			assert.equal(vendor, T.Deals()[1])
			ns.DropFinds(5000) -- ignore list: every tab
			assert.equal(0, #T.Deals())
		end)
		it("leaves a purchase already under way to finish (#68)", function()
			local d = { k = "5000:0:0:0", id = 5000, vendor = 1000, price = 500, mode = "wish", name = "Test Bracers" }
			T.AddDeal(d)
			local buy = T.Buy()
			buy.state, buy.deal = "confirming", d
			ns.DropFinds(5000, "wish")
			assert.equal("confirming", buy.state)
			assert.equal(d, T.Deals()[1])
		end)
		it("the spending limit caps what may be spent", function()
			ns.session = { allSpent = 15000 }
			db.spendLimit = 2
			assert.equal(5000, ns.Budget(100000))
			assert.is_not_nil(ns.Guard(6000, 1))
			assert.is_nil(ns.Guard(4000, 1))
			db.spendLimit = 0
			assert.equal(100000, ns.Budget(100000))
		end)
		it("the max price per purchase hides finds above it and stops such purchases", function()
			db.maxPrice = 5000 -- 50 silver
			assert.is_false(ns.OverCap({ commodity = true, price = 4000 }))
			assert.is_true(ns.OverCap({ commodity = true, price = 6000 }))
			-- single items cost their whole buyout once it is known
			assert.is_true(ns.OverCap({ price = 3000, best = { buyout = 6000 } }))
			assert.is_false(ns.OverCap({ price = 3000 }))
			assert.is_not_nil(ns.Guard(6000, 1))
			assert.is_nil(ns.Guard(4000, 1))
			db.maxPrice = 0
			assert.is_false(ns.OverCap({ commodity = true, price = 6000 }))
			assert.is_nil(ns.PriceCap())
		end)
		it("the slider steps map back to the closest stored value", function()
			assert.equal(0, ns.StepIndex(ns.MAX_PRICE_STEPS, 0))
			assert.equal(3, ns.StepIndex(ns.MAX_PRICE_STEPS, 5000))
			assert.equal(4, ns.StepIndex(ns.MAX_UNIT_STEPS, 10))
		end)
	end)

	describe("buying without enough gold", function()
		it("frees the purchase so scanning goes on, and keeps the find", function()
			env.items[6000] = { name = "Cheap Ore", quality = 1, ilvl = 10, minLevel = 0, classID = 7, sell = 500 }
			local key = { itemID = 6000, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
			db.lastFinds = { at = os.time(), list = { { k = "6000:0:0:0", key = key, id = 6000, vendor = 500, price = 100,
				count = 1, profit = 400, name = "Cheap Ore", mode = "vendor" } } }
			db.minProfit, db.minPercent = 1, 0
			local AH = env.C_AuctionHouse
			AH.GetNumItemSearchResults = function() return 1 end
			AH.GetItemSearchResultInfo = function()
				return { auctionID = 77, buyoutAmount = 100, quantity = 1 }
			end
			env.GetMoney = function() return 50 end -- less than the 100 copper buyout
			T.handlers.AUCTION_HOUSE_SHOW()
			env.VendorFloor_BuyNext()                 -- click: the find is searched
			assert.matches("state=verifying", ns.Diagnose())
			T.handlers.ITEM_SEARCH_RESULTS_UPDATED(key) -- the auction arrives: too expensive for the bags of gold
			assert.matches("state=nil", ns.Diagnose())
			assert.is_true(T.Shown({ price = 100, vendor = 500, mode = "vendor" }))
			assert.matches("Cheap Ore", ns.Diagnose(db.lastFinds.list[1]))
		end)
	end)

	describe("ParseMoney", function()
		it("reads gold, silver and copper", function()
			assert.equal(12000, T.ParseMoney("1g 20s"))
			assert.equal(500, T.ParseMoney("5s"))
			assert.equal(50, T.ParseMoney("50c"))
			assert.equal(123, T.ParseMoney("123"))
		end)
		it("rejects text without an amount", function()
			assert.is_nil(T.ParseMoney("abc"))
			assert.is_nil(T.ParseMoney(""))
		end)
	end)

	describe("prices of a listing", function()
		it("median is weighted by count", function()
			assert.equal(200, (T.ListingMedian({ { 100, 1 }, { 200, 1 }, { 300, 1 } })))
			assert.equal(100, (T.ListingMedian({ { 100, 9 }, { 900, 1 } })))
		end)
		it("leaves own auctions out", function()
			assert.equal(300, (T.ListingMedian({ { 100, 5, true }, { 300, 1 } })))
			assert.is_nil((T.ListingMedian({ { 100, 5, true } })))
		end)
		it("low price is the cheapest tenth of the units", function()
			assert.equal(100, T.ListingLow({ { 200, 9 }, { 100, 1 } }))
			assert.equal(200, T.ListingLow({ { 100, 1, true }, { 200, 9 } }))
		end)
		it("a checked listing updates the stored prices", function()
			ns.RecordListing(DUST, { { 80, 10 }, { 90, 10 }, { 300, 1 } })
			local pk = ns.PlainKey(DUST)
			assert.equal(80, ns.LowValue(pk))
			assert.equal(90, (ns.MarketValue(pk))) -- 21 units: the 11th is at 90
		end)
	end)

	describe("minimum profit", function()
		it("needs the minimum profit per unit", function()
			db.minProfit, db.minPercent = 5, 0
			assert.is_true(T.Worth(300, 250))
			assert.is_false(T.Worth(300, 296))
		end)
		it("needs the minimum percent", function()
			db.minProfit, db.minPercent = 1, 15
			assert.is_false(T.Worth(253, 250))
			assert.is_true(T.Worth(300, 250))
		end)
		it("hides listed finds below the percent", function()
			local find = { price = 250, vendor = 280, mode = "vendor" }
			db.minProfit, db.minPercent = 1, 15
			assert.is_false(T.Shown(find))
			db.minPercent = 10
			assert.is_true(T.Shown(find))
			db.minPercent = 0
			assert.is_true(T.Shown(find))
		end)
		it("the minimum per unit filters listed finds both ways", function()
			local find = { price = 250, vendor = 300, mode = "vendor" }
			db.minProfit, db.minPercent = 100, 0
			assert.is_false(T.Shown(find)) -- 50 below the minimum: hidden
			db.minProfit = 50
			assert.is_true(T.Shown(find))  -- lowered: back in the list
			db.wishlist = { [5000] = { max = 900 } }
			assert.is_true(T.Shown({ id = 5000, price = 900, vendor = 300, mode = "wish" })) -- watchlist: own limit only
		end)
	end)

	describe("disenchanting", function()
		before_each(function()
			ns.RecordListing(DUST, { { 100, 10 } })
			ns.RecordListing(GMAGIC, { { 300, 10 } })
			ns.RecordListing(SGLIM, { { 600, 10 } })
			T.ClearCache()
		end)

		it("values green armor by the table row of its item level", function()
			-- row up to item level 20: 75% x 2.5 dust, 20% x 1.5 essence, 4% shard, after the 5% cut
			local expected = (0.75 * 2.5 * 100 + 0.20 * 1.5 * 300 + 0.04 * 600) * 0.95
			assert.near(expected, ns.DisenchantValue(5000), 0.01)
		end)

		it("values green weapons and blue gear too", function()
			env.items[5003] = { name = "Test Sword", quality = 2, ilvl = 18, minLevel = 13, classID = 2 }
			env.items[5004] = { name = "Test Cloak", quality = 3, ilvl = 18, minLevel = 13, classID = 4 }
			local weapon, blue = ns.DisenchantValue(5003), ns.DisenchantValue(5004)
			assert.is_true(type(weapon) == "number" and weapon > 0)
			assert.is_true(type(blue) == "number" and blue > 0)
		end)

		it("ignores a low price far above the usual price of a material", function()
			local pk = ns.PlainKey(GMAGIC)
			local today = math.floor(os.time() / 86400)
			db.prices[pk] = { [today - 2] = 300, [today - 1] = 300, [today] = 300 }
			db.lows[pk] = { 442228, os.time() }
			T.ClearCache()
			local expected = (0.75 * 2.5 * 100 + 0.20 * 1.5 * 300 + 0.04 * 600) * 0.95
			assert.near(expected, ns.DisenchantValue(5000), 0.01)
		end)

		it("does not value items that cannot be disenchanted", function()
			assert.is_nil(ns.DisenchantValue(11288)) -- enchanter's wand
			assert.is_nil(ns.DisenchantValue(5002))  -- gray
			assert.is_false(ns.CanDisenchant(11288))
			assert.is_false(ns.CanDisenchant(249234)) -- Forever's crafted enchanter's wand
			assert.is_false(T.Shown({ id = 11288, mode = "de", price = 1, vendor = 100 }))
		end)

		it("blends in your own results after 3 disenchants", function()
			local tableValue = 0.75 * 2.5 * 100 + 0.20 * 1.5 * 300 + 0.04 * 600
			for _ = 1, 2 do T.AddLearned("i5000", { [DUST] = 2 }) end
			assert.is_nil(ns.DeLearnedCount(5000))
			T.AddLearned("i5000", { [DUST] = 2 })
			assert.equal(3, ns.DeLearnedCount(5000))
			assert.near((3 * 200 + 10 * tableValue) / 13 * 0.95, ns.DisenchantValue(5000), 0.01)
		end)

		it("a lucky shard does not take over the value", function()
			local tableValue = 0.75 * 2.5 * 100 + 0.20 * 1.5 * 300 + 0.04 * 600
			T.AddLearned("i5000", { [SGLIM] = 1 })
			T.AddLearned("i5000", { [SGLIM] = 1 })
			T.AddLearned("i5000", { [DUST] = 2 })
			local learnedOnly = (2 * 600 + 2 * 100) / 3 -- 467: two shards in three tries
			local value = ns.DisenchantValue(5000)
			assert.near((3 * learnedOnly + 10 * tableValue) / 13 * 0.95, value, 0.01)
			assert.is_true(value < learnedOnly * 0.95 * 0.75)
		end)

		-- #84: conservative values, margin and basket limit
		local TABLE_VALUE = 0.75 * 2.5 * 100 + 0.20 * 1.5 * 300 + 0.04 * 600

		it("needs the disenchant margin on top of the minimum profit", function()
			db.minProfit, db.minPercent = 1, 0
			db.deMinProfit = 1
			assert.equal(20, db.deMargin) -- the default
			assert.is_true(T.Worth(100, 90))         -- 11%: enough for a vendor find
			assert.is_false(T.Worth(100, 90, nil, "de")) -- not for a disenchant find
			assert.is_true(T.Worth(120, 100, nil, "de")) -- 20%
			assert.is_false(T.Shown({ id = 5000, mode = "de", price = 90, vendor = 100 }))
			assert.is_true(T.Shown({ id = 5000, mode = "vendor", price = 90, vendor = 100 }))
			db.deMargin = 0
			assert.is_true(T.Worth(100, 90, nil, "de"))
		end)

		it("values materials at the lower of their low and usual price", function()
			local pk = ns.PlainKey(DUST)
			local today = math.floor(os.time() / 86400)
			db.prices[pk] = { [today - 2] = 60, [today - 1] = 60, [today] = 100 } -- usual: 60, low: 100
			T.ClearCache()
			local expected = (0.75 * 2.5 * 60 + 0.20 * 1.5 * 300 + 0.04 * 600) * 0.95
			assert.near(expected, ns.DisenchantValue(5000), 0.01)
		end)

		it("holds disenchant finds at 5 in the basket until 10 own disenchants", function()
			db.deBasket = { [5000] = 3 }
			local left, held, own = ns.DeCapLeft(5000)
			assert.equal(2, left)
			assert.equal(3, held)
			assert.equal(0, own)
			assert.equal(5, ns.DePlanned(5000, 7))
			local d = { id = 5000, mode = "de", name = "Test Bracers" }
			assert.is_nil(ns.DeCapStop(d, 2))
			assert.is_string(ns.DeCapStop(d, 3))
			assert.is_nil(ns.DeCapStop({ id = 5000, mode = "vendor" }, 3))
			-- a bid still waiting for its confirmation counts
			ns.pendingBuys[77] = { id = 5000, qty = 2, mode = "de", at = 0 }
			assert.is_string(ns.DeCapStop(d, 1))
			ns.pendingBuys[77] = nil
			-- the column shows what may still be bought
			assert.equal("2/7×", ns.CountText({ id = 5000, mode = "de", count = 7 }))
			assert.equal("7×", ns.CountText({ id = 5000, mode = "vendor", count = 7 }))
			-- 10 disenchants of its kind lift the limit
			for _ = 1, 10 do T.AddLearned("b2:4:18", { [DUST] = 2 }) end
			assert.is_nil(ns.DeCapLeft(5000))
			assert.is_nil(ns.DeCapStop(d, 50))
			assert.equal(53, ns.DePlanned(5000, 50))
		end)

		it("counts materials beyond the market's depth for less, down to half", function()
			-- 10 of each material listed at its low; 16 items give 30 dust: 3 times the depth
			local expected = (0.5 * 0.75 * 2.5 * 100 + 0.20 * 1.5 * 300 + 0.04 * 600) * 0.95
			assert.near(expected, ns.DisenchantValue(5000, nil, 16), 0.01)
			-- 8 items give 15 dust: 1.5 times the depth, 87.5%
			expected = (0.875 * 0.75 * 2.5 * 100 + 0.20 * 1.5 * 300 + 0.04 * 600) * 0.95
			assert.near(expected, ns.DisenchantValue(5000, nil, 8), 0.01)
			-- within the depth: the full value
			assert.near(TABLE_VALUE * 0.95, ns.DisenchantValue(5000, nil, 4), 0.01)
		end)

		it("counts the sell rate as deposits of relisting, not in the price", function()
			env.items[DUST] = { name = "Strange Dust", sell = 10, classID = 7 } -- deposit 3 per unit (24 h)
			local dust = 0.75 * 2.5
			local rate
			ns.SellRate = function(id) return id == DUST and rate or nil end
			rate = 0.5 -- two posts per sale: one deposit lost
			T.ClearCache()
			assert.near(TABLE_VALUE * 0.95 - dust * 3, ns.DisenchantValue(5000), 0.01)
			rate = 1 -- everything sells: no deposit lost, full price
			T.ClearCache()
			assert.near(TABLE_VALUE * 0.95, ns.DisenchantValue(5000), 0.01)
			rate = 0.1 -- floored at 30%: 1/0.3 - 1 deposits
			T.ClearCache()
			assert.near(TABLE_VALUE * 0.95 - dust * 3 * (1 / 0.3 - 1), ns.DisenchantValue(5000), 0.01)
		end)

		it("measures the market depth up to the usual price", function()
			local a = { { 100, 10 }, { 120, 10 }, { 150, 5 }, { 200, 50 }, { 105, 5, true } }
			assert.equal(25, ns.ListingDepth(a, 100, 150)) -- your own 5 left out
			assert.equal(10, ns.ListingDepth(a, 100))      -- no usual price: up to 10% above the low
			assert.equal(10, ns.ListingDepth(a, 100, 90))  -- usual below the low: the same
			ns.deMatKeys[ns.PlainKey(DUST)] = true
			local pk = ns.PlainKey(DUST)
			local today = math.floor(os.time() / 86400)
			db.prices[pk] = { [today - 2] = 150, [today - 1] = 150 }
			ns.RecordListing(DUST, a)
			assert.equal(25, ns.LowDepth(pk))
		end)

		it("takes the deposits of auctions that expire off the value", function()
			env.items[DUST] = { name = "Strange Dust", sell = 10, classID = 7 } -- deposit 3 per unit (24 h)
			local dust = 0.75 * 2.5
			assert.near(TABLE_VALUE * 0.95 - dust * 3, ns.DisenchantValue(5000), 0.01)
		end)

		it("gives the table less weight once its kind has results of its own", function()
			for _ = 1, 3 do T.AddLearned("i5000", { [DUST] = 2 }) end
			for _ = 1, 5 do T.AddLearned("b2:4:18", { [DUST] = 2 }) end
			assert.near((3 * 200 + 5 * TABLE_VALUE) / 8 * 0.95, ns.DisenchantValue(5000), 0.01)
		end)

		local function Sum(b)
			return (b.table + b.own + b.usual + b.sold + b.depth) * 0.95 + b.deposit
		end

		it("breaks the value into steps that add up to it", function()
			-- every step at once: usual below the low, own sold price, sell rate, deposit, depth, own results
			local pk = ns.PlainKey(DUST)
			local today = math.floor(os.time() / 86400)
			db.prices[pk] = { [today - 2] = 80, [today - 1] = 80, [today] = 100 }
			ns.SoldPrice = function(id) return id == GMAGIC and 250 or nil end
			ns.SellRate = function(id) return id == GMAGIC and 0.5 or nil end
			env.items[DUST] = { name = "Strange Dust", sell = 10, classID = 7 }
			for _ = 1, 3 do T.AddLearned("i5000", { [DUST] = 2 }) end
			T.ClearCache()
			local b = ns.DeBreakdown(5000, nil, 16)
			assert.near(ns.DisenchantValue(5000, nil, 16), b.net, 0.001)
			assert.near(b.net, Sum(b), 0.001)
			assert.equal(3, b.n)
			assert.equal(10, b.w)
			assert.equal(16, b.planned)
			-- the table at the low: 1.875 dust at 100, 0.3 essence at 300, 0.04 shards at 600
			assert.near(1.875 * 100 + 0.3 * 300 + 0.04 * 600, b.table, 0.001)
			assert.is_nil(b.rate) -- the sell rate counts in the deposits (relisting)
			for _, k in ipairs({ "usual", "sold", "depth", "cut", "deposit" }) do
				assert.is_true(b[k] < 0, k)
			end
			-- dust: usual price 80 below the low of 100, for the blended units
			local dust = (1.875 * 10 + 2 * 3) / 13
			assert.near(dust * -20, b.usual, 0.001)
			assert.near(-(Sum(b) - b.deposit) / 0.95 * 0.05, b.cut, 0.001)
		end)

		it("shows nothing to deduct with plain table prices", function()
			local b = ns.DeBreakdown(5000)
			assert.near(ns.DisenchantValue(5000), b.net, 0.001)
			assert.near(TABLE_VALUE, b.table, 0.001)
			for _, k in ipairs({ "own", "usual", "sold", "depth", "deposit" }) do assert.equal(0, b[k], k) end
			assert.is_nil(b.n)
		end)

		it("writes the breakdown into the tooltip", function()
			local lines = {}
			local tt = {
				AddLine = function(_, text) lines[#lines + 1] = text end,
				AddDoubleLine = function(_, left, right) lines[#lines + 1] = left .. " = " .. right end,
			}
			ns.AddDeBreakdown(tt, { id = 5000, mode = "de", price = 300, count = 1 })
			local text = table.concat(lines, "\n")
			assert.truthy(text:find("Disenchant table at the current low", 1, true) or text:find("Materials at the current low", 1, true))
			assert.truthy(text:find("Auction house cut (5%)", 1, true))
			assert.truthy(text:find("Margin (minimum 20%)", 1, true))
			assert.falsy(text:find("Deposits until", 1, true)) -- steps that change nothing are left out
		end)

		it("uses the item level, not the required level", function()
			-- no level requirement, item level 30: soul dust row, not strange dust
			env.items[5005] = { name = "Test Boots", quality = 2, ilvl = 30, minLevel = 1, classID = 4 }
			ns.RecordListing(11083, { { 400, 10 } }) -- Soul Dust
			ns.RecordListing(11082, { { 900, 10 } }) -- Greater Astral Essence
			ns.RecordListing(11084, { { 1500, 10 } }) -- Large Glimmering Shard
			T.ClearCache()
			local expected = (0.75 * 1.5 * 400 + 0.20 * 1.5 * 900 + 0.04 * 1500) * 0.95
			assert.near(expected, ns.DisenchantValue(5005), 0.01)
		end)

		it("values green armor of item level 41-50 by recorded disenchants, weapons by the formula", function()
			ns.RecordListing(11137, { { 100, 1000 } }) -- Vision Dust
			ns.RecordListing(11174, { { 300, 1000 } }) -- Lesser Nether Essence
			ns.RecordListing(11177, { { 600, 1000 } }) -- Small Radiant Shard
			ns.RecordListing(11176, { { 200, 1000 } }) -- Dream Dust
			ns.RecordListing(11175, { { 500, 1000 } }) -- Greater Nether Essence
			ns.RecordListing(11178, { { 900, 1000 } }) -- Large Radiant Shard
			T.ClearCache()
			env.items[5010] = { name = "Test Shoulders", quality = 2, ilvl = 43, minLevel = 38, classID = 4 }
			env.items[5011] = { name = "Test Helm", quality = 2, ilvl = 46, minLevel = 41, classID = 4 }
			env.items[5012] = { name = "Test Axe", quality = 2, ilvl = 43, minLevel = 38, classID = 2 }
			assert.near((2.65 * 100 + 0.237 * 300 + 0.064 * 600) * 0.95, ns.DisenchantValue(5010), 0.01)
			assert.near((1.16 * 200 + 0.30 * 500 + 0.043 * 900) * 0.95, ns.DisenchantValue(5011), 0.01)
			assert.near((0.20 * 3.5 * 100 + 0.75 * 1.5 * 300 + 0.04 * 600) * 0.95, ns.DisenchantValue(5012), 0.01)
		end)

		it("values low blue items with a small glimmering shard", function()
			env.items[5006] = { name = "Test Ring", quality = 3, ilvl = 12, minLevel = 7, classID = 4 }
			assert.near(600 * 0.95, ns.DisenchantValue(5006), 0.01)
		end)

		it("follows new material prices without a full scan", function()
			local before = ns.DisenchantValue(5000)
			ns.RecordListing(DUST, { { 200, 10 } }) -- a check finds dust at twice the price
			local after = ns.DisenchantValue(5000)
			assert.near(before + 0.75 * 2.5 * 100 * 0.95, after, 0.01)
		end)

		it("reads the item ID from links", function()
			assert.equal(5000, T.ItemID("|cff1eff00|Hitem:5000::::::::|h[Test Bracers]|h|r"))
			assert.equal(42, T.ItemID(42))
			assert.is_nil(T.ItemID(nil))
		end)
	end)

	describe("own auctions", function()
		local S
		before_each(function()
			S = ns.salesTest
			env.items[2589] = { name = "Linen Cloth" }
		end)

		it("counts sales and expiries from the mailbox once", function()
			S.OnPost({ id = 2589 }, 20, 100)
			S.OnPost({ id = 2589 }, 20, 110)
			S.OnPost({ id = 2589 }, 20, 120)
			env.mails = {
				{ subject = "Auction successful: Linen Cloth", money = 1900, days = 29.9, invoice = { "seller", "Linen Cloth", "Buyer", 2000, 0, 0, 0, 0, 0, 0, 20 } },
			}
			S.ScanMail()
			S.ScanMail() -- the same mail again: not counted twice
			assert.equal(100, ns.SoldPrice(2589))
			assert.is_nil(ns.SellRate(2589)) -- only one ended so far
			env.mails[2] = { subject = "Auction expired: Linen Cloth", money = 0, days = 29.5 }
			env.mails[3] = { subject = "Auction expired: Linen Cloth", money = 0, days = 29.4 }
			S.ScanMail()
			assert.near(1 / 3, ns.SellRate(2589), 0.001)
		end)
		it("records units sold per day and averages them over the last 7 days", function()
			local now = os.time()
			local day = math.floor(now / 86400)
			S.OnPost({ id = 2589 }, 20, 100)
			S.OnPost({ id = 2589 }, 20, 100)
			S.Sold("Linen Cloth", 100, now, 10)
			S.Sold("Linen Cloth", 100, now + 86400, 5)
			assert.equal(10, db.sales[2589].days[day])
			assert.equal(5, db.sales[2589].days[day + 1])
			assert.is_nil(ns.SoldPerDay(2589, now + 86400))         -- 2 days: too early
			assert.near(5, ns.SoldPerDay(2589, now + 2 * 86400), 0.001) -- 15 units over 3 days
			assert.near(15 / 7, ns.SoldPerDay(2589, now + 6 * 86400), 0.001)
			assert.equal(0, ns.SoldPerDay(2589, now + 20 * 86400))   -- nothing in the last 7 days
			assert.is_nil(ns.SoldPerDay(4242, now))
			-- the sale mails carry the units
			env.mails = {
				{ subject = "Auction successful: Linen Cloth", money = 1900, days = 29.9, invoice = { "seller", "Linen Cloth", "Buyer", 2000, 0, 0, 0, 0, 0, 0, 20 } },
			}
			S.OnPost({ id = 2589 }, 20, 100)
			S.ScanMail()
			local total = 0
			for _, n in pairs(db.sales[2589].days) do total = total + n end
			assert.equal(35, total)
			-- days older than 30 are dropped
			db.sales[2589].days[day - 40] = 3
			S.Purge()
			assert.is_nil(db.sales[2589].days[day - 40])
			assert.equal(5, db.sales[2589].days[day + 1])
		end)

		it("counts multiple identical sales/expiries within 600s and handles buyout fallback and older mails", function()
			S.OnPost({ id = 2589 }, 10, 0) -- unit <= 0 rejected as nil
			assert.is_nil(db.open[#db.open].unit)
			S.OnPost({ id = 2589 }, 10, 100)
			S.OnPost({ id = 2589 }, 10, 100)
			env.mails = {
				{ subject = "Auction successful: Linen Cloth", money = 1900, days = 29.9,
					invoice = { "seller", "Linen Cloth", "Buyer1", 0, 2000, 0, 0, 0, 0, 0, 10 } },
				{ subject = "Auction successful: Linen Cloth", money = 1900, days = 29.9,
					invoice = { "seller", "Linen Cloth", "Buyer2", 0, 2000, 0, 0, 0, 0, 0, 10 } },
				{ subject = "Auction successful: Linen Cloth", money = 950, days = 29.0,
					invoice = { "seller", "Linen Cloth", "OlderBuyer", 1000, 0, 0, 0, 0, 0, 0, 10 } },
			}
			S.ScanMail()
			S.ScanMail() -- rescan must not double-count
			assert.equal(3, db.sales[2589].sold)
			-- newer sale (200c/unit at days=29.9) must not be overwritten by older mail (100c/unit at days=29.0)
			assert.equal(200, ns.SoldPrice(2589))
		end)
	end)

	describe("RecordListing and DB scrubbing", function()
		it("coerces ItemKey tables to string keys and scrubs corrupted/stale entries on load", function()
			local key = { itemID = 5000, itemLevel = 18, itemSuffix = 0, battlePetSpeciesID = 0 }
			ns.RecordListing(key, { { 250, 5 } })
			assert.equal(250, ns.LowValue("5000:18:0:0"))
			assert.is_nil(db.lows[key])

			local now = os.time()
			local oldDay = math.floor(now / 86400) - 20
			db.prices[key] = { [oldDay] = 100 }
			db.prices["table: 0xdeadbeef"] = { [math.floor(now / 86400)] = 100 }
			db.prices["stale:0:0:0"] = { [oldDay] = 100 }
			db.lows[key] = { 100, now }
			db.lows["old:0:0:0"] = { 100, now - 4 * 86400 }
			db.hot = { [1] = { last = now - 31 * 86400, profit = 100 }, [2] = { last = now - 5 * 86400, profit = 100 } }
			db.marketHistory = { ["table: 0x1234"] = { days = {}, scans = 1, lastDay = 20000 } }
			T.Init()
			assert.is_nil(db.prices[key])
			assert.is_nil(db.prices["table: 0xdeadbeef"])
			assert.is_nil(db.prices["stale:0:0:0"])
			assert.is_nil(db.lows[key])
			assert.is_nil(db.lows["old:0:0:0"])
			assert.is_nil(db.hot[1])
			assert.is_not_nil(db.hot[2])
			assert.is_nil(db.marketHistory["table: 0x1234"])
		end)
	end)

	describe("commodity quote validation and scan scoping", function()
		it("enforces minPercent and minSlot in COMMODITY_PRICE_UPDATED and guards nil deal", function()
			local buy = T.Buy()
			buy.state, buy.deal, buy.qty = "quoting", nil, 1
			T.handlers.COMMODITY_PRICE_UPDATED(0, 100)
			assert.is_nil(buy.state)

			db.minProfit, db.minPercent, db.minSlot = 10, 50, 0
			local deal = { k = "5000:0:0:0", id = 5000, vendor = 100, mode = "vendor", name = "Test" }
			buy.state, buy.deal, buy.qty = "quoting", deal, 2
			-- unit = 80, gain = 20 (25% < 50% minPercent): rejected
			T.handlers.COMMODITY_PRICE_UPDATED(0, 160)
			assert.is_nil(buy.state)

			db.minPercent, db.minSlot = 0, 500
			buy.state, buy.deal, buy.qty = "quoting", deal, 2
			-- total gain = 2 * 100 - 100 = 100 < 500 minSlot: rejected
			T.handlers.COMMODITY_PRICE_UPDATED(0, 100)
			assert.is_nil(buy.state)
		end)

		it("StartScan/FinishScan only clears stale deals of the scanned tab family", function()
			T.handlers.AUCTION_HOUSE_SHOW()
			T.AddDeal({ k = "vendor1", id = 5000, mode = "vendor", price = 10, vendor = 100, profit = 90 })
			T.AddDeal({ k = "de1", id = 5001, mode = "de", price = 10, vendor = 100, profit = 90 })
			db.tab = "de"
			-- material prices fresh: the disenchant scan starts at once (no material check first)
			for _, id in ipairs(ns.StaleMats()) do ns.matSearched[id] = 0 end
			T.StartScan()
			T.FinishScan()
			local foundVendor, foundDe = false, false
			for _, d in ipairs(T.Deals()) do
				if d.k == "vendor1" then foundVendor = true end
				if d.k == "de1" then foundDe = true end
			end
			assert.is_true(foundVendor)
			assert.is_false(foundDe)
		end)
	end)

	describe("Export JSON and Trade mail safety", function()
		it("formats integers above 2^31 without overflow", function()
			local ens = wow.Load("VendorFloor", { "Locales.lua", "Export.lua" })
			assert.equal("3000000000", ens.JsonEncode(3000000000))
			assert.equal("1234567890123", ens.JsonEncode(1234567890123))
		end)

		it("rejects C.O.D., empty, and non-buyer mails and counts only general bag slots", function()
			local tns, tenv = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua", "Trade.lua" }, function(e)
				e.VendorFloorDB = {}
				e.Enum = e.Enum or {}
				rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
				e.C_Container = {
					GetContainerNumFreeSlots = function(bag)
						if bag == 5 then return 20, 2048 end -- reagent bag: non-zero family
						return bag == 0 and 3 or 0, 0
					end,
				}
				e.GetInboxHeaderInfo = function(i)
					local m = e.mails[i]
					return nil, nil, "Sender", m.subject, m.money or 0, m.cod or 0, 29, m.hasItem
				end
			end)
			tns.test.Init()
			tenv.mails = {
				{ subject = "Buyer", cod = 0, hasItem = 1, invoice = { "buyer" } },
				{ subject = "COD", cod = 500, hasItem = 1, invoice = { "buyer" } },
				{ subject = "Expired", cod = 0, hasItem = 1, invoice = nil },
				{ subject = "Empty", cod = 0, hasItem = 0, invoice = { "buyer" } },
				{ subject = "Seller", cod = 0, hasItem = 1, invoice = { "seller" } },
			}
			assert.is_true(tns.tradeTest.IsPurchase(1))
			assert.is_false(tns.tradeTest.IsPurchase(2))
			assert.is_false(tns.tradeTest.IsPurchase(3))
			assert.is_false(tns.tradeTest.IsPurchase(4))
			assert.is_false(tns.tradeTest.IsPurchase(5))
			assert.equal(3, tns.tradeTest.FreeSlots())
			-- ForgetPurchases nil guard
			tns.db = nil
			assert.has_no.errors(function() tns.ForgetPurchases() end)
		end)

		it("collects confirmed mails at 0.05s event-driven pace instead of waiting 0.4s", function()
			local inbox = {
				{ cod = 0, hasItem = 1, invoice = "buyer", items = { [1] = { id = 5000, count = 2 } } },
				{ cod = 0, hasItem = 1, invoice = "buyer", items = { [1] = { id = 5001, count = 3 } } },
				{ cod = 0, hasItem = nil, invoice = "seller", items = {} },
			}
			local takenCalls = {}
			local tns, tenv = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua", "Trade.lua" }, function(e)
				e.VendorFloorDB = {}
				e.Enum = e.Enum or {}
				rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
				e.C_Container = {
					GetContainerNumFreeSlots = function(bag) return bag == 0 and 10 or 0, 0 end,
				}
				e.GetInboxNumItems = function() return #inbox end
				e.GetInboxHeaderInfo = function(i)
					local m = inbox[i]
					return nil, nil, "AH", "Won", 0, m.cod, 29, m.hasItem
				end
				e.GetInboxInvoiceInfo = function(i) return inbox[i].invoice end
				e.GetInboxItem = function(i, a)
					local it = inbox[i] and inbox[i].items[a]
					if it then return "Item", it.id, nil, it.count end
				end
				e.TakeInboxItem = function(i, a)
					takenCalls[#takenCalls + 1] = { i = i, a = a, t = e.now }
					table.remove(inbox, i)
				end
			end)
			tns.test.Init()
			tns.db.bought[5000] = { units = 2, cost = 100 }
			tns.db.debought = { [5001] = 3 }
			tenv.now = 10

			-- First take fires immediately on click
			tns.tradeTest.StartCollecting()
			assert.equal(1, #takenCalls)
			assert.equal(2, takenCalls[1].i)

			-- Confirmation shortens wait to 0.05s from sentAt (well below old 0.4s interval)
			assert.is_true(tns.tradeTest.ConfirmPendingTake())
			assert.is_nil(tns.db.debought[5001])
			tenv.now = 10.06
			tns.tradeTest.StepCollect()
			assert.equal(2, #takenCalls)
			assert.equal(1, takenCalls[2].i)

			assert.is_true(tns.tradeTest.ConfirmPendingTake())
			tenv.now = 10.12
			tns.tradeTest.StepCollect()
			assert.is_false(tns.tradeTest.IsCollecting())
			assert.equal(5, tns.tradeTest.Taken())
		end)

		it("keeps the bought mark when new mail shifts the indices before a take is confirmed", function()
			local inbox = {
				{ cod = 0, hasItem = 1, invoice = "buyer", items = { [1] = { id = 6000, count = 1 } } },
				{ cod = 0, hasItem = 1, invoice = "buyer", items = { [1] = { id = 6000, count = 1 } } },
			}
			local takes = 0
			local tns, tenv = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua", "Trade.lua" }, function(e)
				e.VendorFloorDB = {}
				e.Enum = e.Enum or {}
				rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
				e.C_Container = {
					GetContainerNumFreeSlots = function(bag) return bag == 0 and 10 or 0, 0 end,
				}
				e.GetInboxNumItems = function() return #inbox end
				e.GetInboxHeaderInfo = function(i)
					local m = inbox[i]
					return nil, nil, "AH", "Won", 0, m.cod, 29, m.hasItem
				end
				e.GetInboxInvoiceInfo = function(i) return inbox[i].invoice end
				e.GetInboxItem = function(i, a)
					local it = inbox[i] and inbox[i].items[a]
					if it then return "Item", it.id, nil, it.count end
				end
				e.TakeInboxItem = function() takes = takes + 1 end -- the server has not answered yet
			end)
			tns.test.Init()
			tns.db.debought = { [6000] = 2 }
			tenv.now = 10
			tns.tradeTest.StartCollecting()
			assert.equal(1, takes)
			-- a new mail arrives at the top: the mail that was taken from moves down one index
			table.insert(inbox, 1, { cod = 0, hasItem = 1, invoice = "buyer", items = { [1] = { id = 7000, count = 4 } } })
			assert.is_false(tns.tradeTest.ConfirmPendingTake())
			assert.equal(2, tns.db.debought[6000])
			assert.equal(0, tns.tradeTest.Taken())
			-- the server answers: that mail is gone
			table.remove(inbox, 3)
			assert.is_true(tns.tradeTest.ConfirmPendingTake())
			assert.equal(1, tns.db.debought[6000])
			assert.equal(1, tns.tradeTest.Taken())
		end)
	end)

	describe("event-driven scan, check, and craft query pacing", function()
		it("flushes browse and check queries immediately when ready and on THROTTLED_MESSAGE_SYSTEM_READY", function()
			local AH = env.C_AuctionHouse
			local ready = false
			local sentBrowse, sentMore, sentSearch = 0, 0, {}
			AH.IsThrottledMessageSystemReady = function() return ready end
			AH.SendBrowseQuery = function() sentBrowse = sentBrowse + 1 end
			AH.RequestMoreBrowseResults = function() sentMore = sentMore + 1 end
			AH.HasFullBrowseResults = function() return false end
			AH.GetBrowseResults = function() return {} end
			AH.SendSearchQuery = function(key) sentSearch[#sentSearch + 1] = key.itemID end
			AH.GetNumItemSearchResults = function() return 0 end

			T.handlers.AUCTION_HOUSE_SHOW()
			-- Browse query defers while throttle is busy, then fires immediately when system becomes ready
			T.StartScan()
			assert.equal(0, sentBrowse)
			ready = true
			T.handlers.AUCTION_HOUSE_THROTTLED_MESSAGE_SYSTEM_READY()
			assert.equal(1, sentBrowse)

			-- Browse page requests next page immediately without waiting for Tick()
			T.handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
			assert.equal(1, sentMore)

			-- Dropped message defers retry rather than synchronously looping
			T.handlers.AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED()
			assert.equal(1, sentMore)
			T.handlers.AUCTION_HOUSE_THROTTLED_MESSAGE_SYSTEM_READY()
			assert.equal(2, sentMore)

			-- Watchlist checks pipeline directly from FinishCheck -> PumpCheck without Tick()
			T.FinishScan()
			db.wishlist = { [5000] = { max = 500 }, [5001] = { max = 500 } }
			assert.is_true(ns.StartWish())
			assert.equal(1, #sentSearch)
			local firstID = sentSearch[1]
			T.handlers.ITEM_SEARCH_RESULTS_UPDATED({ itemID = firstID })
			assert.equal(2, #sentSearch)
			assert.not_equal(firstID, sentSearch[2])
		end)

		it("advances craft price checks immediately on search result events", function()
			local AH = env.C_AuctionHouse
			local sent = {}
			AH.IsThrottledMessageSystemReady = function() return true end
			AH.SendSearchQuery = function(key) sent[#sent + 1] = key.itemID end
			AH.GetNumCommoditySearchResults = function(id) return id == DUST and 1 or 0 end
			AH.GetCommoditySearchResultInfo = function() return { unitPrice = 120, quantity = 5, numOwnerItems = 0 } end
			AH.GetNumItemSearchResults = function() return 0 end

			env.UnitName = function() return "Tester" end
			env.GetRealmName = function() return "Forever" end
			db.recipes = { ["Tester-Forever"] = { Enchanting = { list = { { out = GMAGIC, r = { { DUST, 2 } } } } } } }

			T.handlers.AUCTION_HOUSE_SHOW()
			assert.is_true(T.StartCraftScan())
			assert.equal(1, #sent)
			local firstID = sent[1]
			T.handlers.COMMODITY_SEARCH_RESULTS_UPDATED(firstID)
			assert.equal(2, #sent)
			T.handlers.COMMODITY_SEARCH_RESULTS_UPDATED(sent[2])
			assert.falsy(T.Craft().active)
			assert.equal(120, ns.LowValue(ns.PlainKey(DUST)))
		end)

		it("the find alert stays off for watchlist finds when the watchlist alert is off", function()
			local alerts = 0
			env.PlaySound = function() alerts = alerts + 1 end
			env.FlashClientIcon = function() alerts = alerts + 1 end
			env.now = 100
			db.sound, db.flash, db.wishSound = true, true, false
			env.items[6100] = { name = "Watched Gem", quality = 2, ilvl = 20, minLevel = 1, classID = 7, sell = 10 }
			local AH = env.C_AuctionHouse
			AH.IsThrottledMessageSystemReady = function() return true end
			AH.GetNumItemSearchResults = function() return 1 end
			AH.GetItemSearchResultInfo = function() return { auctionID = 1, buyoutAmount = 50, quantity = 1 } end

			-- watchlist alert off: a watchlist find stays quiet
			T.handlers.AUCTION_HOUSE_SHOW()
			db.wishlist = { [6100] = { max = 100 } }
			assert.is_true(ns.StartWish())
			T.handlers.ITEM_SEARCH_RESULTS_UPDATED({ itemID = 6100 })
			assert.equal(0, alerts)

			-- Vendor find SHOULD trigger Alert
			env.items[6101] = { name = "Cheap Relic", quality = 1, ilvl = 20, minLevel = 1, classID = 0, sell = 500 }
			AH.HasFullBrowseResults = function() return true end
			AH.GetBrowseResults = function()
				return { { itemKey = { itemID = 6101, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 50, totalQuantity = 1 } }
			end
			db.tab, db.minProfit, db.minPercent = "vendor", 10, 0
			T.StartScan()
			T.handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
			T.handlers.ITEM_SEARCH_RESULTS_UPDATED({ itemID = 6101 })
			assert.equal(2, alerts) -- sound + flash
		end)
		it("a watchlist find plays the watchlist alert on the Master channel, with its own minute", function()
			local sounds, flashes = {}, 0
			env.PlaySound = function(kit, channel) sounds[#sounds + 1] = { kit, channel } end
			env.FlashClientIcon = function() flashes = flashes + 1 end
			env.SOUNDKIT = { ALARM_CLOCK_WARNING_3 = 12889, RAID_WARNING = 8959 }
			env.now = 100
			db.sound, db.flash, db.wishSound = false, true, true
			env.items[6100] = { name = "Watched Gem", quality = 2, ilvl = 20, minLevel = 1, classID = 7, sell = 10 }
			local AH = env.C_AuctionHouse
			AH.IsThrottledMessageSystemReady = function() return true end
			AH.GetNumItemSearchResults = function() return 1 end
			AH.GetItemSearchResultInfo = function() return { auctionID = 1, buyoutAmount = 50, quantity = 1 } end
			T.handlers.AUCTION_HOUSE_SHOW()
			db.wishlist = { [6100] = { max = 100 } }
			assert.is_true(ns.StartWish())
			T.handlers.ITEM_SEARCH_RESULTS_UPDATED({ itemID = 6100 })
			assert.equal(1, #sounds)
			assert.equal(12889, sounds[1][1])
			assert.equal("Master", sounds[1][2])
			assert.equal(1, flashes)
			ns.test.Init()
			db = ns.db
		end)
	end)
end)
