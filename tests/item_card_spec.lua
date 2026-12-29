local wow = require("tests.helpers.wow")
local FrameMock = require("tests.helpers.frames").FrameMock

-- Ben, Dec 29: the item card, Today, the stock per recipe and the losses of what was given up.
describe("item card, Today and stock", function()
	local ns, env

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
			local m = FrameMock(e).methods
			function m.SetParent(f, p) f.parent = p end
			function m.SetWidth(f, w) f.w = w end
			function m.SetSize(f, w, h) f.w, f.h = w, h end
			function m.GetWidth(f) return f.w or 400 end
			function m.GetHeight(f) return f.h or 300 end
			function m.GetStringWidth(f) return #tostring(f.text or "") * 6 end
			function m.GetFontString(f) f.fs = f.fs or m.CreateFontString(f) return f.fs end
			function m.IsVisible(f) return f.shown end
			function m.CreateLine(f) return m.CreateTexture(f) end
			local create = e.CreateFrame
			e.CreateFrame = function(...)
				local f = create(...)
				f.Left, f.Middle, f.Right, f.ScrollUpButton, f.ScrollDownButton = false, false, false, false, false
				f.TitleText = false
				return f
			end
			e.UIParent.w, e.UIParent.h = 2000, 1100
			e.AuctionHouseFrame = { IsShown = function() return false end }
			e.AuctionHouseFrameCloseButton = false
			e.VendorFloorDB = { tab = "vendor", minProfit = 0 }
			e.Enum = { BagIndex = { ReagentBag = 5 } }
			e.GetBindingKey = function() return nil end
			e.HasNewMail = function() return false end
			e.GetMoney = function() return 0 end
			e.C_Container = { GetContainerNumSlots = function() return 0 end }
		end)
		ns.test.Init()
		ns.BuildUI()
		env.items[900] = { name = "Quiet Blade", sell = 2000 }
	end)

	it("lists the ways by what is left, with the gain over what you paid", function()
		ns.SellPlan = function(row) row.plan = { price = 20000, units = 1, deposit = 100, breakEven = 2100, robust = 21000 } return row.plan end
		ns.Groups.Learn.Of = function() return 6 end
		ns.DisenchantValue = function() return 30000 end
		ns.KnowsDisenchant = function() return false end
		ns.Paid.Add(900, "Quiet Blade", 1, 15000)
		local d = ns.Card.Data({ id = 900 })
		assert.equal(15000, d.paid)
		assert.equal("ah", d.best.kind)
		assert.equal(18800, d.best.net) -- 5 % cut, two tries of 2 h before the sale
		assert.equal(3800, d.best.gain)
		assert.equal("vendor", d.ways[2].kind)
		assert.equal("de", d.ways[3].kind) -- the most, but not for this character
		ns.KnowsDisenchant = function() return true end
		assert.equal("de", ns.Card.Data({ id = 900 }).best.kind)
	end)

	it("a verdict of the Sell side stands", function()
		ns.SellPlan = function(row) row.plan = { price = 2000, ahPrice = 9000, vendor = "slow", units = 1, deposit = 0 } return row.plan end
		assert.equal("vendor", ns.Card.Data({ id = 900 }).best.kind)
	end)

	it("opens as a window and draws itself, also for an item without any price", function()
		ns.ShowCard({ id = 900 })
		assert.is_true(ns.Card.win:IsShown())
		ns.ShowCard({ id = 901, name = "Unknown" })
		assert.equal(901, ns.Card.data.id)
	end)

	it("a stock: what is missing in whole crafts, first in Today", function()
		local c = { id = 5, out = 900, name = "Quiet Blade", qty = 2, profit = 500, cost = 100 }
		ns.CharKey = function() return "Me" end
		ns.CraftResults = function() return { c } end
		local P = ns.CraftPlan
		assert.is_nil(P.Short(c))
		assert.equal("", P.StockText(c))
		P.SetKeep(c, 10)
		P.Have = function() return 3 end
		assert.same({ 4, 3, 10 }, { P.Short(c) })
		assert.equal(4, (P.Suggest(c)))
		ns.Groups.Learn.Of = function() return 48 end
		local list, sum = ns.Today.Data()
		assert.equal("craft", list[1].key)
		assert.equal(1000, list[1].gold) -- 4 crafts x 5s, half of it within a day
		assert.equal(1000, sum)
		ns.ToggleToday()
		assert.is_true(ns.Today.win:IsShown())
		P.SetKeep(c, 0)
		assert.is_nil(ns.db.craftKeep.Me)
		list = ns.Today.Data()
		assert.same({ 1, "scan" }, { #list, list[1].key }) -- no search and no scan this session: it says so
	end)

	it("Today counts all finds of the list, whichever group is clicked", function()
		local G = ns.Groups
		local a, b, held = { id = 1, name = "A", unit = 1 }, { id = 2, name = "B", unit = 1 }, { id = 3, name = "C", unit = 1 }
		G.Counts = function(c) return c ~= held end
		G.Profit = function() return 700 end
		G.Learn.Of = function() return 1 end
		G.Scan.Here = function() return nil end
		local before = ns.Today.Data()
		assert.same({ 1, "scan", 0 }, { #before, before[1].key, before[1].n }) -- no search yet
		assert.is_nil(before[1].gold)
		ns.ToggleToday()
		assert.matches("no finds", before[1].say)
		ns.ToggleToday()
		ns.full.active = true -- the scan runs: nothing to tell
		assert.equal(0, #ns.Today.Data())
		ns.full.active = false
		G.result = { groups = {}, list = { a, b, held }, at = 100 }
		G.sel = { name = "not in the search" }
		local list, sum = ns.Today.Data()
		assert.same({ "groups", 2, 1400, 1400 }, { list[1].key, list[1].n, list[1].gold, sum })
		-- a newer full scan the groups were not evaluated for: the way there, never the old number
		G.Scan.Here = function() return { time = 200 } end
		list, sum = ns.Today.Data()
		assert.same({ "groups", 0, 0 }, { list[1].key, list[1].n, sum })
		assert.is_nil(list[1].gold)
		ns.ToggleToday()
		-- evaluated
		G.result.scan = 200
		assert.equal(2, ns.Today.Data()[1].n)
	end)

	it("what was given up counts with its loss in the statistics", function()
		local group = { name = "Swords" }
		ns.GroupBook.Of({ group = group })
		ns.Paid.Add(900, "Quiet Blade", 2, 20000, nil, group.uid)
		local gone = ns.Paid.Out(900, 2)
		ns.Paid.Back(900, gone, 1) -- one bought back
		ns.Paid.Book("900", gone, 2000)
		local row = ns.Stats.Data("today").rows.groups
		assert.same({ 2000, -8000, 1, 8000 }, { row.sold, row.profit, row.out, row.lost })
	end)
end)
