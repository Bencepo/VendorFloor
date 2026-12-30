local wow = require("tests.helpers.wow")

-- Your auctions on the Sell tab (#97): undercut check on a click, cancel one per click.
describe("Sell tab: your auctions (#97)", function()
	local ns, env, db, AH, owned, sent, queried, cancels, timers, S, O

	before_each(function()
		owned, sent, cancels, timers, queried = {}, {}, {}, {}, 0
		ns, env = wow.Load("VendorFloor",
			{ "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sales.lua", "Sell.lua", "Auctions.lua", "AuctionsSum.lua" },
			function(e)
				e.VendorFloorDB = {}
				e.Enum = e.Enum or {}
				rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
				rawset(e.Enum, "AuctionStatus", { Active = 0, Sold = 1 })
				e.C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
			end)
		env.IsShiftKeyDown = function() return false end
		ns.test.Init()
		db = ns.db
		S, O = ns.sell, ns.own
		AH = env.C_AuctionHouse
		rawset(AH, "IsThrottledMessageSystemReady", function() return true end)
		rawset(AH, "QueryOwnedAuctions", function() queried = queried + 1 end)
		rawset(AH, "GetNumOwnedAuctions", function() return #owned end)
		rawset(AH, "GetOwnedAuctionInfo", function(i) return owned[i] end)
		rawset(AH, "SendSearchQuery", function(key) sent[#sent + 1] = key end)
		rawset(AH, "CanCancelAuction", function(id) return id ~= 99 end)
		rawset(AH, "GetCancelCost", function() return 0 end)
		rawset(AH, "CancelAuction", function(id) cancels[#cancels + 1] = id end)
		rawset(AH, "CalculateCommodityDeposit", function(_, dur, qty) return 10 * dur * qty end)
		rawset(AH, "CalculateItemDeposit", function(_, dur) return 500 * dur end)
		ns.ahOpen = true
		env.items[7000] = { name = "Silk Cloth", quality = 1, sell = 150, stack = 200 }
		env.items[7002] = { name = "Bronze Sword", quality = 2, sell = 900, stack = 1, classID = 2 }
		env.items[7004] = { name = "Iron Bar", quality = 1, sell = 50, stack = 200 }
	end)

	-- unit: the price per unit; the game gives a commodity auction's whole amount
	local function Owned(auctionID, id, qty, buyout, status)
		if id == 7000 or id == 7004 then buyout = buyout * qty end
		owned[#owned + 1] = { auctionID = auctionID, itemKey = { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 },
			quantity = qty, buyoutAmount = buyout, status = status or 0, timeLeftSeconds = 5 * 3600 }
	end

	local function Show()
		ns.SetSellPage("auctions")
		ns.ownTest.ReadNow() -- OWNED_AUCTIONS_UPDATED, read at once (the event is coalesced)
	end

	-- Ben, Dec 28: "the search for the auction takes minutes"
	it("an item opened on the Buy side goes before the check, which goes on afterwards", function()
		Owned(1, 7000, 20, 100)
		Owned(2, 7002, 1, 5000)
		Show()
		assert.is_true(ns.OwnCheck())
		assert.equal(1, #sent)
		local asking = true
		ns.shop = { Asking = function() return asking end }
		assert.is_true(ns.OwnYield())
		assert.is_true(ns.OwnChecking())
		local before = #timers
		for i = 1, before do timers[i]() end
		assert.equal(1, #sent) -- nothing of ours while the item is asked for
		asking = false
		for i = before + 1, #timers do timers[i]() end
		assert.equal(2, #sent)
		assert.same(sent[1], sent[2]) -- the same item again, none left out
	end)

	-- Ben, Dec 30: a part of a stack sold and "in the mail" stayed as it was
	it("a part of a stack sold: its gold is in the mail, also after a new visit", function()
		Owned(1, 7000, 20, 100)
		Show()
		assert.equal(0, ns.OwnSums().mail)
		owned = {}
		Owned(1, 7000, 15, 100)
		ns.ownTest.ReadNow()
		assert.equal(475, ns.OwnSums().mail)
		assert.equal(1500, ns.OwnSums().sale)
		ns.ownTest.ReadNow()
		assert.equal(475, ns.OwnSums().mail)
		ns.ownTest.OnEvent(nil, "AUCTION_HOUSE_CLOSED")
		owned = {}
		Owned(1, 7000, 10, 100) -- five more sold meanwhile
		ns.ownTest.ReadNow()
		assert.equal(950, ns.OwnSums().mail)
		-- the rest: the list gives the whole auction, or only what was left
		owned = {}
		Owned(1, 7000, 20, 100, 1)
		ns.ownTest.ReadNow()
		assert.equal(1900, ns.OwnSums().mail)
		owned = {}
		Owned(1, 7000, 10, 100, 1)
		ns.ownTest.ReadNow()
		assert.equal(1900, ns.OwnSums().mail)
	end)

	it("colours a name by its quality when the link has no colour, once its data is there", function()
		env.ITEM_QUALITY_COLORS = { [1] = { r = 1, g = 1, b = 1 }, [2] = { r = 0.12, g = 1, b = 0 } }
		Owned(1, 7002, 1, 5000)
		Owned(2, 7099, 1, 5000)
		owned[1].itemLink = "|Hitem:7002|h[Bronze Sword]|h"
		Show()
		local r
		for _, row in ipairs(O.rows) do if row.auctionID == 1 then r = row end end
		assert.equal("|cff1fff00|Hitem:7002|h[Bronze Sword]|h|r", (ns.OwnColumns(r)))
		-- a link with its own colour is left alone
		r.link = "|cnIQ2:|Hitem:7002|h[Bronze Sword]|h|r"
		assert.equal(r.link, (ns.OwnColumns(r)))
		-- data not there yet: read again when it arrives
		for _, row in ipairs(O.rows) do if row.auctionID == 2 then r = row end end
		assert.equal("item:7099", (ns.OwnColumns(r)))
		env.items[7099] = { name = "Green Ring", quality = 2, sell = 10, classID = 4 }
		ns.ownTest.OnEvent(nil, "GET_ITEM_INFO_RECEIVED", 7099)
		ns.ownTest.ReadNow()
		for _, row in ipairs(O.rows) do if row.auctionID == 2 then r = row end end
		assert.truthy(ns.OwnColumns(r):find("^|c.-%[?Green Ring"))
	end)

	local function Row(auctionID)
		for _, r in ipairs(O.rows) do if r.auctionID == auctionID then return r end end
	end

	-- a commodity search answer: { unit price, quantity, own units, owner name, warband only } per row
	local function Answer(id, list)
		rawset(AH, "GetNumCommoditySearchResults", function() return #list end)
		rawset(AH, "GetCommoditySearchResultInfo", function(_, i)
			local e = list[i]
			return { unitPrice = e[1], quantity = e[2], numOwnerItems = e[3] or 0, owners = { e[4] or "" },
				containsAccountItem = e[5] or false, totalNumberOfOwners = 1 }
		end)
		ns.ownTest.OnEvent(nil, "COMMODITY_SEARCH_RESULTS_UPDATED", id)
	end

	-- runs the timers queued so far (not the ones they queue in turn)
	local function RunTimers()
		local now = timers
		timers = {}
		for _, fn in ipairs(now) do fn() end
	end

	it("sorts by the clicked column, both ways, and remembers it", function()
		Owned(11, 7000, 20, 1500)
		Owned(12, 7002, 1, 90000)
		Owned(13, 7004, 5, 300)
		Show()
		db.tab = "sell"
		local function Names()
			ns.OwnRefresh()
			local out = {}
			for i, r in ipairs(O.rows) do out[i] = r.id end
			return out
		end
		assert.same({ 7002, 7004, 7000 }, Names())
		ns.SortBy("price")
		assert.same({ 7004, 7000, 7002 }, Names())
		ns.SortBy("price")
		assert.same({ 7002, 7000, 7004 }, Names())
		ns.SortBy("qty")
		assert.same({ 7000, 7004, 7002 }, Names())
		assert.same({ key = "qty", desc = true }, db.ownSort)
		ns.SortBy("profit") -- time left is equal: by name
		assert.same({ 7002, 7004, 7000 }, Names())
		ns.SortBy("value") -- nothing checked yet: by name
		assert.same({ 7002, 7004, 7000 }, Names())
		assert.is_nil(db.sellSort)
	end)

	it("lists your active auctions with their price per unit and the deposit of the post", function()
		ns.salesTest.OnPost({ id = 7000 }, 20, 1500, 2, true) -- deposit 400
		Owned(11, 7000, 20, 1500)
		Owned(12, 7002, 1, 90000)
		Owned(13, 7004, 5, 300, 1) -- sold: waits for its mail, not listed
		Show()
		assert.equal(1, queried)
		assert.equal("auctions", ns.SellPage())
		assert.equal(2, #O.rows)
		assert.equal(1500, Row(11).unit)
		assert.equal(400, Row(11).deposit)
		assert.equal(90000, Row(12).unit)
		assert.is_nil(Row(12).deposit) -- posted before VendorFloor kept deposits
		assert.is_nil(ns.OwnState(Row(11))) -- not checked yet
		local name, price, low, gap, left, qty = ns.SellColumns(Row(11))
		assert.truthy(name:find("Silk Cloth", 1, true))
		assert.equal(ns.Money(1500), price)
		assert.equal("–", low)
		assert.equal("–", gap)
		assert.equal("5 h", left)
		assert.equal("20×", qty)
	end)

	it("a click on Check searches each item once and marks the undercut auctions", function()
		Owned(11, 7000, 20, 1500)
		Owned(12, 7000, 10, 1400)
		Owned(14, 7004, 5, 300)
		Show()
		assert.is_true(ns.OwnCheck())
		assert.equal(1, #sent) -- one search at a time, in the order of the list (Iron Bar first)
		assert.equal(7004, sent[1].itemID)
		assert.is_true(ns.OwnBusy())
		Answer(7004, {})
		assert.equal(2, #sent)
		assert.equal(7000, sent[2].itemID)
		-- your own 1400 and a warband alt's 1300 do not count; another player sells at 1450
		Answer(7000, { { 1300, 5, 0, "Alt", true }, { 1400, 10, 10 }, { 1450, 30, 0, "Rival" } })
		assert.is_false(ns.OwnChecking())
		local state, low, gap, seller = ns.OwnState(Row(11))
		assert.equal("under", state)
		assert.equal(1450, low)
		assert.equal(50, gap)
		assert.equal("Rival", seller)
		assert.equal("lowest", (ns.OwnState(Row(12))))
		assert.equal("lowest", (ns.OwnState(Row(14))))
		assert.is_nil(select(2, ns.OwnState(Row(14)))) -- nobody else sells it
		local _, under = ns.OwnRefresh()
		assert.equal(1, under)
		-- the check never cancels anything
		assert.equal(0, #cancels)
	end)

	it("waits for the data of your items: a result never loses its auction (Ben, Dec 29)", function()
		local item = env.items[7002]
		Owned(16, 7002, 1, 80000)
		owned[1].itemLink = "|Hitem:7002::|h[Bronze Sword of the Bear]|h"
		env.items[7002] = nil
		Show()
		assert.is_true(Row(16).unknown)
		assert.is_true(ns.OwnCheck())
		assert.is_false(ns.OwnChecking())
		assert.equal(0, #sent)
		env.items[7002] = item
		timers[#timers]()
		assert.is_true(ns.OwnChecking())
		assert.equal(1, #sent)
		-- the key of a result does not hang on whether the base item is known
		local before = Row(16).skey
		ns.itemKept[7002], env.items[7002] = nil, nil
		ns.ownTest.ReadNow()
		assert.equal(before, Row(16).skey)
		-- data that never comes holds it up for a few seconds only
		ns.OwnStop()
		assert.is_true(ns.OwnCheck())
		env.now = env.now + 4
		timers[#timers]()
		assert.is_true(ns.OwnChecking())
	end)

	-- Ben, Dec 29: 102 auctions one by one, with sniping on, took minutes
	describe("the quick look", function()
		local asked, browse
		before_each(function()
			asked, browse = {}, {}
			rawset(AH, "SearchForItemKeys", function(keys) asked[#asked + 1] = keys end)
			rawset(AH, "HasFullBrowseResults", function() return true end)
			rawset(AH, "GetBrowseResults", function() return browse end)
			for i = 1, 60 do
				env.items[8000 + i] = { name = ("Ring %02d"):format(i), quality = 2, sell = 100, stack = 1, classID = 4 }
				Owned(100 + i, 8000 + i, 1, 5000)
			end
			Show()
		end)
		local function Look(under)
			browse = {}
			for i, key in ipairs(asked[#asked]) do browse[i] = { itemKey = key, minPrice = under[key.itemID] or 5000 } end
			ns.ownTest.OnEvent(nil, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
		end

		it("asks for 50 at once, one by one only what has a lower price", function()
			assert.is_true(ns.OwnCheck())
			assert.equal(50, #asked[1])
			assert.equal(0, #sent)
			Look({ [8007] = 4000 })
			assert.equal(10, #asked[2])
			Look({})
			assert.equal(1, #sent)
			assert.equal(8007, sent[1].itemID)
			local list = { { auctionID = 9, buyoutAmount = 4000, quantity = 1 } }
			rawset(AH, "GetNumItemSearchResults", function() return #list end)
			rawset(AH, "GetItemSearchResultInfo", function(_, i) return list[i] end)
			ns.ownTest.OnEvent(nil, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 8007 })
			assert.is_false(ns.OwnChecking())
			assert.equal("under", (ns.OwnState(Row(107))))
			assert.equal("lowest", (ns.OwnState(Row(108))))
			assert.truthy(select(3, ns.OwnColumns(Row(108))):find("≥", 1, true))
		end)

		it("a page of the stopped round is not the answer; without one it goes one by one", function()
			ns.OwnCheck()
			browse = { { itemKey = { itemID = 1 }, minPrice = 5 } }
			ns.ownTest.OnEvent(nil, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
			assert.equal(0, #sent)
			for i = 1, #timers do timers[i]() end
			assert.equal(1, #sent)
			assert.equal(1, #asked)
		end)

		it("the full scan goes first, the same items are asked again after it", function()
			ns.OwnCheck()
			ns.OwnMakeWay()
			timers[#timers]()
			assert.equal(2, #asked)
			assert.equal(50, #asked[2])
			assert.equal(asked[1][1].itemID, asked[2][1].itemID)
		end)

		it("a click before your auctions were read starts the check by itself", function()
			ns.own.read = false
			assert.is_false(ns.OwnCheck())
			assert.is_false(ns.OwnChecking())
			ns.ownTest.ReadNow()
			assert.is_true(ns.OwnChecking())
		end)
	end)

	it("sniping steps aside for a search of the Sell list and comes back after it", function()
		ns.SetSellPage("sell")
		ns.scan.active, db.loop = true, true
		assert.is_true(ns.SnipePause())
		assert.is_false(ns.scan.active)
		assert.is_true(ns.scan.nextAt >= env.GetTime() + 8)
		-- without continuous mode nothing is stopped, and a full scan is waited for
		ns.scan.active, db.loop = true, false
		assert.is_false(ns.SnipePause())
		db.loop, ns.full.active = true, true
		assert.is_false(ns.SnipePause())
	end)

	it("skips an item without an answer and stops on a second click", function()
		Owned(11, 7000, 20, 1500)
		Owned(14, 7004, 5, 300)
		Show()
		ns.OwnCheck()
		RunTimers() -- the wait for 7000 runs out: next item
		assert.equal(2, #sent)
		ns.OwnCheck() -- a click while it runs: stop
		assert.is_false(ns.OwnChecking())
		RunTimers()
		assert.equal(2, #sent)
	end)

	it("does not check while the Sell tab searches or posts", function()
		Owned(11, 7000, 20, 1500)
		Show()
		S.search = { row = {} }
		assert.is_false(ns.OwnCheck())
		assert.equal(0, #sent)
	end)

	it("cancels only the selected auction on a click of the button and shows the deposit lost", function()
		env.IsShiftKeyDown = function() return true end -- not checked: greyed
		ns.RecordBuy(7000, 20, 20000, 30000, "flips")
		ns.salesTest.OnPost({ id = 7000 }, 20, 1500, 2, true) -- deposit 400
		Owned(11, 7000, 20, 1500)
		Show()
		assert.equal("Check for undercuts", (ns.OwnActionState())) -- nothing selected, nothing checked
		assert.equal(0, #cancels)
		ns.SellClick({ sell = Row(11) }, "LeftButton")
		assert.equal(0, #cancels) -- selecting cancels nothing
		local text, enabled = ns.OwnActionState()
		assert.is_true(enabled)
		assert.truthy(text:find(ns.Money(400), 1, true))
		ns.SellAction() -- the button
		assert.same({ 11 }, cancels)
		ns.SellAction() -- waiting for the answer: no second cancel
		assert.same({ 11 }, cancels)
		ns.ownTest.OnEvent(nil, "AUCTION_CANCELED", 11)
		assert.is_nil(Row(11))
		assert.is_nil(O.cancelling)
		assert.equal(0, #db.open) -- the post is over
		assert.equal(400, db.fliptotal.deposits) -- off the flip profit (7a)
		assert.equal(1, queried) -- nothing is read again after a cancel (Dec 25)
	end)

	it("the big button checks, then cancels the next undercut auction, one per click (#119)", function()
		Owned(11, 7000, 20, 1500)
		Owned(12, 7000, 10, 1400)
		Owned(14, 7004, 5, 300)
		Show()
		local text, enabled = ns.OwnActionState()
		assert.equal("Check for undercuts", text)
		assert.is_true(enabled)
		ns.SellAction() -- runs Check
		assert.is_true(ns.OwnChecking())
		assert.equal("Stop the check (1 of 2)", (ns.OwnActionState()))
		Answer(7004, {})
		Answer(7000, { { 1450, 30, 0, "Rival" } })
		assert.is_false(ns.OwnChecking())
		assert.equal("Cancel next undercut (1)", (ns.OwnActionState()))
		-- a selected auction goes first; a second click on it deselects
		ns.SellClick({ sell = Row(14) }, "LeftButton")
		assert.truthy((ns.OwnActionState()):find("^Cancel %("))
		ns.SellClick({ sell = Row(14) }, "LeftButton")
		assert.is_nil(O.sel)
		ns.SellAction()
		assert.same({ 11 }, cancels) -- the undercut one, not the matched or lowest ones
		ns.ownTest.OnEvent(nil, "AUCTION_CANCELED", 11)
		assert.equal(Row(12), O.sel) -- the next one of the list, though not undercut
		assert.equal("lowest", ns.OwnHeld())
		assert.is_false(ns.SellAction())
		assert.same({ 11 }, cancels)
		ns.SellClick({ sell = O.sel }, "LeftButton") -- deselect
		assert.equal("Check for undercuts", (ns.OwnActionState()))
	end)

	it("the same price is matched, not undercut; single auctions tell how many others are newer (#119)", function()
		Owned(11, 7000, 20, 1500)
		Owned(15, 7002, 1, 90000) -- 5 h left
		Show()
		ns.OwnCheck() -- the sword first (by name)
		-- the sword: three others at your price, one of them posted later (more time left)
		local results = {
			{ buyoutAmount = 90000, quantity = 1, timeLeftSeconds = 20 * 3600 },
			{ buyoutAmount = 90000, quantity = 1, timeLeftSeconds = 2 * 3600 },
			{ buyoutAmount = 90000, quantity = 1, timeLeftSeconds = 5 * 3600 },
			{ buyoutAmount = 95000, quantity = 1, timeLeftSeconds = 23 * 3600 },
			-- your own auction, as the game lists it among them
			{ buyoutAmount = 90000, quantity = 1, timeLeftSeconds = 5 * 3600, containsOwnerItem = true },
		}
		rawset(AH, "GetNumItemSearchResults", function() return #results end)
		rawset(AH, "GetItemSearchResultInfo", function(_, i) return results[i] end)
		ns.ownTest.OnEvent(nil, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 7002 })
		Answer(7000, { { 1500, 30, 0, "Rival" }, { 1600, 5 } })
		local state, low, gap, _, n, newer = ns.OwnState(Row(11))
		assert.equal("matched", state)
		assert.equal(1500, low)
		assert.equal(0, gap)
		assert.equal(30, n) -- units of a commodity
		assert.is_nil(newer) -- the game does not say for commodities
		state, _, _, _, n, newer = ns.OwnState(Row(15))
		assert.equal("matched", state)
		assert.equal(3, n)
		assert.equal(1, newer)
		assert.truthy(select(4, ns.SellColumns(Row(15))):find("matched, 1 newer", 1, true))
		local _, under = ns.OwnRefresh()
		assert.equal(0, under)
		assert.equal("Check for undercuts", (ns.OwnActionState()))
	end)

	it("a cancelled post of something not bought as a flip leaves the Market Flips totals alone", function()
		env.IsShiftKeyDown = function() return true end -- not checked: greyed
		ns.salesTest.OnPost({ id = 7004 }, 5, 300, 1, true)
		Owned(14, 7004, 5, 300)
		Show()
		ns.SellClick({ sell = Row(14) }, "LeftButton")
		ns.SellAction()
		ns.ownTest.OnEvent(nil, "AUCTION_CANCELED", 14)
		assert.is_nil(db.fliptotal)
		assert.equal(0, #db.open)
	end)

	it("does not cancel what the game says cannot be cancelled", function()
		Owned(99, 7000, 20, 1500)
		Show()
		ns.SellClick({ sell = Row(99) }, "LeftButton")
		assert.is_false(ns.OwnCancel())
		assert.equal(0, #cancels)
	end)

	it("the bags view stays as it was", function()
		Owned(11, 7000, 20, 1500)
		Show()
		ns.SetSellPage("sell")
		assert.equal("sell", ns.SellPage())
		ns.SellAction() -- nothing selected in the bags: no cancel
		assert.equal(0, #cancels)
	end)

	-- Dec 26 (Ben): a selected auction, and after its cancel the next one in the list's order
	describe("selection", function()
		-- the rows are not checked: a plain click of the greyed button cancels nothing
		before_each(function() env.IsShiftKeyDown = function() return true end end)
		-- by name: Bronze Sword 15, Iron Bar 14, Silk Cloth 11 and 12
		local function Four()
			Owned(11, 7000, 20, 1500)
			Owned(12, 7000, 10, 1400)
			Owned(14, 7004, 5, 300)
			Owned(15, 7002, 1, 90000)
			Show()
			db.tab = "sell"
			ns.OwnRefresh()
		end

		local function Cancel(id)
			ns.SellAction()
			assert.equal(id, cancels[#cancels])
			ns.ownTest.OnEvent(nil, "AUCTION_CANCELED", id)
		end

		it("stays on its auction across a re-sort and a new read of the list", function()
			Four()
			ns.SellClick({ sell = Row(14) }, "LeftButton")
			ns.SortBy("price")
			ns.OwnRefresh()
			assert.equal(14, O.sel.auctionID)
			ns.SortBy("qty")
			ns.ownTest.ReadNow()
			ns.OwnRefresh()
			assert.equal(Row(14), O.sel)
		end)

		it("goes to the next row in the current order after a cancel", function()
			Four()
			db.ownSort = { key = "qty", desc = false } -- 1 (15), 5 (14), 10 (12), 20 (11)
			ns.OwnRefresh()
			ns.SellClick({ sell = Row(14) }, "LeftButton")
			Cancel(14)
			assert.equal(Row(12), O.sel)
			assert.same({ 14 }, cancels)
		end)

		it("prefers the next row worth cancelling over the one right behind", function()
			Four()
			O.results[Row(11).skey] = { low = 1450, at = 0, commodity = true, levels = { { 1450, 500 } } }
			assert.equal("cancel", ns.OwnVerdict(Row(11)))
			ns.SellClick({ sell = Row(15) }, "LeftButton")
			Cancel(15)
			assert.equal(Row(11), O.sel) -- past Iron Bar and the other Silk Cloth
		end)

		it("goes to the row before after the last one was cancelled", function()
			Four()
			db.ownSort = { key = "qty", desc = false }
			ns.OwnRefresh()
			ns.SellClick({ sell = Row(11) }, "LeftButton")
			Cancel(11)
			assert.equal(Row(12), O.sel)
		end)

		it("scrolls the next row into view", function()
			Four()
			ns.ROWS, ns.offset = 2, 0
			ns.SellClick({ sell = Row(14) }, "LeftButton")
			Cancel(14)
			assert.equal(Row(11), O.sel) -- second of 15, 11, 12
			assert.equal(0, ns.offset)
			Cancel(11)
			assert.equal(Row(12), O.sel) -- second of 15, 12
			ns.ROWS = 1
			Cancel(12)
			assert.equal(Row(15), O.sel)
			assert.equal(0, ns.offset)
		end)

		it("moves on when a cancel without an event is seen in the list, not when an auction sold", function()
			Four()
			ns.SellClick({ sell = Row(14) }, "LeftButton")
			ns.SellAction()
			for i = #owned, 1, -1 do if owned[i].auctionID == 14 then table.remove(owned, i) end end
			ns.ownTest.ReadNow()
			assert.equal(11, O.sel.auctionID)
			for i = #owned, 1, -1 do if owned[i].auctionID == 11 then table.remove(owned, i) end end
			ns.ownTest.ReadNow()
			assert.is_nil(O.sel)
		end)

		it("leaves another row you selected while the cancel was on its way", function()
			Four()
			ns.SellClick({ sell = Row(14) }, "LeftButton")
			ns.SellAction()
			ns.SellClick({ sell = Row(12) }, "LeftButton")
			ns.ownTest.OnEvent(nil, "AUCTION_CANCELED", 14)
			assert.equal(Row(12), O.sel)
		end)
	end)

	-- Dec 25 (Ben: "cancelling on undercut is very slow or hangs")
	describe("cancel speed", function()
		local status
		local ready

		-- two undercut items (Iron Bar, Silk Cloth) and one at the lowest price (Bronze Sword)
		local function Checked()
			Owned(11, 7000, 20, 1500)
			Owned(14, 7004, 5, 300)
			Owned(15, 7002, 1, 90000)
			Show()
			ns.OwnCheck()
			rawset(AH, "GetNumItemSearchResults", function() return 0 end)
			ns.ownTest.OnEvent(nil, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 7002 })
			Answer(7004, { { 250, 10, 0, "Rival" } })
			Answer(7000, { { 1450, 30, 0, "Rival" } })
			assert.is_false(ns.OwnChecking())
			assert.equal(3, #sent)
		end

		before_each(function()
			ready = true
			rawset(AH, "IsThrottledMessageSystemReady", function() return ready end)
			local orig = ns.SellStatus
			ns.SellStatus = function(t) status = t return orig(t) end
		end)

		it("the next search of a check goes out as soon as the answer is read: no fixed gap", function()
			Owned(11, 7000, 20, 1500)
			Owned(14, 7004, 5, 300)
			Show()
			timers = {}
			ns.OwnCheck()
			assert.equal(1, #sent)
			Answer(7004, {})
			assert.equal(2, #sent) -- no timer in between
			assert.equal(2, #timers) -- only the two answer timeouts
		end)

		it("a confirmed cancel removes the row and selects the next undercut auction, nothing is read or checked again", function()
			Checked()
			assert.equal("Cancel next undercut (2)", (ns.OwnActionState()))
			ns.SellAction()
			assert.same({ 14 }, cancels) -- Iron Bar comes first in the list
			ns.ownTest.OnEvent(nil, "AUCTION_CANCELED", 14)
			assert.is_nil(Row(14))
			assert.equal(Row(11), O.sel) -- the next undercut one, selected
			assert.truthy((ns.OwnActionState()):find("^Cancel %("))
			assert.equal(1, queried) -- no new read of your auctions
			assert.equal(3, #sent) -- no new check
			ns.SellAction()
			assert.same({ 14, 11 }, cancels)
			ns.ownTest.OnEvent(nil, "AUCTION_CANCELED", 11)
			assert.equal(Row(15), O.sel) -- the last row went: the one before it
			assert.equal("lowest", ns.OwnHeld())
			assert.is_false(ns.SellAction())
			assert.same({ 14, 11 }, cancels)
			env.IsShiftKeyDown = function() return true end
			ns.SellAction()
			assert.equal(3, #cancels)
		end)

		-- one auction worth cancelling (11, Silk Cloth) and one kept (14, Iron Bar, a copper)
		local function KeepAndCancel()
			Owned(11, 7000, 20, 1500)
			Owned(14, 7004, 5, 300)
			Show()
			ns.OwnCheck()
			Answer(7004, { { 299, 3, 0, "Rival" } })
			Answer(7000, { { 1400, 30, 0, "Rival" } })
			assert.equal("keep", ns.OwnVerdict(Row(14)))
			assert.equal("cancel", ns.OwnVerdict(Row(11)))
		end

		it("a kept row greys the button: a click does nothing, Shift-click cancels", function()
			KeepAndCancel()
			local shift = false
			env.IsShiftKeyDown = function() return shift end
			ns.SellClick({ sell = Row(14) }, "LeftButton")
			assert.equal("keep", ns.OwnHeld())
			assert.is_false(ns.SellAction())
			assert.same({}, cancels)
			assert.equal(Row(14), O.sel)
			shift = true
			ns.SellAction()
			assert.same({ 14 }, cancels)
		end)

		it("a row worth cancelling is cancelled by a plain click; the kept one after it is greyed", function()
			KeepAndCancel()
			env.IsShiftKeyDown = function() return false end
			ns.SellClick({ sell = Row(11) }, "LeftButton")
			assert.is_nil(ns.OwnHeld())
			ns.SellAction()
			assert.same({ 11 }, cancels)
			ns.ownTest.OnEvent(nil, "AUCTION_CANCELED", 11)
			assert.equal(Row(14), O.sel)
			assert.equal("keep", ns.OwnHeld())
			assert.is_false(ns.SellAction())
			assert.same({ 11 }, cancels)
		end)

		it("an owned list that still has the cancelled auction does not bring it back", function()
			Checked()
			ns.SellAction()
			ns.ownTest.OnEvent(nil, "AUCTION_CANCELED", 14)
			ns.ownTest.ReadNow() -- the game's list, not updated yet
			assert.is_nil(Row(14))
			assert.equal(2, #O.rows)
		end)

		it("two quick clicks give two cancels in order, never the same one twice", function()
			Checked()
			ns.SellAction()
			assert.equal("Cancelling … (next: 1)", (ns.OwnActionState()))
			assert.is_true((select(2, ns.OwnActionState())))
			ns.SellAction() -- before the first answer
			assert.same({ 14, 11 }, cancels)
			local text, enabled = ns.OwnActionState()
			assert.equal("Cancelling …", text)
			assert.is_false(enabled)
			ns.SellAction() -- nothing left to cancel: no third one
			assert.same({ 14, 11 }, cancels)
			ns.ownTest.OnEvent(nil, "AUCTION_CANCELED", 14)
			ns.ownTest.OnEvent(nil, "AUCTION_CANCELED", 11)
			assert.is_nil(Row(14))
			assert.is_nil(Row(11))
			assert.is_nil(O.cancelling)
			assert.is_false(ns.OwnBusy())
		end)

		it("a click while the throttle is busy sends nothing and says so; READY brings the button back", function()
			Checked()
			ready = false
			assert.is_false(ns.SellAction())
			assert.same({}, cancels) -- a cancel now would be dropped
			assert.equal("The auction house is busy: click again in a moment.", status)
			assert.equal("Auction house busy …", (ns.OwnActionState()))
			ready = true
			ns.ownTest.OnEvent(nil, "AUCTION_HOUSE_THROTTLED_MESSAGE_SYSTEM_READY")
			assert.equal("Ready: click to cancel.", status)
			assert.equal("Cancel next undercut (2)", (ns.OwnActionState()))
			ns.SellAction()
			assert.same({ 14 }, cancels)
		end)

		it("a throttle stuck on busy: a second click a moment later sends anyway", function()
			Checked()
			ready = false
			ns.SellAction()
			assert.same({}, cancels)
			env.now = env.now + 1.5
			ns.SellAction()
			assert.same({ 14 }, cancels)
		end)

		it("a cancel goes before the Profit scan: its next search waits, the second click cancels (Ben, Dec 27)", function()
			Checked()
			ready = false
			ns.SellAction()
			local scans = 0
			ns.Send(function() scans = scans + 1 end) -- the scan in continuous mode asks for its next search
			ready = true
			ns.ownTest.OnEvent(nil, "AUCTION_HOUSE_THROTTLED_MESSAGE_SYSTEM_READY")
			ns.FlushSend()
			assert.equal(0, scans)
			ns.SellAction()
			assert.same({ 14 }, cancels)
			env.now = env.now + 10
			ns.FlushSend()
			assert.equal(1, scans)
		end)

		it("ready and busy in turn: the second click still sends", function()
			Checked()
			ready = false
			ns.SellAction()
			ready = true
			ns.ownTest.OnEvent(nil, "AUCTION_HOUSE_THROTTLED_MESSAGE_SYSTEM_READY")
			ready = false
			env.now = env.now + 1.5
			ns.SellAction()
			assert.same({ 14 }, cancels)
		end)

		it("the mouse on the button keeps the line free, for a cancel only", function()
			Checked()
			db.tab = "sell"
			assert.is_false(ns.CancelFirst())
			ns.OwnHover()
			assert.is_true(ns.CancelFirst())
			env.now = env.now + 9
			assert.is_false(ns.CancelFirst())
		end)

		it("a dropped cancel frees its row at once and the next click sends it again, once", function()
			Checked()
			ns.SellAction()
			assert.same({ 14 }, cancels)
			ns.ownTest.OnEvent(nil, "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
			assert.is_nil(O.cancelling)
			assert.equal(Row(14), O.sel)
			assert.truthy(status:find("click again to cancel", 1, true))
			assert.same({ 14 }, cancels) -- nothing sent without a click (CancelAuction needs one)
			ns.SellAction()
			assert.same({ 14, 14 }, cancels)
			ns.ownTest.OnEvent(nil, "AUCTION_CANCELED", 14)
			assert.is_nil(Row(14))
		end)

		it("a drop long after the cancel is not taken for it", function()
			Checked()
			ns.SellAction()
			env.now = env.now + 3
			ns.ownTest.OnEvent(nil, "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
			assert.truthy(O.cancelling)
		end)

		it("a cancel without an answer frees its row after 5 s, not 10", function()
			Checked()
			timers = {}
			ns.SellAction()
			assert.equal(1, #timers) -- the answer timeout only
			local before = queried
			RunTimers()
			assert.is_nil(O.cancelling)
			assert.equal(before + 1, queried)      -- asks for the owned list again instead of jumping back
			assert.truthy(Row(14))                 -- still listed: can be cancelled again by a click
		end)

		it("a stack cancelled without a matching event leaves the list instead of coming back (Ben, Dec 25)", function()
			Checked()
			timers = {}
			ns.SellAction()
			RunTimers()                            -- no AUCTION_CANCELED: the answer timeout
			for i = #owned, 1, -1 do if owned[i].auctionID == 14 then table.remove(owned, i) end end
			ns.ownTest.ReadNow()                   -- the fresh owned list no longer has it
			assert.is_nil(Row(14))
			assert.is_true(O.sel == nil or O.sel.auctionID ~= 14)
		end)

		it("a burst of owned-auction updates is read once", function()
			Owned(11, 7000, 20, 1500)
			ns.SetSellPage("auctions")
			local reads = 0
			rawset(AH, "GetNumOwnedAuctions", function() reads = reads + 1 return #owned end)
			timers = {}
			for _ = 1, 5 do ns.ownTest.OnEvent(nil, "OWNED_AUCTIONS_UPDATED") end
			assert.equal(0, reads)
			assert.equal(1, #timers)
			RunTimers()
			assert.equal(1, reads)
			assert.equal(1, #O.rows)
		end)

		it("results count for the visit: a second check searches only items not checked recently", function()
			Checked()
			Owned(16, 7004, 5, 280) -- same item as a checked one: no new search for it
			env.items[7006] = { name = "Gold Bar", quality = 1, sell = 600, stack = 20 }
			Owned(17, 7006, 2, 900)
			ns.ownTest.ReadNow()
			ns.OwnCheck()
			assert.equal(4, #sent)
			assert.equal(7006, sent[4].itemID)
			Answer(7006, {})
			assert.is_false(ns.OwnChecking())
			-- everything checked within the last two minutes: a click checks all again
			ns.OwnCheck()
			assert.equal(5, #sent)
			ns.ownTest.OnEvent(nil, "AUCTION_HOUSE_CLOSED")
			assert.is_nil(next(O.results))
		end)
	end)

	-- 2.0.2 (Ben): identical items posted, some not recognised as his own
	describe("identical items", function()
		local function Results(list)
			rawset(AH, "GetNumItemSearchResults", function() return #list end)
			rawset(AH, "GetItemSearchResultInfo", function(_, i) return list[i] end)
			ns.ownTest.OnEvent(nil, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 7002 })
		end

		it("a row holding your auctions and others under one ID counts only the others", function()
			Owned(15, 7002, 1, 90000)
			Owned(16, 7002, 1, 80000)
			Owned(17, 7002, 1, 80000)
			Show()
			ns.OwnCheck()
			-- the game flags neither row: two of the three at 80000 are yours, one is another's
			Results({ { auctionID = 30, buyoutAmount = 80000, quantity = 3, totalNumberOfOwners = 2 },
				{ auctionID = 15, buyoutAmount = 90000, quantity = 1 } })
			local state, low, _, _, n = ns.OwnState(Row(15))
			assert.equal("under", state)
			assert.equal(80000, low)
			state, _, _, _, n = ns.OwnState(Row(16))
			assert.equal("matched", state)
			assert.equal(1, n)
		end)

		it("all of them yours: no undercut", function()
			Owned(15, 7002, 1, 90000)
			Owned(16, 7002, 2, 80000) -- two equal auctions in one row of your list
			Show()
			ns.OwnCheck()
			Results({ { auctionID = 30, buyoutAmount = 80000, quantity = 2 }, { auctionID = 15, buyoutAmount = 90000, quantity = 1 } })
			assert.equal("lowest", ns.OwnState(Row(16)))
			assert.equal("lowest", ns.OwnState(Row(15)))
		end)

		it("cancelling one of a grouped row keeps the others in the list", function()
			env.IsShiftKeyDown = function() return true end -- not checked: greyed
			Owned(16, 7002, 3, 80000)
			Show()
			ns.SellClick({ sell = Row(16) }, "LeftButton")
			ns.SellAction()
			ns.ownTest.OnEvent(nil, "AUCTION_CANCELED", 16)
			assert.equal(2, Row(16).qty)
			owned[1].quantity = 2
			ns.ownTest.ReadNow()
			assert.equal(2, Row(16).qty)
		end)

		it("on sale counts each price once: commodity stack, stacked item, single auctions", function()
			env.items[7005] = { name = "Scroll", quality = 1, sell = 5, stack = 5, classID = 9 }
			rawset(AH, "GetItemKeyInfo", function(key) return { isCommodity = key.itemID == 7000 } end)
			Owned(11, 7000, 200, 30) -- commodity: the game gives 6000 for all
			Owned(12, 7005, 5, 500) -- an item stack: one auction of 500
			Owned(13, 7002, 1, 90000)
			Owned(14, 7002, 1, 90000)
			Owned(15, 7002, 3, 1000) -- three equal auctions of 1000 in one row
			Show()
			assert.equal(30, Row(11).unit)
			assert.equal(100, Row(12).unit)
			assert.equal(6000 + 500 + 90000 * 2 + 3000, ns.OwnSums().sale)
		end)

		it("a post counts by itself only until the list was read again well after it", function()
			Show()
			local key = { itemID = 7002, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
			local row = { id = 7002, key = "x", itemKey = key }
			ns.OwnPosted(row, 5000)
			assert.same({ 5000, 1 }, { ns.OwnUp(row) })
			env.now = (env.now or 0) + 5
			ns.ownTest.ReadNow() -- the list can be behind
			assert.equal(1, select(2, ns.OwnUp(row)))
			env.now = env.now + 7200 -- sold or ran out while the auction house stayed open
			ns.ownTest.ReadNow()
			assert.equal(0, select(2, ns.OwnUp(row)))
		end)

		it("the Profit scan stops for the check and goes on only in continuous mode", function()
			Owned(11, 7000, 20, 1500)
			Show()
			ns.scan.active, db.loop = true, false
			assert.is_true(ns.OwnCheck())
			assert.is_false(ns.scan.active)
			Answer(7000, { { 1500, 20, 20 } })
			assert.is_nil(ns.scan.nextAt)
			ns.own.results, ns.scan.active, db.loop = {}, true, true
			assert.is_true(ns.OwnCheck())
			assert.is_nil(ns.scan.nextAt)
			Answer(7000, { { 1500, 20, 20 } })
			assert.is_not_nil(ns.scan.nextAt)
		end)
	end)

	-- Ben, Dec 26: an item listed several times was never offered for cancelling
	describe("several auctions of one item", function()
		local function Results(list)
			rawset(AH, "GetNumItemSearchResults", function() return #list end)
			rawset(AH, "GetItemSearchResultInfo", function(_, i) return list[i] end)
			ns.ownTest.OnEvent(nil, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 7002 })
		end

		it("three equal auctions in one row: one other far cheaper offers each of the three", function()
			Owned(16, 7002, 3, 80000) -- deposit 1000 each: cancelling one costs 2000
			Show()
			ns.OwnCheck()
			-- 4000 cheaper: more than 1.5 x 2000, less than 1.5 x the deposits of all three
			Results({ { auctionID = 40, buyoutAmount = 76000, quantity = 1 },
				{ auctionID = 16, buyoutAmount = 80000, quantity = 3, containsOwnerItem = true, totalNumberOfOwners = 1 } })
			for left = 3, 1, -1 do
				assert.equal("cancel", ns.OwnVerdict(Row(16)))
				if not O.sel then ns.SellClick({ sell = Row(16) }, "LeftButton") end
				assert.is_nil(ns.OwnHeld())
				ns.SellAction()
				assert.equal(4 - left, #cancels) -- one per click
				ns.ownTest.OnEvent(nil, "AUCTION_CANCELED", 16)
				if left > 1 then
					owned[1].quantity = left - 1
					ns.ownTest.ReadNow()
					assert.equal(left - 1, Row(16).qty)
				end
			end
			assert.is_nil(Row(16))
		end)

		it("three auctions in three rows are each cancelled in turn", function()
			for id = 21, 23 do Owned(id, 7002, 1, 80000) end
			Show()
			ns.OwnCheck()
			Results({ { auctionID = 40, buyoutAmount = 60000, quantity = 1 } })
			for _, id in ipairs({ 21, 22, 23 }) do assert.equal("cancel", ns.OwnVerdict(Row(id))) end
			for n = 1, 3 do
				ns.SellAction()
				assert.equal(n, #cancels)
				ns.ownTest.OnEvent(nil, "AUCTION_CANCELED", cancels[n])
			end
			assert.equal(0, #O.rows)
		end)

		it("your own cheaper auction does not undercut your others", function()
			Owned(21, 7002, 1, 80000)
			Owned(22, 7002, 1, 60000)
			Owned(11, 7000, 20, 1500)
			Owned(12, 7000, 20, 1000)
			Show()
			ns.OwnCheck()
			Results({ { auctionID = 22, buyoutAmount = 60000, quantity = 1 }, { auctionID = 21, buyoutAmount = 80000, quantity = 1 } })
			Answer(7000, { { 1000, 20, 20 }, { 1500, 20, 20 } })
			for _, id in ipairs({ 21, 22, 11, 12 }) do
				assert.equal("lowest", (ns.OwnState(Row(id))))
				assert.is_nil(ns.OwnVerdict(Row(id)))
			end
		end)

		it("a copper is kept, however many you have listed", function()
			Owned(16, 7002, 3, 80000)
			Show()
			ns.OwnCheck()
			Results({ { auctionID = 40, buyoutAmount = 79999, quantity = 1 } })
			assert.equal("keep", ns.OwnVerdict(Row(16)))
		end)

		it("each stack of a commodity gets the deposit of its own post", function()
			ns.salesTest.OnPost({ id = 7000 }, 200, 1500, 2, true) -- deposit 4000
			ns.salesTest.OnPost({ id = 7000 }, 5, 1500, 2, true)   -- deposit 100
			Owned(11, 7000, 5, 1500)
			Owned(12, 7000, 200, 1500)
			Show()
			assert.equal(100, Row(11).deposit)
			assert.equal(4000, Row(12).deposit)
		end)
	end)

	-- Ben, Dec 26: an undercut is cancelled only when staying loses clearly more than the deposits
	it("judges an undercut: a copper is kept, much cheaper supply far below is cancelled, little time left is kept", function()
		Owned(11, 7000, 20, 1500) -- deposits: 200 lost + 200 again
		Show()
		local row = Row(11)
		local function Judge(unit, n)
			O.results[row.skey] = { low = unit, at = 0, commodity = true, levels = { { unit, n } } }
			return ns.OwnVerdict(row)
		end
		assert.equal("keep", Judge(1499, 5000))
		assert.equal("keep", Judge(1400, 5)) -- 100 x 5: not clearly more than 400
		local verdict, v = Judge(1400, 50)
		assert.equal("cancel", verdict)
		assert.same({ 100, 50, 20, 2000, 400 }, { v.gap, v.units, v.before, v.loss, v.cost })
		row.timeLeftSeconds = 3600
		assert.equal("keep", (Judge(1400, 50)))
		assert.equal("cancel", (Judge(1400, 60)))
		row.timeLeftSeconds = 5 * 3600
		Judge(1499, 5000)
		assert.truthy(select(4, ns.SellColumns(row)):find("keep", 1, true))
		assert.equal("Check for undercuts", (ns.OwnActionState()))
		local _, cancel, keep = ns.OwnRefresh()
		assert.same({ 0, 1 }, { cancel, keep })
		Judge(1400, 50)
		assert.truthy(select(4, ns.SellColumns(row)):find("cancel", 1, true))
		assert.equal("Cancel next undercut (1)", (ns.OwnActionState()))
	end)

	it("sorts the auctions worth cancelling before the kept ones", function()
		Owned(11, 7000, 20, 1500)
		Owned(13, 7004, 20, 9000)
		Show()
		db.tab = "sell"
		O.results[Row(11).skey] = { low = 1400, at = 0, commodity = true, levels = { { 1400, 50 } } }
		O.results[Row(13).skey] = { low = 8999, at = 0, commodity = true, levels = { { 8999, 500 } } }
		ns.SortBy("unit")
		ns.OwnRefresh()
		if not db.ownSort.desc then ns.SortBy("unit") ns.OwnRefresh() end
		assert.equal(11, O.rows[1].auctionID)
	end)
end)


-- Ben, Dec 26 (round after the in-game test): names and colours from the auction's own link, the
-- greyed button, sold is not cancelled
describe("your auctions: real owned-auction data", function()
	local ns, env, AH, owned, O, timers, cancels, tips

	-- the shape of C_AuctionHouse.GetOwnedAuctionInfo for random-suffix gear: the link's bracket is
	-- empty, the suffix is in its bonus data and in the item key
	local LINK = "|cnIQ1:|Hitem:14168::::::::15:1488::::1:12920|h[]|h|r"
	local function Gloves(auctionID, status)
		return { auctionID = auctionID, quantity = 1, buyoutAmount = 16000, status = status or 0, timeLeftSeconds = 5 * 3600,
			itemKey = { itemID = 14168, itemLevel = 20, itemSuffix = 1234, battlePetSpeciesID = 0 }, itemLink = LINK }
	end

	before_each(function()
		owned, timers, cancels, tips = {}, {}, {}, {}
		ns, env = wow.Load("VendorFloor",
			{ "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sales.lua", "Sell.lua", "Auctions.lua", "AuctionsSum.lua" },
			function(e)
				e.VendorFloorDB = {}
				e.Enum = e.Enum or {}
				rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
				rawset(e.Enum, "AuctionStatus", { Active = 0, Sold = 1 })
				e.C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
				e.ERR_AUCTION_SOLD_S = "A buyer has been found for your auction of %s."
				e.ERR_AUCTION_EXPIRED_S = "Your auction of %s has expired."
				e.ITEM_QUALITY_COLORS = { [1] = { r = 1, g = 1, b = 1 }, [2] = { r = 0.12, g = 1, b = 0 } }
				e.C_TooltipInfo = { GetHyperlink = function(l) return tips[l] end }
			end)
		env.IsShiftKeyDown = function() return false end
		ns.test.Init()
		O = ns.own
		AH = env.C_AuctionHouse
		rawset(AH, "IsThrottledMessageSystemReady", function() return true end)
		rawset(AH, "QueryOwnedAuctions", function() end)
		rawset(AH, "GetNumOwnedAuctions", function() return #owned end)
		rawset(AH, "GetOwnedAuctionInfo", function(i) return owned[i] end)
		rawset(AH, "GetItemKeyInfo", function(key)
			if key.itemID == 14168 then return { itemName = "Buccaneer's Gloves of the Owl", quality = 2, isCommodity = false } end
		end)
		rawset(AH, "CanCancelAuction", function() return true end)
		rawset(AH, "GetCancelCost", function() return 0 end)
		rawset(AH, "CancelAuction", function(id) cancels[#cancels + 1] = id end)
		ns.ahOpen = true
		-- the base item is white and has no suffix
		env.items[14168] = { name = "Buccaneer's Gloves", quality = 1, sell = 500, stack = 1, classID = 4 }
	end)

	local function Show()
		ns.SetSellPage("auctions")
		ns.ownTest.ReadNow()
	end
	local function Event(...) ns.ownTest.OnEvent(nil, ...) end
	local function Status() return ns.sideStatus.sell or "" end

	it("shows the suffix name in the variant's colour", function()
		owned[1] = Gloves(1)
		Show()
		local name = ns.OwnColumns(O.rows[1])
		assert.truthy(name:find("[Buccaneer's Gloves of the Owl]", 1, true))
		assert.truthy(name:find("^|cff1fff00|Hitem:14168"))
		assert.equal("Buccaneer's Gloves of the Owl", O.rows[1].name)
	end)

	it("takes the name from the tooltip of the link when the key is not loaded", function()
		rawset(AH, "GetItemKeyInfo", function() return nil end)
		tips[LINK] = { lines = { { leftText = "Buccaneer's Gloves of the Owl" } } }
		owned[1] = Gloves(1)
		Show()
		assert.equal("Buccaneer's Gloves of the Owl", O.rows[1].name)
	end)

	it("greys the button on every verdict but cancel", function()
		owned[1] = Gloves(1)
		Show()
		local r = O.rows[1]
		ns.OwnClick({ sell = r })
		assert.equal("unchecked", ns.OwnHeld())
		assert.is_false(ns.OwnAction())
		O.results[r.skey] = { levels = {} }
		assert.equal("lowest", ns.OwnHeld())
		O.results[r.skey] = { low = 16000, levels = { { 16000, 1 } } }
		assert.equal("matched", ns.OwnHeld())
		assert.is_false(ns.OwnAction())
		assert.same({}, cancels)
		env.IsShiftKeyDown = function() return true end
		ns.OwnAction()
		assert.same({ 1 }, cancels)
	end)

	it("says sold, not cancelled, when it sold while our cancel was on the way", function()
		owned[1] = Gloves(1)
		Show()
		ns.OwnCancel(O.rows[1])
		Event("CHAT_MSG_SYSTEM", "A buyer has been found for your auction of Buccaneer's Gloves of the Owl.")
		owned = {}
		ns.ownTest.ReadNow()
		assert.truthy(Status():find("Sold:", 1, true))
		assert.equal(1, #O.sold)
		assert.equal(0, #O.rows)
	end)

	it("says sold or expired for one that leaves without a cancel of ours, never cancelled", function()
		owned[1], owned[2] = Gloves(1), Gloves(2)
		owned[2].timeLeftSeconds = 60
		Show()
		Event("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION", 4, "Buccaneer's Gloves of the Owl", 1)
		Event("AUCTION_CANCELED", 1) -- not sent by us
		owned = { Gloves(2) }
		owned[1].timeLeftSeconds = 60
		ns.ownTest.ReadNow()
		assert.truthy(Status():find("Sold:", 1, true))
		env.now = env.now + 61
		owned = {}
		ns.ownTest.ReadNow()
		assert.truthy(Status():find("Expired:", 1, true))
		assert.is_nil(Status():find("Cancelled", 1, true))
	end)

	-- Ben, Dec 30: "when items sell, the amount in the mail does not always fill"
	it("a sale's message asks for the list, so its gold shows in the mail", function()
		local asked = 0
		rawset(AH, "QueryOwnedAuctions", function() asked = asked + 1 end)
		ns.ahOpen = true
		owned[1], owned[2] = Gloves(1), Gloves(2)
		Show()
		asked = 0
		local before = #timers
		Event("CHAT_MSG_SYSTEM", "A buyer has been found for your auction of Buccaneer's Gloves of the Owl.")
		Event("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION", 4, "Buccaneer's Gloves of the Owl", 1)
		for t = before + 1, #timers do timers[t]() end
		assert.equal(1, asked)
		owned[1] = Gloves(1, 1)
		owned[1].timeLeftSeconds = 3500
		ns.ownTest.ReadNow()
		assert.equal(15200, ns.OwnSums().mail)
	end)

	it("a sale no list shows any more still counts after leaving the auction house", function()
		owned[1] = Gloves(1)
		Show()
		Event("CHAT_MSG_SYSTEM", "A buyer has been found for your auction of Buccaneer's Gloves of the Owl.")
		owned = {}
		ns.ownTest.ReadNow()
		assert.equal(15200, ns.OwnSums().mail)
		Event("AUCTION_HOUSE_CLOSED")
		ns.ownTest.ReadNow()
		assert.equal(15200, ns.OwnSums().mail)
		local at = ns.db.ownSold[1].at
		assert.equal(0, #ns.SoldKept({}, at + 3601)) -- its mail is there
		ns.db.ownSold[1].char = "Somebody-else"
		assert.equal(0, #ns.SoldKept({}, at))
	end)

	it("a sale while you were away: told in chat, in no list", function()
		owned[1], owned[2] = Gloves(1), Gloves(2)
		Show()
		Event("AUCTION_HOUSE_CLOSED")
		Event("CHAT_MSG_SYSTEM", "A buyer has been found for your auction of Buccaneer's Gloves of the Owl.")
		table.remove(owned, 1)
		ns.ownTest.ReadNow()
		assert.equal(15200, ns.OwnSums().mail)
		-- the other one ran out: no message, no gold
		Event("AUCTION_HOUSE_CLOSED")
		owned = {}
		ns.ownTest.ReadNow()
		assert.equal(15200, ns.OwnSums().mail)
	end)

	it("scrolls to the next undercut auction from anywhere in the list", function()
		owned[1], owned[2], owned[3] = Gloves(1), Gloves(2), Gloves(3)
		Show()
		ns.db.tab = "sell"
		ns.ROWS, ns.offset = 1, 2
		ns.OwnCancel(O.rows[1])
		assert.equal(0, ns.offset)
	end)
end)
