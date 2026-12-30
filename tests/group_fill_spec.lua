local wow = require("tests.helpers.wow")

-- Ben, Dec 30: deleted all groups, imported them again, and every comparison price was gone.
describe("groups: comparison prices from the stored ones", function()
	local ns, env, G, timers, loaded, at

	before_each(function()
		timers, loaded = {}, {}
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "BuyKit.lua", "GroupList.lua",
			"Groups.lua" }, function(e)
			e.VendorFloorDB = {}
			e.C_Timer = { After = function(s, fn) timers[#timers + 1] = { at = e.now + s, fn = fn } end }
			e.debugprofilestop = function() return 0 end
		end)
		ns.test.Init()
		G, at = ns.Groups, env.time()
		ns.RefreshWindow = function() end
		for id = 1, 40 do
			env.items[id] = { name = "Vest " .. id, sell = 100, classID = 4, subclassID = 2, equipLoc = "INVTYPE_CHEST",
				minLevel = 20, ilvl = 25, quality = id <= 30 and 2 or 3 }
		end
		-- the client has none of the items' data until it was asked for
		local real, kept = ns.GetItemInfo, {}
		ns.GetItemInfo = function(id) if loaded[id] then return real(id) end end
		ns.KeepItemInfo = function(id) kept[id] = true return loaded[id] end
		env.C_Item = env.C_Item or {}
		env.C_Item.GetItemInfo = function(id) timers[#timers + 1] = { at = env.now + 0.1, fn = function() loaded[id] = true end } end
		local db = ns.db
		db.suffixText = { locale = env.GetLocale and env.GetLocale() or "enUS", text = { [11] = " of the Monkey", [12] = " of the Owl" } }
		db.lows, db.lowDays = {}, {}
		for id = 1, 30 do
			db.lows[id .. ":25:11:0"] = { 1000 + id, at }
			db.lows[id .. ":25:12:0"] = { 300, at }
			db.lows[id .. ":25:0:0"] = { 7, at } -- all variants mixed
		end
		for id = 31, 40 do db.lows[id .. ":25:0:0"] = { 5000, at } end
	end)

	local function Advance(s)
		local stop = env.now + s
		while true do
			table.sort(timers, function(a, b) return a.at < b.at end)
			if not timers[1] or timers[1].at > stop then break end
			local t = table.remove(timers, 1)
			env.now = math.max(env.now, t.at)
			t.fn()
		end
		env.now = stop
	end

	local function Count(g) local n = 0 for _ in pairs(g.samples or {}) do n = n + 1 end return n end

	it("a group deleted and imported again has its prices back", function()
		G.Save(nil, { name = "M", text = "of the Monkey", type = "a:2", min = 20, max = 29, useful = false })
		Advance(10)
		assert.equal(30, Count(G.All()[1]))
		local before = G.Ratio(G.All()[1])
		local text = G.ExportSet(G.All(), "")
		G.DeleteMany({ G.All()[1] })
		G.AddSet(assert(G.ParseSet(text)))
		assert.equal(0, Count(G.All()[1]))
		Advance(10)
		assert.equal(30, Count(G.All()[1]))
		assert.equal(before, G.Ratio(G.All()[1]))
		assert.equal(" of the Monkey", G.All()[1].samples["1:25:11:0"].sx)
	end)

	it("a group for a quality takes the plain items, never a price that mixes variants", function()
		local g = G.Save(nil, { name = "B", text = "", type = "a:2", min = 0, max = 0, useful = false, qmin = 3, qmax = 3 })
		local all = G.Save(nil, { name = "A", text = "", type = "a:2", min = 0, max = 0, useful = false })
		Advance(10)
		assert.equal(10, Count(g))
		assert.equal(50, (G.Ratio(g)))
		assert.is_nil(all.samples["1:25:0:0"])
		assert.equal(70, Count(all))
	end)

	it("old prices and other levels stay out", function()
		for _, l in pairs(ns.db.lows) do l[2] = at - 20 * 86400 end
		local g = G.Save(nil, { name = "M", text = "of the Monkey", type = "a:2", min = 0, max = 0, useful = false })
		Advance(10)
		assert.equal(0, Count(g))
		for _, l in pairs(ns.db.lows) do l[2] = at end
		local high = G.Save(nil, { name = "H", text = "of the Monkey", type = "a:2", min = 30, max = 39, useful = false })
		Advance(10)
		assert.equal(0, Count(high))
	end)

	it("weapons known only by name are kept for later groups", function()
		env.items[50] = { name = "Blade", sell = 100, classID = 2, subclassID = 7, equipLoc = "INVTYPE_WEAPON", minLevel = 20, ilvl = 25, quality = 2 }
		loaded[50] = true
		local v = { name = "W", text = "of the Monkey", type = "1h", min = 0, max = 0, useful = false }
		local g = G.Save(nil, v)
		G.Sample(g, { { key = { itemID = 50, itemLevel = 25, itemSuffix = 0 }, name = "Blade of the Monkey", low = 900, drilled = true } })
		assert.equal(1, Count(g))
		G.DeleteMany({ g })
		g = G.Save(nil, v)
		Advance(10)
		assert.equal(1, Count(g))
		assert.equal(9, (G.Ratio(g)))
	end)

	it("a group that has only a few prices gets the rest, once", function()
		local g = G.Save(nil, { name = "M", text = "of the Monkey", type = "a:2", min = 0, max = 0, useful = false })
		g.samples["1:25:11:0"] = { ratio = 2, at = at, q = 2, sx = " of the Monkey" }
		Advance(10)
		assert.equal(30, Count(g))
		assert.equal(2, g.samples["1:25:11:0"].ratio)
		g.samples["2:25:11:0"] = nil
		G.FillSoon()
		Advance(10)
		assert.equal(29, Count(g))
	end)
end)
