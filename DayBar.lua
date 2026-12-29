-- VendorFloor: the bar for the day (2.1; Ben, Dec 28, sketch VF-BigFinds-Tagesknopf): Mail, Vendor, Post,
-- Snipe at the bottom of the window, on every side, with one button for the next step. The button only leads
-- there (Sell with its top row selected, or Snipe and starts it); buying and posting stay a click on the gold
-- button. Nothing to post and sniping runs: the bar goes and the list has its room back.
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.

local _, ns = ...
local ceil, max = math.ceil, math.max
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

-- What is left of each step, and whether sniping runs. waiting: units bought this session and not seen in the
-- mailbox since (Trade.lua); the game only tells that there is new mail, not what.
function B.State()
	local s = {
		mail = ns.mailWaiting or 0,
		newMail = HasNewMail ~= nil and HasNewMail() == true,
		vendor = ns.SellableUnits and ns.SellableUnits() or 0,
		post = ns.SellTodo and ns.SellTodo() or 0,
		finds = ns.SnipeCount(),
		sniping = ns.Snipe ~= nil and ns.Snipe.Running(),
	}
	s.next = s.post > 0 and "post" or not s.sniping and "snipe" or nil
	-- without Sell, "start sniping" alone on the Snipe page: the page has that button itself
	if s.next == "snipe" and not ns.FeatureOn("sell") and ns.ShownSide() == "buy" then s.next = nil end
	return s
end

-- The next step, from anywhere at the auction house.
function B.Go()
	local step = B.state and B.state.next
	if step == "post" then
		if ns.SetSellPage then ns.SetSellPage("sell") end
		if ns.Side() ~= "sell" then ns.SetSide("sell") end
		if ns.SellTop then ns.SellTop() end
	elseif step == "snipe" then
		if ns.ShownSide() ~= "buy" then ns.SetSide("buy") end
		if ns.Snipe and not ns.Snipe.Running() then ns.Snipe.Start() end
	end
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
		B.Update()
	end)
end

function B.Paint()
	local bar, s, C = B.bar, B.state, ns.C
	local go = bar.go
	go:SetText(s.next == "post" and (s.post == 1 and L["Next: post 1 item"] or L["Next: post %d items"]:format(s.post)) or L["Next: start sniping"])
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
function B.Update()
	local bar, f = B.bar, B.window
	if not (bar and db and f:IsShown()) then return end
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

-- What stands under each step: state ("done", "now", nil) and text.
function B.MerchantSteps(units, sold)
	local mail, got, post = ns.mailWaiting or 0, ns.mailGot or 0, ns.SellTodo and ns.SellTodo() or 0
	local waiting = mail > 0 or HasNewMail ~= nil and HasNewMail() == true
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
	p.go:SetPoint("BOTTOM", 0, 34)
	p.go:SetScript("OnClick", sell)
	Kit.Tip(p.go, "VendorFloor", L["Sells the items VendorFloor bought, at most as many as it bought."])
	p.foot = Kit.Text(p, { color = C.muted, justify = "CENTER", width = MW - 24 })
	p.foot:SetPoint("BOTTOM", 0, 13)

	function p:Update(units, sold)
		self:SetShown(self.on and (units > 0 or sold > 0) or false)
		if not self:IsShown() then return end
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
		self.go:SetText(units == 0 and L["All sold"] or units == 1 and L["Sell 1 item"] or L["Sell %d items"]:format(units))
		self.go:SetEnabled(units > 0)
		Kit.Fit(self.foot, foot)
	end
	return p
end
