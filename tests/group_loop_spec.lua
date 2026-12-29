local wow = require("tests.helpers.wow")

-- Ben: a continuous mode for the group search.
describe("group search, continuous", function()
	local ns, env, G, timers, searches, alerts, group

	local function Find(name, unit)
		return { id = 901, name = name, unit = unit, price = 1000, profit = 1000 - unit, key = { itemID = 901, itemLevel = 8 } }
	end

	before_each(function()
		timers, searches, alerts = {}, {}, 0
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sell.lua",
			"SellRows.lua", "Search.lua", "BuyKit.lua", "GroupList.lua", "Groups.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
		end)
		env.C_Timer = { After = function(_, f) timers[#timers + 1] = f end,
			NewTicker = function() return { Cancel = function() end } end }
		ns.test.Init()
		G = ns.Groups
		group = { name = "Axes", samples = {} }
		ns.db.groups = { group }
		G.sel = group
		ns.ahOpen = true
		ns.RefreshWindow = function() end
		ns.Alert = function() alerts = alerts + 1 end
		ns.ScanActive = function() return false end
		G.Search = function(groups, loop)
			searches[#searches + 1] = { groups = groups, loop = loop }
			G.loop.round, G.loop.nextAt = G.loop.round + 1, nil
			return true
		end
	end)

	it("runs rounds with a pause, counting down", function()
		G.SetContinuous(true)
		assert.equal(1, #searches)
		assert.is_true(searches[1].loop)
		env.now = 1
		G.LoopStep() -- the round is over: the pause starts
		env.now = 10
		G.LoopStep()
		assert.equal("Round 1 · next in 21 s", ns.sideStatus.shop)
		assert.equal(1, #searches)
		env.now = 40
		G.LoopStep()
		assert.equal(2, #searches)
	end)

	it("waits while something else runs, and stops when switched off", function()
		ns.sell.all = { keys = {}, i = 0 }
		G.SetContinuous(true)
		assert.equal(0, #searches)
		ns.sell.all = nil
		ns.buy.state = "quoting"
		env.now = 5
		G.LoopStep()
		assert.equal(0, #searches)
		ns.buy.state = nil
		env.now = 10
		G.LoopStep()
		assert.equal(1, #searches)
		G.SetContinuous(false)
		env.now = 100
		for _, f in ipairs(timers) do f() end
		assert.equal(1, #searches)
	end)

	it("stops when the auction house closes", function()
		G.SetContinuous(true)
		G.OnEvent(nil, "AUCTION_HOUSE_CLOSED")
		assert.is_false(G.loop.on)
	end)

	it("pins new finds until clicked and sounds once per round", function()
		local old = Find("Old", 100)
		G.result = { groups = { group }, list = { old } }
		G.SetContinuous(true)
		local new = Find("New", 500)
		G.result.list = { old, new }
		G.LoopFound(G.result.list)
		assert.equal(1, alerts)
		assert.equal("New", (G.View(group))[1].name)
		G.LoopFound(G.result.list)
		assert.equal(1, alerts)
		G.LoopSeen(new)
		assert.equal("Old", (G.View(group))[1].name)
	end)
end)
