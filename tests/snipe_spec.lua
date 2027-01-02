local wow = require("tests.helpers.wow")
local FrameMock = require("tests.helpers.frames").FrameMock

-- 2.1 (Ben, Dec 28, sketch VF-Snipe-Skizze): the Snipe page and Crafting as a tab of Buy.
describe("the Snipe page", function()
	local ns, env, P

	before_each(function()
		local files, inCore = {}, false
		for line in io.lines("VendorFloor.toc") do
			line = line:gsub("%s+$", ""):gsub("\\", "/")
			if line == "Core.lua" then inCore = true end
			if line:match("%.lua$") and (not inCore or line == "VendorFloor.lua") then files[#files + 1] = line end
			if line == "VendorFloor.lua" then inCore = false end
		end
		ns, env = wow.Load("VendorFloor", files, function(e)
			e.LibStub, e.strmatch = false, string.match
			local frames = FrameMock(e)
			local m = frames.methods
			function m.SetParent(f, p) f.parent = p end
			function m.SetWidth(f, w) f.w = w end
			function m.SetSize(f, w, h) f.w, f.h = w, h end
			function m.GetWidth(f) return f.w or 400 end
			function m.GetHeight(f) return f.h or 300 end
			function m.GetStringWidth(f) return #tostring(f.text or "") * 6 end
			function m.GetFontString(f) f.fs = f.fs or m.CreateFontString(f) return f.fs end
			function m.GetNormalTexture(f) f.nt = f.nt or m.CreateTexture(f) return f.nt end
			function m.GetPushedTexture(f) f.pt = f.pt or m.CreateTexture(f) return f.pt end
			function m.GetHighlightTexture(f) f.ht = f.ht or m.CreateTexture(f) return f.ht end
			function m.IsVisible(f) return f.shown end
			function m.CreateLine(f) return m.CreateTexture(f) end
			function m.ClearAllPoints(f) f.points = {} end
			function m.SetPoint(f, point, rel, relPoint, x, y)
				if type(rel) ~= "table" then
					rel, relPoint, x, y = nil, nil, rel, relPoint
				elseif type(relPoint) ~= "string" then
					relPoint, x, y = nil, relPoint, x
				end
				f.points = f.points or {}
				f.points[point] = { rel = rel or f.parent, point = relPoint or point, y = y or 0 }
			end
			local create = e.CreateFrame
			e.CreateFrame = function(...)
				local f = create(...)
				f.Left, f.Middle, f.Right, f.ScrollUpButton, f.ScrollDownButton = false, false, false, false, false
				return f
			end
			e.UIParent.w, e.UIParent.h = 2000, 1100
			e.AuctionHouseFrame = { IsShown = function() return false end }
			e.AuctionHouseFrameCloseButton = false
			e.VendorFloorDB = { tab = "vendor", minProfit = 0 }
			e.Enum = { BagIndex = { ReagentBag = 5 } }
			e.GetBindingKey = function() return nil end
			e.GetMoney = function() return 0 end
			e.C_Container = { GetContainerNumSlots = function() return 0 end }
		end)
		ns.test.Init()
		ns.BuildUI()
		ns.ui:Show()
		P = ns.Snipe
		P.panel.h = 600
		ns.ahOpen = true
	end)

	local function Find(k, mode, price, worth)
		local d = { k = k, id = #ns.order + 1, name = k, mode = mode, price = price, vendor = worth, profit = worth - price, count = 1 }
		ns.deals[k], ns.order[#ns.order + 1] = d, d
		return d
	end

	it("shows the best find large and the next ones below, no gear to disenchant", function()
		local a, b, c = Find("Gauntlet", "vendor", 950, 2140), Find("Boots", "vendor", 1400, 2060), Find("Hide", "vendor", 400, 625)
		ns.db.sort = { key = "profit", desc = true }
		ns.Refresh()
		assert.is_true(P.panel:IsShown())
		assert.equal(a, P.shown)
		assert.equal("Certain profit", P.best.what.text)
		assert.equal(2, #P.list.data)
		assert.truthy(P.list.data[1].cells[1]:find("Boots", 1, true))
		-- a click on another one makes it the large one
		ns.selected = b
		ns.Refresh()
		assert.equal(b, P.shown)
		assert.is_nil(P.mins.de) -- its minimum and big finds, nothing else
		assert.is_not_nil(c)
	end)

	describe("missed finds", function()
		local function Known(k, price, worth)
			local d = Find(k, "vendor", price, worth)
			d.foundAt = env.now
			return d
		end
		local function Lose(d)
			ns.FindGone(d)
			ns.RemoveDeal(d)
		end
		before_each(function() env.now = 1000 end)

		it("stay 30 s below the finds, struck through and not clickable", function()
			local a, b, c = Known("Gauntlet", 950, 2140), Known("Boots", 1400, 2060), Known("Hide", 400, 625)
			Lose(b)
			ns.Refresh()
			assert.equal(a, P.shown)
			assert.equal(2, #P.list.data)
			assert.truthy(P.list.data[1].cells[1]:find("Hide", 1, true))
			local row = P.list.data[2]
			assert.equal("Boots", row.cells[1])
			assert.is_true(row.struck)
			assert.is_nil(row.onClick)
			env.now = 1012
			P.TickGone()
			assert.equal("gone 12 s", P.list.data[2].cells[5])
			env.now = 1030
			P.TickGone()
			assert.equal(1, #P.list.data)
			assert.is_not_nil(c)
		end)

		it("without a find the page says so and goes back to the large ring afterwards", function()
			P.Start()
			Lose(Known("Gauntlet", 950, 2140))
			Lose(Known("Boots", 1400, 2060))
			ns.Refresh()
			assert.is_nil(P.shown)
			assert.is_true(P.list:IsShown())
			assert.equal("2 finds are already gone. The next one appears here.", P.best.idle.text.text)
			assert.equal("Boots", P.list.data[1].cells[1]) -- the newest first
			env.now = 1031
			P.TickGone()
			assert.is_false(P.list:IsShown())
			assert.equal("The next find appears here, ready to buy.", P.best.idle.text.text)
		end)

		it("at most five rows, the oldest go first", function()
			for i = 1, 7 do Lose(Known("Item" .. i, 100, 200)) end
			ns.Refresh()
			assert.equal(5, #P.list.data)
			assert.equal("Item7", P.list.data[1].cells[1])
			assert.equal(7, #P.Gone())
		end)

		it("leaves out your purchases, hidden and old finds, and one that is back at its price", function()
			local mine, old, small, back = Known("Mine", 100, 900), Known("Old", 100, 900), Known("Small", 100, 105), Known("Back", 100, 900)
			ns.db.minProfit = 50
			mine.mine, old.foundAt = true, nil
			for _, d in ipairs({ mine, old, small, back }) do Lose(d) end
			assert.equal(1, #P.Gone())
			Known("Back", 100, 900)
			assert.equal(0, #P.Gone())
			ns.deals.Back.price = 120 -- another auction of the same item
			assert.equal(1, #P.Gone())
		end)

		it("can be switched off", function()
			ns.db.snipeGone = false
			Lose(Known("Boots", 1400, 2060))
			ns.Refresh()
			assert.equal(0, #P.Gone())
			assert.is_false(P.list:IsShown())
		end)

		it("a check that finds nothing any more reports it", function()
			local d = Known("Boots", 1400, 2060)
			ns.buy.deal, ns.buy.state, ns.buy.purpose = d, "verifying", "check"
			for _ = 1, 4 do -- an empty answer is asked again first
				if ns.deals.Boots then
					ns.buy.deal, ns.buy.state, ns.buy.purpose = d, "verifying", "check"
					ns.FinishCheck(d, nil)
				end
			end
			assert.is_nil(ns.deals.Boots)
			assert.equal(1, #P.Gone())
		end)
	end)

	describe("the buy button without a search in between", function()
		local played
		before_each(function()
			env.now, played = 1000, {}
			ns.PlayPick = function(_, name) played[#played + 1] = name end
			env.GetMoney = function() return 100000 end
			env.C_AuctionHouse.IsThrottledMessageSystemReady = function() return true end
		end)
		local function Item(age)
			local d = Find("Gauntlet", "vendor", 950, 2140)
			d.best, d.bestAt = { auctionID = 7, buyout = 950, quantity = 1, vendor = 2140 }, env.now - age
			return d
		end
		local function Goods(age)
			local d = Find("Claw", "vendor", 400, 500)
			d.commodity, d.count, d.profit, d.checkedAt = true, 3, 300, env.now - age
			return d
		end

		it("says Buy for an item checked before and buys it with one click", function()
			local bid
			env.C_AuctionHouse.PlaceBid = function(id, price) bid = { id, price } end
			Item(80)
			ns.Refresh()
			assert.truthy(P.action:GetText():find("Buy", 1, true))
			P.action.scripts.OnClick(P.action)
			assert.same({ 7, 950 }, bid)
			assert.equal("bought", ns.buy.state)
		end)

		it("a row of the list does not buy with an old check", function()
			local bid
			env.C_AuctionHouse.PlaceBid = function() bid = true end
			ns.Select(Item(80))
			assert.is_nil(bid)
			assert.equal("verifying", ns.buy.state)
		end)

		it("a row never buys, however fresh the check: not an item, no quote for goods (2.1.2)", function()
			local bid, asked
			env.C_AuctionHouse.PlaceBid = function() bid = true end
			env.C_AuctionHouse.StartCommoditiesPurchase = function() asked = true end
			env.IsAltKeyDown = function() return false end
			local d = Item(1)
			P.Click(P.action, d, "LeftButton")
			P.Click(P.action, d, "LeftButton")
			assert.equal("item_ready", ns.buy.state)
			ns.ResetBuy()
			P.Click(P.action, Goods(1), "LeftButton")
			assert.equal("verifying", ns.buy.state)
			assert.is_nil(bid)
			assert.is_nil(asked)
		end)

		it("goods: one click asks for the quote, a dearer one is counted anew, nothing is bought", function()
			local asked, confirmed
			env.C_AuctionHouse.StartCommoditiesPurchase = function(id, n) asked = { id, n } end
			env.C_AuctionHouse.ConfirmCommoditiesPurchase = function() confirmed = true end
			local d = Goods(60)
			ns.Refresh()
			assert.truthy(P.action:GetText():find("Get quote: 3×", 1, true))
			P.action.scripts.OnClick(P.action)
			assert.same({ d.id, 3 }, asked)
			assert.equal("quoting", ns.buy.state)
			ns.test.handlers.COMMODITY_PRICE_UPDATED(500, 1800) -- 600 each, the vendor pays 500
			assert.equal("verifying", ns.buy.state)
			assert.is_nil(confirmed)
		end)

		it("searches first with an old check, a busy auction house or not enough gold for all", function()
			local d = Goods(130)
			assert.is_nil(ns.QuickBuy(d))
			d.checkedAt = env.now
			assert.equal("commodity", (ns.QuickBuy(d)))
			env.GetMoney = function() return 1000 end
			assert.is_nil(ns.QuickBuy(d))
			env.GetMoney = function() return 100000 end
			env.C_AuctionHouse.IsThrottledMessageSystemReady = function() return false end
			ns.Select(d, true)
			assert.equal("verifying", ns.buy.state)
		end)

		it("one sound per find, at once; none for the button alone", function()
			ns.Confirm(Find("Boots", "vendor", 1400, 2060))
			ns.deals.Boots = nil
			ns.order[#ns.order] = nil
			local d = { k = "Boots", id = 9, name = "Boots", mode = "vendor", price = 1400, vendor = 2060, profit = 660, count = 1 }
			played = {}
			env.now = 1100
			ns.Confirm(d)
			ns.Refresh()
			assert.same({ "RAID_WARNING" }, played)
			ns.Alert("snipe", true) -- the same find as a big one, in the same moment
			assert.equal(1, #played)
			env.now = 1105
			ns.Alert("snipe")
			assert.equal(1, #played)
			env.now = 1111
			ns.Alert("snipe")
			assert.equal(2, #played)
		end)
	end)

	it("one button starts and stops it", function()
		env.now = 100
		assert.is_false(P.Running())
		P.go.scripts.OnClick(P.go)
		assert.is_true(ns.db.loop)
		assert.equal(100, ns.scan.nextAt)
		assert.is_true(P.Running())
		P.PaintBand()
		assert.equal("Sniping", P.head.text)
		P.go.scripts.OnClick(P.go)
		assert.is_false(ns.db.loop)
		assert.is_false(P.Running())
	end)

	it("Crafting is a tab of Buy: the switch lights Buy, sniping rests meanwhile", function()
		ns.db.loop, env.now = true, 100
		ns.scan.active = true
		ns.shop.GoTab("Crafting")
		assert.equal("craft", ns.db.tab)
		assert.equal("shop", ns.ShownSide())
		assert.is_false(P.panel:IsShown())
		assert.is_false(ns.shop.panel:IsShown())
		assert.is_true(ns.shop.craftBar:IsShown())
		ns.Tick()
		assert.is_false(ns.scan.active)
		assert.equal(100, ns.scan.nextAt)
		-- another tab of Buy, then back to Snipe: never on Crafting
		ns.shop.GoTab("Groups")
		assert.is_true(ns.shop.panel:IsShown())
		assert.is_false(ns.shop.craftBar:IsShown())
		ns.shop.GoTab("Crafting")
		ns.SetSide("buy")
		assert.equal("vendor", ns.db.tab)
		assert.is_true(P.panel:IsShown())
		ns.ToggleSide()
		assert.equal("shop", ns.Side())
	end)

	it("Craft profits in the profession window opens Crafting, from every page", function()
		ns.ui.IsVisible = function() return true end
		local function Opens(from)
			ns.OpenTab("craft")
			P.Mini.Update()
			assert.equal("craft", ns.db.tab, from)
			assert.equal("shop", ns.ShownSide(), from)
			assert.is_false(P.panel:IsShown(), from) -- lay over the recipes
			assert.is_false(ns.shop.panel:IsShown(), from)
			assert.is_true(ns.shop.craftBar:IsShown(), from)
		end
		ns.db.loop, ns.scan.active = true, true
		Opens("Snipe")
		Opens("Crafting itself")
		ns.SetSide("buy")
		assert.is_true(P.panel:IsShown())
		assert.is_false(ns.shop.craftBar:IsShown())
		P.Mini.Update()
		assert.is_false(P.Mini.Shown())
		ns.SetSide("sell")
		Opens("Sell")
		ns.SetSide("shop")
		Opens("Buy")
	end)

	it("today's purchases are one line; a click opens at most five, the latest first", function()
		local now = os.time()
		env.time = function() return now end
		ns.RecordBuy(7000, 1, 1200, 6300, "vendor", "Scouting Tunic of the Owl")
		ns.RecordBuy(7001, 1, 3300, 5200, "vendor", "Dark Leather Cloak")
		ns.RecordBuy(7002, 1, 100, 200, "de", "Not here")
		table.insert(ns.db.snipeLog, 1, { t = now - 3 * 86400, id = 1, link = "Old", n = 1, cost = 1, value = 2 })
		ns.Refresh()
		assert.is_true(P.fold:IsShown())
		assert.is_false(P.bought:IsShown())
		assert.is_false(P.list:IsShown())
		assert.truthy(P.fold.text.text:find("(2)", 1, true))
		P.fold.scripts.OnClick(P.fold)
		assert.is_true(P.bought:IsShown())
		assert.equal(2 * P.H.bought + 2, P.bought.h)
		assert.is_true(P.best.idle:IsShown())
		assert.equal(2, #P.bought.data)
		assert.truthy(P.bought.data[1].cells[1]:find("Dark Leather Cloak", 1, true))
		local n, spent, gain = P.Today()
		assert.same({ 2, 4500, 7000 }, { n, spent, gain })
		-- two finds: the list again
		Find("Hide", "vendor", 400, 625)
		Find("Boots", "vendor", 100, 625)
		ns.Refresh()
		assert.is_true(P.list:IsShown())
		assert.is_true(P.bought:IsShown()) -- stays as you left it
		assert.is_false(P.best.idle:IsShown())
		assert.equal(P.H.best, P.best.h)
		for i = 1, 6 do ns.RecordBuy(7100 + i, 1, 100, 200, "vendor", "Hide " .. i) end
		ns.Refresh()
		assert.equal(8, #P.bought.data)
		assert.equal(P.BOUGHT, P.bought:Visible())
		P.fold.scripts.OnClick(P.fold)
		assert.is_false(P.bought:IsShown())
	end)

	-- five rows of purchases left the next finds no height: their row was drawn over the "Bought today" line
	it("the next finds are never drawn over today's purchases, whatever the height", function()
		-- where the frames lie, from their anchors: the distance from the bottom of the page
		local function Edge(f, side)
			if f == P.panel then return side == "TOP" and f.h or 0 end
			for at, p in pairs(f.points) do
				if at:find(side, 1, true) then return Edge(p.rel, p.point:match("TOP") or "BOTTOM") + p.y end
			end
			local other = side == "TOP" and "BOTTOM" or "TOP"
			return Edge(f, other) + (side == "TOP" and f.h or -f.h)
		end
		function P.list.GetHeight() return Edge(P.list, "TOP") - Edge(P.list, "BOTTOM") end
		local now = os.time({ year = 2026, month = 12, day = 31, hour = 20 })
		env.time = function(t) return t and os.time(t) or now end
		env.date = function(f, t) return os.date(f, t or now) end
		for i = 1, 8 do Find("Hide " .. i, "vendor", 400, 625 + i) end
		local seen = {}
		local function Check(where)
			for h = 250, 700 do
				P.panel.h = h
				ns.Refresh()
				local low = Edge(P.list, "BOTTOM")
				if P.list:IsShown() then
					assert.is_true(Edge(P.list, "TOP") - P.list.top - P.list:Visible() * P.H.find >= low, where .. " at " .. h)
				end
				if P.bought:IsShown() then
					local rows = P.bought:Visible()
					assert.is_true(rows == P.BOUGHT or P.list:Visible() <= P.NEXT, where .. " at " .. h) -- no row less than needed
					seen[rows] = true
				end
			end
			assert.is_true(P.list:IsShown(), where)
		end
		for _, sums in ipairs({ false, true }) do
			ns.db.days, ns.db.snipeLog, ns.db.snipeBoughtOpen = {}, {}, nil
			ns.db.snipeSums = sums or nil
			ns.db.total = { buys = 50, spent = 10000, value = 90000 }
			Check("nothing bought")
			for i = 1, 8 do ns.RecordBuy(7100 + i, 1, 100, 200, "vendor", "Hide " .. i) end
			Check("closed")
			ns.db.snipeBoughtOpen = true
			Check("open")
			assert.equal(P.BOUGHT, P.bought:Visible()) -- there is room for all of them
		end
		assert.same({ true, true, true, true, true }, seen)
		-- without a find the purchases have the room for themselves
		P.panel.h = 330
		for k in pairs(ns.deals) do ns.deals[k] = nil end
		for i = #ns.order, 1, -1 do ns.order[i] = nil end
		ns.Refresh()
		assert.equal(P.BOUGHT, P.bought:Visible())
	end)

	it("the last 7 days and all time under them, only when switched on", function()
		local now = os.time({ year = 2026, month = 12, day = 31, hour = 20 })
		env.time = function(t) return t and os.time(t) or now end
		env.date = function(f, t) return os.date(f, t or now) end
		ns.RecordBuy(7000, 1, 1000, 3000, "vendor", "Tunic")
		ns.db.days["2026-12-25"] = { buys = 3, spent = 100, value = 600 }
		ns.db.days["2026-12-24"] = { buys = 9, spent = 100, value = 900 } -- the eighth day
		ns.db.total = { buys = 50, spent = 10000, value = 90000 }
		ns.Refresh()
		assert.same({}, P.Sums())
		assert.is_false(P.sums[1]:IsShown())
		ns.db.snipeSums = true
		ns.Refresh()
		local sums = P.Sums()
		assert.same({ 4, 2500 }, { sums[1][2], sums[1][3] })
		assert.same({ 50, 80000 }, { sums[2][2], sums[2][3] })
		assert.is_true(P.fold:IsShown())
		assert.truthy(P.sums[1].text.text:find("All time", 1, true))
		assert.truthy(P.sums[2].text.text:find("Last 7 days", 1, true))
		-- nothing bought today: they stand alone
		ns.db.days["2026-12-31"] = nil
		ns.Refresh()
		assert.is_false(P.fold:IsShown())
		assert.is_true(P.sums[2]:IsShown())
	end)

	it("without a purchase today there is no line for them", function()
		ns.Refresh()
		assert.is_false(P.fold:IsShown())
		assert.is_false(P.bought:IsShown())
	end)

	it("the progress: the checks of a round, then the pause until the next one", function()
		ns.db.interval = 10
		assert.is_nil(P.Progress(100))
		ns.scan.nextAt = 104
		local done, left = P.Progress(100)
		assert.is_true(math.abs(done - 0.6) < 0.001)
		assert.equal(4, left)
		ns.queue[1], ns.queue[2], ns.queue[3] = {}, {}, {}
		local a = P.Progress(100)
		ns.queue[3], ns.queue[2] = nil, nil
		assert.is_true(P.Progress(100) > a)
		ns.scan.active = true
		assert.is_nil(P.Progress(100))
	end)

	it("the switch counts the finds, also from Buy", function()
		Find("Hide", "vendor", 400, 625)
		Find("Boots", "vendor", 1400, 2060)
		ns.SetSide("shop")
		ns.Refresh()
		assert.equal(2, ns.SnipeCount())
	end)

	it("the best find is the highest profit, however the list is sorted", function()
		Find("Axe", "vendor", 400, 625)
		local best = Find("Zweihander", "vendor", 1400, 2660)
		ns.db.sort = { key = "name", desc = false }
		ns.SetSide("buy")
		ns.Refresh()
		assert.equal(best, P.shown)
		assert.equal(best, P.Mini.Find())
	end)

	-- Ben, Dec 29: sniping goes on in a small window while Buy or Sell is on screen
	describe("the small window", function()
		local M, d
		before_each(function()
			M = P.Mini
			ns.ui.IsVisible = function() return true end
			ns.shop.Asking = function() return false end
			ns.db.loop = true
			d = Find("Gauntlet", "vendor", 950, 2140)
			ns.SetSide("sell")
			M.Update()
		end)

		it("shows on the other pages only, the ring without a find, and stays closed until the next start", function()
			assert.is_true(M.Shown())
			assert.is_true(M.frame.icon:IsShown())
			assert.is_false(M.frame.ring:IsShown())
			assert.equal(d, M.shown)
			ns.deals[d.k], ns.order[1] = nil, nil
			M.Update()
			assert.is_false(M.frame.buy:IsShown())
			assert.is_true(M.frame.ring:IsShown())
			assert.equal("Watching the auction house", M.frame.title.text)
			ns.SetSide("buy")
			M.Update()
			assert.is_false(M.Shown())
			ns.SetSide("sell")
			M.frame.close.scripts.OnClick()
			assert.is_false(M.Shown())
			P.Start()
			M.Update()
			assert.is_true(M.Shown())
			ns.db.miniSnipe = false
			M.Update()
			assert.is_false(M.Shown())
		end)

		it("is a square whose button takes the whole width", function()
			local f = M.frame
			assert.equal(M.W, M.H)
			assert.is_false(f.title:IsShown())
			assert.is_true(f.name:IsShown())
			assert.truthy(f.name.text:find("Gauntlet", 1, true))
			assert.equal(ns.Money(950), f.cost.text)
			assert.equal(ns.Money(2140), f.pays.text)
			assert.equal(M.ROOM, f.buy:GetWidth())
			ns.deals[d.k], ns.order[1] = nil, nil
			M.Update()
			for _, w in ipairs(f.withFind) do assert.is_false(w:IsShown()) end
			assert.is_true(f.title:IsShown())
		end)

		it("rests on Groups and Crafting", function()
			ns.Groups.OnScreen = function() return true end
			M.Update()
			assert.is_true(M.Shown())
			assert.is_false(M.frame.buy:IsShown())
			assert.equal("Paused", M.frame.title.text)
		end)

		it("buys with the same steps: a click checks, the next one buys, the page's own click lets it go", function()
			local verified, bought = 0, 0
			ns.Select = function(x) verified = verified + 1 ns.buy.state, ns.buy.deal, ns.buy.purpose, ns.buy.t = "verifying", x, "buy", 0 end
			ns.BuyAction = function() bought = bought + 1 end
			M.frame.buy.scripts.OnClick()
			assert.equal(1, verified)
			assert.is_true(M.Buying())
			ns.buy.state, ns.buy.qty, ns.buy.buyout, ns.buy.t = "item_ready", 1, 950, env.GetTime()
			M.Update()
			assert.truthy(M.frame.buy.text:find("Buy", 1, true))
			M.frame.buy.scripts.OnClick()
			assert.equal(1, bought)
			assert.equal(0, verified - 1)
			assert.is_true(M.Release())
			assert.is_nil(ns.buy.state)
			-- one on its way is never let go
			ns.buy.state, ns.buy.deal, ns.buy.purpose = "bought", d, "buy"
			assert.is_false(M.Release())
			assert.equal("bought", ns.buy.state)
		end)

		it("does not hold up the page: a find not clicked is let go once the page waits", function()
			ns.buy.state, ns.buy.deal, ns.buy.purpose, ns.buy.t, ns.buy.qty, ns.buy.buyout = "item_ready", d, "buy", env.GetTime(), 1, 950
			ns.SellBusy = function() return true end
			M.Update()
			assert.equal("item_ready", ns.buy.state)
			env.now = env.now + M.WAITS + 1
			M.Update()
			assert.is_nil(ns.buy.state)
		end)

		it("keeps its place and size", function()
			local at, scale
			M.frame.SetPoint = function(_, ...) at = { ... } end
			M.frame.SetScale = function(_, s) scale = s end
			ns.db.miniPos, ns.db.miniScale = { 320, 480 }, 5
			M.Place()
			assert.equal(M.MAX, scale)
			assert.same({ 200, 300 }, { at[4], at[5] })
			ns.db.miniPos, ns.db.miniScale = nil, nil
			M.Place()
			assert.equal(1, scale)
			assert.equal(ns.ui, at[2]) -- next to the window
		end)
	end)

	it("Buy has four tabs; history, lists and prices are pages of Search with a way back", function()
		local S, keys = ns.shop, {}
		for _, t in ipairs(S.TABS) do keys[#keys + 1] = t.key end
		assert.same({ "Search", "Groups", "Crafting", "Waylaid" }, keys)
		for _, name in ipairs({ "Search history", "Shopping lists", "Price history" }) do
			ns.ShowBuyTab(name)
			assert.equal(name, S.tab)
			assert.equal("Search", S.BarKey())
			assert.is_true(S.pages[name]:IsShown())
			assert.is_false(S.pages.Search:IsShown())
			S.pages[name].back.scripts.OnClick()
			assert.equal("Search", S.tab)
			assert.is_false(S.pages[name]:IsShown())
		end
	end)

	it("the start page: recent searches, favourites and lists, back to it with the x", function()
		local S, L = ns.shop, ns.Shopping
		ns.SetSide("shop")
		ns.AddRecentSearch("Runecloth", {})
		ns.AddRecentSearch("Silk", { exact = true })
		L.ToggleFavourite("Runecloth")
		L.Save("Alchemy", { { term = "Dreamfoil" }, { term = "Icecap" } })
		L.Save("Empty", {})
		ns.RefreshShop()
		assert.is_true(S.AtHome())
		assert.is_true(S.home:IsShown())
		local recent = L.HomeRecent()
		assert.equal(2, #recent) -- the favourite is not repeated
		assert.truthy(recent[1].cells[1]:find("Runecloth", 1, true))
		local lists = L.HomeLists()
		assert.equal(3, #lists) -- two lists and "New list"
		local searched, opened
		ns.BuySearchList = function(terms) searched = #terms end
		local open = L.Open
		L.Open = function(l) opened = l.name end
		lists[1].onClick(nil, "LeftButton")
		assert.equal(2, searched)
		lists[1].onClick(nil, "RightButton")
		assert.equal("Alchemy", opened)
		lists[2].onClick(nil, "LeftButton") -- nothing to search in it
		assert.equal("Empty", opened)
		L.Open = open
		-- a search takes its place, the x brings it back; a late answer is dropped
		S.Search("Silk")
		assert.is_false(S.AtHome())
		assert.is_false(S.home:IsShown())
		S.Reset()
		assert.is_true(S.home:IsShown())
		S.inflight = "browse"
		S.events.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
		assert.is_nil(S.inflight)
		assert.is_true(S.AtHome())
	end)

	it("the reset button shows while something is set and clears text, level and filters", function()
		local S = ns.shop
		ns.SetSide("shop")
		ns.ShowBuyTab("Search")
		S.ResetAll()
		assert.is_false(S.resetBtn:IsShown())
		for key, value in pairs({ minLevel = "17", maxLevel = "19", usable = true, exact = true, rarity = 3 }) do
			S[key] = value
			S.PaintFilters()
			assert.is_true(S.resetBtn:IsShown(), key)
			S.resetBtn.scripts.OnClick(S.resetBtn)
			assert.is_false(S.resetBtn:IsShown(), key)
		end
		S.node, S.results = { path = { 1 } }, { { id = 1, key = { itemID = 1 } } }
		S.box:SetText("mace")
		S.minLevel, S.maxLevel = "17", "19"
		S.PaintFilters()
		assert.same({ "17", "19" }, { S.minLevel, S.maxLevel })
		S.resetBtn.scripts.OnClick(S.resetBtn)
		assert.equal("", S.box:GetText())
		assert.is_nil(S.node)
		assert.same({ "", "", false, false, 1 }, { S.minLevel, S.maxLevel, S.usable, S.exact, S.rarity })
		assert.is_true(S.AtHome())
		assert.is_false(S.resetBtn:IsShown())
	end)

	it("an item's auctions carry its price history, a click opens it", function()
		local S = ns.shop
		ns.SetSide("shop")
		S.sel, S.listings = { id = 7000, name = "Runecloth", key = { itemID = 7000 } }, {}
		ns.RefreshShop()
		assert.is_true(S.strip:IsShown())
		assert.equal(7000, S.strip.id)
		S.strip.scripts.OnClick(S.strip)
		assert.equal("Price history", S.tab)
		ns.ShowBuyTab("Search")
		assert.equal(7000, S.sel.id) -- the auctions are still open
		S.Back()
		assert.is_false(S.strip:IsShown())
	end)

	it("Back: from an item opened out of Sell to Sell again, gone after a search of your own", function()
		local S = ns.shop
		env.C_AuctionHouse.GetItemKeyInfo = function() return nil end
		env.now = 100
		ns.SetSide("sell")
		ns.BuyOpenNamed(7000, "Runecloth")
		assert.equal("shop", ns.Side())
		assert.is_true(S.fromBtn:IsShown())
		assert.truthy(S.fromBtn.text:find("Sell", 1, true) or S.fromBtn:GetFontString().text:find("Sell", 1, true))
		-- by way of the price history it stays
		ns.ShowPriceHistory(7000)
		S.pages["Price history"].back.scripts.OnClick()
		assert.is_true(S.fromBtn:IsShown())
		S.fromBtn.scripts.OnClick()
		assert.equal("sell", ns.Side())
		assert.is_nil(S.from)
		-- a search by name (gear, a random suffix) keeps it, too; one of your own does not
		ns.BuySearchExact(7001, "Sword of the Monkey", "Sword")
		assert.is_true(S.fromBtn:IsShown())
		env.now = 105
		S.Search("Silk")
		assert.is_false(S.fromBtn:IsShown())
		-- out of Groups it leads to Groups
		S.GoTab("Groups")
		ns.BuyOpenNamed(7000, "Runecloth")
		assert.equal("Search", S.tab)
		S.fromBtn.scripts.OnClick()
		assert.equal("Groups", S.tab)
		-- a click on the switch forgets it
		ns.SetSide("sell")
		ns.BuyOpenNamed(7000, "Runecloth")
		ns.SetSide("sell")
		assert.is_nil(S.from)
	end)

	it("big finds: a tick and one profit on the page", function()
		assert.is_true(ns.BigOn())
		P.ToggleBig()
		assert.is_false(ns.BigOn())
		P.ToggleBig()
		ns.SetMin("big", "unit", 5000)
		assert.equal(5000, ns.BigLimit())
		assert.is_table(P.mins.big)
	end)

	it("the bar for the day leads to the next step and goes when there is none, only on Snipe", function()
		local B = ns.DayBar
		local todo, topped = 6, false
		ns.SellTodo = function() return todo end
		ns.SellTop = function() topped = true end
		ns.SellableUnits = function() return 0 end
		ns.ui.embedded = true
		env.now = 100
		B.Update()
		assert.is_true(B.bar:IsShown())
		assert.equal(B.ROOM, B.Room())
		assert.equal("post", B.state.next)
		B.Go()
		assert.equal("sell", ns.Side())
		assert.is_true(topped)
		-- it stays on the Snipe page, and goes there too once nothing is left to post
		assert.is_false(B.bar:IsShown())
		assert.equal(0, B.Room())
		ns.SetSide("buy")
		B.Update()
		assert.is_true(B.bar:IsShown())
		todo = 0
		B.Update()
		assert.is_false(B.bar:IsShown())
		-- not away from the auction house
		todo, ns.ahOpen = 3, false
		B.Update()
		assert.is_false(B.bar:IsShown())
	end)

	it("goes on when the window was hidden for a moment, stays off after Stop", function()
		P.Start()
		assert.is_true(P.Running())
		ns.ui.scripts.OnHide(ns.ui)
		assert.is_false(P.Running())
		P.Shown()
		assert.is_true(P.Running())
		P.Stop()
		P.Hidden()
		P.Shown()
		assert.is_false(P.Running())
	end)

	it("a round that ended without a next one is noticed", function()
		P.Start()
		ns.scan.active, ns.scan.nextAt = false, nil
		P.KeepOn(100)
		P.KeepOn(105)
		assert.is_false(P.Running())
		P.KeepOn(109)
		assert.is_true(P.Running())
		P.Stop()
		P.KeepOn(200)
		P.KeepOn(300)
		assert.is_false(P.Running())
	end)

	it("counts what waits in the mail until the mailbox is read", function()
		ns.mailWaiting = nil
		ns.RecordBuy(7000, 3, 1200, 6300, "vendor", "Hide")
		assert.equal(3, ns.DayBar.State().mail)
	end)

	it("at a merchant: the steps with the button that sells, then all sold", function()
		local clicks, post = 0, 6
		ns.SellTodo = function() return post end
		ns.mailWaiting, ns.mailGot = 0, 14
		env.HasNewMail = function() return false end
		local p = ns.DayBar.Merchant(env.CreateFrame("Frame"), function() clicks = clicks + 1 end)
		p:Update(9, 0)
		assert.is_false(p:IsShown()) -- switched off or no merchant
		p.on = true
		p:Update(9, 0)
		assert.is_true(p:IsShown())
		assert.matches("Sell 9 items", p.go.text or p.go.fs.text)
		assert.equal("14 collected", p.steps[1].sub.text)
		assert.equal("9 to sell", p.steps[2].sub.text)
		assert.equal("6 to post", p.steps[3].sub.text)
		assert.equal("Then: the auction house", p.foot.text)
		p:Update(0, 9)
		assert.is_true(p:IsShown())
		assert.equal("9 sold", p.steps[2].sub.text)
		-- nothing to post but mail waiting: back to the mailbox
		post, ns.mailWaiting = 0, 3
		p:Update(0, 9)
		assert.equal("3 bought", p.steps[1].sub.text)
		assert.equal("Then: the mailbox", p.foot.text)
		p:Update(0, 0)
		assert.is_false(p:IsShown())
		assert.equal(0, clicks)
	end)
end)
