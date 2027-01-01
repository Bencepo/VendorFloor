-- VendorFloor: a letter opened in the mailbox window (2.2; Ben, Dec 30): its text, what lies in it, take,
-- pay (C.O.D.), reply, return, delete. Everything here is your click; paying, returning and deleting ask
-- once more, and a letter is deleted only when nothing is left inside.
--
-- The numbers of the mails move whenever one goes or comes: before every command the letter is looked up
-- again by sender, subject, expiry and, where two look alike, its text (Find).
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.

local _, ns = ...
local floor, abs = math.floor, math.abs
local L = ns.L
local Kit = ns.Kit
local M = ns.Mailbox

local O = {}
ns.MailLetter = O
local SLOTS = type(ATTACHMENTS_MAX_RECEIVE) == "number" and ATTACHMENTS_MAX_RECEIVE or 16

-- A value the game hides from addons counts as missing.
---@return any
local function Clean(v)
	if issecretvalue and issecretvalue(v) then return nil end
	return v
end

local function Read(i)
	local _, _, sender, subject, money, cod, days, items, _, returned, _, canReply = GetInboxHeaderInfo(i)
	return { i = i, sender = Clean(sender), subject = Clean(subject), money = tonumber(Clean(money)) or 0, cod = tonumber(Clean(cod)) or 0,
		ends = time() + (tonumber(Clean(days)) or 0) * 86400, items = tonumber(Clean(items)) or 0,
		returned = Clean(returned) and true or false, canReply = Clean(canReply) and true or false }
end

local function Text(i) return GetInboxText and Clean((GetInboxText(i))) or nil end

