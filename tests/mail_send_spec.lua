local wow = require("tests.helpers.wow")
local FrameMock = require("tests.helpers.frames").FrameMock

-- 2.2 (Ben, Dec 30): the Send page and the letters of the mailbox window. The server here answers LAG seconds after a
-- command and refuses a second one meanwhile.
describe("sending mail", function()
	local ns, env, M, inbox, pending, refused, closed, free, LAG
	local FRAME = 1 / 60
	local S, O, bags, slots, cursor, sent, reply, gold, showing, deleted, returned

	local function Sale(name, money, more)
		local m = { subject = "Auction successful: " .. name, money = money, items = {}, invoice = { "seller", name, "Bob", money, money, 0, 0 } }
		for k, v in pairs(more or {}) do m[k] = v end
		return m
	end
	local function Item(subject, id, count, more)
		local m = { subject = subject, money = 0, items = { { "Item " .. id, id, 1, count or 1 } } }
		for k, v in pairs(more or {}) do m[k] = v end
		return m
	end
	local function Won(id, count) return Item("Auction won: Item " .. id, id, count, { invoice = { "buyer", "Item " .. id, "Bob", 100, 100, 0, 0 } }) end

	before_each(function()
		inbox, pending, refused, closed, free, LAG = {}, nil, 0, 0, 20, 0.1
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
			function m.GetWidth(f) return f.w or 400 end
			function m.GetHeight(f) return f.h or 300 end
			function m.GetStringWidth(f) return #tostring(f.text or "") * 6 end
			function m.GetFontString(f) f.fs = f.fs or m.CreateFontString(f) return f.fs end
			function m.SetAlpha(f, a) f.alpha = a end
			local create = e.CreateFrame
			e.CreateFrame = function(...)
				local f = create(...)
				f.Left, f.Middle, f.Right, f.TitleText, f.ScrollUpButton, f.ScrollDownButton = false, false, false, false, false, false
				return f
			end
			e.UIParent.w, e.UIParent.h = 2000, 1100
			e.UISpecialFrames, e.tinsert = {}, table.insert
			e.MailFrame = e.CreateFrame("Frame", "MailFrame")
			e.AuctionHouseFrame = { IsShown = function() return false end }
			e.AuctionHouseFrameCloseButton = false
			e.Enum = { BagIndex = { ReagentBag = 5 } }
			e.VendorFloorDB = {}
			e.AUCTION_EXPIRED_MAIL_SUBJECT, e.AUCTION_REMOVED_MAIL_SUBJECT = "Auction expired: %s", "Auction cancelled: %s"
			e.AUCTION_OUTBID_MAIL_SUBJECT, e.ERR_INV_FULL = "Outbid on %s", "Inventory is full."
			e.C_Timer = { After = function(_, fn) fn() end }
			bags, slots, cursor, sent, reply, gold, showing, deleted, returned = {}, {}, nil, {}, "ok", 1000000, false, {}, {}
			local function Link(x) return "|cffffffff|Hitem:" .. x.id .. "::::|h[" .. x.name .. "]|h|r" end
			e.UnitNameUnmodified = function() return "Bencepo", "Balachnie" end
			e.UnitClass, e.UnitLevel, e.UnitFactionGroup = function() return "Druid", "DRUID" end, function() return 46 end, function() return "Horde" end
			e.GetMoney = function() return gold end
			e.GetSendMailPrice = function() local n = 0 for _ in pairs(slots) do n = n + 1 end return 30 * math.max(n, 1) end
			e.GetSendMailItem = function(i) local x = slots[i] if x then return x.name, x.id, 1, x.count end end
			e.GetSendMailItemLink = function(i) return slots[i] and Link(slots[i]) or nil end
			e.CursorHasItem = function() return cursor ~= nil end
			e.ClearCursor = function() if cursor then cursor.locked = nil cursor = nil end end
			e.ClickSendMailItemButton = function(i, clear)
				if clear then if slots[i] then slots[i].locked, slots[i] = nil, nil end return end
				if cursor and not slots[i] then slots[i], cursor = cursor, nil end
			end
			e.SetSendMailShowing = function(on) showing = on end
			e.SetSendMailMoney = function(v) e.sendMoney = v end
			e.SetSendMailCOD = function(v) e.sendCod = v end
			e.SendMail = function(to, subject, body)
				local x = { to = to, subject = subject, body = body, money = e.sendMoney, cod = e.sendCod, items = {} }
				for i = 1, 12 do if slots[i] then x.items[#x.items + 1] = slots[i].id end end
				sent[#sent + 1] = x
			end
			e.GetInboxText = function(i) return inbox[i].text end
			e.DeleteInboxItem = function(i) deleted[#deleted + 1] = table.remove(inbox, i).subject end
			e.ReturnInboxItem = function(i) returned[#returned + 1] = table.remove(inbox, i).subject end
			e.C_Container = { GetContainerNumSlots = function(bag) return bag == 0 and #bags or 0 end,
				PickupContainerItem = function(_, i) if bags[i] and not bags[i].locked then cursor = bags[i] cursor.locked = true end end,
				GetContainerNumFreeSlots = function(bag) return bag == 0 and free or 0, 0 end, 
				GetContainerItemInfo = function(_, i)
					local x = bags[i]
					if x and x.id then return { itemID = x.id, hyperlink = Link(x), stackCount = x.count, isLocked = x.locked } end
				end }
			e.GetInboxNumItems = function() return #inbox, #inbox end
			e.GetInboxHeaderInfo = function(i)
				local x = inbox[i]
				return "", "", x.sender or "Auction House", x.subject, x.money, x.cod or 0, x.days or 29, x.items[1] and #x.items or nil, false, false, false, x.reply or false
			end
			e.GetInboxInvoiceInfo = function(i) if inbox[i].invoice then return table.unpack(inbox[i].invoice) end end
			e.GetInboxItem = function(i, a) local x = inbox[i].items[a] if x then return table.unpack(x) end end
			e.GetInboxItemLink = function() end
			e.CloseMail = function() closed = closed + 1 end
			e.CheckInbox = function() end
			local function Command(m, fn)
				if pending then refused = refused + 1 return end
				pending = { at = env.now + LAG, m = m, fn = fn }
			end
			e.TakeInboxMoney = function(i) local m = inbox[i] Command(m, function() m.money = 0 end) end
			e.TakeInboxItem = function(i, a) local m = inbox[i] Command(m, function() table.remove(m.items, a) end) end
			e.C_Mail = { IsCommandPending = function() return pending ~= nil end, CanCheckInbox = function() return true end }
		end)
		ns.test.Init()
		M, S, O = ns.Mailbox, ns.MailSend, ns.MailLetter
		env.now = 100
	end)

	-- a right-click in the bags: the game puts the item into the first free slot
	local function Attach(i)
		assert.is_true(showing)
		assert.falsy(bags[i].locked)
		for s = 1, 12 do
			if not slots[s] then
				slots[s], bags[i].locked = bags[i], true
				return S.OnEvent("MAIL_SEND_INFO_UPDATE")
			end
		end
		error("no free slot")
	end
	local function Bag(n, name, count)
		for i = 1, n do bags[#bags + 1] = { id = 100 + #bags, name = name or "Thing " .. i, count = count or 1 } end
	end
	-- frame by frame; the server answers LAG after each letter
	local function Run()
		local answered, from = 0, env.now
		while S.job and env.now - from < 60 do
			env.now = env.now + FRAME
			if #sent > answered and S.job.phase == "sent" and reply and env.now - S.job.sentAt > LAG then
				answered = #sent
				if reply == "ok" then
					for i = 1, 12 do
						for b = #bags, 1, -1 do if slots[i] and bags[b] == slots[i] then table.remove(bags, b) end end
						slots[i] = nil
					end
					gold = gold - sent[#sent].money
					S.OnEvent("MAIL_SEND_SUCCESS")
				else
					S.OnEvent("UI_ERROR_MESSAGE", 1, reply)
					S.OnEvent("MAIL_FAILED")
				end
			end
			S.Step()
		end
	end
	local function Open()
		M.OnEvent("MAIL_SHOW")
		S.OnEvent("MAIL_SHOW")
		M.ShowPage("send")
	end
	local function Put(field, text) S.page[field]:SetText(text) S.Typed(S.page[field]) end

	it("takes class and level of characters not logged in yet from Bonanza and Syndicator", function()
		ns.db.chars = { ["bensept smith"] = { name = "Bensept Smith" }, ["bencrash smith"] = { name = "Bencrash Smith" },
			["benscout smith"] = { name = "Benscout Smith", class = "HUNTER", level = 18, faction = "Horde" } }
		env.BonanzaRested = { chars = { a = { name = "Bensept", realm = "Smith", class = "PALADIN", level = 25 },
			b = { name = "Benscout", realm = "Smith", class = "HUNTER", level = 12 }, c = { name = "Stranger", realm = "Smith", class = "MAGE" }, d = 1 } }
		local known = { ["Bencrash Smith-PvE"] = { details = { character = "Bencrash Smith", className = "WARRIOR", faction = "Horde" } }, ["New-PvE"] = {} }
		env.Syndicator = { API = { GetAllCharacters = function() return { "Bencrash Smith-PvE", "New-PvE" } end,
			GetByCharacterFullName = function(key) return known[key] end } }
		Open()
		local c = ns.db.chars
		assert.same({ name = "Bensept Smith", class = "PALADIN", level = 25 }, c["bensept smith"])
		assert.same({ name = "Bencrash Smith", class = "WARRIOR", faction = "Horde" }, c["bencrash smith"])
		assert.equal(18, c["benscout smith"].level) -- its own data stays
		assert.is_nil(c["stranger smith"])
	end)

	it("knows your characters and chooses the one you write to most", function()
		ns.db.chars = { ["bank char"] = { name = "Bank Char", class = "ROGUE", level = 7, faction = "Horde" },
			["other one"] = { name = "Other One", level = 60, faction = "Horde" }, ["ally cat"] = { name = "Ally Cat", level = 60, faction = "Alliance" } }
		for _, to in ipairs({ "Bank Char", "Arne Smith", "Bank Char" }) do S.Log(to) end
		Open()
		assert.equal("Bencepo Balachnie", S.Me())
		assert.truthy(ns.db.chars["bencepo balachnie"])
		assert.equal("Bank Char", S.page.to:GetText())
		local chars = S.Chars()
		assert.equal(2, #chars) -- not yourself, not the other faction
		assert.equal("Bank Char", chars[1].name)
		assert.equal("Arne Smith", S.Recent()[1].name)
		-- class colour, the level behind the name
		env.RAID_CLASS_COLORS = { ROGUE = { r = 1, g = 0.96, b = 0.41 } }
		S.Changed()
		local row = S.page.list.data[1]
		assert.equal("Bank Char (7)", row.cells[1])
		assert.same({ 1, 0.96, 0.41 }, row.colors[1])
		assert.is_true(S.Own("bank-char"))
		-- on the bank character itself: not yourself
		env.UnitNameUnmodified = function() return "Bank", "Char" end
		assert.equal("Arne Smith", S.Favourite())
	end)

	it("fills the subject from gold and items until you type one", function()
		ns.db.chars = { ["bank char"] = { name = "Bank Char" } }
		bags = { { id = 1, name = "Dream Dust", count = 20 }, { id = 1, name = "Dream Dust", count = 5 }, { id = 2, name = "Gold Bar", count = 1 } }
		Open()
		Put("gold", "5")
		assert.equal("5g", S.page.subject:GetText())
		Put("gold", "5g 20s")
		assert.equal("5g 20s", S.page.subject:GetText())
		Attach(1) Attach(2)
		assert.equal("5g 20s + Dream Dust (25)", S.page.subject:GetText())
		Put("gold", "")
		Attach(3)
		assert.equal("Dream Dust (25) and 1 more", S.page.subject:GetText())
		Put("subject", "For the bank")
		Put("gold", "1g")
		assert.equal("For the bank", S.page.subject:GetText())
		Put("subject", "")
		assert.equal("1g + Dream Dust (25) and 1 more", S.page.subject:GetText())
	end)

	it("30 items go out in three letters, one after the other; gold and message only in the first", function()
		ns.db.chars = { ["bank char"] = { name = "Bank Char" } }
		Bag(30)
		Open()
		for i = 1, 30 do Attach(i) end
		assert.equal(30, #S.Items())
		Put("gold", "2g")
		Put("body", "Hello")
		local d = S.Draft()
		assert.equal(3, d.letters)
		assert.equal(900, d.postage)
		S.Click()
		Run()
		assert.equal(3, #sent)
		assert.same({ 12, 12, 6 }, { #sent[1].items, #sent[2].items, #sent[3].items })
		assert.same({ 20000, 0, 0 }, { sent[1].money, sent[2].money, sent[3].money })
		assert.same({ "Hello", "", "" }, { sent[1].body, sent[2].body, sent[3].body })
		local seen = {}
		for _, x in ipairs(sent) do for _, id in ipairs(x.items) do assert.is_nil(seen[id]) seen[id] = true end end
		assert.equal(0, #bags)
		assert.equal(1, #ns.db.mailLog) -- one letter to them, not three
		assert.truthy(S.said:find("3 letters", 1, true))
		assert.equal("", S.page.gold:GetText())
	end)

	it("a typed subject is numbered over several letters", function()
		ns.db.chars = { ["bank char"] = { name = "Bank Char" } }
		Bag(13)
		Open()
		for i = 1, 13 do Attach(i) end
		Put("subject", "Mats")
		S.Click()
		Run()
		assert.same({ "Mats (1/2)", "Mats (2/2)" }, { sent[1].subject, sent[2].subject })
	end)

	it("an item right-clicked twice is in the letter once", function()
		ns.db.chars = { ["bank char"] = { name = "Bank Char" } }
		Bag(13)
		Open()
		for i = 1, 12 do Attach(i) end
		assert.equal(1, #S.queue)
		for i = 1, 12 do if not bags[i].locked then Attach(i) end end
		assert.equal(12, #S.Items())
	end)

	it("a refusal stops it and says why; nothing is sent again", function()
		ns.db.chars = { ["bank char"] = { name = "Bank Char" } }
		Bag(20)
		Open()
		for i = 1, 20 do Attach(i) end
		reply = "Cannot find mail recipient."
		S.Click()
		Run()
		assert.equal(1, #sent)
		assert.equal("Cannot find mail recipient.", S.said)
		assert.equal(20, #S.Items())
		assert.is_nil(ns.db.mailLog)
	end)

	it("no answer: it stops, asks before sending again, and a late answer still counts", function()
		ns.db.chars = { ["bank char"] = { name = "Bank Char" } }
		Open()
		Put("gold", "5g")
		reply = nil
		S.Click()
		Run()
		assert.is_nil(S.job)
		assert.equal("5g", S.page.gold:GetText())
		S.Click()
		assert.equal(1, #sent)
		assert.truthy(S.page.go:GetText():find("again", 1, true))
		S.OnEvent("MAIL_SEND_SUCCESS")
		assert.equal("", S.page.gold:GetText())
		assert.truthy(S.Draft().reason)
	end)

	it("gold to a stranger asks once; another amount asks again", function()
		Open()
		Put("to", "Some Stranger")
		Put("gold", "5g")
		S.Click()
		assert.equal(0, #sent)
		assert.truthy(S.page.go:GetText():find("5g to Some Stranger", 1, true))
		Put("gold", "50g")
		S.Click()
		assert.equal(0, #sent)
		S.Click()
		Run()
		assert.equal(500000, sent[1].money)
	end)

	it("C.O.D. needs an item and at most one letter, and never sends the amount as gold", function()
		ns.db.chars = { ["bank char"] = { name = "Bank Char" } }
		Bag(1)
		Open()
		S.codOn = true
		Put("gold", "5g")
		assert.truthy(S.Draft().reason)
		Attach(1)
		S.Click()
		assert.equal(0, #sent)
		S.Click()
		Run()
		assert.equal(0, sent[1].money)
		assert.equal(50000, sent[1].cod)
	end)

	it("a right-click attaches only while the page shows; closing empties the draft", function()
		Open()
		assert.is_true(showing)
		M.ShowPage("inbox")
		assert.is_false(showing)
		M.ShowPage("send")
		Put("to", "Arne")
		M.OnEvent("MAIL_CLOSED")
		assert.is_false(showing)
		assert.equal("", S.page.to:GetText())
	end)

	local function Letters()
		inbox = { { subject = "Hello", sender = "Arne Smith", money = 500, items = {}, text = "Hi Ben", reply = true },
			{ subject = "Old", sender = "Arne Smith", money = 0, items = {}, text = "Bye", reply = true },
			{ subject = "Pay", sender = "Trader", money = 0, cod = 700, items = { { "Item 5", 5, 1, 1 } }, reply = true } }
		M.OnEvent("MAIL_SHOW")
	end

	it("opens a letter; new mail does not make it take or delete another one", function()
		Letters()
		O.Open(1)
		assert.equal("Hi Ben", O.panel.text:GetText())
		assert.is_false(O.panel.buttons.del:IsShown()) -- the gold is still inside
		table.insert(inbox, 1, { subject = "New", sender = "X", money = 9, items = {}, reply = true })
		O.Take()
		assert.equal("Hello", pending.m.subject)
		O.Close()
		O.Open(3)
		table.remove(inbox, 1)
		O.Delete()
		assert.equal(0, #deleted)
		O.Delete()
		assert.same({ "Old" }, deleted)
		assert.is_false(O.panel:IsShown())
	end)

	it("pays only with the second click and only the amount shown", function()
		Letters()
		O.Open(3)
		O.Pay()
		assert.is_nil(pending)
		inbox[3].cod = 90000
		O.Pay()
		assert.is_nil(pending)
		O.Pay()
		O.Pay()
		assert.truthy(pending)
	end)

	it("reply fills name and subject", function()
		Letters()
		O.Open(1)
		O.Reply()
		assert.equal("send", M.shown)
		assert.equal("Arne Smith", S.page.to:GetText())
		assert.equal("RE: Hello", S.page.subject:GetText())
	end)
end)
