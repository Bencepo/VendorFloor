local wow = require("tests.helpers.wow")

-- Strong finds are checked while the item list is read (VendorFloor.lua, ns.UrgentPause).
describe("checks during the browse", function()
	local ns, env, T, db, AH
	local label, played
	local sent

	-- A window stand-in: every field is another stand-in, every call does nothing; the bar
	-- text is recorded and the window counts as shown (for the ready sound).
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
			IsVisible = function() return true end,
			IsShown = function() return true end,
			tabs = tabs,
			hdrCells = {},
			bar = Fake({ text = { SetText = function(_, s) label = s end } }),
		})
	end

	local function Key(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end
	local function Result(id, price) return { itemKey = Key(id), minPrice = price, totalQuantity = 1 } end

	local function Logged(text)
		for _, line in ipairs(ns.log) do
			if line:find(text, 1, true) then return true end
		end
		return false
	end

	local page, full
	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua" }, function(e)
			e.VendorFloorDB = {}
		end)
		T = ns.test
		T.Init()
		db = ns.db
		db.tab, db.minProfit, db.minPercent, db.minSlot = "vendor", 100, 0, 0
		db.bigOn = false -- these cases test the urgent checks without big finds (big_find_spec.lua)
		env.now = 100
		label, played = nil, 0
		env.PlaySound = function() played = played + 1 end
		sent = { browse = 0, more = 0, search = {} }
		page, full = {}, false
		AH = env.C_AuctionHouse
		AH.IsThrottledMessageSystemReady = function() return true end
		AH.SendBrowseQuery = function() sent.browse = sent.browse + 1 end
		AH.RequestMoreBrowseResults = function() sent.more = sent.more + 1 end
		AH.SendSearchQuery = function(key) sent.search[#sent.search + 1] = key.itemID end
		AH.HasFullBrowseResults = function() return full end
		AH.GetBrowseResults = function() return page end
		AH.GetItemKeyInfo = function() return { isCommodity = false } end
		AH.GetNumItemSearchResults = function() return 0 end
		AH.HasSearchResults = function() return false end
		T.SetUI(FakeUI())
		T.handlers.AUCTION_HOUSE_SHOW()
	end)

	it("shows the auctions read and the finds waiting while browsing, not 'Checking 0%'", function()
		-- a vendor find, the pause for it switched off: queued
		env.items[7000] = { name = "Dear Ore", quality = 1, classID = 7, sell = 500 }
		page = { Result(7000, 50) }
		ns.UrgentPause = function() return false end
		T.StartScan()
		T.handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
		assert.is_true(T.Scan().active)
		assert.is_falsy(T.Scan().paused)
		assert.equal(0, #sent.search)           -- nothing checked yet
		assert.equal(1, sent.more)              -- the browse goes on
		assert.equal("Reading auctions: 1; 1 finds waiting", label)
		ns.UpdateProgress()
		assert.equal("Reading auctions: 1; 1 finds waiting", label)
	end)

	it("pauses the browse for a strong find, checks it, makes it buyable and resumes", function()
		env.items[7001] = { name = "Cheap Relic", quality = 1, classID = 15, sell = 500 }
		page = { Result(7001, 50) }               -- 450 copper below the vendor price
		T.StartScan()
		assert.equal(1, sent.browse)
		T.handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
		-- paused: the find is searched at once, no next page is asked for
		assert.is_true(T.Scan().active)
		assert.is_true(T.Scan().paused)
		assert.same({ 7001 }, sent.search)
		assert.equal(0, sent.more)
		assert.equal("check", T.Buy().purpose)
		assert.equal(0, played)
		assert.is_true(Logged("scan paused after 1 auctions"))

		-- the check finds a real buyout below the vendor price
		AH.GetNumItemSearchResults = function() return 1 end
		AH.GetItemSearchResultInfo = function() return { auctionID = 9, buyoutAmount = 50, quantity = 1 } end
		T.handlers.ITEM_SEARCH_RESULTS_UPDATED(Key(7001))
		assert.equal(1, #T.Deals())
		assert.equal("Cheap Relic", T.Deals()[1].name)
		assert.equal(1, played)                   -- the ready sound: the find can be bought now
		assert.is_nil(T.Buy().state)
		-- resumed: the next page is asked for, the scan is still running
		assert.is_falsy(T.Scan().paused)
		assert.is_true(T.Scan().active)
		assert.equal(1, sent.more)

		-- the browse kept its results: the next page is read, the checked find is not searched again
		T.handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
		assert.is_true(Logged("browse results kept"))
		assert.equal(2, sent.more)
		assert.equal(1, #sent.search)
		full = true
		T.handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
		assert.is_false(T.Scan().active)
		assert.equal(1, #T.Deals())               -- not removed as stale by the end of the scan
	end)

	it("checks at most five finds per pause, the rest after the scan", function()
		page = {}
		for i = 1, 6 do
			env.items[7100 + i] = { name = "Relic " .. i, quality = 1, classID = 15, sell = 1000 + i * 100 }
			page[i] = Result(7100 + i, 50)
		end
		T.StartScan()
		T.handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
		assert.same({ 7106 }, sent.search)        -- the most profitable first
		for _ = 1, 5 do                           -- no auctions left: silent checks time out
			env.now = env.now + 2
			T.Tick()
		end
		assert.equal(5, #sent.search)
		assert.equal(1, sent.more)
		assert.is_falsy(T.Scan().paused)
		assert.equal("Reading auctions: 6; 6 finds waiting", label) -- 5 retries + the sixth
	end)

	-- Ben, Jan 2: an item with no auctions left brings no results, each such check waited 1.2 s, twice
	local function Silent(answer)
		env.items[7200] = { name = "Gone Relic", quality = 1, classID = 15, sell = 900 }
		page = { Result(7200, 50) }
		T.StartScan()
		T.handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
		full = true
		if answer then
			env.now = env.now + 0.1
			T.handlers.AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED()
		end
	end

	it("lets a check go soon after an answer without results", function()
		Silent(true)
		env.now = env.now + 0.2
		T.Tick()
		assert.equal("verifying", T.Buy().state)
		env.now = env.now + 0.1
		T.Tick()
		assert.is_nil(T.Buy().state)
		-- the second try waits longer: the first answer may have belonged to another message
		T.handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
		assert.same({ 7200, 7200 }, sent.search)
		T.handlers.AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED()
		env.now = env.now + 0.4
		T.Tick()
		assert.equal("verifying", T.Buy().state)
		env.now = env.now + 0.3
		T.Tick()
		assert.is_nil(T.Buy().state)
		assert.equal(2, #sent.search)
		assert.truthy(db.roundLog[1]:find("2 checks, 0 finds, 0 gone before the check, 2 without answer", 1, true))
	end)

	it("waits the whole time without any answer, and reads results that came without their event", function()
		Silent(false)
		env.now = env.now + 1
		T.Tick()
		assert.equal("verifying", T.Buy().state)
		T.handlers.AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED()
		AH.HasSearchResults, AH.HasFullItemSearchResults = function() return true end, function() return true end
		AH.GetNumItemSearchResults = function() return 1 end
		AH.GetItemSearchResultInfo = function() return { auctionID = 9, buyoutAmount = 50, quantity = 1 } end
		env.now = env.now + 0.3
		T.Tick()
		assert.equal(1, #T.Deals())
	end)

	-- Ben, Jan 2: 30 checks one by one took 16.6 s; one query answers for 50 items
	it("the quick round takes the best 100 every time and the others in turn", function()
		ns.Sources.On = function() return false end
		local asked, seen = {}, {}
		AH.SearchForItemKeys = function(keys) for _, k in ipairs(keys) do asked[#asked + 1] = k.itemID end end
		db.watch = {}
		for i = 1, 400 do
			env.items[20000 + i] = { name = "Ware " .. i, quality = 1, classID = 7, sell = 500 }
			db.watch[20000 + i] = { hits = 1000 - i }
		end
		full = true
		for _ = 1, 3 do
			asked = {}
			assert.is_true(T.StartQuick())
			for _ = 1, 4 do
				page = { Result(20001, 900) }
				T.handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
			end
			assert.equal(200, #asked)
			for i = 1, 100 do assert.equal(20000 + i, asked[i]) end
			for _, id in ipairs(asked) do seen[id] = true end
			assert.is_false(T.Scan().active)
		end
		for i = 1, 400 do assert.is_true(seen[20000 + i]) end
	end)

	describe("the quick round asks for many items at once", function()
		local asked
		before_each(function()
			asked, db.watch, db.loop, db.interval = {}, {}, true, 0
			ns.Sources.On = function() return false end -- the parts of the list: sources_spec.lua
			AH.SearchForItemKeys = function(keys)
				local ids = {}
				for _, k in ipairs(keys) do ids[#ids + 1] = k.itemID end
				asked[#asked + 1] = ids
			end
			for i = 1, 70 do
				env.items[8000 + i] = { name = "Ware " .. i, quality = 1, classID = 7, sell = 500 }
				db.watch[8000 + i] = { hits = 100 - i }
			end
			full = true
		end)
		local function Answer(rows)
			page = rows
			T.handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
		end

		it("in queries of 50, and checks only what lies below the merchant", function()
			ns.NextRound()
			assert.equal(50, #asked[1])
			assert.equal(0, #sent.search)
			Answer({ Result(9999, 1) }) -- a late page of another search: ignored
			assert.equal(1, #asked)
			Answer({ Result(8001, 50), Result(8002, 900) })
			assert.equal(20, #asked[2])
			assert.equal(0, #sent.search)
			Answer({ Result(8060, 600) })
			assert.is_false(T.Scan().active)
			assert.is_nil(T.Scan().probe)
			assert.same({ 8001 }, sent.search)
			assert.equal(0, sent.browse)
		end)

		it("goes on when none of the items is on offer, then reads the whole list", function()
			ns.NextRound()
			env.now = env.now + 0.1
			T.handlers.AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED()
			env.now = env.now + 0.7
			T.Tick()
			assert.equal(2, #asked)
			env.now = env.now + 4.1 -- without any answer
			T.Tick()
			assert.is_false(T.Scan().active)
			env.now = env.now + 0.1
			T.Tick()
			assert.equal(1, sent.browse)
			assert.is_nil(T.Scan().probe)
		end)

		it("looks again at a find of an asked item that did not come back, and leaves the others", function()
			local function Deal(id)
				T.AddDeal({ k = id .. ":0:0:0", id = id, name = "Ware", vendor = 500, price = 50, count = 1, profit = 450, listed = 1,
					mode = "vendor", commodity = true, key = Key(id) })
			end
			Deal(8003)
			Deal(7777)
			ns.NextRound()
			Answer({ Result(8002, 900) })
			Answer({ Result(8060, 600) })
			assert.same({ 8003 }, sent.search)
			assert.equal(2, #T.Deals())
			for _, d in ipairs(T.Deals()) do assert.is_false(d.stale) end
		end)

		it("gives way to a purchase", function()
			ns.NextRound()
			ns.Verify({ k = "x", id = 8005, name = "Ware", vendor = 500, key = Key(8005) }, "buy")
			assert.is_nil(T.Scan().probe)
			assert.is_false(T.Scan().active)
			Answer({ Result(8001, 50) })
			assert.same({ 8005 }, sent.search)
		end)
	end)

	it("keeps merchant prices by item and does not ask for the whole list after a pause", function()
		env.items[7300] = { name = "Kept Relic", quality = 1, classID = 15, sell = 500 }
		page = { Result(7300, 50) }
		T.StartScan()
		T.handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
		T.handlers.ITEM_SEARCH_RESULTS_UPDATED(Key(7300)) -- gone: resumed
		local lists = 0
		AH.GetBrowseResults = function() lists = lists + 1 return page end
		env.items[7300] = nil -- the game has forgotten it
		T.handlers.AUCTION_HOUSE_BROWSE_RESULTS_ADDED({ Result(7300, 40) })
		assert.equal(0, lists)
		assert.same({ 7300, 7300 }, sent.search)
	end)

	it("judges only the new rows when the whole list comes again after a pause", function()
		env.items[7400] = { name = "Dear Relic", quality = 1, classID = 15, sell = 500 }
		env.items[7401] = { name = "Cheap Relic", quality = 1, classID = 15, sell = 500 }
		page = { Result(7400, 900), Result(7401, 50) }
		T.StartScan()
		T.handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
		T.handlers.ITEM_SEARCH_RESULTS_UPDATED(Key(7401)) -- gone: resumed
		assert.equal(2, T.Scan().seen)
		page = { page[1], page[2], Result(7400, 950) }
		T.handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
		assert.equal(3, T.Scan().seen)
		T.handlers.AUCTION_HOUSE_BROWSE_RESULTS_ADDED({ Result(7400, 960) })
		assert.equal(4, T.Scan().seen)
	end)

	it("tells rows at or above a merchant price saved before without the item's data", function()
		env.items[7500] = { name = "Known Relic", quality = 1, classID = 15, sell = 500 }
		page = { Result(7500, 900) }
		T.StartScan()
		T.handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
		assert.equal(500, db.vendorOf[7500])
		env.items[7500] = nil
		ns.VendorPrice(7501) -- another item: nothing known
		T.handlers.AUCTION_HOUSE_BROWSE_RESULTS_ADDED({ Result(7500, 800), Result(7501, 10) })
		assert.is_nil(ns.pendingInfo[7500])
		assert.truthy(ns.pendingInfo[7501])
		-- another build of the game: asked anew
		db.vendorOf.build = "other"
		assert.is_nil(ns.VendorTable()[7500])
	end)

	it("waits for the player's purchase before it checks and resumes", function()
		env.items[7002] = { name = "Shiny Relic", quality = 1, classID = 15, sell = 900 }
		page = { Result(7002, 50) }
		T.StartScan()
		T.handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
		T.handlers.ITEM_SEARCH_RESULTS_UPDATED(Key(7002)) -- gone: resumed
		assert.equal(1, sent.more)
		-- next page with another strong find while the player is buying something
		env.items[7003] = { name = "Old Relic", quality = 1, classID = 15, sell = 900 }
		page = { Result(7003, 50) }
		local buy = T.Buy()
		buy.state, buy.purpose, buy.t = "bought", "buy", env.now
		T.handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
		assert.is_true(T.Scan().paused)
		assert.same({ 7002 }, sent.search)        -- the check waits for the purchase
		T.Tick()
		assert.same({ 7002 }, sent.search)
		buy.state, buy.purpose = nil, nil         -- bought (or let go)
		T.Tick()
		assert.same({ 7002, 7003 }, sent.search)
		T.handlers.ITEM_SEARCH_RESULTS_UPDATED(Key(7003))
		assert.equal(2, sent.more)
		assert.is_falsy(T.Scan().paused)
	end)

	it("ends the scan with what was read when the resumed browse does not answer", function()
		env.items[7004] = { name = "Lost Relic", quality = 1, classID = 15, sell = 800 }
		page = { Result(7004, 50) }
		T.StartScan()
		T.handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
		T.handlers.ITEM_SEARCH_RESULTS_UPDATED(Key(7004)) -- nothing below the vendor price any more
		assert.equal(1, sent.more)
		assert.is_true(T.Scan().active)
		env.now = env.now + 1
		T.Tick()
		assert.is_true(T.Scan().active)           -- still within the 2 seconds
		env.now = env.now + 1.5
		T.Tick()
		assert.is_false(T.Scan().active)
		assert.is_true(Logged("no browse answer within 2 s"))
	end)

	it("ends the scan when the item search wiped the browse results", function()
		env.items[7005] = { name = "Wiped Relic", quality = 1, classID = 15, sell = 800 }
		page = { Result(7005, 50) }
		T.StartScan()
		T.handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
		T.handlers.ITEM_SEARCH_RESULTS_UPDATED(Key(7005))
		assert.equal(1, sent.more)
		page = {}                                 -- the client threw the browse away
		T.handlers.AUCTION_HOUSE_BROWSE_RESULTS_ADDED({})
		assert.is_false(T.Scan().active)
		assert.is_true(Logged("browse results gone"))
		assert.equal(1, sent.more)
	end)

	it("skips StopScan when Verify('buy') runs during a pause", function()
		env.items[7006] = { name = "Plain Cloth", quality = 1, classID = 7, sell = 10 }
		page = { Result(7006, 100) }
		T.StartScan()
		T.handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
		assert.is_falsy(T.Scan().paused)
		assert.equal(1, sent.more)

		-- two strong candidates on the next page: commodity 7007 and item 7008
		env.items[7007] = { name = "Cheap Herb", quality = 1, classID = 7, sell = 600, stack = 20 }
		env.items[7008] = { name = "Cheap Gem", quality = 1, classID = 7, sell = 500 }
		env.GetMoney = function() return 100000 end
		AH.GetItemKeyInfo = function(k) return { isCommodity = k.itemID == 7007 } end
		AH.GetNumCommoditySearchResults = function(id) return id == 7007 and 1 or 0 end
		AH.GetCommoditySearchResultInfo = function() return { unitPrice = 50, quantity = 2, numOwnerItems = 0 } end
		page = { Result(7007, 50), Result(7008, 50) }
		T.handlers.AUCTION_HOUSE_BROWSE_RESULTS_ADDED(page)
		assert.is_true(T.Scan().paused)
		-- CmpQueue checks non-commodity 7008 first; meanwhile player clicks commodity 7007
		assert.same({ 7008 }, sent.search)
		env.VendorFloor_BuyNext()                 -- calls Verify(7007, "buy"): must NOT StopScan
		assert.is_true(T.Scan().active)
		assert.is_true(T.Scan().paused)
		assert.equal("buy", T.Buy().purpose)
		T.handlers.COMMODITY_SEARCH_RESULTS_UPDATED(7007)
		assert.equal("commodity_ready", T.Buy().state)
		T.Tick()
		assert.equal(1, sent.more)                -- still waiting on the ready find
		-- player lets go of the ready find (or buys it): 7008 is checked, then browse resumes
		env.now = env.now + 25
		T.Tick()                                  -- watchdog lets go of commodity_ready
		T.Tick()                                  -- UrgentNext checks interrupted 7008
		assert.same({ 7008, 7007, 7008 }, sent.search)
		T.handlers.ITEM_SEARCH_RESULTS_UPDATED(Key(7008))
		assert.is_falsy(T.Scan().paused)
		assert.equal(2, sent.more)
	end)

	it("keeps a find from the previous round when the resume-timeout fallback ends a partial browse", function()
		env.items[7009] = { name = "Previous Relic", quality = 1, classID = 15, sell = 700 }
		env.items[7010] = { name = "First Page Relic", quality = 1, classID = 15, sell = 800 }
		local prev = { k = "7009:0:0:0", key = Key(7009), id = 7009, name = "Previous Relic", mode = "vendor",
			vendor = 700, price = 100, count = 1, profit = 600 }
		T.AddDeal(prev)

		page = { Result(7010, 50) }               -- 7009 is on a later page not yet read
		T.StartScan()
		assert.is_true(prev.stale)
		T.handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
		T.handlers.ITEM_SEARCH_RESULTS_UPDATED(Key(7010))
		env.now = env.now + 3                     -- resume gets no answer: partial FinishScan
		T.Tick()

		assert.is_false(T.Scan().active)
		assert.is_false(T.Scan().partial)
		assert.is_false(prev.stale)               -- cleared so another tab's scan will not drop it
		assert.equal(1, #T.Deals())
		assert.equal("Previous Relic", T.Deals()[1].name)

		-- a later complete browse where 7009 is genuinely gone still removes it
		full = true
		page = {}
		T.StartScan()
		T.handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
		assert.equal(0, #T.Deals())
	end)

	describe("a find whose item data loads during the browse", function()
		local function ReadPageWithoutItemData()
			page = { Result(7020, 50) }           -- item data not loaded yet: waits in pendingInfo
			T.StartScan()
			T.handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
			assert.equal(0, #sent.search)
			assert.equal(1, sent.more)
			env.items[7020] = { name = "Late Relic", quality = 1, classID = 15, sell = 900 }
		end

		it("is checked at once when no browse request is in flight", function()
			ReadPageWithoutItemData()
			T.ClearSent()                         -- the page request has been answered, none sent yet
			T.handlers.GET_ITEM_INFO_RECEIVED(7020, true)
			assert.is_true(T.Scan().paused)
			assert.same({ 7020 }, sent.search)
			assert.equal("check", T.Buy().purpose)
			-- the check ends, the browse goes on
			T.handlers.ITEM_SEARCH_RESULTS_UPDATED(Key(7020))
			assert.is_falsy(T.Scan().paused)
			assert.equal(2, sent.more)
		end)

		it("is checked after the answer to the request in flight", function()
			ReadPageWithoutItemData()
			T.handlers.GET_ITEM_INFO_RECEIVED(7020, true) -- the next page is on its way
			assert.is_falsy(T.Scan().paused)
			assert.equal(0, #sent.search)
			page = { Result(7021, 5000) }         -- next page, nothing below the vendor price
			T.handlers.AUCTION_HOUSE_BROWSE_RESULTS_ADDED(page)
			assert.is_true(T.Scan().paused)
			assert.same({ 7020 }, sent.search)
			assert.equal(1, sent.more)
		end)
	end)
end)
