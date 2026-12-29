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
		ns.ahOpen = true
	end)

	local function Find(k, mode, price, worth)
		local d = { k = k, id = #ns.order + 1, name = k, mode = mode, price = price, vendor = worth, profit = worth - price, count = 1 }
		ns.deals[k], ns.order[#ns.order + 1] = d, d
		return d
	end

	it("shows the best find large and the next ones below, vendor and disenchant in one list", function()
		ns.CanDisenchant = function() return true end
		local a, b, c = Find("Gauntlet", "vendor", 950, 2140), Find("Boots", "de", 1400, 2060), Find("Hide", "vendor", 400, 625)
		ns.db.sort = { key = "profit", desc = true }
		ns.Refresh()
		assert.is_true(P.panel:IsShown())
		assert.equal(a, P.shown)
		assert.equal("Certain profit", P.best.what.text)
		assert.equal(2, #P.list.data)
		assert.truthy(P.list.data[1].cells[1]:find("Boots", 1, true))
		-- a click on another one makes it the large one, an estimate says so
		ns.selected = b
		ns.Refresh()
		assert.equal(b, P.shown)
		assert.equal("Estimated profit", P.best.what.text)
		-- a kind switched off goes from the list; the last one cannot be switched off alone
		P.Toggle("de")
		assert.equal(a, P.shown)
		assert.equal(1, #P.list.data)
		P.Toggle("vendor")
		assert.is_true(ns.KindOn("de"))
		assert.is_false(ns.KindOn("vendor"))
		assert.is_not_nil(c)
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

	it("continuous rounds are for vendor finds; gear to disenchant only with those switched off", function()
		local kinds = {}
		ns.StartScan = function() kinds[#kinds + 1] = ns.ScanKind() end
		for _ = 1, 6 do ns.NextRound() end
		assert.same({ "vendor", "vendor", "vendor", "vendor", "vendor", "vendor" }, kinds)
		kinds = {}
		P.Toggle("vendor")
		ns.NextRound()
		assert.same({ "de" }, kinds)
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

	it("lists today's purchases while there is no find, both kinds, the latest first", function()
		local now = os.time()
		env.time = function() return now end
		ns.RecordBuy(7000, 1, 1200, 6300, "vendor", "Scouting Tunic of the Owl")
		ns.RecordBuy(7001, 1, 3300, 5200, "de", "Dark Leather Cloak")
		table.insert(ns.db.snipeLog, 1, { t = now - 3 * 86400, id = 1, link = "Old", n = 1, cost = 1, value = 2 })
		ns.Refresh()
		assert.is_true(P.bought:IsShown())
		assert.is_false(P.list:IsShown())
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
		assert.is_false(P.bought:IsShown())
		assert.is_false(P.best.idle:IsShown())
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

	it("the switch counts the finds of the kinds switched on, also from Buy", function()
		ns.CanDisenchant = function() return true end
		Find("Hide", "vendor", 400, 625)
		Find("Boots", "de", 1400, 2060)
		ns.SetSide("shop")
		ns.Refresh()
		assert.equal(2, ns.SnipeCount())
		P.Toggle("de")
		assert.equal(1, ns.SnipeCount())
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

	it("the bar for the day leads to the next step and goes when there is none", function()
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
		-- nothing to post: on to sniping, then the bar goes
		todo = 0
		B.Update()
		assert.equal("snipe", B.state.next)
		B.Go()
		assert.equal("buy", ns.Side())
		assert.is_true(P.Running())
		assert.is_false(B.bar:IsShown())
		assert.equal(0, B.Room())
		-- not away from the auction house
		todo, ns.ahOpen = 3, false
		B.Update()
		assert.is_false(B.bar:IsShown())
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
