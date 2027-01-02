-- VendorFloor: a mailbox window of its own (2.1; Ben, Dec 28, sketch VF-Mailbox). It lies over the game's
-- mail window, which stays open invisibly below (closing it would end the visit), sorts the auction house
-- mail into sold, bought, expired and cancelled, and collects all or one kind with one click. Letters of
-- players, C.O.D. and mail of anyone else are never collected: a click opens one (MailLetter.lua, 2.2).
-- The switch at the top leads to the Send page (MailSend.lua, 2.2). "Blizzard mail" shows the game's window.
--
-- Speed (Ben: "as high as is still reliable"): no fixed pause. The game takes one mail command at a time;
-- the next one goes out in the frame in which the server has answered the last (C_Mail.IsCommandPending) and
-- the inbox shows it. Only a refusal (MAIL_FAILED) or a lost answer slows it down, and it gets faster again.
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.

local _, ns = ...
local floor, min = math.floor, math.min
local L = ns.L
local Kit = ns.Kit
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)

local M = {}
ns.Mailbox = M
M.W, M.HEIGHT = 640, 552
M.ANSWER = 1.5      -- seconds to wait for an answer before the inbox is read again
M.BACKOFF = 0.15    -- pause added by a refusal; every success takes a third of it off
M.MAX_PAUSE = 0.6
M.PAINT = 0.5       -- seconds between two drawings of the list while it collects
M.TRIES = 5         -- refusals or lost answers in a row that end it
M.KINDS = {
	{ key = "sold", label = L["Sold"], icon = "coin" },
	{ key = "bought", label = L["Bought"], icon = "basket" },
	{ key = "expired", label = L["Expired"], icon = "hourglass" },
	{ key = "cancelled", label = L["Cancelled"], icon = "close" },
}
local LABEL = { sold = L["Sold"], bought = L["Bought"], expired = L["Expired"], cancelled = L["Cancelled"],
	refund = L["Outbid"], pending = L["Sale pending"], other = L["Other"] }
local ICON = { sold = "coin", bought = "basket", expired = "hourglass", cancelled = "close", refund = "coin", pending = "clock", other = "file" }
local TAKES = { sold = true, bought = true, expired = true, cancelled = true, refund = true }
local ATTACHMENTS = type(ATTACHMENTS_MAX_RECEIVE) == "number" and ATTACHMENTS_MAX_RECEIVE or 16

function ns.MailboxOn() return db ~= nil and ns.FeatureOn("mail") end

-- A value the game hides from addons counts as missing.
---@return any
local function Clean(v)
	if issecretvalue and issecretvalue(v) then return nil end
	return v
end

local function Pattern(name)
	local fmt = rawget(_G, name)
	if type(fmt) ~= "string" then return nil end
	return "^" .. fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%%%%d+%%%$s", "(.+)"):gsub("%%%%s", "(.+)") .. "$"
end
local SUBJECTS = {
	{ "expired", Pattern("AUCTION_EXPIRED_MAIL_SUBJECT") },
	{ "cancelled", Pattern("AUCTION_REMOVED_MAIL_SUBJECT") },
	{ "refund", Pattern("AUCTION_OUTBID_MAIL_SUBJECT") },
}

---------------------------------------------------------------------------
-- Reading the inbox
---------------------------------------------------------------------------

-- The first attachment: slot, name, item ID, icon, count.
local function Attachment(i)
	for a = 1, ATTACHMENTS do
		local name, itemID, icon, count = GetInboxItem(i, a)
		if itemID then return a, Clean(name), itemID, icon, Clean(count) or 1 end
	end
end

