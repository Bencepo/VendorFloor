-- VendorFloor: the bar for the day (2.1; Ben, Dec 28, sketch VF-BigFinds-Tagesknopf): Mail, Vendor, Post,
-- Snipe at the bottom of the Snipe page while something is left to post, with a button that leads to Sell and
-- its top row. Nowhere else (Ben, Dec 29: it came and went under Your auctions), and off for good in the settings
-- (Features). Posting stays a click on the gold button.
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.

local _, ns = ...
local ceil, floor, max, min = math.ceil, math.floor, math.max, math.min
local L = ns.L
local Kit = ns.Kit
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)

local B = {}
ns.DayBar = B
B.H = 34
B.ROOM = 42 -- what the window's body gives up for it
B.EVERY = 0.5 -- seconds between two looks
B.STEPS = {
	{ key = "mail", label = L["Mail"], icon = "bag" },
	{ key = "vendor", label = L["Vendor"], icon = "coin" },
	{ key = "post", label = L["Post"], icon = "gavel" },
	{ key = "snipe", label = L["Snipe"] },
}

-- Sell, its first page, the top row: where posting starts (the bar's button, Today's Post).
function ns.GoPost()
	ns.SetSellPage("sell")
	if ns.Side() ~= "sell" then ns.SetSide("sell") end
	ns.SellTop()
end

-- New mail waiting, as far as the game tells.
function ns.NewMail() return HasNewMail ~= nil and HasNewMail() == true end

-- What is left of each step. waiting: units bought this session and not seen in the
-- mailbox since (Trade.lua); the game only tells that there is new mail, not what.
function B.State()
	local s = {
		mail = ns.mailWaiting or 0,
		newMail = ns.NewMail(),
		vendor = 0,
		post = ns.SellTodo(),
		finds = ns.SnipeCount(),
	}
	s.next = s.post > 0 and ns.ShownSide() == "buy" and ns.FeatureOn("day") and "post" or nil
	-- a walk through every bag slot: only for the bar's text, which shows only with a next step
	if s.next then s.vendor = ns.SellableUnits() end
	return s
end

-- To the next step.
function B.Go()
	if B.state and B.state.next == "post" then ns.GoPost() end
	B.Update()
end

local function StepText(s, key)
	if key == "mail" then
		if s.mail > 0 then return L["%d bought"]:format(s.mail) end
		return s.newMail and L["new mail"] or nil
	elseif key == "vendor" then
		return s.vendor > 0 and L["%d to sell"]:format(s.vendor) or nil
	elseif key == "post" then
		return s.post > 0 and L["%d to post"]:format(s.post) or nil
	end
	return s.finds == 1 and L["1 find"] or s.finds > 0 and L["%d finds"]:format(s.finds) or ""
end

local TIPS = {
	mail = L["At the mailbox: collect what you bought and what sold."],
	vendor = L["At a merchant: sell what you bought below the vendor price."],
	post = L["On Sell: post what is worth it, one click each."],
	snipe = L["On Snipe: look for the next finds."],
}

