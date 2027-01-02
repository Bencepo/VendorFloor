-- VendorFloor: the Snipe page (2.1; Ben, Dec 28: "that is our actual core feature, it should be shown
-- prominently"; sketch VF-Snipe-Skizze). It replaces the Profit side's list: auctions below what a vendor pays,
-- nothing else (Ben, Dec 29: gear to disenchant moved to Buy > Groups). Top to bottom:
-- a band that says whether it watches, the best find large with its buy button, the
-- next finds below, today's purchases as one line that opens (Ben, Dec 29: "rather details"), the least profit and big finds at the bottom
-- (sketch VF-Snipe-Seite, Dec 28). Heights: P.H; in a larger window only the list grows. Scanning, checking and buying are the Profit side's own (Scan.lua, Buy.lua);
-- the page only draws ns.Refresh's view. Crafting moved to the Buy side's tabs (ns.ShowCraft).
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.

local _, ns = ...
local ceil, floor, max, min = math.ceil, math.floor, math.max, math.min
local L = ns.L
local Kit = ns.Kit
local buy, craft, full, queue, scan = ns.buy, ns.craft, ns.full, ns.queue, ns.scan
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)

local P = {}
ns.Snipe = P
P.H = { band = 60, best = 104, foot = 38, fold = 30, bought = 26, sum = 26, find = 34 }
P.BOUGHT = 5 -- rows of today's purchases at once, the rest scrolls
P.NEXT = 2 -- rows of next finds that keep their room: the open purchases get fewer rows then, one at least

function P.Running()
	return (scan.active or scan.nextAt or queue[1] or buy.purpose == "check") and true or false
end

function P.Start()
	if not ns.ahOpen then return ns.BuyStatus(L["The auction house must be open."]) end
	db.loop, P.on, P.offAt = true, true, nil
	P.Mini.Reset()
	scan.nextAt = GetTime() -- ns.Tick starts the round as soon as nothing else is under way
	ns.BuyStatus(L["Looking for auctions below what a vendor pays …"])
	ns.RefreshWindow()
end

function P.Stop()
	db.loop, P.on = false, nil
	if craft.active then ns.StopCraftScan() end
	ns.StopAll(L["Sniping stopped."])
	scan.nextAt = nil
	ns.RefreshWindow()
end

-- Sniping goes on until you stop it or the auction house closes (P.on; Ben, Dec 29: it stopped when the window was
-- resized). Hiding the window ends the round under way; whatever else ended one without setting the next is
-- noticed by P.KeepOn (ns.Tick) after P.GAP seconds.
P.GAP = 8
function P.Hidden()
	if P.on and db.loop and ns.ahOpen then
		P.back = true
		ns.FullLog("sniping: the window was hidden")
	end
end

function P.Shown()
	if not P.back then return end
	P.back = nil
	if not (P.on and db.loop and ns.ahOpen) or P.Running() or full.active then return end
	scan.nextAt = GetTime() + 1
	ns.FullLog("sniping: the window is back, it goes on")
end

-- never with the window hidden: another tab of the auction house (Blizzard's, Auctionator's) needs the line
function P.KeepOn(now)
	if not (P.on and db.loop and ns.ahOpen and ns.ui and ns.ui:IsVisible()) or P.Running() or full.active or craft.active or buy.state then
		P.offAt = nil
		return
	end
	P.offAt = P.offAt or now
	if now - P.offAt < P.GAP then return end
	P.offAt = nil
	P.again = (P.again or 0) + 1
	-- a silent auction house ends every round: three lines a session are enough
	if P.again <= 3 then ns.FullLog("sniping had stopped by itself (%s), it goes on", tostring(ns.sideStatus.buy)) end
	scan.nextAt = now
end

-- Sniping is on, but rests while Buy > Groups or Buy > Crafting is on screen (ns.GroupsHold).
function P.Resting()
	local G = ns.Groups
	return (db ~= nil and db.tab == "craft") or (G ~= nil and G.OnScreen ~= nil and G.OnScreen()) or false
end

-- Today's purchases: how many, what they cost, what they bring.
function P.Today()
	local day = type(db.days) == "table" and db.days[date("%Y-%m-%d")] or nil
	if type(day) ~= "table" then return nil end
	local n, spent = day.buys or 0, day.spent or 0
	if n == 0 then return nil end
	return n, spent, (day.value or 0) - spent
end

-- The last 7 days (today included) and all time, counted like today (asked for on CurseForge, Dec 31; Settings > Snipe,
-- off unless switched on): { { title, purchases, profit } }, empty when switched off or nothing was bought yet.
function P.Sums()
	local all = type(db.total) == "table" and db.total or {}
	if not db.snipeSums or (all.buys or 0) == 0 then return {} end
	local n, gain = 0, 0
	local t = date("*t")
	for i = 0, 6 do
		-- noon: a day of the clock change has 23 or 25 hours
		local key = date("%Y-%m-%d", time({ year = t.year, month = t.month, day = t.day - i, hour = 12 }))
		local day = type(db.days) == "table" and db.days[key]
		if type(day) == "table" then
			n, gain = n + (day.buys or 0), gain + (day.value or 0) - (day.spent or 0)
		end
	end
	return { { L["Last 7 days"], n, gain }, { L["All time"], all.buys, (all.value or 0) - (all.spent or 0) } }
end

