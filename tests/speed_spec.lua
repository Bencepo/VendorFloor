local wow = require("tests.helpers.wow")
local FrameMock = require("tests.helpers.frames").FrameMock

-- Ben, Dec 29: "every find drops the frame rate": on the Sell side each one worked out every price anew.
describe("speed of the Sell list and the day bar (Jan 2)", function()
	local ns, env, timers

	before_each(function()
		local files, inCore = {}, false
		for line in io.lines("VendorFloor.toc") do
			line = line:gsub("%s+$", ""):gsub("\\", "/")
			if line == "Core.lua" then inCore = true end
			if line:match("%.lua$") and (not inCore or line == "VendorFloor.lua") then files[#files + 1] = line end
			if line == "VendorFloor.lua" then inCore = false end
		end
		ns, env = wow.Load("VendorFloor", files, function(e)
			e.LibStub, e.strmatch = false, string.match
			local frames = FrameMock(e)
			local m = frames.methods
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
			e.Enum = { BagIndex = { ReagentBag = 5 } }
			timers = {}
			e.C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end, NewTicker = function() return {} end }
			e.GetBindingKey = function() return nil end
			e.GetMoney = function() return 0 end
			e.C_Container = { GetContainerNumSlots = function() return 0 end }
		end)
		timers = {}
		ns.test.Init()
		ns.BuildUI()
		ns.ui:Show()
		ns.ahOpen = true
	end)

	local function Row(id) return { id = id, key = "k" .. id, name = "Item " .. id, count = 1, commodity = true } end
	local function Plans()
		local n = 0
		ns.SellPlan = function(row)
			n = n + 1
			row.pass, row.plan = ns.sell.pass, { post = {}, price = n }
			return row.plan
		end
		return function() return n end
	end

	it("keeps the plan of a row for some seconds, anew after a change and for the selected row", function()
		local plans, row, sell = Plans(), Row(16), ns.sell
		sell.keep = true
		env.now = 100
		ns.SellPlanNow(row)
		env.now = 104
		ns.SellPlanNow(row)
		assert.equal(1, plans())
		env.now = 106 -- too old
		ns.SellPlanNow(row)
		assert.equal(2, plans())
		row.count = 2
		ns.SellPlanNow(row)
		assert.equal(3, plans())
		sell.lows[row.key] = { unit = 50 } -- a fresh look at the auction house
		ns.SellPlanNow(row)
		assert.equal(4, plans())
		ns.db.sellOne = not ns.db.sellOne
		ns.SellPlanNow(row)
		assert.equal(5, plans())
		sell.sel = row
		ns.SellPlanNow(row)
		ns.SellPlanNow(row)
		assert.equal(7, plans())
	end)

	it("draws the Sell list once for several changes of one frame, the button at once", function()
		ns.db.tab = "sell"
		for _, f in ipairs({ ns.frameCounter }) do f:GetScript("OnUpdate")(f, 0.01) end
		ns.Refresh()
		timers = {}
		local draws, was = 0, ns.DrawSell
		ns.DrawSell = function() draws = draws + 1 return was() end
		local asked = 0
		local state = ns.SellActionState
		ns.SellActionState = function(...) asked = asked + 1 return state(...) end
		ns.Refresh() ns.Refresh() ns.Refresh()
		assert.equal(0, draws)
		assert.equal(3, asked)
		for _, fn in ipairs(timers) do fn() end
		assert.equal(1, draws)
		-- gone to another side meanwhile: nothing is drawn
		timers = {}
		ns.Refresh()
		ns.db.tab = "vendor"
		ns.Refresh()
		for _, fn in ipairs(timers) do fn() end
		assert.equal(1, draws)
	end)

	it("waits with the first Sell list until the similar items are read", function()
		ns.db.tab = "vendor"
		ns.frameCounter:GetScript("OnUpdate")(ns.frameCounter, 0.01)
		ns.Refresh()
		timers = {}
		local draws, ready = 0, false
		ns.DrawSell = function() draws = draws + 1 end
		ns.Groups.stale.Ready = function() return ready end
		ns.db.tab = "sell"
		ns.Refresh() ns.Refresh()
		assert.equal(0, draws)
		assert.equal(1, #timers)
		ready = true
		timers[1]()
		assert.equal(1, draws)
		assert.is_nil(ns.Groups.stale.rush)
	end)

	it("the day bar rests while a round runs, not without one", function()
		ns.db.tab, ns.db.loop = "vendor", true
		local B, n = ns.DayBar, 0
		if not B.bar then B.bar, B.window = ns.ui.status, ns.ui end
		B.State = function() n = n + 1 return { finds = ns.SnipeCount() } end
		env.now = 100
		B.Update()
		ns.scan.active = true
		env.now = 105
		B.Update()
		assert.equal(1, n)
		env.now = 111
		B.Update()
		assert.equal(2, n)
		ns.scan.active = false
		env.now = 112
		B.Update()
		assert.equal(3, n)
	end)

	it("the inbox is read before a take when its reading still waits for the next frame", function()
		local read = 0
		table.insert(ns.inboxReaders, function() read = read + 1 end)
		ns.InboxNow()
		assert.equal(0, read)
		ns.InboxSoon()
		ns.InboxSoon()
		assert.equal(0, read)
		ns.InboxNow()
		assert.equal(1, read)
		for _, fn in ipairs(timers) do fn() end
		assert.equal(1, read)
	end)
end)
