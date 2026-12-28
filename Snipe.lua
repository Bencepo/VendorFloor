-- VendorFloor: the Snipe page (2.1; Ben, Dec 28: "that is our actual core feature, it should be shown
-- prominently"; sketch VF-Snipe-Skizze). It replaces the Profit side's list for vendor and disenchant finds:
-- a band that says whether it watches, the best find large with its buy button, the next finds below, the
-- least profits at the bottom. Scanning, checking and buying are the Profit side's own (Scan.lua, Buy.lua);
-- the page only draws ns.Refresh's view. Crafting moved to the Buy side's tabs (ns.ShowCraft).
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.

local _, ns = ...
local ceil, max = math.ceil, math.max
local L = ns.L
local Kit = ns.Kit
local buy, craft, full, queue, scan = ns.buy, ns.craft, ns.full, ns.queue, ns.scan
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)

local P = {}
ns.Snipe = P
P.KINDS = { { "vendor", L["Vendor"], "coin" }, { "de", L["Disenchant"], "sparkle" } }

-- A kind switched off is neither scanned nor listed; one of them stays on.
function P.Toggle(kind)
	local off = type(db.snipeOff) == "table" and db.snipeOff or {}
	db.snipeOff = off
	local other = kind == "vendor" and "de" or "vendor"
	if not off[kind] and off[other] then off[other] = nil end
	off[kind] = not off[kind] or nil
	if ns.selected and not ns.KindOn(ns.selected.mode or "vendor") then ns.selected = nil end
	ns.RefreshWindow()
end

function P.Running()
	return (scan.active or scan.nextAt or queue[1] or buy.purpose == "check" or craft.active and craft.purpose == "mats") and true or false
end

function P.Start()
	if not ns.ahOpen then return ns.BuyStatus(L["The auction house must be open."]) end
	db.loop = true
	scan.nextAt = GetTime() -- ns.Tick starts the round as soon as nothing else is under way
	ns.BuyStatus(L["Looking for auctions below what a vendor pays …"])
	ns.RefreshWindow()
end

function P.Stop()
	db.loop = false
	if craft.active then ns.StopCraftScan() end
	ns.StopAll(L["Sniping stopped."])
	scan.nextAt = nil
	ns.RefreshWindow()
end

