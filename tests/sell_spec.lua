local wow = require("tests.helpers.wow")

-- Sell tab (#96): flip purchases per item and the break-even below which an item is held.
describe("Sell tab: flip purchases and break-even (#96)", function()
	local ns, env, db

	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sell.lua" },
			function(e)
				e.VendorFloorDB = {}
				e.Enum = e.Enum or {}
				rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			end)
		ns.test.Init()
		db = ns.db
		env.items[7000] = { name = "Silk Cloth", quality = 1, sell = 150, stack = 200 }
		env.items[7001] = { name = "Iron Ore", quality = 1, sell = 0, stack = 200 }
	end)

	it("keeps each flip purchase per item: units, price paid and market value", function()
		-- 3 units for 9000 worth 28500 after the cut (market value 10000 each)
		ns.RecordBuy(7000, 3, 9000, 28500, "flips")
		ns.RecordBuy(7000, 1, 5000, 9500, "flips")
		local f = db.flipBought[7000]
		assert.equal(4, f.units)
		assert.equal(14000, f.cost)
		assert.equal(38000, f.value)
		local units, paid, mv = ns.FlipHolding(7000)
		assert.equal(4, units)
		assert.equal(3500, paid)
		assert.equal(10000, mv)
		-- the vendor purchases stay apart
		assert.is_nil(db.bought[7000])
		assert.is_nil(ns.FlipHolding(7001))
	end)

	it("a flip breaks even when the price paid and the deposit come back after the cut", function()
		ns.RecordBuy(7000, 4, 14000, 38000, "flips")
		-- 3500 per unit, 400 deposit for 4 units: (14000 + 400) / 4 / 0.95 = 3789.47
		local price, basis = ns.BreakEven(7000, 400, 4)
		assert.equal(3790, price)
		assert.equal("flip", basis)
		assert.is_true(ns.SellHold(3789, price))
		assert.is_false(ns.SellHold(3790, price))
	end)

	it("other items break even at what a vendor pays, plus the deposit", function()
		-- 150 per unit at a vendor, 60 deposit for 2 units: (300 + 60) / 2 / 0.95 = 189.47
		local price, basis = ns.BreakEven(7000, 60, 2)
		assert.equal(190, price)
		assert.equal("vendor", basis)
		-- nothing from a vendor and no deposit: anything sells above it
		assert.equal(0, (ns.BreakEven(7001, 0, 5)))
		assert.equal(2, (ns.BreakEven(7001, 1, 1))) -- 1 / 0.95, rounded up
	end)

	it("an item the merchant refused breaks even at the deposit only (#56)", function()
		db.noVendor = { [7000] = true }
		assert.equal(64, (ns.BreakEven(7000, 60, 1)))
	end)
end)

