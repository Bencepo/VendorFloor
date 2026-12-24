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
		local amount = floor((x.amount or 0) * CUT + 0.5)
		out.mail = out.mail + amount
		out.mailN = out.mailN + 1
		local left = (x.left and x.left > 0) and x.left or max((x.seen or now) + MAIL_DELAY - now, 0)
		out.mailIn = out.mailIn and min(out.mailIn, left) or left
		out.mailItems[#out.mailItems + 1] = { text = ("%s ×%d"):format(x.link or x.name or "?", x.qty or 1), amount = amount }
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
	bar:SetPoint("TOPLEFT", body, "TOPLEFT", 16, -42)
	bar:SetPoint("TOPRIGHT", body, "TOPRIGHT", -16, -42)
	bar:SetHeight(62)
	bar.parts = {}
	-- three amounts across the whole width: on sale left, in the mail in the middle, total right
	local defs = {
		{ key = "sale", label = L["ON SALE"], point = "LEFT" },
		{ key = "mail", label = L["IN THE MAIL"], point = "CENTER" },
		{ key = "total", label = L["TOTAL"], point = "RIGHT" },
	}
	for _, d in ipairs(defs) do
		local hit = CreateFrame("Frame", nil, bar)
		hit:SetHeight(26)
		hit:SetPoint(d.point, bar, "TOP" .. (d.point == "CENTER" and "" or d.point), 0, -13)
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
	left:SetPoint("TOPLEFT", track, "BOTTOMLEFT", 0, -6)
	left:SetJustifyH("LEFT")
	local right = bar:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	right:SetPoint("TOPRIGHT", track, "BOTTOMRIGHT", 0, -6)
	right:SetJustifyH("RIGHT")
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
	local total = s.total or 0
	local gw = total > 0 and w * s.sale / total or 0
	local mw = total > 0 and w * s.mail / total or 0
	bar.gold:SetWidth(max(gw, 0.01))
	bar.gold:SetShown(gw >= 1)
	bar.green:SetWidth(max(mw, 0.01))
	bar.green:SetShown(mw >= 1)
	-- half the width each, never cut (the font gets smaller only when the room is too small)
	bar.left:SetWidth(max(floor(w / 2) - 8, 40))
	bar.right:SetWidth(max(floor(w / 2) - 8, 40))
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
	for _, e in ipairs({ "OWNED_AUCTIONS_UPDATED", "MAIL_INBOX_UPDATE", "UPDATE_PENDING_MAIL" }) do pcall(ev.RegisterEvent, ev, e) end
	ev:SetScript("OnEvent", function()
		if C_Timer and C_Timer.After then C_Timer.After(0, ns.RefreshOwnSummary) else ns.RefreshOwnSummary() end
	end)
	-- the mail countdown and the expiring count once a minute while it shows
	if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(30, function() ns.RefreshOwnSummary() end) end
end