-- What a find is worth and whether that is certain (a vendor's price) or an estimate (disenchanting).
function P.Worth(d)
	local de = d.mode == "de"
	return d.vendor, de and L["Disenchants into about"] or L["Vendor pays"], de and L["Estimated profit"] or L["Certain profit"]
end

-- Today's vendor purchases: how many, what they cost, what they bring.
function P.Today()
	local day = type(db.days) == "table" and db.days[date("%Y-%m-%d")] or nil
	if type(day) ~= "table" or (day.buys or 0) == 0 then return nil end
	return day.buys, day.spent or 0, (day.value or 0) - (day.spent or 0)
end

local function Chip(parent, kind, label, icon)
	local C = ns.C
	local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
	b:SetHeight(26)
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetTexture(P.art .. icon)
	b.icon:SetSize(14, 14)
	b.icon:SetPoint("LEFT", 10, 0)
	b.text = Kit.Text(b, { template = "GameFontHighlight" })
	b.text:SetText(label)
	b.text:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
	b:SetWidth(ceil(b.text:GetStringWidth() + 42))
	function b:Paint()
		local on = ns.KindOn(kind)
		ns.Flat(self, on and C.panel or C.well, on and C.gold or C.line)
		local c = on and C.gold or C.muted
		self.icon:SetVertexColor(c[1], c[2], c[3], 1)
		Kit.Color(self.text, on and C.text or C.muted)
	end
	b:SetScript("OnClick", function() P.Toggle(kind) end)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(label)
		GameTooltip:AddLine(kind == "de" and L["Gear whose materials are worth more than it costs. The value is an estimate from your disenchants and the prices of the materials."]
			or L["Auctions below what a vendor pays: the profit is certain."], 1, 1, 1, true)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return b
end

-- Builds the page over the window's body (called from Window.lua once).
function P.Build(f)
	if P.panel then return end
	local C = ns.C
	local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
	P.art = UI and UI.Art and UI:Art("VendorFloor") or "Interface\\AddOns\\VendorFloor\\Libs\\BencepoUI\\art\\"
	local panel = CreateFrame("Frame", nil, f.body, "BackdropTemplate")
	panel:SetPoint("TOPLEFT", f.body, "TOPLEFT", 1, 0)
	panel:SetPoint("BOTTOMRIGHT", f.body, "BOTTOMRIGHT", -1, 1)
	panel:SetFrameLevel(f.body:GetFrameLevel() + 40)
	ns.Flat(panel, C.bg, { 0, 0, 0, 0 })
	panel:EnableMouse(true)
	panel:EnableMouseWheel(true)
	panel:SetScript("OnMouseWheel", function() end)
	panel:Hide()
	P.panel = panel

	-- the band: does it watch, the kinds, Start / Stop
	local band = Kit.Panel(panel, C.panel)
	band:SetPoint("TOPLEFT", 11, -12)
	band:SetPoint("TOPRIGHT", -11, -12)
	band:SetHeight(56)
	local ring = band:CreateTexture(nil, "ARTWORK")
	ring:SetTexture(P.art .. "ring")
	ring:SetSize(38, 38)
	ring:SetPoint("LEFT", 12, 0)
	local mark = band:CreateTexture(nil, "OVERLAY")
	mark:SetTexture(P.art .. "target")
	mark:SetSize(20, 20)
	mark:SetPoint("CENTER", ring)
	P.ring, P.mark = ring, mark
	P.go = ns.FlatButton(band, 130, 34, "primary")
	P.go:SetPoint("RIGHT", -12, 0)
	P.go:SetScript("OnClick", function() if P.Running() then P.Stop() else P.Start() end end)
	P.chips = {}
	local left = P.go
	for i = #P.KINDS, 1, -1 do
		local k = P.KINDS[i]
		local chip = Chip(band, k[1], k[2], k[3])
		chip:SetPoint("RIGHT", left, "LEFT", left == P.go and -12 or -8, 0)
		P.chips[#P.chips + 1], left = chip, chip
	end
	P.head = Kit.Text(band, { template = "GameFontHighlightLarge" })
	P.head:SetPoint("TOPLEFT", ring, "TOPRIGHT", 12, -3)
	P.head:SetPoint("RIGHT", left, "LEFT", -10, 0)
	P.status = Kit.Text(band, { color = C.muted })
	P.status:SetPoint("BOTTOMLEFT", ring, "BOTTOMRIGHT", 12, 3)
	P.status:SetPoint("RIGHT", left, "LEFT", -10, 0)

	-- the best find
	local best = Kit.Panel(panel, C.panel)
	best:SetPoint("TOPLEFT", band, "BOTTOMLEFT", 0, -8)
	best:SetPoint("TOPRIGHT", band, "BOTTOMRIGHT", 0, -8)
	best:SetHeight(76)
	ns.Flat(best, C.panel, C.gold)
	P.best = best
	best.icon = best:CreateTexture(nil, "ARTWORK")
	best.icon:SetSize(48, 48)
	best.icon:SetPoint("LEFT", 14, 0)
	best.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	P.action = ns.GoldButton(ns.FlatButton(best, 190, 42, "primary"))
	P.action:SetPoint("RIGHT", -14, 0)
	P.action:SetScript("OnClick", function() VendorFloor_BuyNext() end)
	best.what = Kit.Text(best, { color = C.muted, justify = "RIGHT" })
	best.what:SetPoint("TOPRIGHT", P.action, "TOPLEFT", -16, -2)
	best.profit = Kit.Text(best, { template = "GameFontHighlightLarge", justify = "RIGHT" })
	best.profit:SetPoint("BOTTOMRIGHT", P.action, "BOTTOMLEFT", -16, 2)
	best.name = Kit.Text(best, { template = "GameFontHighlightLarge" })
	best.name:SetPoint("TOPLEFT", best.icon, "TOPRIGHT", 14, -5)
	best.deal = Kit.Text(best, { template = "GameFontHighlight" })
	best.deal:SetPoint("BOTTOMLEFT", best.icon, "BOTTOMRIGHT", 14, 5)
	best:EnableMouse(true)
	best:SetScript("OnEnter", function(self)
		local d = P.shown
		if not d then return end
		ns.DealTip(self, d)
	end)
	best:SetScript("OnMouseUp", function(self, button) if P.shown then P.Click(self, P.shown, button) end end)
	best:SetScript("OnLeave", function() GameTooltip:Hide() end)
	ns.TipGone(best)

	-- the bottom row: the least profit of each kind, today's purchases
	local foot = Kit.Panel(panel, C.panel)
	foot:SetPoint("BOTTOMLEFT", 11, 11)
	foot:SetPoint("BOTTOMRIGHT", -11, 11)
	foot:SetHeight(34)
	local label = Kit.Text(foot, { template = "GameFontHighlight" })
	label:SetText(L["Min. profit"])
	label:SetPoint("LEFT", 12, 0)
	local at = label
	P.mins = {}
	for _, k in ipairs(P.KINDS) do
		local ic = foot:CreateTexture(nil, "ARTWORK")
		ic:SetTexture(P.art .. k[3])
		ic:SetSize(14, 14)
		ic:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)
		ic:SetPoint("LEFT", at, "RIGHT", at == label and 10 or 16, 0)
		local box = ns.MinBox(foot, "unit", k[1], 70)
		box:SetPoint("LEFT", ic, "RIGHT", 6, 0)
		if k[1] == "de" then
			box:HookScript("OnEnter", function()
				GameTooltip:AddLine(L["The value of disenchanting is an estimate: a find always has to bring at least %d %% more than it costs."]:format(ns.DE_MARGIN), 1, 1, 1, true)
				GameTooltip:Show()
			end)
		end
		P.mins[k[1]], at = box, box
	end
	P.today = Kit.Text(foot, { justify = "RIGHT", color = C.muted })
	P.today:SetPoint("RIGHT", -12, 0)
	P.today:SetPoint("LEFT", at, "RIGHT", 12, 0)

	-- the next finds
	P.list = Kit.Table(panel, {
		{ title = L["Next finds"], sort = "name" },
		{ title = L["Units"], width = 56, justify = "RIGHT", sort = "qty" },
		{ title = L["Price"], width = 92, justify = "RIGHT", sort = "price" },
		{ title = L["Worth"], width = 92, justify = "RIGHT", sort = "value" },
		{ title = L["Profit"], width = 92, justify = "RIGHT", sort = "profit" },
	}, 30)
	P.list.zebra = true
	P.list.onSort = ns.SortBy
	P.list:SetPoint("TOPLEFT", best, "BOTTOMLEFT", 0, -8)
	P.list:SetPoint("BOTTOMRIGHT", foot, "TOPRIGHT", 0, 8)

	panel:SetScript("OnUpdate", function(_, passed)
		P.wait = (P.wait or 0) + passed
		if P.wait < 0.5 then return end
		P.wait = 0
		P.PaintBand()
	end)
end

function P.PaintBand()
	local C = ns.C
	local on, green = P.Running(), Kit.GREEN
	local c = full.active and C.gold or on and green or C.muted
	P.ring:SetVertexColor(c[1], c[2], c[3], 1)
	P.mark:SetVertexColor(c[1], c[2], c[3], 1)
	P.head:SetText(full.active and L["Full scan running"] or on and L["Sniping"] or L["Buy below what the vendor pays"])
	local status = ns.sideStatus.buy or ""
	Kit.Fit(P.status, status ~= "" and status or on and "" or L["Every auction a vendor pays more for shows here."])
	P.go:SetText(on and L["Stop"] or L["Start sniping"])
	P.go:SetEnabled(not full.active and ns.ahOpen and true or false)
	for _, chip in ipairs(P.chips) do chip:Paint() end
	local n, spent, gain = P.Today()
	local gold = ns.Money(GetMoney and GetMoney() or 0)
	Kit.Fit(P.today, (n and L["Today: %d bought for %s, profit %s"]:format(n, ns.Money(spent), ns.Money(gain)) .. "   " or "")
		.. L["Your gold: %s"]:format(gold))
end

-- Left: check it (and make it ready to buy); right: hide or watch; Alt: all about it for a bug report.
function P.Click(owner, d, button)
	if button == "RightButton" then return ns.DealMenu(owner, d) end
	if IsAltKeyDown() then return ns.ShowCopy(L["VendorFloor: bug report"], ns.Diagnose(d)) end
	ns.Select(d, true)
end

-- Draws the view ns.Refresh made. text, enabled: the buy button's.
function P.Refresh(view, text, enabled)
	if not (P.panel and P.panel:IsShown()) then return end
	P.PaintBand()
	local d = ns.selected
	local found = false
	for _, x in ipairs(view) do found = found or x == d end
	if not found then d = view[1] end
	P.shown = d
	local best = P.best
	for _, w in ipairs({ best.icon, best.what, best.profit, P.action }) do w:SetShown(d ~= nil) end
	if d then
		local worth, says, sure = P.Worth(d)
		best.icon:SetTexture(d.icon or 134400)
		best.what:SetText(sure)
		best.profit:SetText(ns.Money(d.profit or 0))
		P.action:SetText(text)
		if ns.FitButton then ns.FitButton(P.action, 190) end
		P.action:SetEnabled(enabled)
		local side = P.action:GetWidth() + max(best.what:GetStringWidth() or 0, best.profit:GetStringWidth() or 0) + 14 + 48 + 14 + 14 + 16 + 14
		local room = max((best:GetWidth() or 0) - side, 80)
		best.name:SetWidth(room)
		best.deal:SetWidth(room)
		local n = d.count or 1
		Kit.Fit(best.name, ns.ColouredName(d.link, d.name, d.id) .. (n > 1 and " |cff9d9180×" .. n .. "|r" or ""))
		Kit.Fit(best.deal, "|cff9d9180" .. L["Buy"] .. "|r " .. ns.Money(d.price or 0) .. "   |cff9d9180" .. says .. "|r " .. ns.Money(worth or 0))
	else
		local room = max((best:GetWidth() or 0) - 90, 80)
		best.name:SetWidth(room)
		best.deal:SetWidth(room)
		Kit.Fit(best.name, P.Running() and L["Watching the auction house"] or L["No find right now"])
		Kit.Fit(best.deal, "|cff9d9180" .. (P.Running() and L["The next find appears here, ready to buy."] or L["Start sniping or run a full scan."]) .. "|r")
	end
	local rows = {}
	for _, x in ipairs(view) do
		if x ~= d then
			local kind = x.mode == "de" and "sparkle" or "coin"
			local g = ns.C.gold
			rows[#rows + 1] = { icon = x.icon or 134400, link = x.link, itemID = x.id,
				cells = { ("|T%s%s:12:12:0:0:64:64:0:64:0:64:%d:%d:%d|t "):format(P.art, kind, g[1] * 255, g[2] * 255, g[3] * 255) .. ns.ColouredName(x.link, x.name, x.id),
					ns.CountText(x), ns.Money(x.price or 0), ns.Money(x.vendor or 0), ns.Money(x.profit or 0) },
				onClick = function(_, button) P.Click(P.list, x, button) end,
				dim = x.stale or nil,
				enter = function(frame) ns.DealTip(frame, x) end }
		end
	end
	local s = db.sort
	P.list:SetSort(s and s.key or "profit", not s or s.desc)
	P.list:SetRows(rows)
	P.list:SetEmpty(#view == 0 and "" or L["No further finds."])
end

function ns.ShowSnipe(on)
	local panel = P.panel
	if not panel or (panel:IsShown() and true or false) == on then return end
	panel:SetShown(on)
	ns.CoverBody(panel, on)
end
