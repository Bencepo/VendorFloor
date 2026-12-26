local wow = require("tests.helpers.wow")
local FrameMock = require("tests.helpers.frames").FrameMock

-- Round 22 (Ben, Dec 25).
-- 1. The Sell tab's button no longer stops on a held row: where it said "Hold: below the floor" or
--    "Hold: below break-even" (greyed), it reads "Hold · next", and a click marks the row as handled
--    for the session and selects and searches the next item, as "Skip · vendor it" does. Nothing
--    is posted.
-- 2. The header: the "Scan running" mark (the gold dot next to the side switch) went, the Full scan
--    pill shows the progress; the sharing pill sits in its place right of the switch and always
--    fits; the footer's "Sharing prices: N players online" line went (it said the same).

describe("Round 22: Hold · next on the Sell tab", function()
	local ns, env, db, AH, bags, posts, S

	local function Bag(slot, id, count)
		bags[slot] = { itemID = id, stackCount = count, hyperlink = "item:" .. id, iconFileID = 1 }
	end

	before_each(function()
		bags, posts = {}, {}
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sales.lua", "Sell.lua" },
			function(e)
				e.VendorFloorDB = {}
				e.Enum = e.Enum or {}
				rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
				rawset(e.Enum, "ItemCommodityStatus", { Unknown = 0, Item = 1, Commodity = 2 })
				e.C_Container = {
					GetContainerNumSlots = function(bag) return bag == 0 and 8 or 0 end,
					GetContainerItemInfo = function(bag, slot) return bag == 0 and bags[slot] or nil end,
				}
				e.ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot, id = bags[slot] and bags[slot].itemID } end }
			end)
		ns.test.Init()
		db = ns.db
		S = ns.sell
		AH = env.C_AuctionHouse
		rawset(AH, "GetItemCommodityStatus", function() return 2 end)
		rawset(AH, "IsSellItemValid", function() return true end)
		rawset(AH, "SendSearchQuery", function() end)
		rawset(AH, "IsThrottledMessageSystemReady", function() return true end)
		rawset(AH, "CalculateCommodityDeposit", function() return 3 end)
		rawset(AH, "GetAvailablePostCount", function() return 999 end)
		rawset(AH, "PostCommodity", function(loc, dur, qty, unit) posts[#posts + 1] = { loc, dur, qty, unit } end)
		ns.ahOpen = true
		env.items[7000] = { name = "Silk Cloth", quality = 1, sell = 150, stack = 200 }
		env.items[7001] = { name = "Iron Ore", quality = 1, sell = 0, stack = 200 }
		env.items[7002] = { name = "Mithril Ore", quality = 1, sell = 0, stack = 200 }
	end)

	-- the rows in this order, held one first
	local function Order(...)
		local want, rows = { ... }, S.rows
		local by = {}
		for _, r in ipairs(ns.SellScan()) do by[r.id] = r end
		for i = #rows, 1, -1 do rows[i] = nil end
		for i, id in ipairs(want) do rows[i] = by[id] end
		return by
	end

	it("below the floor: the button is enabled, a click skips to the next item and posts nothing", function()
		Bag(1, 7001, 10)
		Bag(2, 7002, 10)
		local by = Order(7001, 7002)
		local ore, mith = by[7001], by[7002]
		-- floor 80 % of 5000 = 4000, the low 3000: held (the case of smart_post_spec)
		db.prices = { [ns.PlainKey(7001)] = { 5000, 5000, 5000 }, [ns.PlainKey(7002)] = { 800, 800, 800 } }
		-- a floor needs daily lows of 3 days
		db.lowDays = {}
		for pk, v in pairs(db.prices) do
			local day = math.floor(env.time() / 86400)
			db.lowDays[pk] = { [day] = v[1], [day - 1] = v[1], [day - 2] = v[1] }
		end
		S.lows[ore.key] = { low = 3000 }
		local p = ns.SellPlan(ore)
		assert.is_true(p.hold)
		assert.is_nil(p.vendor)
		assert.equal("market", p.floorBy)
		S.sel = ore
		local text, enabled = ns.SellActionState()
		assert.equal("Hold · next", text)
		assert.is_true(enabled)
		local sent, said = 0, {}
		rawset(AH, "SendSearchQuery", function() sent = sent + 1 end)
		local status = ns.SellStatus
		ns.SellStatus = function(msg) said[#said + 1] = msg status(msg) end
		ns.SellAction()
		ns.SellStatus = status
		assert.equal(0, #posts)
		assert.is_true(S.handled[ore.key])
		assert.equal(mith, S.sel)
		assert.equal(1, sent)
		assert.truthy(S.search)
		assert.truthy(table.concat(said, "\n"):find("held, not posted. Next:", 1, true), table.concat(said, "\n"))
	end)

	it("below the break-even: the same, and Post next passes the held row by later", function()
		Bag(1, 7000, 4)
		Bag(2, 7001, 10)
		ns.RecordBuy(7000, 4, 14000, 15200, "flips")
		db.targets = nil
		local by = Order(7000, 7001)
		local silk, ore = by[7000], by[7001]
		db.prices = db.prices or {}
		db.prices[ns.PlainKey(7001)] = { 900, 900, 900 }
		S.lows[silk.key] = { low = 3000 }
		local p = ns.SellPlan(silk)
		assert.is_true(p.hold)
		assert.equal("breakeven", p.floorBy)
		S.sel = silk
		assert.equal("Hold · next", (ns.SellActionState()))
		local nextRow = ns.SellSkip()
		assert.equal(ore, nextRow)
		assert.equal(0, #posts)
		assert.is_true(S.handled[silk.key])
		-- the held row is not chosen again by Post next this session
		S.search = nil
		S.lows[silk.key] = { low = 9000 } -- even with a market that came back
		Order(7001, 7000)
		assert.is_nil(ns.SellNext(ore))
	end)

	it("the last held item: the selection clears, nothing posts", function()
		Bag(1, 7001, 10)
		local by = Order(7001)
		db.prices = { [ns.PlainKey(7001)] = { 5000, 5000, 5000 } }
		S.lows[by[7001].key] = { low = 3000 }
		ns.SellPlan(by[7001])
		S.sel = by[7001]
		assert.is_nil(ns.SellSkip())
		assert.is_nil(S.sel)
		assert.equal(0, #posts)
	end)

	it("your own price still posts below the floor (the button is a post, not a hold)", function()
		Bag(1, 7001, 10)
		local by = Order(7001)
		db.prices = { [ns.PlainKey(7001)] = { 5000, 5000, 5000 } }
		db.sellPrices = { [7001] = 3000 }
		S.lows[by[7001].key] = { low = 3000 }
		ns.SellPlan(by[7001])
		S.sel = by[7001]
		local text, enabled = ns.SellActionState()
		assert.truthy(text:find("^Post"))
		assert.is_true(enabled)
	end)

	it("no state of the button is greyed for a held row any more", function()
		local src = io.open("Sell.lua"):read("*a")
		local body = src:match("function ns%.SellActionState%(%)(.-)\nend")
		assert.truthy(body)
		assert.is_nil(body:find("Hold: below", 1, true))
		-- greyed only while nothing is selected, a post or a search runs
		local greyed = 0
		for _ in body:gmatch(", false") do greyed = greyed + 1 end
		assert.equal(3, greyed)
	end)
end)

describe("Round 22: the header without the Scan running mark", function()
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
			-- frames that keep their points, width, parent and text width (6 px a letter)
			local m = frames.methods
			-- as in the game: a point set again replaces the old one
			function m.SetPoint(f, point, ...)
				f.points = f.points or {}
				for i = #f.points, 1, -1 do if f.points[i][1] == point then table.remove(f.points, i) end end
				f.points[#f.points + 1] = { point, ... }
			end
			function m.ClearAllPoints(f) f.points = {} end
			function m.SetWidth(f, w) f.w = w end
			function m.SetSize(f, w, h) f.w, f.h = w, h end
			function m.GetWidth(f) return f.w or 0 end
			function m.SetParent(f, p) f.parent = p end
			function m.GetStringWidth(f) return #tostring(f.text or "") * 6 end
			function m.GetFontString(f)
				f.fs = f.fs or m.CreateFontString(f)
				return f.fs
			end
			local create = e.CreateFrame
			e.CreateFrame = function(...)
				local f = create(...)
				f.Left, f.Middle, f.Right = false, false, false -- template parts the game has, not the mock
				return f
			end
			e.VendorFloorDB = { style = style }
			e.Enum = { BagIndex = { ReagentBag = 5 } }
			e.GetBindingKey = function() return nil end
			e.GetMoney = function() return 0 end
		end)
		ns.test.Init()
		ns.BuildUI()
		return ns.ui
	end

	local function Anchor(obj, point)
		for _, p in ipairs(obj.points or {}) do if p[1] == point then return p end end
	end

	it("menu look: the sharing pill sits right of the side switch and shows on the auction house's width", function()
		local f = Load("logo")
		assert.truthy(f.mhead, "menu look built")
		assert.is_nil(f.sideMark)
		assert.is_nil(f.peers)
		local pill = f.sharePill
		for _, w in ipairs({ 1000, 820, 760, 700 }) do
			f.mhead.w = w
			ns.LayoutHeader()
			local a = Anchor(pill, "LEFT")
			assert.truthy(a, "pill anchored at " .. w)
			assert.equal(f.side, a[2])
			assert.equal("RIGHT", a[3])
			assert.equal(f.side, pill.parent)
			assert.is_true(pill:IsShown(), "pill shown at " .. w)
			-- switch + pill end left of the Full scan pill (the room was kept for it)
			local sideLeft = Anchor(f.side, "LEFT")[4]
			local rightEnd = sideLeft + f.side.w + 10 + pill.w
			assert.is_true(rightEnd <= w - 12 - 28 - 8 - 28 - 8 - f.fullPill.w, "no overlap at " .. w)
		end
	end)

	it("menu look: the status line runs up to Share, no footer sharing line", function()
		local f = Load("logo")
		f.mhead.w = 800
		ns.LayoutHeader()
		local a = Anchor(f.status, "RIGHT")
		assert.equal(f.share, a[2])
		assert.is_nil(ns.UpdatePeers)
		assert.is_nil(ns.UpdateSideMark)
	end)

	it("Blizzard's look: no header, the sharing pill takes the footer's place left of Share", function()
		local f = Load("blizzard")
		assert.is_nil(f.mhead)
		assert.is_nil(f.peers)
		local pill = f.sharePill
		local a = Anchor(pill, "BOTTOMRIGHT")
		assert.equal(f.share, a[2])
		assert.equal(f.body, pill.parent)
		assert.is_true(pill:IsShown())
		assert.equal(pill, Anchor(f.status, "RIGHT")[2])
	end)

	it("no Scan running mark or footer sharing line is left in the code", function()
		for _, file in ipairs({ "Sides.lua", "Window.lua", "UI.lua", "WaylaidData.lua" }) do
			local src = io.open(file):read("*a")
			assert.is_nil(src:find("L%[\"Scan running\"%]"), file)
			assert.is_nil(src:find("UpdateSideMark", 1, true), file)
			assert.is_nil(src:find("Sharing prices: %d players online", 1, true), file)
		end
		-- ns.ScanActive stays (round 7's specs and what reads the auction house)
		assert.truthy(io.open("Sides.lua"):read("*a"):find("function ns.ScanActive()", 1, true))
	end)
end)
