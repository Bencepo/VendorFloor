local wow = require("tests.helpers.wow")
local FrameMock = require("tests.helpers.frames").FrameMock

-- Ben, Dec 29: a Snipe purchase that brings more disenchanted or in the auction house is not sold to a merchant.
describe("worth more than the merchant pays", function()
	local ns, env, bags, B, used

	local function Link(id, name) return "|cff1eff00|Hitem:" .. id .. "::::|h[" .. name .. "]|h|r" end
	local function Put(slot, id, name) bags[slot] = { itemID = id, stackCount = 1, hyperlink = Link(id, name) } end

	before_each(function()
		bags, used = {}, {}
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
			function m.SetWidth(f, w) f.w = w end
			function m.SetHeight(f, h) f.h = h end
			function m.SetSize(f, w, h) f.w, f.h = w, h end
			function m.GetWidth(f) return f.w or 400 end
			function m.GetHeight(f) return f.h or 300 end
			function m.GetStringWidth(f) return #tostring(f.text or "") * 6 end
			function m.GetFontString(f) f.fs = f.fs or m.CreateFontString(f) return f.fs end
			local create = e.CreateFrame
			e.CreateFrame = function(...)
				local f = create(...)
				f.Left, f.Middle, f.Right, f.ScrollUpButton, f.ScrollDownButton = false, false, false, false, false
				f.TitleText = false
				return f
			end
			e.AuctionHouseFrame, e.AuctionHouseFrameCloseButton = false, false
			e.VendorFloorDB = { tab = "vendor", minProfit = 0 }
			e.Enum = { BagIndex = { ReagentBag = 5 } }
			e.HasNewMail = function() return false end
			e.ItemLocation = false
			e.C_Container = {
				GetContainerNumSlots = function(bag) return bag == 0 and 6 or 0 end,
				GetContainerItemInfo = function(bag, slot) return bag == 0 and bags[slot] or nil end,
				UseContainerItem = function(_, slot) used[#used + 1] = slot end,
				PickupContainerItem = function() end,
			}
		end)
		ns.test.Init()
		B = ns.Better
		env.items[900] = { name = "Silk Vest", sell = 2000, classID = 4, subclassID = 1, quality = 2, equipLoc = "INVTYPE_CHEST" }
		env.items[901] = { name = "Rune Sword", sell = 10000, classID = 2, subclassID = 7, quality = 2, equipLoc = "INVTYPE_WEAPON" }
		ns.KnowsDisenchant = function() return true end
		ns.CanDisenchant = function() return true end
		ns.DisenchantValue = function() return 0 end
		ns.Groups.stale.Ready = function() return true end
		ns.Card.Data = function(o) return { plan = {}, sold = 0, ways = {}, id = o.id } end
	end)

	local function Market(price, o)
		o = o or {}
		ns.Card.Data = function()
			return { sold = o.sold or 0, ways = { { kind = "ah", net = price, price = price, hours = o.hours or 9, lost = o.lost } },
				plan = { price = price, robust = o.robust or price, robustDays = o.days or 5, robustFrom = "lows", vendor = o.vendor, waits = o.waits,
					history = o.history } }
		end
		B.Forget()
	end

	it("disenchanting: from 10 % and 5 silver over the merchant on, only with Enchanting", function()
		local function Way() B.Forget() return B.Of({ id = 900, link = Link(900, "Silk Vest") }) end
		ns.DisenchantValue = function() return 2499 end
		assert.is_nil(Way())
		ns.DisenchantValue = function() return 2500 end
		assert.same({ kind = "de", net = 2500, more = 500 }, Way())
		ns.KnowsDisenchant = function() return false end
		assert.is_nil(Way())
	end)

	it("the auction house: clearly more, with evidence, soon, and not what the Sell side gives up", function()
		local function Way() return B.Of({ id = 901, link = Link(901, "Rune Sword") }) end
		Market(20000)
		assert.same({ kind = "ah", net = 19000, more = 9000, hours = 9 }, Way())
		Market(12800) -- 21.6 % over
		assert.is_nil(Way())
		Market(20000, { days = 2 })
		assert.is_nil(Way())
		Market(20000, { days = 2, sold = 1, history = { price = 15000 } }) -- never more than yours brought
		assert.equal(14250, Way().net)
		Market(60000, { robust = 20000 }) -- an asked price is no evidence
		assert.equal(19000, Way().net)
		Market(20000, { hours = 30 })
		assert.is_nil(Way())
		Market(20000, { vendor = "market" })
		assert.is_nil(Way())
		Market(20000, { waits = true })
		assert.is_nil(Way())
		Market(20000, { history = { fails = 2 } })
		assert.is_nil(Way())
		Market(20000)
		ns.db.featureSell = false
		assert.is_nil(Way())
	end)

	it("takes the way that brings more, and leaves the find's own price out", function()
		ns.DisenchantValue = function() return 20000 end
		Market(20000)
		assert.equal("de", B.Of({ id = 901 }).kind)
		ns.db.lows = { pk = { 9000, 1 } }
		local seen = "?"
		local data = ns.Card.Data
		ns.Card.Data = function(o) seen = ns.db.lows.pk return data(o) end
		B.Forget()
		B.Of({ id = 901, pk = "pk" })
		assert.is_nil(seen)
		assert.same({ 9000, 1 }, ns.db.lows.pk)
	end)

	it("the merchant's button leaves it and names it; the x sells it after all", function()
		ns.DisenchantValue = function(link) return tostring(link):find("Silk") and 3500 or 0 end
		ns.RecordBuy(900, 1, 1800, 2000, "vendor", Link(900, "Silk Vest"))
		ns.RecordBuy(901, 1, 9000, 10000, "vendor", Link(901, "Rune Sword"))
		Put(1, 900, "Silk Vest")
		Put(2, 901, "Rune Sword")
		local kept = {}
		assert.equal(1, ns.SellableUnits(kept))
		assert.equal(1, #kept)
		assert.same({ 900, 1, "de" }, { kept[1].id, kept[1].n, kept[1].way.kind })
		ns.SellTodo = function() return 0 end
		local p = ns.DayBar.Merchant(env.CreateFrame("Frame"), function() end)
		p.on = true
		p:Update(1, 0, kept)
		assert.equal("1 kept: worth more elsewhere", p.keptTitle.text)
		assert.equal("Disenchant", p.kept[1].way.text)
		assert.is_true(p.kept[1]:IsShown())
		assert.is_false(p.kept[2]:IsShown())
		local tall = p.h
		p:Update(0, 0, kept) -- only kept ones: still shown
		assert.is_true(p:IsShown())
		p:Update(1, 0, {})
		assert.is_true(p.h < tall)
		assert.equal(1, #ns.BasketContents()) -- the disenchant button takes it
		B.Give(900, Link(900, "Silk Vest"))
		assert.equal(2, ns.SellableUnits())
		assert.equal(0, #ns.BasketContents())
		ns.db.bought[900] = nil
		B.Prune()
		assert.is_nil(next(ns.db.snipeGive))
	end)

	it("disenchanted: moves to the books of disenchanting, once", function()
		ns.RecordBuy(900, 1, 1800, 2000, "vendor", Link(900, "Silk Vest"))
		assert.is_true(ns.SnipeToDe(900, 3500))
		assert.is_nil(ns.db.bought[900])
		local rows = ns.Stats.Data("today").rows
		assert.same({ 1800, 3500 }, { rows.de.spent, rows.de.value })
		assert.is_nil(rows.snipe.spent)
		assert.is_nil(rows.snipe.profit)
		assert.is_false(ns.SnipeToDe(900, 3500))
	end)

	it("posted: only as many as Snipe bought and are not up yet", function()
		ns.RecordBuy(901, 2, 18000, 20000, "vendor", Link(901, "Rune Sword"))
		assert.equal(2, ns.SnipeToPost(901))
		ns.db.open = { { id = 901, snipe = 1 }, { id = 901 } }
		assert.equal(1, ns.SnipeToPost(901))
	end)

	it("sold in the auction house: one sale of Snipe after the cut", function()
		ns.RecordBuy(901, 1, 9000, 10000, "vendor", Link(901, "Rune Sword"))
		local o = { id = 901, name = "Rune Sword", snipe = 1 }
		assert.same({ 1, 9000 }, { ns.SnipeSold(o, 1, 20000) })
		assert.same({ 0, 0 }, { ns.SnipeSold(o, 1, 20000) }) -- once
		assert.same({ 0, 0 }, { ns.SnipeSold({ id = 901 }, 1, 20000) }) -- one of your own
		local row = ns.Stats.Data("today").rows.snipe
		assert.same({ 19000, 10000 }, { row.sold, row.profit })
		assert.is_nil(ns.db.bought[901])
	end)
end)
