local wow = require("tests.helpers.wow")
-- Auctions no mail ever came for (Ben, Jan 2; the realm was down on Dec 31): Sales.lua ns.Lost
describe("auctions without a mail", function()
	local ID, NAME, KEY = 14972, "Glorious Sabatons of the Defender", "14972:Glorious Sabatons of the Defender"
	local ns, env, now, bags, bank, said
	before_each(function()
		now, bags, bank, said = 1798722000, {}, 0, {}
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Basket.lua", "Sales.lua", "Auctions.lua",
			"AuctionsSum.lua", "Sell.lua", "SellRows.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			e.AUCTION_SOLD_MAIL_SUBJECT, e.AUCTION_EXPIRED_MAIL_SUBJECT = "Auction successful: %s", "Auction expired: %s"
			e.time = function() return now end
			e.mails = {}
			e.GetInboxNumItems = function() return #e.mails, rawget(e, "mailTotal") or #e.mails end
			e.GetInboxHeaderInfo = function(i) local m = e.mails[i] return nil, nil, "x", m.subject, m.money or 0, 0, m.days end
			e.GetInboxInvoiceInfo = function(i) return (table.unpack or unpack)(e.mails[i].invoice or {}, 1, 11) end
			e.GetInboxItemLink = function(i, a) return a == 1 and e.mails[i].link or nil end
			e.C_Container = { GetContainerNumSlots = function(b) return b == 0 and #bags or 0 end,
				GetContainerItemInfo = function(_, s) return bags[s] and { hyperlink = "|Hitem:" .. ID .. "|h[" .. bags[s] .. "]|h", itemID = ID, stackCount = 1 } end }
		end)
		ns.test.Init()
		env.C_Item = env.C_Item or {}
		env.C_Item.GetItemCount = function(_, all) return all and bank or 0 end
		ns.IsGearInstant = function(id) return id == ID end
		ns.HistoryKey = function(id, name) return id .. ":" .. name end
		ns.CharKey = function() return "Me-" end
		ns.Print = function(text) said[#said + 1] = text end
		ns.Paid.Add(ID, NAME, 1, 16967, now - 3600, "67")
		local o = { id = ID, name = NAME, key = KEY, unit = 30624, at = now, dur = 1, deposit = 300 }
		ns.db.open = { o }
		ns.db.sellHist = { [KEY] = { id = ID, name = NAME, posted = 1, sold = 0, expired = 0, log = { { "posted", 30624, now, now } } } }
		ns.db.groupBook = { names = {}, last = 70, fees = true, log = {} }
		now = now + 30 * 3600
		ns.db.ownUp = { ["Me-"] = { at = now, rows = { [1] = { name = "Another", id = 5 } } } }
	end)
	local function Told() ns.db.ownSold = { [912519162] = { id = ID, name = NAME, qty = 1, amount = 30624, at = ns.db.open[1].at + 6600, char = "Me-" } } end
	local function SaleMail(at)
		env.mails = { { subject = "Auction successful: " .. NAME, money = 29092, days = 30 - (now - at) / 86400,
			invoice = { "seller", NAME, "x", 30624, 30624, 0, 0, 0, 0, 0, 1 } } }
		ns.salesTest.ScanMail()
	end

	it("one the game said was sold is booked once, and its late mail is not counted again", function()
		Told()
		local at = ns.db.open[1].at + 6600
		assert.same({ 1, 0 }, { ns.Lost.Check() })
		assert.is_nil(ns.db.paid[KEY])
		assert.equal(1, ns.db.sellHist[KEY].sold)
		assert.equal(1, #ns.db.groupBook.log)
		assert.matches("^sold;%d+;67;14972;1;16967;29093;", ns.db.groupBook.log[1])
		assert.matches(NAME, said[1])
		assert.same({ 0, 0 }, { ns.Lost.Check() })
		ns.Paid.Add(ID, NAME, 1, 15000, now, "67") -- the next one is not touched by it
		SaleMail(at)
		assert.equal(1, ns.db.sellHist[KEY].sold)
		assert.equal(1, #ns.db.groupBook.log)
		assert.is_truthy(ns.db.paid[KEY])
		assert.same({}, ns.db.soldAhead)
	end)

	it("without that notice it only leaves the books: no sale is made up", function()
		assert.same({ 0, 1 }, { ns.Lost.Check() })
		assert.is_nil(ns.db.paid[KEY])
		assert.equal(0, ns.db.sellHist[KEY].sold)
		assert.same({}, ns.db.groupBook.log)
		assert.equal(0, #ns.db.open)
	end)

	it("a later sale mail brings it back and books it as usual", function()
		local at = ns.db.open[1].at + 6000
		ns.Lost.Check()
		ns.db.open[1] = { id = 1, name = "x", at = now } -- the inbox is only read with something posted
		SaleMail(at)
		assert.equal(1, ns.db.sellHist[KEY].sold)
		assert.matches("^sold;%d+;67;14972;1;16967;29093;", ns.db.groupBook.log[1])
		assert.is_nil(ns.db.paid[KEY])
		assert.same({}, ns.db.vanished)
	end)

	it("turning up in the bags brings it back, with what it cost", function()
		ns.Lost.Check()
		bags = { NAME }
		ns.Lost.Check()
		assert.equal(16967, ns.db.paid[KEY][1][2])
		assert.equal("67", ns.db.paid[KEY][1][4])
	end)

	it("left alone: still around, too early, mails left, another character, a later result", function()
		local function Nothing() assert.same({ 0, 0 }, { ns.Lost.Check() }) end
		Told()
		bags = { NAME } Nothing() bags = {}
		bank = 1 Nothing() bank = 0
		env.mails = { { subject = "Auction expired: " .. NAME, days = 29, link = "|Hitem:1|h[" .. NAME .. "]|h" } } Nothing() env.mails = {}
		ns.db.ownUp["Other-"] = { at = now, rows = { [2] = { name = NAME, id = ID } } } Nothing() ns.db.ownUp["Other-"] = nil
		env.mailTotal = 120 assert.is_nil(ns.Lost.Check()) env.mailTotal = nil
		ns.db.ownUp["Me-"].at = ns.db.open[1].at + 60 Nothing() ns.db.ownUp["Me-"].at = now
		ns.db.open[1].char = "Other-" Nothing() ns.db.open[1].char = nil
		now = now - 6 * 3600 Nothing() now = now + 6 * 3600
		-- "sold" at 16:00, back unsold at 19:41 after the restart
		local log = ns.db.sellHist[KEY].log
		log[2] = { "expired", 30624, ns.db.open[1].at + 14000, ns.db.open[1].at } Nothing() log[2] = nil
		assert.same({ 1, 0 }, { ns.Lost.Check() })
	end)

	it("is not forgotten after three days while it waits", function()
		now = now + 4 * 86400
		ns.salesTest.Purge()
		assert.equal(1, #ns.db.open)
		ns.db.paid = {}
		ns.salesTest.Purge()
		assert.equal(0, #ns.db.open)
	end)
end)
