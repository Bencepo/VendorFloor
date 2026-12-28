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

	for _, style in ipairs({ "logo", "slate" }) do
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
			assert.is_true(seen > 10)
		end)
	end

	-- Ben, Dec 28: the watchlist is the first category of Buy > Groups
	it("menu and right-click open the watchlist in Groups, item and limit filled in", function()
		Load("logo")
		env.items[803] = { name = "Heart of Fire", sell = 5, classID = 7, subclassID = 10, equipLoc = "", quality = 1 }
		ns.db.wishlist = { [803] = { max = 65, name = "Heart of Fire" } }
		ns.ToggleWishlist()
		assert.equal("shop", ns.Side())
		assert.equal("Groups", ns.shop.tab)
		local list = ns.Groups.page.list
		assert.equal("watch", list.data[1].cat)
		assert.is_true(list.widget:IsShown())
		local shown
		for _, r in ipairs(list.lines) do if r.row and r.row.del and r.row.item then shown = r end end
		assert.equal("Heart of Fire", shown.name.text)
		assert.truthy(shown.limit.text:find("65"))
		ns.WishPrefill(803, 65)
		assert.truthy(list.widget.item.text:find("803") or list.widget.item.text:find("Heart"))
		assert.equal("65c", list.widget.price.text)
		-- closed again: the line to add one goes with it
		ns.Groups.ToggleCat("watch")
		ns.RefreshWindow()
		assert.is_false(list.widget:IsShown())
	end)

	-- Ben, Dec 28: "I cannot type anything into the amount field"
	it("Buy: the amount counts while typing, only digits, an empty field keeps the old amount", function()
		Load("logo")
		local S = ns.shop
		ns.SetSide("shop")
		S.sel = { id = 1, name = "Lesser Moonstone", commodity = true, quality = 1 }
		S.listings, S.loading, S.qty = { { unit = 10, qty = 40, own = 0 } }, false, 5
		ns.RefreshWindow()
		local box = S.qtyBox
		local on = true
		box.HasFocus = function() return on end
		local function Type(text) box.text = text box.scripts.OnTextChanged(box) end
		Type("1")
		Type("12")
		assert.equal(12, S.qty)
		assert.equal("12", box.text)
		box.SetText = function(self, text) self.text = text if on then self.scripts.OnTextChanged(self) end end
		Type("3x")
		assert.equal("3", box.text)
		assert.equal(3, S.qty)
		Type("")
		assert.equal(3, S.qty)
		on = false
		box.scripts.OnEditFocusLost(box)
		assert.equal("3", box.text)
	end)

	it("stays on top when the window gets another level (in the auction house)", function()
		local f = Load("logo")
		f:Hide()
		f.level = 300
		f:Show()
		assert.equal(500, f.grip:GetFrameLevel())
	end)

	-- Ben, Dec 26: the Sell button's text centred; the skip tooltip says why nothing is offered to
	-- buy; shift-click on a Sell row searches it on the Buy side.
	it("Sell: centred button, the reason in the skip tooltip, shift-click searches the item", function()
		local f = Load("logo")
		env.items[7000] = { name = "Silk Cloth", quality = 1, sell = 10000, stack = 200 }
		ns.ahOpen = true
		env.IsShiftKeyDown = function() return true end
		env.GetCurrentKeyBoardFocus, env.ChatEdit_GetActiveWindow, env.ChatFrameUtil = false, false, false
		env.GetMouseButtonClicked = false
		ns.SetSide("sell")
		f.action:SetText("Click an item")
		assert.equal(f.action:GetWidth() - 16, f.action:GetFontString().w)
		local opened
		ns.BuyOpenNamed = function(id) opened = id; ns.SetSide("shop") end
		local row = f.rows[1]
		row.sell = { id = 7000, link = "item:7000", key = "x", count = 1, commodity = true }
		row.scripts.OnClick(row, "LeftButton")
		assert.equal(7000, opened)
		-- the tooltip of "Skip · vendor it"
		ns.SetSide("sell")
		local lines = {}
		env.GameTooltip = setmetatable({ AddLine = function(_, t) lines[#lines + 1] = t end,
			SetOwner = function(self, o) self.owner = o end, GetOwner = function(self) return self.owner end },
			{ __index = function() return function() end end })
		ns.sell.sel = { id = 7000, key = "x", count = 1, commodity = true, name = "Silk Cloth" }
		ns.sell.sel.plan = { vendor = "market", hold = true, vendorPrice = 10000, price = 10000, rule = "vendor" }
		ns.SellActionState = function() return "Skip · vendor it", true end
		ns.UpdateRestock(true)
		f.action.scripts.OnEnter(f.action)
		assert.same({ "Skip · vendor it", "No buy offer yet: click the item to search its current low.",
			"Shift-click the item to search it in Buy yourself." }, lines)
	end)
end)

