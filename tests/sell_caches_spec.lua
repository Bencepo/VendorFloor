local wow = require("tests.helpers.wow")

-- Performance (Ben, Dec 27, SpikeSpotter: VendorFloor ranked first): the similar-item search of the
-- Sell side keeps what never changes, and computes an old cache anew in slices over frames.
describe("similar items: kept facts and caches renewed over frames", function()
	local ns, env, G, timers

	local function Item(id, name, sell)
		env.items[id] = { name = name, quality = 2, sell = sell or 200, classID = 4, subclassID = 1,
			equipLoc = "INVTYPE_CHEST", minLevel = 30, ilvl = 30 }
	end
	local function Low(id, unit) ns.db.lows[id .. ":30:0:0"] = { unit, env.time() } end
	local function Run()
		local i = 0
		while timers[1] do
			table.remove(timers, 1)()
			i = i + 1
			assert.is_true(i < 1000)
		end
	end

	before_each(function()
		timers = {}
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sales.lua",
			"Sell.lua", "SellRows.lua", "Search.lua", "Lists.lua", "BuyKit.lua", "GroupList.lua", "Groups.lua", "GroupsMat.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			require("tests.helpers.frames").FrameMock(e)
			e.C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
			e.debugprofilestop = function() return os.clock() * 1000 end
		end)
		ns.test.Init()
		G = ns.Groups
		ns.db.lows = {}
		ns.ahOpen = true
		Item(1, "Robe")
		for id = 21, 23 do
			Item(id, "Other " .. id)
			Low(id, 1000)
		end
	end)

	local function Ratio()
		return G.Similar({ id = 1, name = "Robe", itemKey = { itemID = 1, itemLevel = 30, itemSuffix = 0 } })
	end

	it("an old answer is used once more, computed anew over frames, the list redrawn once", function()
		assert.equal(5, Ratio())
		local redraws = 0
		ns.RefreshWindow = function() redraws = redraws + 1 end
		ns.db.tab = "sell"
		for id = 21, 23 do Low(id, 2000) end
		env.now = 200
		assert.equal(5, Ratio()) -- the value of a moment ago, no work in this frame
		Run()
		assert.equal(10, Ratio())
		assert.equal(1, redraws)
	end)

	it("an answer too old, and after Forget, is computed at once", function()
		assert.equal(5, Ratio())
		for id = 21, 23 do Low(id, 2000) end
		env.now = 2000
		assert.equal(10, Ratio())
		for id = 21, 23 do Low(id, 3000) end
		G.Forget()
		assert.equal(15, Ratio())
	end)

	it("with the auction house closed the renewing stops, the next question is computed at once", function()
		assert.equal(5, Ratio())
		for id = 21, 23 do Low(id, 2000) end
		env.now = 200
		assert.equal(5, Ratio())
		ns.ahOpen = false
		local redraws = 0
		ns.RefreshWindow = function() redraws = redraws + 1 end
		Run()
		assert.equal(0, redraws)
		env.now = 2000
		assert.equal(10, Ratio())
	end)

	it("an item not loaded yet is asked again, not remembered as useless", function()
		env.items[23] = nil
		assert.is_nil(Ratio())
		Item(23, "Other 23")
		G.Forget()
		assert.equal(5, Ratio())
	end)

	it("the login warm-up takes the stored keys apart in slices", function()
		ns.db.lows["junk"] = { 1, env.time() }
		G.facts.Warm()
		Run()
		assert.equal(21, G.facts.parsed["21:30:0:0"].id)
		assert.is_false(G.facts.parsed["junk"])
	end)
end)