-- The Sell tab (#96): the items in the bags, their price, the search of the current low and posting.
describe("Sell tab: prices, search and posting (#96)", function()
	local ns, env, db, AH, bags, sent, posts, S

	local function Bag(slot, id, count, extra)
		local info = { itemID = id, stackCount = count, hyperlink = "item:" .. id, iconFileID = 1 }
		for k, v in pairs(extra or {}) do info[k] = v end
		bags[slot] = info
	end

	local function Row(id)
		for _, r in ipairs(ns.SellScan()) do if r.id == id then return r end end
	end

	before_each(function()
		bags, sent, posts = {}, {}, {}
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sell.lua" },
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
		rawset(AH, "GetItemCommodityStatus", function(loc)
			local it = env.items[loc.id]
			return it and (it.stack or 1) > 1 and 2 or 1
		end)
		rawset(AH, "IsSellItemValid", function(loc) return not (bags[loc.slot] and bags[loc.slot].noAH) end)
		rawset(AH, "SendSearchQuery", function(key) sent[#sent + 1] = key end)
		rawset(AH, "IsThrottledMessageSystemReady", function() return true end)
		rawset(AH, "GetItemKeyFromItem", function(loc) return { itemID = loc.id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end)
		rawset(AH, "CalculateCommodityDeposit", function(_, dur, qty) return 10 * dur * qty end)
		rawset(AH, "CalculateItemDeposit", function(_, dur) return 500 * dur end)
		rawset(AH, "GetAvailablePostCount", function() return 999 end)
		rawset(AH, "PostCommodity", function(loc, dur, qty, unit) posts[#posts + 1] = { "commodity", loc, dur, qty, unit } end)
		rawset(AH, "PostItem", function(loc, dur, qty, bid, buyout) posts[#posts + 1] = { "item", loc, dur, qty, bid, buyout } end)
		ns.ahOpen = true
		env.items[7000] = { name = "Silk Cloth", quality = 1, sell = 150, stack = 200 }
		env.items[7001] = { name = "Iron Ore", quality = 1, sell = 0, stack = 200 }
		env.items[7002] = { name = "Bronze Sword", quality = 2, sell = 900, stack = 1, classID = 2 }
		env.items[7003] = { name = "Hearthstone", quality = 1, sell = 0, stack = 1 }
	end)

	-- the search answer of a commodity: { unit price, quantity, own units } per row
	local function Answer(id, list)
		rawset(AH, "GetNumCommoditySearchResults", function() return #list end)
		rawset(AH, "GetCommoditySearchResultInfo", function(_, i)
			local e = list[i]
			return { unitPrice = e[1], quantity = e[2], numOwnerItems = e[3] or 0 }
		end)
		ns.sellTest.OnEvent(nil, "COMMODITY_SEARCH_RESULTS_UPDATED", id)
	end

	it("lists every item the auction house takes, flip purchases first", function()
		Bag(1, 7001, 20)
		Bag(2, 7000, 15)
		Bag(3, 7000, 5)
		Bag(4, 7002, 1)
		Bag(5, 7003, 1, { isBound = true })
		Bag(6, 7002, 1, { hyperlink = "item:7002:other" })
		ns.RecordBuy(7000, 4, 14000, 38000, "flips")
		local rows = ns.SellScan()
		assert.equal(4, #rows)
		assert.equal(7000, rows[1].id) -- the flip first
		assert.equal(20, rows[1].count) -- a commodity: both stacks in one row
		assert.equal(4, rows[1].flip)
		assert.is_true(rows[1].commodity)
		-- the two swords are two items (two links), the bound hearthstone is not listed
		local swords = 0
		for _, r in ipairs(rows) do if r.id == 7002 then swords = swords + 1; assert.is_false(r.commodity) end end
		assert.equal(2, swords)
	end)

	it("posts at the current low by default; an undercut only when set (#119)", function()
		assert.equal("off", ns.SellUndercut())
		assert.equal(10000, ns.PriceAtLow(10000)) -- matched
		assert.equal(9950, ns.PriceAtLow(9950)) -- copper prices (round 14): exactly the low
		db.sellUndercut = 5 -- the old setting is not read: still off
		assert.equal(10000, ns.PriceAtLow(10000))
		db.sellUnder = "step"
		assert.equal(9999, ns.PriceAtLow(10000)) -- one copper below
		assert.equal(9949, ns.PriceAtLow(9950))
		assert.equal(1, ns.PriceAtLow(1)) -- never below one copper
		db.sellUnder = 5
		assert.equal(9500, ns.PriceAtLow(10000))
		assert.equal(47, ns.PriceAtLow(50)) -- copper prices (round 14), no 1 silver minimum
		db.sellUnder = 40
		assert.equal(10, ns.SellUndercut()) -- at most 10%
	end)

	it("a flip: the current low when it pays, else the market value capped above the low", function()
		Bag(1, 7000, 4)
		ns.RecordBuy(7000, 4, 14000, 38000, "flips") -- market value 10000, paid 3500
		db.targets = nil -- the target expired (Targets.lua): the older flip rules
		local r = Row(7000)
		local p = ns.SellPlan(r)
		assert.equal(10000, p.price) -- nothing known about the low: the market value
		assert.equal("market", p.rule)
		S.lows[r.key] = { low = 8000 }
		p = ns.SellPlan(r)
		assert.equal(8000, p.price) -- a live low above the break-even is matched (Ben, Dec 26)
		assert.equal("low", p.rule)
		S.lows[r.key] = { low = 3000 }
		p = ns.SellPlan(r)
		assert.equal(3300, p.price) -- under the break-even: capped 10% above the low, and held
		assert.equal("cap", p.rule)
		assert.is_true(p.hold)
		S.lows[r.key] = { low = 12000 }
		p = ns.SellPlan(r)
		assert.equal(12000, p.price) -- the low above the market value: at the low (matched)
		assert.equal("low", p.rule)
		assert.is_false(p.hold)
	end)

	it("other items: at the current low, the market value when nothing is listed (1a, #119)", function()
		Bag(1, 7001, 10)
		local r = Row(7001)
		assert.is_nil(ns.SellPlan(r).price) -- nothing known: no price, a search first
		db.prices = { [ns.PlainKey(7001)] = { 5000, 5200, 5400 } }
		local p = ns.SellPlan(r)
		assert.equal(5200, p.price)
		assert.equal("market", p.rule)
		db.lows = { [ns.PlainKey(7001)] = { 4800, env.time() } }
		p = ns.SellPlan(r)
		assert.equal(4800, p.price) -- the last scanned low
		assert.is_true(p.lowOld)
		S.lows[r.key] = { low = 6000 }
		p = ns.SellPlan(r)
		assert.equal(6000, p.price) -- the searched low counts over the scanned one
		assert.is_false(p.lowOld)
	end)

	it("holds below the break-even and says why, in red", function()
		Bag(1, 7000, 4)
		-- paid 3500 a unit, market value 4000: 80% of it (3200) lies below the break-even
		ns.RecordBuy(7000, 4, 14000, 15200, "flips")
		db.targets = nil -- the target expired (Targets.lua): the older flip rules
		local r = Row(7000)
		S.lows[r.key] = { low = 3000 }
		local p = ns.SellPlan(r)
		assert.equal(3300, p.price) -- 10% above the low
		-- (3500 x 4 + the estimated deposit of the Sell tab's duration) / 4 / 0.95, in whole copper up;
		-- round 18: the deposit counts before the search too (it was 0 until the game gave it)
		assert.equal(ns.BreakEven(7000, r.plan.deposit, 4), p.breakEven)
		assert.is_true(r.plan.deposit > 0)
		assert.equal(3685, ns.BreakEven(7000, 0, 4)) -- 3500 / 0.95 without a deposit
		assert.is_true(p.hold)
		assert.truthy(ns.SellHoldText(p):find("price paid, deposit and cut", 1, true))
		local _, price = ns.SellColumns(r)
		assert.truthy(price:find("below cost", 1, true))
		S.sel = r
		local text, enabled = ns.SellActionState()
		-- round 22: the held row's button goes on to the next item (SellPost itself still refuses)
		assert.equal("Hold · next", text)
		assert.is_true(enabled)
		assert.is_false(ns.SellPost(r))
		assert.equal(0, #posts)
	end)

	it("your price is kept per item and posts even below the break-even (4a)", function()
		Bag(1, 7000, 4)
		ns.RecordBuy(7000, 4, 14000, 38000, "flips")
		db.targets = nil -- the target expired (Targets.lua): the older flip rules
		local r = Row(7000)
		S.lows[r.key] = { low = 3000 }
		ns.SellSetPrice(7000, 3050)
		local p = ns.SellPlan(r)
		assert.equal(3050, p.price) -- copper prices (round 14)
		assert.equal("yours", p.rule)
		assert.equal(3300, p.suggested)
		assert.is_true(p.hold)
		assert.is_true(ns.SellPost(r))
		assert.equal(1, #posts)
		ns.sellTest.OnEvent(nil, "AUCTION_HOUSE_AUCTION_CREATED", 1)
		ns.SellSetPrice(7000, nil)
		S.lows[r.key] = { low = 3000 } -- the post cleared the low: searched again
		assert.equal("cap", ns.SellPlan(r).rule)
	end)

	it("a click searches the current low and reads the auctions of other players", function()
		Bag(1, 7001, 10)
		local r = Row(7001)
		local fr = { sell = r }
		ns.SellClick(fr, "LeftButton")
		assert.equal(r, S.sel)
		assert.equal(1, #sent)
		assert.equal(7001, sent[1].itemID)
		assert.equal(100, r.deposit) -- 10 × 2 h (1, the default) × 10 units
		assert.equal("Searching …", (ns.SellActionState())) -- the button waits for the answer
		Answer(7001, { { 4000, 5, 5 }, { 4500, 20 }, { 5000, 10 } })
		assert.is_nil(S.search)
		local s = S.lows[r.key]
		assert.equal(4500, s.low) -- your own auction at 4000 is not the low
		assert.equal(4000, s.ownLow)
		assert.equal(30, s.units)
		local p = ns.SellPlan(r)
		assert.equal(4500, p.price)
		local text, enabled = ns.SellActionState()
		-- round 8: everything goes up in one post
		assert.truthy(text:find("^Post 10× at"))
		assert.is_true(enabled)
	end)

	it("the tooltip shows what you sell per day and what others list near the low (#87)", function()
		Bag(1, 7001, 10)
		local r = Row(7001)
		ns.SellClick({ sell = r }, "LeftButton")
		-- no market value: near the low means up to 10% above it (4500 → 4950)
		Answer(7001, { { 4000, 5, 5 }, { 4500, 20 }, { 4900, 7 }, { 5000, 10 } })
		assert.equal(27, S.lows[r.key].near)
		local lines = {}
		local tt = {
			AddLine = function(_, text) lines[#lines + 1] = text end,
			AddDoubleLine = function(_, a, b) lines[#lines + 1] = a .. " = " .. b end,
		}
		local function Has(text)
			for _, l in ipairs(lines) do if l == text then return true end end
			return false
		end
		ns.SellTip(tt, r)
		assert.is_true(Has("You sell per day = not known yet (3 days of sales needed)"))
		assert.is_true(Has("Listed near the low by others = 27"))
		ns.SoldPerDay = function(id) return id == 7001 and 4.26 or nil end
		lines = {}
		ns.SellTip(tt, r)
		assert.is_true(Has("You sell per day = about 4.3"))
		-- before a search nothing is listed near the low
		S.lows[r.key] = nil
		lines = {}
		ns.SellTip(tt, r)
		for _, l in ipairs(lines) do assert.is_nil(l:find("Listed near the low", 1, true)) end
	end)

	it("does not search while VendorFloor is busy or the auction house is closed", function()
		Bag(1, 7001, 10)
		local r = Row(7001)
		ns.ahOpen = false
		assert.is_false(ns.SellSearch(r))
		ns.ahOpen = true
		ns.buy.state = "verifying"
		assert.is_false(ns.SellSearch(r))
		assert.equal(0, #sent)
	end)

	it("posts all units of a commodity in one post, an item one at a time, only on the click", function()
		Bag(1, 7001, 10)
		Bag(2, 7001, 5)
		Bag(3, 7002, 1)
		local r = Row(7001)
		S.lows[r.key] = { low = 4500 }
		assert.equal(0, #posts) -- nothing posts on its own
		S.sel = r
		ns.SellAction()
		assert.equal(1, #posts)
		assert.same({ "commodity", posts[1][2], 1, 15, 4500 }, posts[1]) -- 2 h by default
		-- one post at a time
		assert.is_false(ns.SellPost(r))
		ns.sellTest.OnEvent(nil, "AUCTION_HOUSE_AUCTION_CREATED", 1)
		assert.is_nil(S.posting)
		assert.is_nil(S.lows[r.key]) -- your auction is the new low: search again
		S.search = nil -- "Post next" searches the next row: as if answered
		local sword = Row(7002)
		S.lows[sword.key] = { low = 20000 }
		db.sellDuration = 3
		assert.is_true(ns.SellPost(sword))
		assert.same({ "item", posts[2][2], 3, 1, nil, 20000 }, posts[2])
	end)

	it("asks before posting when the auction house warns about the price", function()
		Bag(1, 7001, 10)
		local r = Row(7001)
		S.lows[r.key] = { low = 4500 }
		local asked, confirmed
		env.LibStub = function() return { Confirm = function(_, _, o) asked = o end } end
		rawset(AH, "ConfirmPostCommodity", function(_, _, qty, unit) confirmed = { qty, unit } end)
		assert.is_true(ns.SellPost(r))
		ns.sellTest.OnEvent(nil, "AUCTION_HOUSE_POST_WARNING")
		assert.truthy(asked)
		assert.is_nil(confirmed)
		asked.onAccept()
		assert.same({ 10, 4500 }, confirmed)
	end)
end)

-- Sell tab (#96, 5a): flip sales from the auction mail go into the Market Flips totals only.
describe("Sell tab: flip sales in the Market Flips totals (#96)", function()
	local ns, env, db, S

	local function SaleMail(name, bid, count)
		return { subject = "Auction successful: " .. name, money = bid, days = 29.9,
			invoice = { "seller", name, "Buyer", bid, 0, 0, 0, 0, 0, 0, count } }
	end

	before_each(function()
		ns, env = wow.Load("VendorFloor",
			{ "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sales.lua", "Sell.lua" },
			function(e)
				e.VendorFloorDB = {}
				e.Enum = e.Enum or {}
				rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			end)
		ns.test.Init()
		db = ns.db
		S = ns.salesTest
		env.items[7000] = { name = "Silk Cloth", quality = 1, sell = 150, stack = 200 }
		env.items[7002] = { name = "Linen Cloth", quality = 1, sell = 10, stack = 200 }
	end)

	it("a flip sale lowers what is held and adds the money after the cut and its cost", function()
		ns.RecordBuy(7000, 4, 14000, 38000, "flips") -- 3500 each
		local ledger = { sold = db.total and db.total.sold, soldCost = db.total and db.total.soldCost }
		S.OnPost({ id = 7000 }, 3, 5000)
		env.mails = { SaleMail("Silk Cloth", 15000, 3) }
		S.ScanMail()
		local f = db.flipBought[7000]
		assert.equal(1, f.units)
		assert.equal(3500, f.cost)
		assert.equal(9500, f.value)
		local t = db.fliptotal
		assert.equal(14250, t.sold)    -- 15000 after the 5% cut
		assert.equal(10500, t.soldCost) -- 3 x 3500
		assert.equal(3, t.soldUnits)
		-- the vendor ledger stays as it was
		assert.same(ledger, { sold = db.total and db.total.sold, soldCost = db.total and db.total.soldCost })
	end)

	it("counts sales below cost in a row, a gain ends the row", function()
		ns.RecordBuy(7000, 4, 14000, 38000, "flips") -- 3500 each
		local function Sell(unit)
			S.OnPost({ id = 7000 }, 1, unit)
			S.Sold("Silk Cloth", unit, env.time(), 1)
			return db.sellHist[7000].losses
		end
		assert.equal(1, Sell(3600)) -- 3420 after the cut
		assert.equal(2, Sell(2000))
		assert.is_nil(Sell(5000))
	end)

	it("only the units bought as flips count when more are sold", function()
		ns.RecordBuy(7000, 2, 7000, 19000, "flips")
		S.OnPost({ id = 7000 }, 5, 5000)
		env.mails = { SaleMail("Silk Cloth", 25000, 5) }
		S.ScanMail()
		assert.is_nil(db.flipBought[7000]) -- all sold
		assert.equal(9500, db.fliptotal.sold) -- 2 x 5000 after the cut
		assert.equal(7000, db.fliptotal.soldCost)
		assert.equal(2, db.fliptotal.soldUnits)
	end)

	it("a sale of something not bought as a flip leaves the Market Flips totals alone", function()
		S.OnPost({ id = 7002 }, 20, 100)
		env.mails = { SaleMail("Linen Cloth", 2000, 20) }
		S.ScanMail()
		assert.is_nil(db.fliptotal)
		assert.equal(100, ns.SoldPrice(7002)) -- still in the own-auction statistics
	end)

	it("an expired flip post loses its deposit, a sold one does not", function()
		ns.RecordBuy(7000, 4, 14000, 38000, "flips")
		rawset(env.C_AuctionHouse, "CalculateCommodityDeposit", function(id, dur, qty) return 60 * qty end)
		rawset(env.C_AuctionHouse, "CalculateItemDeposit", function() return 999 end)
		S.OnPost({ id = 7000 }, 2, 5000, 2, true)
		S.OnPost({ id = 7000 }, 2, 5000, 2, true)
		assert.equal(120, db.open[1].deposit)
		env.mails = {
			SaleMail("Silk Cloth", 10000, 2),
			{ subject = "Auction expired: Silk Cloth", money = 0, days = 29.5 },
		}
		S.ScanMail()
		assert.equal(120, db.fliptotal.deposits)
		-- a post of something not bought as a flip keeps its deposit too (shown before a cancel,
		-- #97), but its expiry leaves the Market Flips totals alone
		S.OnPost({ id = 7002 }, 20, 100, 2, true)
		assert.equal(1200, db.open[#db.open].deposit)
		env.mails[3] = { subject = "Auction expired: Linen Cloth", money = 0, days = 29.3 }
		S.ScanMail()
		assert.equal(120, db.fliptotal.deposits)
	end)

	it("the total line shows what flips sold and their profit", function()
		ns.RecordBuy(7000, 4, 14000, 38000, "flips")
		local line = ns.TotalLine()
		assert.truthy(line:find("Market Flips: 1 buys", 1, true))
		assert.falsy(line:find("profit", line:find("Market Flips", 1, true), true))
		S.OnPost({ id = 7000 }, 3, 5000)
		env.mails = { SaleMail("Silk Cloth", 15000, 3) }
		S.ScanMail()
		-- sold 14250, cost 10500: profit 3750
		line = ns.TotalLine()
		local flips = line:sub((line:find("Market Flips", 1, true)))
		assert.truthy(flips:find("sold " .. ns.Money(14250), 1, true))
		assert.truthy(flips:find("profit " .. ns.Money(3750), 1, true))
	end)
end)

-- Post durations follow WoW Forever (#96): 2, 8 or 24 h. A choice saved as 12/24/48 h moves once.
describe("Sell tab: post durations of WoW Forever (#96)", function()
	local function Load(saved)
		local ns = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sell.lua" },
			function(e)
				e.VendorFloorDB = saved
				e.Enum = e.Enum or {}
				rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			end)
		ns.test.Init()
		return ns
	end

	it("offers 2, 8 and 24 hours, 2 by default", function()
		local ns = Load({})
		assert.equal(1, ns.SellDuration())
		assert.equal(2, ns.SellHours())
		assert.same({ 2, 8, 24 }, { ns.SellHours(1), ns.SellHours(2), ns.SellHours(3) })
	end)

	it("gear and everything else run 2 hours, each with its own setting", function()
		local ns = Load({})
		ns.IsGearInstant = function(id) return id == 1 end
		assert.same({ 1, 1, 1 }, { ns.SellDuration(1), ns.SellDuration(2), ns.SellDuration() })
		assert.equal(2, ns.SellHours(ns.SellDuration(1)))
		ns.db.gearDuration, ns.db.sellDuration = 3, 2
		assert.same({ 3, 2 }, { ns.SellDuration(1), ns.SellDuration(2) })
	end)

	it("moves a saved 12 h to 8 h and 24 h or 48 h to 24 h, once", function()
		for old, new in pairs({ [1] = 2, [2] = 3, [3] = 3 }) do
			local ns = Load({ sellDuration = old })
			assert.equal(new, ns.SellDuration())
		end
		-- a choice made after the move stays as it is
		local ns = Load({ sellDuration = 1, sellDurations = "forever" })
		assert.equal(1, ns.SellDuration())
		assert.equal(2, ns.SellHours())
	end)
end)
