-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- The Waylaid tab of the Buy side (#101, #119, Ben's approved pictures vendorfloor-waylaid.png and
-- vendorfloor-waylaid-goal.png): Waylaid Crates | Craftsman's Writs | Goal planner. The data, the
-- prices and the plan come from WaylaidData.lua; this file only draws them.

local _, ns = ...
local floor, max, min = math.floor, math.max, math.min
local tsort, tconcat = table.sort, table.concat
local L = ns.L or setmetatable({}, { __index = function(_, key) return key end })
local W, Kit = ns.Waylaid, ns.Kit
local DisplayName = W.DisplayName
local compactPlan = ns.WaylaidLocale and ns.WaylaidLocale.compactPlan
local sep = ns.WaylaidLocale and ns.WaylaidLocale.separator or " · "

-- Keep the distinguishing part visible in the list. Tooltips use the full client name.
local function ListName(name)
	return ns.WaylaidLocale and W.ShortName(name) or name
end

local CRATE_ICON = 132761 -- a crate, for crates whose item the client has not loaded
local view = { mode = 1, sort = "per", desc = false, open = {} }
local ui

local function C() return ns.C end

local function Icon(id)
	return id and C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id) or nil
end

local function Ago(at, short)
	if not at then return L["never"] end
	local s = max((time() - at), 0)
	if s < 90 then return short and short.now or L["just now"] end
	if s < 5400 then return (short and short.min or L["%d min ago"]):format(floor(s / 60 + 0.5)) end
	if s < 129600 then return (short and short.hour or L["%d h ago"]):format(floor(s / 3600 + 0.5)) end
	return (short and short.day or L["%d days ago"]):format(floor(s / 86400 + 0.5))
end

local function Est(text, est) return est and ("~" .. text) or text end

-- "NPC, Zone" or the zone alone (round 8: where a crate or writ is handed in).
local function PlaceText(npc, zone)
	if not zone then return L["unknown place"] end
	zone = W.DisplayZone(zone)
	return npc and (npc .. ", " .. zone) or zone
end
local MAP_ICON = "Interface\\Icons\\INV_Misc_Map_01"
local RECEIPT_ICON = "Interface\\Icons\\INV_Misc_Note_02"

-- Between two stops of the route: a small chevron (round 10: the game font has no arrow sign, Ben's
-- screenshot showed empty boxes for "→").
local function RouteSep()
	local lib = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
	local art = lib and lib.Art and lib:Art("VendorFloor")
	if type(art) == "string" then return " |T" .. art .. "chevron_right:10:10:0:0|t " end
	return " > "
end
W.RouteSep = RouteSep