-- What mail i is: kind, its money, its attachments, the item's name.
function M.Kind(i)
	local _, _, _, subject, money, cod, _, items, _, _, _, canReply = GetInboxHeaderInfo(i)
	subject, money, cod, items = Clean(subject), tonumber(Clean(money)) or 0, tonumber(Clean(cod)) or 0, tonumber(Clean(items)) or 0
	if cod > 0 or not subject then return "other", 0, 0 end
	local invoice, name
	if GetInboxInvoiceInfo then invoice, name = GetInboxInvoiceInfo(i) end
	invoice, name = Clean(invoice), Clean(name)
	-- the gold is out already: such a mail goes by itself after a moment
	if invoice == "seller" then return money > 0 and "sold" or "empty", money, items, name end
	if invoice == "seller_temp_invoice" then return "pending", 0, 0, name end
	if invoice == "buyer" then return items > 0 and "bought" or "empty", money, items, name end
	-- the subject alone proves nothing: a player can write the same, but the auction house takes no reply
	if canReply then return "other", 0, 0 end
	for _, s in ipairs(SUBJECTS) do
		local item = s[2] and subject:match(s[2])
		if item then
			local there = s[1] == "refund" and money > 0 or s[1] ~= "refund" and items > 0
			return there and s[1] or "empty", money, items, item
		end
	end
	return "other", 0, 0
end

-- Where a purchase goes: "vendor", "de", "post" or nil (yours to keep).
function M.Way(itemID, link)
	if not (db and itemID) then return nil end
	if link and ns.Paid and ns.Paid.Keeps(itemID, link) then return "post" end -- another variant of it is for the merchant
	if db.bought and db.bought[itemID] then return "vendor" end
	if db.deBasket and (db.deBasket[itemID] or 0) > 0 then return "de" end
	if db.flipBought and db.flipBought[itemID] then return "post" end
	return nil
end
local WAY = { vendor = L["for a vendor"], de = L["to disenchant"], post = L["to post"] }

-- What a sale made: the price after the cut minus what the item had cost; nil when the cost is not known.
-- The deposit in the mail is your own money coming back.
local function Profit(i, money)
	local cost = ns.MailCost and ns.MailCost(i)
	if not cost then return nil end
	local _, _, _, bid, _, _, cut = GetInboxInvoiceInfo(i)
	local paid, fee = tonumber(Clean(bid)), tonumber(Clean(cut))
	return floor((paid and fee and paid - fee or money) - cost + 0.5)
end

