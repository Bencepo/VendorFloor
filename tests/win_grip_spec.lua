local wow = require("tests.helpers.wow")
local FrameMock = require("tests.helpers.frames").FrameMock

-- Ben, Dec 26: the resize grip at the bottom right has to be there on every tab.
describe("the resize grip on every tab", function()
	local ns, env, frames

	local function Load(style)
		local files = {}
		local inCore = false
		for line in io.lines("VendorFloor.toc") do
			line = line:gsub("%s+$", ""):gsub("\\", "/")
			if line == "Core.lua" then inCore = true end
			if line:match("%.lua$") and (not inCore or line == "VendorFloor.lua") then files[#files + 1] = line end
			if line == "VendorFloor.lua" then inCore = false end
		end
		ns, env = wow.Load("VendorFloor", files, function(e)
			e.LibStub, e.strmatch = false, string.match
			frames = FrameMock(e)
			local m = frames.methods
			function m.SetParent(f, p) f.parent = p end
			function m.SetWidth(f, w) f.w = w end
			function m.SetSize(f, w, h) f.w, f.h = w, h end
			function m.GetWidth(f) return f.w or 0 end
			function m.GetHeight(f) return f.h or 0 end
			function m.GetStringWidth(f) return #tostring(f.text or "") * 6 end
			-- a child lies one level above its parent, as in the game
			function m.GetFrameLevel(f) return f.level or (f.parent and m.GetFrameLevel(f.parent) + 1 or 1) end
			function m.GetFontString(f)
				f.fs = f.fs or m.CreateFontString(f)
				return f.fs
			end
			function m.GetNormalTexture(f) f.nt = f.nt or m.CreateTexture(f) return f.nt end
			function m.GetPushedTexture(f) f.pt = f.pt or m.CreateTexture(f) return f.pt end
			function m.GetHighlightTexture(f) f.ht = f.ht or m.CreateTexture(f) return f.ht end
			function m.IsVisible(f) return f.shown end
			local create = e.CreateFrame
			e.CreateFrame = function(...)
				local f = create(...)
				f.Left, f.Middle, f.Right = false, false, false
				f.ScrollUpButton, f.ScrollDownButton = false, false
				return f
			end
			e.UIParent.w, e.UIParent.h = 2000, 1100
			e.AuctionHouseFrame = { IsShown = function() return false end }
			e.AuctionHouseFrameCloseButton = false
			e.VendorFloorDB = { style = style }
			e.Enum = { BagIndex = { ReagentBag = 5 } }
			e.GetBindingKey = function() return nil end
			e.GetMoney = function() return 0 end
			e.C_Container = { GetContainerNumSlots = function() return 0 end }
		end)
		ns.test.Init()
		ns.BuildUI()
		ns.ui:Show()
		return ns.ui
	end

	-- the shown frames inside the window that would lie over the grip
	local function Above(f)
		local out = {}
		for _, o in ipairs(frames.all) do
			local p, shown = o, true
			while p and p ~= f do
				shown = shown and p.shown
				p = p.parent
			end
			if p == f and shown and o ~= f.grip and o:GetFrameLevel() >= f.grip:GetFrameLevel() then out[#out + 1] = o end
		end
		return out
	end

	for _, style in ipairs({ "logo", "blizzard" }) do
		it(style .. ": shown, on top and draggable on every side and tab", function()
			local f = Load(style)
			local seen = 0
			local function Check(where)
				seen = seen + 1
				assert.equal(f, f.grip.parent, where)
				assert.is_true(f.grip:IsShown(), where)
				assert.is_function(f.grip.scripts.OnMouseDown, where)
				assert.equal(0, #Above(f), where)
			end
			for _, tab in ipairs(ns.SIDE_TABS.buy) do
				ns.OpenTab(tab)
				Check(tab)
			end
			ns.SetSide("shop")
			Check("Search")
			assert.is_true(#ns.BuyTabOrder >= 4)
			for _, name in ipairs(ns.BuyTabOrder) do
				ns.ShowBuyTab(name)
				Check(name)
			end
			ns.SetSide("sell")
			for _, page in ipairs(ns.SIDE_TABS.sell) do
				ns.SetSellPage(page)
				ns.RefreshWindow()
				Check(page)
			end
			assert.is_true(seen > 12)
		end)
	end

	it("stays on top when the window gets another level (in the auction house)", function()
		local f = Load("logo")
		f:Hide()
		f.level = 300
		f:Show()
		assert.equal(500, f.grip:GetFrameLevel())
	end)
end)
