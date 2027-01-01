local wow = require("tests.helpers.wow")

-- Big finds are checked first and shown at once, the round waits (BigFind.lua, round 23).
describe("big finds", function()
	local ns, env, T, db, AH
	local played, printed
	local sent, page, full, listings, visible

	local function Fake(t)
		return setmetatable(t or {}, {
			__index = function(self, k)
				local f = Fake()
				rawset(self, k, f)
				return f
			end,
			__call = function() end,
		})
	end
	local function FakeUI()
		local tabs = {}
		for _, mode in ipairs({ "vendor", "de", "flips", "sell", "craft", "wish", "auctions", "stats" }) do tabs[mode] = Fake({ label = mode }) end
		return Fake({
			IsVisible = function() return visible end,
			IsShown = function() return visible end,
			tabs = tabs,
			hdrCells = {},
		})
	end

	local timers
	local function RunTimers()
		local due = timers
		timers = {}
		for _, fn in ipairs(due) do fn() end
	end
	local function Key(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end
	local function Result(id, price) return { itemKey = Key(id), minPrice = price, totalQuantity = 1 } end
	local function Item(id, sell) env.items[id] = { name = "Item " .. id, quality = 1, classID = 15, sell = sell } end
	-- one auction of the item at this buyout
	local function List(id, buyout) listings[id] = { auctionID = id * 10, buyoutAmount = buyout, quantity = 1 } end
	local function Answer(id) T.handlers.ITEM_SEARCH_RESULTS_UPDATED(Key(id)) end
	local function DealOf(id)
		for _, d in ipairs(T.Deals()) do if d.id == id then return d end end
	end
	local function Printed(text)
		for _, line in ipairs(printed) do if line:find(text, 1, true) then return true end end
		return false
	end

	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua" }, function(e)
			e.VendorFloorDB = {}
		end)
		T = ns.test
		T.Init()
		db = ns.db
		db.tab, db.minProfit, db.minPercent, db.minSlot = "vendor", 100, 0, 0
		env.now = 100
		played, printed, visible = 0, {}, true
		env.PlaySound = function() played = played + 1 end
		env.DEFAULT_CHAT_FRAME = { AddMessage = function(_, s) printed[#printed + 1] = s end }
		-- timers run when the test says so (RunTimers): some re-arm themselves
		timers = {}
		env.C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
		env.GetMoney = function() return 10000000 end
		sent = { browse = 0, more = 0, search = {}, bids = {} }
		page, full, listings = {}, false, {}
		AH = env.C_AuctionHouse
		AH.IsThrottledMessageSystemReady = function() return true end
		AH.SendBrowseQuery = function() sent.browse = sent.browse + 1 end
		AH.RequestMoreBrowseResults = function() sent.more = sent.more + 1 end
		AH.SendSearchQuery = function(key) sent.search[#sent.search + 1] = key.itemID end
		AH.HasFullBrowseResults = function() return full end
		AH.GetBrowseResults = function() return page end
		AH.GetItemKeyInfo = function() return { isCommodity = false } end
		AH.GetNumItemSearchResults = function(key) return listings[key.itemID] and 1 or 0 end
		AH.GetItemSearchResultInfo = function(key) return listings[key.itemID] end
		AH.HasSearchResults = function() return false end
		AH.PlaceBid = function(id) sent.bids[#sent.bids + 1] = id end
		T.SetUI(FakeUI())
		T.handlers.AUCTION_HOUSE_SHOW()
		timers = {} -- the tab set-up after the show is not part of these tests
	end)

	-- a page with a small find (2 s profit) and a big one (30 s profit) in the middle of the browse
	local function BigMidRound()
		Item(7101, 300); List(7101, 100)
		Item(7102, 4000); List(7102, 1000)
		page = { Result(7101, 100), Result(7102, 1000) }
		T.StartScan()
		T.handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
		assert.is_true(T.Scan().paused)
		assert.same({ 7102 }, sent.search)        -- the big one is checked first
		Answer(7102)
	end

	it("pauses the round for a 30s find, checks it first and presents it before the round ends", function()
		BigMidRound()
		local b = T.Buy()
		assert.equal("item_ready", b.state)       -- the buy button is ready for one click
		assert.is_true(b.big)
		assert.equal(7102, b.deal.id)
		assert.is_true(T.Scan().active)            -- the round has not ended
		assert.is_true(T.Scan().paused)
		assert.equal(0, sent.more)
		assert.same({ 7102 }, sent.search)        -- the small one waits
		assert.equal(0, #sent.bids)               -- nothing bought without a click
		assert.is_true(played > 0)                -- the find sound at once
		assert.is_true(Printed("Big find"))
		assert.equal(DealOf(7102), ns.selected)
		-- on top of the list, also when the list is sorted otherwise
		db.sort = { key = "name", desc = true }
		assert.equal(7102, ns.View()[1].id)
		T.Tick()
		assert.same({ 7102 }, sent.search)        -- still waiting for the click
	end)

	it("never holds up the full scan: a click on Full scan lets a waiting big find go", function()
		BigMidRound()
		assert.equal("item_ready", T.Buy().state)
		local replicated = 0
		AH.ReplicateItems = function() replicated = replicated + 1 end
		ns.FullReady = function() return true end
		ns.StartFull()
		assert.is_nil(T.Buy().state)              -- the waiting find is let go, nothing bought
		assert.equal(0, #sent.bids)
		assert.is_true(T.Full().active)           -- the full scan runs
		assert.equal(1, replicated)
	end)

	it("goes on where it stopped after the purchase", function()
		BigMidRound()
		ns.RecordBuy = ns.RecordBuy or function() end -- the ledger (Trade.lua) is not loaded here
		ns.WishBought = ns.WishBought or function() end
		env.VendorFloor_BuyNext()                 -- the player's click
		assert.same({ 71020 }, sent.bids)
		listings[7102] = nil
		T.handlers.AUCTION_HOUSE_PURCHASE_COMPLETED(71020)
		RunTimers()
		assert.is_nil(T.Buy().state)
		assert.is_nil(DealOf(7102))
		T.Tick()                                  -- presentation over, the paused browse goes on
		assert.is_nil(ns.big)
		assert.same({ 7102, 7101 }, sent.search)  -- the small find of the page, not another find opened
		assert.equal("check", T.Buy().purpose)
		Answer(7101)
		assert.is_falsy(T.Scan().paused)
		assert.equal(1, sent.more)                -- the browse asks for its next page
	end)

	-- Ben, Dec 31: "Purchase sent" in the chat, and the purchase never came under "Bought today"
	it("books a purchase without a confirmation when the gold is gone, else says that it was not bought", function()
		local gold, booked = 10000000, {}
		env.GetMoney = function() return gold end
		ns.RecordBuy = function(id, _, cost) booked[#booked + 1] = { id, cost } end
		ns.WishBought = function() end
		BigMidRound()
		local price = T.Buy().buyout
		env.VendorFloor_BuyNext()
		gold = gold - price
		env.now = env.now + 1.5
		listings[7102] = nil
		T.Tick()
		assert.same({ { 7102, price } }, booked)
		RunTimers()
		T.handlers.AUCTION_HOUSE_PURCHASE_COMPLETED(71020) -- late: not a second time
		assert.equal(1, #booked)
		assert.is_false(Printed("Not bought"))
	end)

	it("says it when somebody was faster, and the find shows as missed", function()
		local booked = 0
		env.GetMoney = function() return 10000000 end
		ns.RecordBuy = function() booked = booked + 1 end
		ns.WishBought = function() end
		BigMidRound()
		local d = DealOf(7102)
		local gone
		ns.FindGone = function(x) if not x.mine then gone = x end end
		env.VendorFloor_BuyNext()
		ns.RemoveDeal(d)
		env.now = env.now + 6
		RunTimers()
		assert.equal(0, booked)
		assert.is_true(Printed("Not bought"))
		assert.equal(d, gone)
		T.handlers.AUCTION_HOUSE_PURCHASE_COMPLETED(71020) -- confirmed after all
		assert.equal(1, booked)
	end)

	it("goes on after the player lets it go (20 s without a click)", function()
		BigMidRound()
		env.now = env.now + 25
		T.Tick()                                  -- the watchdog lets go of the ready find
		T.Tick()
		assert.same({ 7102, 7101 }, sent.search)
		assert.is_not_nil(DealOf(7102))           -- still listed, bought later with a click
	end)

	it("goes on when the player clicks another find instead", function()
		BigMidRound()
		local other = { k = "7199:0:0:0", key = Key(7199), id = 7199, name = "Other", mode = "vendor",
			vendor = 500, price = 100, count = 1, profit = 400 }
		Item(7199, 500)
		T.AddDeal(other)
		ns.Select(other)
		assert.is_falsy(T.Buy().big)
		T.Tick()
		assert.is_nil(ns.big)
	end)

	-- A player clicked a find to look at it and had bought it (Dec 30): only the button that says Buy buys.
	it("never buys on selecting a find, also one checked a moment ago", function()
		Item(7199, 500)
		local d = { k = "7199:0:0:0", key = Key(7199), id = 7199, name = "Fish", mode = "vendor",
			vendor = 500, price = 100, count = 1, profit = 400, bestAt = env.now,
			best = { auctionID = 71990, buyout = 100, quantity = 1, vendor = 500 } }
		T.AddDeal(d)
		ns.Select(d)
		ns.Select(d)                              -- a double-click on the row
		assert.equal(0, #sent.bids)
		assert.equal("item_ready", T.Buy().state)
		assert.same({}, sent.search)              -- ready without a new search
		env.VendorFloor_BuyNext()                 -- the button says Buy now
		assert.same({ 71990 }, sent.bids)
	end)

	it("the button that says Buy buys a find checked before with one press", function()
		Item(7199, 500)
		local d = { k = "7199:0:0:0", key = Key(7199), id = 7199, name = "Fish", mode = "vendor",
			vendor = 500, price = 100, count = 1, profit = 400, bestAt = env.now,
			best = { auctionID = 71990, buyout = 100, quantity = 1, vendor = 500 } }
		T.AddDeal(d)
		ns.selected = d
		env.VendorFloor_BuyNext()
		assert.same({ 71990 }, sent.bids)
	end)

	it("lets a small find wait for the end of the round as before", function()
		Item(7101, 300); List(7101, 100)
		page = { Result(7101, 100) }
		T.StartScan()
		T.handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
		assert.same({ 7101 }, sent.search)
		Answer(7101)
		assert.is_not_nil(DealOf(7101))           -- listed
		assert.is_nil(T.Buy().state)              -- not made ready, nothing waits
		assert.is_false(Printed("Big find"))
		assert.equal(1, sent.more)                -- the browse went straight on
	end)

	it("checks the biggest first and presents it while the rest of the check queue waits", function()
		Item(7111, 300); List(7111, 100)
		Item(7112, 4000); List(7112, 1000)
		Item(7113, 9000); List(7113, 1000)
		full = true                               -- one page, then the round's checks
		page = { Result(7111, 100), Result(7112, 1000), Result(7113, 1000) }
		T.StartScan()
		T.handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
		assert.is_false(T.Scan().active)
		assert.same({ 7113 }, sent.search)        -- biggest first
		Answer(7113)
		assert.equal("item_ready", T.Buy().state)
		assert.same({ 7113 }, sent.search)
		env.now = env.now + 25
		T.Tick()
		T.Tick()
		assert.same({ 7113, 7112 }, sent.search)  -- then the next big one
		Answer(7112)
		assert.equal("item_ready", T.Buy().state)
		env.now = env.now + 25
		T.Tick()
		T.Tick()
		assert.same({ 7113, 7112, 7111 }, sent.search)
	end)

	it("takes a big candidate out of an unsorted queue first (quick and watchlist rounds)", function()
		local q = {
			{ k = "a", vendor = 300, browsePrice = 100 },
			{ k = "b", vendor = 4000, browsePrice = 1000 },
			{ k = "c", vendor = 9000, browsePrice = 1000 },
		}
		assert.equal("c", ns.TakeBig(q).k)
		assert.equal("b", ns.TakeBig(q).k)
		assert.is_nil(ns.TakeBig(q))
		assert.equal(1, #q)
	end)

	it("only announces when the Profit side is not on screen: the round goes on", function()
		visible = false
		BigMidRound()
		assert.equal("check", T.Buy().purpose)     -- not made ready
		assert.is_true(Printed("Open VendorFloor's Snipe page"))
		assert.same({ 7102, 7101 }, sent.search)  -- straight on with the next check
	end)

	it("counts the profit only, not how far a price is below the value (2.1: one rule, seen on the page)", function()
		assert.is_nil(ns.BigScore({ vendor = 1000, browsePrice = 100 }))
		assert.equal(2500, ns.BigScore({ vendor = 4000, browsePrice = 1500 }))
		-- checked: all units count for the profit
		assert.equal(3000, ns.BigScore({ vendor = 1000, price = 900, profit = 3000 }, true))
	end)

	it("follows the threshold settings", function()
		local d = { vendor = 4000, browsePrice = 1000 }
		assert.equal(3000, ns.BigScore(d))
		db.bigProfit = 5000                       -- 50 s
		db.bigPercent = 50                        -- the old second rule (75 % below its value) is gone
		assert.is_nil(ns.BigScore(d))
		db.bigProfit = 0
		assert.is_nil(ns.BigScore(d))
		db.bigProfit = 2500
		db.bigOn = false                          -- switched off: nothing is big
		assert.is_nil(ns.BigScore(d))
	end)

	it("only vendor finds count as big: a big watchlist find waits for the round (Ben, Dec 25)", function()
		Item(7121, 0)
		db.wishlist = { [7121] = { max = 5000 } }
		List(7121, 1000)
		page = { Result(7121, 1000) }
		T.StartScan()
		T.handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
		Answer(7121)
		assert.is_falsy(T.Buy().big)
		assert.is_nil(ns.big)
		assert.equal("vendor", db.tab)
	end)

	it("shows the same find at the same price only once", function()
		BigMidRound()
		local d = DealOf(7102)
		env.now = env.now + 25
		T.Tick()
		assert.is_false(ns.PresentBig(d))
	end)
end)
