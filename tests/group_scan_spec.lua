local wow = require("tests.helpers.wow")

-- 2.0.2 (Ben, Dec 27): categories on top of the search groups, filled from the full scan once the
-- Groups tab shows.
describe("groups from the full scan", function()
	local ns, env, G, X, opened, rows

	local function Item(id, name, sell, classID, sub, loc, quality)
		env.items[id] = { name = name, sell = sell, classID = classID, subclassID = sub, equipLoc = loc, minLevel = 10, ilvl = 15,
			quality = quality or 2 }
	end
	-- Forever's link: the suffix is a bonus ID, the link's suffix field stays empty
	local function Link(id, name, bonus) return ("|cff1eff00|Hitem:%d::::::::13:1488::1:1:%d|h[%s]|h|r"):format(id, bonus or 0, name) end

	before_each(function()
		opened = {}
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sales.lua", "Sell.lua",
			"SellRows.lua", "Search.lua", "BuyKit.lua", "GroupList.lua", "Groups.lua", "GroupsMat.lua", "GroupScan.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			local mock = require("tests.helpers.frames").FrameMock(e)
			mock.methods.IsVisible = mock.methods.IsShown
		end)
		ns.test.Init()
		G, X = ns.Groups, ns.Groups.Scan
		env.C_AuctionHouse.MakeItemKey = function(id, level, suffix)
			return { itemID = id, itemLevel = level or 0, itemSuffix = suffix or 0, battlePetSpeciesID = 0 }
		end
		Item(501, "Ranger Cloak", 100, 4, 1, "INVTYPE_CLOAK")
		Item(502, "Bandit Cloak", 100, 4, 1, "INVTYPE_CLOAK")
		Item(601, "Gladius", 200, 2, 7, "INVTYPE_WEAPON")
		Item(701, "Silk Cloth", 5, 7, 5, "", 1)
		env.items[701].stack = 20
		ns.ahOpen = true
		ns.RefreshWindow = function() G.Refresh() end
		local make = ns.GroupList
		ns.GroupList = function(parent)
			local t = make(parent)
			t.SetRows = function(_, list) rows = list end
			return t
		end
		ns.BuyTabs.Groups.Build(env.CreateFrame("Frame"))
		ns.shop.Open = function(c)
			opened[#opened + 1] = c.key
			ns.shop.sel, ns.shop.listings, ns.shop.loading, ns.shop.inflight = c, {}, false, nil
		end
	end)

	local function Group(name, type, more)
		local v = { name = name, text = "", type = type, min = 0, max = 0, useful = false }
		for k, value in pairs(more or {}) do v[k] = value end
		return G.Save(nil, v)
	end
	local function Mat(more)
		local v = { kind = "mat", name = "Cloth", ids = {}, trade = { classID = 7 }, pct = 15 }
		for k, value in pairs(more or {}) do v[k] = value end
		return G.Save(nil, v)
	end

	-- a cheap cloak among five, a sword, some cloth
	local function Scan()
		X.Begin()
		for i, price in ipairs({ 100, 900, 950, 1000, 1050 }) do
			local name = "Ranger Cloak of the " .. ({ "Owl", "Bear", "Tiger", "Monkey", "Eagle" })[i]
			X.Record(501, { itemLevel = 15 }, Link(501, name, i), "Ranger Cloak", price, 1)
		end
		for i, price in ipairs({ 300, 2000, 2100, 2200, 2300 }) do
			X.Record(601, { itemLevel = 15 }, Link(601, "Gladius of the " .. ({ "Owl", "Bear", "Tiger", "Monkey", "Eagle" })[i], i), "Gladius", price, 1)
		end
		X.Item(701, { { 90, 20 }, { 60, 10 }, { 60, 5 }, { 50, 7, true } })
		X.Done()
	end
	local function Cloth(value)
		ns.db.lowDays = ns.db.lowDays or {}
		local days, today = {}, math.floor(os.time() / 86400)
		for d = 0, 3 do days[today - d] = value end
		ns.db.lowDays[ns.PlainKey(701)] = days
	end
	local function Row(cat) for _, r in ipairs(rows) do if r.cat == cat then return r end end end

	it("sorts every group into one category, by its type or its items", function()
		assert.equal("weapon", G.Category({ type = "1h" }))
		assert.equal("weapon", G.Category({ type = "w:7" }))
		assert.equal("armor", G.Category({ type = "a:3" }))
		assert.equal("jewelry", G.Category({ type = "cloak" }))
		assert.equal("jewelry", G.Category({ type = "a:0" }))
		assert.equal("other", G.Category({ type = "any" }))
		assert.equal("mats", G.Category({ kind = "mat", trade = { classID = 7 } }))
		assert.equal("use", G.Category({ kind = "mat", trade = { classID = 0 } }))
		assert.equal("mats", G.Category({ kind = "mat", ids = { 701 } }))
		assert.equal("other", G.Category({ kind = "mat", ids = { 701, 501 } }))
	end)

	it("lists closed categories; one tick takes all their groups, empty ones are left out", function()
		local a, b, c = Group("A", "cloak"), Group("B", "cloak", { folder = "F" }), Group("C", "1h")
		G.Refresh()
		assert.equal(2, #rows)
		assert.equal("weapon", rows[1].cat)
		assert.equal(2, rows[2].size)
		assert.is_false(rows[2].off) -- nothing ticked: nothing left out
		rows[2].button.onClick()
		assert.is_true(a.ticked and b.ticked)
		assert.is_nil(c.ticked)
		assert.is_true(rows[1].off)
		b.ticked = nil
		G.Refresh()
		assert.equal("partial", rows[2].button.check)
		rows[2].onClick()
		assert.equal(5, #rows) -- A, the folder F and B
		rows[2].onClick()
		assert.equal(2, #rows)
	end)

	it("evaluates only once the tab shows, and only the ticked groups", function()
		local a, b = Group("Cloaks", "cloak"), Group("Swords", "1h")
		a.ticked = true
		G.page.root:Hide()
		Scan()
		assert.is_nil(G.found[a])
		assert.is_nil(G.result)
		G.page.root:Show()
		G.ShowPage()
		assert.equal(1, #G.found[a])
		assert.is_nil(G.found[b])
		assert.equal("Ranger Cloak of the Owl", G.result.list[1].name)
		assert.equal(100, G.result.list[1].unit)
		assert.equal(1, Row("jewelry").count)
		assert.is_nil(Row("weapon").count)
		assert.truthy(G.page.title.text:find("full scan", 1, true))
	end)

	it("a tick added later evaluates that category alone; without a tick its finds leave the list", function()
		local a, b = Group("Cloaks", "cloak"), Group("Swords", "1h")
		a.ticked = true
		Scan()
		G.ShowPage()
		local kept, runs = G.found[a], {}
		local run = X.Run
		X.Run = function(groups) runs[#runs + 1] = groups return run(groups) end
		Row("weapon").button.onClick()
		assert.equal(1, #runs)
		assert.same({ b }, runs[1])
		assert.equal(kept, G.found[a])
		assert.equal(2, #G.result.list)
		Row("jewelry").button.onClick()
		assert.equal(1, #runs)
		assert.equal(1, #G.result.list)
		assert.equal(601, G.result.list[1].id)
		-- the last tick gone: everything again, nothing evaluated twice
		Row("weapon").button.onClick()
		assert.equal(1, #runs)
		assert.is_true(G.Whole())
		assert.equal(2, #G.result.list)
	end)

	it("needs no tick: all groups are evaluated, a click narrows to one group or folder", function()
		local a, b = Group("Cloaks", "cloak"), Group("Swords", "1h", { folder = "F" })
		Scan()
		G.ShowPage()
		assert.equal(2, #G.result.list)
		assert.equal(1, Row("weapon").count)
		assert.is_false(Row("weapon").off)
		assert.equal(2, #G.Chosen())
		Row("jewelry").onClick()
		Row("weapon").onClick()
		local function Find(label, folder)
			for _, r in ipairs(rows) do
				if folder and r.folder == label or not folder and not r.folder and r.cells[1] == label then return r end
			end
		end
		assert.is_false(Find("Cloaks").selected)
		Find("Cloaks").onClick(nil, "LeftButton")
		assert.is_true(Find("Cloaks").selected)
		assert.equal(1, #(G.View(G.sel)))
		assert.equal(501, G.pick.id)
		assert.same({ a }, G.Chosen())
		Find("F", true).onClick(nil, "LeftButton")
		assert.equal(1, #(G.View(G.sel)))
		assert.equal(601, G.pick.id)
		assert.same({ b }, G.Chosen())
		Find("F", true).onClick(nil, "LeftButton")
		assert.equal(2, #(G.View(G.sel)))
		Find("Cloaks").onClick(nil, "LeftButton")
		Find("Cloaks").onClick(nil, "LeftButton")
		assert.is_true(G.Whole())
		assert.equal(2, #(G.View(G.sel)))
	end)

	it("a scan that ends while you are on the tab is evaluated at once; a newer search stays", function()
		local a = Group("Cloaks", "cloak")
		a.ticked = true
		G.Refresh()
		Scan()
		assert.equal(1, #G.result.list)
		local live = { groups = { a }, list = {}, at = os.time() + 5 }
		G.result = live
		X.Check()
		assert.equal(live, G.result)
	end)

	it("materials: the units of others at or below the limit, cheapest first", function()
		Cloth(100)
		local m = Mat()
		m.ticked = true
		Scan()
		G.ShowPage()
		local c = G.result.list[1]
		assert.equal(15, c.units) -- 60 x 15; 90 is over 85; the 50 is your own
		assert.equal(900, c.cost)
	end)

	it("reads the find's auctions before buying, under the key the auction house knows", function()
		ns.db.suffixText = { locale = "enUS", text = { [14313] = " of the Owl" } }
		local a = Group("Cloaks", "cloak")
		a.ticked = true
		Scan()
		G.ShowPage()
		-- the first find is selected, its auctions asked for
		assert.equal(1, #opened)
		assert.equal(14313, opened[1].itemSuffix)
		local c = G.pick
		-- nothing under that key: the item's next key, then the plain one
		G.Check(c)
		assert.equal(0, opened[2].itemSuffix)
		assert.equal(15, opened[2].itemLevel)
		ns.shop.listings = { { auctionID = 1, unit = 90, qty = 1, link = Link(501, "Ranger Cloak of the Bear", 2) },
			{ auctionID = 2, unit = 110, qty = 1, link = Link(501, "Ranger Cloak of the Owl", 1) } }
		G.Check(c)
		assert.equal(110, c.unit) -- its own variant, never the cheaper Bear
		assert.equal(2, G.PickFor(c).auctionID)
		assert.is_nil(c.keys)
		assert.equal(c, G.pick)
	end)

	it("a find that is gone under every key leaves the list", function()
		local a = Group("Cloaks", "cloak")
		a.ticked = true
		Scan()
		G.ShowPage()
		local c = G.pick
		for _ = 1, 4 do if G.pick == c then G.Check(c) end end
		assert.equal(0, #G.result.list)
		assert.is_nil(G.pick)
	end)

	it("an old scan, another auction house and a closed one are not evaluated", function()
		local a = Group("Cloaks", "cloak")
		a.ticked = true
		G.page.root:Hide()
		Scan()
		G.page.root:Show()
		X.current.time = os.time() - 4000
		G.ShowPage()
		assert.is_nil(G.result)
		X.current.time, X.current.house = os.time(), "neutral"
		G.ShowPage()
		assert.is_nil(G.result)
		X.current.house = "faction"
		ns.ahOpen = false
		G.ShowPage()
		assert.is_nil(G.result)
		ns.ahOpen = true
		G.ShowPage()
		assert.equal(1, #G.result.list)
		-- closed and opened again: evaluated anew
		G.OnEvent(nil, "AUCTION_HOUSE_CLOSED")
		G.ShowPage()
		assert.equal(1, #G.result.list)
	end)

	it("the full scan makes way for itself: a group search ends, the Sell side asks again", function()
		local AH = env.C_AuctionHouse
		AH.ReplicateItems = function() end
		AH.IsThrottledMessageSystemReady = function() return true end
		AH.GetNumReplicateItems = function() return 0 end
		local a = Group("Cloaks", "cloak")
		G.Search(a)
		assert.is_not_nil(G.run)
		local row, other = { key = "x" }, { key = "y" }
		ns.sell.search = { row = row }
		ns.sell.all = { i = 1, keys = {}, want = {}, quick = { keys = { 1 }, rows = { row }, ids = {}, todo = { other }, sent = true } }
		ns.StartFull()
		assert.equal("waiting", ns.full.phase)
		assert.is_nil(G.run)
		assert.is_nil(ns.sell.search)
		assert.equal(row, ns.sell.pending.arg)
		assert.same({ row, other }, ns.sell.all.quick.todo)
		assert.is_nil(ns.sell.all.quick.keys)
	end)

	it("takes its data from the real full scan", function()
		local a = Group("Cloaks", "cloak")
		a.ticked = true
		local list = {}
		for i, price in ipairs({ 100, 900, 950, 1000, 1050 }) do
			list[i] = { 501, price, Link(501, "Ranger Cloak of the " .. ({ "Owl", "Bear", "Tiger", "Monkey", "Eagle" })[i], i) }
		end
		list[6] = { 701, 1200, nil, 20 }
		local AH = env.C_AuctionHouse
		AH.ReplicateItems = function() end
		AH.IsThrottledMessageSystemReady = function() return true end
		AH.GetNumReplicateItems = function() return #list end
		AH.GetReplicateItemInfo = function(i)
			local x = list[i + 1]
			return "", 0, x[4] or 1, 0, true, 0, "", 0, 0, x[2], 0, false, "", "Someone", "", 0, x[1], true
		end
		AH.GetReplicateItemLink = function(i) return list[i + 1][3] end
		rawset(env, "debugprofilestop", function() return 0 end)
		ns.GetDetailedItemLevelInfo = function() return 15 end
		local T = ns.test
		T.StartFull()
		T.handlers.REPLICATE_ITEM_LIST_UPDATE()
		for i = 1, 200 do
			env.now = i * 0.5
			T.FullTick(env.now)
			if not T.Full().active then break end
		end
		assert.is_false(T.Full().active)
		assert.same({ 60, 20 }, X.current.mats[701])
		assert.equal("Ranger Cloak of the Owl", G.result.list[1].name)
	end)

	it("two full scans tell what left the market, by kind of item", function()
		local timers = {}
		env.C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
		local function Take(rows, mats)
			X.Begin()
			for _, r in ipairs(rows) do X.Record(501, { itemLevel = 15 }, nil, "Ranger Cloak of the Bear", r[1], 1, nil, r[2]) end
			for id, a in pairs(mats) do X.Item(id, a) end
			X.Done()
			for _ = 1, 20 do local t = timers timers = {} for _, f in ipairs(t) do f() end end
		end
		local t0 = env.time()
		local at = t0
		env.time = function() return at end
		Take({ { 100 }, { 200 }, { 300, true }, { 400 } }, { [701] = { { 60, 20 }, { 70, 5 } } })
		assert.is_nil(ns.db.flow)
		at = t0 + 1800
		Take({ { 400 }, { 390 } }, { [701] = { { 70, 5 } } })
		-- 100, 200, 300 gone, one of them may have run out, one was posted anew
		assert.same({ 2, 2, 1, 1 }, ns.db.flow["CLOAK;1;bear;1;2"])
		assert.same({ 12.5, 20, 20, 1 }, ns.db.flow[701])
		at = t0 + 4 * 3600
		Take({}, {})
		assert.equal(1, ns.db.flow[701][4]) -- too far apart
	end)

	it("keeps the cheapest prices of a ladder in order", function()
		X.Begin()
		for _, price in ipairs({ 500, 300, 900, 300, 100, 700, 800, 600, 200 }) do
			X.Record(601, { itemLevel = 15 }, nil, "Gladius", price, 1)
		end
		X.Done()
		local e = X.current.gear[601]["15:Gladius"]
		assert.same({ 100, 1, 200, 1, 300, 2, 500, 1, 600, 1, 700, 1 }, e.ladder)
		assert.equal(9, e.qty)
		assert.equal(100, e.low)
	end)
end)

-- Ben, Dec 27: "Rageclaw Cloak of the Beast", paid 55s, was proposed at 25g 25s, the only other auction.
describe("unrealistic prices", function()
	local ns, env

	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sales.lua", "Sell.lua",
			"SellRows.lua", "Search.lua", "BuyKit.lua", "GroupList.lua", "Groups.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
		end)
		ns.test.Init()
		env.items[15382] = { name = "Rageclaw Cloak", quality = 2, sell = 5100, classID = 4, subclassID = 1, equipLoc = "INVTYPE_CLOAK",
			minLevel = 40, ilvl = 45 }
		env.items[701] = { name = "Silk Cloth", quality = 1, sell = 5, classID = 7, subclassID = 5, stack = 20 }
		ns.Groups.Cap = function() end
	end)

	local function Plan(low, o)
		o = o or {}
		local row = { key = "cloak", id = o.id or 15382, count = 1, deposit = o.id and 0 or 200, name = o.name or "Rageclaw Cloak of the Beast",
			variant = o.id == nil, commodity = o.id ~= nil,
			itemKey = { itemID = o.id or 15382, itemLevel = o.id and 0 or 45, itemSuffix = o.id and 0 or 14331, battlePetSpeciesID = 0 } }
		ns.sell.lows[row.key] = { low = low, list = { { low, 1 } }, units = 1, auctions = 1, at = 0 }
		return ns.SellPlan(row), row
	end
	local function Days(key, value, n)
		local days, today = {}, math.floor(os.time() / 86400)
		for d = 0, n - 1 do days[today - d] = value end
		ns.db.lowDays = ns.db.lowDays or {}
		ns.db.lowDays[key] = days
	end

	it("the only auction at 25g is not matched: similar items price it", function()
		local refs = {}
		for i, r in ipairs({ 2, 3, 3 }) do refs[i] = { name = "Cloak", level = 44, value = 5000 * r, vendor = 5000 } end
		ns.Groups.Similar = function() return 2, refs, 1 end
		local p = Plan(252500)
		assert.equal(252500, p.tooHigh)
		assert.is_nil(p.low)
		assert.equal(10200, p.price)
		assert.equal("similar", p.rule)
	end)

	it("nor without anything to compare with, also when it stood there for days", function()
		ns.Groups.Similar = function() end
		Days("15382:45:14331:0", 252500, 5)
		local p = Plan(252500)
		assert.equal(252500, p.tooHigh)
		assert.is_true(p.price < 30000)
		assert.is_true(p.price >= p.breakEven)
		assert.is_false(p.hold)
	end)

	it("a normal price, and one you sold at yourself, are matched", function()
		ns.Groups.Similar = function() end
		local p = Plan(30000)
		assert.is_nil(p.tooHigh)
		assert.equal(30000, p.price)
		local SellHistory = ns.SellHistory
		ns.SellHistory = function() return { price = 200000, lastSold = os.time(), sold = 1, posts = 1 } end
		p = Plan(252500)
		assert.is_nil(p.tooHigh)
		assert.equal(252500, p.price)
		ns.SellHistory = SellHistory
	end)

	it("a purchase goes by what it was counted with", function()
		ns.db.flipBought = { [15382] = { units = 1, cost = 5300, value = 20000 } }
		assert.equal(252500, (Plan(252500)).tooHigh)
		assert.is_true((Plan(252500)).price < 25000)
		assert.is_nil((Plan(60000)).tooHigh)
		assert.equal(60000, (Plan(60000)).price)
	end)

	it("no current low is never the vendor, also when the only listing was left out as an outlier", function()
		local refs = {}
		for i = 1, 3 do refs[i] = { name = "Cloak", level = 44, value = 5200, vendor = 5000 } end
		ns.Groups.Similar = function() return 1.04, refs, 1 end
		Days("15382:45:14331:0", 5300, 4) -- it and similar items: usually at the vendor level
		local p = Plan(1000)
		assert.equal(1000, p.ignored)
		assert.is_nil(p.low)
		assert.is_nil(p.vendor)
		assert.is_false(p.hold)
		assert.equal("new", p.rule)
		assert.is_true(p.price > p.breakEven)
		-- a real low at the vendor level still is
		assert.equal("vendor", (Plan(5300)).rule)
	end)

	it("materials go by their daily lows, from 3 days on", function()
		Days(ns.PlainKey(701), 100, 3)
		local p = Plan(5000, { id = 701, name = "Silk Cloth" })
		assert.equal(5000, p.tooHigh)
		assert.equal(100, p.price)
		assert.equal(350, (Plan(350, { id = 701, name = "Silk Cloth" })).price)
		Days(ns.PlainKey(701), 100, 2)
		assert.equal(5000, (Plan(5000, { id = 701, name = "Silk Cloth" })).price)
	end)
end)
