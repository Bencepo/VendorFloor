local wow = require("tests.helpers.wow")

-- 2.0.2, round 2: several groups in one run, bought and stale rows, the price against the supply,
-- useful and class rules, and the Sell side's order (own, exact low, similar, group).
describe("groups, round 2", function()
	local ns, env, G, bags, results, H, keyOf

	local function Key(id, level, suffix) return { itemID = id, itemLevel = level, itemSuffix = suffix or 0, battlePetSpeciesID = 0 } end
	local function Link(id, name) return ("|cff1eff00|Hitem:%d::::::::13:1488::1:1:12920|h[%s]|h|r"):format(id, name) end
	local function Item(id, name, sell, classID, sub, loc, level)
		env.items[id] = { name = name, sell = sell, classID = classID, subclassID = sub, equipLoc = loc,
			minLevel = level or 8, ilvl = level or 8 }
	end

	before_each(function()
		bags, results = {}, {}
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sell.lua",
			"SellRows.lua", "Search.lua", "BuyKit.lua", "GroupList.lua", "Groups.lua", "Sales.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			rawset(e.Enum, "ItemCommodityStatus", { Unknown = 0, Item = 1, Commodity = 2 })
			e.C_Container = {
				GetContainerNumSlots = function(bag) return bag == 0 and 4 or 0 end,
				GetContainerItemInfo = function(bag, slot) return bag == 0 and bags[slot] or nil end,
			}
			e.ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot } end }
		end)
		ns.test.Init()
		G = ns.Groups
		Item(901, "Gladius", 200, 2, 7, "INVTYPE_WEAPON")
		H = { queries = {}, bids = {} }
		keyOf = nil
		ns.ahOpen = true
		local AH = env.C_AuctionHouse
		AH.SendBrowseQuery = function(q) H.queries[#H.queries + 1] = q end
		AH.HasFullBrowseResults = function() return true end
		AH.GetBrowseResults = function() return H.browse or {} end
		AH.SendSearchQuery = function() end
		AH.GetNumItemSearchResults = function() return #results end
		AH.GetItemSearchResultInfo = function(_, i) return results[i] end
		AH.GetNumCommoditySearchResults = function() return 0 end
		AH.GetItemKeyFromItem = function() return keyOf end
		AH.GetItemKeyInfo = function(k)
			local it = env.items[k.itemID]
			return { itemName = it.name .. (k.itemSuffix ~= 0 and " of the Monkey" or ""), quality = 2 }
		end
		AH.PlaceBid = function(id, cost) H.bids[#H.bids + 1] = { id, cost } end
		env.GetMoney = function() return 10000000 end
		rawset(env.Enum, "AuctionHouseFilter", { PoorQuality = 1, CommonQuality = 2, UncommonQuality = 3 })
	end)

	local function Browse()
		H.browse = {}
		for i, price in ipairs({ 100, 800, 900, 1000, 4000 }) do
			H.browse[i] = { itemKey = Key(901, 7 + i, i), totalQuantity = 1, minPrice = price }
		end
	end

	it("ticked groups are searched in one run: one query per level range, each item once", function()
		Browse()
		local a = G.Save(nil, { name = "A", text = "of the Monkey", type = "1h", min = 1, max = 20 })
		local b = G.Save(nil, { name = "B", text = "monkey", type = "weapon", min = 1, max = 20 })
		assert.is_true(G.Search({ a, b }))
		assert.equal(1, #H.queries)
		G.OnEvent(nil, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
		assert.equal(1, #H.queries)
		assert.equal(1, #G.found[a])
		assert.equal(1, #G.found[b])
		assert.equal(1, #G.result.list)
		assert.equal(G.result.list, G.Rows(a))
		assert.equal(G.result.list, G.Rows(b))
		assert.equal(100, G.result.list[1].unit)
		assert.equal(800, G.result.list[1].price)
		assert.equal(2, #G.Queries({ a, { type = "1h", min = 21, max = 30 } }))
	end)

	local function Answer() G.OnEvent(nil, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end

	it("overlapping level ranges of a common class are one query; each group takes its own levels", function()
		local a = { type = "1h", min = 1, max = 20 }
		local q = G.Queries({ a, { type = "weapon", min = 15, max = 30 }, { type = "1h", min = 25, max = 40 } })
		assert.equal(1, #q)
		assert.equal(0, q[1].minLevel)
		assert.equal(40, q[1].maxLevel)
		assert.same({ { classID = 2 } }, q[1].itemClassFilters)
		assert.equal(2, #G.Queries({ a, { type = "cloak", min = 10, max = 30 } }))
		assert.equal(2, #G.Queries({ a, { type = "1h", min = 21, max = 30 } }))
	end)

	it("the list of a live search follows the ticks", function()
		local a = G.Save(nil, { name = "A", text = "of the Monkey", type = "1h", min = 1, max = 20 })
		local b = G.Save(nil, { name = "B", text = "", type = "cloak", min = 1, max = 20 })
		local c = G.Save(nil, { name = "C", text = "", type = "a:1", min = 1, max = 20 })
		local sword, cloak = { id = 1, name = "Sword", key = {}, unit = 1, price = 10000, group = a, profit = 9000 },
			{ id = 2, name = "Cloak", key = {}, unit = 1, price = 10000, group = b, profit = 9500 }
		G.found[a], G.found[b] = { sword }, { cloak }
		G.result = { groups = { a, b }, list = { cloak, sword }, at = 1 }
		G.sel, G.pick = b, cloak
		a.ticked = true
		G.TicksChanged()
		assert.same({ sword }, G.Rows(G.sel))
		assert.equal(a, G.sel)
		assert.are_not.equal(cloak, G.pick)
		b.ticked = true
		G.TicksChanged()
		assert.equal(2, #G.Rows(G.sel))
		-- a group that was not searched: nothing of the others
		a.ticked, b.ticked, c.ticked = nil, nil, true
		G.TicksChanged()
		assert.is_nil(G.Rows(G.sel))
		c.ticked = nil
		G.TicksChanged()
		assert.same({ cloak, sword }, G.result.list)
	end)

	it("weapons and armour are never asked for in one query", function()
		local q = G.Queries({ { type = "1h", min = 1, max = 20 }, { type = "a:1", min = 1, max = 20 }, { type = "a:2", min = 1, max = 20 },
			{ type = "any", qmin = 3, min = 1, max = 20 } })
		assert.equal(2, #q)
		for _, x in ipairs(q) do
			for _, f in ipairs(x.itemClassFilters) do assert.equal(x.itemClassFilters[1].classID, f.classID) end
		end
	end)

	it("a query covered by a recent one is not sent again, and the status says so", function()
		Browse()
		local a = G.Save(nil, { name = "A", text = "of the Monkey", type = "weapon", min = 1, max = 30 })
		local b = G.Save(nil, { name = "B", text = "monkey", type = "1h", min = 5, max = 20 })
		G.Search(a)
		Answer()
		assert.equal(1, #H.queries)
		G.Search(b)
		assert.equal(1, #H.queries)
		assert.equal(1, #G.found[b])
		assert.truthy(ns.sideStatus.shop:find("Queries: 0, reused: 1.", 1, true))
		-- not covered: a wider range is asked
		b.max = 40
		G.Search(b)
		assert.equal(2, #H.queries)
		Answer()
		-- after 5 minutes everything is asked again
		env.now = env.now + 301
		G.Search(a)
		assert.equal(3, #H.queries)
	end)

	it("an item read a moment ago is not searched again", function()
		local searched = 0
		env.C_AuctionHouse.SendSearchQuery = function() searched = searched + 1 end
		env.C_AuctionHouse.GetItemKeyInfo = function() return { itemName = "Gladius", quality = 2 } end
		H.browse = { { itemKey = Key(901, 8, 0), totalQuantity = 1, minPrice = 100 } }
		results = { { auctionID = 1, buyoutAmount = 100, quantity = 1, itemLink = Link(901, "Gladius of the Monkey") } }
		local a = G.Save(nil, { name = "A", text = "of the Monkey", type = "1h", min = 0, max = 0 })
		G.Search(a)
		Answer()
		assert.equal(1, searched)
		G.OnEvent(nil, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 901 })
		assert.equal(1, G.Ratio(a) and select(2, G.Ratio(a)))
		a.samples = {}
		G.Search(a)
		assert.equal(1, searched)
		assert.equal(1, select(2, G.Ratio(a))) -- read again from what was kept
		assert.equal(1, #H.queries)
		assert.truthy(ns.sideStatus.shop:find("Queries: 0, reused: 2.", 1, true))
	end)

	local function Answer() G.OnEvent(nil, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end

	it("overlapping level ranges of a common class are one query; each group takes its own levels", function()
		local a = { type = "1h", min = 1, max = 20 }
		local q = G.Queries({ a, { type = "weapon", min = 15, max = 30 }, { type = "1h", min = 25, max = 40 } })
		assert.equal(1, #q)
		assert.equal(0, q[1].minLevel)
		assert.equal(40, q[1].maxLevel)
		assert.same({ { classID = 2 } }, q[1].itemClassFilters)
		assert.equal(2, #G.Queries({ a, { type = "cloak", min = 10, max = 30 } }))
		assert.equal(2, #G.Queries({ a, { type = "1h", min = 21, max = 30 } }))
	end)

	it("a query covered by a recent one is not sent again, and the status says so", function()
		Browse()
		local a = G.Save(nil, { name = "A", text = "of the Monkey", type = "weapon", min = 1, max = 30 })
		local b = G.Save(nil, { name = "B", text = "monkey", type = "1h", min = 5, max = 20 })
		G.Search(a)
		Answer()
		assert.equal(1, #H.queries)
		G.Search(b)
		assert.equal(1, #H.queries)
		assert.truthy(ns.sideStatus.shop:find("Queries: 0, reused: 1.", 1, true))
		-- not covered: a wider range is asked
		b.max = 40
		G.Search(b)
		assert.equal(2, #H.queries)
		Answer()
		-- after 5 minutes everything is asked again
		env.now = env.now + 301
		G.Search(a)
		assert.equal(3, #H.queries)
	end)

	it("an item read a moment ago is not searched again", function()
		local searched = 0
		env.C_AuctionHouse.SendSearchQuery = function() searched = searched + 1 end
		env.C_AuctionHouse.GetItemKeyInfo = function() return { itemName = "Gladius", quality = 2 } end
		H.browse = { { itemKey = Key(901, 8, 0), totalQuantity = 1, minPrice = 100 } }
		results = { { auctionID = 1, buyoutAmount = 100, quantity = 1, itemLink = Link(901, "Gladius of the Monkey") } }
		local a = G.Save(nil, { name = "A", text = "of the Monkey", type = "1h", min = 0, max = 0 })
		G.Search(a)
		Answer()
		assert.equal(1, searched)
		G.OnEvent(nil, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 901 })
		assert.equal(1, G.Ratio(a) and select(2, G.Ratio(a)))
		a.samples = {}
		G.Search(a)
		assert.equal(1, searched)
		assert.equal(1, select(2, G.Ratio(a))) -- read again from what was kept
		assert.equal(1, #H.queries)
		assert.truthy(ns.sideStatus.shop:find("Queries: 0, reused: 2.", 1, true))
	end)

	local function Candidate(level, suffix, unit)
		return { key = Key(901, level, suffix), id = 901, name = "Gladius of the Monkey", unit = unit, qty = 1,
			price = 800, full = 800, vendor = 200, ratio = 4, profit = 760 - unit }
	end

	it("a bought row goes after the confirmation and the next one is selected, not bought", function()
		local group = G.Save(nil, { name = "A", text = "of the Monkey", type = "1h", min = 0, max = 0 })
		local c1, c2 = Candidate(12, 1, 100), Candidate(13, 2, 200)
		c1.group, c2.group = group, group
		G.found[group], G.sel = { c1, c2 }, group
		G.page = { root = { IsShown = function() return true end } }
		G.Select(c1)
		results = { { auctionID = 4, buyoutAmount = 100, quantity = 1, itemLink = Link(901, c1.name) } }
		ns.shop.events.ITEM_SEARCH_RESULTS_UPDATED(c1.key)
		G.Buy()
		assert.same({ { 4, 100 } }, H.bids)
		results = {}
		ns.shop.events.AUCTION_HOUSE_PURCHASE_COMPLETED(4)
		G.OnEvent(nil, "AUCTION_HOUSE_PURCHASE_COMPLETED", 4)
		assert.same({ c2 }, G.found[group])
		assert.equal(c2, G.pick)
		assert.equal(1, #H.bids)
	end)

	local function Finds()
		local group = G.Save(nil, { name = "A", text = "of the Monkey", type = "1h", min = 0, max = 0 })
		local list = {}
		for i, unit in ipairs({ 100, 200, 300, 400 }) do
			list[i] = Candidate(11 + i, i, unit)
			list[i].group, list[i].own = group, "901:Gladius of the Monkey:" .. (11 + i)
		end
		G.found[group], G.sel = list, group
		G.page = { root = { IsShown = function() return true end } }
		return group, list
	end
	local function Listing(id, price, name)
		results = { { auctionID = id, buyoutAmount = price, quantity = 1, itemLink = Link(901, name) } }
		ns.shop.events.ITEM_SEARCH_RESULTS_UPDATED({ itemID = 901 })
	end
	local function Bought(id)
		ns.shop.events.AUCTION_HOUSE_PURCHASE_COMPLETED(id)
		G.OnEvent(nil, "AUCTION_HOUSE_PURCHASE_COMPLETED", id)
	end

	it("after a purchase the row below in the current sort is next, not the last one", function()
		for _, desc in ipairs({ true, false }) do
			local group, list = Finds()
			ns.db.groupSort = { key = "profit", desc = desc }
			local view = G.View(group)
			local first, second = view[2], view[3]
			G.Select(first)
			Listing(4, first.unit, first.name)
			local text, on = G.ButtonState()
			assert.is_true(on)
			assert.equal("Buy for " .. ns.Money(first.unit), text)
			results = {}
			G.Buy()
			-- sent, not confirmed: the row stays where it is
			assert.equal(first, G.View(group)[2])
			assert.equal(first, G.pick)
			local asked = {}
			env.C_AuctionHouse.SendSearchQuery = function(key) asked[#asked + 1] = key end
			Bought(4)
			assert.equal(3, #G.found[group])
			assert.equal(second, G.pick)
			assert.equal(second, ns.shop.sel) -- the button acts on the highlighted row
			assert.equal(second.key, asked[#asked]) -- its live check is under way
			Listing(5, second.unit, second.name)
			assert.equal("Buy for " .. ns.Money(second.unit), (G.ButtonState()))
			assert.equal(#list, 3)
		end
		assert.equal(2, #H.bids) -- one per click
	end)

	it("the selection stays over re-sorting; a find clicked during a search stays through it", function()
		Browse()
		local a = G.Save(nil, { name = "A", text = "of the Monkey", type = "weapon", min = 1, max = 30 })
		G.Search(a)
		Answer()
		G.page = { root = { IsShown = function() return true end } }
		local c = G.View(a)[1]
		G.Select(c)
		local function Read() -- the selected find's own auctions come in
			results = { { auctionID = 4, buyoutAmount = c.unit, quantity = 1, itemLink = Link(901, c.name) } }
			ns.shop.events.ITEM_SEARCH_RESULTS_UPDATED({ itemID = 901 })
		end
		Read()
		G.SortBy("name")
		assert.equal(c, G.pick)
		G.cache = {}
		G.found[a] = { c }
		G.Search(a)
		G.Select(c) -- while it runs
		Answer()
		assert.is_not_nil(G.pick)
		assert.are_not.equal(c, G.pick) -- the new search's row
		assert.equal(c.own, G.pick.own)
		assert.equal(c.unit, G.pick.unit)
		assert.equal(G.pick, ns.shop.sel)
	end)

	-- Ben, Dec 27: the button did not go to the first find after a search, and the key or macro bought
	-- nothing on this tab
	it("every search and every continuous round ends on the first find; the buy key buys it", function()
		Browse()
		local a = G.Save(nil, { name = "A", text = "of the Monkey", type = "weapon", min = 1, max = 30, minProfit = 0 })
		G.page = { root = { IsShown = function() return true end } }
		ns.SetSide("shop")
		ns.shop.tab = "Groups"
		G.Search(a)
		Answer()
		local first = G.View(a)[1]
		assert.equal(first, G.pick)
		assert.equal(first, ns.shop.sel)
		for _, loop in ipairs({ false, true }) do
			results = { { auctionID = 4, buyoutAmount = G.pick.unit, quantity = 1, itemLink = Link(901, G.pick.name) } }
			ns.shop.events.ITEM_SEARCH_RESULTS_UPDATED({ itemID = 901 })
			-- something else was selected before
			G.pick = Candidate(12, 9, 100)
			G.cache = {}
			G.Search(a, loop)
			Answer()
			assert.is_not_nil(G.pick)
			assert.equal(G.View(a)[1], G.pick)
			assert.equal(G.pick, ns.shop.sel)
		end
		ns.shop.events.ITEM_SEARCH_RESULTS_UPDATED({ itemID = 901 })
		-- one press: the first find when none is selected, the next one buys
		G.pick = nil
		env.VendorFloor_BuyNext()
		local c = G.pick
		assert.equal(G.View(a)[1], c)
		assert.equal(0, #H.bids)
		results = { { auctionID = 4, buyoutAmount = c.unit, quantity = 1, itemLink = Link(901, c.name) } }
		ns.shop.events.ITEM_SEARCH_RESULTS_UPDATED({ itemID = 901 })
		env.VendorFloor_BuyNext()
		assert.equal(1, #H.bids)
		-- not on screen: nothing
		G.page.root.IsVisible = function() return false end
		G.pick = nil
		env.VendorFloor_BuyNext()
		assert.is_nil(G.pick)
	end)

	it("an item without an answer is asked once more, then it has no auctions", function()
		local asked = 0
		env.C_AuctionHouse.SendSearchQuery = function() asked = asked + 1 end
		local S = ns.shop
		env.now = 100
		S.Open({ id = 901, name = "Gladius", key = Key(901, 8) })
		assert.equal(1, asked)
		env.now = 105
		S.Tick(env.now)
		assert.equal(2, asked)
		assert.is_true(S.loading)
		env.now = 110
		S.Tick(env.now)
		assert.is_false(S.loading)
		assert.is_nil(S.inflight)
	end)

	-- Ben, Dec 28: "Waiting for the crafting price check" on Buy > Groups
	it("the Profit side's continuous mode rests while the Groups page is on screen", function()
		local up, rounds = true, 0
		G.page = { root = { IsShown = function() return up end } }
		ns.NextRound = function() rounds = rounds + 1 end
		ns.db.loop, env.now = true, 100
		ns.scan.nextAt = 50
		ns.Tick()
		assert.equal(0, rounds)
		-- a round under way ends and is due again
		ns.scan.nextAt = nil
		ns.craft.active, ns.craft.list, ns.craft.i = true, { 1, 2 }, 1
		ns.Tick()
		assert.is_falsy(ns.craft.active)
		assert.equal(100, ns.scan.nextAt)
		up, env.now = false, 101
		ns.Tick()
		assert.equal(1, rounds)
	end)

	it("a price check of your own lets an opened item by and goes on with the same reagent", function()
		local sent = {}
		env.C_AuctionHouse.SendSearchQuery = function(k) sent[#sent + 1] = k.itemID end
		env.C_AuctionHouse.MakeItemKey = function(id) return { itemID = id } end
		ns.db.loop, env.now = false, 100
		ns.craft.active, ns.craft.list, ns.craft.i, ns.craft.found = true, { 11, 12 }, 0, 0
		ns.Tick()
		assert.same({ 11 }, sent)
		ns.shop.Open({ id = 901, name = "Gladius", key = Key(901, 8) })
		assert.same({ 11, 901 }, sent)
		assert.is_true(ns.craft.active)
		env.now = 101
		ns.Tick()
		assert.same({ 11, 901 }, sent)
		results = { { auctionID = 4, buyoutAmount = 100, quantity = 1, itemLink = Link(901, "Gladius") } }
		ns.shop.events.ITEM_SEARCH_RESULTS_UPDATED({ itemID = 901 })
		env.now = 102
		ns.Tick()
		assert.same({ 11, 901, 11 }, sent)
	end)

	it("a stale row is dropped when the item's own search no longer has it below the price", function()
		local group = G.Save(nil, { name = "A", text = "of the Monkey", type = "1h", min = 0, max = 0 })
		local c = Candidate(12, 1, 100)
		c.group = group
		G.found[group] = { c }
		G.Select(c)
		results = { { auctionID = 9, buyoutAmount = 5000, quantity = 1, itemLink = Link(901, c.name) } }
		ns.shop.events.ITEM_SEARCH_RESULTS_UPDATED(c.key)
		assert.same({}, G.found[group])
		assert.is_nil(G.pick)
		assert.equal(0, #H.bids)
	end)

	local function Monkeys(prices)
		local list = {}
		for i, price in ipairs(prices) do
			list[i] = { key = Key(901, 7 + i, i), name = "Gladius of the Monkey", low = price, qty = 1 }
		end
		return list
	end
	local function Group() return G.Save(nil, { name = "", text = "of the Monkey", type = "1h", min = 0, max = 0 }) end

	it("cheaper ones lower the price: from 4 on the 4th cheapest, and 5 % for each, never below the floor", function()
		local group = Group()
		local function Price(prices, ratio) return (G.Price(901, 200, ratio or 6, G.Comparables(group, Monkeys(prices)))) end
		assert.equal(1200, Price({ 1200, 1300 }))
		assert.equal(1020, Price({ 100, 200, 300, 1200, 1300 })) -- three: 15 % less
		assert.equal(300, Price({ 500, 100, 300, 200, 400 })) -- the 4th cheapest, 25 % less
		assert.equal(1150, Price({ 1150, 1160, 1170 })) -- not under the cheapest
		-- the find itself does not count: you buy it
		local comps = G.Comparables(group, Monkeys({ 100, 1000 }))
		assert.equal(1080, (G.Price(901, 200, 6, comps)))
		assert.equal(1140, (G.Price(901, 200, 6, comps, comps[1].of)))
		local floorPrice = G.Floor(901, 200)
		assert.equal(floorPrice, Price({ 10, 20, 30, 40, 50 }))
		assert.equal(210, Price({ 10, 20, 30, 40, 50 }, 1.05)) -- never above vendor x ratio
		-- the units of an item's auctions count one by one
		local list = Monkeys({ 100 })
		list[1].ladder = { { 100, 2 }, { 500, 2 }, { 900, 7 } }
		assert.equal(350, (G.Price(901, 200, 6, G.Comparables(group, list)))) -- 6 or more: 30 %
	end)

	it("only what competes lowers the price: same suffix, kind and level range", function()
		local group = G.Save(nil, { name = "", text = "of the Monkey|of the Tiger", type = "1h", min = 0, max = 0, useful = false })
		local function E(suffix, level, price)
			return { key = Key(901, level, 1), name = "Gladius of the " .. suffix, low = price, qty = 1 }
		end
		local list = { E("Monkey", 20, 500) }
		for i = 1, 8 do list[#list + 1] = E("Tiger", 20, 200 + i) end -- another suffix
		for i = 1, 8 do list[#list + 1] = E("Monkey", 30 + i, 200 + i) end -- far other levels
		local comps = G.Comparables(group, list)
		assert.equal(1, #G.Rivals(comps, 901, "Gladius of the Monkey", 20))
		assert.equal(8, #G.Rivals(comps, 901, "Gladius of the Tiger", 20))
		local found
		for _, c in ipairs(G.Candidates(group, list, 6, 17, comps)) do if c.unit == 500 then found = c end end
		assert.equal(1200, found.grouped)
		assert.equal(0, found.below)
	end)

	it("a suffix with enough samples has a value of its own, else the group's counts", function()
		local group, now = Group(), env.time()
		group.samples = {}
		for i = 1, 5 do
			group.samples["901:" .. i .. ":1:0"] = { ratio = 10 + i, at = now, q = 2, sx = " of the Monkey" }
			group.samples["901:" .. i .. ":2:0"] = { ratio = 1 + i / 10, at = now, q = 2, sx = " of the Tiger" }
		end
		group.samples["901:9:3:0"] = { ratio = 50, at = now, q = 2, sx = " of the Bear" }
		local by = G.fit.Ratios(group, 2)
		assert.equal(12, by[" of the Monkey"][1])
		assert.equal(1.2, by[" of the Tiger"][1])
		assert.is_nil(by[" of the Bear"])
		assert.equal(11, by.all[2])
	end)

	it("a find tells how many are below, and that the price was lowered for supply", function()
		local group = Group()
		local found = G.Candidates(group, Monkeys({ 100, 200, 300, 600, 900 }), 6, 5)
		assert.equal(3, #found)
		for _, c in ipairs(found) do
			assert.equal(480, c.price) -- 600, less 5 % for each of the 4 others
			assert.equal(1200, c.full)
			assert.equal(5, c.lowered) -- below the price before the rule
			assert.equal(4, c.below) -- the others under the group value
			assert.is_false(c.more)
			assert.equal(math.floor(480 * 0.95) - c.deposit - c.unit, c.profit)
		end
		local function Text()
			local text = {}
			for _, line in ipairs(G.Tip(found[1])) do text[#text + 1] = type(line) == "table" and table.concat(line, ": ") or line end
			return table.concat(text, "\n")
		end
		local short = Text()
		for _, part in ipairs({ "Gladius of the Monkey", "Buy now: ", "Sell for: ", "Profit: ", "Vendor pays: ", "Hold Shift" }) do
			assert.truthy(short:find(part, 1, true), part)
		end
		assert.is_nil(short:find("cheaper auction", 1, true))
		env.IsShiftKeyDown = function() return true end
		local text = Text()
		for _, part in ipairs({ "Vendor price × 6.0, from 5 items: ", "4 cheaper auctions of its kind: −", "5% cut and deposit: −",
			"Better than the vendor from: " }) do
			assert.truthy(text:find(part, 1, true), part)
		end
		-- the item list gives one price per item: more units of it are not counted, but marked
		local list = Monkeys({ 100 })
		list[1].qty = 9
		local c = G.Candidates(group, list, 6, 5)[1]
		assert.equal(0, c.below)
		assert.is_true(c.more)
	end)

	it("a cheaper similar item (same suffix, within 3 levels) caps a find", function()
		local group = Group()
		Item(903, "Cutlass", 200, 2, 7, "INVTYPE_WEAPON", 8)
		for level = 8, 10 do G.session["903:" .. level] = { id = 903, level = level, name = "Cutlass of the Monkey", low = 500 } end
		G.Forget()
		local c = G.Candidates(group, Monkeys({ 100 }), 6, 5)[1]
		assert.equal(500, c.price)
		assert.equal(500, c.cap)
		assert.equal(903, c.substitute.id)
		assert.equal(1200, c.full)
	end)

	it("only useful combinations: stats that no wearer wants count neither as find nor sample", function()
		Item(920, "Tome", 100, 4, 0, "INVTYPE_HOLDABLE")
		Item(921, "Buckler", 100, 4, 6, "INVTYPE_SHIELD")
		Item(922, "Robe", 100, 4, 1, "INVTYPE_ROBE")
		Item(923, "Plate Belt", 100, 4, 4, "INVTYPE_WAIST", 45)
		Item(924, "Chain Belt", 100, 4, 3, "INVTYPE_WAIST", 45)
		Item(925, "Great Mace", 100, 2, 5, "INVTYPE_2HWEAPON")
		assert.is_false(G.Useful(920, "Tome of the Bear"))
		assert.is_false(G.Useful(920, "Tome of the Owl"))
		assert.is_true(G.Useful(920, "Tome of the Sorcerer"))
		assert.is_true(G.Useful(921, "Buckler of the Bear"))
		assert.is_false(G.Useful(922, "Robe of the Monkey"))
		assert.is_false(G.Useful(922, "Robe of the Knight"))
		assert.is_false(G.Useful(923, "Plate Belt of the Falcon"))
		assert.is_true(G.Useful(901, "Gladius of the Monkey"))
		-- hybrids take their caster stats on their own armour and weapons
		for _, id in ipairs({ 921, 923, 925 }) do -- not 924: plate from 40 on
			local name = env.items[id].name .. " of the Knight"
			assert.is_true(G.Useful(id, name, nil, "PALADIN"))
		end
		assert.is_true(G.Useful(924, "Chain Belt of the Knight", nil, "SHAMAN"))
		assert.is_true(G.Useful(925, "Great Mace of the Knight", nil, "SHAMAN"))
		assert.is_false(G.Useful(923, "Plate Belt of the Knight", nil, "WARRIOR"))
		local on = { text = "", type = "any" }
		local off = { text = "of the Bear", type = "any", useful = false }
		assert.is_false(G.Matches(on, 920, "Tome of the Bear"))
		-- never, also with the filter off and the suffix named (Ben, Dec 26)
		assert.is_false(G.Matches(off, 920, "Tome of the Bear"))
	end)

	it("a class group only takes what the class can equip; | means or", function()
		Item(930, "Great Axe", 100, 2, 1, "INVTYPE_2HWEAPON")
		Item(931, "War Staff", 100, 2, 10, "INVTYPE_2HWEAPON")
		Item(932, "Maul", 100, 2, 5, "INVTYPE_2HWEAPON")
		Item(933, "Chain Vest", 100, 4, 3, "INVTYPE_CHEST", 20)
		local group = { text = "of the Bear|of the Beast", type = "2h", class = "DRUID" }
		assert.is_false(G.Matches(group, 930, "Great Axe of the Bear"))
		assert.is_true(G.Matches(group, 931, "War Staff of the Bear"))
		assert.is_true(G.Matches(group, 932, "Maul of the Beast"))
		assert.is_false(G.Matches(group, 932, "Maul of the Owl"))
		assert.is_false(G.CanUse("DRUID", 933))
		assert.is_false(G.CanUse("SHAMAN", 933, 30))
		assert.is_true(G.CanUse("SHAMAN", 933, 40))
		assert.is_false(G.CanUse("PRIEST", 933, 60))
		local saved = G.Save(nil, { name = "Feral", text = "of the Bear|of the Beast", type = "2h", class = "DRUID", min = 1, max = 20 })
		local text = G.Export(saved)
		assert.truthy(text:find("class=DRUID", 1, true))
		for _, t in ipairs({ text, (text:gsub("|", "||")) }) do
			local v = G.Parse(t)
			assert.equal("of the Bear|of the Beast", v.text)
			assert.equal("DRUID", v.class)
		end
		assert.is_nil((G.Parse("VFG1:type=2h;class=KNIGHT")))
	end)

	-- the Sell side: one suffix item in the bags
	local function Row(name, base, sell, loc, sub, level, deposit)
		Item(940, base, sell, 4, sub, loc, level)
		keyOf = Key(940, level, 101)
		bags[1] = { itemID = 940, stackCount = 1, hyperlink = Link(940, name), iconFileID = 1 }
		local row = ns.SellScan()[1]
		row.deposit = deposit
		return row
	end
	local function Live(row, price)
		ns.sell.lows[row.key] = { low = price, units = 1, auctions = 1, at = 0, list = { { price, 1 } } }
	end
	-- a group whose ratio comes to `price` for the row's item
	local function GroupAt(text, sell, price)
		local group = G.Save(nil, { name = text, text = text, type = "any", min = 0, max = 0, useful = false })
		group.samples = {}
		for i = 1, 3 do group.samples[i] = { ratio = price / sell, at = os.time() } end
	end
	local function AfterCut(row) return select(5, ns.SellColumns(row)) end

	it("an exact live low wins over a group price at the vendor level", function()
		local row = Row("Archer's Shoulderpads of the Bandit", "Archer's Shoulderpads", 3208, "INVTYPE_SHOULDER", 2, 37, 160)
		GroupAt("of the Bandit", 3208, 3300)
		Live(row, 11800)
		local p = ns.SellPlan(row)
		assert.equal("low", p.rule)
		assert.equal(11800, p.price)
		assert.is_false(p.hold)
		assert.equal(ns.Gain(11210), AfterCut(row))
	end)

	it("an exact low is matched, not the group price below or above it", function()
		for _, case in ipairs({ { "Greenweave Gloves", 500, 58, 2799, 1885 }, { "Ranger Leggings", 7200, 140, 19200, 27659 } }) do
			ns.db.groups = {}
			local row = Row(case[1] .. " of the Eagle", case[1], case[2], "INVTYPE_HAND", 1, 25, case[3])
			GroupAt("of the Eagle", case[2], case[5])
			Live(row, case[4])
			local p = ns.SellPlan(row)
			assert.equal("low", p.rule)
			assert.equal(case[4], p.price)
			assert.equal(ns.Gain(math.floor(case[4] * 0.95 + 0.5)), AfterCut(row))
		end
	end)

	it("an exact low under half the market value is an outlier and the tooltip says so", function()
		local row = Row("Ranger Leggings of the Bear", "Ranger Leggings", 7200, "INVTYPE_LEGS", 2, 43, 140)
		ns.db.lowDays = { [ns.DealKey(row.itemKey)] = { [math.floor(os.time() / 86400)] = 60000 } }
		Live(row, 19200)
		local p = ns.SellPlan(row)
		assert.equal(19200, p.ignored)
		local lines = {}
		local tt = setmetatable({ AddLine = function(_, t) lines[#lines + 1] = t end,
			AddDoubleLine = function(_, l) lines[#lines + 1] = l end }, { __index = function() return function() end end })
		ns.SellTip(tt, row)
		assert.truthy(table.concat(lines, "\n"):find("Ignored as an outlier", 1, true))
	end)

	local function Cloaks(n)
		local lows = { 8000, 10000, 15000 }
		for i = 1, n do
			Item(950 + i, "Cape " .. i, ({ 2000, 2500, 3000 })[i], 4, 1, "INVTYPE_CLOAK", 31 + i)
			ns.db.lows = ns.db.lows or {}
			ns.db.lows[(950 + i) .. ":" .. (31 + i) .. ":101:0"] = { lows[i], os.time() }
		end
		G.Forget()
	end
	local function Cape()
		return Row("Huntsman's Cape of the Knight", "Huntsman's Cape", 2917, "INVTYPE_CLOAK", 1, 33, 147)
	end

	it("not listed itself: priced from at least 3 similar items, else not", function()
		local row = Cape()
		Cloaks(2)
		assert.are_not.equal("similar", ns.SellPlan(row).rule)
		Cloaks(3)
		local p = ns.SellPlan(row)
		assert.equal(3226, p.breakEven)
		assert.equal("similar", p.rule)
		assert.equal(3, #p.refs)
		assert.equal(11668, p.price)
		assert.is_false(p.hold)
		ns.SellSetPrice(ns.OwnKey(row), 20000)
		assert.equal("yours", ns.SellPlan(row).rule)
	end)

	it("a cheaper similar item on offer caps the price, also the flip market value", function()
		local row = Cape()
		Cloaks(1)
		-- the last scan's low, not read live: it does not overrule the similar item
		ns.LowValue = function() return 20000 end
		local p = ns.SellPlan(row)
		assert.equal("substitute", p.rule)
		assert.equal(11668, p.price)
		assert.equal(951, p.sub.id)
		assert.truthy(G.SubstituteText(p.sub):find("Cape 1 of the Knight, lvl 32", 1, true))
		local stats = { ready = true, marketValue = 50000 }
		assert.equal(11668, ns.CapStats("940:33:101:0", stats).marketValue)
		assert.equal(50000, stats.marketValue)
		-- the item's own live low that pays wins over the cheaper similar item (Ben, Dec 26)
		Live(row, 20000)
		p = ns.SellPlan(row)
		assert.equal("low", p.rule)
		assert.equal(20000, p.price)
	end)

	local function Found(group, lows)
		local out = {}
		for i, low in ipairs(lows) do
			out[i] = { key = Key(901, 7 + i, i), id = 901, name = "Gladius " .. i, unit = low, qty = 1,
				price = 1000, full = 1000, vendor = 200, ratio = 5, group = group, profit = 950 - low }
		end
		G.found[group], G.sel = out, group
		return out
	end

	it("sorts by profit, highest first, or by the column clicked, and remembers it", function()
		local group = G.Save(nil, { name = "A", text = "", type = "1h", min = 0, max = 0 })
		local c = Found(group, { 500, 100, 300 })
		c[1].level, c[2].level, c[3].level = 9, 10, 8
		c[1].below, c[2].below, c[3].below = 1, 3, 2
		c[1].price, c[3].price = 1100, 900
		local function By(key) if key then G.SortBy(key) end return (G.View(group)) end
		assert.same({ c[2], c[3], c[1] }, By())
		assert.same({ "rate", true }, { G.SortState() }) -- equally soon: by profit
		assert.same({ c[2], c[3], c[1] }, By("profit"))
		assert.same({ c[1], c[3], c[2] }, By("profit"))
		assert.same({ key = "profit", desc = false }, ns.db.groupSort)
		assert.same({ c[1], c[2], c[3] }, By("name"))
		assert.same({ c[3], c[2], c[1] }, By("name"))
		assert.same({ c[2], c[1], c[3] }, By("level"))
		assert.same({ c[2], c[3], c[1] }, By("price"))
		assert.same({ c[1], c[2], c[3] }, By("group"))
		assert.same({ c[1], c[3], c[2] }, By("below")) -- the fewest first
		assert.same({ "below", false }, { G.SortState() })
	end)

	it("hides rows short of the minimum profit or percent and counts them", function()
		local group = G.Save(nil, { name = "A", text = "", type = "1h", min = 0, max = 0 })
		local c = Found(group, { 801, 800, 100 }) -- 19.9 %, 20 %, 90 % below
		assert.equal(20, ns.db.groupBelow)
		local shown, hidden = G.View(group)
		assert.same({ c[3], c[2] }, shown)
		assert.equal(1, hidden)
		group.minProfit = 200 -- 800 only earns 150
		shown, hidden = G.View(group)
		assert.same({ c[3] }, shown)
		assert.equal(2, hidden)
		group.minProfit = 0
		G.SetBelow("50")
		assert.equal(50, ns.db.groupBelow)
		assert.equal("1 shown, 2 below the margin", ns.sideStatus.shop)
		group.pct = 0 -- the higher one counts, here the field's
		assert.equal(1, #(G.View(group)))
		G.SetBelow("10")
		assert.equal(3, #(G.View(group)))
		group.pct = 85
		assert.equal(1, #(G.View(group)))
		group.pct = nil
		-- the least profit: the same, in silver
		G.SetBelow("0")
		G.SetMinProfit("2") -- 800 earns 1s 50c, 801 less
		assert.equal(200, ns.db.groupMinProfit)
		assert.same({ c[3] }, (G.View(group)))
		G.SetMinProfit("")
		assert.equal(0, ns.db.groupMinProfit)
		assert.equal(3, #(G.View(group)))
		G.SetBelow("50")
		G.SetBelow("")
		assert.equal(50, ns.db.groupBelow)
		G.SetBelow(500)
		assert.equal(90, ns.db.groupBelow)
	end)

	it("a picked row that falls short of the margin is hidden, not bought", function()
		local group = G.Save(nil, { name = "A", text = "of the Monkey", type = "1h", min = 0, max = 0 })
		local c = Candidate(12, 1, 100)
		c.group = group
		G.found[group], G.sel = { c }, group
		G.Select(c)
		results = { { auctionID = 9, buyoutAmount = math.floor(c.price * 0.85), quantity = 1, itemLink = Link(901, c.name) } }
		ns.shop.events.ITEM_SEARCH_RESULTS_UPDATED(c.key)
		assert.is_nil(G.pick)
		local shown, hidden = G.View(group)
		assert.equal(0, #shown)
		assert.equal(1, hidden)
		G.Buy()
		assert.equal(0, #H.bids)
	end)

	it("pct= travels in the group's text; only 0 to 99", function()
		local group = G.Save(nil, { name = "A", text = "", type = "1h", min = 0, max = 0, pct = 35 })
		local text = G.Export(group)
		assert.truthy(text:find(";pct=35", 1, true))
		assert.equal(35, G.Parse(text).pct)
		assert.equal(35, G.Import(text).pct)
		assert.equal(0, G.Parse("VFG1:type=1h;pct=0").pct)
		assert.is_nil(G.Parse("VFG1:type=1h").pct)
		for _, bad in ipairs({ "VFG1:type=1h;pct=100", "VFG1:type=1h;pct=-1", "VFG1:type=1h;pct=x" }) do
			assert.is_nil((G.Parse(bad)), bad)
		end
	end)

	it("a similar item has to be usable by everyone who would wear the item", function()
		Item(930, "Staff", 200, 2, 10, "INVTYPE_2HWEAPON")
		Item(931, "Battle Axe", 200, 2, 1, "INVTYPE_2HWEAPON")
		Item(932, "War Staff", 200, 2, 10, "INVTYPE_2HWEAPON")
		Item(933, "Cloth Gloves", 100, 4, 1, "INVTYPE_HAND")
		Item(934, "Leather Gloves", 100, 4, 2, "INVTYPE_HAND")
		for _, id in ipairs({ 931, 932, 934 }) do
			G.session[id] = { id = id, level = 8, name = env.items[id].name .. " of the Bear", low = 500 }
		end
		G.Forget()
		local refs = G.Substitutes({ id = 930, level = 8, suffix = " of the Bear" })
		assert.equal(1, #refs)
		assert.equal(932, refs[1].id)
		assert.equal(0, #G.Substitutes({ id = 933, level = 8, suffix = " of the Bear" }))
	end)

	it("a price that is not the exact live low or your own is tagged and explained", function()
		assert.is_nil(ns.SellPriceNote({ price = 5, rule = "low" }))
		assert.is_nil(ns.SellPriceNote({ price = 5, rule = "yours" }))
		assert.is_nil(ns.SellPriceNote({ price = 5, rule = "substitute", hold = true }))
		assert.is_nil(ns.SellPriceNote({ price = 5, rule = "low", lowOld = true }))
		assert.equal("last scan", ns.SellLowNote({ low = 5, lowOld = true }))
		assert.equal("too high, ignored", ns.SellLowNote({ tooHigh = 5 }))
		assert.equal("too low, ignored", ns.SellLowNote({ ignored = 5 }))
		assert.is_nil(ns.SellLowNote({ low = 5 }))
		assert.equal("2 tries unsold", (ns.SellPriceNote({ price = 5, rule = "similar", lowered = 9, history = { fails = 2 } })))
		assert.equal("30 h unsold", (ns.SellPriceNote({ price = 5, rule = "low", lowered = 9, staleHours = 30 })))
		assert.equal("from your group", ns.SellPriceNote({ price = 5, rule = "group" }))
		assert.equal("usual price", ns.SellPriceNote({ price = 5, rule = "market" }))
		local ref = { name = "Bandit's Gloves of the Eagle", level = 22, listed = 1021 }
		local p = { price = 1021, rule = "substitute", sub = ref, subCount = 3 }
		assert.equal("like similar items", ns.SellPriceNote(p))
		local text = ns.SellSourceText(p)
		assert.truthy(text:find("Capped by a similar item: Bandit's Gloves of the Eagle, lvl 22", 1, true))
		assert.truthy(text:find("(references: 3)", 1, true))
		local said, shown = nil, nil
		local note = setmetatable({ SetText = function(_, t) said = t end, Show = function() shown = true end, Hide = function() shown = false end,
			IsShown = function() return shown end, GetFont = function() end }, { __index = function() return function() end end })
		local text2 = setmetatable({}, { __index = function() return function() end end })
		local row = { name = text2, price = text2, value = text2, CreateFontString = function() return note end }
		ns.DecorateRow(row, { plan = p, id = 901, name = "x", key = "x" })
		assert.equal("like similar items", said)
		assert.is_true(shown)
		ns.DecorateRow(row, { plan = { price = 5, rule = "low", low = 5 }, id = 901, name = "x", key = "x" })
		assert.is_false(shown)
	end)

	local function KnightCape()
		Item(940, "Huntsman's Cape", 200, 4, 1, "INVTYPE_CLOAK")
		bags[1] = { itemID = 940, stackCount = 1, hyperlink = Link(940, "Huntsman's Cape of the Knight"), iconFileID = 1 }
		return ns.SellScan()[1]
	end

	local function Offer(id, name, level, low)
		Item(id, name, 200, 4, 1, "INVTYPE_CLOAK", level)
		G.session[id] = { id = id, level = level, name = name, low = low }
		G.Forget()
	end

	it("Huntsman's Cape of the Knight with nothing to compare is not sent to the vendor", function()
		local row = KnightCape()
		local p = ns.SellPlan(row)
		assert.equal("new", p.rule)
		assert.is_nil(p.vendor)
		assert.is_falsy(p.hold)
		assert.equal(600, p.price)
		assert.equal("no offers yet", ns.SellPriceNote(p))
	end)

	it("the reference search widens step by step and names the step", function()
		local row = KnightCape()
		Offer(941, "Cape A of the Knight", 8, 2000)
		Offer(942, "Cape B of the Knight", 8, 2000)
		Offer(943, "Cape C of the Knight", 13, 2000) -- only within 5 levels
		local p = ns.SellPlan(row)
		assert.equal("similar", p.rule)
		assert.equal(2, p.step)
		assert.equal(2000, p.price)
		assert.truthy(ns.SellSourceText(p):find("step 2 of 4", 1, true))
		G.session = {}
		Offer(944, "Cloak A of the Owl", 8, 1600)
		Offer(945, "Cloak B", 10, 1600)
		Offer(946, "Cloak C of the Bear", 6, 1600)
		p = ns.SellPlan(row)
		assert.equal(4, p.step)
		assert.equal(1600, p.price)
	end)

	it("references at the vendor price never send an unlisted item to the vendor", function()
		local row = KnightCape()
		for i = 1, 3 do Offer(950 + i, "Rag " .. i .. " of the Knight", 8, 205) end
		local p = ns.SellPlan(row)
		assert.equal("new", p.rule)
		assert.is_nil(p.vendor)
		assert.is_false(p.hold)
		assert.equal(600, p.price)
	end)

	it("the bag list sorts by any column and remembers it; rows without a value come last", function()
		Item(961, "Aaa", 100, 2, 7, "INVTYPE_WEAPON")
		Item(962, "Bbb", 100, 2, 7, "INVTYPE_WEAPON")
		Item(963, "Ccc", 100, 2, 7, "INVTYPE_WEAPON")
		bags[1] = { itemID = 961, stackCount = 1, hyperlink = Link(961, "Aaa") }
		bags[2] = { itemID = 962, stackCount = 3, hyperlink = Link(962, "Bbb") }
		bags[3] = { itemID = 963, stackCount = 2, hyperlink = Link(963, "Ccc") }
		local function Names()
			local out = {}
			for i, r in ipairs(ns.SellScan()) do out[i] = r.name end
			return out
		end
		ns.db.tab = "sell"
		ns.SellPage = function() return "sell" end
		ns.Refresh = function() end
		ns.SortBy("qty")
		assert.same({ key = "qty", desc = true }, ns.db.sellSort)
		assert.is_nil(ns.db.sort)
		assert.same({ "Bbb", "Ccc", "Aaa" }, Names())
		ns.SortBy("qty")
		assert.same({ "Aaa", "Ccc", "Bbb" }, Names())
		ns.SortBy("name")
		assert.same({ "Aaa", "Bbb", "Ccc" }, Names())
		ns.db.sellPrices = {}
		for i, price in ipairs({ 500, 900 }) do ns.SellSetPrice(ns.OwnKey(ns.SellScan()[i]), price) end
		ns.db.sellSort = { key = "price", desc = true }
		assert.same({ "Bbb", "Aaa", "Ccc" }, Names())
		ns.db.sellSort.desc = false
		assert.same({ "Ccc", "Aaa", "Bbb" }, Names()) -- Ccc: the "no offers" price
		for _, key in ipairs({ "value", "unit", "profit" }) do
			ns.db.sellSort = { key = key, desc = true }
			assert.equal(3, #Names())
		end
	end)

	it("sorted by price: what can be posted first, then by why there is no price", function()
		local rows, plans = {}, {
			Listed = { price = 9000, post = 1, waits = true, up = 1 }, Cost = { price = 8000, post = 1, hold = true, floorBy = "breakeven" },
			Usual = { price = 100, post = 1, hold = true, floorBy = "market" }, Vendor = { price = 7000, post = 1, vendor = true },
			Dust = { price = 50, post = 1, vendor = true, deOut = true }, None = { post = 1 },
			Cheap = { price = 200, post = 1 }, Dear = { price = 600, post = 1 }, Listed2 = { price = 9500, post = 1, waits = true, up = 1 },
		}
		local n = 0
		for name in pairs(plans) do
			n = n + 1
			Item(970 + n, name, 100, 2, 7, "INVTYPE_WEAPON")
			bags[n] = { itemID = 970 + n, stackCount = 1, hyperlink = Link(970 + n, name) }
		end
		env.C_Container.GetContainerNumSlots = function(bag) return bag == 0 and 9 or 0 end
		ns.SellPlan = function(r) return plans[r.name] end
		ns.db.tab = "sell"
		for _, key in ipairs({ "price", "profit" }) do
			ns.db.sellSort = { key = key, desc = true }
			for i, r in ipairs(ns.SellScan()) do rows[i] = r.name end
			assert.same({ "Dear", "Cheap", "Listed2", "Listed", "Usual", "Cost", "Dust", "Vendor", "None" }, rows)
			ns.db.sellSort.desc = false
			for i, r in ipairs(ns.SellScan()) do rows[i] = r.name end
			assert.same({ "Cheap", "Dear", "Listed", "Listed2", "Usual", "Cost", "Dust", "Vendor", "None" }, rows)
		end
	end)

	it("a two-stat suffix passes with your own sales or when the group names it", function()
		ns.test.Init()
		Item(980, "Willow Robe", 100, 4, 1, "INVTYPE_ROBE", 12)
		Item(981, "Willow Belt", 100, 4, 1, "INVTYPE_WAIST", 11)
		Item(982, "Silk Robe", 100, 4, 1, "INVTYPE_ROBE", 40)
		Item(983, "Jerkin", 100, 4, 2, "INVTYPE_CHEST", 12)
		local db = env.VendorFloorDB
		local any = { text = "", type = "any" }
		assert.is_false(G.Matches(any, 980, "Willow Robe of the Eagle"))
		for _, text in ipairs({ "of the Eagle", "eagle", "of the Bear|of the Eagle", "Willow Robe of the Eagle" }) do
			assert.is_true(G.Matches({ text = text, type = "any" }, 980, "Willow Robe of the Eagle"), text)
		end
		assert.is_false(G.Matches({ text = "willow", type = "any" }, 980, "Willow Robe of the Eagle"))

		-- a belt of the same suffix and armour sold, read from the mail
		db.itemNames = db.itemNames or {}
		db.itemNames.names = { [981] = "Willow Belt" }
		env.AUCTION_SOLD_MAIL_SUBJECT = "Auction successful: %s"
		local function Mail(daysAgo)
			local bucket = math.floor((env.time() - daysAgo * 86400 + 30 * 86400 + 3600) / 600)
			db.seenMail = { ["Auction successful: Willow Belt of the Eagle|0|" .. bucket] = { n = 2, at = env.time() } }
			env.now = env.now + 61
		end
		Mail(20)
		assert.is_false(G.Matches(any, 980, "Willow Robe of the Eagle"))
		Mail(3)
		assert.is_true(G.Matches(any, 980, "Willow Robe of the Eagle"))
		assert.equal(2, G.Demand("eagle", "a:1", 12))
		assert.is_false(G.Matches(any, 982, "Silk Robe of the Eagle")) -- too far in level
		assert.is_false(G.Matches(any, 983, "Jerkin of the Eagle")) -- leather did not sell
		assert.is_false(G.Matches(any, 980, "Willow Robe of the Owl"))
		assert.equal("Sells: 2 sold in the last 14 days", G.Why({ id = 980, name = "Willow Robe of the Eagle" }))
		assert.truthy(G.Why({ id = 980, name = "Willow Robe of the Sorcerer" }):find("^Competitive for "))

		-- sold, the mail not read yet
		db.seenMail = {}
		db.ownSold = { [1] = { at = env.time() - 60, name = "Willow Belt of the Eagle", qty = 1 } }
		env.now = env.now + 61
		assert.is_true(G.Matches(any, 980, "Willow Robe of the Eagle"))
	end)

	it("outclassed suffixes are never useful; Forever's are, where a spec uses them", function()
		Item(970, "Robe", 100, 4, 1, "INVTYPE_ROBE")
		Item(971, "Jerkin", 100, 4, 2, "INVTYPE_CHEST")
		Item(972, "Hauberk", 100, 4, 3, "INVTYPE_CHEST")
		Item(973, "Plate", 100, 4, 4, "INVTYPE_CHEST", 45)
		Item(974, "Cloak", 100, 4, 1, "INVTYPE_CLOAK")
		Item(975, "Stave", 100, 2, 10, "INVTYPE_2HWEAPON")
		local function Useful(id, suffix, class) return G.Useful(id, env.items[id].name .. " of " .. suffix, nil, class) end
		for _, id in ipairs({ 970, 971, 972, 973, 974, 975 }) do
			for _, s in ipairs({ "the Owl", "the Eagle", "the Whale", "the Falcon", "Spirit" }) do
				assert.is_false(Useful(id, s), id .. " " .. s)
			end
		end
		assert.is_true(Useful(970, "the Sorcerer", "MAGE"))
		assert.is_true(Useful(970, "the Elder", "PRIEST"))
		assert.is_true(Useful(970, "Magic", "WARLOCK"))
		assert.is_true(Useful(970, "Shadow Wrath", "WARLOCK"))
		assert.is_false(Useful(970, "Frozen Wrath", "WARLOCK"))
		assert.is_false(Useful(970, "the Bandit"))
		assert.is_true(Useful(971, "the Bandit", "ROGUE"))
		assert.is_true(Useful(971, "the Beast", "DRUID"))
		assert.is_false(Useful(971, "the Knight", "DRUID"))
		assert.is_false(Useful(971, "Nature's Wrath", "ROGUE"))
		assert.is_false(Useful(975, "Nature's Wrath", "DRUID")) -- a niche
		-- plate: intellect and healing for the holy paladin, no spirit, no pure caster damage
		for _, s in ipairs({ "the Knight", "the Champion", "the Defender", "the Physician", "the Sorcerer", "Healing" }) do
			assert.is_true(Useful(973, s, "PALADIN"), s)
		end
		assert.is_false(Useful(973, "Magic", "PALADIN"))
		assert.is_false(Useful(973, "the Sorcerer", "WARRIOR"))
		assert.is_false(Useful(973, "the Physician", "WARRIOR"))
		assert.is_false(Useful(972, "Magic", "SHAMAN")) -- leather below 40
		-- Ben, Dec 28: what nobody looks for, also when a group names it
		for _, s in ipairs({ "the Knight", "the Champion", "the Defender", "the Channeler", "the Elder", "Nature's Wrath" }) do
			assert.is_false(Useful(971, s), s)
			assert.is_false(G.Matches({ text = "of " .. s:lower(), type = "any" }, 971, "Jerkin of " .. s), s)
		end
		assert.is_true(G.Matches({ text = "of the bandit", type = "any" }, 971, "Jerkin of the Bandit"))
		assert.is_false(Useful(970, "the Channeler"))
		assert.is_false(Useful(975, "the Champion"))
		-- warriors can put on leather, but do not
		assert.is_false(Useful(971, "the Beast", "WARRIOR"))
		-- an outclassed suffix is still a substitute
		for _, id in ipairs({ 976, 977 }) do
			Item(id, "Cloak " .. id, 100, 4, 1, "INVTYPE_CLOAK")
			G.session[id] = { id = id, level = 8, name = "Cloak " .. id .. " of the Owl", low = 500 }
		end
		G.Forget()
		assert.equal(2, #G.Substitutes({ id = 974, level = 8, suffix = " of the Owl" }))
	end)

	it("a set of groups travels as one line; a bad one is refused whole", function()
		local a = G.Save(nil, { name = "A~1; 100%", text = "of the Bear|of the Beast", type = "2h", min = 1, max = 20, class = "DRUID",
			minProfit = 500, pct = 30 })
		local b = G.Save(nil, { name = "B", text = "", type = "cloak", min = 0, max = 0 })
		local text = G.ExportSet({ a, b }, "Feral Druid")
		assert.equal("VFGS1:", text:sub(1, 6))
		assert.is_nil(text:find("[\n|]"))
		local set = G.ParseSet(text:sub(1, 30) .. "\n" .. text:sub(31))
		assert.equal("Feral Druid", set.name)
		assert.equal(2, #set.groups)
		assert.equal("A~1; 100%", set.groups[1].name)
		assert.equal("of the Bear|of the Beast", set.groups[1].text)
		assert.equal(30, set.groups[1].pct)
		for _, bad in ipairs({ "VFGS1:", "VFGS1:name=x", text .. "~evil=1", text .. "~", "VFGS3:name=x~type=1h", "VFGS2:name=x~type=1h;kind=mat" }) do
			assert.is_nil((G.ParseSet(bad)), bad)
		end
		-- the same names are skipped, then replaced on request
		set.groups[2].min = 5
		set.groups[3] = G.Parse("VFG1:name=C;type=1h")
		local added, skipped = G.AddSet(set)
		assert.equal(1, added)
		assert.equal(2, #skipped)
		assert.equal(3, #G.All())
		assert.equal(0, b.min)
		G.ReplaceSet(skipped)
		assert.equal(5, b.min)
		assert.equal(3, #G.All())
		assert.truthy(G.Parse(G.Export(a)))
	end)

	it("off-hand items with physical suffixes and druid one-handers are never a find", function()
		Item(980, "Orb", 100, 4, 0, "INVTYPE_HOLDABLE")
		Item(981, "Club", 100, 2, 4, "INVTYPE_WEAPON")
		Item(982, "War Staff", 100, 2, 10, "INVTYPE_2HWEAPON")
		Item(983, "Left Claw", 100, 2, 13, "INVTYPE_WEAPONOFFHAND")
		local function Has(type, class, id, name, useful)
			return G.Matches({ text = "of the Bear|of the Tiger", type = type, class = class, useful = useful }, id, name)
		end
		for _, useful in ipairs({ true, false }) do
			assert.is_false(Has("any", nil, 980, "Orb of the Bear", useful))
			assert.is_false(Has("any", nil, 980, "Orb of the Tiger", useful))
			assert.is_false(Has("1h", "DRUID", 981, "Club of the Bear", useful))
			assert.is_false(Has("any", nil, 983, "Left Claw of the Bear", useful))
			assert.is_true(Has("2h", "DRUID", 982, "War Staff of the Bear", useful))
		end
		assert.is_false(G.Useful(980, "Orb of the Bear", nil, "DRUID"))
		assert.is_false(G.Useful(981, "Club of the Bear", nil, "DRUID"))
		assert.is_true(G.Useful(981, "Club of the Bear", nil, "WARRIOR"))
		assert.is_true(G.Useful(981, "Club of the Sorcerer", nil, "DRUID"))
		assert.is_true(G.Useful(982, "War Staff of the Bear", nil, "DRUID"))
	end)
end)