-- Today's purchases one by one, the latest first (Trade.lua writes db.snipeLog).
function P.Bought()
	local out, today = {}, date("%Y-%m-%d")
	local log = type(db.snipeLog) == "table" and db.snipeLog or {}
	for i = #log, 1, -1 do
		if date("%Y-%m-%d", log[i].t) ~= today then break end
		if not log[i].de then out[#out + 1] = log[i] end -- (disenchant purchases until Dec 29)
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
		local missed = #P.Gone()
		return Kit.Hex(Kit.GREEN) .. finds .. "|r · " .. (missed > 0 and L["%d gone"]:format(missed) .. " · " or "") .. L["next round in %d s"]:format(left)
	end
	return said
end

---------------------------------------------------------------------------
-- Missed finds (Ben, Dec 30, sketch vendorfloor_snipe_gone): with much going on a find is sold again within
-- seconds and the page looked as if it found nothing. One that vanished without your purchase stays below the
-- others for P.GONE.keep seconds, struck through, not clickable. db.snipeGone = false: off. Session only.
---------------------------------------------------------------------------

P.GONE = { keep = 30, most = 5 }
local gone = {} -- newest first: { k, id, name, link, icon, price, vendor, count, at }
P.gone = gone

function P.ShowsGone() return db.snipeGone ~= false end

-- Called right before the find leaves the list. Not for your own purchase (d.mine, Buy.lua), what the list
-- hid anyway, or a find kept from an earlier visit (no d.foundAt).
function ns.FindGone(d)
	if not (d and d.k and d.foundAt) or d.mine or (d.mode or "vendor") ~= "vendor" or not ns.Shown(d) then return end
	for i = #gone, 1, -1 do
		if gone[i].k == d.k and gone[i].price == d.price then table.remove(gone, i) end
	end
	ns.Sources.Ended(d, "gone")
	table.insert(gone, 1, { k = d.k, id = d.id, name = d.name, link = d.link, icon = d.icon, price = d.price,
		vendor = d.vendor, count = d.count, at = GetTime() })
end

-- The missed finds still to be seen, newest first. One that is on offer again at the same price was not gone.
function P.Gone()
	local now, out = GetTime(), {}
	for i = #gone, 1, -1 do
		if now - gone[i].at >= P.GONE.keep then table.remove(gone, i) end
	end
	if not P.ShowsGone() then return out end
	for _, g in ipairs(gone) do
		local live = ns.deals[g.k]
		if not (live and live.price == g.price) then out[#out + 1] = g end
	end
	return out
end

local function GoneRows(list)
	local rows, C, now = {}, ns.C, GetTime()
	for i = 1, min(#list, P.GONE.most) do
		local g = list[i]
		rows[i] = { icon = g.icon or 134400, link = g.link, itemID = g.id, dim = true, struck = true,
			cells = { g.name or "?", (g.count or 1) .. "×", ns.Money(g.price or 0), ns.Money(g.vendor or 0),
				L["gone %d s"]:format(max(floor(now - g.at), 0)) },
			colors = { C.muted, C.muted, nil, nil, C.muted },
			enter = function(frame)
				GameTooltip:SetOwner(frame, "ANCHOR_RIGHT")
				if not (g.link and pcall(GameTooltip.SetHyperlink, GameTooltip, g.link)) then pcall(GameTooltip.SetItemByID, GameTooltip, g.id) end
				GameTooltip:AddLine(L["No longer on sale: somebody else bought it, or the seller took it back."], 1, 1, 1, true)
				GameTooltip:Show()
			end }
	end
	return rows
end

-- The list: the finds you can buy, the missed ones below them.
function P.FillList()
	local list = P.Gone()
	P.goneShown = #list
	local rows = {}
	for _, row in ipairs(P.live or {}) do rows[#rows + 1] = row end
	for _, row in ipairs(GoneRows(list)) do rows[#rows + 1] = row end
	P.list:SetRows(rows)
end

local function IdleText()
	if not P.Running() then return L["Start sniping or run a full scan."] end
	local n = P.goneShown or 0
	if n == 0 then return L["The next find appears here, ready to buy."] end
	return n == 1 and L["1 find is already gone. The next one appears here."] or L["%d finds are already gone. The next one appears here."]:format(n)
end

-- Twice a second with the page on screen: the seconds count on. Only the list is drawn; the page is laid out
-- anew when the last one goes and nothing else is there.
function P.TickGone()
	if (P.goneShown or 0) == 0 then return end
	if #P.Gone() == 0 and not P.shown then return ns.RefreshWindow() end
	P.FillList()
	if not P.shown then P.best.idle.text:SetText(IdleText()) end
end

-- The switch at the bottom for big finds: they are shown at once instead of at the end of the round.
function P.ToggleBig()
	db.bigOn = not ns.BigOn()
	ns.RefreshWindow()
end

-- The switch with a tick for big finds.
-- o: text, on() and click(), box (the field behind it, or nil), tip(owner).
local function Chip(parent, o)
	local C = ns.C
	local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
	b:SetHeight(24)
	b.box = CreateFrame("Frame", nil, b, "BackdropTemplate")
	b.box:SetSize(14, 14)
	b.box:SetPoint("LEFT", 7, 0)
	b.icon = b.box:CreateTexture(nil, "ARTWORK")
	b.icon:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
	b.icon:SetSize(20, 20)
	b.icon:SetPoint("CENTER")
	b.text = Kit.Text(b)
	b.text:SetText(o.text)
	b.text:SetPoint("LEFT", 26, 0)
	b:SetWidth(ceil(b.text:GetStringWidth() + 34))
	function b:Paint()
		local on = o.on()
		ns.Flat(self, on and C.panel or C.well, on and C.gold or C.line)
		ns.Flat(self.box, C.well, on and C.gold or C.line)
		self.icon:SetShown(on)
		Kit.Color(self.text, on and C.text or C.muted)
		local box = o.box and P.mins and P.mins[o.box]
		if box then
			ns.Flat(box, C.well, on and C.gold or C.line)
			box:SetAlpha(on and 1 or 0.5)
		end
	end
	b:SetScript("OnClick", o.click)
	b:SetScript("OnEnter", o.tip)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return b
end

local function BigTip(self)
	GameTooltip:SetOwner(self, "ANCHOR_TOP")
	GameTooltip:AddLine(L["Big finds"])
	GameTooltip:AddLine(L["A vendor find with at least this profit, all its units together, is checked first and shown at once, with sound, ready for your click. The round waits up to 20 seconds and goes on afterwards."], 1, 1, 1, true)
	GameTooltip:AddLine(L["Click: on or off."], 0.7, 0.7, 0.7, true)
	GameTooltip:Show()
end

-- Finds of Buy > Groups on this page (GroupSnipe.lua).
function P.ToggleGroups()
	local SG = ns.SnipeGroups
	if not SG.On() and not (type(db.groups) == "table" and db.groups[1]) then
		ns.BuyStatus(L["You have no search groups yet: Buy > Groups."])
		return ns.FindsChanged()
	end
	SG.Set(not SG.On())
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

	-- the band: does it watch, Start / Stop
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
	P.head = Kit.Text(band, { template = "GameFontHighlightLarge" })
	P.head:SetPoint("TOPLEFT", P.ring, "RIGHT", 13, 18) -- (P.PlaceBand)
	P.status = Kit.Text(band, { color = C.muted })
	P.status:SetPoint("TOPLEFT", P.head, "BOTTOMLEFT", 0, -3)
	local track = band:CreateTexture(nil, "ARTWORK")
	track:SetColorTexture(C.well[1], C.well[2], C.well[3], 1)
	track:SetSize(240, 3)
	track:SetPoint("TOPLEFT", P.status, "BOTTOMLEFT", 0, -5)
	local fill = band:CreateTexture(nil, "OVERLAY")
	fill:SetColorTexture(Kit.GREEN[1], Kit.GREEN[2], Kit.GREEN[3], 1)
	fill:SetHeight(3)
	fill:SetPoint("LEFT", track)
	P.track, P.fill, P.band = track, fill, band

	-- the best find
	local best = Kit.Panel(panel, C.panel)
	P.best = best
	best.icon = best:CreateTexture(nil, "ARTWORK")
	best.icon:SetSize(64, 64)
	best.icon:SetPoint("LEFT", 16, 0)
	best.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	P.action = ns.GoldButton(ns.FlatButton(best, 190, 58, "primary"))
	P.action:SetPoint("RIGHT", -16, 0)
	P.action:SetScript("OnClick", function() VendorFloor_BuyNext() end)
	P.action:HookScript("OnEnter", function() ns.BuyHover(true) end)
	P.action:HookScript("OnLeave", function() ns.BuyHover(false) end)
	best.what = Kit.Text(best, { color = C.muted, justify = "RIGHT" })
	best.what:SetPoint("TOPRIGHT", P.action, "TOPLEFT", -18, -5)
	best.profit = Kit.Text(best, { size = 24, justify = "RIGHT" })
	best.profit:SetPoint("BOTTOMRIGHT", P.action, "BOTTOMLEFT", -18, 5)
	best.name = Kit.Text(best, { template = "GameFontHighlightLarge" })
	best.name:SetPoint("TOPLEFT", best.icon, "TOPRIGHT", 16, -10)
	-- "Groups" behind the name of a group find
	local tag = CreateFrame("Frame", nil, best, "BackdropTemplate")
	tag.text = Kit.Text(tag, { color = C.gold, size = 10 })
	tag.text:SetText(L["Groups"])
	tag.text:SetPoint("CENTER")
	tag:SetSize(ceil(tag.text:GetStringWidth() + 14), 17)
	ns.Flat(tag, C.well, C.gold)
	tag:Hide()
	best.tag = tag
	best.deal = Kit.Text(best, { template = "GameFontHighlight" })
	best.deal:SetPoint("BOTTOMLEFT", best.icon, "BOTTOMRIGHT", 16, 10)
	-- another way brings more than the merchant (Better.lua)
	best.more = Kit.Text(best, { color = C.gold })
	best.more:SetPoint("BOTTOMLEFT", best.icon, "BOTTOMRIGHT", 16, 2)
	best:EnableMouse(true)
	best:SetScript("OnEnter", function(self)
		local d = P.shown
		if not d then return end
		ns.DealTip(self, d)
	end)
	best:SetScript("OnMouseUp", function(self, button) if P.shown then P.Click(self, P.shown, button) end end)
	best:SetScript("OnLeave", function() GameTooltip:Hide() end)
	ns.TipGone(best)
	-- without a find: the mark and what it waits for, in the middle (P.PlaceIdle)
	local idle = CreateFrame("Frame", nil, best)
	idle:SetPoint("CENTER")
	idle.ring, idle.mark = Mark(idle, 72)
	idle.title = Kit.Text(idle, { template = "GameFontHighlightLarge" })
	idle.text = Kit.Text(idle, { template = "GameFontHighlight", color = C.muted })
	best.idle = idle

	-- the bottom row: the least profit and big finds
	local foot = Kit.Panel(panel, C.panel)
	foot:SetPoint("BOTTOMLEFT", 11, 11)
	foot:SetPoint("BOTTOMRIGHT", -11, 11)
	foot:SetHeight(P.H.foot)
	local label = Kit.Text(foot, { color = C.muted })
	label:SetText(L["Min. profit per find"])
	label:SetPoint("LEFT", 12, 0)
	P.mins = {}
	local function Box(kind, left, gap, what)
		local box = ns.MinBox(foot, what or "unit", kind, 58)
		box:SetFontObject("GameFontHighlightSmall")
		box:SetHeight(24)
		box:SetPoint("LEFT", left, "RIGHT", gap, 0)
		P.mins[what == "net" and "net" or kind] = box
		return box
	end
	local at = Box("vendor", label, 9, "net")
	local each = Kit.Text(foot, { color = C.muted })
	each:SetText(L["per unit"])
	each:SetPoint("LEFT", at, "RIGHT", 10, 0)
	at = Box("vendor", each, 7)
	local line = foot:CreateTexture(nil, "ARTWORK")
	line:SetColorTexture(C.line[1], C.line[2], C.line[3], 1)
	line:SetSize(1, 20)
	line:SetPoint("LEFT", at, "RIGHT", 12, 0)
	P.chip = Chip(foot, { text = L["Big finds from"], on = ns.BigOn, click = P.ToggleBig, box = "big", tip = BigTip })
	P.chip:SetPoint("LEFT", at, "RIGHT", 24, 0)
	at = Box("big", P.chip, -1)
	at:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(L["Big finds from"])
		GameTooltip:AddLine(L["The profit of a find, all its units together, from which it is shown at once. 0: none."], 1, 1, 1, true)
		GameTooltip:Show()
	end)
	P.groups = Chip(foot, { text = L["Group finds"], on = ns.SnipeGroups.On, click = P.ToggleGroups, tip = ns.SnipeGroups.ChipTip })
	P.groups:SetPoint("LEFT", at, "RIGHT", 12, 0)
	at = P.groups
	P.gold = Kit.Text(foot, { justify = "RIGHT", color = C.muted })
	P.gold:SetPoint("RIGHT", -12, 0)
	P.gold:SetPoint("LEFT", at, "RIGHT", 12, 0)

	-- the next finds
	P.list = Kit.Table(panel, {
		{ title = L["Next finds"], sort = "name" },
		{ title = L["Units"], width = 56, justify = "RIGHT", sort = "qty" },
		{ title = L["Price"], width = 92, justify = "RIGHT", sort = "price" },
		{ title = L["Worth"], width = 92, justify = "RIGHT", sort = "value" },
		{ title = L["Profit"], width = 92, justify = "RIGHT", sort = "profit" },
	}, P.H.find)
	P.list.zebra = true
	P.list.onSort = ns.SortBy

	-- today's purchases: one line with their number and profit, a click opens up to P.BOUGHT rows below it
	local fold = CreateFrame("Button", nil, panel, "BackdropTemplate")
	ns.Flat(fold, C.panel, C.line)
	fold:SetHeight(P.H.fold)
	fold.chev = fold:CreateTexture(nil, "ARTWORK")
	fold.chev:SetSize(12, 12)
	fold.chev:SetPoint("LEFT", 12, 0)
	fold.chev:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)
	fold.text = Kit.Text(fold, { template = "GameFontHighlight" })
	fold.text:SetPoint("LEFT", fold.chev, "RIGHT", 8, 0)
	fold.gain = Kit.Text(fold, { template = "GameFontHighlight", justify = "RIGHT" })
	fold.gain:SetPoint("RIGHT", -12, 0)
	fold:SetScript("OnEnter", function(self) ns.Flat(self, C.panel, C.gold) end)
	fold:SetScript("OnLeave", function(self) ns.Flat(self, C.panel, C.line) end)
	fold:SetScript("OnClick", function()
		db.snipeBoughtOpen = not db.snipeBoughtOpen or nil
		ns.RefreshWindow()
	end)
	P.fold = fold
	P.bought = Kit.Table(panel, {
		{ title = L["Bought today"] },
		{ title = L["Time"], width = 56, justify = "RIGHT" },
		{ title = L["Price"], width = 92, justify = "RIGHT" },
		{ title = L["Profit"], width = 92, justify = "RIGHT" },
	}, P.H.bought)
	P.bought:HideHead()
	P.bought.zebra = true
	P.bought:SetPoint("BOTTOMLEFT", foot, "TOPLEFT", 0, 8)
	P.bought:SetPoint("BOTTOMRIGHT", foot, "TOPRIGHT", 0, 8)
	P.bought:Hide()
	P.foot = foot
	-- the last 7 days and all time below them (P.Sums)
	P.sums = {}
	for i = 1, 2 do
		local row = CreateFrame("Frame", nil, panel, "BackdropTemplate")
		ns.Flat(row, C.panel, C.line)
		row:SetHeight(P.H.sum)
		row:SetPoint("BOTTOMLEFT", i == 1 and foot or P.sums[1], "TOPLEFT", 0, i == 1 and 8 or -1)
		row:SetPoint("BOTTOMRIGHT", i == 1 and foot or P.sums[1], "TOPRIGHT", 0, i == 1 and 8 or -1)
		row.text = Kit.Text(row, { template = "GameFontHighlight" })
		row.text:SetPoint("LEFT", 32, 0)
		row.gain = Kit.Text(row, { template = "GameFontHighlight", justify = "RIGHT" })
		row.gain:SetPoint("RIGHT", -12, 0)
		row:Hide()
		P.sums[i] = row
	end

	panel:SetScript("OnUpdate", function(_, passed)
		P.wait = (P.wait or 0) + passed
		if P.wait < 0.5 then return end
		P.wait = 0
		P.PaintBand()
		P.TickGone()
	end)
end

-- "15c each" for a find of several units (Ben, Dec 29: a column of its own would nearly always say the same twice).
local function Each(d)
	return (d.count or 0) > 1 and L["%s each"]:format(ns.Money(ns.UnitProfit(d))) or nil
end

-- The two lines stand in the middle of the band, with the bar below them when it shows (Ben, Jan 2: without the bar
-- they stood too high).
function P.PlaceBand()
	local height = (P.head:GetStringHeight() or 0) + 3 + (P.status:GetStringHeight() or 0) + (P.track:IsShown() and 8 or 0)
	local y = floor(height / 2 + 0.5)
	if y == P.bandY then return end
	P.bandY = y
	P.head:SetPoint("TOPLEFT", P.ring, "RIGHT", 13, y)
end

function P.PaintBand()
	local C = ns.C
	local on, green = P.Running(), Kit.GREEN
	local c = full.active and C.gold or on and green or C.muted
	local idle = P.best.idle
	for _, tex in ipairs({ P.ring, P.mark, idle.ring, idle.mark }) do tex:SetVertexColor(c[1], c[2], c[3], 1) end
	local side = P.go:GetWidth() + 12 + 16 + 13 + 42 + 13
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
	local groups = on and not full.active and ns.SnipeGroups.Line()
	Kit.Fit(P.status, P.Line(left) .. (groups and " · " .. groups or ""))
	P.PlaceBand()
	P.go:SetText(on and L["Stop"] or L["Start sniping"])
	if ns.FitButton then ns.FitButton(P.go, 120) end
	P.go:SetEnabled(not full.active and ns.ahOpen and true or false)
	P.chip:Paint()
	P.groups:SetShown(ns.FeatureOn("buy"))
	P.groups:Paint()
	Kit.Fit(P.gold, L["Your gold: %s"]:format(ns.Money(GetMoney and GetMoney() or 0)))
end

local function BoughtRows()
	local rows = {}
	for _, e in ipairs(P.Bought()) do
		local link = type(e.link) == "string" and e.link:find("|H", 1, true) and e.link or nil
		local name = not link and e.link or ns.GetItemInfo(e.id) or ("item:" .. tostring(e.id))
		rows[#rows + 1] = { icon = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(e.id) or 134400, link = link, itemID = e.id,
			cells = { (ns.ColouredName(link, name, e.id) or "?") .. ((e.n or 1) > 1 and " |cff9d9180×" .. e.n .. "|r" or ""), date("%H:%M", e.t),
				ns.Money(e.cost or 0), ns.Money((e.value or 0) - (e.cost or 0)) },
			enter = function(frame)
				GameTooltip:SetOwner(frame, "ANCHOR_RIGHT")
				if not (link and pcall(GameTooltip.SetHyperlink, GameTooltip, link)) then pcall(GameTooltip.SetItemByID, GameTooltip, e.id) end
				GameTooltip:AddLine(L["Bought to sell to a vendor."], 1, 1, 1, true)
				for _, x in ipairs({ { L["Price"], e.cost or 0 }, { L["Worth"], e.value or 0 }, { L["Profit"], (e.value or 0) - (e.cost or 0) } }) do
					GameTooltip:AddDoubleLine(x[1], ns.Money(x[2]), 0.8, 0.8, 0.8, 1, 1, 1)
				end
				GameTooltip:Show()
			end }
	end
	return rows
end

-- Left: check it (and make it ready to buy); right: hide or watch; Alt: all about it for a bug report.
function P.Click(owner, d, button)
	if button == "RightButton" then return ns.DealMenu(owner, d) end
	if IsAltKeyDown() then return ns.ShowCopy(L["VendorFloor: bug report"], ns.Diagnose(d)) end
	ns.Select(d)
end

-- A line of purchases: what, how many, the profit at the right.
local function PaintSum(row, title, n, gain, left)
	row.gain:SetText(Kit.Hex(ns.C.muted) .. L["Profit"] .. "|r " .. ns.Money(gain))
	row.text:SetWidth(max((row:GetWidth() or 0) - (row.gain:GetStringWidth() or 0) - left - 28, 80))
	Kit.Fit(row.text, title .. " " .. Kit.Hex(ns.C.muted) .. "(" .. n .. ")|r")
end

-- The height between the area at the top and the bottom row while a find is shown: the next finds and, below
-- them, what PlaceBought puts there.
local function Room()
	return (P.panel:GetHeight() or 0) - (12 + P.H.band + 8 + P.H.best + 8) - (P.H.foot + 11)
end

-- The height the next finds need for that many rows: a table draws one row even where it has no room for it.
local function NextHeight(rows) return P.list.top + rows * P.H.find + 1 end

-- Today's purchases above the bottom row, the sums between them; returns the frame the area above ends at and
-- the height it all takes. listed: the next finds are shown above it.
local function PlaceBought(listed)
	local sums = P.Sums()
	local base = sums[1] and P.sums[2] or P.foot
	-- from the bottom: all time, the last 7 days
	for i, row in ipairs(P.sums) do
		local s = sums[#sums + 1 - i]
		row:SetShown(s ~= nil)
		if s then PaintSum(row, s[1], s[2], s[3], 32) end
	end
	local n, _, gain = P.Today()
	local fold, open = P.fold, n ~= nil and db.snipeBoughtOpen or false
	fold:SetShown(n ~= nil)
	P.bought:SetShown(open)
	local used = base == P.foot and 0 or 8 + #P.sums * (P.H.sum - 1) + 1
	if not n then return base, used end
	fold.chev:SetTexture(P.art .. (open and "chevron_down" or "chevron_right"))
	PaintSum(fold, L["Bought today"], n, gain, 32)
	local step = base == P.foot and 8 or -1 -- one box with the sums
	used = used + step + P.H.fold
	P.bought:ClearAllPoints()
	P.bought:SetPoint("BOTTOMLEFT", base, "TOPLEFT", 0, step)
	P.bought:SetPoint("BOTTOMRIGHT", base, "TOPRIGHT", 0, step)
	fold:ClearAllPoints()
	local under, gap = open and P.bought or base, open and -1 or step -- open: one box with the rows
	fold:SetPoint("BOTTOMLEFT", under, "TOPLEFT", 0, gap)
	fold:SetPoint("BOTTOMRIGHT", under, "TOPRIGHT", 0, gap)
	if open then
		local rows = BoughtRows()
		local most = P.BOUGHT
		if listed then most = min(most, math.floor((Room() - used - 8 - NextHeight(P.NEXT) - 1) / P.H.bought)) end
		local height = max(min(#rows, most), 1) * P.H.bought + 2
		P.bought:SetHeight(height)
		used = used + height - 1
		P.bought:SetRows(rows)
		-- purchases of the day before the list was kept (update to 2.1): in the total only
		P.bought:SetEmpty(L["Today's earlier purchases are only in the total above. New ones are listed here."])
	end
	return fold, used
end

-- Without a find: the ring above its text where there is room, else next to it.
function P.PlaceIdle()
	local idle = P.best.idle
	local ring, title, line = idle.ring, idle.title, idle.text
	local tall = (P.best:GetHeight() or 0) >= 190
	local size = tall and 96 or 72
	local wide = max(title:GetStringWidth() or 0, line:GetStringWidth() or 0)
	ring:SetSize(size, size)
	idle.mark:SetSize(size * 0.52, size * 0.52)
	for _, w in ipairs({ ring, title, line }) do w:ClearAllPoints() end
	if tall then
		idle:SetSize(max(wide, size), size + 60)
		ring:SetPoint("TOP")
		title:SetPoint("TOP", ring, "BOTTOM", 0, -14)
		line:SetPoint("TOP", title, "BOTTOM", 0, -5)
	else
		idle:SetSize(size + 20 + wide, size)
		ring:SetPoint("LEFT")
		title:SetPoint("BOTTOMLEFT", ring, "RIGHT", 20, 2)
		line:SetPoint("TOPLEFT", ring, "RIGHT", 20, -3)
	end
end

-- Draws the view ns.Refresh made. text, enabled: the buy button's.
function P.Refresh(view, text, enabled)
	if not (P.panel and P.panel:IsShown()) then return end
	P.PaintBand()
	local d = ns.selected
	local found = false
	for _, x in ipairs(view) do found = found or x == d end
	if not found then d = ns.BestFind(view) end
	if d ~= P.shown and ns.buyHoverAt then ns.BuyHover(true) end -- another find under the mouse
	P.shown = d
	local best = P.best
	P.goneShown = #P.Gone()
	local listed = d ~= nil or P.goneShown > 0
	local low, used = PlaceBought(listed)
	-- a find always stands at the top in the same height, so that its button never moves; without one the area
	-- takes the whole room
	best:ClearAllPoints()
	best:SetPoint("TOPLEFT", P.band, "BOTTOMLEFT", 0, -8)
	best:SetPoint("TOPRIGHT", P.band, "BOTTOMRIGHT", 0, -8)
	-- with missed finds below the area keeps that height, too
	if listed then best:SetHeight(P.H.best) else best:SetPoint("BOTTOM", low, "TOP", 0, 8) end
	P.list:ClearAllPoints()
	P.list:SetPoint("TOPLEFT", best, "BOTTOMLEFT", 0, -8)
	P.list:SetPoint("BOTTOMRIGHT", low, "TOPRIGHT", 0, 8)
	P.list:SetShown(listed and Room() - used - 8 >= NextHeight(1))
	for _, w in ipairs({ best.icon, best.what, best.profit, best.name, best.deal, P.action }) do w:SetShown(d ~= nil) end
	local group = d and d.mode == "group" and d.c or nil
	local way = d and not group and ns.Better and ns.Better.Of({ id = d.id, link = d.link or d.name, key = type(d.key) == "table" and d.key or nil, pk = d.pk,
		commodity = d.commodity }, true) or nil
	best.more:SetShown(way ~= nil)
	best.name:ClearAllPoints()
	best.name:SetPoint("TOPLEFT", best.icon, "TOPRIGHT", 16, way and -1 or -10)
	best.deal:ClearAllPoints()
	best.deal:SetPoint("BOTTOMLEFT", best.icon, "BOTTOMRIGHT", 16, way and 22 or 10)
	best.idle:SetShown(d == nil)
	best.tag:SetShown(group ~= nil)
	ns.Flat(best, ns.C.panel, d and ns.C.gold or ns.C.line)
	if d then
		best.icon:SetTexture(d.icon or 134400)
		best.what:SetText((group and L["Expected profit"] or L["Certain profit"]) .. (Each(d) and ", " .. Each(d) or ""))
		best.profit:SetText(ns.Money(d.profit or 0))
		P.action:SetText(text)
		if ns.FitButton then ns.FitButton(P.action, 190) end
		P.action:SetEnabled(enabled)
		local side = P.action:GetWidth() + max(best.what:GetStringWidth() or 0, best.profit:GetStringWidth() or 0) + 16 + 64 + 16 + 16 + 18 + 16
		local room = max((best:GetWidth() or 0) - side, 80)
		best.name:SetWidth(group and max(room - best.tag:GetWidth() - 10, 60) or room)
		best.deal:SetWidth(room)
		if way then
			best.more:SetWidth(room)
			Kit.Fit(best.more, ns.Better.Text(way, d.count))
		end
		local n = d.count or 1
		Kit.Fit(best.name, ns.ColouredName(d.link, d.name, d.id) .. (n > 1 and " |cff9d9180×" .. n .. "|r" or ""))
		Kit.Fit(best.deal, "|cff9d9180" .. L["Buy"] .. "|r " .. ns.Money(d.price or 0) .. "   |cff9d9180" .. (group and L["Sells at about"] or L["Vendor pays"]) .. "|r " .. ns.Money(group and group.price or d.vendor or 0))
		if group then
			best.tag:ClearAllPoints()
			best.tag:SetPoint("LEFT", best.name, "LEFT", min(best.name:GetStringWidth() or 0, best.name:GetWidth() or 0) + 10, 0)
		end
	else
		local idle = best.idle
		idle.title:SetText(P.Running() and L["Watching the auction house"] or L["No find right now"])
		idle.text:SetText(IdleText())
		P.PlaceIdle()
	end
	local rows = {}
	for _, x in ipairs(view) do
		if x ~= d then
			rows[#rows + 1] = { icon = x.icon or 134400, link = x.link, itemID = x.id,
				cells = { (ns.ColouredName(x.link, x.name, x.id) or "?") .. (x.mode == "group" and "  " .. Kit.Hex(ns.C.gold) .. L["Groups"] .. "|r" or ""),
					ns.CountText(x), ns.Money(x.price or 0), ns.Money(x.mode == "group" and x.c.price or x.vendor or 0), ns.Money(x.profit or 0) },
				subs = Each(x) and { "", "", "", "", Each(x) } or nil,
				onClick = function(_, button) P.Click(P.list, x, button) end,
				dim = x.stale or nil,
				enter = function(frame) ns.DealTip(frame, x) end }
		end
	end
	local s = db.sort
	P.list:SetSort(s and s.key or "profit", not s or s.desc)
	P.live = rows
	P.FillList()
	P.list:SetEmpty(L["No further finds."])
end

function ns.ShowSnipe(on)
	local panel = P.panel
	if not panel or (panel:IsShown() and true or false) == on then return end
	panel:SetShown(on)
	ns.CoverBody(panel, on)
end

---------------------------------------------------------------------------
-- The small window (Ben, Dec 29): sniping goes on while Buy or Sell is on screen, and its best find can be
-- bought there. A square (his choice the same day; the bar before it was too long) of the page's own parts: with a
-- find its icon, prices and the button over the whole width, else the ring. Drag to move, the grip at the bottom right scales
-- it; both are kept (db.miniPos, db.miniScale). It buys with Buy.lua's own steps, one click each. What you do
-- on the page itself goes first: a click there lets a find waiting for its click go (M.Release).
---------------------------------------------------------------------------

local M = { W = 216, H = 216, ROOM = 178, BAR = 138, MIN = 0.6, MAX = 1.6, WAITS = 8 } -- ROOM: width of the texts
P.Mini = M
local READY = { item_ready = true, commodity_ready = true, quote_ok = true }

local function OnSnipe() return ns.ShownSide() == "buy" end

-- Is it to be seen now? Closed with the x: until sniping is started again or the next visit.
function M.Wanted()
	return ns.ahOpen and db ~= nil and db.miniSnipe ~= false and (db.loop or M.held) and not M.closed
		and ns.ui ~= nil and ns.ui:IsVisible() and not OnSnipe() or false
end

function M.Shown() return M.frame ~= nil and M.frame:IsShown() and not M.edit end

-- A purchase of this window waits for its click or is on its way.
function M.Buying() return buy.state ~= nil and buy.purpose ~= "check" and not OnSnipe() end

-- You act on the page: a find waiting for its click is let go. False when there was none, or when its
-- purchase is already on its way.
function M.Release()
	if not M.Buying() then return false end
	if not (READY[buy.state] or buy.state == "verifying") then return false end
	if buy.state == "quote_ok" then ns.CancelQuote() end
	if buy.state == "verifying" then ns.pendingSend, ns.sentAt = nil, nil end
	ns.ResetBuy()
	return true
end

-- The find it shows: the one being bought, the one picked, else the best.
function M.Find()
	if M.Buying() and buy.deal then return buy.deal end
	local view = ns.View("vendor")
	for _, d in ipairs(view) do if d == ns.selected then return d end end
	return ns.BestFind(view)
end

-- Something of the page that a purchase must not cross: a post, a cancel, a search or purchase of the Buy side.
local function Blocked()
	local sell, own, S = ns.sell or {}, ns.own or {}, ns.shop
	return sell.posting ~= nil or own.cancelling ~= nil or full.active or S ~= nil and (S.buying ~= nil or S.Asking()) or false
end

function M.Click()
	local d = M.Find()
	if not d or Blocked() then return end
	ns.cueClick = GetTime()
	if READY[buy.state] then
		ns.BuyAction()
	else
		ns.Select(d, true)
	end
	-- what the page was asking goes on after it
	if M.Buying() then
		if ns.SellMakeWay then ns.SellMakeWay(L["Waiting for Snipe's check or purchase …"]) end
		if ns.OwnYield then ns.OwnYield() end
	end
	M.Update()
end

-- Title, line below it, colour of the ring and how far the pause is (nil: no bar).
local function Said()
	local C = ns.C
	if full.active then return L["Full scan running"], "", C.gold end
	if not db.loop then return L["Sniping stopped."], L["Every auction a vendor pays more for shows here."], C.muted end
	if P.Resting() then return L["Paused"], L["It goes on when you leave this page."], C.muted end
	if ns.SellBusy and ns.SellBusy() then return L["Paused while you sell."], L["It goes on a few seconds after you are done."], C.muted end
	local done, left = P.Progress(GetTime())
	return L["Watching the auction house"], left and L["next round in %d s"]:format(left) or L["The next find appears here, ready to buy."], Kit.GREEN, done
end

local function Paint()
	local f, C = M.frame, ns.C
	local title, line, color, done = Said()
	f.pause.icon:SetTexture(P.art .. (db.loop and "pause" or "play"))
	local d = not M.edit and not P.Resting() and not full.active and M.Find() or nil
	M.shown = d
	local on = d ~= nil
	for _, w in ipairs(f.withFind) do w:SetShown(on) end
	for _, w in ipairs({ f.title, f.say }) do w:SetShown(not on) end
	for _, w in ipairs({ f.ring, f.mark }) do
		w:SetShown(not on)
		w:SetVertexColor(color[1], color[2], color[3], 1)
	end
	f.track:SetShown(not on and done ~= nil)
	f.fill:SetShown(not on and done ~= nil and done > 0)
	if done then f.fill:SetWidth(max(done * M.BAR, 1)) end
	ns.Flat(f.panel, C.panel, on and C.gold or C.line)
	if not d then
		Kit.Fit(f.title, title)
		f.say:SetText(line)
		return
	end
	f.icon:SetTexture(d.icon or 134400)
	Kit.Fit(f.profit, ns.Money(d.profit or 0))
	local label, enabled = ns.BuyButtonState({ d })
	if f.buy.said ~= label then
		f.buy.said = label
		f.buy:SetText(label)
		local fs = f.buy:GetFontString()
		if fs then Kit.Fit(fs, fs:GetText()) end
	end
	f.buy:SetEnabled(enabled and not Blocked() and true or false)
	local n, finds = d.count or 1, ns.SnipeCount()
	-- one line; a name too long for it at 11 takes two
	f.name:SetWordWrap(false)
	Kit.Fit(f.name, (ns.ColouredName(d.link, d.name, d.id) or "?") .. (n > 1 and " |cff9d9180×" .. n .. "|r" or ""), 11)
	f.name:SetWordWrap((f.name.GetUnboundedStringWidth and f.name:GetUnboundedStringWidth() or f.name:GetStringWidth() or 0) > M.ROOM)
	f.cost:SetText(ns.Money(d.price or 0))
	local group = d.mode == "group" and d.c or nil -- (GroupSnipe.lua)
	f.pays:SetText(ns.Money(group and group.price or d.vendor or 0))
	Kit.Fit(f.paysLabel, group and L["Sells at about"] or L["Vendor pays"])
	Kit.Fit(f.what, group and L["Expected profit"] or L["Certain profit"])
	Kit.Fit(f.line, Kit.Hex(Kit.GREEN) .. (finds == 1 and L["1 find"] or L["%d finds"]:format(finds)) .. "|r · " .. (color == Kit.GREEN and line or title))
end

-- Every tick of the window's clock and with each redraw.
function M.Update()
	if M.edit then return end
	-- the page waits for the find made ready here: let go at once for a search of the Buy side (always yours),
	-- after a few seconds for the Sell side's scan
	if M.Buying() and READY[buy.state] and (P.Resting() or ns.shop and ns.shop.Asking()
		or GetTime() - (buy.t or 0) > M.WAITS and ns.SellBusy and ns.SellBusy()) then M.Release() end
	local on = M.Wanted()
	if not on and not M.frame then return end
	M.Create()
	if on ~= M.frame:IsShown() then
		if on then M.Place() end
		M.frame:SetShown(on)
	end
	if on then Paint() end
end

local function Clamp(s) return max(M.MIN, min(M.MAX, tonumber(s) or 1)) end

-- Where it was left, else to the right of the window (the screen's edge keeps it whole).
function M.Place()
	local f, pos = M.frame, type(db.miniPos) == "table" and db.miniPos or nil
	local s = Clamp(db.miniScale)
	f:SetScale(s)
	f:ClearAllPoints()
	if pos and tonumber(pos[1]) and tonumber(pos[2]) then
		f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", pos[1] / s, pos[2] / s)
	elseif ns.ui then
		f:SetPoint("TOPLEFT", ns.ui, "TOPRIGHT", 8, 0)
	else
		f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
	end
end

-- The top left corner in the screen's own units, so that it stays with another size.
local function Save()
	local f = M.frame
	local x, y = f:GetLeft(), f:GetTop()
	if x and y then db.miniPos = { x * f:GetScale(), y * f:GetScale() } end
end

local function Drag()
	local f, g = M.frame, M.drag
	if not g then return end
	local x = GetCursorPosition()
	local s = Clamp(g.scale * (g.width + x - g.x) / g.width)
	if math.abs(s - 1) < 0.02 then s = 1 end
	if s == f:GetScale() then return end
	db.miniScale = s ~= 1 and s or nil
	M.Place()
end

function M.Create()
	if M.frame then return M.frame end
	local C = ns.C
	local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
	P.art = UI and UI.Art and UI:Art("VendorFloor") or "Interface\\AddOns\\VendorFloor\\Libs\\BencepoUI\\art\\"
	local f = CreateFrame("Frame", "VendorFloorMiniFrame", UIParent, "BackdropTemplate")
	M.frame = f
	f:SetSize(M.W, M.H)
	ns.Flat(f, C.bg, C.line)
	f:SetFrameStrata("HIGH")
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		if UI and UI.Snap then UI:Snap(self) end
		Save()
	end)
	-- the panel takes the mouse: drag, tooltip and right-click menu of the find
	local panel = CreateFrame("Button", nil, f, "BackdropTemplate")
	f.panel = panel
	panel:SetPoint("TOPLEFT", 9, -9)
	panel:SetPoint("BOTTOMRIGHT", -9, 9)
	panel:RegisterForClicks("RightButtonUp")
	panel:RegisterForDrag("LeftButton")
	panel:SetScript("OnDragStart", function() f:StartMoving() end)
	panel:SetScript("OnDragStop", function() f:GetScript("OnDragStop")(f) end)
	panel:SetScript("OnClick", function(self) if M.shown then ns.DealMenu(self, M.shown) end end)
	panel:SetScript("OnEnter", function(self) if M.shown then ns.DealTip(self, M.shown) end end)
	panel:SetScript("OnLeave", function() GameTooltip:Hide() end)
	-- without a find: the ring, what it does and how far the pause is
	f.ring = panel:CreateTexture(nil, "ARTWORK")
	f.ring:SetTexture(P.art .. "ring")
	f.ring:SetSize(76, 76)
	f.ring:SetPoint("TOP", 0, -20)
	f.mark = panel:CreateTexture(nil, "OVERLAY")
	f.mark:SetTexture(ns.SNIPE_ICON)
	f.mark:SetSize(39, 39)
	f.mark:SetPoint("CENTER", f.ring)
	f.title = Kit.Text(panel, { size = 14, justify = "CENTER", width = M.ROOM })
	f.title:SetPoint("TOP", 0, -106)
	f.track = panel:CreateTexture(nil, "ARTWORK")
	f.track:SetColorTexture(C.well[1], C.well[2], C.well[3], 1)
	f.track:SetSize(M.BAR, 3)
	f.track:SetPoint("TOP", 0, -130)
	f.fill = panel:CreateTexture(nil, "OVERLAY")
	f.fill:SetColorTexture(Kit.GREEN[1], Kit.GREEN[2], Kit.GREEN[3], 1)
	f.fill:SetHeight(3)
	f.fill:SetPoint("LEFT", f.track)
	f.say = Kit.Text(panel, { color = C.muted, justify = "CENTER", width = M.ROOM, wrap = true })
	f.say:SetPoint("TOP", 0, -141)
	-- with one: icon and profit, the name, the two prices, the button over the whole width
	f.icon = panel:CreateTexture(nil, "ARTWORK")
	f.icon:SetSize(54, 54)
	f.icon:SetPoint("TOPLEFT", 10, -10)
	f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	f.what = Kit.Text(panel, { color = C.muted, width = M.ROOM - 64 })
	f.what:SetPoint("TOPLEFT", 74, -28)
	Kit.Fit(f.what, L["Certain profit"])
	f.profit = Kit.Text(panel, { size = 18, width = M.ROOM - 64 })
	f.profit:SetPoint("TOPLEFT", 74, -42)
	f.name = Kit.Text(panel, { size = 15, width = M.ROOM })
	f.name:SetPoint("LEFT", panel, "TOPLEFT", 10, -83)
	local function Price(y, text)
		local amount = Kit.Text(panel, { size = 12, justify = "RIGHT" })
		amount:SetPoint("TOPRIGHT", -10, y)
		local label = Kit.Text(panel, { size = 12, color = C.muted, width = 90 })
		label:SetPoint("TOPLEFT", 10, y)
		Kit.Fit(label, text)
		return amount, label
	end
	local costLabel, paysLabel
	f.cost, costLabel = Price(-101, L["Buy"])
	f.pays, paysLabel = Price(-117, L["Vendor pays"])
	f.paysLabel = paysLabel
	f.line = Kit.Text(panel, { color = C.muted, width = M.ROOM })
	f.line:SetPoint("TOPLEFT", 10, -135)
	f.buy = ns.FlatButton(panel, M.ROOM, 34, "primary")
	f.buy:SetPoint("BOTTOM", 0, 10)
	f.buy:SetScript("OnClick", M.Click)
	local said = f.buy:GetFontString()
	if said then
		said:SetWidth(M.ROOM - 10)
		said:SetWordWrap(false)
	end
	f.withFind = { f.icon, f.what, f.profit, f.name, f.cost, costLabel, f.pays, paysLabel, f.line, f.buy }
	local function Small(icon, x, tip, onClick)
		local b = CreateFrame("Button", nil, panel)
		b:SetSize(22, 22)
		b:SetPoint("TOPRIGHT", x, -4)
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetTexture(P.art .. icon)
		b.icon:SetSize(14, 14)
		b.icon:SetPoint("CENTER")
		b.icon:SetVertexColor(C.muted[1], C.muted[2], C.muted[3], 1)
		b:SetScript("OnClick", onClick)
		b:SetScript("OnEnter", function(self)
			self.icon:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			for i, text in ipairs(tip()) do
				if i == 1 then GameTooltip:AddLine(text) else GameTooltip:AddLine(text, 1, 1, 1, true) end
			end
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function(self)
			self.icon:SetVertexColor(C.muted[1], C.muted[2], C.muted[3], 1)
			GameTooltip:Hide()
		end)
		return b
	end
	f.close = Small("close", -4, function()
		return { L["Close"], L["It comes back when you start sniping or open the auction house again. For good: Settings > Snipe."] }
	end, function() M.closed = true M.Update() end)
	f.pause = Small("pause", -28, function() return { db.loop and L["Stop"] or L["Start sniping"] } end, function()
		if db.loop then
			M.held = true
			P.Stop()
		else
			P.Start()
		end
		M.Update()
	end)
	-- the grip
	local g = CreateFrame("Button", nil, f)
	f.grip = g
	g:SetSize(12, 12)
	g:SetPoint("BOTTOMRIGHT")
	g:SetFrameLevel(f:GetFrameLevel() + 10)
	for _, state in ipairs({ { "Normal", "Up" }, { "Pushed", "Down" }, { "Highlight", "Highlight" } }) do
		g["Set" .. state[1] .. "Texture"](g, "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-" .. state[2])
		g["Get" .. state[1] .. "Texture"](g):SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)
	end
	local function Stop(self)
		self:SetScript("OnUpdate", nil)
		M.drag = nil
	end
	g:SetScript("OnMouseDown", function(self, button)
		if button ~= "LeftButton" then return end
		Save() -- the corner that stays
		M.drag = { x = GetCursorPosition(), width = f:GetWidth() * f:GetEffectiveScale(), scale = f:GetScale() }
		self:SetScript("OnUpdate", Drag)
	end)
	g:SetScript("OnMouseUp", Stop)
	g:SetScript("OnHide", Stop)
	g:SetScript("OnDoubleClick", function(self)
		Stop(self)
		Save()
		db.miniScale = nil
		M.Place()
	end)
	g:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
		GameTooltip:AddLine(L["Drag to resize, double-click to reset"])
		GameTooltip:Show()
	end)
	g:SetScript("OnLeave", function() GameTooltip:Hide() end)
	f:Hide()
	-- the game's Edit Mode: shown there as it looks without a find
	if UI and UI.EditMode then
		UI:EditMode(f, { addon = "VendorFloor", label = "VendorFloor: " .. L["Snipe"],
			onEnter = function()
				if InCombatLockdown() or db.miniSnipe == false then return false end
				M.edit = true
				M.Place()
				Paint()
				f:Show()
			end,
			onExit = function()
				M.edit = nil
				f:Hide()
				M.Update()
			end,
			onMoved = Save })
	end
	return f
end

-- A new visit: it may show again.
function M.Reset() M.closed, M.held = nil, nil end

local login = CreateFrame("Frame")
login:RegisterEvent("PLAYER_LOGIN")
login:SetScript("OnEvent", function() if db then M.Create() end end)
