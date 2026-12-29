-- VendorFloor: Today (2.1; Ben, Dec 29): what is worth doing now, over every way VendorFloor earns, the most gold
-- first. It only counts and leads there; posting, buying and crafting stay the player's clicks.
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.

local _, ns = ...
local floor, max, min = math.floor, math.max, math.min
local L = ns.L
local Kit = ns.Kit
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)

local T = {}
ns.Today = T
local CUT = ns.AH_CUT or 0.95

-- The share of a gain that comes within a day.
local function Day(hours) return hours and hours > 24 and 24 / hours or 1 end
local function Hours(id, name)
	local learn = ns.Groups and ns.Groups.Learn
	return learn and (learn.Of(id, name)) or nil
end

-- Each of them: units to do, gold expected within a day, the best single item; nil without any.
local function Post()
	if not ns.FeatureOn("sell") then return nil end
	local n, gold, top, best = ns.SellTodo(), 0, nil, 0
	if n == 0 then return nil end
	for _, r in ipairs(ns.sell.rows) do
		local p = r.plan
		if p and p.price and not (p.vendor or p.hold or p.waits) and not (r.posted or ns.sell.handled[r.key]) then
			-- over what it cost, or over what the merchant pays (the break-even holds either)
			local gain = max(p.price - (p.breakEven or 0), 0) * CUT * (p.post or 1) * (r.commodity and 1 or r.count or 1) * Day(Hours(r.id, r.name))
			gold = gold + gain
			if gain > best then top, best = r.name, gain end
		end
	end
	return { key = "post", n = n, gold = gold, top = top }
end

local function Finds()
	local G = ns.Groups
	if not (G and G.Counts and ns.FeatureOn("buy")) then return nil end
	-- a scan the groups were not evaluated for yet (that happens when their page opens): the way there, no number
	local r, scan = G.result, G.Scan and G.Scan.Here()
	if scan and not (r and (r.scan == scan.time or not r.scan and (r.at or 0) >= scan.time)) then return { key = "groups", n = 0 } end
	-- neither a scan nor a search this session (Ben, Dec 29: the list was short and did not say why)
	if not r then return not (G.run or ns.full and ns.full.active) and { key = "scan", n = 0, say = L["no finds for your groups yet"] } or nil end
	local n, gold, top, best = 0, 0, nil, 0
	-- all finds of the list, whichever group is clicked on the page
	for _, c in ipairs(r.list or {}) do
		if G.Counts(c) then
			local gain = max(G.Profit(c, c.unit) or 0, 0) * (c.de and 1 or Day(Hours(c.id, c.name)))
			n, gold = n + 1, gold + gain
			if gain > best then top, best = c.name, gain end
		end
	end
	return n > 0 and { key = "groups", n = n, gold = gold, top = top } or nil
end

local function Snipes()
	local n, gold, top, best = 0, 0, nil, 0
	for _, d in ipairs(ns.View and ns.View("vendor") or {}) do
		local gain = max(d.profit or 0, 0)
		n, gold = n + 1, gold + gain
		if gain > best then top, best = d.name, gain end
	end
	return n > 0 and { key = "snipe", n = n, gold = gold, top = top } or nil
end

-- The recipes short of the stock set for them (CraftPlan.lua).
local function Craft()
	if not (ns.CraftPlan and ns.CraftPlan.ShortList and ns.FeatureOn("buy")) then return nil end
	local n, gold, top, best = 0, 0, nil, 0
	for _, e in ipairs(ns.CraftPlan.ShortList()) do
		local gain = max(e.c.profit or 0, 0) * e.crafts * Day(Hours(e.c.out, e.c.name))
		n, gold = n + e.crafts, gold + gain
		if gain > best then top, best = e.c.name, gain end
	end
	return n > 0 and { key = "craft", n = n, gold = gold, top = top } or nil
end

local function Vendor()
	local n = ns.SellableUnits and ns.SellableUnits() or 0
	if n == 0 then return nil end
	local gold, left = 0, n
	for id, b in pairs(db.bought or {}) do
		local units = min(b.units or 0, left)
		if units > 0 then
			gold, left = gold + max((ns.VendorPrice(id) or 0) - b.cost / b.units, 0) * units, left - units
		end
	end
	return { key = "vendor", n = n, gold = gold }
end

local function Disenchant()
	local n, gold = 0, 0
	for _, it in ipairs(ns.BasketContents and ns.BasketContents() or {}) do
		n, gold = n + 1, gold + (ns.DisenchantValue and ns.DisenchantValue(it.link or it.id) or 0)
	end
	return n > 0 and { key = "de", n = n, gold = gold, value = true } or nil
end

local function Mail()
	local n = ns.mailWaiting or 0
	if n > 0 or HasNewMail ~= nil and HasNewMail() == true then return { key = "mail", n = n } end
end