-- The open letter in the inbox as it is now, or nil when it is gone or cannot be told from another.
local function Find()
	local o = O.letter
	if not o then return nil end
	local near = {}
	for i = 1, GetInboxNumItems() or 0 do
		local x = Read(i)
		if x.sender == o.sender and x.subject == o.subject and abs(x.ends - o.ends) < 120 then near[#near + 1] = x end
	end
	if #near <= 1 then return near[1] end
	local same = {}
	for _, x in ipairs(near) do if (Text(x.i) or "") == (o.text or "") then same[#same + 1] = x end end
	table.sort(same, function(a, b) return abs(a.ends - o.ends) < abs(b.ends - o.ends) end)
	return same[1]
end
O.Find = Find

function O.Open(i)
	O.letter = Read(i)
	O.letter.text = Text(i)
	O.asked, O.said, O.taking = nil, nil, nil
	O.Build()
	O.panel:Show()
	M.list:Hide()
	O.Paint()
end

function O.Close()
	O.letter, O.asked, O.taking = nil, nil, nil
	if O.panel then O.panel:Hide() end
	if M.list then M.list:Show() end
end

-- Runs a command on the letter; one that asks goes only with the second click.
local function Do(what, ask, fn)
	local x = Find()
	if not x or M.Running() then return O.Paint() end
	if ask and O.asked ~= what then
		O.asked = what
		return O.Paint()
	end
	O.asked, O.said = nil, nil
	fn(x)
	O.Paint()
end

local function First(i)
	for a = 1, SLOTS do if GetInboxItem(i, a) then return a end end
end

-- Take: gold first, then one item after the other, each when the server has answered the last.
local function TakeNext()
	local x = O.taking and Find()
	if not x then O.taking = nil return end
	if C_Mail and C_Mail.IsCommandPending and C_Mail.IsCommandPending() == true then return end
	if x.cod > 0 then O.taking = nil return end
	if x.money > 0 then return TakeInboxMoney(x.i) end
	local a = First(x.i)
	if not a then O.taking = nil return end
	if ns.FreeSlots and ns.FreeSlots() == 0 then
		O.taking, O.said = nil, L["Bags full. The rest stays in the mail."]
		return
	end
	TakeInboxItem(x.i, a)
end

function O.Take() Do("take", false, function() O.taking = true TakeNext() end) end

function O.Pay()
	local shown = O.shownCod
	Do("pay", true, function(x)
		if x.cod ~= shown then return end -- never another amount than the one on the button
		if (GetMoney() or 0) < x.cod then O.said = L["Not enough gold."] return end
		local a = First(x.i)
		if a then TakeInboxItem(x.i, a) end
	end)
end

function O.TakeOne(a)
	Do("one", false, function(x) if x.cod == 0 and GetInboxItem(x.i, a) then TakeInboxItem(x.i, a) end end)
end

function O.Reply()
	local o = O.letter
	if o and o.sender then
		O.Close()
		ns.MailSend.Reply(o.sender, o.subject or "")
	end
end

function O.Return() Do("return", true, function(x) ReturnInboxItem(x.i) end) end

function O.Delete()
	Do("delete", true, function(x)
		if x.money == 0 and x.cod == 0 and not First(x.i) then DeleteInboxItem(x.i) end
	end)
end

function O.Build()
	if O.panel then return end
	local C = ns.C
	local p = Kit.Panel(M.page, C.panel)
	p:SetAllPoints(M.list)
	p:SetFrameLevel(M.list:GetFrameLevel() + 20)
	p:EnableMouse(true)
	O.panel = p
	local back = ns.FlatButton(p, 70, 24)
	back:SetText(L["Back"])
	if ns.FitButton then ns.FitButton(back, 70) end
	back:SetPoint("TOPLEFT", 8, -8)
	back:SetScript("OnClick", O.Close)
	p.subject = Kit.Text(p, { template = "GameFontHighlight" })
	p.subject:SetPoint("LEFT", back, "RIGHT", 12, 7)
	p.subject:SetPoint("RIGHT", p, "RIGHT", -12, 0)
	p.from = Kit.Text(p, { color = C.muted })
	p.from:SetPoint("LEFT", back, "RIGHT", 12, -8)
	p.from:SetPoint("RIGHT", p, "RIGHT", -12, 0)

	p.buttons = {}
	for i, b in ipairs({ { "take", O.Take, "primary" }, { "reply", O.Reply }, { "ret", O.Return }, { "del", O.Delete } }) do
		local btn = ns.FlatButton(p, 142, 26, b[3])
		btn:SetPoint("BOTTOMLEFT", 8 + (i - 1) * 150, 8)
		btn:SetScript("OnClick", b[2])
		if ns.CentreText then ns.CentreText(btn) end
		p.buttons[b[1]] = btn
	end
	p.buttons.take:SetScript("OnClick", function() if O.shownCod > 0 then O.Pay() else O.Take() end end)

	p.gold = Kit.Text(p, { template = "GameFontHighlight" })
	p.gold:SetPoint("BOTTOMLEFT", 10, 42)
	p.items = {}
	for a = 1, SLOTS do
		local b = CreateFrame("Button", nil, p, "BackdropTemplate")
		b:SetSize(30, 30)
		b:SetPoint("BOTTOMLEFT", 10 + (a - 1) * 33, 62)
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetAllPoints()
		b.count = Kit.Text(b, { template = "NumberFontNormalSmall", justify = "RIGHT" })
		b.count:SetPoint("BOTTOMRIGHT", -1, 1)
		b:SetScript("OnClick", function(self) O.TakeOne(self.a) end)
		b:SetScript("OnEnter", function(self)
			local x = Find()
			if not x then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			pcall(GameTooltip.SetInboxItem, GameTooltip, x.i, self.a)
			if x.cod == 0 then GameTooltip:AddLine(L["Click: take it."], 0.8, 0.8, 0.8) end
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function() GameTooltip:Hide() end)
		ns.TipGone(b)
		p.items[a] = b
	end
	local scroll = CreateFrame("ScrollFrame", nil, p)
	scroll:SetPoint("TOPLEFT", 12, -44)
	scroll:SetPoint("BOTTOMRIGHT", -12, 98)
	local child = CreateFrame("Frame", nil, scroll)
	child:SetSize(M.W - 48, 10)
	scroll:SetScrollChild(child)
	p.text = Kit.Text(child, { template = "GameFontHighlight", wrap = true, width = M.W - 48 })
	p.text:SetPoint("TOPLEFT")
	scroll:EnableMouseWheel(true)
	scroll:SetScript("OnMouseWheel", function(self, delta)
		local most = math.max((p.text:GetStringHeight() or 0) - self:GetHeight(), 0)
		self:SetVerticalScroll(math.min(math.max(self:GetVerticalScroll() - delta * 24, 0), most))
	end)
	p.scroll = scroll
	p:Hide()
end

function O.Paint()
	if not (O.letter and O.panel) then return end
	local x = Find()
	if not x then return O.Close() end -- taken, deleted or returned: it is gone
	local o, p, b = O.letter, O.panel, O.panel.buttons
	-- the text comes from the server a moment after the first look
	o.text = Text(x.i) or o.text
	Kit.Fit(p.subject, x.subject or "?")
	Kit.Fit(p.from, L["From %s"]:format(x.sender or "?") .. " · " .. L["%d days left"]:format(math.max(floor((x.ends - time()) / 86400), 0)))
	p.text:SetText(o.text and o.text ~= "" and o.text or "–")
	local any = x.money > 0
	for a = 1, SLOTS do
		local _, id, icon, count = GetInboxItem(x.i, a)
		local s = p.items[a]
		s.a = a
		s:SetShown(id ~= nil)
		if id then
			any = true
			s.icon:SetTexture(icon)
			count = Clean(count) or 1
			s.count:SetText(count > 1 and count or "")
		end
	end
	O.shownCod = x.cod
	p.gold:SetText(O.said or x.cod > 0 and L["C.O.D."] .. ": " .. ns.Money(x.cod) or x.money > 0 and L["Gold"] .. ": " .. ns.Money(x.money) or "")
	local coins = ns.MailSend.Coins
	b.take:SetShown(any)
	b.take:SetText(x.cod > 0 and (O.asked == "pay" and L["Really pay %s?"] or L["Pay %s"]):format(coins(x.cod)) or L["Take all"])
	b.reply:SetText(L["Reply"])
	b.reply:SetShown(x.canReply)
	b.ret:SetText(O.asked == "return" and L["Really return?"] or L["Return"])
	b.ret:SetShown(any and x.canReply and not x.returned)
	b.del:SetText(O.asked == "delete" and L["Really delete?"] or L["Delete"])
	b.del:SetShown(not any)
	-- the buttons there are, side by side in the middle
	local shown = {}
	for _, key in ipairs({ "take", "reply", "ret", "del" }) do
		b[key]:SetEnabled(not M.Running())
		if b[key]:IsShown() then shown[#shown + 1] = b[key] end
	end
	for i, btn in ipairs(shown) do
		btn:ClearAllPoints()
		btn:SetPoint("BOTTOM", p, "BOTTOM", (i - (#shown + 1) / 2) * 150, 8)
	end
end

-- The inbox changed or a command was answered (Mailbox.lua).
function O.Update(failed)
	if not O.letter then return end
	if failed then O.taking = nil end
	if O.taking then TakeNext() end
	O.Paint()
end
