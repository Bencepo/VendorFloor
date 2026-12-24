local wow = require("tests.helpers.wow")

-- Item search by name finds items whose data the client has not loaded yet (#120).
describe("item names (#120)", function()
	local ns, env, T, db, frames, tickers, afters, requested

	local function FakeFrame()
		local f = { scripts = {}, events = {} }
		return setmetatable(f, { __index = function(_, k)
			if k == "SetScript" then return function(self, name, fn) self.scripts[name] = fn end end
			if k == "RegisterEvent" then return function(self, ev) self.events[ev] = true end end
			return wow.stub
		end })
	end

	-- One game frame: every running ticker once, then the timers that are due.
	local function Frame()
		for _, t in ipairs({ (table.unpack or unpack)(tickers) }) do
			if not t.cancelled then t.fn() end
		end
		for i = #tickers, 1, -1 do
			if tickers[i].cancelled then table.remove(tickers, i) end
		end
		local due = afters
		afters = {}
		for _, fn in ipairs(due) do fn() end
	end

	local function Frames(n)
		for _ = 1, n or 50 do Frame() end
	end

	local function Load(id, name)
		env.items[id] = { name = name }
		for _, f in ipairs(frames) do
			if f.events.ITEM_DATA_LOAD_RESULT then f.scripts.OnEvent(f, "ITEM_DATA_LOAD_RESULT", id, true) end
		end
	end

	local function Box()
		return { HasFocus = function() return true end }
	end

	before_each(function()
		frames, tickers, afters, requested = {}, {}, {}, {}
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Lists.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			e.BugGrabber, e.C_EncodingUtil = false, false
			e.strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
			e.CreateFrame = function()
				local f = FakeFrame()
				frames[#frames + 1] = f
				return f
			end
			e.C_Timer = {
				After = function(_, fn) afters[#afters + 1] = fn end,
				NewTicker = function(_, fn)
					local t = { fn = fn }
					function t.Cancel() t.cancelled = true end
					tickers[#tickers + 1] = t
					return t
				end,
			}
			e.C_Container = { GetContainerNumSlots = function() return 0 end, GetContainerItemID = function() end }
			e.C_Item.RequestLoadItemDataByID = function(id) requested[#requested + 1] = id end
			e.C_Item.GetItemIconByID = function() return 134400 end
		end)
		T = ns.test
		T.Init()
		db = ns.db
	end)

	it("finds an item whose data was not loaded, once it arrives, and refreshes the open list", function()
		db.lows = { ["7001:0:0:0"] = 5000 }
		local box, updates = Box(), 0
		ns.listsTest.Focus(box, { Update = function() updates = updates + 1 end })
		ns.listsTest.BuildIndex()
		Frames()
		assert.same({ 7001 }, requested)
		assert.same({}, ns.listsTest.Matches("shimm"))
		Load(7001, "Shimmering Ore")
		Frames(2)
		local m = ns.listsTest.Matches("shimm")
		assert.equal(1, #m)
		assert.equal(7001, m[1].id)
		assert.is_true(updates >= 1)
		assert.equal("Shimmering Ore", db.itemNames.names[7001])
	end)

	it("loads every item with a price, not only the first 30", function()
		db.prices, db.marketHistory = {}, {}
		for id = 8001, 8040 do db.prices[id .. ":0:0:0"] = {} end
		for id = 8041, 8045 do db.marketHistory["flip|" .. id .. ":0:0:0"] = {} end
		ns.listsTest.Focus(Box())
		ns.listsTest.BuildIndex()
		Frames()
		assert.equal(45, #requested)
		for id = 8001, 8045 do Load(id, "Ore " .. id) end
		assert.equal(45, #ns.listsTest.index)
	end)

	it("asks for nothing while no item field has the focus", function()
		db.lows = { ["7001:0:0:0"] = 5000 }
		ns.listsTest.BuildIndex()
		Frames()
		assert.same({}, requested)
	end)

	it("resolves an exact name of any case through the index", function()
		db.lows = { ["7001:0:0:0"] = 5000 }
		ns.listsTest.Focus(Box())
		ns.listsTest.BuildIndex()
		Frames()
		Load(7001, "Shimmering Ore")
		env.items[7001] = nil -- the client forgot it again
		assert.equal(7001, ns.listsTest.ItemID("  shimmering ORE "))
		assert.is_nil(ns.listsTest.ItemID("Shimmering"))
	end)

	it("knows names from earlier sessions at once and drops names of items no longer seen", function()
		db.lows = { ["7002:0:0:0"] = 5000 }
		db.itemNames = { locale = "enUS", names = { [7002] = "Old Ore", [9999] = "Gone Ore" } }
		ns.listsTest.BuildIndex()
		Frames()
		assert.equal(7002, ns.listsTest.Matches("old o")[1].id)
		assert.equal(7002, ns.listsTest.ItemID("old ore"))
		assert.is_nil(db.itemNames.names[9999])
		assert.is_nil(ns.listsTest.ItemID("gone ore"))
	end)

	it("starts the name cache again for another client language", function()
		db.lows = { ["7002:0:0:0"] = 5000 }
		db.itemNames = { locale = "deDE", names = { [7002] = "Altes Erz" } }
		ns.listsTest.BuildIndex()
		Frames()
		assert.equal("enUS", db.itemNames.locale)
		assert.same({}, ns.listsTest.Matches("altes"))
	end)
end)
