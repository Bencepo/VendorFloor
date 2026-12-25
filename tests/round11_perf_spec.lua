local wow = require("tests.helpers.wow")

-- Round 11 (Ben, Dec 25, SpikeSpotter log): with the auction house open VendorFloor took 40-86 ms
-- per frame for over a minute on ITEM_KEY_ITEM_INFO_RECEIVED, GET_ITEM_INFO_RECEIVED and
-- ITEM_DATA_LOAD_RESULT. Item data events come in bursts (hundreds per second); each one must not
-- loop over the whole result list or redraw the window.
describe("round 11: item data bursts", function()
	local ns, env

	local ROWS, EVENTS = 400, 2000

	local function Load()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua" }, function(e)
			e.VendorFloorDB = {}
			e.VendorFloorCharDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
		end)
		ns.test.Init()
	end

	-- a search with ROWS results whose item data is not there yet (names "item:<id>")
	local function Results()
		local S = ns.shop
		local list = {}
		for i = 1, ROWS do
			list[i] = { itemKey = { itemID = 1000 + i, itemLevel = 0, itemSuffix = 0 }, totalQuantity = 1, minPrice = 100 + i }
		end
		env.C_AuctionHouse.GetBrowseResults = function() return list end
		env.C_AuctionHouse.GetItemKeyInfo = function(key)
			local it = env.items[key.itemID]
			return it and { itemName = it.name, quality = 1, iconFileID = 1, isCommodity = false } or nil
		end
		env.C_AuctionHouse.HasFullBrowseResults = function() return true end
		S.ReadBrowse()
		S.panel, S.tab = { IsShown = function() return true end }, "Search"
		return S
	end

	local function Bench(timers)
		local S = Results()
		local redraws = 0
		ns.RefreshWindow = function() redraws = redraws + 1 end
		S.RenderList = function() redraws = redraws + 1 end
		local t0 = os.clock()
		for n = 1, EVENTS do
			-- the data of one row in five comes in; the rest are other items (bags, tooltips, Auctionator)
			local id = (n % 5 == 0) and (1000 + (n / 5 - 1) % ROWS + 1) or (90000 + n)
			if id < 90000 then env.items[id] = { name = "Item " .. id, sell = 1 } end
			S.events[n % 2 == 0 and "ITEM_KEY_ITEM_INFO_RECEIVED" or "GET_ITEM_INFO_RECEIVED"](id, true)
			if timers and n % 50 == 0 then timers() end -- the game's frames: about 50 events per frame in a burst
		end
		if timers then timers() end
		local ms = (os.clock() - t0) * 1000
		return ms, redraws, S
	end

	it("a burst of item data events gives a handful of redraws, not one per event", function()
		Load()
		local pending = {}
		rawset(env, "C_Timer", { After = function(_, fn) pending[#pending + 1] = fn end })
		local function RunTimers()
			local run = pending
			pending = {}
			for _, fn in ipairs(run) do fn() end
		end
		rawset(env, "debugprofilestop", function() return os.clock() * 1000 end)
		local ms, redraws, S = Bench(RunTimers)
		print(("\n[perf] %d item data events, %d result rows: %.1f ms in the handlers, %d redraws"):format(EVENTS, ROWS, ms, redraws))
		assert.is_true(redraws >= 1)
		assert.is_true(redraws <= EVENTS / 50 + 1)
		-- every row got its name
		for _, r in ipairs(S.results) do assert.is_nil(r.name:find("^item:")) end
	end)

	it("events for items not in the list do no work at all", function()
		Load()
		rawset(env, "C_Timer", { After = function() error("no timer for an item not in the list") end })
		local S = Results()
		local redraws = 0
		ns.RefreshWindow = function() redraws = redraws + 1 end
		S.RenderList = function() redraws = redraws + 1 end
		for n = 1, 500 do S.events.GET_ITEM_INFO_RECEIVED(90000 + n, true) end
		assert.equal(0, redraws)
	end)

	it("the Tick redraws at most every 0.2 s however often refreshSoon is set", function()
		Load()
		local n = 0
		ns.Refresh = function() n = n + 1 end
		for i = 1, 20 do
			env.now = i * 0.05 -- the window's clock: every 0.1 s, here twice as often
			ns.refreshSoon = true
			ns.Tick()
		end
		assert.is_true(n <= 6, "redraws: " .. n)
		assert.is_true(n >= 4)
	end)
end)
