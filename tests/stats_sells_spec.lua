local wow = require("tests.helpers.wow")

-- Ben, Dec 28: which slots, suffixes and goods sell well or badly.
describe("what sells", function()
	local ns, env, Sells, mock

	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sales.lua", "Sell.lua",
			"SellRows.lua", "Search.lua", "BuyKit.lua", "GroupList.lua", "Groups.lua", "GroupsMat.lua", "Stats.lua" }, function(e)
			e.VendorFloorDB = {}
			e.LibStub = false
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			e.INVTYPE_HAND, e.INVTYPE_CHEST, e.INVTYPE_SHOULDER = "Hands", "Chest", "Shoulder"
			rawset(e.C_Item, "GetItemSubClassInfo", function(class, sub) return class == 7 and sub == 5 and "Cloth" or nil end)
			rawset(e.C_Item, "GetItemClassInfo", function(class) return "Class " .. class end)
			e.AUCTION_EXPIRED_MAIL_SUBJECT = "Auction expired: %s"
			e.AUCTION_SOLD_MAIL_SUBJECT = "Auction successful: %s"
			mock = require("tests.helpers.frames").FrameMock(e)
			mock.methods.SetWidth = function(f, w) f.w = w end
			mock.methods.GetFontString = function(f) f.fs = f.fs or f:CreateFontString() return f.fs end
			mock.methods.GetWidth = function(f) return f.w or 0 end
			mock.methods.GetHeight = function(f) return f.h or 0 end
		end)
		ns.test.Init()
		Sells = ns.Stats.Sells
		ns.db.itemFacts = { [1] = "4;2;INVTYPE_HAND;30;2;100;35;Wild Gloves", [2] = "4;1;INVTYPE_ROBE;30;2;100;35;Sage's Robe",
			[3] = "7;5;;0;1;10;30;Silk Cloth", [4] = "9;1;;0;1;10;30;Pattern: Cloak" }
	end)

	it("tells slot, suffix and goods from a name", function()
		local f = {}
		f["Wild Gloves"], f["Sage's Robe"], f["Silk Cloth"], f["Pattern: Cloak"] = { 4, 2, "INVTYPE_HAND" }, { 4, 1, "INVTYPE_ROBE" }, { 7, 5, "" }, { 9, 1, "" }
		assert.same({ "Hands", "Bear", nil, true }, { Sells.Kind("Wild Gloves of the Bear", f) })
		assert.same({ "Chest", "Strength", nil, true }, { Sells.Kind("Sage's Robe of Strength", f) })
		assert.equal("Cloth", (select(3, Sells.Kind("Silk Cloth", f))))
		assert.equal("Class 9", (select(3, Sells.Kind("Pattern: Cloak", f))))
		assert.same({ nil, "Owl", nil, true }, { Sells.Kind("Unknown Thing of the Owl", f) })
	end)

	it("counts the share sold of the period from the mail", function()
		local now = env.time()
		local function Mail(subject, money, agoDays, n)
			local bucket = math.floor((now - agoDays * 86400 + 30 * 86400 + 3600) / 600)
			ns.db.seenMail[subject .. "|" .. money .. "|" .. bucket] = { at = now, n = n or 1 }
		end
		ns.db.seenMail = {}
		Mail("Auction successful: Wild Gloves of the Bear", 900, 1)
		Mail("Auction expired: Wild Gloves of the Bear", 0, 2, 3)
		Mail("Auction successful: Silk Cloth (20)", 500, 1)
		Mail("Auction expired: Silk Cloth (20)", 0, 20)
		local d = Sells.Data("share", "week", now)
		assert.equal(1, #d.slot.list)
		assert.equal("Hands", d.slot.list[1].label)
		assert.equal(0.25, d.slot.list[1].p)
		assert.equal(0.25, d.suffix.average)
		assert.equal(1, d.goods.list[1].p)
		assert.equal(0.5, Sells.Data("share", "month", now).goods.list[1].p)
	end)

	it("judges by items: one item posted often is no proof", function()
		local one = Sells.Judge({ a = { 0, 40 } }, 0.3)
		assert.equal(0, one.mark)
		local many, mixed = {}, {}
		for i = 1, 10 do
			many[i] = { i % 5 == 0 and 1 or 0, 6 }
			mixed[i] = { i % 3, 6 }
		end
		assert.equal(-1, Sells.Judge(many, 0.3).mark)
		assert.equal(0, Sells.Judge(mixed, 0.17).mark)
		assert.equal(1, Sells.Judge(mixed, 0.05).mark)
	end)

	it("hours per sale from the history; the groups with the most behind them, best first", function()
		ns.db.sellHist = { a = { name = "Wild Gloves of the Bear", air = 7200, airSold = 2 }, b = { name = "Sage's Robe of the Bear", air = 36000, airSold = 1 } }
		local d = Sells.Data("hours")
		local top = Sells.Top(d.slot.list, 10)
		assert.equal("Hands", top[1].label)
		assert.equal(1, top[1].p)
		assert.equal(0.1, top[2].p)
		assert.same({ "Chest" }, { Sells.Top(d.slot.list, 1)[1].label })
		assert.equal(0.25, d.suffix.average)
	end)

	it("draws both views; the period counts for the share only", function()
		local f = { body = env.CreateFrame("Frame"), modern = true, summary = env.CreateFrame("Frame") }
		ns.ui = f
		ns.BuildStats(f)
		local page = f.stats
		page.w, page.h = 768, 430
		page:Show()
		ns.db.sellHist = {}
		for i = 1, 14 do
			rawset(env, "INVTYPE_" .. i, "Slot " .. i)
			ns.db.itemFacts[100 + i] = ("4;1;INVTYPE_%s;30;2;100;35;Thing %d"):format(i, i)
			ns.db.sellHist[i] = { name = "Thing " .. i .. " of the Bear", air = 36000, airSold = i }
		end
		ns.RefreshStats(true)
		assert.is_true(page.chart:IsShown())
		assert.is_false(page.cards[1]:IsShown())
		ns.db.statsView, ns.db.sellsMode = "sells", "hours"
		ns.RefreshStats(true)
		assert.is_false(page.chart:IsShown())
		assert.is_false(page.pill:IsShown())
		assert.is_true(page.cards[1]:IsShown())
		local rows = page.cards[1].rows
		assert.equal(12, #rows) -- as many as fit, the best first
		assert.is_true(rows[1].fill.w > rows[12].fill.w)
		assert.is_true(page.cards[3].empty:IsShown())
		rows[1].scripts.OnEnter(rows[1])
		ns.db.sellsMode = "share"
		ns.RefreshStats(true)
		assert.is_true(page.pill:IsShown())
		assert.is_false(rows[1]:IsShown())
	end)
end)
