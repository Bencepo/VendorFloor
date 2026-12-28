local wow = require("tests.helpers.wow")
local FrameMock = require("tests.helpers.frames").FrameMock

-- 2.1 (Ben, Dec 28, sketch VF-Snipe-Skizze): the Snipe page and Crafting as a tab of Buy.
describe("the Snipe page", function()
	local ns, env, P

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
			e.GetBindingKey = function() return nil end
			e.GetMoney = function() return 0 end
			e.C_Container = { GetContainerNumSlots = function() return 0 end }
		end)
		ns.test.Init()
		ns.BuildUI()
		ns.ui:Show()
		P = ns.Snipe
		ns.ahOpen = true
	end)

	local function Find(k, mode, price, worth)
		local d = { k = k, id = #ns.order + 1, name = k, mode = mode, price = price, vendor = worth, profit = worth - price, count = 1 }
		ns.deals[k], ns.order[#ns.order + 1] = d, d
		return d
	end

	it("shows the best find large and the next ones below, vendor and disenchant in one list", function()
		ns.CanDisenchant = function() return true end
		local a, b, c = Find("Gauntlet", "vendor", 950, 2140), Find("Boots", "de", 1400, 2060), Find("Hide", "vendor", 400, 625)
		ns.db.sort = { key = "profit", desc = true }
		ns.Refresh()
		assert.is_true(P.panel:IsShown())
		assert.equal(a, P.shown)
		assert.equal("Certain profit", P.best.what.text)
		assert.equal(2, #P.list.data)
		assert.truthy(P.list.data[1].cells[1]:find("Boots", 1, true))
		-- a click on another one makes it the large one, an estimate says so
		ns.selected = b
		ns.Refresh()
		assert.equal(b, P.shown)
		assert.equal("Estimated profit", P.best.what.text)
		-- a kind switched off goes from the list; the last one cannot be switched off alone
		P.Toggle("de")
		assert.equal(a, P.shown)
		assert.equal(1, #P.list.data)
		P.Toggle("vendor")
		assert.is_true(ns.KindOn("de"))
		assert.is_false(ns.KindOn("vendor"))
		assert.is_not_nil(c)
	end)

	it("one button starts and stops it", function()
		env.now = 100
		assert.is_false(P.Running())
		P.go.scripts.OnClick(P.go)
		assert.is_true(ns.db.loop)
		assert.equal(100, ns.scan.nextAt)
		assert.is_true(P.Running())
		P.PaintBand()
		assert.equal("Sniping", P.head.text)
		P.go.scripts.OnClick(P.go)
		assert.is_false(ns.db.loop)
		assert.is_false(P.Running())
	end)

	it("every third round reads gear to disenchant, one kind alone every round", function()
		local kinds = {}
		ns.StartScan = function() kinds[#kinds + 1] = ns.ScanKind() end
		for _ = 1, 6 do ns.NextRound() end
		assert.same({ "vendor", "vendor", "de", "vendor", "vendor", "de" }, kinds)
		kinds = {}
		P.Toggle("vendor")
		ns.NextRound()
		assert.same({ "de" }, kinds)
	end)

	it("Crafting is a tab of Buy: the switch lights Buy, sniping rests meanwhile", function()
		ns.db.loop, env.now = true, 100
		ns.scan.active = true
		ns.shop.GoTab("Crafting")
		assert.equal("craft", ns.db.tab)
		assert.equal("shop", ns.ShownSide())
		assert.is_false(P.panel:IsShown())
		assert.is_false(ns.shop.panel:IsShown())
		assert.is_true(ns.shop.craftBar:IsShown())
		ns.Tick()
		assert.is_false(ns.scan.active)
		assert.equal(100, ns.scan.nextAt)
		-- another tab of Buy, then back to Snipe: never on Crafting
		ns.shop.GoTab("Groups")
		assert.is_true(ns.shop.panel:IsShown())
		assert.is_false(ns.shop.craftBar:IsShown())
		ns.shop.GoTab("Crafting")
		ns.SetSide("buy")
		assert.equal("vendor", ns.db.tab)
		assert.is_true(P.panel:IsShown())
		ns.ToggleSide()
		assert.equal("shop", ns.Side())
	end)
end)
