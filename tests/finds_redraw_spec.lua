local wow = require("tests.helpers.wow")
local FrameMock = require("tests.helpers.frames").FrameMock

-- Ben, Dec 29: "every find drops the frame rate": on the Sell side each one worked out every price anew.
describe("redraws while sniping", function()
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
			e.GetBindingKey = function() return nil end
			e.GetMoney = function() return 0 end
			e.C_Container = { GetContainerNumSlots = function() return 0 end }
		end)
		ns.test.Init()
		ns.BuildUI()
		ns.ui:Show()
		ns.ahOpen = true
	end)

	local function Find(k)
		ns.test.AddDeal({ k = k, id = 1, name = k, vendor = 100, price = 50, count = 2, profit = 100, listed = 2,
			mode = "vendor", commodity = true, key = { itemID = 1, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } })
	end

	local function Count(name)
		local n, was = 0, ns[name]
		ns[name] = function(...) n = n + 1 return was(...) end
		return function() return n end
	end

	it("leaves the Sell list alone and still counts the find", function()
		ns.db.tab = "sell"
		ns.Refresh()
		local reads = Count("SellRefresh")
		Find("a")
		ns.FindsChanged()
		assert.equal(0, reads())
		assert.equal(1, ns.SnipeCount())
	end)

	it("a round that stops or a purchase that ends does not draw the Sell list", function()
		ns.db.tab = "sell"
		local reads = Count("SellRefresh")
		ns.StopScan()
		ns.ResetBuy()
		assert.equal(0, reads())
	end)

	it("draws the window on the Snipe page", function()
		ns.db.tab = "vendor"
		local drawn = Count("Refresh")
		ns.FindsChanged()
		assert.equal(1, drawn())
	end)

	it("reads the bags for the day bar only once the similar items are there", function()
		ns.db.tab = "vendor"
		local reads = Count("SellScan")
		ns.Groups.stale.Ready = function() return false end
		env.now = 100
		ns.SellTodo()
		assert.equal(0, reads())
		ns.Groups.stale.Ready = function() return true end
		ns.SellTodo()
		assert.equal(1, reads())
	end)
end)
