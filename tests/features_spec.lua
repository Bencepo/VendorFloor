local wow = require("tests.helpers.wow")
local FrameMock = require("tests.helpers.frames").FrameMock

-- Buy and Sell can be switched off (Ben, Dec 28: "so that people can use only our core feature").
describe("features switched off", function()
	local ns, env, P, db, printed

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
			e.VendorFloorCharDB = nil
			e.Enum = { BagIndex = { ReagentBag = 5 } }
			e.GetBindingKey = function() return nil end
			e.GetMoney = function() return 0 end
			e.C_Container = { GetContainerNumSlots = function() return 0 end }
		end)
		ns.test.Init()
		ns.BuildUI()
		ns.ui:Show()
		P = ns.Snipe
		db, printed = ns.db, {}
		ns.Print = function(msg) printed[#printed + 1] = msg end
		ns.ahOpen = true
	end)

	local function Off(key) ns.SetFeature(key, false) end
	local function On(key) ns.SetFeature(key, true) end
	local OFF_BUY = "Buy is switched off: Settings > General > Features."
	local OFF_SELL = "Sell is switched off: Settings > General > Features."

	it("opens and closes the statistics from the minimap button, never with Sell off", function()
		ns.ToggleStats()
		assert.equal("sell", ns.Side())
		assert.equal("stats", ns.SellPage())
		assert.is_true(ns.ui.shown)
		ns.ToggleStats()
		assert.is_false(ns.ui.shown)
		ns.ToggleStats()
		assert.is_true(ns.ui.shown)
		ns.ui:Hide()
		Off("sell")
		ns.ToggleStats()
		assert.is_false(ns.ui.shown)
		assert.equal(OFF_SELL, printed[#printed])
	end)

	it("counts as on until switched off, and takes any key", function()
		assert.is_true(ns.FeatureOn("buy"))
		assert.is_true(ns.FeatureOn("sell"))
		assert.is_true(ns.FeatureOn("mail"))
		Off("mail")
		assert.is_false(db.featureMail)
		assert.is_false(ns.FeatureOn("mail"))
		assert.equal("buy", ns.Side())
		On("mail")
		assert.is_true(ns.FeatureOn("mail"))
	end)

	it("leaves the segment out of the switch, and the switch with both off", function()
		local sw = ns.ui.side
		sw:Refit()
		local all = sw.w
		assert.is_falsy(sw.none)
		Off("sell")
		assert.is_falsy(sw.none)
		assert.is_true(sw.w < all)
		Off("buy")
		assert.is_true(sw.none)
		assert.equal(1, sw.w)
		assert.is_true(ns.ui.sharePill:IsShown())
		On("buy")
		On("sell")
		assert.is_falsy(sw.none)
		assert.equal(all, sw.w)
	end)

	it("goes to Snipe when the side shown is switched off", function()
		ns.SetSide("shop")
		Off("buy")
		assert.equal("buy", ns.Side())
		assert.equal("vendor", db.tab)
		assert.is_true(P.panel:IsShown())
		On("buy")
		ns.ShowCraft()
		assert.equal("craft", db.tab)
		Off("buy")
		assert.equal("vendor", db.tab)
		ns.SetSide("sell")
		Off("sell")
		assert.equal("buy", ns.Side())
		assert.is_true(P.panel:IsShown())
	end)

	it("keeps another side that is shown", function()
		ns.SetSide("sell")
		Off("buy")
		assert.equal("sell", ns.Side())
	end)

	it("Buy off: no way leads there", function()
		Off("buy")
		ns.SetSide("shop")
		ns.ShowCraft()
		ns.ShowBuyTab("Search")
		ns.ShopOpenItem(2589)
		ns.BuySearchTerm("Linen")
		ns.BuySearchList({ { term = "Linen" } })
		ns.BuyOpenNamed(2589, "Linen Cloth")
		ns.BuySearchExact(2589, "Linen Cloth")
		ns.ToggleWishlist()
		ns.WishPrefill(2589, 100)
		ns.OpenTab("craft")
		assert.equal("vendor", db.tab)
		assert.same({ OFF_BUY }, printed)
		assert.is_nil(ns.shop.pending)
		env.VendorFloor_SideBuy()
		assert.equal(OFF_BUY, printed[2])
		ns.PrintCraft()
		assert.equal(OFF_BUY, printed[3])
		assert.equal("buy", ns.Side())
	end)

	it("Sell off: no way leads there", function()
		Off("sell")
		ns.SetSide("sell")
		ns.OpenTab("auctions")
		assert.equal("buy", ns.Side())
		env.VendorFloor_SideSell()
		assert.same({ OFF_SELL, OFF_SELL }, printed)
		assert.equal("buy", ns.Side())
	end)

	it("the Next side key skips what is off and says so with both off", function()
		Off("buy")
		env.VendorFloor_ToggleSide()
		assert.equal("sell", ns.Side())
		env.VendorFloor_ToggleSide()
		assert.equal("buy", ns.Side())
		Off("sell")
		env.VendorFloor_ToggleSide()
		assert.equal("buy", ns.Side())
		assert.equal("Buy and Sell are switched off: Settings > General > Features.", printed[1])
		On("buy")
		env.VendorFloor_ToggleSide()
		assert.equal("shop", ns.Side())
	end)

	it("Start on opens Snipe for a page that is off, and keeps the setting", function()
		Off("buy")
		Off("sell")
		for _, v in ipairs({ "search", "sell", "auctions" }) do
			db.startTab = v
			ns.ApplyStartTab()
			assert.equal("buy", ns.Side())
			assert.equal(v, db.startTab)
		end
		assert.same({}, printed)
		On("sell")
		ns.ApplyStartTab()
		assert.equal("sell", ns.Side())
	end)

	it("the character's saved side is passed over, not lost", function()
		for side, key in pairs({ shop = "buy", sell = "sell" }) do
			env.VendorFloorCharDB = { side = side }
			db["feature" .. key:sub(1, 1):upper() .. key:sub(2)] = false
			ns.InitSide()
			assert.equal("buy", ns.Side())
			assert.equal(side, env.VendorFloorCharDB.side)
			On(key)
			ns.InitSide()
			assert.equal(side, ns.Side())
		end
	end)

	it("a saved side that is off is passed over at login too", function()
		env.VendorFloorCharDB = { side = "sell" }
		db.featureSell = false
		ns.db = nil
		ns.test.Init()
		assert.equal("buy", ns.Side())
		assert.equal("sell", env.VendorFloorCharDB.side)
	end)

	it("Buy off: shift-click stays the game's and nothing of Groups or Crafting runs", function()
		env.IsShiftKeyDown = function() return true end
		env.GetCurrentKeyBoardFocus = function() return nil end
		env.ChatEdit_GetActiveWindow, env.ChatFrameUtil = false, false
		env.items[2589] = { name = "Linen Cloth", classID = 7 }
		Off("buy")
		assert.is_false(ns.ShiftSearch(2589))
		assert.is_false(ns.GroupsHold())
		assert.is_false(ns.Groups.Search({ name = "x", ids = { 2589 } }))
		ns.Groups.SetContinuous(true)
		assert.is_false(ns.Groups.loop.on)
		ns.Groups.Scan.Begin()
		assert.is_nil(ns.Groups.Scan.building)
		assert.is_nil(ns.SellRestock({ id = 2589 }))
		On("buy")
		ns.Groups.Scan.Begin()
		assert.is_table(ns.Groups.Scan.building)
	end)

	it("Buy off ends what runs", function()
		ns.SetSide("shop")
		ns.Groups.LoopStep = function() end
		ns.Groups.SetContinuous(true)
		assert.is_true(ns.Groups.loop.on)
		ns.shop.pending = { kind = "browse", fn = function() end }
		ns.craft.active, ns.craft.list, ns.craft.i = true, {}, 0
		ns.CraftPlan.stepper.list, ns.CraftPlan.stepper.i = { { id = 1, left = 1 } }, 1
		Off("buy")
		assert.is_false(ns.Groups.loop.on)
		assert.is_nil(ns.shop.pending)
		assert.is_falsy(ns.craft.active)
		assert.is_nil(ns.CraftPlan.stepper.list)
	end)

	it("Sell off: the bags are not read and your auctions not asked for", function()
		local reads, asked = 0, 0
		env.C_Container.GetContainerNumSlots = function() reads = reads + 1 return 0 end
		env.C_Container.GetContainerItemInfo = function() return nil end -- SellScan reads only with both
		env.C_AuctionHouse = env.C_AuctionHouse or {}
		ns.sell.sel, ns.sell.all, ns.sell.pending = {}, {}, { fn = function() end }
		Off("sell")
		assert.is_nil(ns.sell.sel)
		assert.is_false(ns.SellBusy())
		ns.Send = function() asked = asked + 1 end
		reads = 0
		ns.SellScan()
		assert.equal(0, ns.SellTodo())
		assert.is_false(ns.OwnQuery())
		assert.equal(0, reads)
		assert.equal(0, asked)
		On("sell")
		ns.SellScan()
		assert.is_true(reads > 0)
	end)

	it("tooltips leave out the watchlist limit with Buy off and the stack value with Sell off", function()
		env.items[2589] = { name = "Linen Cloth", classID = 7, sell = 13 }
		db.tooltip, db.wishlist = true, { [2589] = { max = 100 } }
		local asked = 0
		ns.CheapSlot = function() asked = asked + 1 return nil end
		local bag = 0
		local tip = { lines = {}, AddLine = function() end }
		function tip:AddDoubleLine(left) self.lines[#self.lines + 1] = left end
		function tip:GetOwner() return { GetBagID = function() return bag end, GetID = function() return 1 end } end
		local function Lines()
			tip.lines, bag = {}, bag + 1
			ns.TooltipAddLines(tip, "|Hitem:2589::::::::|h[Linen Cloth]|h")
			return table.concat(tip.lines, ",")
		end
		assert.truthy(Lines():find("Watchlist limit", 1, true))
		assert.equal(1, asked)
		Off("buy")
		Off("sell")
		local out = Lines()
		assert.falsy(out:find("Watchlist limit", 1, true))
		assert.truthy(out:find("Vendor", 1, true))
		assert.equal(1, asked)
		assert.same({ max = 100 }, db.wishlist[2589])
	end)

	it("the bar for the day shows on the Snipe page only, and not without Sell or when switched off", function()
		local todo = ns.SellTodo
		ns.SellTodo = function() return 3 end
		assert.equal("post", ns.DayBar.State().next)
		for _, side in ipairs({ "sell", "shop" }) do
			ns.SetSide(side)
			assert.is_nil(ns.DayBar.State().next)
		end
		ns.SetSide("buy")
		Off("day")
		assert.is_nil(ns.DayBar.State().next)
		On("day")
		assert.equal("post", ns.DayBar.State().next)
		ns.SellTodo = todo
		Off("sell")
		assert.equal(0, ns.DayBar.State().post)
		assert.is_nil(ns.DayBar.State().next)
		On("sell")
	end)

	it("leaves the Snipe page as it is", function()
		local d = { k = "Gauntlet", id = 1, name = "Gauntlet", mode = "vendor", price = 950, vendor = 2140, profit = 1190, count = 1 }
		ns.deals[d.k], ns.order[1] = d, d
		Off("buy")
		Off("sell")
		ns.Refresh()
		assert.is_true(P.panel:IsShown())
		assert.equal(d, P.shown)
		assert.equal(1, ns.SnipeCount())
		assert.same({}, printed)
	end)
end)