function T.Data()
	local list, sum = {}, 0
	for _, fn in ipairs({ Post, Finds, Snipes, Craft, Vendor, Disenchant, Mail }) do
		local e = fn()
		if e then
			if e.gold then e.gold = floor(e.gold + 0.5) end
			if not e.value then sum = sum + (e.gold or 0) end -- the materials' value is no profit
			list[#list + 1] = e
		end
	end
	local order = { mail = 0, post = 1, groups = 2, snipe = 3, craft = 4, vendor = 5, de = 6, scan = 7 }
	table.sort(list, function(a, b)
		-- the mail first: what it holds is part of the rest
		if (a.key == "mail") ~= (b.key == "mail") then return a.key == "mail" end
		if (a.gold or 0) ~= (b.gold or 0) then return (a.gold or 0) > (b.gold or 0) end
		return order[a.key] < order[b.key]
	end)
	return list, sum
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------

local function ToSell()
	ns.SetSellPage("sell")
	if ns.Side() ~= "sell" then ns.SetSide("sell") end
	if ns.SellTop then ns.SellTop() end
end

local KINDS = {
	mail = { "bag", L["Collect your mail"], L["At the mailbox: collect what you bought and what sold."] },
	post = { "gavel", L["Post"], L["On Sell: post what is worth it, one click each."], ToSell },
	groups = { "layers", L["Buy from your groups"], L["The finds of your last search or full scan."], function() ns.ShowBuyTab("Groups") end },
	scan = { "scan", L["Full scan"], L["Click \"Full scan\" at the top of the window: it finds what is worth buying for your groups."], function() ns.ShowBuyTab("Groups") end },
	snipe = { "target", L["Buy below the vendor price"], L["On Snipe: look for the next finds."], function() ns.SetSide("buy") end },
	craft = { "flame", L["Craft for your stock"], L["What is missing of the stock you set for a recipe (right-click it under Buy > Crafting)."], function() ns.ShowCraft() end },
	vendor = { "coin", L["Sell to a merchant"], L["At a merchant: sell what you bought below the vendor price."] },
	de = { "sparkle", L["Disenchant"], L["What the materials of your disenchant basket bring. Not a profit: what you paid is not taken off."], function() ns.ToggleBasket() end, true },
}

local function Build()
	local C = ns.C
	local w = ns.DialogWindow("VendorFloorToday", 500, 330)
	local y = -(w.dy or 0)
	w:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
	w:SetToplevel(true)
	w.title:SetText(L["Today"])
	w.list = Kit.Table(w, {
		{ title = L["Worth doing now"] },
		{ title = L["Number"], width = 70, justify = "RIGHT" },
		{ title = L["Within a day"], width = 120, justify = "RIGHT" },
	}, 34)
	w.list:SetPoint("TOPLEFT", 16, y - 36)
	w.list:SetPoint("BOTTOMRIGHT", -16, 40)
	w.sum = Kit.Text(w, { template = "GameFontHighlight" })
	w.sum:SetPoint("BOTTOMLEFT", 18, 16)
	w.sum:SetPoint("RIGHT", -18, 0)
	Kit.Color(w.sum, C.text)
	local wait = 0
	w:SetScript("OnUpdate", function(_, passed)
		wait = wait + passed
		if wait < 2 then return end
		wait = 0
		T.Paint()
	end)
	T.win = w
	return w
end

function T.Paint()
	local w = T.win
	if not (w and db) then return end
	local list, sum = T.Data()
	local art = "Interface\\AddOns\\VendorFloor\\Libs\\BencepoUI\\art\\"
	local rows = {}
	for i, e in ipairs(list) do
		local k = KINDS[e.key]
		local open = k[4] and (k[5] or ns.ahOpen) and k[4] or nil
		rows[i] = { icon = art .. k[1], cells = { k[2], e.n > 0 and tostring(e.n) or "", e.gold and Kit.Money(e.gold) or "–" },
			subs = { e.top and L["best: %s"]:format(e.top) or e.say or "", "", "" },
			onClick = function() if open then open() end end,
			tip = function() return { k[2], k[3], open and L["Click: go there."] or k[4] and L["The auction house must be open."] or nil } end }
	end
	w.list:SetRows(rows)
	w.list:SetEmpty(L["Nothing to do right now. A full scan finds new work."])
	Kit.Fit(w.sum, L["Expected within a day: %s"]:format(Kit.Money(sum)))
end

function ns.ToggleToday()
	if not db then return end
	local w = T.win or Build()
	if w:IsShown() and T.open then
		T.open = nil
		w:Hide()
		return
	end
	T.open = true
	T.Paint()
	w:Show()
	w:Raise()
end

if type(ns.MENU_ENTRIES) == "table" then
	table.insert(ns.MENU_ENTRIES, 1, { L["Today"], function() ns.ToggleToday() end, "clock" })
end