local function MatText(mats)
	local parts = {}
	for _, m in ipairs(mats or {}) do parts[#parts + 1] = ("%d× %s"):format(m.need, DisplayName(m.id, m.name)) end
	return tconcat(parts, ", ")
end

local function SourceText(c)
	if c.source == "quest" then return L["Requirements from the quest log"] end
	if c.source == "wowhead" then return L["Requirements from Wowhead"] end
	return L["Requirements from the item's tooltip"]
end

-- Where the favor and reputation numbers come from: the player's own turn-ins, the game, Wowhead.
local function NumbersText(c)
	local w = W.DB()
	if w and (W.Avg(w.favorOf, c.key) or W.Avg(w.repOf, c.key)) then return L["Rewards learned from your turn-ins"] end
	if c.dataSrc == "wowhead" then return L["Rewards from Wowhead"] end
	if c.dataSrc == "tooltip" then return L["Rewards from the item's tooltip"] end
	return L["Rewards estimated from the community guides"]
end

---------------------------------------------------------------------------
-- Crates and writs
---------------------------------------------------------------------------

local function BagText(m)
	if not m or (m.fromBags or 0) <= 0 then return "" end
	return L["In your bags"] .. " " .. m.fromBags .. "/" .. m.need
end

local function Missing(id, need)
	return W.DB().use.bags and max(0, need - W.InBags(id)) or need
end

-- Bags may have changed since this option was drawn.
local function OpenMissing(opt)
	for _, m in ipairs(opt.mats) do
		local count = Missing(m.id, m.need)
		if count > 0 then return Kit.OpenListings(m.id, DisplayName(m.id, m.name), count) end
	end
	W.status = L["In your bags"] .. sep .. MatText(opt.mats)
	ns.WaylaidRefresh()
end

local function AddCosts(lines, item, opt)
	local c, price = item.c, item.price
	if not c.quest then
		local text = L["no price yet"]
		if item.owned then
			text = L["In your bags"] .. sep .. Kit.Money(0)
		elseif price then
			local src = W.SrcName(price.browse and "browse" or price.src)
			text = Est(Kit.Money(item.cost), item.est) .. sep .. src
			if price.at then text = text .. sep .. Ago(price.at) end
		end
		lines[#lines + 1] = { c.kind == "writ" and L["Craftsman's Writ"] or L["Waylaid Crate"], text }
	end
	local mat = opt and opt.cost
	local total = mat and item.cost and (mat + item.cost)
	local est = item.est or (opt and opt.est)
	local materials = mat and Est(Kit.Money(mat), opt.est) or L["no price yet"]
	for _, m in ipairs(opt and opt.mats or {}) do
		if m.fromBags > 0 then
			if #opt.mats == 1 then
				materials = BagText(m) .. sep .. materials
			else
				lines[#lines + 1] = { DisplayName(m.id, m.name), BagText(m) }
			end
		end
	end
	lines[#lines + 1] = { L["Materials"], materials }
	lines[#lines + 1] = { L["Total"], total and Est(Kit.Money(total), est) or "–", strong = true }
	if W.DB().netCost then
		local net, cashEst = W.Net(c, total)
		if net then lines[#lines + 1] = { L["Net cost"], Est(W.NetMoney(net), est or cashEst) } end
	end
end

local function CrateTip(r)
	local c = r.c
	local w = W.DB()
	---@type any[]
	local lines = { DisplayName(c.id, c.name), SourceText(c), NumbersText(c) }
	local favorLearned = W.Avg(w.favorOf, c.key)
	AddCosts(lines, r.item, r.options[r.best])
	if r.favor then
		lines[#lines + 1] = { L["Merchant's Favor"], ("%.1f"):format(r.favor) .. (favorLearned and "" or " *") }
	end
	if r.rep then lines[#lines + 1] = { L["Reputation"], ("%d"):format(floor(r.rep + 0.5)) } end
	local npc, zone = W.TurnIn(c)
	if zone then lines[#lines + 1] = { L["Hand in"], PlaceText(npc, zone) } end
	if c.kind == "writ" then
		lines[#lines + 1] = W.WritDone(c) and (Kit.Hex(Kit.RED) .. L["Done already: each writ's quest can be done once."] .. "|r")
			or L["Each writ's quest can be done once: the plan takes it at most once."]
		local need = W.LevelMissing(c)
		if need then lines[#lines + 1] = Kit.Hex(Kit.RED) .. L["Needs level %d: the plan leaves it out."]:format(need) .. "|r" end
	end
	local _, _, _, cashSrc, pouchSrc = W.Cashback(c)
	local cash = w.cash[c.key]
	local function From(src, n)
		if src == "learned" then return n and (" (" .. L["%d turn-ins"]:format(n) .. ")") or "" end
		if src == "wowhead" then return " (" .. L["Wowhead"] .. ")" end
		return ""
	end
	lines[#lines + 1] = { L["Cashback"], r.cash and (Kit.Money(floor(r.cash + 0.5)) .. From(cashSrc, cash and cash[2])) or L["not known yet"] }
	lines[#lines + 1] = { L["Pouch"], r.pouch and (Kit.Money(floor(r.pouch + 0.5)) .. From(pouchSrc)) or L["not known yet"] }
	if pouchSrc == "rank" then
		lines[#lines + 1] = L["Coin Pouch: an estimate, the least a writ of this rank usually pays (up to %s). After %d pouches of your own your average counts."]:format(Kit.Money(W.POUCH_MOST[c.tier or W.Tier(c.name)]), W.POUCH_OWN)
	end
	if not favorLearned and r.favor then
		lines[#lines + 1] = L["* With Performance Bonus as its expected value (rank × 5% chance of double favor)."]
	end
	if r.givesEst then
		lines[#lines + 1] = L["~ Favor or reputation by its rank from the community guides, until your own turn-in tells it."]
	end
	if c.amountUnknown then
		lines[#lines + 1] = L["Amount unknown: counted as 1 until you take the writ's quest once (the quest log names the amount)."]
	end
	lines[#lines + 1] = L["Cashback and pouches: learned from your own turn-ins, else estimated."]
	lines[#lines + 1] = L["Click: show every way to fill it."]
	if c.id and not c.quest then lines[#lines + 1] = L["Shift-click to view this item's auctions."] end
	return lines
end

local function OptionTip(o)
	---@type any[]
	local lines = { MatText(o.opt.mats) }
	for _, m in ipairs(o.mats or o.opt.mats or {}) do
		local name = DisplayName(m.id, m.name)
		local p = m.id and W.PriceInfo(m.id)
		if #o.opt.mats == 1 and (m.fromBags or 0) >= m.need then
			AddCosts(lines, o.item, o)
			return lines
		end
		if p then
			local src = p.browse and L["browse scan"]
				or ({ full = L["full scan"], listing = L["fast scan"], low = L["latest low price"], usual = L["usual price"], vendor = L["vendor"] })[p.src] or W.SrcName(p.src)
			lines[#lines + 1] = { name, Est(Kit.Money(p.unit), p.est) .. sep .. src .. (p.at and (sep .. Ago(p.at)) or "") }
		else
			lines[#lines + 1] = { name, L["no price yet: run the fast scan"] }
		end
		if m.craft then lines[#lines + 1] = L["Crafting it is cheaper than buying it."] end
	end
	AddCosts(lines, o.item, o)
	lines[#lines + 1] = L["Click: open the listings."]
	return lines
end

local SORTS = {
	name = function(a, b) return a.label < b.label end,
	cost = function(a, b) return (a.cost or math.huge) < (b.cost or math.huge) end,
	per = function(a, b) return (a.perGain or math.huge) < (b.perGain or math.huge) end,
	net = function(a, b) return (a.net or math.huge) < (b.net or math.huge) end,
}

-- A net cost. Below zero the turn-ins give back more than they cost: that is a profit, shown as one and not as a
-- minus (Ben, Dec 31: "the wrong way round").
local function NetMoney(copper)
	copper = floor(copper + 0.5)
	if copper < 0 then return "+" .. Kit.Money(-copper) .. " " .. ns.MARK.gain end
	return Kit.Money(copper)
end
W.NetMoney = NetMoney

-- Writs show their cost per 100 reputation (round 9: per point it was below a copper, "0c").
local PER_REP = 100

-- Where a row's cost comes from, in a few words under the cost (round 9, Ben: "did you guess the
-- values?"): crafted (your recipe, reagents at their prices), full scan, fast scan, vendor, ...
local function CostSource(best)
	local m = best and best.mats and best.mats[1]
	if not m then return "" end
	if m.craft then return L["crafted"] end
	if (m.fromBags or 0) > 0 and (m.cost or 0) == 0 then return L["in your bags"] end
	local p = m.id and W.PriceInfo(m.id)
	if not p then return "" end
	local key = p.browse and "browse" or p.src
	local loc = ns.WaylaidLocale
	local short = loc and loc.shortSources and loc.shortSources[key]
	if short and p.at then return short .. " " .. Ago(p.at, loc.shortAge) end
	local src = W.SrcName(key)
	return p.at and (src .. sep .. Ago(p.at)) or src
end
W.CostSource = CostSource

local function BuildRows(kind)
	local data = W.Rows(kind)
	for _, r in ipairs(data) do
		r.label = ListName(DisplayName(r.c.id, r.c.name))
		local gain = kind == "writ" and r.rep or r.favor
		r.perGain = r.cost and gain and gain > 0 and r.cost / gain or nil
		if kind == "writ" and r.perGain then r.perGain = r.perGain * PER_REP end
	end
	local cmp = SORTS[view.sort] or SORTS.per
	local field = view.sort == "per" and "perGain" or view.sort
	tsort(data, function(a, b)
		-- Keep unavailable totals below the priced rows in either direction.
		if field ~= "name" and (a[field] == nil) ~= (b[field] == nil) then return a[field] ~= nil end
		if view.desc then return cmp(b, a) end
		return cmp(a, b)
	end)
	local w = W.DB()
	local rows = {}
	local green = Kit.GREEN
	for _, r in ipairs(data) do
		local c = r.c
		local best = r.best and r.options[r.best]
		local open = view.open[c.key] and true or false
		-- writs give reputation only (round 7: no "favor unknown" under them)
		local favorText
		if kind == "writ" then
			favorText = r.rep and (Est(L["+%d reputation"]:format(floor(r.rep + 0.5)), r.givesEst) .. (ns.WaylaidLocale and "" or sep .. L["rep only"])) or L["rep only"]
		else
			favorText = r.favor and Est(L["+%d Merchant's Favor"]:format(floor(r.favor + 0.5)), r.givesEst) or "–"
		end
		if c.amountUnknown then favorText = favorText .. sep .. L["amount unknown"] end
		-- where it is handed in, and a writ already done (round 8)
		local _, zone = W.TurnIn(c)
		if zone and kind == "writ" then favorText = favorText .. sep .. W.DisplayZone(zone) end
		local done = kind == "writ" and W.WritDone(c)
		if done then favorText = Kit.Hex(Kit.RED) .. L["done"] .. "|r" .. sep .. favorText end
		local need = kind == "writ" and not done and W.LevelMissing(c)
		if need then favorText = Kit.Hex(Kit.RED) .. L["from level %d"]:format(need) .. "|r" .. sep .. favorText end
		local netText, netSub = "–", ""
		if w.netCost and r.cost then
			netText = r.net and Est(NetMoney(r.net), r.cashEst or r.est) or "–"
			local back = (r.cash or 0) + (r.pouch or 0)
			if r.cash or r.pouch then
				local what = (r.pouch and not r.cash) and L["Pouch %s"] or L["Cashback %s"]
				netSub = Est(what:format(Kit.Money(floor(back + 0.5))), r.cashEst) .. " " .. ns.MARK.gain
			else
				netSub = L["learned on turn-in"]
			end
		end
		rows[#rows + 1] = {
			cells = { r.label, best and MatText(best.opt.mats) or L["no price yet"], r.cost and Est(Kit.Money(floor(r.cost + 0.5)), r.est) or "–",
				r.perGain and Kit.Money(floor(r.perGain + 0.5)) or "–", netText },
			subs = { favorText, best and best.mats and #best.mats == 1 and BagText(best.mats[1]) or "", CostSource(best), "", netSub },
			-- amounts in coin colours (Ben, Dec 24): no colour over them
			colors = { nil, nil, nil, nil, nil },
			icon = Icon(c.id) or CRATE_ICON, itemID = c.id, open = open, tint = open and { 1, 0.85, 0.4, 0.05 } or nil,
			onClick = function()
				view.open[c.key] = not view.open[c.key] or nil
				ns.WaylaidRefresh()
			end,
			tip = function() return CrateTip(r) end,
		}
		if open then
			for i, o in ipairs(r.options) do
				local first = o.mats and o.mats[1] or o.opt.mats[1]
				local isBest = i == r.best
				local gain = kind == "writ" and r.rep or r.favor
				local total = o.cost and r.item.cost and (o.cost + r.item.cost)
				local per = total and gain and gain > 0 and total / gain * (kind == "writ" and PER_REP or 1)
				local diff = o.cost and r.matCost and o.cost - r.matCost
				local needText = first and ((first.listed and L["%d listed"]:format(first.listed) or L["not scanned"])
					.. sep .. L["%d needed"]:format(first.need)) or ""
				local unitText = first and first.unit and ((first.craft and (L["crafted"] .. " ") or "") .. L["%s / unit"]:format(Kit.Money(first.unit))) or "–"
				if first and (first.fromBags or 0) > 0 then
					local missing = first.need - first.fromBags
					needText = BagText(first)
					if missing > 0 then needText = needText .. sep .. L["%d needed"]:format(missing)
					else unitText = L["In your bags"] end
				end
				local row = {
					indent = 22,
					cells = { MatText(o.opt.mats), #o.opt.mats == 1 and unitText or "", o.cost and Est(Kit.Money(o.cost), o.est) or "–",
						per and Est(Kit.Money(per), o.est or r.item.est) or "–", isBest and L["Best option"] or (diff and ("+ " .. Kit.Money(diff) .. " " .. ns.MARK.dearer) or "–") },
					subs = { #o.opt.mats == 1 and needText or "", "", L["Materials"], "", "" },
					colors = { isBest and green or nil, C().muted, nil, nil, isBest and green or nil },
					icon = first and Icon(first.id) or nil, itemID = first and first.id,
					tint = { 0, 0, 0, 0.18 },
					onClick = function() if first then Kit.OpenListings(first.id, DisplayName(first.id, first.name)) end end,
					tip = function() return OptionTip(o) end,
				}
				-- Keep the exact-name search for a material whose ID is still unknown.
				if first and first.id then row.onClick = function() OpenMissing(o.opt) end end
				rows[#rows + 1] = row
			end
		end
	end
	return rows, data
end

-- The goal of the header bar: the planner's favor goal, else 30 (Ben's answer 14).
local function FavorGoal()
	local w = W.DB()
	if w.goal and w.goal.kind == "favor" and tonumber(w.goal.amount) then return tonumber(w.goal.amount) end
	return 30
end

local function RefreshList()
	local w = W.DB()
	local kind = view.mode == 2 and "writ" or "crate"
	local fresh = W.LearnAll()
	local rows, data = BuildRows(kind)
	ui.data = data
	-- the per column: per favor for crates, per reputation for writs
	ui.list.cols[4].title = kind == "writ" and L["Per 100 rep"] or L["Per favor"]
	ui.list.cols[1].title = kind == "writ" and L["Writ"] or L["Crate"]
	ui.list:SetSort(view.sort, view.desc)
	ui.list:SetRows(rows)
	ui.list:SetEmpty(kind == "writ" and L["No writs known yet. VendorFloor learns them from the game: have a Craftsman's Writ in your bags, accept its quest, or search \"Writ\" on the Search tab."]
		or L["No crates known yet. VendorFloor learns them from the game: have a Waylaid crate in your bags, accept its delivery quest, or search \"Waylaid\" on the Search tab."])
	-- favor progress and the cost to the goal
	local have = W.Favor()
	local goal = FavorGoal()
	local plan = have and have < goal and W.CachedPlan({ kind = "favor", missing = goal - have, crates = true, writs = true, cash = w.netCost,
		bags = w.use.bags, places = w.use.places, crateCost = true }) or nil
	local toGoal = plan and plan.total > 0 and (sep .. L["to goal ≈ %s"]:format(Kit.Money(plan.total))) or ""
	Kit.Fit(ui.favor, L["Merchant's Favor"] .. " " .. Kit.Hex(C().gold) .. (have or "?") .. " / " .. goal .. "|r" .. toGoal)
	ui.bar:SetValue(have and min(have / max(goal, 1), 1) or 0)
	-- new delivery quests (16a)
	if fresh[1] then
		Kit.Fit(ui.hint.text, L["New delivery quests available: %s"]:format(tconcat(fresh, ", ")))
		ui.hint:Show()
	else
		ui.hint:Hide()
	end
	ui.list:SetPoint("TOPLEFT", ui.lists, "TOPLEFT", 0, fresh[1] and -98 or -66)
	ui.fast:SetText(W.fast and L["Stop"] or L["Fast scan"])
	Kit.Fit(ui.foot, W.status and W.status ~= "" and W.status
		or L["Prices from VendorFloor's history · updated %s"]:format(Ago(W.PricesAt())))
	ns.WaylaidProgress(ui.listProg)
end

function W.BuyBest(rows)
	rows = rows or ui.data or {}
	local items = {}
	local mats = W.Materials(rows, true)
	-- nothing priced yet (no best option): every way to fill, so the click still searches
	if not mats[1] then mats = W.Materials(rows) end
	local required, missing = {}, {}
	local function amountFor(id)
		if required[id] then return Missing(id, required[id]) end
	end
	for _, m in ipairs(mats) do
		if m.id then
			required[m.id] = m.need
			m.need = amountFor(m.id)
		end
		if m.need > 0 then missing[#missing + 1] = m end
	end
	for _, m in ipairs(missing) do
		if m.name or m.id then
			items[#items + 1] = { term = DisplayName(m.id, m.name), exact = true, qty = m.need, id = m.id }
		end
	end
	if not items[1] then
		W.status = mats[1] and L["In your bags"] or L["No materials to search: no crates or writs known yet."]
		ns.WaylaidRefresh()
		return
	end
	if #items == 1 then return Kit.OpenListings(items[1].id, items[1].term, items[1].qty) end
	if ns.Shopping then ns.Shopping.Open(ns.Shopping.Save(L["Waylaid: best options"], items), true, amountFor) end
end

local function BuildList(f)
	local w = W.DB()
	local lists = CreateFrame("Frame", nil, f)
	lists:SetAllPoints()
	ui.lists = lists
	local sw = Kit.Switch(lists, L["Cashback & pouches"], function() return W.DB().netCost end, function(v)
		W.DB().netCost = v and true or false
		ns.WaylaidRefresh()
	end, L["Net cost: the cost minus the money a turn-in gives back (cashback and the Coin Pouch). Learned from your own turn-ins, else estimated (~)."], 190)
	sw:SetPoint("LEFT", ui.pill, "RIGHT", 24, 0)
	local fast = ns.FlatButton(lists, 96, 26)
	fast:SetPoint("TOPRIGHT", 0, -6) -- on one line with the pill (30 high at -4)
	fast:SetScript("OnClick", function()
		if W.fast then W.StopFast() return end
		W.goalStatus = false
		W.FastScanKind(view.mode == 2 and "writ" or "crate")
	end)
	Kit.Tip(fast, L["Fast scan"], L["A fresh price round: one auction house search finds every crate (or writ) on sale with its lowest price at once; the ones not listed count as not on sale. Afterwards it offers to scan their materials too; the Goal planner scans the materials of its plan. Sniping pauses for it and goes on afterwards."])
	ui.fast = fast
	local favor = Kit.Text(lists, { template = "GameFontHighlightSmall" })
	-- a line of its own: next to the switch there is no room for it
	favor:SetPoint("TOPLEFT", 2, -40)
	favor:SetPoint("TOPRIGHT", -2, -40)
	ui.favor = favor
	local bar = CreateFrame("StatusBar", nil, lists, "BackdropTemplate")
	bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
	bar:SetStatusBarColor(C().gold[1], C().gold[2], C().gold[3], 1)
	bar:SetMinMaxValues(0, 1)
	bar:SetHeight(4)
	bar:SetPoint("TOPLEFT", favor, "BOTTOMLEFT", 0, -4)
	bar:SetPoint("TOPRIGHT", favor, "BOTTOMRIGHT", 0, -4)
	ns.Flat(bar, C().well, C().well)
	ui.bar = bar
	local hint = Kit.Panel(lists, C().goldDim)
	hint:SetHeight(26)
	hint:SetPoint("TOPLEFT", 0, -64)
	hint:SetPoint("TOPRIGHT", 0, -64)
	hint.text = Kit.Text(hint, { justify = "CENTER", color = C().gold })
	hint.text:SetPoint("LEFT", 12, 0)
	hint.text:SetPoint("RIGHT", -12, 0)
	hint:EnableMouse(true)
	Kit.Tip(hint, L["Delivery quests"], L["Quests in your log that ask for materials. They are priced like the crates; this line goes once you have seen them."])
	ui.hint = hint
	local list = Kit.Table(lists, {
		{ title = L["Crate"], sort = "name" },
		{ title = L["Materials"], width = 170 },
		{ title = L["Cost"], width = 90, justify = "RIGHT", sort = "cost" },
		{ title = L["Per favor"], width = 90, justify = "RIGHT", sort = "per" },
		{ title = L["Net cost"], width = 110, justify = "RIGHT", sort = "net" },
	}, 40)
	list:SetPoint("TOPLEFT", 0, -66)
	list:SetPoint("BOTTOMRIGHT", 0, 40)
	list.onSort = function(key)
		if view.sort == key then view.desc = not view.desc else view.sort, view.desc = key, false end
		ns.WaylaidRefresh()
	end
	ui.list = list
	local buy = ns.FlatButton(lists, 230, 28, "primary")
	buy:SetPoint("BOTTOMRIGHT", 0, 4)
	buy:SetText(L["Buy materials for best option"])
	buy:SetScript("OnClick", function() W.BuyBest() end)
	ns.GoldButton(buy)
	Kit.Tip(buy, L["Buy materials for best option"], L["Opens the listings of the cheapest way to fill each crate shown. Every purchase stays one click."])
	local foot = Kit.Text(lists, { color = C().muted })
	foot:SetPoint("LEFT", lists, "BOTTOMLEFT", 2, 18)
	foot:SetPoint("RIGHT", buy, "LEFT", -12, 0)
	ui.foot = foot
	ui.listProg = ns.WaylaidProgressBar(lists, foot)
	local _ = w
end

---------------------------------------------------------------------------
-- Goal planner
---------------------------------------------------------------------------

local RANK_NAMES = { L["Friendly"], L["Honored"], L["Revered"], L["Exalted"] }

local function GoalOptions()
	local w = W.DB()
	local missing, have = W.GoalNeed()
	return { kind = w.goal.kind, missing = missing, have = have, crates = w.use.crates, writs = w.use.writs,
		cash = w.use.cash, bags = w.use.bags, route = w.use.places, haveFavor = W.Favor() or 0, crateCost = true }
end

-- What the plan does with an item: the turn-ins it is for (tooltip of a buy line).
local function UseOf(plan, id, kind)
	local unit = kind == "rep" and L["rep"] or L["favor"]
	local out = {}
	for _, s in ipairs(plan.steps) do
		if s.c then
			local hit = s.c.id == id
			for _, m in ipairs(s.opt and s.opt.mats or {}) do
				if m.id == id then hit = true end
			end
			if hit then
				out[#out + 1] = L["%d× %s: %s each, %d %s"]:format(s.times, DisplayName(s.c.id, s.c.name), MatText(s.opt.mats), floor(s.gives / max(s.times, 1) + 0.5), unit)
				if s.zone then out[#out + 1] = { L["Hand in"], PlaceText(s.npc, s.zone) } end
			end
		end
	end
	return out
end

-- The buy list (round 7, Ben: "es kommt nichts zum kaufen raus"): one line per item with count, unit
-- price, total, where the price comes from and a Buy button; items without a price say so and open
-- a search. Then the receipts and what comes from the bags.
local MAT_INDENT = 22

local function PlanItemRow(plan, it, kind)
	local name = DisplayName(it.id, it.name or it.short)
	local sub = it.c.kind == "writ" and L["Craftsman's Writ"] or (it.c.quest and L["Delivery quest"] or L["Waylaid Crate"])
	if it.id and it.bought < it.count then
		sub = sub .. sep .. L["%d from your bags"]:format(it.count - it.bought)
	end
	local src = it.src and W.SrcName(it.src) or ""
	local buyN = it.bought
	return {
		cells = { W.ShortName(name), tostring(it.count), it.unit and Est(Kit.Money(floor(it.unit + 0.5)), it.est) or "–",
			it.total and Est(Kit.Money(floor(it.total + 0.5)), it.est) or "–", src, "" },
		subs = { sub, "", "", "", "", "" },
		icon = Icon(it.id) or CRATE_ICON, itemID = it.id,
		tip = function()
			---@type any[]
			local lines = { name, { L["Amount"], tostring(it.count) } }
			if src ~= "" then lines[#lines + 1] = { L["Price from"], src } end
			if it.zone and it.c.kind == "writ" then lines[#lines + 1] = { L["Hand in at"], PlaceText(it.npc, it.zone) } end
			for _, u in ipairs(UseOf(plan, it.id, kind)) do
				if type(u) == "string" then lines[#lines + 1] = u end
			end
			if it.id and buyN > 0 then lines[#lines + 1] = L["Buy: opens its listings with the amount set; every purchase stays one click."] end
			return lines
		end,
		button = (it.id and buyN > 0) and { text = L["Buy"], onClick = function() Kit.OpenListings(it.id, name, buyN) end,
			tip = { L["Buy"], L["Opens the listings of %s with %d set. Every purchase stays one click."]:format(name, buyN) } } or nil,
	}
end

local function PlanMatRow(it, m)
	local name = DisplayName(m.id, m.name)
	local src = m.src and W.SrcName(m.src) or ""
	local craft = m.src == "craft"
	local row = {
		indent = MAT_INDENT, small = true, guide = true,
		cells = { name, tostring(m.count), m.unit and Est(Kit.Money(floor(m.unit + 0.5)), m.est) or "–",
			m.total and Est(Kit.Money(floor(m.total + 0.5)), m.est) or "–", src, "" },
		icon = Icon(m.id), itemID = m.id,
		tip = function()
			local lines = { name, { L["Amount"], tostring(m.count) }, L["For %d× %s."]:format(it.count, W.ShortName(DisplayName(it.id, it.name or it.short))) }
			if src ~= "" then lines[#lines + 1] = { L["Price from"], src } end
			if craft then lines[#lines + 1] = L["Crafting it is cheaper than buying it."] end
			if not m.total then lines[#lines + 1] = L["No price known yet: the plan goes on without it. Search: opens its listings."] end
			return lines
		end,
		button = (m.id or m.name) and { text = m.total and L["Buy"] or L["Search"], onClick = function() Kit.OpenListings(m.id, name, m.count) end,
			tip = { L["Buy"], L["Opens the listings of %s with %d set. Every purchase stays one click."]:format(name, m.count) } } or nil,
	}
	if (m.fromBags or 0) > 0 then
		row.subs = { BagText(m) }
		if m.count == 0 then row.button = nil end
	end
	return row
end

-- The buy list (round 9, Ben's layout): each crate or writ with its materials indented under it (a
-- thin guide line, a smaller font, the count for the planned number of it). Writs under the stops of
-- the route, in order; crates without a place header (always the faction camp). Then what has no
-- price, the receipts and what comes from the bags. Every purchase stays one click.
local function PlanRows(plan, kind)
	local rows = {}
	for _, g in ipairs(plan.groups or {}) do
		if g.stop then
			local title = L["%d. %s"]:format(g.stop, W.DisplayZone(g.zone) or L["unknown place"])
			rows[#rows + 1] = {
				cells = { Kit.Hex(C().gold) .. title .. "|r", "", "", "", "", "" },
				subs = { g.npcs[1] and L["Hand in to %s"]:format(tconcat(g.npcs, ", ")) or (g.zone and L["Hand in here"] or ""), "", "", "", "", "" },
				icon = MAP_ICON,
				header = true,
				tip = function()
					local lines = { title, g.npcs[1] and tconcat(g.npcs, ", ") or nil }
					if plan.route then
						lines[#lines + 1] = L["Stop %d of %d on the route, from where you stand, nearest first."]:format(g.stop, #plan.route)
						lines[#lines + 1] = L["Turn-ins close together, at most a quarter dearer than the cheapest plan."]
					end
					return lines
				end,
			}
		end
		for _, it in ipairs(g.items) do
			rows[#rows + 1] = PlanItemRow(plan, it, kind)
			for _, m in ipairs(it.mats) do rows[#rows + 1] = PlanMatRow(it, m) end
		end
	end
	for _, e in ipairs(plan.noPrice or {}) do
		-- "Waylaid Crate (empty, for a receipt)" stands for any crate, not for the one behind its ID
		local name = e.any and e.name or DisplayName(e.id, e.name)
		rows[#rows + 1] = {
			cells = { e.crate and W.ShortName(name) or name, tostring(e.count), L["no price — search"], "–", "", "" },
			subs = { e.crate and (kind == "rep" and L["Craftsman's Writ"] or L["Waylaid Crate"]) or L["Material"], "", "", "", "", "" },
			colors = { C().muted, C().muted, Kit.RED, nil, nil, nil },
			icon = Icon(e.id) or (e.crate and CRATE_ICON or nil), itemID = e.id,
			tip = function() return { name, L["No price known yet: the plan goes on without it. Search: opens its listings."] } end,
			button = { text = L["Search"], onClick = function() Kit.OpenListings(e.id, name, e.count) end },
		}
	end
	for _, s in ipairs(plan.steps) do
		if s.receipt then
			-- round 10: each receipt goes on an empty crate, the cheapest one (Ben: they were counted as free)
			local camp = W.Camp()
			rows[#rows + 1] = { cells = { L["Forged Delivery Receipts"], tostring(s.times), "", Est(Kit.Money(floor((s.cost or 0) + 0.5)), s.est), "", "" },
				subs = { L["15 favor and an empty crate each, 50 rep (estimate)"], "", "", "", "", "" },
				icon = RECEIPT_ICON,
				tip = function()
					local lines = { L["Forged Delivery Receipts"], { L["Amount"], tostring(s.times) },
						L["Bought with the Merchant's Favor you have (15 each) from the Uncertified Scribe at the faction camp. Each one goes on an empty Waylaid Crate, any crate: the cheapest one is planned. +50 reputation each (estimate)."] }
					if camp then lines[#lines + 1] = { L["Hand in at"], PlaceText(W.DisplayNPC(camp.scribeID, camp.scribe), camp.zone) } end
					if (s.fromBags or 0) > 0 then lines[#lines + 1] = L["%d empty crates from your bags."]:format(s.fromBags) end
					return lines
				end }
			local holder = { count = s.times, short = L["Forged Delivery Receipts"] }
			for _, m in ipairs(plan.empty or {}) do
				local r = PlanMatRow(holder, m)
				rows[#rows + 1] = r
			end
		end
	end
	local bagParts = {}
	for id, n in pairs(plan.bagsUsed) do
		bagParts[#bagParts + 1] = ("%d× %s"):format(n, DisplayName(id))
	end
	if bagParts[1] then
		rows[#rows + 1] = { cells = { L["From your bags"], "", "", "-" .. Kit.Money(plan.bagsValue) .. " " .. ns.MARK.cheaper, "", "" },
			subs = { tconcat(bagParts, ", ") .. " " .. L["already owned"], "", "", "", "", "" } }
	end
	-- In the narrow planner pane, keep the full width of route headers and put the
	-- source under the unit price so there is room for longer item and material names.
	if compactPlan then
		for _, row in ipairs(rows) do
			if row.header then row.wide = true end
			if row.cells[5] and row.cells[5] ~= "" then
				row.subs = row.subs or {}
				row.subs[3] = row.cells[5]
				row.cells[5] = ""
			end
		end
	end
	return rows
end

-- "Buy all": one purchase after the other, each the player's click (Ben: never automatic). The first
-- item's listings open with its amount; after its purchase the next one opens; the button skips one.
local stepper = { list = nil, i = 0 }
W.stepper = stepper
function W.BuyStep(start)
	if start then
		stepper.list, stepper.i = {}, 0
		for _, e in ipairs(ui and ui.plan and ui.plan.buy or {}) do
			stepper.list[#stepper.list + 1] = { id = e.id, name = e.name, count = e.count, left = e.count }
		end
	end
	local list = stepper.list
	if not list then return end
	stepper.i = stepper.i + 1
	local e = list[stepper.i]
	W.goalStatus = true
	if not e then
		stepper.list = nil
		W.status = L["Buy all: done."]
		ns.WaylaidRefresh()
		return
	end
	local name = DisplayName(e.id, e.name)
	Kit.OpenListings(e.id, name, e.left)
	W.status = L["Buy all %d of %d: %s ×%d. Click Buy on the Search tab; the next one opens after the purchase."]:format(stepper.i, #list, name, e.left)
	if ns.Print then ns.Print(W.status) end
	ns.WaylaidRefresh()
end

-- Search.lua tells every purchase of the Buy side: the item of the step counts down, then the next.
function ns.OnShopBought(id, qty)
	local e = stepper.list and stepper.list[stepper.i]
	if not (e and e.id == id) then return end
	e.left = e.left - (tonumber(qty) or 1)
	if e.left > 0 then
		W.status = L["Buy all %d of %d: %s, %d still to buy."]:format(stepper.i, #stepper.list, DisplayName(e.id, e.name), e.left)
		if ns.Print then ns.Print(W.status) end
		return
	end
	if C_Timer and C_Timer.After then C_Timer.After(0.8, function() W.BuyStep() end) else W.BuyStep() end
end

local function RefreshGoal()
	W.LearnAll()
	local w = W.DB()
	local g = w.goal
	local o = GoalOptions()
	ui.goalPill:Select(g.kind == "rep" and 2 or 1)
	ui.amount:SetShown(g.kind ~= "rep")
	ui.amountUnit:SetShown(g.kind ~= "rep")
	ui.reach:SetShown(not compactPlan or g.kind ~= "rep")
	ui.rank:SetShown(g.kind == "rep")
	ui.rankFaction:SetShown(g.kind == "rep")
	if not ui.amount:HasFocus() then ui.amount:SetText(tostring(g.amount or 30)) end
	ui.rank:SetText(RANK_NAMES[g.rank or 3])
	local missing, have, _, known, faction = W.GoalNeed()
	Kit.Fit(ui.rankFaction, W.DisplayFaction(faction))
	Kit.Fit(ui.have, known and L["You have %s · %s to go"]:format(floor(have or 0), floor(missing)) or L["Not read from the game yet"])
	for _, s in ipairs(ui.switches) do s:Update() end
	local anyGame = false
	for i, t in ipairs(W.TALENTS) do
		local rank, src = W.Talent(t.key)
		anyGame = anyGame or src == "game"
		local row = ui.talents[i]
		row.rank:SetText(("%d/%d"):format(rank, t.ranks))
		row.rank:SetEnabled(src ~= "game")
		local pct = floor(rank * t.per * 100 + 0.5)
		local effect = t.key == "perf" and L["+%d%% favor"] or t.key == "diplomat" and L["+%d%% rep"] or L["−%d%% vendor"]
		Kit.Fit(row.effect, effect:format(pct))
	end
	Kit.Fit(ui.talentTitle, anyGame and L["Legacy talents (read from the game)"] or L["Legacy talents (set by you)"])
	local plan = W.CachedPlan(o)
	ui.plan = plan
	ui.planList:SetRows(PlanRows(plan, g.kind))
	ui.planList:SetEmpty(W.PlanEmptyText(plan, o))
	ui.total:SetText(Est(NetMoney(plan.total or 0), plan.backEst))
	Kit.Fit(ui.cheap, (plan.total or 0) < 0 and L["Cheapest plan: you earn"] or L["Cheapest plan"])
	local unit = g.kind == "rep" and L["per 100 rep"] or L["per favor"]
	local perN = g.kind == "rep" and PER_REP or 1
	Kit.Fit(ui.per, plan.achieved > 0 and (Est(NetMoney(plan.total / plan.achieved * perN), plan.backEst) .. " " .. unit) or "")
	local note = L["Favor from Waylaid Crates, cheapest per favor first, crate and materials counted, talents too."]
	if g.kind == "rep" then note = L["Reputation from Craftsman's Writs, cheapest per reputation first, writ and item counted, Forged Delivery Receipts and talents too."] end
	-- what to pay and what comes back only later (Ben, Dec 31: the plan's profit alone could not be checked)
	local back = floor((plan.pay or 0) - (plan.total or 0) + 0.5)
	if back > 0 then note = L["You pay %s first, %s comes back with the turn-ins."]:format(Kit.Money(floor(plan.pay + 0.5)), Est(Kit.Money(back), plan.backEst)) end
	if (plan.tooHigh or 0) > 0 then note = note .. " " .. L["%d writs left out: your level is too low."]:format(plan.tooHigh) end
	-- the route and about how far it is (round 10; the stops are numbered in the list above)
	if plan.route and plan.route[2] then
		note = note .. " " .. L["Route: %d stops, about %d zones: %s."]:format(#plan.route, W.RouteZones(plan.routeLength), W.RouteText(plan.route, RouteSep()))
		if plan.routeFallback then note = note .. " " .. L["(the cheapest plan: the turn-ins close together did not reach the goal)"] end
	end
	if not plan.steps[1] and plan.reason then note = W.PlanEmptyText(plan, o) end
	if plan.short then note = note .. " " .. Kit.Hex(Kit.RED) .. L["%d still missing: not enough known crates or prices."]:format(floor(plan.short + 0.5)) .. "|r" end
	-- never cut (Ben, round 10): the note shrinks until it fits its three lines
	W.FitNote(ui.note, note)
	local status = (W.fast and W.fast.goal or (W.status and W.status ~= "" and W.goalStatus)) and W.status or nil
	local lines = #(plan.buy or {})
	W.FitNote(ui.needed, status or (lines > 0 and L["%d items to buy, %d without a price."]:format(lines, #(plan.noPrice or {})) or ""))
	ui.find:SetText(W.fast and W.fast.goal and L["Stop"] or L["Find the cheapest way"])
	local cur = stepper.list and stepper.list[stepper.i + 1]
	ui.buy:SetText(stepper.list and (cur and L["Next: %s"]:format(DisplayName(cur.id, cur.name)) or L["Finish"]) or L["Buy all"])
	ui.buy:SetEnabled(stepper.list ~= nil or lines > 0)
	-- the text fits: the button grows with the item's name (never cut), up to a third of the page
	local fs = ui.buy:GetFontString()
	local room = max(floor((ui.goal:GetWidth() or 600) / 3), 150)
	ui.buy:SetWidth(min(max(150, math.ceil((fs and fs:GetStringWidth() or 0) + 32)), room))
	if fs then Kit.Fit(fs, ui.buy:GetText() or "") end
	ns.WaylaidProgress(ui.goalProg)
end

-- The names of the plan's materials as the crates name them (the client may not have loaded them).
local function PlanNames(plan)
	local names = {}
	for _, s in ipairs(plan.steps or {}) do
		for _, m in ipairs(s.opt and s.opt.mats or {}) do
			if m.id and m.name then names[m.id] = m.name end
		end
	end
	return names
end

local function PlanItems(plan)
	plan = plan or (ui and ui.plan) or {}
	local names = PlanNames(plan)
	local items = {}
	for id, n in pairs(plan.mats or {}) do
		items[#items + 1] = { term = DisplayName(id, names[id]), exact = true, qty = n, id = id }
	end
	tsort(items, function(a, b) return a.term < b.term end)
	-- the crates and writs to buy first (the plan buys them too)
	local crates = {}
	for _, s in ipairs(plan.steps or {}) do
		local c = s.c
		if c and c.id and (plan.crates or {})[c.id] and not crates[c.id] then
			crates[c.id] = true
			table.insert(items, 1, { term = DisplayName(c.id, c.name), exact = true, qty = plan.crates[c.id], id = c.id })
		end
	end
	return items
end

-- The goal's one click (Ben, Dec 24): looks up the crates and writs on sale, reads them, prices the
-- crates and materials worth it in one queue and shows the cheapest plan, with a progress bar
-- (WaylaidData.lua W.RunGoal). No other tab is opened; "Buy materials" then opens the listings.
-- After a Fast scan of the Crates or Writs page (round 11): the materials only when the player agrees.
function W.OfferMaterials(kind, mats)
	local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
	if not (UI and UI.Confirm) then return end
	UI:Confirm(ns.ui and ns.ui.T, {
		title = "VendorFloor", key = "vfWaylaidMats",
		text = (kind == "writ" and L["Writs scanned. Also search the auction house for their %d materials without a recent price? This takes longer."]
			or L["Crates scanned. Also search the auction house for their %d materials without a recent price? This takes longer."]):format(#mats),
		accept = L["Also scan materials (%d)"]:format(#mats),
		cancel = L["Not now"],
		onAccept = function() W.FastScanMaterials(mats) end,
	})
end

local SearchGoal
function W.SearchGoal() return SearchGoal() end
SearchGoal = function()
	if W.fast then
		W.StopFast()
		return
	end
	local o = GoalOptions()
	W.goalStatus = true
	local function Say(msg)
		W.status = msg
		ns.WaylaidRefresh()
	end
	if (o.missing or 0) <= 0 then return Say(L["Goal reached: nothing to search."]) end
	if not (o.crates or o.writs) then
		return Say(L["Crates and Writs are both switched off above: switch on at least one."])
	end
	W.RunGoal(o, function(plan) if ui then ui.plan = plan end end)
	ns.WaylaidRefresh()
end

-- The previous search's cost only applies to the goal it was run for.
local function GoalChanged()
	if W.goalStatus and not stepper.list then
		W.goalStatus = false
		if not W.fast then W.status = nil end
	end
	ns.WaylaidRefresh()
end

local function BuildGoal(f)
	local w = W.DB()
	local goal = CreateFrame("Frame", nil, f)
	goal:SetAllPoints()
	ui.goal = goal
	local left = Kit.Panel(goal, C().panel)
	left:SetPoint("TOPLEFT", 0, -40)
	left:SetPoint("BOTTOMLEFT", 0, 44)
	left:SetWidth(250)
	local title = Kit.Title(left, L["Your goal"], 14)
	title:SetPoint("TOPLEFT", 0, -10)
	title:SetPoint("TOPRIGHT", 0, -10)
	local favorLabel = ns.WaylaidLocale and ns.WaylaidLocale.shortFavor or L["Merchant's Favor"]
	local pill = Kit.Pill(left, { favorLabel, L["Reputation"] }, function(i)
		W.DB().goal.kind = i == 2 and "rep" or "favor"
		GoalChanged()
	end)
	pill:SetPoint("TOP", 0, -36)
	ui.goalPill = pill
	local reach = Kit.Text(left, { color = C().muted })
	reach:SetPoint("TOPLEFT", 14, -70)
	reach:SetText(L["Reach"])
	ui.reach = reach
	local amount = Kit.Edit(left, 90, true)
	amount:SetPoint("TOPLEFT", 14, -86)
	amount:SetScript("OnEnterPressed", amount.ClearFocus)
	amount:HookScript("OnEditFocusLost", function(self)
		W.DB().goal.amount = max(tonumber(self:GetText()) or 30, 1)
		GoalChanged()
	end)
	ui.amount = amount
	local amountUnit = Kit.Text(left, { template = "GameFontHighlight" })
	amountUnit:SetPoint("LEFT", amount, "RIGHT", 8, 0)
	amountUnit:SetPoint("RIGHT", -14, 0)
	amountUnit:SetText(compactPlan and L["favor"] or L["Merchant's Favor"])
	ui.amountUnit = amountUnit
	-- compact (round 8, Ben: the reputation box was too big): a rank button as high and wide as the
	-- favor amount box, the faction's name beside it as the favor unit is
	local rank = ns.FlatButton(left, 90, amount:GetHeight() > 0 and amount:GetHeight() or 20)
	rank:SetPoint("TOPLEFT", 14, -86)
	rank:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	rank:SetScript("OnClick", function(_, button)
		local g = W.DB().goal
		g.rank = ((g.rank or 3) + (button == "RightButton" and -2 or 0)) % #W.RANKS + 1
		GoalChanged()
	end)
	Kit.Tip(rank, L["Reputation rank"], L["Click: next rank. Right-click: previous rank."])
	ui.rank = rank
	local rankFaction = Kit.Text(left, { template = "GameFontHighlight" })
	if compactPlan then
		rank:SetWidth(222)
		rankFaction:SetPoint("TOPLEFT", 14, -70)
	else
		rankFaction:SetPoint("LEFT", rank, "RIGHT", 8, 0)
	end
	rankFaction:SetPoint("RIGHT", -14, 0)
	ui.rankFaction = rankFaction
	local have = Kit.Text(left, { color = C().muted })
	have:SetPoint("TOPLEFT", 14, -116)
	have:SetPoint("RIGHT", -14, 0)
	ui.have = have
	local use = Kit.Text(left, { color = C().muted })
	use:SetPoint("TOPLEFT", 14, -136)
	use:SetText(L["Use"])
	ui.switches = {}
	local opts = {
		{ "crates", L["Waylaid Crates"], L["Plans with the crates VendorFloor knows."] },
		{ "writs", L["Craftsman's Writs"], L["Plans with the writs VendorFloor knows; crafting or buying, whichever is cheaper."] },
		{ "cash", L["Count cashback"], L["Takes the learned cashback and pouches off the cost."] },
		{ "bags", L["Use items in your bags"], L["Materials you already own are used first."] },
		{ "places", L["Plan a short route"], L["Reputation: among the writs that reach your goal for at most a quarter more than the cheapest plan, picks the turn-ins closest together near you (by the turn-in NPCs' places) and orders the stops as a route from where you stand. The total stays the real cost. Crates all go to the faction camp."] },
	}
	local SW = 22 -- switch rows
	for i, o in ipairs(opts) do
		local key = o[1]
		local s = Kit.Switch(left, o[2], function() return W.DB().use[key] end, function(v)
			W.DB().use[key] = v and true or false
			GoalChanged()
		end, o[3], 222)
		s:SetPoint("TOPLEFT", 14, -152 - (i - 1) * SW)
		ui.switches[i] = s
	end
	local below = -152 - #opts * SW - 4
	local talentTitle = Kit.Text(left, { color = C().muted })
	talentTitle:SetPoint("TOPLEFT", 14, below - 4)
	talentTitle:SetPoint("RIGHT", -14, 0)
	ui.talentTitle = talentTitle
	ui.talents = {}
	local tips = {
		perf = L["Professions, 3 ranks: 5% chance per rank of +100% Merchant's Favor on a crate turn-in. Planned with the expected value. Numbers from the community guides."],
		diplomat = L["Resourcefulness, 5 ranks: +2% reputation gains per rank. Numbers from the community guides."],
		barter = L["Professions, 2 ranks: −5% vendor gold prices per rank, for materials bought from merchants. Numbers from the community guides."],
	}
	for i, t in ipairs(W.TALENTS) do
		local row = CreateFrame("Frame", nil, left)
		row:SetHeight(19)
		row:SetPoint("TOPLEFT", 14, below - 20 - (i - 1) * 19)
		row:SetPoint("RIGHT", -14, 0)
		local name = Kit.Text(row, {})
		name:SetPoint("LEFT")
		name:SetText(L[t.name])
		local rankB = ns.FlatButton(row, 40, 18)
		rankB:SetPoint("LEFT", name, "RIGHT", 6, 0)
		rankB:SetScript("OnClick", function()
			local tal = W.DB().talents
			tal[t.key] = ((tonumber(tal[t.key]) or 0) + 1) % (t.ranks + 1)
			GoalChanged()
		end)
		Kit.Tip(rankB, L[t.name], { tips[t.key], L["Click: next rank (when the game does not tell)."] })
		local effect = Kit.Text(row, { justify = "RIGHT", color = Kit.GREEN })
		effect:SetPoint("LEFT", rankB, "RIGHT", 6, 0)
		effect:SetPoint("RIGHT")
		row:EnableMouse(true)
		Kit.Tip(row, L[t.name], tips[t.key])
		ui.talents[i] = { rank = rankB, effect = effect }
	end
	-- the plan
	local right = Kit.Panel(goal, C().panel)
	right:SetPoint("TOPLEFT", left, "TOPRIGHT", 12, 0)
	right:SetPoint("BOTTOMRIGHT", 0, 44)
	local columns = {
		{ title = L["Item"] },
		{ title = L["Count"], width = 44, justify = "RIGHT" },
		{ title = L["Each"], width = 78, justify = "RIGHT" },
		{ title = L["Total"], width = 86, justify = "RIGHT" },
		{ title = L["Source"], width = 76 },
		{ title = "", width = 68 },
	}
	if compactPlan then
		table.remove(columns, 5)
		columns[2].width, columns[3].width, columns[4].width, columns[5].width = 34, 74, 78, 60
	end
	local planList = Kit.Table(right, columns, 40)
	planList:SetPoint("TOPLEFT", 0, 0)
	planList:SetPoint("BOTTOMRIGHT", 0, 64)
	ui.planList = planList
	local cheap = Kit.Text(right, { justify = "RIGHT", color = C().muted })
	cheap:SetPoint("BOTTOMRIGHT", -14, 44)
	cheap:SetText(L["Cheapest plan"])
	cheap:SetWidth(170)
	ui.cheap = cheap
	local total = Kit.Text(right, { template = "GameFontNormalLarge", justify = "RIGHT", color = C().gold, size = 20 })
	total:SetPoint("BOTTOMRIGHT", -14, 22)
	ui.total = total
	local per = Kit.Text(right, { justify = "RIGHT", color = C().text })
	per:SetPoint("BOTTOMRIGHT", -14, 8)
	per:SetWidth(160)
	ui.per = per
	local note = Kit.Text(right, { color = C().muted, wrap = true })
	note:SetPoint("BOTTOMLEFT", 14, 6)
	note:SetPoint("RIGHT", right, "RIGHT", -190, 0)
	note:SetHeight(54)
	note:SetJustifyV("MIDDLE")
	ui.note = note
	-- footer
	local buy = ns.FlatButton(goal, 150, 28, "primary")
	buy:SetPoint("BOTTOMRIGHT", 0, 4)
	buy:SetText(L["Buy all"])
	buy:SetScript("OnClick", function()
		if stepper.list then W.BuyStep() else W.BuyStep(true) end
	end)
	Kit.Tip(buy, L["Buy all"], L["Steps through the buy list: opens the first item's listings with its amount set, the next one after each purchase. Every purchase stays one click; this button skips to the next item."])
	ui.buy = ns.GoldButton(buy)
	local save = ns.FlatButton(goal, 170, 28)
	save:SetPoint("RIGHT", buy, "LEFT", -10, 0)
	save:SetText(L["Save as shopping list"])
	save:SetScript("OnClick", function()
		local items = PlanItems()
		if items[1] and ns.Shopping then
			ns.Shopping.Save(L["Goal plan"], items)
			W.status = L["Saved as the shopping list \"%s\"."]:format(L["Goal plan"])
			if ns.Print then ns.Print(W.status) end
		end
	end)
	local find = ns.FlatButton(goal, 170, 28)
	find:SetPoint("RIGHT", save, "LEFT", -10, 0)
	find:SetText(L["Find the cheapest way"])
	find:SetWidth(max(170, math.ceil(find:GetFontString():GetStringWidth() + 32)))
	find:SetScript("OnClick", SearchGoal)
	Kit.Tip(find, L["Find the cheapest way"], L["One click: looks up the Waylaid crates and Craftsman's Writs on sale, reads what each asks for, prices the crates and materials worth it and shows the cheapest plan, talents counted. Takes a few seconds; the bar shows how far it is. Then Buy materials opens the listings; every purchase stays one click."])
	ui.find = find
	ui.goalProg = ns.WaylaidProgressBar(goal, nil, find)
	local needed = Kit.Text(goal, { color = C().muted, wrap = true })
	needed:SetHeight(30)
	needed:SetPoint("LEFT", goal, "BOTTOMLEFT", 2, 18)
	needed:SetPoint("RIGHT", find, "LEFT", -12, 0)
	ui.needed = needed
	local _ = w
end

-- A wrapped text that never cuts (round 10): the font gets smaller until the whole text fits the
-- height the text has (word wrap on), down to 7 points.
function W.FitNote(fs, text)
	fs:SetText(text or "")
	local font, size, flags = fs:GetFont()
	fs.vfSize = fs.vfSize or size
	if font and fs.vfSize and size ~= fs.vfSize then fs:SetFont(font, fs.vfSize, flags) size = fs.vfSize end
	local h = fs:GetHeight()
	if not (font and size and h and h > 0 and fs.GetStringHeight) then return end
	while (fs:GetStringHeight() > h + 0.5 or (fs.IsTruncated and fs:IsTruncated())) and size > 7 do
		size = size - 1
		fs:SetFont(font, size, flags)
	end
end

-- A thin gold bar for the run under way (W.Progress): over the footer text (under), or over the
-- footer's buttons (right: the bar ends at that button). Hidden while nothing runs.
function ns.WaylaidProgressBar(parent, under, right)
	local bar = CreateFrame("StatusBar", nil, parent, "BackdropTemplate")
	bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
	bar:SetStatusBarColor(C().gold[1], C().gold[2], C().gold[3], 1)
	bar:SetMinMaxValues(0, 1)
	bar:SetHeight(3)
	if under then
		bar:SetPoint("BOTTOMLEFT", under, "TOPLEFT", 0, 4)
		bar:SetPoint("BOTTOMRIGHT", under, "TOPRIGHT", 0, 4)
	else
		bar:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 2, 36)
		bar:SetPoint("RIGHT", right, "RIGHT", 0, 0)
	end
	ns.Flat(bar, C().well, C().well)
	bar:Hide()
	return bar
end

function ns.WaylaidProgress(bar)
	if not bar then return end
	local p = W.Progress and W.Progress()
	bar:SetShown(p ~= nil)
	if p then bar:SetValue(p) end
end

---------------------------------------------------------------------------
-- The tab
---------------------------------------------------------------------------

local function Refresh()
	if not (ui and ui.root:IsVisible() and ns.db) then return end
	local goalMode = view.mode == 3
	ui.pill:ClearAllPoints()
	if goalMode then ui.pill:SetPoint("TOP", 0, -4) else ui.pill:SetPoint("TOPLEFT", 0, -4) end
	ui.lists:SetShown(not goalMode)
	ui.goal:SetShown(goalMode)
	if goalMode then RefreshGoal() else RefreshList() end
end

local pending
function ns.WaylaidRefresh()
	if pending then return end
	pending = true
	local function run() pending = false Refresh() end
	if C_Timer and C_Timer.After then C_Timer.After(0.05, run) else run() end
end
W.OnChange = function() if W.shown then ns.WaylaidRefresh() end end

local function Build(parent)
	ui = { root = CreateFrame("Frame", nil, parent) }
	ui.root:SetPoint("TOPLEFT", 16, 0)
	ui.root:SetPoint("BOTTOMRIGHT", -16, 0)
	ui.pill = Kit.Pill(ui.root, { L["Waylaid Crates"], L["Craftsman's Writs"], L["Goal planner"] }, function(i)
		view.mode = i
		Refresh()
	end, 30)
	BuildList(ui.root)
	BuildGoal(ui.root)
	ui.root:SetScript("OnShow", function() W.shown = true Refresh() end)
	ui.root:SetScript("OnHide", function()
		W.shown = false
		W.MarkQuestsSeen()
	end)
	return ui.root
end

Kit.Register("Waylaid", {
	label = L["Waylaid"], icon = "basket",
	Build = Build,
	Show = function()
		W.shown = true
		if ui then ui.root:Show() Refresh() end
	end,
	Hide = function()
		W.shown = false
		W.MarkQuestsSeen()
	end,
})

-- For the automated tests; unused in the game.
W.uiTest = { BuildRows = BuildRows, PlanRows = PlanRows, GoalChanged = GoalChanged, view = view }
