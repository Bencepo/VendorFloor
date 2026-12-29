-- VendorFloor: the item card (2.1; Ben, Dec 29): one item, every way to turn it into gold with what is left after
-- the cut and the deposits, the best first, and what is known about it. Opened by a right-click in the lists.
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.

local _, ns = ...
local ceil, floor, max = math.ceil, math.floor, math.max
local L = ns.L
local Kit = ns.Kit
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)

local K = {}
ns.Card = K
K.W, K.EVERY = 640, 1

-- The Sell row of the item when it is in the bags, else one made for the calculation.
local function RowOf(o)
	for _, r in ipairs(ns.sell and ns.sell.rows or {}) do
		if r.id == o.id and (not o.name or r.name == o.name) then return r, true end
	end
	local base, _, _, _, _, _, _, stack = ns.GetItemInfo(o.id)
	local name = o.name or base or ("item:" .. o.id)
	return { key = "card:" .. o.id .. ":" .. name, id = o.id, name = name, link = o.link, count = 1, itemKey = o.key,
		variant = base and name ~= base or nil, commodity = o.commodity or (tonumber(stack) or 1) > 1 or nil }, false
end

-- o: { id, name, link, key (the auction house's item key), commodity }. All amounts per unit.
function K.Data(o)
	local row, mine = RowOf(o)
	local p = ns.SellPlan(row)
	local key = ns.OwnKey(row)
	local d = { id = o.id, name = row.name, link = row.link or o.link, row = row, mine = mine, plan = p, ways = {} }
	d.bags = mine and row.count or 0
	if ns.Groups and ns.Groups.Stock then
		local here, mail, up = ns.Groups.Stock.Of({ id = o.id, name = row.name, mat = row.commodity, commodity = row.commodity })
		d.bags, d.mail, d.up = here, mail, up
	end
	-- what one cost: the purchases of the Buy side, else Market Flips
	local held = max(d.bags + (d.mail or 0) + (d.up or 0), 1)
	local n, cost = 0, 0
	if key and ns.Paid then n, cost = ns.Paid.Of(key, held) end
	if n > 0 then
		d.paid = floor(cost / n + 0.5)
	elseif ns.FlipHolding then
		local units, each = ns.FlipHolding(o.id)
		if units and each then d.paid = floor(each + 0.5) end
	end
	d.fees = key and ns.FeesLost and (ns.FeesLost(key, held)) or 0
	local h = key and ns.SellHistory and ns.SellHistory(key) or nil
	d.sold, d.expired = h and h.sold or 0, h and h.expired or 0
	d.low, d.lowOld, d.usual = p.low or p.ignored, p.lowOld, p.robust or p.mv

	local vendor = max(ns.VendorPrice(row.link or o.id) or 0, 0)
	local function Way(kind, net, w)
		w = w or {}
		w.kind, w.net = kind, floor(net)
		w.gain = d.paid and w.net - d.paid or nil
		d.ways[#d.ways + 1] = w
		return w
	end
	local ask = p.vendor and p.ahPrice or not p.vendor and p.price or nil
	if ask then
		-- the deposit comes back with a sale: only the tries before it cost one each
		local hours = ns.Groups and ns.Groups.Learn and (ns.Groups.Learn.Of(o.id, row.name)) or nil
		local each = (p.deposit or 0) / max(p.units or 1, 1)
		local tries = hours and max(ceil(hours / (ns.SellHours(ns.SellDuration(o.id)) or 2)) - 1, 0) or 0
		Way("ah", ask * (ns.AH_CUT or 0.95) - each * tries, { price = ask, hours = hours, lost = each * tries })
	end
	local de = not row.commodity and ns.DisenchantValue and ns.DisenchantValue(row.link or o.id) or nil
	if de and de > 0 then Way("de", de, { able = ns.KnowsDisenchant ~= nil and ns.KnowsDisenchant() or false }) end
	if vendor > 0 then Way("vendor", vendor) end
	-- the best one you can go yourself; what the Sell tab decided about giving up stands
	local function Rank(w)
		if w.kind == "de" and not w.able then return -1 end
		if w.kind == "ah" and p.vendor then return 0 end
		return w.net
	end
	local order = { ah = 1, de = 2, vendor = 3 }
	table.sort(d.ways, function(a, b)
		local x, y = Rank(a), Rank(b)
		if x ~= y then return x > y end
		return order[a.kind] < order[b.kind]
	end)
	d.best = d.ways[1] and Rank(d.ways[1]) > 0 and d.ways[1] or nil
	return d
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------

local ART = "Interface\\AddOns\\VendorFloor\\Libs\\BencepoUI\\art\\"
local WAYS = { ah = { "gavel", L["Auction house"] }, de = { "sparkle", L["Disenchant"] }, vendor = { "coin", L["Vendor"] } }

local function WayText(w)
	if w.kind == "ah" then
		local price = Kit.Money(w.price)
		return w.hours and L["%s, sells in about %d h"]:format(price, max(floor(w.hours + 0.5), 1)) or price
	elseif w.kind == "de" then
		return w.able and L["average of the materials"] or L["needs Enchanting"]
	end
	return L["at once"]
end

local function Build()
	local C = ns.C
	local w = ns.DialogWindow("VendorFloorItemCard", K.W, 340)
	local y = -(w.dy or 0)
	w:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
	w:SetToplevel(true)
	w.title:SetText(L["Item card"])
	w.icon = w:CreateTexture(nil, "ARTWORK")
	w.icon:SetSize(34, 34)
	w.icon:SetPoint("TOPLEFT", 16, y - 34)
	w.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	w.name = Kit.Text(w, { template = "GameFontNormalLarge" })
	w.name:SetPoint("TOPLEFT", 60, y - 34)
	w.name:SetPoint("RIGHT", -16, 0)
	w.have = Kit.Text(w, { color = C.muted })
	w.have:SetPoint("TOPLEFT", w.name, "BOTTOMLEFT", 0, -3)
	w.have:SetPoint("RIGHT", -16, 0)
	local half = floor((K.W - 42) / 2)
	local left, right = Kit.Panel(w, C.panel), Kit.Panel(w, C.panel)
	left:SetPoint("TOPLEFT", 16, y - 78)
	left:SetSize(half, 156)
	right:SetPoint("TOPLEFT", left, "TOPRIGHT", 10, 0)
	right:SetSize(half, 156)
	w.ways, w.facts = {}, {}
	for i = 1, 3 do
		local r = CreateFrame("Frame", nil, left, "BackdropTemplate")
		r:SetHeight(46)
		r:SetPoint("TOPLEFT", 5, -5 - (i - 1) * 50)
		r:SetPoint("RIGHT", -5, 0)
		r.icon = r:CreateTexture(nil, "ARTWORK")
		r.icon:SetSize(18, 18)
		r.icon:SetPoint("LEFT", 9, 0)
		r.net = Kit.Text(r, { template = "GameFontHighlight", justify = "RIGHT", width = 96 })
		r.net:SetPoint("TOPRIGHT", -8, -8)
		r.gain = Kit.Text(r, { justify = "RIGHT", width = 96 })
		r.gain:SetPoint("BOTTOMRIGHT", -8, 8)
		r.label = Kit.Text(r, { template = "GameFontHighlight" })
		r.label:SetPoint("TOPLEFT", 36, -8)
		r.label:SetPoint("RIGHT", r.net, "LEFT", -6, 0)
		r.sub = Kit.Text(r, { color = C.muted })
		r.sub:SetPoint("BOTTOMLEFT", 36, 8)
		r.sub:SetPoint("RIGHT", r.net, "LEFT", -6, 0)
		w.ways[i] = r
	end
	w.none = Kit.Text(left, { color = C.muted, justify = "CENTER", wrap = true })
	w.none:SetPoint("LEFT", 16, 0)
	w.none:SetPoint("RIGHT", -16, 0)
	w.none:SetText(L["No price yet. A search or a full scan brings one."])
	for i = 1, 6 do
		local f = { name = Kit.Text(right, { color = C.muted }), value = Kit.Text(right, { justify = "RIGHT", width = 120 }) }
		f.value:SetPoint("TOPRIGHT", -12, -10 - (i - 1) * 23)
		f.name:SetPoint("TOPLEFT", 12, -10 - (i - 1) * 23)
		f.name:SetPoint("RIGHT", f.value, "LEFT", -6, 0)
		w.facts[i] = f
	end
	w.strip = ns.HistoryStrip(w)
	w.strip:SetPoint("TOPLEFT", left, "BOTTOMLEFT", 0, -10)
	w.strip:SetPoint("TOPRIGHT", right, "BOTTOMRIGHT", 0, -10)
	w.sell = ns.FlatButton(w, 120, 26, "primary")
	w.sell:SetText(L["Open on Sell"])
	w.sell:SetScript("OnClick", function() K.OpenSell() end)
	w.search = ns.FlatButton(w, 120, 26)
	w.search:SetText(L["Search auctions"])
	w.search:SetScript("OnClick", function() K.OpenSearch() end)
	for _, b in ipairs({ w.sell, w.search }) do if ns.FitButton then ns.FitButton(b, 120) end end
	w.search:SetPoint("BOTTOMRIGHT", -16, 14)
	w.sell:SetPoint("RIGHT", w.search, "LEFT", -8, 0)
	-- prices of a search under way come in while it is open
	local wait = 0
	w:SetScript("OnUpdate", function(_, passed)
		wait = wait + passed
		if wait < K.EVERY then return end
		wait = 0
		K.Paint()
	end)
	K.win = w
	return w
end

function K.Paint()
	local w, C = K.win, ns.C
	if not (w and K.item and db) then return end
	local d = K.Data(K.item)
	K.data = d
	local icon = select(10, ns.GetItemInfo(d.id)) or C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(d.id)
	w.icon:SetTexture(icon or 134400)
	Kit.Fit(w.name, ns.ColouredName(d.link, d.name, d.id))
	local have = {}
	if d.bags > 0 then have[#have + 1] = L["%d in your bags"]:format(d.bags) end
	if (d.mail or 0) > 0 then have[#have + 1] = L["%d in the mail"]:format(d.mail) end
	if (d.up or 0) > 0 then have[#have + 1] = L["%d in the auction house"]:format(d.up) end
	Kit.Fit(w.have, have[1] and table.concat(have, ", ") or L["You have none of it. Amounts are per unit."])
	for i, r in ipairs(w.ways) do
		local way = d.ways[i]
		r:SetShown(way ~= nil)
		if way then
			local best, dim = way == d.best, way.kind == "de" and not way.able
			ns.Flat(r, best and C.well or C.panel, best and C.gold or C.panel)
			r.icon:SetTexture(ART .. WAYS[way.kind][1])
			local col = best and C.gold or C.muted
			r.icon:SetVertexColor(col[1], col[2], col[3], 1)
			r.label:SetText(WAYS[way.kind][2])
			Kit.Fit(r.sub, WayText(way))
			r.net:SetText(Kit.Money(way.net))
			r.gain:SetText(way.gain and ns.Gain(way.gain) or "")
			r:SetAlpha(dim and 0.5 or 1)
		end
	end
	w.none:SetShown(d.ways[1] == nil)
	local facts = {
		{ L["You paid"], d.paid and Kit.Money(d.paid) or "–" },
		{ L["Lost deposits"], d.fees > 0 and Kit.Money(d.fees) or "–" },
		{ d.lowOld and L["Last lowest price"] or L["Cheapest now"], d.low and Kit.Money(d.low) or "–" },
		{ L["Usual price"], d.usual and Kit.Money(d.usual) or "–" },
		{ L["Yours: sold / ran out"], d.sold + d.expired > 0 and ("%d / %d"):format(d.sold, d.expired) or "–" },
		{ L["The Sell tab says"], d.plan.vendor and (d.plan.deOut and L["disenchant"] or L["vendor"]) or d.plan.price and Kit.Money(d.plan.price) or "–" },
	}
	for i, f in ipairs(w.facts) do
		Kit.Fit(f.name, facts[i][1])
		Kit.Fit(f.value, facts[i][2])
	end
	-- the history is kept by item: a variant's would be another item's
	w.strip:SetShown(not d.row.variant)
	if not d.row.variant then w.strip:SetItem(d.id) end
	w.sell:SetShown(d.mine and ns.FeatureOn("sell"))
	w.search:SetShown(ns.FeatureOn("buy"))
	w.sell:SetEnabled(ns.ahOpen and true or false)
	w.search:SetEnabled(ns.ahOpen and true or false)
end

function K.OpenSell()
	local d = K.data
	if not (d and d.mine and ns.ahOpen) then return end
	ns.SetSellPage("sell")
	if ns.Side() ~= "sell" then ns.SetSide("sell") end
	for _, r in ipairs(ns.sell.rows) do
		if r.id == d.id and r.name == d.name then
			ns.sell.sel, ns.sell.top = r, nil
			ns.SellSearch(r)
			break
		end
	end
	K.win:Hide()
	ns.RefreshWindow()
end

function K.OpenSearch()
	local d = K.data
	if not (d and ns.ahOpen) then return end
	if d.row.variant then
		ns.shop.SearchExact(d.id, d.name, (ns.GetItemInfo(d.id)))
	else
		Kit.OpenListings(d.id, d.name)
	end
	K.win:Hide()
end

-- Any list: { id, name, link, key, commodity }.
function ns.ShowCard(o)
	if not (db and o and tonumber(o.id)) then return end
	local name = type(o.link) == "string" and o.link:match("|h%[(.-)%]|h") or o.name
	K.item = { id = tonumber(o.id), name = name ~= "" and name or nil, link = type(o.link) == "string" and o.link or nil,
		key = type(o.key) == "table" and o.key or nil, commodity = o.commodity }
	local w = K.win or Build()
	K.Paint()
	w:Show()
	w:Raise()
end