-- Reads the whole inbox into M.mails and M.sums ({ kind = { mails, money, items } }).
function M.Read()
	local mails, sums = {}, {}
	for _, k in ipairs(M.KINDS) do sums[k.key] = { mails = 0, money = 0, items = 0 } end
	M.mails, M.sums, M.todo = mails, sums, 0
	for i = 1, GetInboxNumItems and GetInboxNumItems() or 0 do
		local kind, money, items, name = M.Kind(i)
		local m = { i = i, kind = kind, money = money, name = name, takes = TAKES[kind] == true }
		if items > 0 or kind == "other" then
			local a, item, id, icon, count = Attachment(i)
			m.name, m.id, m.icon, m.count = m.name or item, id, icon, a and count or nil
			m.link = a and GetInboxItemLink and Clean(GetInboxItemLink(i, a)) or nil
		end
		if kind == "other" then
			local _, _, sender, subject = GetInboxHeaderInfo(i)
			m.name = Clean(subject) or m.name
			m.sender = Clean(sender)
		end
		if kind == "sold" then m.profit = Profit(i, money) end
		if m.takes then
			M.todo = M.todo + 1
			local s = sums[kind == "refund" and "sold" or kind]
			s.mails, s.money, s.items = s.mails + 1, s.money + money, s.items + (m.count or 0)
		end
		if kind ~= "empty" then mails[#mails + 1] = m end
	end
	return mails, sums
end

---------------------------------------------------------------------------
-- Collecting
---------------------------------------------------------------------------

local driver = CreateFrame("Frame")
driver:Hide()
local run -- { kind (nil: all), mails, gold, profit, known, items, vendor, value, de, post, tries, at, pending }
M.pause = 0

function M.Running() return run ~= nil end

local function Pending() return C_Mail ~= nil and C_Mail.IsCommandPending ~= nil and C_Mail.IsCommandPending() == true end

-- What the inbox holds of a mail's kind of thing: all money, or the units of one item. Going down by what
-- was asked for proves the take, whatever the mails' numbers do meanwhile (new mail moves them).
local function Held(p)
	local sum = 0
	for i = 1, GetInboxNumItems() do
		local _, _, _, _, money, _, _, items = GetInboxHeaderInfo(i)
		if p.money then
			sum = sum + (tonumber(Clean(money)) or 0)
		elseif (tonumber(Clean(items)) or 0) > 0 then
			local left = tonumber(Clean(items)) -- most mails hold one: the empty slots behind it are not asked for
			for a = 1, ATTACHMENTS do
				local _, id, _, count = GetInboxItem(i, a)
				if id then left = left - 1 end
				if id == p.id then sum = sum + (Clean(count) or 1) end
				if left <= 0 then break end
			end
		end
	end
	return sum
end

local function Book(p)
	if p.money then
		run.mails, run.gold = run.mails + 1, run.gold + p.money
		if p.profit then run.profit, run.known = run.profit + p.profit, true end
		return
	end
	run.mails, run.items = run.mails + 1, run.items + p.count
	if p.kind == "bought" then
		if ns.MailTaken then ns.MailTaken(p.id, p.count) end
		if p.way then run[p.way] = run[p.way] + p.count end
		if p.way == "vendor" then
			local price = select(11, ns.GetItemInfo(p.id))
			run.value = run.value + (tonumber(price) or 0) * p.count
		end
	else
		run.post = run.post + p.count
	end
end

function M.Stop(msg)
	if not run then return end
	if run.mails > 0 then M.last = run end
	run = nil
	driver:Hide()
	M.said = msg
	-- the inbox holds a part of a large mailbox: ask for the rest
	if M.open and ns.InboxRead then ns.InboxRead() end
	local shown, total = GetInboxNumItems()
	if M.open and (total or 0) > (shown or 0) and CheckInbox and not (C_Mail and C_Mail.CanCheckInbox and not C_Mail.CanCheckInbox()) then CheckInbox() end
	if ns.UpdateTradeButtons then ns.UpdateTradeButtons() end
	M.Refresh()
end

-- The next mail to take, from the end: what is taken away moves only the mails after it.
local function NextMail(room)
	for i = GetInboxNumItems(), 1, -1 do
		local kind, money, items = M.Kind(i)
		local wanted = TAKES[kind] and (not run.kind or run.kind == kind or run.kind == "sold" and kind == "refund")
		if wanted and (money > 0 or items > 0) then
			if money > 0 then return { i = i, kind = kind, money = money, profit = kind == "sold" and Profit(i, money) or nil } end
			if room then
				local a, _, id, _, count = Attachment(i)
				if a then return { i = i, a = a, kind = kind, id = id, count = count, way = kind == "bought" and M.Way(id) or nil } end
			else
				run.full = true
			end
		end
	end
end

local function Fail(now)
	run.tries = run.tries + 1
	M.pause = min(M.pause + M.BACKOFF, M.MAX_PAUSE)
	run.pending, run.at = nil, now + M.pause
	if run.tries >= M.TRIES then M.Stop(L["The mailbox does not answer. Try again in a moment."]) end
end

-- Every frame while it runs.
function M.Step()
	if not run then return driver:Hide() end
	local now = GetTime()
	local p = run.pending
	if p then
		if run.failed then
			run.failed = nil
			return Fail(now)
		end
		-- looked at when the inbox changed, and now and then in case the event got lost
		if (run.dirty or now >= p.look) and not Pending() then
			run.dirty, p.look = nil, now + 0.1
			if Held(p) <= p.before - (p.money or p.count) then
				Book(p)
				run.pending, run.tries = nil, 0
				M.pause = M.pause > 0.02 and M.pause * 2 / 3 or 0
				run.at = now + M.pause
			end
		end
		if run.pending then
			if now - p.sent > M.ANSWER then Fail(now) end
			return
		end
	end
	if now < run.at or Pending() then return end
	local nextOne = NextMail((ns.FreeSlots and ns.FreeSlots() or 1) > 0)
	if not nextOne then return M.Stop(run.full and L["Bags full. The rest stays in the mail."] or nil) end
	nextOne.before, nextOne.sent, nextOne.look = Held(nextOne), now, now + 0.1
	run.pending, run.dirty = nextOne, nil
	if ns.InboxNow then ns.InboxNow() end
	if nextOne.money then TakeInboxMoney(nextOne.i) else TakeInboxItem(nextOne.i, nextOne.a) end
	if now >= (run.paint or 0) then
		run.paint = now + M.PAINT
		M.Refresh()
	end
end
driver:SetScript("OnUpdate", M.Step)

-- One click: all of the auction house's mail, or one kind of it. A second click stops.
function M.Collect(kind)
	if run then return M.Stop(L["Stopped."]) end
	if ns.MailSend.job then return end -- one thing at a time: a refusal could not be told apart
	ns.MailLetter.Close()
	run = { kind = kind, mails = 0, gold = 0, profit = 0, items = 0, vendor = 0, value = 0, de = 0, post = 0,
		tries = 0, at = 0 }
	M.last, M.said = nil, nil
	driver:Show()
	M.Step()
	M.Refresh()
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------

local function Art()
	local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
	return UI and UI.Art and UI:Art("VendorFloor") or "Interface\\AddOns\\VendorFloor\\Libs\\BencepoUI\\art\\"
end

local function Mark(icon, c, size)
	return ("|T%s%s:%d:%d:0:0:64:64:0:64:0:64:%d:%d:%d|t"):format(M.art, icon, size or 13, size or 13,
		floor(c[1] * 255), floor(c[2] * 255), floor(c[3] * 255))
end

-- The game's own window: seen (true) or invisible below ours.
local function ShowGame(on)
	if MailFrame and MailFrame.SetAlpha then MailFrame:SetAlpha(on and 1 or 0) end
end

function M.UseBlizzard(on)
	M.blizzard = on and true or false
	ShowGame(M.blizzard)
	if M.blizzard then ns.MailSend.Show(false) end
	if M.win then M.win:SetShown(not M.blizzard) end
	if M.back then M.back:SetShown(M.blizzard) end
	if ns.UpdateTradeButtons then ns.UpdateTradeButtons() end
	if not M.blizzard then M.Refresh() end
end

-- "inbox" or "send".
function M.ShowPage(key)
	if ns.MailSend.job then return end
	M.shown = key == "send" and "send" or "inbox"
	ns.MailLetter.Close()
	M.page:SetShown(M.shown == "inbox")
	ns.MailSend.Show(M.shown == "send")
	M.switch:Update()
	M.Refresh()
end

local function Tile(parent, k)
	local C = ns.C
	local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetTexture(M.art .. k.icon)
	b.icon:SetSize(16, 16)
	b.icon:SetPoint("TOPLEFT", 12, -11)
	b.title = Kit.Text(b, { template = "GameFontHighlight" })
	b.title:SetPoint("LEFT", b.icon, "RIGHT", 8, 0)
	b.title:SetText(k.label)
	b.mails = Kit.Text(b, { color = C.muted })
	b.mails:SetPoint("TOPLEFT", 36, -30)
	b.sum = Kit.Text(b, { template = "GameFontHighlightLarge" })
	b.sum:SetPoint("TOPLEFT", 36, -46)
	b.sum:SetPoint("RIGHT", -8, 0)
	function b:Paint(over)
		local any = self.n and self.n > 0
		ns.Flat(self, over and any and C.goldDim or C.panel, any and C.gold or C.line)
		local c = any and C.gold or C.muted
		self.icon:SetVertexColor(c[1], c[2], c[3], 1)
		self:SetAlpha(any and 1 or 0.55)
	end
	b:SetScript("OnClick", function(self) if M.Running() or (self.n or 0) > 0 then M.Collect(k.key) end end)
	b:SetScript("OnEnter", function(self) self:Paint(true) end)
	b:SetScript("OnLeave", function(self) self:Paint() end)
	Kit.Tip(b, k.label, L["Click: collect only these."])
	return b
end

local function Cell(parent, icon)
	local w = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	ns.Flat(w, ns.C.panel, ns.C.line)
	w.text = Kit.Text(w, { template = "GameFontHighlight", justify = "CENTER" })
	w.text:SetPoint("LEFT", 6, 0)
	w.text:SetPoint("RIGHT", -6, 0)
	w.icon = icon
	return w
end

local function Build()
	if M.win or not (MailFrame and ns.DialogWindow) then return end
	local C = ns.C
	M.art = Art()
	local w = ns.DialogWindow("VendorFloorMailbox", M.W, M.HEIGHT)
	w.title:SetText(L["Mailbox"])
	-- it covers the game's window below: always exactly there, never dragged off it
	w:RegisterForDrag()
	w:SetScript("OnDragStart", nil)
	w:ClearAllPoints()
	w:SetPoint("TOPLEFT", MailFrame, "TOPLEFT", 0, 0)
	w:Hide()
	M.win = w
	local top = -(34 + (w.dy or 0))
	M.shown = "inbox"
	M.switch = ns.Segmented(w, { { key = "inbox", label = L["Inbox"], icon = "bag" }, { key = "send", label = L["Send"], icon = "export" } },
		function() return M.shown end, M.ShowPage)
	M.switch:SetPoint("TOP", w, "TOP", 0, top)
	M.switch:Fit(26)
	local both = CreateFrame("Frame", nil, w)
	both:SetPoint("TOPLEFT", 12, top - 34)
	both:SetPoint("BOTTOMRIGHT", -12, 12)
	local body = CreateFrame("Frame", nil, both)
	body:SetAllPoints()
	M.page = body
	ns.MailSend.Build(both)
	local game = ns.FlatButton(w, 100, 22)
	game:SetText(L["Blizzard mail"])
	if ns.FitButton then ns.FitButton(game, 100) end
	game:SetPoint("TOPRIGHT", -52, w.modern and -10 or -5)
	game:SetFrameLevel(w:GetFrameLevel() + 10)
	game:SetScript("OnClick", function() M.UseBlizzard(true) end)
	Kit.Tip(game, L["Blizzard mail"], L["Shows the game's own mail window: for anything this one lacks. Settings switches this mailbox off for good."])

	-- the kinds
	M.tiles = {}
	for i, k in ipairs(M.KINDS) do
		local t = Tile(body, k)
		local wide = (M.W - 24 - 3 * 8) / 4
		t:SetSize(wide, 70)
		t:SetPoint("TOPLEFT", (i - 1) * (wide + 8), 0)
		M.tiles[k.key] = t
	end
	-- what the last run brought, in their place
	local done = Kit.Panel(body, C.panel)
	done:SetPoint("TOPLEFT")
	done:SetPoint("TOPRIGHT")
	done:SetHeight(70)
	done.ring = done:CreateTexture(nil, "ARTWORK")
	done.ring:SetTexture(M.art .. "ring")
	done.ring:SetSize(46, 46)
	done.ring:SetPoint("LEFT", 14, 0)
	done.check = done:CreateTexture(nil, "OVERLAY")
	done.check:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
	done.check:SetSize(24, 24)
	done.check:SetPoint("CENTER", done.ring)
	done.ring:SetVertexColor(Kit.GREEN[1], Kit.GREEN[2], Kit.GREEN[3], 1)
	done.title = Kit.Text(done, { template = "GameFontHighlightLarge" })
	done.title:SetPoint("BOTTOMLEFT", done.ring, "RIGHT", 14, 1)
	done.sub = Kit.Text(done, { color = C.muted })
	done.sub:SetPoint("TOPLEFT", done.ring, "RIGHT", 14, -4)
	done.gold = Kit.Text(done, { template = "GameFontHighlight", justify = "RIGHT" })
	done.gold:SetPoint("TOPRIGHT", -14, -11)
	done.profit = Kit.Text(done, { template = "GameFontHighlight", justify = "RIGHT" })
	done.profit:SetPoint("RIGHT", -14, 0)
	done.items = Kit.Text(done, { template = "GameFontHighlight", justify = "RIGHT" })
	done.items:SetPoint("BOTTOMRIGHT", -14, 11)
	done:Hide()
	M.done = done

	-- the bottom: the steps of the day, above it the button
	local strip = Kit.Panel(body, C.panel)
	strip:SetPoint("BOTTOMLEFT")
	strip:SetPoint("BOTTOMRIGHT")
	strip:SetHeight(32)
	M.strip = strip
	M.cells = {}
	for i = 1, 4 do
		local c = Cell(strip)
		c:SetSize((M.W - 24) / 4, 32)
		c:SetPoint("LEFT", (i - 1) * (M.W - 24) / 4, 0)
		M.cells[i] = c
	end
	local go = ns.FlatButton(body, 260, 36, "primary")
	go:SetPoint("BOTTOMRIGHT", strip, "TOPRIGHT", 0, 8)
	go:SetScript("OnClick", function() M.Collect() end)
	M.go = ns.GoldButton(go, function() return M.todo ~= nil and M.todo > 0 end)
	M.status = Kit.Text(body, { color = C.muted })
	M.status:SetPoint("LEFT", strip, "LEFT", 2, 0)
	M.status:SetPoint("BOTTOM", go, "BOTTOM", 0, 11)
	M.status:SetPoint("RIGHT", go, "LEFT", -12, 0)

	-- the mails
	M.list = Kit.Table(body, {
		{ title = L["Mail"] },
		{ title = L["Kind"], width = 118 },
		{ title = L["Gold"], width = 96, justify = "RIGHT" },
		{ title = L["Profit / next"], width = 124, justify = "RIGHT" },
	}, 28)
	M.list.zebra = true
	M.list:SetPoint("TOPLEFT", 0, -78)
	M.list:SetPoint("BOTTOMRIGHT", go, "TOPRIGHT", 0, 8)

	-- walking away: the game closes its window, not always with MAIL_CLOSED (Ben, Dec 28: ours stayed). Its
	-- hiding counts, and a look now and then in case that was missed, too
	MailFrame:HookScript("OnHide", function() if M.open then M.Left() end end)
	local wait = 0
	w:HookScript("OnUpdate", function(_, passed)
		wait = wait + passed
		if wait < 0.3 then return end
		wait = 0
		if M.open and not MailFrame:IsShown() then M.Left() end
	end)
	-- closing it leaves the mailbox, as closing the game's window does
	w:HookScript("OnHide", function()
		if M.open and not M.blizzard and CloseMail then CloseMail() end
	end)
	-- on the game's window: the way back
	local back = ns.FlatButton(MailFrame, 170, 24)
	back:SetText(L["VendorFloor mailbox"])
	back:SetPoint("TOPLEFT", MailFrame, "TOPRIGHT", 4, -30)
	back:SetScript("OnClick", function() M.UseBlizzard(false) end)
	back:Hide()
	M.back = back
end

local function Rows()
	local C, rows = ns.C, {}
	for _, m in ipairs(M.mails) do
		local name = m.link and ns.ColouredName(m.link, m.name, m.id) or m.name or "?"
		if (m.count or 1) > 1 then name = name .. " |cff9d9180×" .. m.count .. "|r" end
		local last
		if m.kind == "sold" then last = m.profit and ns.Gain(m.profit) or "–"
		elseif m.kind == "bought" then last = WAY[M.Way(m.id, m.link)] or L["yours"]
		elseif m.kind == "expired" or m.kind == "cancelled" then last = L["to post"]
		elseif m.kind == "pending" then last = L["gold on its way"]
		elseif m.kind == "other" then last = L["open"]
		else last = "–" end
		local tint = m.takes and C.gold or C.muted
		rows[#rows + 1] = {
			icon = m.icon or (m.kind == "sold" or m.kind == "refund") and 133784 or 133457, link = m.link, itemID = m.id,
			cells = { name, Mark(ICON[m.kind], tint) .. " " .. LABEL[m.kind], m.money > 0 and ns.Money(m.money) or "–", last },
			colors = { nil, C.muted, nil, m.kind ~= "sold" and C.muted or nil },
			dim = not m.takes or nil,
			onClick = function() if m.kind == "other" and not run then ns.MailLetter.Open(m.i) end end,
			enter = function(frame)
				GameTooltip:SetOwner(frame, "ANCHOR_RIGHT")
				if m.id and GameTooltip.SetInboxItem then
					pcall(GameTooltip.SetInboxItem, GameTooltip, m.i)
				else
					GameTooltip:SetText(m.name or "?", 1, 1, 1)
				end
				if m.kind == "other" then
					if m.sender then GameTooltip:AddLine(m.sender, 0.8, 0.8, 0.8) end
					GameTooltip:AddLine(L["Never collected with the rest. Click: open it."], 0.8, 0.8, 0.8, true)
				elseif m.kind == "sold" and not m.profit then
					GameTooltip:AddLine(L["What it cost is not known, so no profit is shown."], 0.8, 0.8, 0.8, true)
				end
				GameTooltip:Show()
			end,
		}
	end
	return rows
end

local function Items(n) return n == 1 and L["1 item"] or L["%d items"]:format(n) end
local function Mails(n) return n == 1 and L["1 mail"] or L["%d mails"]:format(n) end

-- The four cells at the bottom: what comes after the mail.
local function PaintNext(r)
	local C = ns.C
	local vendor = ns.SellableUnits and ns.SellableUnits() or 0
	local de = r and r.de or 0
	local post = r and r.post or 0
	local texts = {
		{ "file", L["Mail"], M.todo > 0 and Mails(M.todo) or L["done"], M.todo == 0 },
		{ "coin", L["Vendor"], vendor > 0 and L["%d to sell"]:format(vendor) or L["done"], vendor == 0 },
		{ "sparkle", L["Disenchant"], de > 0 and tostring(de) or "–", false },
		{ "gavel", L["Post"], post > 0 and L["%d to post"]:format(post) or "–", false },
	}
	for i, t in ipairs(texts) do
		local tint = t[4] and Kit.GREEN or i == 1 and C.gold or C.muted
		Kit.Fit(M.cells[i].text, Mark(t[1], tint, 14) .. " " .. t[2] .. "  |cff9c8f78" .. t[3] .. "|r")
	end
end

function M.Refresh()
	if not (M.win and M.win:IsShown()) then return end
	M.Read()
	local last = not run and M.last or nil
	-- the result shows until there is something to collect again
	local result = last ~= nil and M.todo == 0
	for _, k in ipairs(M.KINDS) do
		local t, s = M.tiles[k.key], M.sums[k.key]
		t.n = s.mails
		t.mails:SetText(Mails(s.mails))
		Kit.Fit(t.sum, k.key == "sold" and ns.Money(s.money) or Items(s.items))
		t:SetShown(not result)
		t:Paint()
	end
	M.done:SetShown(result)
	if result and last then
		local muted = Kit.Hex(ns.C.muted)
		M.done.title:SetText(last.mails == 1 and L["1 mail collected"] or L["%d mails collected"]:format(last.mails))
		local left = #M.mails
		M.done.sub:SetText(left == 0 and L["The mailbox is empty."] or left == 1 and L["1 letter left, it stays untouched."] or L["%d letters left, they stay untouched."]:format(left))
		M.done.gold:SetText(muted .. L["Gold in"] .. "|r  " .. ns.Money(last.gold))
		M.done.profit:SetText(last.known and muted .. L["Profit"] .. "|r  " .. ns.Gain(last.profit) or "")
		M.done.items:SetText(muted .. L["Items"] .. "|r  " .. last.items)
	end
	ns.MailLetter.Paint()
	M.list:SetRows(Rows())
	M.list:SetEmpty(L["No mail."])
	M.go:SetText(run and L["Stop"] or M.todo == 0 and L["Nothing to collect"] or M.todo == 1 and L["Collect 1 mail"] or L["Collect all: %d mails"]:format(M.todo))
	M.go:SetEnabled(run ~= nil or M.todo > 0)
	local shown, total = GetInboxNumItems()
	local more = (total or 0) - (shown or 0)
	local free = ns.FreeSlots and ns.FreeSlots() or 0
	local text = run and L["Collecting … %d done"]:format(run.mails) or M.said
		or Mails(#M.mails) .. " · " .. L["%d bag slots free"]:format(free)
	if more > 0 and not run then text = text .. " · " .. L["%d more follow"]:format(more) end
	Kit.Fit(M.status, text)
	PaintNext(run or last)
end

---------------------------------------------------------------------------
-- The visit
---------------------------------------------------------------------------

local events = CreateFrame("Frame")
for _, e in ipairs({ "MAIL_SHOW", "MAIL_CLOSED", "MAIL_INBOX_UPDATE", "MAIL_SUCCESS", "MAIL_FAILED", "UI_ERROR_MESSAGE",
	"PLAYER_INTERACTION_MANAGER_FRAME_HIDE",
	"BAG_UPDATE_DELAYED", "GET_ITEM_INFO_RECEIVED" }) do pcall(events.RegisterEvent, events, e) end
local soon = false
-- a burst of events draws once
local function Later()
	if soon or not (M.win and M.win:IsShown()) then return end
	soon = true
	local function Draw() soon = false if not run then M.Refresh() end end
	if C_Timer and C_Timer.After then C_Timer.After(0.05, Draw) else Draw() end
end

-- The visit is over, however it ended.
function M.Left()
	M.open = false
	if run then M.Stop() end
	ns.MailSend.Closed()
	ns.MailLetter.Close()
	if M.win then M.win:Hide() end
	if M.back then M.back:Hide() end
	ShowGame(true)
end

local MAIL = Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.MailInfo or 17

function M.OnEvent(event, arg, msg)
	if not db then return end
	if event == "MAIL_SHOW" then
		M.open, M.last, M.said, M.pause = true, nil, nil, 0
		if not ns.MailboxOn() then return end
		Build()
		if M.win then
			M.UseBlizzard(false)
			M.ShowPage("inbox")
		end
	elseif event == "MAIL_CLOSED" then
		M.Left()
	elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
		if arg == MAIL and M.open then M.Left() end
	elseif not M.open then
		return
	elseif event == "MAIL_INBOX_UPDATE" then
		if run then run.dirty = true else ns.MailLetter.Update() Later() end
	elseif event == "MAIL_SUCCESS" then
		if run then run.dirty = true else ns.MailLetter.Update() end
	elseif event == "MAIL_FAILED" then
		if run and run.pending then run.failed = true elseif not run then ns.MailLetter.Update(true) end
	elseif event == "UI_ERROR_MESSAGE" then
		if run and ERR_INV_FULL and Clean(msg) == ERR_INV_FULL then
			-- the gold still fits: go on with the sales only
			run.pending, run.full, run.tries = nil, true, 0
			if run.kind == nil or run.kind == "sold" then run.kind = "sold" else M.Stop(L["Bags full. The rest stays in the mail."]) end
		end
	elseif not run then
		Later()
	end
end
events:SetScript("OnEvent", function(_, ...) M.OnEvent(...) end)

-- Settings: on or off, at once while a mailbox is open.
function ns.MailboxChanged()
	if not M.open then return end
	if ns.MailboxOn() then
		Build()
		if M.win then M.UseBlizzard(false) end
	else
		if run then M.Stop() end
		M.blizzard = true
		ShowGame(true)
		if M.win then M.win:Hide() end
		if M.back then M.back:Hide() end
		if ns.UpdateTradeButtons then ns.UpdateTradeButtons() end
	end
end
