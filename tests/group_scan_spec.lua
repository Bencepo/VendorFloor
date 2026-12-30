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
			"SellRows.lua", "Search.lua", "BuyKit.lua", "GroupList.lua", "Groups.lua", "GroupsMat.lua", "GroupScan.lua", "Lists.lua" }, function(e)
			e.VendorFloorDB = {}
			e.strtrim = function(text) return (text:gsub("^%s+", ""):gsub("%s+$", "")) end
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
		assert.equal(5, #rows) -- with the watchlist on top, Disenchant and Market Flips at the end
		assert.equal("weapon", rows[2].cat)
		assert.equal("watch", rows[1].cat)
		assert.equal("de", rows[4].cat)
		assert.equal("rest", rows[5].cat)
		assert.equal(2, rows[3].size)
		assert.is_false(rows[3].off) -- nothing ticked: nothing left out
		rows[3].button.onClick()
		assert.is_true(a.ticked and b.ticked)
		assert.is_nil(c.ticked)
		assert.is_true(rows[2].off)
		b.ticked = nil
		G.Refresh()
		assert.equal("partial", rows[3].button.check)
		rows[3].onClick()
		assert.equal(8, #rows) -- A, the folder F and B
		rows[3].onClick()
		assert.equal(5, #rows) -- with the watchlist on top, Disenchant and Market Flips at the end
	end)

	it("identical ones left cap what yours brings: three far below the value are no find (Ben, Dec 29)", function()
		local cloaks = Group("Cloaks", "cloak")
		G.page.root:Show()
		local function With(...)
			X.Begin()
			for _, price in ipairs({ ... }) do
				X.Record(501, { itemLevel = 15 }, Link(501, "Ranger Cloak of the Owl", 1), "Ranger Cloak", price, 1)
			end
			for i, price in ipairs({ 900, 950, 1000, 1050 }) do
				local name = "Ranger Cloak of the " .. ({ "Bear", "Tiger", "Monkey", "Eagle" })[i]
				X.Record(501, { itemLevel = 15 }, Link(501, name, i + 1), "Ranger Cloak", price, 1)
			end
			env.time = (function(t) return function() return t end end)(env.time() + 5)
			X.Done()
			for _, c in ipairs(G.found[cloaks]) do if c.name:find("Owl") then return c end end
		end
		local alone = With(100)
		assert.is_nil(alone.twin)
		local three = With(100, 110, 120)
		assert.same({ 110, 110, 2 }, { three.price, three.twin, three.twins })
		assert.is_false(G.Passes(three))
		local dear = With(100, 600)
		assert.same({ 600, 1 }, { dear.price, dear.twins })
		assert.truthy(dear.price < alone.price)
		-- the live auctions say it as well
		G.pick, ns.shop.sel = dear, dear
		ns.shop.loading, ns.shop.inflight = false, nil
		ns.shop.listings = { { auctionID = 1, unit = 100, qty = 1, own = 0, link = Link(501, "Ranger Cloak of the Owl", 1) },
			{ auctionID = 2, unit = 300, qty = 1, own = 0, link = Link(501, "Ranger Cloak of the Owl", 1) } }
		G.Check(dear)
		assert.same({ 300, 1 }, { dear.price, dear.twins })
		ns.shop.listings[2].unit = 100
		G.Check(dear)
		for _, c in ipairs(G.found[cloaks]) do assert.are_not.equal(dear, c) end
	end)

	it("a link without its suffix in the name is told by its bonus ID", function()
		local cloaks = Group("Cloaks", "cloak", { text = "of the Tiger" })
		G.page.root:Show()
		assert.is_true(ns.Variants.Harvest(502, Link(502, "Bandit Cloak of the Tiger", 12727), 15))
		X.Begin()
		for i, price in ipairs({ 100, 900, 950, 1000, 1050 }) do
			X.Record(501, { itemLevel = 15 + i }, Link(501, "Ranger Cloak", 12727), "Ranger Cloak", price, 1)
		end
		X.Record(501, { itemLevel = 30 }, Link(501, "Ranger Cloak", 99), "Ranger Cloak", 50, 1) -- not learned
		X.Done()
		assert.equal(1, #G.found[cloaks])
		assert.equal("Ranger Cloak of the Tiger", G.found[cloaks][1].name)
	end)

	it("items the game has no data of any more are loaded first, not left out", function()
		local cloaks = Group("Cloaks", "cloak")
		G.page.root:Show()
		G.ShowPage()
		local timers, asked, item = {}, {}, env.items[501]
		env.C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
		env.C_Item.RequestLoadItemDataByID = function(id) asked[id] = true end
		env.C_Item.GetItemInfoInstant = function(id)
			local it = id == 501 and item or env.items[id]
			if it then return id, "", "", it.equipLoc, 0, it.classID, it.subclassID end
		end
		Scan()
		item, env.items[501] = env.items[501], nil
		local n = 0
		while timers[1] and n < 5 do table.remove(timers, 1)() n = n + 1 end
		assert.is_true(asked[501])
		assert.is_nil(G.found[cloaks])
		env.items[501] = item
		n = 0
		while timers[1] and n < 200 do table.remove(timers, 1)() n = n + 1 end
		assert.equal(1, #G.found[cloaks])
	end)

	it("the list's own name tells the suffix the link does not, and the scan's log says where they came from", function()
		local cloaks = Group("Cloaks", "cloak")
		G.page.root:Show()
		G.ShowPage()
		ns.db.suffixBonus = { item = { ["501:20:of the Owl"] = "15::|1:12720|" } }
		X.Begin()
		for i, price in ipairs({ 100, 900, 950, 1000, 1050 }) do
			X.Record(501, { itemLevel = 15 + i }, "|Hitem:501::::" .. i .. "|h[Ranger Cloak]|h", "Ranger Cloak of the Owl", price, 1, nil, nil, false)
		end
		X.Done()
		assert.equal("Ranger Cloak of the Owl", G.found[cloaks][1].name)
		local text = table.concat(ns.db.fullLog, "\n")
		assert.truthy(text:find("5 links of items with random suffixes, 0 complete, 0 with bonus IDs, suffix in the link's name 0, in the list's name 5, none 0", 1, true), text)
	end)

	it("items the client forgets again after the scan are still evaluated (Dec 29: 381 of 6,643 variants were left)", function()
		local cloaks = Group("Cloaks", "cloak")
		G.page.root:Show()
		G.ShowPage()
		local item = env.items[501]
		env.C_Item.GetItemInfoInstant = function(id)
			local it = id == 501 and item or env.items[id]
			if it then return id, "", "", it.equipLoc, 0, it.classID, it.subclassID end
		end
		env.C_Item.IsItemDataCachedByID = function(id) return env.items[id] ~= nil end
		assert.is_false(ns.KeepItemInfo(99999))
		assert.is_true(ns.KeepItemInfo(501)) -- as FullRecord does
		env.items[501] = nil
		assert.equal("Ranger Cloak", (ns.GetItemInfo(501)))
		assert.equal(100, (select(11, ns.GetItemInfo(501))))
		Scan()
		assert.equal(1, #G.found[cloaks])
		assert.truthy(table.concat(ns.db.fullLog, "\n"):find("0 items loaded late, 0 missing, 0 rows lost", 1, true))
	end)

	it("missing items are asked for in portions, and the window is not redrawn meanwhile (Dec 29: 6 fps)", function()
		local cloaks = Group("Cloaks", "cloak")
		G.page.root:Show()
		G.ShowPage()
		local timers, asked, gone = {}, {}, {}
		env.C_Item.GetItemInfoInstant = function(id)
			local it = gone[id] or env.items[id]
			if it then return id, "", "", it.equipLoc, 0, it.classID, it.subclassID end
		end
		env.C_Item.RequestLoadItemDataByID = function(id) asked[#asked + 1] = id end
		X.Begin()
		for id = 9001, 9300 do
			gone[id] = { name = "Cloak " .. id, sell = 100, classID = 4, subclassID = 1, equipLoc = "INVTYPE_CLOAK", minLevel = 10, ilvl = 15, quality = 2 }
			X.Record(id, { itemLevel = 15 }, nil, "Cloak " .. id .. " of the Owl", 100 + id, 1)
		end
		env.C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
		X.Done()
		local redraws, old, most, n = 0, ns.RefreshWindow, 0, 0
		ns.RefreshWindow = function() redraws = redraws + 1 end
		while timers[1] and n < 400 and #asked < 300 do
			local before = #asked
			table.remove(timers, 1)()
			most, n = math.max(most, #asked - before), n + 1
			-- 9001 never comes: the others go on
			for _, id in ipairs(asked) do if id ~= 9001 then env.items[id] = gone[id] end end
		end
		assert.equal(300, #asked)
		assert.is_true(most <= X.LOAD_BATCH)
		assert.equal(0, redraws)
		while timers[1] and n < 800 and not G.found[cloaks] do table.remove(timers, 1)() n = n + 1 end
		assert.is_table(G.found[cloaks])
		ns.RefreshWindow = old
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
		assert.equal(2, #runs)
		assert.same({ G.Own.watch, G.Own.de, G.Own.rest }, runs[2]) -- not ticked before: only they are new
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
		assert.equal(2, #G.Live(G.Chosen()))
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

	-- Ben, Dec 29: gear to disenchant left the Snipe page for a list of its own, filled by the full scan
	describe("Disenchant", function()
		local O, bought

		before_each(function()
			O, bought = G.Own, {}
			Item(901, "Oak Bracers", 40, 4, 1, "INVTYPE_WRIST")
			Item(902, "Blue Bracers", 40, 4, 1, "INVTYPE_WRIST")
			env.items[901].quality, env.items[902].quality = 2, 3
			ns.DisenchantValue = function(item)
				local id = tonumber(item) or tonumber(tostring(item):match("item:(%d+)"))
				return id == 901 and 1000 or id == 902 and 3000 or nil
			end
			ns.DeCapLeft = function() return 5, 0, 0 end
			ns.DeBreakdown = function() return nil end
			ns.RecordBuy = function(...) bought[#bought + 1] = { ... } end
			ns.db.deMinProfit = 150
			G.page.root:Show()
		end)

		local function Gear(...)
			X.Begin()
			for i, e in ipairs({ ... }) do
				X.Record(e[1], { itemLevel = 20 }, Link(e[1], e[2], i), e[2], e[3], 1, e[4])
			end
			env.time = (function(t) return function() return t end end)(env.time() + 5)
			X.Done()
		end

		it("fills itself: value less price, its own minimum and 10 %, nothing of yours", function()
			Gear({ 901, "Oak Bracers of the Owl", 400 }, { 901, "Oak Bracers of the Bear", 860 }, { 901, "Oak Bracers of the Whale", 1200 },
				{ 902, "Blue Bracers", 2800 }, { 901, "Oak Bracers of the Eagle", 100, true })
			local list = G.found[O.de]
			assert.equal(3, #list) -- 1200 brings nothing, one is your own
			local shown, hidden = G.View(O.de)
			-- 140 is under the minimum; 200 on 2800 is under 10 %
			assert.equal(1, #shown)
			assert.equal(2, hidden)
			assert.same({ 400, 1000, 600 }, { shown[1].unit, shown[1].price, G.Profit(shown[1], 400) })
			assert.equal(1, Row("de").count)
			-- the table of its own: item, units, price, materials, profit; its field in place of the margins
			assert.is_true(G.page.de:IsShown())
			assert.is_false(G.page.items:IsShown())
			assert.is_true(G.page.deMin[2]:IsShown())
			assert.is_false(G.page.profit:IsShown())
			assert.equal(5, #G.page.de.data[1].cells)
			assert.truthy(G.page.de.data[1].tip()[1]:find("Oak Bracers", 1, true))
			ns.SetMin("de", "unit", 100)
			assert.equal(2, #(G.View(O.de)))
		end)

		it("shows how many are worth buying, from the scan and from the live auctions", function()
			Gear({ 901, "Oak Bracers of the Owl", 400 }, { 901, "Oak Bracers of the Owl", 400 }, { 901, "Oak Bracers of the Owl", 500 },
				{ 901, "Oak Bracers of the Owl", 950 }) -- 950 is under the minimum profit
			local c = G.View(O.de)[1]
			assert.equal(3, (O.DeUnits(c)))
			assert.equal("3", G.page.de.data[1].cells[2])
			G.pick, ns.shop.sel = c, c
			ns.shop.loading, ns.shop.inflight = false, nil
			c.keys = nil
			ns.shop.listings = { { auctionID = 1, unit = 400, qty = 2, per = 1, buyout = 400, own = 0 }, { auctionID = 2, unit = 420, qty = 3, per = 1, buyout = 420, own = 1 } }
			O.DeCheck(c)
			assert.equal(4, (O.DeUnits(c)))         -- one of the five is yours
			ns.shop.listings[1].qty, ns.shop.listings[1].waitAt = 1, 1
			O.DeCheck(c)
			assert.equal(3, (O.DeUnits(c)))         -- one bought
		end)

		it("says that there may be more when the scan kept only the cheapest prices", function()
			local list = {}
			for i = 1, 8 do list[i] = { 901, "Oak Bracers of the Owl", 400 + i } end
			Gear((unpack or table.unpack)(list))
			local n, more = O.DeUnits(G.View(O.de)[1])
			assert.equal(6, n)
			assert.is_true(more)
			assert.equal("6+", G.page.de.data[1].cells[2])
		end)

		it("next to other finds a click shows it alone, a second one all again", function()
			local a = Group("Cloaks", "cloak")
			X.Begin()
			for i, price in ipairs({ 100, 900, 950, 1000, 1050 }) do
				X.Record(501, { itemLevel = 15 + i }, Link(501, "Ranger Cloak", i), "Ranger Cloak", price, 1)
			end
			X.Record(901, { itemLevel = 20 }, Link(901, "Oak Bracers of the Owl", 9), "Oak Bracers", 400, 1)
			a.ticked, O.de.ticked = true, true
			X.Done()
			assert.is_true(#(G.View(G.sel)) >= 2)
			assert.is_true(G.page.items:IsShown())
			assert.is_true(G.page.profit:IsShown())
			Row("de").onClick()
			assert.equal(1, #(G.View(G.sel)))
			assert.is_true(G.page.de:IsShown())
			Row("de").onClick()
			assert.is_true(#(G.View(G.sel)) >= 2)
		end)

		it("the live auctions decide, a purchase goes to the basket and to no book of the groups", function()
			Gear({ 901, "Oak Bracers of the Owl", 400 })
			local c = G.found[O.de][1]
			G.pick, ns.shop.sel = c, c
			ns.shop.loading, ns.shop.inflight = false, nil
			c.keys = nil
			ns.shop.listings = { { auctionID = 1, unit = 450, qty = 1, buyout = 450, own = 0, link = Link(901, "Oak Bracers of the Bear", 2) } }
			G.Check(c)
			assert.same({ 450, 550 }, { c.unit, c.profit })
			assert.equal(ns.shop.listings[1], G.PickFor(c)) -- another suffix gives the same materials
			ns.shop.Record(c, 901, c.name, 1, 450)
			assert.same({ 901, 1, 450, 1000, "de" }, { bought[1][1], bought[1][2], bought[1][3], bought[1][4], bought[1][5] })
			assert.is_nil(next(ns.db.paid or {}))
			assert.is_nil(next(ns.db.groupBook and ns.db.groupBook.log or {}))
			-- too dear now: gone
			ns.shop.listings[1].unit = 1000
			G.Check(c)
			assert.equal(0, #G.found[O.de])
		end)

		it("with ticks set it joins in once, afterwards your ticks count", function()
			local a = Group("Cloaks", "cloak")
			a.ticked, ns.db.groupTicks, ns.db.groupTickDe = true, { rest = true }, nil
			assert.is_true(O.de.ticked)
			O.de.ticked = nil
			assert.is_nil(O.de.ticked)
			assert.is_nil(O.watch.ticked)
		end)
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

	-- Ben, Dec 28: the groups take over the tabs Watchlist and Market Flips
	describe("watchlist and everything else", function()
		local O

		before_each(function()
			O = G.Own
			ns.db.marketSettings.minDays, ns.db.marketSettings.minListings = 3, 1
			ns.db.marketSettings.minNetProfit, ns.db.groupMinProfit = 100, 0
			Item(801, "Recipe: Soup", 50, 9, 5, "", 2)
			Item(802, "Plain Belt", 50, 4, 1, "INVTYPE_WAIST", 2)
			Item(803, "Heart of Fire", 5, 7, 10, "", 1)
		end)

		-- the lowest prices of the days before
		local function Lows(id, list)
			ns.db.lowDays = ns.db.lowDays or {}
			local days, today = {}, math.floor(env.time() / 86400)
			for i, unit in ipairs(list) do days[today - i] = unit end
			ns.db.lowDays[ns.DealKey({ itemID = id, itemLevel = 7 })] = days
		end
		local function Plan(price, resale, units)
			return { net = math.floor(resale * 0.95), units = units or 1, cost = price * (units or 1), maxUnit = price, resale = resale }
		end
		local function Full(rest)
			X.Begin()
			X.Item(803, { { 58, 3 }, { 70, 9 }, { 40, 2, true } })
			X.Item(801, { { 900, 1 } }) -- a recipe is kept only while it is watched
			for id, r in pairs(rest or {}) do
				Lows(id, r.lows or { r[2], r[2], r[2] })
				X.Flip({ id = id, key = { itemID = id, itemLevel = 7 }, name = env.items[id].name, link = r.link,
					a = { { r[1], 1 }, { r[2], 4 } } }, Plan(r[1], r[2]), 5)
			end
			X.Done()
		end

		it("each watched item up to its own limit, no minimum profit, on top of the list", function()
			ns.db.wishlist = { [803] = { max = 65 }, [801] = { max = 800 } }
			ns.db.groupMinProfit = 100000
			Full()
			G.ShowPage()
			local list = G.View(G.sel)
			assert.equal(1, #list)
			assert.equal(803, list[1].id)
			assert.equal(3, list[1].units)
			assert.equal(65, list[1].limit)
			assert.equal(1, Row("watch").count)
			assert.equal(2, Row("watch").size)
			-- a new limit reads the scan again
			ns.WishSet(801, 1000)
			assert.equal(2, #G.found[O.watch])
			ns.WishRemove(803)
			assert.equal(1, #G.found[O.watch])
			assert.is_nil(ns.db.wishlist[803])
		end)

		it("shows the items with limit and price and the line to add one", function()
			ns.db.wishlist = { [803] = { max = 65 } }
			ns.db.buyNow = { [803] = { 58, env.time() } }
			G.ToggleCat("watch")
			G.Refresh()
			assert.is_true(rows[2].head)
			assert.equal("Heart of Fire", rows[3].item[1])
			assert.is_true(rows[3].hit)
			assert.truthy(rows[4].widget)
			rows[4].widget.item.text, rows[4].widget.price.text = "801", "9s"
			ns.ParseMoney = function(text) return text == "9s" and 900 or nil end
			rows[4].widget.Add()
			assert.equal(900, ns.db.wishlist[801].max)
			rows[3].del.onClick()
			assert.is_nil(ns.db.wishlist[803])
		end)

		it("everything else: what no group covers, one per item, without suffixes, the best 20", function()
			Group("Belts", "a:1")
			local rest = { [801] = { 500, 2000 }, [802] = { 500, 2000 }, [501] = { 100, 900, link = Link(501, "Ranger Cloak of the Bear", 1) } }
			for i = 1, 25 do
				Item(900 + i, "Bag " .. i, 10, 1, 0, "", 1)
				rest[900 + i] = { 100, 1000 + i }
			end
			Full(rest)
			G.ShowPage()
			local found = G.found[O.rest]
			assert.equal(20, #found)
			assert.equal(801, found[1].id)
			assert.equal(7, found[1].key.itemLevel)
			assert.equal(1900 - 500, found[1].profit)
			for _, c in ipairs(found) do
				assert.is_true(c.id ~= 802 and c.id ~= 501)
				assert.is_true(c.id ~= 901)
			end
			assert.equal("", Row("rest").size)
			assert.is_nil(Row("rest").open)
			ns.SetFlips(false)
			G.Refresh()
			assert.is_nil(Row("rest"))
		end)

		it("only what really stands higher every day: no wild prices, grey items or gear never sold", function()
			Item(810, "Broken Cog", 5, 15, 0, "", 0)
			Item(811, "Blue Vest", 50, 4, 1, "INVTYPE_CHEST", 3)
			Item(812, "Imp in a Jar", 50, 15, 0, "", 1)
			Item(813, "Odd Toy", 50, 15, 0, "", 1)
			Item(814, "New Toy", 50, 15, 0, "", 1)
			local rest = { [810] = { 500, 2000 }, [811] = { 500, 2000 }, [801] = { 500, 2000, lows = { 510, 500, 490 } }, -- always there for 5s
				[812] = { 500, 2000, lows = { 1500, 1600, 1400 } }, [813] = { 500, 2000, lows = { 300, 2000, 9000 } },
				[814] = { 500, 2000, lows = { 2000, 2000 } } }
			Full(rest)
			G.ShowPage()
			local found = G.found[O.rest]
			assert.equal(1, #found)
			assert.equal(812, found[1].id)
			assert.equal(1500, found[1].value) -- the lows, not the 20s of all listings
			ns.db.sellHist = { [811] = { id = 811, name = "Blue Vest", sold = 1 } }
			assert.is_true(O.Wanted(811))
			local tip = G.Tip(found[1])
			assert.same({ "Buy now", "Sell for", "Profit" }, { tip[2][1], tip[3][1], tip[4][1] })
			env.IsShiftKeyDown = function() return true end
			assert.equal("Usual lowest price, 3 days", G.Tip(found[1])[2][1])
		end)

		it("checks the rest again with the auctions as they are", function()
			Full({ [801] = { 500, 2000 } })
			G.ShowPage()
			local c = G.found[O.rest][1]
			assert.equal(1, G.Mat.Plan(O.rest, 801, { { 500, 1 }, { 1990, 1 } }).units)
			assert.is_nil(G.Mat.Plan(O.rest, 801, { { 500, 1 }, { 520, 1 } })) -- it would sell below 520 now
			assert.is_nil(G.Mat.Plan(O.rest, 801, { { 600, 1 } }))
			-- bought: in the books as a purchase to post again, with its target
			assert.is_true(O.Record(c, 1, 500))
			assert.equal(500, ns.db.flipBought[801].cost)
			assert.is_false(O.Record({ mat = true, id = 803, group = O.watch }, 1, 50))
		end)

		it("a live search leaves the rest out; the own ones are neither exported nor deleted", function()
			ns.db.wishlist = { [803] = { max = 65 } }
			local a = Group("Cloaks", "cloak")
			assert.same({ O.watch, a, O.de, O.rest }, G.Every())
			assert.same({ O.watch, a }, G.Live(G.Every()))
			assert.is_false(G.Search(O.rest))
			G.TickAll({ O.watch, O.rest, a })
			assert.same({ a }, G.Ticked(true))
			assert.equal(3, #G.Ticked())
			assert.is_true(ns.db.groupTicks.watch)
			ns.db.groupTicks, ns.db.groupTickDe = nil, nil -- first start after the change, with ticks set: they join in
			assert.is_true(O.watch.ticked and O.de.ticked and O.rest.ticked)
			a.ticked, ns.db.groupTicks = nil, nil
			assert.is_nil(O.watch.ticked)
		end)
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