function B.Build(f)
	if B.bar or not f.modern then return end
	local C = ns.C
	local bar = Kit.Panel(f, C.panel)
	bar:SetPoint("BOTTOMLEFT", 12, 11)
	bar:SetPoint("BOTTOMRIGHT", -12, 11)
	bar:SetHeight(B.H)
	bar:SetFrameLevel(f.body:GetFrameLevel() + 45)
	bar:Hide()
	B.bar, B.window = bar, f
	local art = f.art or "Interface\\AddOns\\VendorFloor\\Libs\\BencepoUI\\art\\"
	bar.steps = {}
	for i, step in ipairs(B.STEPS) do
		local w = CreateFrame("Frame", nil, bar)
		w:SetHeight(B.H)
		w:EnableMouse(true)
		w.icon = w:CreateTexture(nil, "ARTWORK")
		w.icon:SetSize(14, 14)
		w.icon:SetPoint("LEFT")
		w.file = step.key == "snipe" and ns.SNIPE_ICON or art .. step.icon
		w.label = Kit.Text(w, { template = "GameFontHighlight" })
		w.label:SetPoint("LEFT", w.icon, "RIGHT", 6, 0)
		w.label:SetText(step.label)
		w.sub = Kit.Text(w, { color = C.muted })
		w.sub:SetPoint("LEFT", w.label, "RIGHT", 6, 0)
		w.arrow = bar:CreateTexture(nil, "ARTWORK")
		w.arrow:SetTexture(art .. "chevron_right")
		w.arrow:SetSize(9, 9)
		w.arrow:SetVertexColor(C.muted[1], C.muted[2], C.muted[3], 0.7)
		w.arrow:SetPoint("LEFT", w, "RIGHT", 7, 0)
		w.arrow:SetShown(i < #B.STEPS)
		Kit.Tip(w, step.label, TIPS[step.key])
		bar.steps[i] = w
	end
	local go = ns.FlatButton(bar, 120, 24)
	go:SetPoint("RIGHT", -5, 0)
	go:SetOn(true)
	go:SetScript("OnClick", B.Go)
	Kit.Tip(go, L["Next step"], L["Takes you there. Posting and buying stay your click on the gold button."])
	bar.go = go
	local wait = 0
	local clock = CreateFrame("Frame", nil, f) -- the bar itself may be hidden
	clock:SetScript("OnUpdate", function(_, passed)
		wait = wait + passed
		if wait < B.EVERY then return end
		wait = 0
		ns.Timed("day bar", B.Update)
	end)
end

function B.Paint()
	local bar, s, C = B.bar, B.state, ns.C
	local go = bar.go
	go:SetText(s.post == 1 and L["Next: post 1 item"] or L["Next: post %d items"]:format(s.post))
	go:SetWidth(ceil((go:GetFontString():GetStringWidth() or 0) + 26))
	-- narrow window: without the numbers behind the steps
	local function Lay(short)
		local x = 12
		for i, w in ipairs(bar.steps) do
			local key = B.STEPS[i].key
			local shown = key ~= "post" or ns.FeatureOn("sell")
			w:SetShown(shown)
			w.arrow:SetShown(shown and i < #B.STEPS)
			local text = StepText(s, key)
			local done, now = text == nil, key == s.next
			local c = done and Kit.GREEN or now and C.gold or C.muted
			w.icon:SetTexture(done and "Interface\\Buttons\\UI-CheckBox-Check" or w.file)
			w.icon:SetSize(done and 18 or 14, done and 18 or 14)
			if w.icon.SetDesaturated then w.icon:SetDesaturated(done) end
			w.icon:SetVertexColor(c[1], c[2], c[3], 1)
			Kit.Color(w.label, now and C.text or C.muted)
			w.sub:SetText(not short and text or "")
			local sub = w.sub:GetStringWidth() or 0
			w:SetWidth(ceil(20 + (w.label:GetStringWidth() or 0) + (sub > 0 and sub + 6 or 0)))
			w:ClearAllPoints()
			w:SetPoint("LEFT", x, 0)
			if shown then x = x + w:GetWidth() + 23 end
		end
		return x
	end
	local room = max((bar:GetWidth() or 0) - go:GetWidth() - 5, 0)
	if Lay(false) > room then Lay(true) end
end

-- Reads the steps and shows, paints or hides the bar. The window's body makes room for it.
-- While a snipe round runs the bar keeps what it says for a few seconds: reading the bags and your auctions for it is
-- work the round should have to itself (Ben, Jan 2).
B.REST = 10
local function Resting()
	return db.loop and B.on ~= nil and (ns.scan.active or ns.queue[1] ~= nil or ns.buy.purpose == "check")
		and GetTime() - (B.readAt or -B.REST) < B.REST and B.state ~= nil and B.state.finds == ns.SnipeCount()
end

function B.Update()
	local bar, f = B.bar, B.window
	if not (bar and db and f:IsShown()) or Resting() and B.side == db.tab then return end
	B.readAt, B.side = GetTime(), db.tab
	local on = false
	if ns.ahOpen and f.embedded ~= false then
		B.state = B.State()
		on = B.state.next ~= nil
	end
	if on then B.Paint() end
	if on == B.on then return end
	B.on = on
	bar:SetShown(on)
	ns.PlaceBody()
	if ns.LayoutRows then ns.LayoutRows() end
	ns.RefreshWindow()
end

function B.Room() return B.on and B.ROOM or 0 end

---------------------------------------------------------------------------
-- At a merchant (sketch VF-BigFinds-Tagesknopf, part 2): the same steps next to the merchant's window, with
-- the button that sells what VendorFloor bought. It replaces "Sell purchases" and shows only while there is
-- something to sell or something was sold on this visit.
---------------------------------------------------------------------------

local MW, MH, RING = 252, 148, 28
local KEPT, KEPT_H = 5, 34 -- rows of what brings more elsewhere (Better.lua), the rest in one line

-- What stands under each step: state ("done", "now", nil) and text.
function B.MerchantSteps(units, sold)
	local mail, got, post = ns.mailWaiting or 0, ns.mailGot or 0, ns.SellTodo()
	local waiting = mail > 0 or ns.NewMail()
	return {
		mail = { state = not waiting and "done" or nil,
			text = mail > 0 and L["%d bought"]:format(mail) or waiting and L["new mail"] or got > 0 and L["%d collected"]:format(got) or L["done"] },
		vendor = { state = units > 0 and "now" or "done", text = units > 0 and L["%d to sell"]:format(units) or L["%d sold"]:format(sold) },
		post = { text = post > 0 and L["%d to post"]:format(post) or "–" },
		snipe = { text = L["ready"] },
	}, post == 0 and waiting and L["Then: the mailbox"] or L["Then: the auction house"]
end

-- parent: the merchant's window; sell: what the click does.
function B.Merchant(parent, sell)
	local C = ns.C
	local p = Kit.Panel(parent, C.panel)
	ns.Flat(p, C.panel, C.gold)
	p:SetSize(MW, MH)
	p:SetPoint("TOPLEFT", parent, "TOPRIGHT", 6, 0)
	p:EnableMouse(true)
	p:Hide()
	local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
	local art = UI and UI.Art and UI:Art("VendorFloor") or "Interface\\AddOns\\VendorFloor\\Libs\\BencepoUI\\art\\"
	p.steps = {}
	for i, step in ipairs(B.STEPS) do
		local w = CreateFrame("Frame", nil, p)
		w:SetHeight(64)
		w:EnableMouse(true)
		w.ring = w:CreateTexture(nil, "ARTWORK")
		w.ring:SetTexture(art .. "ring")
		w.ring:SetSize(RING, RING)
		w.ring:SetPoint("TOP")
		w.icon = w:CreateTexture(nil, "OVERLAY")
		w.icon:SetPoint("CENTER", w.ring)
		w.file = step.key == "snipe" and ns.SNIPE_ICON or art .. step.icon
		w.label = Kit.Text(w, { template = "GameFontHighlight", justify = "CENTER" })
		w.label:SetPoint("TOP", w.ring, "BOTTOM", 0, -4)
		w.sub = Kit.Text(w, { color = C.muted, justify = "CENTER" })
		w.sub:SetPoint("TOP", w.label, "BOTTOM", 0, -3)
		Kit.Tip(w, step.label, TIPS[step.key])
		p.steps[i] = w
	end
	p.go = ns.GoldButton(ns.FlatButton(p, MW - 24, 28, "primary"))
	p.go:SetPoint("TOP", 0, 62 - MH)
	p.go:SetScript("OnClick", sell)
	Kit.Tip(p.go, "VendorFloor", L["Sells the items VendorFloor bought, at most as many as it bought."])
	p.foot = Kit.Text(p, { color = C.muted, justify = "CENTER", width = MW - 24 })
	p.foot:SetPoint("TOP", 0, 25 - MH)
	-- what brings clearly more than here stays in the bags (Ben, Dec 29): the way, how much more, x = sell it here
	p.keptTitle = Kit.Text(p, { color = C.gold, width = MW - 24 })
	p.keptTitle:SetPoint("TOPLEFT", 12, -MH)
	p.keptMore = Kit.Text(p, { color = C.muted, width = MW - 24 })
	p.kept = {}
	for i = 1, KEPT do
		local r = CreateFrame("Frame", nil, p)
		r:SetSize(MW - 24, KEPT_H)
		r:SetPoint("TOPLEFT", 12, -(MH + 18 + (i - 1) * KEPT_H))
		r:EnableMouse(true)
		r.T, r.art = false, false -- Kit.IconButton lends it the theme
		r.icon = r:CreateTexture(nil, "ARTWORK")
		r.icon:SetSize(16, 16)
		r.icon:SetPoint("LEFT")
		r.icon:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)
		r.x = Kit.IconButton(r, "close", L["Sell here"], L["Sell it to a merchant all the same."], function()
			if not r.e then return end
			ns.Better.Give(r.e.id, r.e.link)
			ns.UpdateTradeButtons()
			if ns.UpdateBasket then ns.UpdateBasket() end
		end, 18)
		r.x:SetPoint("RIGHT")
		r.sum = Kit.Text(r, { justify = "RIGHT" })
		r.sum:SetPoint("RIGHT", r.x, "LEFT", -6, 0)
		r.name = Kit.Text(r, { template = "GameFontHighlight" })
		r.name:SetPoint("TOPLEFT", 24, -3)
		r.way = Kit.Text(r, { color = C.muted })
		r.way:SetPoint("BOTTOMLEFT", 24, 3)
		r:SetScript("OnEnter", function(self)
			if not (self.e and self.e.link) then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetHyperlink(self.e.link)
			GameTooltip:Show()
		end)
		r:SetScript("OnLeave", function() GameTooltip:Hide() end)
		ns.TipGone(r)
		p.kept[i] = r
	end

	local function PaintKept(kept)
		local n, units = #kept, 0
		for _, e in ipairs(kept) do units = units + e.n end
		p.keptTitle:SetShown(n > 0)
		if n > 0 then Kit.Fit(p.keptTitle, L["%d kept: worth more elsewhere"]:format(units)) end
		for i, r in ipairs(p.kept) do
			local e = kept[i]
			r.e = e
			r:SetShown(e ~= nil)
			if e then
				r.icon:SetTexture(art .. (e.way.kind == "de" and "sparkle" or "gavel"))
				r.sum:SetText("+" .. Kit.Money(e.way.more * e.n))
				local room = max(MW - 24 - 24 - 18 - 12 - (r.sum:GetStringWidth() or 0), 60)
				r.name:SetWidth(room)
				r.way:SetWidth(room)
				Kit.Fit(r.name, ns.ColouredName(e.link, nil, e.id) .. (e.n > 1 and " ×" .. e.n or ""))
				Kit.Fit(r.way, e.way.kind == "de" and L["Disenchant"] or L["Auction house, about %d h"]:format(max(floor(e.way.hours + 0.5), 1)))
			end
		end
		local rows, rest = min(n, KEPT), n - KEPT
		p.keptMore:SetShown(rest > 0)
		if rest > 0 then
			p.keptMore:ClearAllPoints()
			p.keptMore:SetPoint("TOPLEFT", 12, -(MH + 20 + rows * KEPT_H))
			Kit.Fit(p.keptMore, L["%d more follow"]:format(rest))
		end
		p:SetHeight(n == 0 and MH or MH + 18 + rows * KEPT_H + (rest > 0 and 20 or 0) + 8)
	end

	function p:Update(units, sold, kept)
		kept = kept or {}
		self:SetShown(self.on and (units > 0 or sold > 0 or kept[1] ~= nil) or false)
		if not self:IsShown() then return end
		PaintKept(kept)
		local steps, foot = B.MerchantSteps(units, sold)
		local n = ns.FeatureOn("sell") and 4 or 3
		local wide, x = (MW - 16) / n, 8
		for i, w in ipairs(self.steps) do
			local key = B.STEPS[i].key
			local shown = key ~= "post" or n == 4
			w:SetShown(shown)
			if shown then
				local s = steps[key]
				local done, now = s.state == "done", s.state == "now"
				local c = done and Kit.GREEN or now and C.gold or C.muted
				w:SetWidth(wide)
				w:ClearAllPoints()
				w:SetPoint("TOPLEFT", x, -12)
				x = x + wide
				w.ring:SetVertexColor(c[1], c[2], c[3], 1)
				w.icon:SetTexture(done and "Interface\\Buttons\\UI-CheckBox-Check" or w.file)
				w.icon:SetSize(done and 20 or 14, done and 20 or 14)
				if w.icon.SetDesaturated then w.icon:SetDesaturated(done) end
				w.icon:SetVertexColor(c[1], c[2], c[3], 1)
				w.label:SetWidth(wide - 2)
				w.sub:SetWidth(wide - 2)
				Kit.Color(w.label, (done or now) and C.text or C.muted)
				Kit.Fit(w.label, B.STEPS[i].label)
				Kit.Fit(w.sub, s.text)
			end
		end
		self.go:SetText(units == 0 and (sold > 0 and L["All sold"] or L["Nothing to sell."]) or units == 1 and L["Sell 1 item"] or L["Sell %d items"]:format(units))
		self.go:SetEnabled(units > 0)
		Kit.Fit(self.foot, foot)
	end
	return p
end
