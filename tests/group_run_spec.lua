local wow = require("tests.helpers.wow")

-- Ben, Dec 26: a material run hung on its first item and gave up; progress in percent; the first
-- find is selected when a run has finished.
describe("group runs", function()
	local ns, env, G, books, sent, timers, ready, keys

	local FILES = { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sell.lua",
		"SellRows.lua", "Lists.lua", "Search.lua", "BuyKit.lua", "GroupList.lua", "Groups.lua", "GroupsMat.lua", "Sales.lua" }
	local IDS = { 11175, 11174, 14047 }

	-- runs every timer due within the next s seconds, in order
	local function Advance(s)
		local till = env.now + s
		while true do
			local best
			for i, t in ipairs(timers) do
				if t.at <= till and (not best or t.at < timers[best].at) then best = i end
			end
			if not best then break end
			local t = table.remove(timers, best)
			env.now = math.max(env.now, t.at)
			t.fn()
		end
		env.now = till
	end

	local function Answer(id)
		G.OnEvent(nil, "COMMODITY_SEARCH_RESULTS_UPDATED", id)
	end

	local function Group(ids)
		return G.Save(nil, { kind = "mat", name = "M", ids = ids or IDS, pct = 15, minProfit = 0 })
	end

	local function Status() return ns.sideStatus.shop or "" end

	before_each(function()
		timers, ready, keys = {}, true, true
		ns, env = wow.Load("VendorFloor", FILES, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			rawset(e.Enum, "ItemCommodityStatus", { Unknown = 0, Item = 1, Commodity = 2 })
			rawset(e.Enum, "AuctionHouseFilter", { PoorQuality = 1, CommonQuality = 2 })
			require("tests.helpers.frames").FrameMock(e)
		end)
		ns.test.Init()
		G = ns.Groups
		env.C_Timer = { After = function(s, fn) timers[#timers + 1] = { at = env.now + s, fn = fn } end }
		for _, id in ipairs(IDS) do
			env.items[id] = { name = "Mat " .. id, sell = 100, classID = 7, subclassID = 5, stack = 20 }
		end
		env.GetMoney = function() return 10000000 end
		ns.ahOpen = true
		books, sent = {}, {}
		local AH = env.C_AuctionHouse
		AH.IsThrottledMessageSystemReady = function() return ready end
		AH.GetItemKeyInfo = function(k)
			if keys then return { itemName = env.items[k.itemID].name, isCommodity = true, quality = 1 } end
		end
		AH.SendSearchQuery = function(key) sent[#sent + 1] = key.itemID end
		AH.GetNumCommoditySearchResults = function(id) return books[id] and #books[id] or 0 end
		AH.GetCommoditySearchResultInfo = function(id, i)
			local e = books[id][i]
			return { unitPrice = e[1], quantity = e[2], numOwnerItems = 0, auctionID = i }
		end
		AH.GetNumItemSearchResults = function() return 0 end
		ns.RefreshWindow = function() end
		local today = math.floor(os.time() / 86400)
		ns.db.lowDays = {}
		for _, id in ipairs(IDS) do
			local days = {}
			for i = 0, 4 do days[today - i] = 1000 end
			ns.db.lowDays[ns.PlainKey(id)] = days
		end
	end)

	local function Book()
		books[11175] = { { 800, 4 } }
		books[11174] = { { 500, 10 } }
		books[14047] = { { 850, 1 } }
	end

	it("sends a dropped first query again, once the throttle is ready", function()
		G.Search(Group({ 11175 }))
		assert.same({ 11175 }, sent)
		ready = false
		G.OnEvent(nil, "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
		assert.equal(1, #sent)
		ready = true
		ns.FlushSend()
		assert.same({ 11175, 11175 }, sent)
		books[11175] = { { 800, 4 } }
		Answer(11175)
		assert.is_nil(G.run)
		assert.equal(1, #G.result.list)
	end)

	it("waits for a late item key before it searches", function()
		keys = false
		G.Search(Group({ 11175 }))
		assert.same({}, sent)
		Advance(0.4)
		assert.same({}, sent)
		keys = true
		Advance(0.2)
		assert.same({ 11175 }, sent)
	end)

	it("searches anyway when the key never comes", function()
		keys = false
		G.Search(Group({ 11175 }))
		Advance(2)
		assert.same({ 11175 }, sent)
	end)

	it("sends up to three searches at once", function()
		G.Search(Group())
		Advance(0.5)
		assert.same({ 11175, 11174, 14047 }, sent)
	end)

	it("asks an unanswered item once more, then skips it and says so", function()
		Book()
		books[11175] = nil
		local g = Group()
		G.Search(g)
		Advance(0.5)
		Answer(11174)
		Answer(14047)
		Advance(ns.Groups.Mat.ITEM_WAIT)
		assert.same({ 11175, 11174, 14047, 11175 }, sent)
		Advance(ns.Groups.Mat.ITEM_WAIT + 1)
		assert.is_nil(G.run)
		assert.equal(4, #sent)
		assert.equal(2, #G.found[g])
		assert.truthy(Status():find("1 items skipped", 1, true))
	end)

	it("takes an answer the client holds when no event came, an empty one too", function()
		Book()
		books[11175] = nil
		env.C_AuctionHouse.HasSearchResults = function(key) return key.itemID == 11175 end
		local g = Group()
		G.Search(g)
		Advance(2)
		assert.is_nil(G.run)
		assert.equal(3, #sent)
		assert.equal(2, #G.found[g])
		assert.is_nil(Status():find("skipped", 1, true))
	end)

	-- Ben, Dec 26: 14 materials took 60 to 90 s
	it("reads 14 materials, empty and listed ones, in about 15 s", function()
		local ids = {}
		for i = 1, 14 do
			local id = 20000 + i
			ids[i] = id
			env.items[id] = { name = "Ore " .. i, sell = 100, classID = 7, subclassID = 5, stack = 20 }
		end
		-- every second one has no listing and no event, the others answer after 1 s
		local send = env.C_AuctionHouse.SendSearchQuery
		env.C_AuctionHouse.SendSearchQuery = function(key)
			send(key)
			if key.itemID % 2 == 0 then
				books[key.itemID] = { { 500, 3 } }
				timers[#timers + 1] = { at = env.now + 1, fn = function() Answer(key.itemID) end }
			end
		end
		local g = Group(ids)
		local start = env.now
		G.Search(g)
		while G.run and env.now - start < 60 do Advance(0.5) end
		assert.is_nil(G.run)
		assert.is_true(env.now - start <= 17, "took " .. (env.now - start) .. " s")
		assert.equal(21, #sent) -- the seven without an answer were asked twice
	end)

	it("shows the share, the count and the time left, never backwards and under 100 %", function()
		Book()
		G.Search(Group())
		assert.equal("Groups 0 % · 1/3", Status())
		env.now = env.now + 4
		Answer(11175)
		assert.equal("Groups 33 % · 2/3", Status())
		env.now = env.now + 4
		Answer(11174)
		assert.equal("Groups 66 % · 3/3 · about 4 s left", Status())
		assert.is_true(G.run.prog.share < 1)
		Answer(14047)
		assert.is_nil(G.run)
	end)

	-- Ben, Dec 26: "about 15 s left" stood for a minute
	it("the time left grows while nothing arrives, and a late answer does not reset it", function()
		local run = { groups = { {} }, queries = {}, qi = 1, pages = 0, drill = {} }
		for i = 1, 20 do run.drill[i] = i end
		G.Progress.Start(run)
		run.prog.browse, run.prog.stage = false, "items"
		for _ = 1, 10 do
			env.now = env.now + 1
			G.Progress.Answered(run)
			table.remove(run.drill, 1)
		end
		local function Left()
			local n, unit = G.Progress.Text(run):match("about (%d+) (%a+) left")
			return tonumber(n) * (unit == "min" and 60 or 1)
		end
		local before = Left()
		assert.equal(10, before)
		env.now = env.now + 10
		local at10 = Left()
		assert.is_true(at10 > before)
		env.now = env.now + 20
		assert.is_true(Left() > at10)
		G.Progress.Answered(run)
		table.remove(run.drill, 1)
		assert.is_true(Left() > before)
		G.Progress.Stage(run, "reading")
		assert.truthy(G.Progress.Text(run):find("evaluating", 1, true))
	end)

	it("keeps the share where it was when the total grows", function()
		local run = { groups = { {} }, queries = {}, qi = 1, pages = 0, drill = { 1, 2, 3 } }
		G.Progress.Start(run)
		run.prog.browse, run.drilling = false, {}
		G.Progress.Answered(run)
		local share = run.prog.share
		for i = 4, 30 do run.drill[i] = i end
		assert.equal(share, run.prog.share)
		G.Progress.Answered(run)
		assert.is_true(run.prog.share > share and run.prog.share < 1)
	end)

	it("selects the first find of the list when the run is done, the button ready", function()
		Book()
		local g = Group()
		G.page = { root = { IsShown = function() return true end } }
		G.Search(g)
		for _, id in ipairs(IDS) do
			assert.is_nil(G.pick)
			Answer(id)
		end
		local first = G.View(g)[1]
		assert.equal(3, #G.View(g))
		assert.equal(first, G.pick)
		assert.equal(first, ns.shop.sel)
		ns.shop.inflight = "listing"
		ns.shop.ReadListings(false)
		local text, on = G.ButtonState()
		assert.is_true(on)
		assert.truthy(text:find("Buy", 1, true))
	end)

	it("keeps a find clicked while the run goes on", function()
		Book()
		local g = Group()
		G.page = { root = { IsShown = function() return true end } }
		G.Search(g)
		Answer(11175)
		G.Select({ mat = true, own = "mat:14047", unit = 850, key = { itemID = 14047 } })
		Answer(11174)
		Answer(14047)
		assert.equal(14047, G.pick.id)
		assert.equal(14047, ns.shop.sel.id)
	end)

	it("opens the first find's auctions when the tab shows again", function()
		Book()
		local g = Group()
		local shown = false
		G.page = { root = { IsShown = function() return shown end } }
		G.Search(g)
		for _, id in ipairs(IDS) do Answer(id) end
		assert.equal(G.View(g)[1], G.pick)
		assert.is_nil(ns.shop.sel)
		shown = true
		G.Refresh = function() end
		G.ShowPage()
		assert.equal(G.pick, ns.shop.sel)
	end)
end)
