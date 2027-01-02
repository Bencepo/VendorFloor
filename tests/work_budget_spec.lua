local wow = require("tests.helpers.wow")
local FrameMock = require("tests.helpers.frames").FrameMock

-- Guard against frame drops: how much work one action may do. Nothing is timed (CI machines vary), calls are
-- counted: game API reads, redraws and auction house queries. Each budget is about 1.5 times what the addon did
-- when it was written; "now" in a comment is that count. A test that fails here means a change made an action do
-- more work: look for a loop that asks the game again for what it could have read once. All data is made up.

local FILES = {}
do
	local inCore = false
	for line in io.lines("VendorFloor.toc") do
		line = line:gsub("%s+$", ""):gsub("\\", "/")
		if line == "Core.lua" then inCore = true end
		if line:match("%.lua$") and (not inCore or line == "VendorFloor.lua") then FILES[#FILES + 1] = line end
		if line == "VendorFloor.lua" then inCore = false end
	end
end

local function Key(id) return { itemID = id, itemLevel = 20, itemSuffix = 0, battlePetSpeciesID = 0 } end
local function PlainKey(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end

describe("work budget per action", function()
	local ns, env, AH, H

	local function Count(name, by) H.n[name] = (H.n[name] or 0) + (by or 1) end
	local function N(name) return H.n[name] or 0 end
	local function Reset() H.n = {} end
	local function Within(name, most)
		assert.is_true(N(name) <= most, ("%s: %d calls, budget %d"):format(name, N(name), most))
	end
	-- an event to every frame of the addon that asked for it, as in the game
	local function Fire(event, ...)
		for _, f in ipairs(H.frames.all) do
			if f.events and f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
		end
	end
	-- the game goes on: frames drawn, timers and tickers run
	local function Pass(seconds, each)
		for _ = 1, math.floor(seconds * 10 + 0.5) do
			env.now = env.now + 0.1
			local due, rest = {}, {}
			for _, t in ipairs(H.timers) do
				if t.at <= env.now then due[#due + 1] = t else rest[#rest + 1] = t end
			end
			H.timers = rest
			for _, t in ipairs(due) do
				t.fn()
				if t.every then H.timers[#H.timers + 1] = { at = env.now + t.every, every = t.every, fn = t.fn } end
			end
			for _, f in ipairs(H.frames.all) do
				if f.shown and f.scripts.OnUpdate then f.scripts.OnUpdate(f, 0.1) end
			end
			if each then each() end
		end
	end

	before_each(function()
		H = { n = {}, timers = {}, bags = {}, owned = {}, browse = {}, listing = {}, searched = {}, asked = 0 }
		ns, env = wow.Load("VendorFloor", FILES, function(e)
			e.LibStub, e.strmatch = false, string.match
			local frames = FrameMock(e)
			H.frames = frames
			local m = frames.methods
			function m.RegisterEvent(f, ev) f.events = f.events or {} f.events[ev] = true end
			function m.UnregisterEvent(f, ev) if f.events then f.events[ev] = nil end end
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
			e.Enum = { BagIndex = { ReagentBag = 5 }, ItemCommodityStatus = { Unknown = 0, Item = 1, Commodity = 2 } }
			e.C_Timer = {
				After = function(s, fn) H.timers[#H.timers + 1] = { at = e.now + s, fn = fn } end,
				NewTicker = function(s, fn)
					H.timers[#H.timers + 1] = { at = e.now + s, every = s, fn = fn }
					return {}
				end,
			}
			e.GetBindingKey = function() return nil end
			e.GetMoney = function() return 10000000 end
			e.PlaySound = function() end
			e.debugprofilestop = function() return 0 end
			e.ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot)
				return { bag = bag, slot = slot, id = H.bags[slot] and H.bags[slot].itemID }
			end }
			e.C_Container = {
				GetContainerNumSlots = function(bag) return bag == 0 and #H.bags or 0 end,
				GetContainerItemInfo = function(bag, slot)
					Count("GetContainerItemInfo")
					return bag == 0 and H.bags[slot] or nil
				end,
			}
			local info = e.GetItemInfo
			e.GetItemInfo = function(item) Count("GetItemInfo") return info(item) end
			e.C_Item.GetItemInfo = e.GetItemInfo
			e.C_Item.RequestLoadItemDataByID = function() Count("RequestLoadItemDataByID") end
		end)
		AH = env.C_AuctionHouse
		local function Set(name, fn) rawset(AH, name, fn) end
		Set("IsThrottledMessageSystemReady", function() return true end)
		Set("GetItemKeyFromItem", function(loc) return Key(loc.id) end)
		Set("GetItemCommodityStatus", function() return 1 end)
		Set("IsSellItemValid", function() return true end)
		Set("GetItemKeyInfo", function() return { isCommodity = false } end)
		Set("QueryOwnedAuctions", function() Count("query") end)
		Set("GetNumOwnedAuctions", function() return #H.owned end)
		Set("GetOwnedAuctionInfo", function(i) Count("GetOwnedAuctionInfo") return H.owned[i] end)
		Set("SendBrowseQuery", function() Count("query") end)
		Set("RequestMoreBrowseResults", function() Count("query") end)
		Set("SearchForItemKeys", function(keys)
			Count("query") Count("SearchForItemKeys")
			H.keys = keys
		end)
		Set("SendSearchQuery", function(key)
			Count("query") Count("SendSearchQuery")
			H.searched[#H.searched + 1] = key.itemID
		end)
		Set("HasFullBrowseResults", function() return true end)
		Set("GetBrowseResults", function() Count("GetBrowseResults") return H.browse end)
		Set("HasSearchResults", function() return false end)
		Set("GetNumItemSearchResults", function() return #H.listing end)
		Set("GetItemSearchResultInfo", function(_, i) Count("GetItemSearchResultInfo") return H.listing[i] end)
		Set("CalculateItemDeposit", function() return 10 end)
		Set("PostItem", function() Count("PostItem") end)
		ns.test.Init()
		ns.BuildUI()
		ns.ui:Show()
		ns.ahOpen = true
		ns.SetAHEvents(true)
		-- redraws counted
		for _, name in ipairs({ "DrawSell", "Refresh", "RefreshWindow" }) do
			local was = ns[name]
			ns[name] = function(...) Count(name) return was(...) end
		end
	end)

	local function Link(id, name) return "|cff1eff00|Hitem:" .. id .. ":::::::1:30|h[" .. name .. "]|h|r" end

	-- rows pieces of gear in the bags, auctions of your own (of the same items), each with a current low
	local function Stock(rows, auctions)
		local browse = {}
		for i = 1, rows do
			local id = 100 + i
			env.items[id] = { name = ("Blade %02d"):format(i), quality = 2, sell = 100, classID = 2, subclassID = 7,
				ilvl = 20, equipLoc = "INVTYPE_WEAPON" }
			H.bags[i] = { itemID = id, stackCount = 1, hyperlink = Link(id, env.items[id].name), iconFileID = 1 }
			browse[i] = { itemKey = Key(id), minPrice = 1000 + i, totalQuantity = 2 }
		end
		for i = 1, auctions do
			local id = 101 + (i - 1) % rows
			H.owned[i] = { auctionID = i, itemKey = Key(id), quantity = 1, buyoutAmount = 5000 + i, status = 0,
				itemLink = Link(id, env.items[id].name), timeLeftSeconds = 5 * 3600 }
		end
		return browse
	end

	-- the Sell list on screen with every current low known, quiet for a while
	local function SellOpen()
		H.browse = Stock(60, 100)
		ns.SetSide("sell")
		ns.SetSellPage("sell")
		ns.SellScan()
		ns.SellScanAll(true)
		Pass(0.3)
		Fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
		Pass(3)
		ns.Refresh()
		Pass(12)
		assert.equal(60, #ns.sell.rows)
		Reset()
	end

	-- Spike: each of the rows read every auction of yours at each redraw (4,500 reads and more, Jan 2).
	it("1. one redraw of the Sell list, 60 rows and 100 auctions of yours", function()
		SellOpen()
		env.now = env.now + 11 -- nothing read earlier is still good enough
		ns.DrawSell()
		assert.is_true(N("GetOwnedAuctionInfo") > 0)
		Within("GetOwnedAuctionInfo", 150) -- now 100: the list once
		Within("GetItemInfo", 220) -- now 148: 2 or 3 a row
		Within("GetContainerItemInfo", 90) -- now 60: each slot once
		Within("RequestLoadItemDataByID", 0)
		Within("query", 0)
	end)

	-- Spike: a post asked for the list two or three times, each with every price worked out anew (144 ms, Dec 29).
	it("2. one post", function()
		SellOpen()
		local S = ns.sell
		local row
		for _, r in ipairs(S.rows) do
			local p = ns.SellPlanNow(r)
			if p.price and not (p.hold or p.waits or p.vendor) then row = r break end
		end
		if not row then -- every item has one up already: take the auctions of one down
			row = S.rows[1]
			for i = #H.owned, 1, -1 do
				if H.owned[i].itemKey.itemID == row.id then table.remove(H.owned, i) end
			end
			Fire("OWNED_AUCTIONS_UPDATED")
			Pass(1)
		end
		S.sel, row.plan = row, nil
		Reset()
		assert.is_true(ns.SellPost(row))
		Pass(0.1)
		Fire("AUCTION_HOUSE_AUCTION_CREATED", 999)
		Fire("BAG_UPDATE_DELAYED")
		Pass(1)
		assert.equal(1, N("PostItem"))
		assert.is_true(N("DrawSell") >= 1)
		Within("DrawSell", 4) -- now 3: the post, its confirmation, the bags
		Within("GetOwnedAuctionInfo", 150) -- now 98: the list once
		Within("query", 2) -- now 1: the next item's low
	end)

	-- Spike: 500 listed auctions were read three times at each check and purchase (25 ms, Jan 2).
	it("3. a Snipe check and purchase of an item with 500 auctions", function()
		env.items[9000] = { name = "Common Relic", quality = 1, classID = 15, sell = 5000 }
		for i = 1, 500 do H.listing[i] = { auctionID = i, buyoutAmount = 1000 + i, quantity = 1 } end
		local d = { k = "9000:0:0:0", id = 9000, name = "Common Relic", vendor = 5000, price = 1001, count = 1,
			profit = 3999, listed = 500, mode = "vendor", key = PlainKey(9000) }
		ns.test.AddDeal(d)
		ns.db.bigOn = false -- a big find is shown at once, which reads its rows a second time
		for _, purpose in ipairs({ "check", "buy" }) do
			Reset()
			ns.Verify(d, purpose)
			Pass(0.1)
			Fire("ITEM_SEARCH_RESULTS_UPDATED", d.key)
			assert.is_true(N("GetItemSearchResultInfo") >= 500, purpose)
			Within("GetItemSearchResultInfo", 750) -- now 500: once a row
			Within("SendSearchQuery", 1)
			Within("GetOwnedAuctionInfo", 0)
			Within("GetItemInfo", 1500) -- now 1002: the stack size, twice a row (prices kept, offer picked)
			Pass(0.5)
			Within("Refresh", 3) -- now 2
		end
	end)

	-- Spike: the quick round searched its items one by one (30 checks took 16.6 s, Jan 2).
	it("4. a quick round over 200 items", function()
		local db = ns.db
		db.loop, db.interval, db.minProfit, db.minPercent, db.minSlot, db.bigOn = true, 30, 1, 0, 0, false
		db.watch = {}
		for i = 1, 200 do
			env.items[8000 + i] = { name = "Ware " .. i, quality = 1, classID = 15, sell = 500 }
			db.watch[8000 + i] = { hits = 300 - i }
		end
		local below = { [8007] = true, [8090] = true, [8199] = true }
		Reset()
		ns.Sources.On = function() return false end -- the quick round whatever brings more finds
		ns.NextRound()
		for _ = 1, 4 do
			Pass(0.1)
			local page = {}
			for i, key in ipairs(H.keys) do
				page[i] = { itemKey = key, minPrice = below[key.itemID] and 50 or 900, totalQuantity = 1 }
			end
			H.browse, H.keys = page, {}
			Fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
		end
		-- the checks: no auction left
		for _ = 1, 10 do
			local id = H.searched[#H.searched]
			if id then Fire("ITEM_SEARCH_RESULTS_UPDATED", PlainKey(id)) end
			Pass(0.2)
		end
		assert.is_false(ns.scan.active)
		Within("SearchForItemKeys", 4) -- now 4, of 50 items each
		for _, id in ipairs(H.searched) do assert.is_true(below[id] == true, "searched by itself: " .. id) end
		Within("SendSearchQuery", 4) -- now 3
		Within("query", 8) -- now 7
		Within("GetBrowseResults", 6) -- now 4: once a page
	end)

	-- Spike: every row of a round asked for its item data again, with an event each for every addon, and after a
	-- pause for checks the whole list was made anew (30,000 rows, 16 MB, Jan 2).
	it("5. a list round of several pages with merchant prices already known", function()
		local db = ns.db
		db.minProfit, db.minPercent, db.minSlot, db.bigOn = 1, 0, 0, false
		local known = ns.VendorTable()
		local function Page(from)
			local page = {}
			for i = 1, 500 do
				local id = 20000 + from + i
				known[id] = 500 -- read on an earlier visit, the item data forgotten since
				page[i] = { itemKey = PlainKey(id), minPrice = 900, totalQuantity = 1 }
			end
			return page
		end
		env.items[7001] = { name = "Cheap Relic", quality = 1, classID = 15, sell = 500 }
		local first, second = Page(0), Page(500)
		second[1] = { itemKey = PlainKey(7001), minPrice = 50, totalQuantity = 1 }
		Reset()
		ns.StartScan()
		rawset(AH, "HasFullBrowseResults", function() return false end)
		H.browse = first
		Fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
		Pass(0.1)
		Fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", second) -- a strong find: the list pauses for its check
		assert.same({ 7001 }, H.searched)
		Pass(0.1)
		Fire("ITEM_SEARCH_RESULTS_UPDATED", PlainKey(7001))
		for p = 2, 3 do
			Pass(0.1)
			if p == 3 then rawset(AH, "HasFullBrowseResults", function() return true end) end
			Fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", Page(p * 500))
		end
		assert.equal(2000, ns.scan.seen)
		assert.is_false(ns.scan.active)
		Within("GetItemInfo", 3) -- now 1, for the one find, none for the 1,999 other rows
		Within("RequestLoadItemDataByID", 0)
		-- the first page only; the further pages came with their rows
		Within("GetBrowseResults", 1) -- now 1
	end)

	-- Spike: a purchase in Groups made a text of each of 100,000 kept rows (200 ms) and drew too often.
	it("6. a Groups purchase with 10,000 kept browse rows", function()
		ns.SetSide("shop")
		local G = ns.Groups
		local rows, level = G.rows.New(), {}
		for i = 1, 10000 do
			rows.id[i], rows.suffix[i], rows.pet[i], rows.price[i], rows.qty[i] = 30000 + i, 0, 0, 100, 1
			level[i] = Key(30000 + i).itemLevel or 0
		end
		rows.level = setmetatable({}, { __index = function(_, i) Count("key of a kept row") return level[i] end })
		G.cache[1] = { at = env.now, rows = rows, first = 1, last = 10000 }
		G.bids[77] = { c = { id = 30005, name = "Kept", key = Key(30005), qty = 1 }, per = 1, at = env.now }
		Reset()
		Fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 77)
		Pass(1)
		assert.is_nil(G.bids[77])
		assert.equal("gone", rows.skip[5])
		Within("key of a kept row", 2) -- now 1: only rows of the bought item
		Within("RefreshWindow", 3) -- now 2
		Within("Refresh", 3) -- now 2
		Within("DrawSell", 0)
		Within("query", 0)
	end)

	-- Spike: the full scan read all waiting auctions of an item in one frame, thousands of a commodity.
	it("7. the full scan stops at its time limit within one item", function()
		rawset(AH, "GetReplicateItemLink", function() return nil end)
		rawset(AH, "GetReplicateItemInfo", function()
			Count("GetReplicateItemInfo")
			return nil, nil, 1, 1, true, 1, 0, 0, 0, 500, 0, false, nil, "Seller", nil, 0, 7000, false -- not complete yet
		end)
		local full, list = ns.test.Full(), {}
		for i = 0, 4999 do list[#list + 1] = i end
		full.pend, full.pendN = { [7000] = list }, #list
		Reset()
		assert.is_false(ns.FullRetry(7000, -1)) -- the time is up already
		Within("GetReplicateItemInfo", 15) -- now 10: one look at the clock
		-- the next frame goes on where it stopped
		assert.is_false(ns.FullRetry(7000, -1))
		assert.equal(21, full.pend[7000].at)
	end)

	-- Spike: the day bar read the bags and every auction of yours for each row, every few looks (Jan 2).
	it("8. the Snipe page idle for 20 seconds, the day bar shown", function()
		Stock(60, 100)
		local B = ns.DayBar
		if not B.bar then -- the menu look only: a stand-in bar for its clock
			B.bar, B.window, B.Paint = ns.ui.status, ns.ui, function() end
			H.timers[#H.timers + 1] = { at = env.now + B.EVERY, every = B.EVERY, fn = B.Update }
		end
		local looks, update = 0, B.State
		B.State = function() looks = looks + 1 return update() end
		Reset()
		local tick = 0
		Pass(20, function()
			tick = tick + 1
			if tick % 10 == 0 then Fire("BAG_UPDATE_DELAYED") end -- loot or mail comes in
		end)
		assert.is_true(looks > 0)
		assert.is_true(N("GetOwnedAuctionInfo") > 0)
		Within("GetOwnedAuctionInfo", 300) -- now 200: one read, kept for 10 s
		Within("GetContainerItemInfo", 800) -- now 540: the bags every 2 s at most
		Within("DrawSell", 0)
		Within("query", 0)
	end)
end)
