local wow = require("tests.helpers.wow")

-- Your auctions on the Sell tab (#97): undercut check on a click, cancel one per click.
describe("Sell tab: your auctions (#97)", function()
	local ns, env, db, AH, owned, sent, queried, cancels, timers, S, O

	before_each(function()
		owned, sent, cancels, timers, queried = {}, {}, {}, {}, 0
		ns, env = wow.Load("VendorFloor",
			{ "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sales.lua", "Sell.lua", "Auctions.lua" },
			function(e)
				e.VendorFloorDB = {}
				e.Enum = e.Enum or {}
				rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
				rawset(e.Enum, "AuctionStatus", { Active = 0, Sold = 1 })
				e.C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
			end)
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

	local function Owned(auctionID, id, qty, buyout, status)
		owned[#owned + 1] = { auctionID = auctionID, itemKey = { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 },
			quantity = qty, buyoutAmount = buyout, status = status or 0, timeLeftSeconds = 5 * 3600 }
	end

	local function Show()
		ns.SetSellPage("auctions")
		ns.ownTest.OnEvent(nil, "OWNED_AUCTIONS_UPDATED")
	end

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
		RunTimers() -- the gap between two searches
		assert.equal(2, #sent)
		assert.equal(7000, sent[2].itemID)
		-- your own 1400 and a warband alt's 1300 do not count; another player sells at 1450
		Answer(7000, { { 1300, 5, 0, "Alt", true }, { 1400, 10, 10 }, { 1450, 30, 0, "Rival" } })
		RunTimers()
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
		assert.equal(2, queried) -- your auctions are read again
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
		RunTimers()
		Answer(7000, { { 1450, 30, 0, "Rival" } })
		RunTimers()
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
		}
		rawset(AH, "GetNumItemSearchResults", function() return #results end)
		rawset(AH, "GetItemSearchResultInfo", function(_, i) return results[i] end)
		ns.ownTest.OnEvent(nil, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 7002 })
		RunTimers()
		Answer(7000, { { 1500, 30, 0, "Rival" }, { 1600, 5 } })
		RunTimers()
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
end)
