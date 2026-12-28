-- VendorFloor: the Snipe page (2.1; Ben, Dec 28: "that is our actual core feature, it should be shown
-- prominently"; sketch VF-Snipe-Skizze). It replaces the Profit side's list for vendor and disenchant finds:
-- a band that says whether it watches and what the day brought, the best find large with its buy button, the
-- next finds below (today's purchases while there are none), the kinds with their least profit at the bottom
-- (sketch VF-Snipe-Seite, Dec 28). Heights: P.H; in a larger window only the list grows. Scanning, checking and buying are the Profit side's own (Scan.lua, Buy.lua);
-- the page only draws ns.Refresh's view. Crafting moved to the Buy side's tabs (ns.ShowCraft).
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.

local _, ns = ...
local ceil, max, min = math.ceil, math.max, math.min
local L = ns.L
local Kit = ns.Kit
local buy, craft, full, queue, scan = ns.buy, ns.craft, ns.full, ns.queue, ns.scan
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)

local P = {}
ns.Snipe = P
P.H = { band = 60, best = 104, foot = 38 }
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

-- Sniping is on, but rests while Buy > Groups or Buy > Crafting is on screen (ns.GroupsHold).
function P.Resting()
	local G = ns.Groups
	return (db ~= nil and db.tab == "craft") or (G ~= nil and G.OnScreen ~= nil and G.OnScreen()) or false
end

-- Today's purchases of both kinds: how many, what they cost, what they bring (disenchanting: estimated).
function P.Today()
	local day = type(db.days) == "table" and db.days[date("%Y-%m-%d")] or nil
	if type(day) ~= "table" then return nil end
	local n, spent = (day.buys or 0) + (day.deBuys or 0), (day.spent or 0) + (day.deSpent or 0)
	if n == 0 then return nil end
	return n, spent, (day.value or 0) + (day.deValue or 0) - spent
end

-- Today's purchases one by one, the latest first (Trade.lua writes db.snipeLog).
function P.Bought()
	local out, today = {}, date("%Y-%m-%d")
	local log = type(db.snipeLog) == "table" and db.snipeLog or {}
	for i = #log, 1, -1 do
		if date("%Y-%m-%d", log[i].t) ~= today then break end
		out[#out + 1] = log[i]
	end
	return out
end

-- How far it is, 0 to 1: the pause until the next round, or the checks of this one; nil while it reads the
-- auction house (nobody knows how many pages come). Second value: the seconds left of the pause.
function P.Progress(now)
	if scan.active then
		P.most = nil
		return nil
	end
	if queue[1] or buy.purpose == "check" then
		P.most = max(P.most or 0, #queue + 1)
		return 1 - (#queue + 1) / (P.most + 1)
	end
	P.most = nil
	if not scan.nextAt then return nil end
	local left = max(scan.nextAt - now, 0)
	return 1 - min(left / max(db.interval or 1, 1), 1), ceil(left)
end

-- The line under the title: what the scan says; once that is a few seconds old, the finds and the pause left.
function P.Line(left)
	local said, now = ns.sideStatus.buy or "", GetTime()
	if said ~= P.said then P.said, P.saidAt = said, now end
	if not P.Running() then return said ~= "" and said or L["Every auction a vendor pays more for shows here."] end
	if left and (said == "" or now - (P.saidAt or 0) > 4) then
		local n = ns.SnipeCount()
		local finds = n == 1 and L["1 find"] or L["%d finds"]:format(n)
		return Kit.Hex(Kit.GREEN) .. finds .. "|r · " .. L["next round in %d s"]:format(left)
	end
	return said
end

-- The switch at the bottom for big finds: they are shown at once instead of at the end of the round.
function P.ToggleBig()
	db.bigOn = not ns.BigOn()
	ns.RefreshWindow()
end

local function Chip(parent, kind, label, icon)
	local C = ns.C
	local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
	b:SetHeight(24)
	local big = kind == "big"
	if big then
		b.box = CreateFrame("Frame", nil, b, "BackdropTemplate")
		b.box:SetSize(14, 14)
		b.box:SetPoint("LEFT", 7, 0)
	end
	b.icon = (b.box or b):CreateTexture(nil, "ARTWORK")
	b.icon:SetTexture(big and "Interface\\Buttons\\UI-CheckBox-Check" or P.art .. icon)
	b.icon:SetSize(big and 20 or 13, big and 20 or 13)
	b.icon:SetPoint(big and "CENTER" or "LEFT", big and 0 or 7, 0)
	b.text = Kit.Text(b)
	b.text:SetText(label)
	b.text:SetPoint("LEFT", 26, 0)
	b:SetWidth(ceil(b.text:GetStringWidth() + 34))
	function b:Paint()
		local on
		if big then on = ns.BigOn() else on = ns.KindOn(kind) end
		ns.Flat(self, on and C.panel or C.well, on and C.gold or C.line)
		local c = on and C.gold or C.muted
		if big then
			ns.Flat(self.box, C.well, on and C.gold or C.line)
			self.icon:SetShown(on)
		else
			self.icon:SetVertexColor(c[1], c[2], c[3], 1)
		end
		Kit.Color(self.text, on and C.text or C.muted)
		local box = P.mins and P.mins[kind]
		if box then
			ns.Flat(box, C.well, on and C.gold or C.line)
			box:SetAlpha(on and 1 or 0.5)
		end
	end
	b:SetScript("OnClick", function() if big then P.ToggleBig() else P.Toggle(kind) end end)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(big and L["Big finds"] or label)
		if big then
			GameTooltip:AddLine(L["A vendor find with at least this profit, all its units together, is checked first and shown at once, with sound, ready for your click. The round waits up to 20 seconds and goes on afterwards."], 1, 1, 1, true)
			GameTooltip:AddLine(L["Click: on or off."], 0.7, 0.7, 0.7, true)
			GameTooltip:Show()
			return
		end
		GameTooltip:AddLine(kind == "de" and L["Gear whose materials are worth more than it costs. The value is an estimate from your disenchants and the prices of the materials."]
			or L["Auctions below what a vendor pays: the profit is certain."], 1, 1, 1, true)
		GameTooltip:AddLine(L["Click: on or off. The field next to it: the least profit per unit."], 0.7, 0.7, 0.7, true)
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

	-- the band: does it watch, what the day brought, Start / Stop
	local band = Kit.Panel(panel, C.panel)
	band:SetPoint("TOPLEFT", 11, -12)
	band:SetPoint("TOPRIGHT", -11, -12)
	band:SetHeight(P.H.band)
	-- a ring with Snipe's mark in it
	local function Mark(parent, size)
		local ring = parent:CreateTexture(nil, "ARTWORK")
		ring:SetTexture(P.art .. "ring")
		ring:SetSize(size, size)
		local mark = parent:CreateTexture(nil, "OVERLAY")
		mark:SetTexture(ns.SNIPE_ICON)
		mark:SetSize(size * 0.52, size * 0.52)
		mark:SetPoint("CENTER", ring)
		return ring, mark
	end
	P.ring, P.mark = Mark(band, 42)
	P.ring:SetPoint("LEFT", 13, 0)
	P.go = ns.FlatButton(band, 120, 36, "primary")
	P.go:SetPoint("RIGHT", -12, 0)
	P.go:SetScript("OnClick", function() if P.Running() then P.Stop() else P.Start() end end)
	P.day = Kit.Text(band, { color = C.muted, justify = "RIGHT" })
	P.day:SetPoint("BOTTOMRIGHT", P.go, "LEFT", -16, 3)
	P.gain = Kit.Text(band, { template = "GameFontHighlightLarge", justify = "RIGHT" })
	P.gain:SetPoint("TOPRIGHT", P.go, "LEFT", -16, 0)
	P.head = Kit.Text(band, { template = "GameFontHighlightLarge" })
	P.head:SetPoint("TOPLEFT", P.ring, "TOPRIGHT", 13, 0)
	P.status = Kit.Text(band, { color = C.muted })
	P.status:SetPoint("TOPLEFT", P.head, "BOTTOMLEFT", 0, -3)
	local track = band:CreateTexture(nil, "ARTWORK")
	track:SetColorTexture(C.well[1], C.well[2], C.well[3], 1)
	track:SetSize(240, 3)
	track:SetPoint("BOTTOMLEFT", P.ring, "BOTTOMRIGHT", 13, -2)
	local fill = band:CreateTexture(nil, "OVERLAY")
	fill:SetColorTexture(Kit.GREEN[1], Kit.GREEN[2], Kit.GREEN[3], 1)
	fill:SetHeight(3)
	fill:SetPoint("LEFT", track)
	P.track, P.fill, P.band = track, fill, band

	-- the best find
	local best = Kit.Panel(panel, C.panel)
	best:SetPoint("TOPLEFT", band, "BOTTOMLEFT", 0, -8)
	best:SetPoint("TOPRIGHT", band, "BOTTOMRIGHT", 0, -8)
	best:SetHeight(P.H.best)
	P.best = best
	best.icon = best:CreateTexture(nil, "ARTWORK")
	best.icon:SetSize(64, 64)
	best.icon:SetPoint("LEFT", 16, 0)
	best.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	P.action = ns.GoldButton(ns.FlatButton(best, 190, 58, "primary"))
	P.action:SetPoint("RIGHT", -16, 0)
	P.action:SetScript("OnClick", function() VendorFloor_BuyNext() end)
	best.what = Kit.Text(best, { color = C.muted, justify = "RIGHT" })
	best.what:SetPoint("TOPRIGHT", P.action, "TOPLEFT", -18, -5)
	best.profit = Kit.Text(best, { size = 24, justify = "RIGHT" })
	best.profit:SetPoint("BOTTOMRIGHT", P.action, "BOTTOMLEFT", -18, 5)
	best.name = Kit.Text(best, { template = "GameFontHighlightLarge" })
	best.name:SetPoint("TOPLEFT", best.icon, "TOPRIGHT", 16, -10)
	best.deal = Kit.Text(best, { template = "GameFontHighlight" })
	best.deal:SetPoint("BOTTOMLEFT", best.icon, "BOTTOMRIGHT", 16, 10)
	best:EnableMouse(true)
	best:SetScript("OnEnter", function(self)
		local d = P.shown
		if not d then return end
		ns.DealTip(self, d)
	end)
	best:SetScript("OnMouseUp", function(self, button) if P.shown then P.Click(self, P.shown, button) end end)
	best:SetScript("OnLeave", function() GameTooltip:Hide() end)
	ns.TipGone(best)
	-- without a find: the mark and what it waits for, in the middle, in the same height
	local idle = CreateFrame("Frame", nil, best)
	idle:SetPoint("CENTER")
	idle:SetHeight(72)
	idle.ring, idle.mark = Mark(idle, 72)
	idle.ring:SetPoint("LEFT")
	idle.title = Kit.Text(idle, { template = "GameFontHighlightLarge" })
	idle.title:SetPoint("BOTTOMLEFT", idle.ring, "RIGHT", 20, 2)
	idle.text = Kit.Text(idle, { template = "GameFontHighlight", color = C.muted })
	idle.text:SetPoint("TOPLEFT", idle.ring, "RIGHT", 20, -3)
	best.idle = idle

	-- the bottom row: each kind with its least profit, a click on the name switches it on or off
	local foot = Kit.Panel(panel, C.panel)
	foot:SetPoint("BOTTOMLEFT", 11, 11)
	foot:SetPoint("BOTTOMRIGHT", -11, 11)
	foot:SetHeight(P.H.foot)
	local label = Kit.Text(foot, { color = C.muted })
	label:SetText(L["Min. profit"])
	label:SetPoint("LEFT", 12, 0)
	local at = label
	P.mins, P.chips = {}, {}
	-- a kind's name and its field as one control; gap: the room left of it
	local function Control(k, gap)
		local chip = Chip(foot, k[1], k[2], k[3])
		chip:SetPoint("LEFT", at, "RIGHT", gap, 0)
		local box = ns.MinBox(foot, "unit", k[1], 58)
		box:SetFontObject("GameFontHighlightSmall")
		box:SetHeight(24)
		box:SetPoint("LEFT", chip, "RIGHT", -1, 0)
		P.chips[#P.chips + 1] = chip
		P.mins[k[1]], at = box, box
		return box
	end
	for _, k in ipairs(P.KINDS) do
		local box = Control(k, 9)
		if k[1] == "de" then
			box:HookScript("OnEnter", function()
				GameTooltip:AddLine(L["The value of disenchanting is an estimate: a find always has to bring at least %d %% more than it costs."]:format(ns.DE_MARGIN), 1, 1, 1, true)
				GameTooltip:Show()
			end)
		end
	end
	local line = foot:CreateTexture(nil, "ARTWORK")
	line:SetColorTexture(C.line[1], C.line[2], C.line[3], 1)
	line:SetSize(1, 20)
	line:SetPoint("LEFT", at, "RIGHT", 12, 0)
	Control({ "big", L["Big finds from"] }, 24):SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(L["Big finds from"])
		GameTooltip:AddLine(L["The profit of a find, all its units together, from which it is shown at once. 0: none."], 1, 1, 1, true)
		GameTooltip:Show()
	end)
	P.gold = Kit.Text(foot, { justify = "RIGHT", color = C.muted })
	P.gold:SetPoint("RIGHT", -12, 0)
	P.gold:SetPoint("LEFT", at, "RIGHT", 12, 0)

	-- the next finds; without any, today's purchases in their place
	local function List(first, second)
		local t = Kit.Table(panel, {
			{ title = first, sort = second.sort and "name" },
			second,
			{ title = L["Price"], width = 92, justify = "RIGHT", sort = second.sort and "price" },
			{ title = L["Worth"], width = 92, justify = "RIGHT", sort = second.sort and "value" },
			{ title = L["Profit"], width = 92, justify = "RIGHT", sort = second.sort and "profit" },
		}, 30)
		t.zebra = true
		t:SetPoint("TOPLEFT", best, "BOTTOMLEFT", 0, -8)
		t:SetPoint("BOTTOMRIGHT", foot, "TOPRIGHT", 0, 8)
		return t
	end
	P.list = List(L["Next finds"], { title = L["Units"], width = 56, justify = "RIGHT", sort = "qty" })
	P.list.onSort = ns.SortBy
	P.bought = List(L["Bought today"], { title = L["Time"], width = 56, justify = "RIGHT" })
	P.bought:Hide()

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
	local idle = P.best.idle
	for _, tex in ipairs({ P.ring, P.mark, idle.ring, idle.mark }) do tex:SetVertexColor(c[1], c[2], c[3], 1) end
	local n, _, gain = P.Today()
	P.day:SetText(n and L["Today: %d bought"]:format(n) or "")
	P.gain:SetText(n and Kit.Hex(C.muted) .. L["Profit"] .. "|r " .. ns.Money(gain) or "")
	local side = P.go:GetWidth() + max(P.day:GetStringWidth() or 0, P.gain:GetStringWidth() or 0) + 12 + 16 + 14 + 13 + 42 + 13
	local room = max((P.band:GetWidth() or 0) - side, 80)
	P.head:SetWidth(room)
	P.status:SetWidth(room)
	P.track:SetWidth(min(room, 240))
	Kit.Fit(P.head, full.active and L["Full scan running"] or on and L["Sniping"] or L["Buy below what the vendor pays"])
	local done, left
	if on and not full.active then done, left = P.Progress(GetTime()) end
	P.track:SetShown(done ~= nil) -- no empty bar while nobody knows how long it takes
	P.fill:SetShown(done ~= nil and done > 0)
	if done then P.fill:SetWidth(max(done * min(room, 240), 1)) end
	Kit.Fit(P.status, P.Line(left))
	P.go:SetText(on and L["Stop"] or L["Start sniping"])
	if ns.FitButton then ns.FitButton(P.go, 120) end
	P.go:SetEnabled(not full.active and ns.ahOpen and true or false)
	for _, chip in ipairs(P.chips) do chip:Paint() end
	Kit.Fit(P.gold, L["Your gold: %s"]:format(ns.Money(GetMoney and GetMoney() or 0)))
end

-- A name with the symbol of its kind in front.
local function Named(de, link, name, id)
	local g = ns.C.gold
	return ("|T%s%s:12:12:0:0:64:64:0:64:0:64:%d:%d:%d|t "):format(P.art, de and "sparkle" or "coin", g[1] * 255, g[2] * 255, g[3] * 255)
		.. (ns.ColouredName(link, name, id) or "?")
end

local function BoughtRows()
	local rows = {}
	for _, e in ipairs(P.Bought()) do
		local link = type(e.link) == "string" and e.link:find("|H", 1, true) and e.link or nil
		local name = not link and e.link or ns.GetItemInfo(e.id) or ("item:" .. tostring(e.id))
		local de = e.de == true
		rows[#rows + 1] = { icon = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(e.id) or 134400, link = link, itemID = e.id,
			cells = { Named(de, link, name, e.id) .. ((e.n or 1) > 1 and " |cff9d9180×" .. e.n .. "|r" or ""), date("%H:%M", e.t),
				ns.Money(e.cost or 0), ns.Money(e.value or 0), ns.Money((e.value or 0) - (e.cost or 0)) },
			enter = function(frame)
				GameTooltip:SetOwner(frame, "ANCHOR_RIGHT")
				if not (link and pcall(GameTooltip.SetHyperlink, GameTooltip, link)) then pcall(GameTooltip.SetItemByID, GameTooltip, e.id) end
				GameTooltip:AddLine(de and L["Bought to disenchant: worth and profit are estimates."] or L["Bought to sell to a vendor."], 1, 1, 1, true)
				GameTooltip:Show()
			end }
	end
	return rows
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
	for _, w in ipairs({ best.icon, best.what, best.profit, best.name, best.deal, P.action }) do w:SetShown(d ~= nil) end
	best.idle:SetShown(d == nil)
	ns.Flat(best, ns.C.panel, d and ns.C.gold or ns.C.line)
	if d then
		local worth, says, sure = P.Worth(d)
		best.icon:SetTexture(d.icon or 134400)
		best.what:SetText(sure)
		best.profit:SetText(ns.Money(d.profit or 0))
		P.action:SetText(text)
		if ns.FitButton then ns.FitButton(P.action, 190) end
		P.action:SetEnabled(enabled)
		local side = P.action:GetWidth() + max(best.what:GetStringWidth() or 0, best.profit:GetStringWidth() or 0) + 16 + 64 + 16 + 16 + 18 + 16
		local room = max((best:GetWidth() or 0) - side, 80)
		best.name:SetWidth(room)
		best.deal:SetWidth(room)
		local n = d.count or 1
		Kit.Fit(best.name, ns.ColouredName(d.link, d.name, d.id) .. (n > 1 and " |cff9d9180×" .. n .. "|r" or ""))
		Kit.Fit(best.deal, "|cff9d9180" .. L["Buy"] .. "|r " .. ns.Money(d.price or 0) .. "   |cff9d9180" .. says .. "|r " .. ns.Money(worth or 0))
	else
		local idle = best.idle
		idle.title:SetText(P.Running() and L["Watching the auction house"] or L["No find right now"])
		idle.text:SetText(P.Running() and L["The next find appears here, ready to buy."] or L["Start sniping or run a full scan."])
		idle:SetWidth(72 + 20 + max(idle.title:GetStringWidth() or 0, idle.text:GetStringWidth() or 0))
	end
	local rows = {}
	for _, x in ipairs(view) do
		if x ~= d then
			rows[#rows + 1] = { icon = x.icon or 134400, link = x.link, itemID = x.id,
				cells = { Named(x.mode == "de", x.link, x.name, x.id),
					ns.CountText(x), ns.Money(x.price or 0), ns.Money(x.vendor or 0), ns.Money(x.profit or 0) },
				onClick = function(_, button) P.Click(P.list, x, button) end,
				dim = x.stale or nil,
				enter = function(frame) ns.DealTip(frame, x) end }
		end
	end
	local s = db.sort
	P.list:SetSort(s and s.key or "profit", not s or s.desc)
	P.list:SetRows(rows)
	P.list:SetEmpty(L["No further finds."])
	-- nothing to list: what was bought today
	local bought = rows[1] == nil and BoughtRows() or {}
	local swap = rows[1] == nil and (d == nil or bought[1] ~= nil)
	P.list:SetShown(not swap)
	P.bought:SetShown(swap)
	if swap then
		P.bought:SetRows(bought)
		-- purchases of the day before the list was kept (update to 2.1): in the total only
		P.bought:SetEmpty(P.Today() and L["Today's earlier purchases are only in the total above. New ones are listed here."]
			or L["Nothing bought today yet. What you buy here is listed with its profit."])
	end
end

function ns.ShowSnipe(on)
	local panel = P.panel
	if not panel or (panel:IsShown() and true or false) == on then return end
	panel:SetShown(on)
	ns.CoverBody(panel, on)
end
