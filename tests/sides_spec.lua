local wow = require("tests.helpers.wow")

-- The window's two sides, Buy and Sell (#113, Sides.lua).
describe("Buy | Sell sides (#113)", function()
	local ns, env, db, charDB

	local function Load(side)
		charDB = { side = side }
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sales.lua", "Sell.lua", "Auctions.lua" },
			function(e)
				e.VendorFloorDB = { tab = "de" }
				e.VendorFloorCharDB = charDB
				e.Enum = e.Enum or {}
				rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			end)
		ns.test.Init()
		db = ns.db
	end

	before_each(function() Load(nil) end)

	it("opens on Buy on first use, on the tab the account had", function()
		assert.equal("buy", ns.Side())
		assert.equal("vendor", db.tab) -- (Snipe had a tab "de" until Dec 29)
		assert.equal("vendor", ns.BuyTab())
	end)

	it("remembers the side per character", function()
		ns.SetSide("sell")
		assert.equal("sell", charDB.side)
		Load("sell")
		assert.equal("sell", ns.Side())
		assert.equal("sell", db.tab)
		assert.equal("vendor", ns.BuyTab()) -- the Buy side keeps its tab meanwhile
	end)

	it("keeps each side's tab, scroll position and status line across switches", function()
		ns.offset = 5
		ns.BuyStatus("buy line")
		ns.SetSide("sell")
		assert.equal("sell", db.tab)
		assert.equal(0, ns.offset)
		assert.equal("", ns.statusText)
		ns.SetSellPage("auctions")
		ns.offset = 2
		ns.SellStatus("sell line")
		ns.BuyStatus("a later buy line") -- waits on the Buy side
		assert.equal("sell line", ns.statusText)
		ns.SetSide("buy")
		assert.equal("vendor", db.tab) -- (Snipe had a tab "de" until Dec 29)
		assert.equal(5, ns.offset)
		assert.equal("a later buy line", ns.statusText)
		ns.ToggleSide()
		ns.ToggleSide()
		assert.equal("auctions", ns.SellPage())
		assert.equal(2, ns.offset)
		assert.equal("sell line", ns.statusText)
	end)

	it("keeps the Buy side's selection and the Sell side's selection apart", function()
		local find = { k = "x", mode = "de" }
		ns.selected = find
		ns.SetSide("sell")
		ns.sell.sel = { id = 7000 }
		ns.SetSide("buy")
		assert.equal(find, ns.selected)
		ns.SetSide("sell")
		assert.same({ id = 7000 }, ns.sell.sel)
	end)

	it("leaves a running scan running; continuous mode never checks the crafting prices", function()
		ns.scan.active = true
		ns.SetSide("sell")
		assert.is_true(ns.scan.active)
		assert.is_true(ns.BuyRunning())
		db.buyTab = "craft"
		local wish = 0
		ns.StartCraftScan = function() wish = wish + 1 return true end
		ns.scan.active = false
		ns.NextRound()
		assert.equal(0, wish)
	end)

	it("continuous mode holds its next round while the Sell side searches", function()
		ns.SetSide("sell")
		db.buyTab = "craft"
		local wish = 0
		ns.StartCraftScan = function() wish = wish + 1 return true end
		env.now = 100
		ns.sell.search = { id = 7000 }
		ns.NextRound()
		assert.equal(0, wish)
		assert.equal(101, ns.scan.nextAt)
	end)

	it("the key presses the gold button on screen, never one hidden or greyed", function()
		local pressed = {}
		local function Button(name)
			local b = { visible = true, enabled = true }
			function b:IsVisible() return self.visible end
			function b:IsEnabled() return self.enabled end
			function b:GetScript() return function() pressed[#pressed + 1] = name end end
			return b
		end
		ns.ahOpen = true
		ns.SetSide("sell")
		ns.ui = { action = Button("sell") }
		env.VendorFloor_BuyNext()
		assert.same({ "sell" }, pressed)
		ns.ui.action.enabled = false
		env.VendorFloor_BuyNext()
		assert.same({ "sell" }, pressed)
		assert.is_nil(ns.buy.state)
		-- the Buy side: the first one shown, usable and wanted
		ns.Side = function() return "shop" end
		ns.shop.tab = "Search"
		local hidden = ns.GoldButton(Button("hidden"))
		hidden.visible = false
		ns.GoldButton(Button("not now"), function() return false end)
		ns.GoldButton(Button("buy"))
		ns.GoldButton(Button("second"))
		env.VendorFloor_BuyNext()
		assert.same({ "sell", "buy" }, pressed)
	end)

	it("lets go of a purchase waiting for its click when Sell is shown", function()
		ns.buy.state, ns.buy.deal, ns.buy.qty = "item_ready", { k = "x", mode = "de", id = 7000 }, 1
		ns.SetSide("sell")
		assert.is_nil(ns.buy.state)
		assert.equal("Switched to Sell: the purchase waiting for its click was let go.", ns.sideStatus.buy)
	end)

	it("a Sell search waits for the Buy scan and goes out once it stops", function()
		ns.ahOpen = true
		ns.SetSide("sell")
		ns.scan.active = true
		assert.is_false(ns.SellSearch({ id = 7000 }))
		assert.equal(ns.SellSearch, ns.sell.pending.fn)
		assert.equal("Sniping: the search waits until the round is done.", ns.statusText)
		assert.is_true(ns.SellBusy())
		local got
		ns.SellWait(function(arg) got = arg end, 7, "waiting")
		ns.SellPendingTick()
		assert.is_nil(got) -- the scan still holds the auction house
		ns.scan.active = false
		ns.SellPendingTick()
		assert.equal(7, got)
		assert.is_nil(ns.sell.pending)
	end)

	it("a waiting Sell search is dropped when the auction house closes", function()
		ns.SellWait(function() error("must not run") end, nil, "waiting")
		ns.ahOpen = false
		ns.SellPendingTick()
		assert.is_nil(ns.sell.pending)
	end)

	it("the Buy side's tab falls back to Vendor when Market Flips are off", function()
		ns.SetSide("sell")
		db.buyTab = "flips"
		ns.FlipsOn = function() return false end
		assert.equal("vendor", ns.BuyTab())
		ns.SetSide("buy")
		assert.equal("vendor", db.tab)
	end)

	describe("Start on (db.startTab)", function()
		it("keeps the last side and page by default", function()
			ns.SetSide("sell")
			ns.SetSellPage("auctions")
			ns.SetSide("buy")
			assert.equal("last", ns.StartTab())
			ns.test.handlers.AUCTION_HOUSE_SHOW()
			assert.equal("buy", ns.Side())
		end)

		it("opens Sell > Sell when the auction house opens", function()
			ns.SetSide("sell")
			ns.SetSellPage("auctions")
			ns.SetSide("buy")
			db.startTab = "sell"
			ns.test.handlers.AUCTION_HOUSE_SHOW()
			assert.equal("sell", ns.Side())
			assert.equal("sell", ns.SellPage())
		end)

		it("opens Sell > Your auctions, Profit and Buy as chosen", function()
			db.startTab = "auctions"
			ns.test.handlers.AUCTION_HOUSE_SHOW()
			assert.equal("sell", ns.Side())
			assert.equal("auctions", ns.SellPage())
			db.startTab = "profit"
			ns.test.handlers.AUCTION_HOUSE_SHOW()
			assert.equal("buy", ns.Side())
			assert.equal("vendor", db.tab) -- (Snipe had a tab "de" until Dec 29)
			db.startTab = "search"
			ns.ApplyStartTab()
			assert.equal("shop", ns.Side())
		end)

		it("treats an unknown value as Last used", function()
			db.startTab = "nonsense"
			assert.equal("last", ns.StartTab())
		end)
	end)
end)

