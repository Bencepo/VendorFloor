-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Sell > Your auctions: the summary bar above the list (round 8, Ben's sketch, option B). On sale:
-- every open auction at your price times its quantity. In the mail: auctions that sold, their gold
-- still on its way (after the auction house's 5 % cut, the mail takes about an hour). Total: both.
-- Under it a bar (gold: on sale, green: in the mail) and two hint lines. Hovering an amount lists
-- the items behind it. Read from your owned auctions (Auctions.lua own.rows and own.sold).

local _, ns = ...
local floor, max, min = math.floor, math.max, math.min
local tsort = table.sort
local L = ns.L or setmetatable({}, { __index = function(_, key) return key end })

local CUT = 0.95          -- what a sale brings after the auction house's cut
local MAIL_DELAY = 3600   -- a sale's gold arrives about an hour later
local EXPIRE_SOON = 3600  -- "expire within 1 h"
local GREEN = { 0.42, 0.77, 0.55 }

local function Now() return time and time() or 0 end

---------------------------------------------------------------------------
-- In the mail (round 9, Ben: 258 g in the mail with 5 g on sale): a sale counts only from the sale
-- until its mail arrives (sale + 1 h) or is found in the mailbox, whichever comes first. The game
-- keeps sold auctions in the owned list after their mail arrived; those came back on every visit
-- of the auction house as new sales.
---------------------------------------------------------------------------

local KEEP = 4 * 86400 -- records of sales are kept this long (db.ownSold): Sales.lua books one without a mail after a day

local function Records()
	local db = ns.db
	if not db then return nil end
	if type(db.ownSold) ~= "table" then db.ownSold = {} end
	return db.ownSold
end

-- The gold of one sold auction before the cut. buyout of a commodity is the whole sale on WoW
-- Forever; ref, the price per unit it had on sale, tells a client that gives the unit price apart.
function ns.SoldAmount(buyout, qty, commodity, ref)
	if not buyout or buyout <= 0 then return 0 end
	qty = max(qty or 1, 1)
	if not commodity or qty == 1 then return buyout end
	if ref and ref > 0 then
		local asUnit = math.abs(buyout - ref) / ref
		local asTotal = math.abs(buyout / qty - ref) / ref
		if asTotal < asUnit then return buyout end
	end
	if ref and ref > 0 then return buyout * qty end
	return buyout
end

-- Records a sold auction of the owned list: when it sold (from its mail countdown, else when it was
-- first seen) and whether its mail arrived. Returns false when it no longer counts.
function ns.SoldRecord(x, now)
	now = now or Now()
	local recs = Records()
	for id, r in pairs(recs or {}) do
		if type(r) ~= "table" or not r.at or now - r.at > KEEP then recs[id] = nil end
	end
	local r = recs and recs[x.auctionID]
	if x.left == 0 then
		-- the game says the mail went out: nothing on its way any more
		if recs then
			recs[x.auctionID] = { at = r and r.at or now - MAIL_DELAY, name = x.name, qty = x.qty, done = true, mail = r and r.mail }
		end
		return false
	end
	local at
	if x.left and x.left > 0 then at = now + x.left - MAIL_DELAY end
	at = at or (r and r.at) or x.seen or now
	if r and r.at and r.at < at then at = r.at end
	if recs then
		r = r or {}
		r.at, r.name, r.qty = at, x.name, x.qty
		r.id, r.link, r.amount, r.char = x.id, x.link, x.amount, ns.CharKey and ns.CharKey() or nil
		recs[x.auctionID] = r
	end
	x.soldAt = at
	if r and r.done then return false end
	return now < at + MAIL_DELAY
end

-- This character's sales whose gold is still on its way and that are not in listed (by auction ID): the
-- game's list does not keep every one. listed: { [auction ID] = units sold }. A part of a stack ("ID:units
-- before") goes when the list shows as many units sold as there were before it: then they are in there.
function ns.SoldKept(listed, now)
	now = now or Now()
	local out, me = {}, ns.CharKey and ns.CharKey() or nil
	for id, r in pairs(ns.db and type(ns.db.ownSold) == "table" and ns.db.ownSold or {}) do
		if type(r) == "table" and r.at and r.amount and r.char == me and not r.done and now < r.at + MAIL_DELAY then
			local whole, before = tostring(id):match("^(%d+):?(%d*)")
			local units = listed and listed[tonumber(whole)]
			if not units or tonumber(before) and units < tonumber(before) then
				out[#out + 1] = { auctionID = id, id = r.id, qty = r.qty, amount = r.amount, link = r.link, name = r.name, seen = r.at, soldAt = r.at }
			end
		end
	end
	tsort(out, function(a, b) return a.soldAt < b.soldAt end)
	return out
end

-- When a sold auction's mail arrives (epoch), or nil when it no longer counts.
function ns.SoldDue(x, now)
	now = now or Now()
	if x.done then return nil end
	local recs = ns.db and type(ns.db.ownSold) == "table" and ns.db.ownSold
	local r = recs and x.auctionID and recs[x.auctionID]
	if r and r.done then return nil end
	local due
	if x.soldAt then
		due = x.soldAt + MAIL_DELAY
	elseif x.left and x.left > 0 then
		due = now + x.left
	elseif x.left == 0 then
		return nil
	else
		due = (x.seen or now) + MAIL_DELAY
	end
	if now >= due then return nil end
	return due
end

-- The mailbox: an auction-sold mail ("seller" invoice) that arrived after a sale is that sale's
-- gold: the sale is done. Matched by item name, the same quantity first, the oldest sale first. A
-- mail counts for one sale only, however often the inbox is read (record.mail: when it arrived).
-- inbox: a list of { name, count, arrived } (for the tests), else read from the game.
function ns.SoldFromMail(inbox, now)
	now = now or Now()
	local recs = Records()
	if not recs then return 0 end
	if not inbox then
		inbox = {}
		local num = GetInboxNumItems and GetInboxNumItems() or 0
		for i = 1, num do
			local kind, itemName, count
			if GetInboxInvoiceInfo then kind, itemName, _, _, _, _, _, _, _, count = GetInboxInvoiceInfo(i) end
			if kind == "seller" and type(itemName) == "string" then
				local daysLeft = GetInboxHeaderInfo and select(7, GetInboxHeaderInfo(i))
				local arrived = type(daysLeft) == "number" and now - max(30 - daysLeft, 0) * 86400 or now
				inbox[#inbox + 1] = { name = itemName, count = tonumber(count), arrived = arrived }
			end
		end
	end
	local used, marked = {}, 0
	-- the mails of earlier reads, still in the inbox: their sales are done already
	local counted = {}
	for i, m in ipairs(inbox) do
		for id, r in pairs(recs) do
			if not used[id] and r.done and r.mail and r.name == m.name and m.arrived and math.abs(r.mail - m.arrived) < 120 then
				used[id], counted[i] = true, true
				break
			end
		end
	end
	for i, m in ipairs(inbox) do
		local best, bestID
		for id, r in pairs(not counted[i] and recs or {}) do
			if not r.done and not used[id] and r.name == m.name and r.at and r.at <= (m.arrived or now) + 60 then
				local better = not best
					or ((r.qty == m.count) and best.qty ~= m.count)
					or (((r.qty == m.count) == (best.qty == m.count)) and r.at < best.at)
				if better then best, bestID = r, id end
			end
		end
		if best then
			best.done, best.mail, used[bestID] = true, m.arrived, true
			marked = marked + 1
		end
	end
	for _, x in ipairs(ns.own and ns.own.sold or {}) do
		local r = recs[x.auctionID]
		if r and r.done then x.done = true end
	end
	return marked
end

-- The sums of the summary bar: sale, mail, total (copper), saleN (auctions), expiring (within 1 h),
-- mailN (sales), mailIn (seconds until the next mail, or nil), saleItems and mailItems
-- ({ text, amount }, the largest first).
function ns.OwnSums(own)
	own = own or ns.own or {}
	local out = { sale = 0, mail = 0, saleN = 0, expiring = 0, mailN = 0, saleItems = {}, mailItems = {} }
	for _, r in ipairs(own.rows or {}) do
		local amount = (r.unit or 0) * (r.qty or 1)
		out.sale = out.sale + amount
		out.saleN = out.saleN + 1
		local s = r.timeLeftSeconds
		if (s and s > 0 and s <= EXPIRE_SOON) or (not (s and s > 0) and r.timeLeft == 0) then out.expiring = out.expiring + 1 end
		out.saleItems[#out.saleItems + 1] = { text = ("%s ×%d"):format(r.link or r.name or "?", r.qty or 1), amount = amount }
	end
	local now = Now()
	for _, x in ipairs(own.sold or {}) do
		local due = ns.SoldDue(x, now)
		if due then
			local amount = floor((x.amount or 0) * CUT + 0.5)
			out.mail = out.mail + amount
			out.mailN = out.mailN + 1
			local left = max(due - now, 0)
			out.mailIn = out.mailIn and min(out.mailIn, left) or left
			out.mailItems[#out.mailItems + 1] = { text = ("%s ×%d"):format(x.link or x.name or "?", x.qty or 1), amount = amount }
		end
	end
	out.total = out.sale + out.mail
	local function big(a, b) return a.amount > b.amount end
	tsort(out.saleItems, big)
	tsort(out.mailItems, big)
	return out
end

local function Minutes(s)
	if not s then return "–" end
	if s < 60 then return L["< 1 min"] end
	return L["%d min"]:format(floor(s / 60 + 0.5))
end

local bar -- the frame, built on first use

local function ItemsTip(owner, title, note, items)
	GameTooltip:SetOwner(owner, "ANCHOR_BOTTOM")
	GameTooltip:AddLine(title, 1, 1, 1)
	GameTooltip:AddLine(note, 0.7, 0.7, 0.7, true)
	for i, it in ipairs(items or {}) do
		if i > 15 then
			GameTooltip:AddLine(L["+%d more"]:format(#items - 15), 0.7, 0.7, 0.7)
			break
		end
		GameTooltip:AddDoubleLine(it.text, ns.Money(it.amount), 1, 1, 1, 1, 1, 1)
	end
	if not (items and items[1]) then GameTooltip:AddLine(L["None."], 0.7, 0.7, 0.7) end
	GameTooltip:Show()
end

local function Build()
	local f = ns.ui
	local body = f and f.body
	if not body then return nil end
	local C = ns.C
	bar = CreateFrame("Frame", nil, body)
	bar:SetPoint("TOPLEFT", body, "TOPLEFT", 16, -39)
	bar:SetPoint("TOPRIGHT", body, "TOPRIGHT", -16, -39)
	bar:SetHeight(62)
	bar.parts = {}
	-- three amounts, each in the middle of its third (Ben, Dec 30; before: left, middle, right edge)
	local defs = {
		{ key = "sale", label = L["ON SALE"], third = -1 },
		{ key = "mail", label = L["IN THE MAIL"], third = 0 },
		{ key = "total", label = L["TOTAL"], third = 1 },
	}
	for _, d in ipairs(defs) do
		local hit = CreateFrame("Frame", nil, bar)
		hit:SetHeight(26)
		hit.third = d.third
		local label = hit:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		label:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
		label:SetText(d.label)
		label:SetPoint("LEFT", hit, "LEFT", 0, 0)
		local amount = hit:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
		local font, _, flags = amount:GetFont()
		if font then amount:SetFont(font, 17, flags) end
		amount:SetPoint("LEFT", label, "RIGHT", 8, 0)
		amount:SetWordWrap(false)
		hit:EnableMouse(true)
		hit.label, hit.amount, hit.key = label, amount, d.key
		hit:SetScript("OnLeave", function(self) if GameTooltip:GetOwner() == self then GameTooltip:Hide() end end)
		bar.parts[d.key] = hit
	end
	bar.parts.sale:SetScript("OnEnter", function(self)
		ItemsTip(self, L["On sale"], L["Your open auctions at your price × quantity, if all sell (before the 5% cut)."], bar.sums and bar.sums.saleItems)
	end)
	bar.parts.mail:SetScript("OnEnter", function(self)
		ItemsTip(self, L["In the mail"], L["Auctions that sold: their gold is on its way (after the 5% cut, about an hour after the sale)."], bar.sums and bar.sums.mailItems)
	end)
	bar.parts.total:SetScript("OnEnter", function(self)
		local s = bar.sums or {}
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine(L["Total"], 1, 1, 1)
		GameTooltip:AddDoubleLine(L["On sale"], ns.Money(s.sale or 0), 0.8, 0.8, 0.8, 1, 1, 1)
		GameTooltip:AddDoubleLine(L["In the mail"], ns.Money(s.mail or 0), 0.8, 0.8, 0.8, 1, 1, 1)
		GameTooltip:Show()
	end)
	-- the bar: gold for on sale, green for in the mail, in proportion
	local track = bar:CreateTexture(nil, "BACKGROUND")
	track:SetColorTexture(C.well[1], C.well[2], C.well[3], 1)
	track:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, -32)
	track:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 0, -32)
	track:SetHeight(8)
	local gold = bar:CreateTexture(nil, "ARTWORK")
	gold:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 1)
	gold:SetPoint("TOPLEFT", track, "TOPLEFT")
	gold:SetHeight(8)
	local green = bar:CreateTexture(nil, "ARTWORK")
	green:SetColorTexture(GREEN[1], GREEN[2], GREEN[3], 1)
	green:SetPoint("TOPLEFT", gold, "TOPRIGHT")
	green:SetHeight(8)
	bar.track, bar.gold, bar.green = track, gold, green
	local left = bar:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	left:SetJustifyH("CENTER")
	local right = bar:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	right:SetJustifyH("CENTER")
	for _, fs in ipairs({ left, right }) do fs:SetTextColor(C.muted[1], C.muted[2], C.muted[3]) end
	bar.left, bar.right = left, right
	bar:SetScript("OnSizeChanged", function() ns.RefreshOwnSummary() end)
	return bar
end

function ns.RefreshOwnSummary()
	if not (bar and bar:IsShown()) then return end
	local s = ns.OwnSums()
	bar.sums = s
	for key, hit in pairs(bar.parts) do
		hit.amount:SetText(ns.Money(s[key] or 0))
		hit:SetWidth(math.ceil(hit.label:GetStringWidth() + 8 + hit.amount:GetStringWidth()))
	end
	local w = bar.track:GetWidth() or 0
	local third = w / 3
	for _, hit in pairs(bar.parts) do
		hit:ClearAllPoints()
		hit:SetPoint("CENTER", bar, "TOP", floor(hit.third * third + 0.5), -16) -- midway between the tabs' line and the bar
	end
	-- each hint under the amount it belongs to: on sale, in the mail
	bar.left:ClearAllPoints()
	bar.left:SetPoint("TOP", bar.track, "BOTTOM", floor(0.5 - third), -6)
	bar.right:ClearAllPoints()
	bar.right:SetPoint("TOP", bar.track, "BOTTOM", 0, -6)
	local total = s.total or 0
	local gw = total > 0 and w * s.sale / total or 0
	local mw = total > 0 and w * s.mail / total or 0
	bar.gold:SetWidth(max(gw, 0.01))
	bar.gold:SetShown(gw >= 1)
	bar.green:SetWidth(max(mw, 0.01))
	bar.green:SetShown(mw >= 1)
	-- a third of the width each, never cut (the font gets smaller only when the room is too small)
	bar.left:SetWidth(max(floor(third) - 12, 40))
	bar.right:SetWidth(max(floor(third) - 12, 40))
	ns.FitLine(bar.left, L["%d auctions · %d expire within 1 h"]:format(s.saleN, s.expiring))
	ns.FitLine(bar.right, s.mailN > 0 and L["%d sold · mail in %s"]:format(s.mailN, Minutes(s.mailIn)) or L["nothing sold right now"])
end

-- Shown on Sell > Your auctions only (UI.lua ns.Refresh).
function ns.ShowOwnSummary(on)
	if on and not bar then Build() end
	if not bar then return end
	bar:SetShown(on and true or false)
	if on then ns.RefreshOwnSummary() end
end

-- Mail and owned-auction updates refresh it while it shows.
if CreateFrame then
	local ev = CreateFrame("Frame")
	for _, e in ipairs({ "OWNED_AUCTIONS_UPDATED", "UPDATE_PENDING_MAIL" }) do pcall(ev.RegisterEvent, ev, e) end
	-- coalesced (Dec 25): owned-auction and mail events come in bursts, one redraw after the first
	-- of them (Auctions.lua reads the owned list 0.2 s after its event, this redraws after that)
	local due = false
	local function Soon()
		if not (C_Timer and C_Timer.After) then return ns.RefreshOwnSummary() end
		if due then return end
		due = true
		C_Timer.After(0.25, function()
			due = false
			ns.RefreshOwnSummary()
		end)
	end
	ev:SetScript("OnEvent", Soon)
	if ns.inboxReaders then
		table.insert(ns.inboxReaders, function()
			pcall(ns.SoldFromMail)
			Soon()
		end)
	end
	-- the mail countdown and the expiring count once a minute while it shows
	if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(30, function() ns.RefreshOwnSummary() end) end
end
