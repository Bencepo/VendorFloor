local wow = require("tests.helpers.wow")

-- VendorFloorAPI (API.lua): the summary of the last full scan, prices and callbacks for other addons.
describe("VendorFloorAPI", function()
	local ns, env, T, API, timers, rows

	-- runs the timers that are due (C_Timer.After), in order
	local function RunTimers()
		local again = true
		while again do
			again = false
			for i, t in ipairs(timers) do
				if t.at <= env.now then
					table.remove(timers, i)
					t.fn()
					again = true
					break
				end
			end
		end
	end

	before_each(function()
		timers, rows = {}, {}
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "VendorFloor.lua" }, function(e)
			e.VendorFloorDB = {}
			e.debugprofilestop = function() return 0 end
			e.UnitName = function() return "Me" end
			-- only API.lua's timers are run here (the other files' ones need the frames)
			e.C_Timer = { After = function(d, fn)
				if debug.getinfo(fn, "S").source:find("API.lua", 1, true) then timers[#timers + 1] = { at = e.now + d, fn = fn } end
			end }
			e.C_AuctionHouse = {
				MakeItemKey = function(id, lvl, suffix)
					return { itemID = id, itemLevel = lvl or 0, itemSuffix = suffix or 0, battlePetSpeciesID = 0 }
				end,
				ReplicateItems = function() end,
				GetNumReplicateItems = function() return #rows end,
				IsThrottledMessageSystemReady = function() return true end,
				GetReplicateItemLink = function(i) return rows[i + 1].link end,
				GetReplicateItemInfo = function(i)
					local r = rows[i + 1]
					return nil, nil, r.count, 1, true, 1, 0, 0, 0, r.buyout, 0, false, nil, r.owner or "Seller", nil, 0, r.id, true
				end,
			}
		end)
		env.items[100] = { name = "Linen Cloth", sell = 1, stack = 20, classID = 7, subclassID = 5 }
		env.items[200] = { name = "Iron Ore", sell = 1, stack = 20, classID = 7, subclassID = 7 }
		env.items[300] = { name = "Elixir", sell = 1, stack = 5, classID = 0, subclassID = 2 }
		T = ns.test
		T.Init()
		T.handlers.AUCTION_HOUSE_SHOW()
		API = env.VendorFloorAPI
	end)

	local function Row(id, buyout, count, link, owner)
		rows[#rows + 1] = { id = id, buyout = buyout, count = count, owner = owner,
			link = link or ("|Hitem:" .. id .. "::::::::|h[x " .. #rows .. "]|h") }
	end

	local function RunFull()
		T.StartFull()
		T.handlers.REPLICATE_ITEM_LIST_UPDATE()
		local full = T.Full()
		for _ = 1, 200 do
			if not full.active then break end
			env.now = env.now + 3
			T.FullTick(env.now)
		end
		assert.is_false(full.active)
	end

	local function Sample()
		Row(100, 1000, 10, "|Hitem:100::::::::|h[A]|h") -- 100 per unit
		Row(100, 400, 5, "|Hitem:100::::::::|h[cheapest]|h") -- 80 per unit
		Row(100, 900, 9) -- 100 per unit
		Row(100, 10, 1, nil, "Me") -- own auction: left out
		Row(200, 300, 3) -- 100 per unit
		Row(300, 50, 1)
	end

	it("has nothing before a full scan", function()
		assert.equal(1, API.version)
		assert.is_nil(API.GetScanInfo())
		assert.equal(0, API.IterateScan(function() error("no entries") end))
	end)

	it("builds one entry per item key: cheapest per unit, quantity, the cheapest auction's link", function()
		Sample()
		RunFull()
		local info = API.GetScanInfo()
		assert.truthy(info)
		assert.equal(6, info.count)
		assert.equal(3, info.keys)
		assert.is_true(info.complete)
		local got = {}
		assert.equal(3, API.IterateScan(function(e) got[e.itemID] = e end))
		assert.equal(80, got[100].minBuyout)
		assert.equal(24, got[100].quantity)
		assert.equal("|Hitem:100::::::::|h[cheapest]|h", got[100].link)
		assert.equal(7, got[100].classID)
		assert.equal(5, got[100].subClassID)
		assert.equal(0, got[100].itemLevel)
		assert.equal(100, got[200].minBuyout)
		assert.equal(3, got[200].quantity)
	end)

	it("filters by class", function()
		Sample()
		RunFull()
		local ids = {}
		assert.equal(2, API.IterateScan(function(e) ids[#ids + 1] = e.itemID end, { classID = 7 }))
		assert.equal(1, API.IterateScan(function() end, { classID = { 0, 99 } }))
		assert.equal(3, API.IterateScan(function() end, { classID = { 0, 7 } }))
		assert.equal(0, API.IterateScan(function() end, { classID = 2 }))
	end)

	it("GetPrice: the scan first, then VendorFloor's history, then shared prices", function()
		Sample()
		RunFull()
		local low, usual, source, age = API.GetPrice(100)
		assert.equal(80, low)
		assert.truthy(usual)
		assert.equal("scan", source)
		assert.equal(0, age)
		-- the same with a link
		assert.equal(80, (API.GetPrice("|cffffffff|Hitem:100::::::::|h[Linen Cloth]|h|r")))
		-- an item the scan did not see: the history
		ns.db.lows["400:0:0:0"] = { 55, os.time() - 60 }
		ns.db.prices["400:0:0:0"] = { [1] = 70 }
		low, usual, source, age = API.GetPrice(400)
		assert.equal(55, low)
		assert.equal(70, usual)
		assert.equal("history", source)
		assert.is_true(age >= 60 and age < 70)
		-- shared prices
		ns.CommunityPrice = function(id) if id == 500 then return 90, 60, 4 end end
		low, usual, source, age = API.GetPrice(500)
		assert.equal(60, low)
		assert.equal(90, usual)
		assert.equal("shared", source)
		assert.is_nil(age)
		assert.is_nil(API.GetPrice(600))
	end)

	it("GetPrice falls back to the history without a scan this session", function()
		ns.db.lows = { ["100:0:0:0"] = { 77, os.time() - 10 } }
		local low, _, source = API.GetPrice(100)
		assert.equal(77, low)
		assert.equal("history", source)
	end)

	it("fires ScanDone one frame after the summary is complete, then PricesUpdated", function()
		local done, prices, progress = nil, 0, nil
		API.RegisterCallback("A", "ScanDone", function(info) done = info end)
		API.RegisterCallback("A", "PricesUpdated", function() prices = prices + 1 end)
		API.RegisterCallback("A", "ScanProgress", function(d, t) progress = { d, t } end)
		Sample()
		RunFull()
		assert.is_nil(done) -- not in the same frame
		RunTimers()
		assert.truthy(done)
		assert.equal(3, done.keys)
		assert.same({ 6, 6 }, progress)
		assert.equal(1, prices)
		API.UnregisterCallback("A", "ScanDone")
		done = nil
		env.now = env.now + 1000
		ns.API.Begin()
		ns.API.Done(0)
		RunTimers()
		assert.is_nil(done)
	end)

	it("protects VendorFloor and the other consumers from a failing callback, told once in debug mode", function()
		local said, ok = {}, 0
		env.DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) said[#said + 1] = m end }
		ns.db.apiDebug = true
		API.RegisterCallback("Bad", "PricesUpdated", function() error("boom") end)
		API.RegisterCallback("Good", "PricesUpdated", function() ok = ok + 1 end)
		assert.has_no.errors(function() ns.API.Fire("PricesUpdated") end)
		assert.has_no.errors(function() ns.API.Fire("PricesUpdated") end)
		assert.equal(2, ok)
		assert.equal(2, ns.API.errors)
		local told = 0
		for _, m in ipairs(said) do if m:find("boom") then told = told + 1 end end
		assert.equal(1, told)
	end)

	it("says nothing in chat without debug mode", function()
		local said = 0
		env.DEFAULT_CHAT_FRAME = { AddMessage = function() said = said + 1 end }
		API.RegisterCallback("Bad", "ScanDone", function() error("boom") end)
		ns.API.Fire("ScanDone", {})
		assert.equal(0, said)
	end)

	it("throttles PricesUpdated to once per 5 seconds", function()
		local n = 0
		API.RegisterCallback("A", "PricesUpdated", function() n = n + 1 end)
		for _ = 1, 10 do ns.API.PricesChanged() end
		RunTimers()
		assert.equal(1, n)
		env.now = env.now + 1
		for _ = 1, 10 do ns.API.PricesChanged() end
		RunTimers()
		assert.equal(1, n) -- waits for the gap
		env.now = env.now + 4
		RunTimers()
		assert.equal(2, n)
		-- a price stored (Prices.lua) asks for it too
		env.now = env.now + 10
		ns.StorePrice("100:0:0:0", 50)
		RunTimers()
		assert.equal(3, n)
	end)

	it("rejects unknown events and keeps the previous summary while a new scan is read", function()
		assert.is_false(API.RegisterCallback("A", "Nope", function() end))
		Sample()
		RunFull()
		ns.API.Begin()
		ns.API.Record("999:0:0:0", nil, 999, nil, 5, 1, false)
		assert.equal(3, API.GetScanInfo().keys)
	end)

	it("GetDisenchantValue: the tooltip's disenchant value, rounded; nil without one", function()
		local asked
		ns.DisenchantValue = function(item)
			asked = item
			if item == 5000 then return 123.6 end
		end
		assert.equal(124, API.GetDisenchantValue(5000))
		assert.equal(5000, asked)
		assert.is_nil(API.GetDisenchantValue("|Hitem:1::::::::|h[x]|h"))
		asked = nil
		assert.is_nil(API.GetDisenchantValue(nil))
		assert.is_nil(API.GetDisenchantValue({}))
		assert.is_nil(asked)
	end)
end)
