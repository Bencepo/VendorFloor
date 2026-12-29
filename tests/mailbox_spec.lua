local wow = require("tests.helpers.wow")
local FrameMock = require("tests.helpers.frames").FrameMock

-- 2.1 (Ben, Dec 28, sketch VF-Mailbox): the mailbox window. The server here answers LAG seconds after a
-- command and refuses a second one meanwhile.
describe("the mailbox", function()
	local ns, env, M, inbox, pending, refused, closed, free, LAG
	local FRAME = 1 / 60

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
			e.C_Container = { GetContainerNumSlots = function() return 0 end,
				GetContainerNumFreeSlots = function(bag) return bag == 0 and free or 0, 0 end, GetContainerItemInfo = function() end }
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
		M = ns.Mailbox
		env.now = 100
	end)

	-- Runs frame by frame until it stops; onAnswer(m) may change the inbox. Returns the seconds it took.
	local function Run(onAnswer)
		local from = env.now
		while M.Running() and env.now - from < 60 do
			env.now = env.now + FRAME
			if pending and env.now >= pending.at then
				local p = pending
				pending = nil
				if not (onAnswer and onAnswer(p) == false) then
					p.fn()
					for i, m in ipairs(inbox) do if m == p.m and m.money == 0 and not m.items[1] then table.remove(inbox, i) break end end
					M.OnEvent("MAIL_SUCCESS")
					M.OnEvent("MAIL_INBOX_UPDATE")
				end
			end
			M.Step()
		end
		return env.now - from
	end

	local function Fill()
		inbox = { Sale("Gloves", 9000), Won(11, 1), Item("Auction expired: Item 12", 12, 1), Item("Auction cancelled: Item 13", 13, 10),
			Item("Hello", 14, 1, { sender = "Arne", reply = true }), Item("Auction expired: Item 15", 15, 1, { sender = "Trickster", reply = true }),
			Item("Pay me", 16, 1, { cod = 500, reply = true }), Sale("Cape", 7600) }
	end

	it("sorts the mail; a player's letter is never auction house mail, whatever its subject", function()
		Fill()
		M.OnEvent("MAIL_SHOW")
		assert.is_true(M.win:IsShown())
		assert.equal(0, env.MailFrame.alpha)
		assert.equal(5, M.todo)
		assert.same({ mails = 2, money = 16600, items = 0 }, M.sums.sold)
		assert.same({ mails = 1, money = 0, items = 10 }, M.sums.cancelled)
		for i = 5, 7 do assert.equal("other", (M.Kind(i))) end
	end)

	it("collects everything of the auction house and nothing else, one command at a time, without a pause", function()
		Fill()
		ns.db.bought = { [11] = { units = 1, cost = 50 } }
		M.OnEvent("MAIL_SHOW")
		M.Collect()
		local took = Run()
		assert.equal(3, #inbox) -- the letters
		assert.equal(0, refused)
		assert.equal(5, M.last.mails)
		assert.equal(16600, M.last.gold)
		assert.equal(12, M.last.items)
		assert.equal(1, M.last.vendor)
		assert.equal(11, M.last.post)
		-- five answers, and no more than two frames lost on each
		assert.is_true(took < 5 * (LAG + 2 * FRAME) + FRAME, ("took %.2f s"):format(took))
		assert.is_true(M.done:IsShown())
	end)

	it("one kind only", function()
		Fill()
		M.OnEvent("MAIL_SHOW")
		M.Collect("sold")
		Run()
		assert.equal(6, #inbox)
		assert.equal(0, M.sums.sold.mails)
		assert.equal(3, M.todo)
	end)

	it("new mail arriving meanwhile moves the numbers: nothing is lost or counted twice", function()
		inbox = { Won(11, 1), Won(12, 2), Sale("Cape", 7600) }
		M.OnEvent("MAIL_SHOW")
		local added = false
		M.Collect()
		Run(function()
			if not added then
				added = true
				table.insert(inbox, 1, Item("Hi", 99, 1, { reply = true }))
			end
		end)
		assert.equal(1, #inbox)
		assert.equal(3, M.last.items)
		assert.equal(7600, M.last.gold)
	end)

	it("slows down after a refusal, tries again and gets fast again", function()
		inbox = { Won(11, 1), Won(12, 1), Won(13, 1) }
		M.OnEvent("MAIL_SHOW")
		local n = 0
		M.Collect()
		Run(function()
			n = n + 1
			if n == 1 then
				M.OnEvent("MAIL_FAILED")
				assert.is_true(M.Running())
				return false
			end
		end)
		assert.equal(0, #inbox)
		assert.equal(3, M.last.items)
		assert.is_true(M.pause < M.BACKOFF)
	end)

	it("gives up when nothing answers any more", function()
		inbox = { Won(11, 1) }
		M.OnEvent("MAIL_SHOW")
		M.Collect()
		Run(function() return false end)
		assert.is_false(M.Running())
		assert.truthy(M.said:find("does not answer", 1, true))
		assert.equal(1, #inbox)
	end)

	it("full bags: the gold still comes, the items stay", function()
		Fill()
		free = 0
		M.OnEvent("MAIL_SHOW")
		M.Collect()
		Run()
		assert.equal(16600, M.last.gold)
		assert.equal(0, M.last.items)
		assert.equal(6, #inbox)
		assert.truthy(M.said:find("Bags full", 1, true))
	end)

	it("a second click stops it, and closing the mailbox does", function()
		Fill()
		M.OnEvent("MAIL_SHOW")
		M.Collect()
		M.Collect()
		assert.is_false(M.Running())
		M.Collect()
		M.OnEvent("MAIL_CLOSED")
		assert.is_false(M.Running())
		assert.is_false(M.win:IsShown())
		assert.equal(1, env.MailFrame.alpha)
		assert.equal(0, closed) -- the game closed it, not we
	end)

	it("Blizzard mail and back; closing ours leaves the mailbox", function()
		Fill()
		M.OnEvent("MAIL_SHOW")
		M.UseBlizzard(true)
		assert.is_false(M.win:IsShown())
		assert.equal(1, env.MailFrame.alpha)
		assert.is_true(M.back:IsShown())
		assert.equal(0, closed)
		M.back.scripts.OnClick()
		assert.is_true(M.win:IsShown())
		assert.equal(0, env.MailFrame.alpha)
		M.win:Hide()
		assert.equal(1, closed)
	end)

	it("switched off: the game's window as always, at once", function()
		Fill()
		ns.db.featureMail = false
		M.OnEvent("MAIL_SHOW")
		assert.is_nil(M.win)
		ns.db.featureMail = true
		ns.MailboxChanged()
		assert.is_true(M.win:IsShown())
		ns.db.featureMail = false
		ns.MailboxChanged()
		assert.is_false(M.win:IsShown())
		assert.equal(1, env.MailFrame.alpha)
		assert.equal(0, closed)
	end)

	it("shows a sale's profit from what the item had cost when the sale was booked", function()
		inbox = { Sale("Cape", 7600, { invoice = { "seller", "Cape", "Bob", 8000, 8000, 50, 450 } }), Sale("Gloves", 9000) }
		local now = os.time()
		env.time = function() return now end
		ns.db.seenMail = { ["Auction successful: Cape|7600|" .. math.floor((now + 29 * 86400) / 600)] = { n = 1, at = now, cost = 3000 } }
		M.OnEvent("MAIL_SHOW")
		assert.equal(4550, M.mails[1].profit) -- 8000 - 450 cut - 3000, the deposit is no profit
		assert.is_nil(M.mails[2].profit)
	end)

	it("walking away closes it, with or without MAIL_CLOSED", function()
		Fill()
		-- the game's window hides
		M.OnEvent("MAIL_SHOW")
		M.Collect()
		env.MailFrame:Hide()
		assert.is_false(M.win:IsShown())
		assert.is_false(M.Running())
		assert.equal(1, env.MailFrame.alpha)
		assert.equal(0, closed)
		-- only the newer event
		env.MailFrame:Show()
		M.OnEvent("MAIL_SHOW")
		assert.is_true(M.win:IsShown())
		M.OnEvent("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 5) -- some other window
		assert.is_true(M.win:IsShown())
		M.OnEvent("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 17)
		assert.is_false(M.win:IsShown())
		-- neither was seen: noticed a moment later
		M.OnEvent("MAIL_SHOW")
		env.MailFrame.shown = false
		M.win.scripts.OnUpdate(M.win, 0.5)
		assert.is_false(M.win:IsShown())
	end)
end)
