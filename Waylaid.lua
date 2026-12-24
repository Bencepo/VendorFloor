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
local GetItemInfo = ns.GetItemInfo

local CRATE_ICON = 132761 -- a crate, for crates whose item the client has not loaded
local view = { mode = 1, sort = "per", desc = false, open = {} }
local ui

local function C() return ns.C end

local function Icon(id)
	return id and C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id) or nil
end

local function Ago(at)
	if not at then return L["never"] end
	local s = max((time() - at), 0)
	if s < 90 then return L["just now"] end
	if s < 5400 then return L["%d min ago"]:format(floor(s / 60 + 0.5)) end
	if s < 129600 then return L["%d h ago"]:format(floor(s / 3600 + 0.5)) end
	return L["%d days ago"]:format(floor(s / 86400 + 0.5))
end

local function Est(text, est) return est and ("~" .. text) or text end

local function MatText(mats)
	local parts = {}
	for _, m in ipairs(mats or {}) do parts[#parts + 1] = ("%d× %s"):format(m.need, m.name or "?") end
	return tconcat(parts, ", ")
end

local function SourceText(c)
	if c.source == "quest" then return L["Requirements from the quest log"] end
	return L["Requirements from the item's tooltip"]
end

---------------------------------------------------------------------------
-- Crates and writs
---------------------------------------------------------------------------

local function CrateTip(r)
	local c = r.c
	local w = W.DB()
	---@type any[]
	local lines = { c.name or "?", SourceText(c) }
	local favorLearned = W.Avg(w.favorOf, c.key)
	if r.favor then
		lines[#lines + 1] = { L["Merchant's Favor"], ("%.1f"):format(r.favor) .. (favorLearned and "" or " *") }
	end
	if r.rep then lines[#lines + 1] = { L["Reputation"], ("%d"):format(floor(r.rep + 0.5)) } end
	local cash = w.cash[c.key]
	lines[#lines + 1] = { L["Cashback"], r.cash and (Kit.Money(r.cash) .. " (" .. cash[2] .. "×)") or L["not learned yet"] }
	lines[#lines + 1] = { L["Pouch"], r.pouch and Kit.Money(r.pouch) or L["not learned yet"] }
	if not favorLearned and r.favor then
		lines[#lines + 1] = L["* With Performance Bonus as its expected value (rank × 5% chance of double favor)."]
	end
	lines[#lines + 1] = L["Cashback and pouches are learned from your own turn-ins."]
	lines[#lines + 1] = L["Click: show every way to fill it."]
	return lines
end

local function OptionTip(o)
	---@type any[]
	local lines = { MatText(o.opt.mats) }
	for _, m in ipairs(o.mats or {}) do
		local p = m.id and W.PriceInfo(m.id)
		if p then
			local src = ({ listing = L["fast scan"], low = L["latest low price"], usual = L["usual price"], vendor = L["vendor"] })[p.src] or p.src
			lines[#lines + 1] = { m.name, Est(Kit.Money(p.unit), p.est) .. " · " .. src .. (p.at and (" · " .. Ago(p.at)) or "") }
		else
			lines[#lines + 1] = { m.name, L["no price yet: run the fast scan"] }
		end
		if m.craft then lines[#lines + 1] = L["Crafting it is cheaper than buying it."] end
	end
	lines[#lines + 1] = L["Click: open the listings."]
	return lines
end

local SORTS = {
	name = function(a, b) return (a.c.name or "") < (b.c.name or "") end,
	cost = function(a, b) return (a.cost or math.huge) < (b.cost or math.huge) end,
	per = function(a, b) return (a.perFavor or math.huge) < (b.perFavor or math.huge) end,
	net = function(a, b) return (a.net or math.huge) < (b.net or math.huge) end,
}

local function BuildRows(kind)
	local data = W.Rows(kind)
	local cmp = SORTS[view.sort] or SORTS.per
	tsort(data, function(a, b)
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
		local favorText = r.favor and L["+%d Merchant's Favor"]:format(floor(r.favor + 0.5)) or L["favor unknown"]
		local netText, netSub = "–", ""
		if w.netCost then
			netText = r.net and Kit.Money(r.net) or "–"
			netSub = r.cash and (L["Cashback %s"]:format(Kit.Money(r.cash + (r.pouch or 0))) .. " " .. ns.MARK.gain) or L["learned on turn-in"]
		end
		rows[#rows + 1] = {
			cells = { c.name or "?", best and MatText(best.opt.mats) or L["no price yet"], r.cost and Est(Kit.Money(r.cost), r.est) or "–",
				r.perFavor and Kit.Money(r.perFavor) or "–", netText },
			subs = { favorText, "", "", "", netSub },
			-- amounts in coin colours (Ben, Dec 24): no colour over them
			colors = { nil, nil, nil, nil, nil },
			icon = Icon(c.id) or CRATE_ICON, open = open, tint = open and { 1, 0.85, 0.4, 0.05 } or nil,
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
				local per = o.cost and r.favor and r.favor > 0 and o.cost / r.favor
				local diff = o.cost and r.cost and o.cost - r.cost
				local needText = first and ((first.listed and L["%d listed"]:format(first.listed) or L["not scanned"])
					.. " · " .. L["%d needed"]:format(first.need)) or ""
				local unitText = first and first.unit and ((first.craft and (L["crafted"] .. " ") or "") .. L["%s / unit"]:format(Kit.Money(first.unit))) or "–"
				rows[#rows + 1] = {
					indent = 22,
					cells = { MatText(o.opt.mats), #o.opt.mats == 1 and unitText or "", o.cost and Est(Kit.Money(o.cost), o.est) or "–",
						per and Kit.Money(per) or "–", isBest and L["Best option"] or (diff and ("+ " .. Kit.Money(diff) .. " " .. ns.MARK.dearer) or "–") },
					subs = { #o.opt.mats == 1 and needText or "", "", "", "", "" },
					colors = { isBest and green or nil, C().muted, nil, nil, isBest and green or nil },
					icon = first and Icon(first.id) or nil,
					tint = { 0, 0, 0, 0.18 },
					onClick = function() if first then Kit.OpenListings(first.id, first.name) end end,
					tip = function() return OptionTip(o) end,
				}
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
	ui.list:SetSort(view.sort, view.desc)
	ui.list:SetRows(rows)
	ui.list:SetEmpty(kind == "writ" and L["No writs known yet. VendorFloor learns them from the game: have a Craftsman's Writ in your bags, accept its quest, or search \"Writ\" on the Search tab."]
		or L["No crates known yet. VendorFloor learns them from the game: have a Waylaid crate in your bags, accept its delivery quest, or search \"Waylaid\" on the Search tab."])
	-- favor progress and the cost to the goal
	local have = W.Favor()
	local goal = FavorGoal()
	local plan = have and have < goal and W.Plan({ kind = "favor", missing = goal - have, crates = true, writs = true, cash = w.netCost }) or nil
	local toGoal = plan and plan.total > 0 and (" · " .. L["to goal ≈ %s"]:format(Kit.Money(plan.total))) or ""
	Kit.Fit(ui.favor, L["Merchant's Favor"] .. " " .. Kit.Hex(C().gold) .. (have or "?") .. " / " .. goal .. "|r" .. toGoal)
	ui.bar:SetValue(have and min(have / max(goal, 1), 1) or 0)
	-- new delivery quests (16a)
	if fresh[1] then
		Kit.Fit(ui.hint.text, L["New delivery quests available: %s"]:format(tconcat(fresh, ", ")))
		ui.hint:Show()
	else
		ui.hint:Hide()
	end
	ui.list:SetPoint("TOPLEFT", ui.lists, "TOPLEFT", 0, fresh[1] and -74 or -42)
	ui.fast:SetText(W.fast and L["Stop"] or L["Fast scan"])
	Kit.Fit(ui.foot, W.status and W.status ~= "" and W.status
		or L["Prices from VendorFloor's history · updated %s"]:format(Ago(W.PricesAt())))
end

local function BuyBest(rows)
	rows = rows or ui.data or {}
	local items = {}
	local mats = W.Materials(rows, true)
	-- nothing priced yet (no best option): every way to fill, so the click still searches
	if not mats[1] then mats = W.Materials(rows) end
	for _, m in ipairs(mats) do
		if m.name or m.id then
			items[#items + 1] = { term = m.name or ((GetItemInfo(m.id)) or tostring(m.id)), exact = true, qty = m.need, id = m.id }
		end
	end
	if not items[1] then
		W.status = L["No materials to search: no crates or writs known yet."]
		ns.WaylaidRefresh()
		return
	end
	if #items == 1 then return Kit.OpenListings(items[1].id, items[1].term) end
	if ns.Shopping then ns.Shopping.Open(ns.Shopping.Save(L["Waylaid: best options"], items), true) end
end

local function BuildList(f)
	local w = W.DB()
	local lists = CreateFrame("Frame", nil, f)
	lists:SetAllPoints()
	ui.lists = lists
	local sw = Kit.Switch(lists, L["Cashback & pouches"], function() return W.DB().netCost end, function(v)
		W.DB().netCost = v and true or false
		ns.WaylaidRefresh()
	end, L["Net cost: the cost minus the cashback and the pouch of a turn-in, both learned from your own turn-ins."], 190)
	sw:SetPoint("TOPLEFT", ui.pill, "TOPRIGHT", 24, -2)
	local fast = ns.FlatButton(lists, 96, 26)
	fast:SetPoint("TOPRIGHT", 0, -4)
	fast:SetScript("OnClick", function()
		if W.fast then W.StopFast() return end
		W.FastScan(W.Materials(ui.data or {}))
	end)
	Kit.Tip(fast, L["Fast scan"], L["Searches the auction house for the materials of the crates shown, one item after the other. A running Profit scan pauses for it and goes on afterwards."])
	ui.fast = fast
	local favor = Kit.Text(lists, { template = "GameFontHighlightSmall" })
	favor:SetPoint("LEFT", sw, "RIGHT", 18, 5)
	favor:SetPoint("RIGHT", fast, "LEFT", -12, 0)
	ui.favor = favor
	local bar = CreateFrame("StatusBar", nil, lists, "BackdropTemplate")
	bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
	bar:SetStatusBarColor(C().gold[1], C().gold[2], C().gold[3], 1)
	bar:SetMinMaxValues(0, 1)
	bar:SetHeight(4)
	bar:SetPoint("TOPLEFT", favor, "BOTTOMLEFT", 0, -4)
	bar:SetPoint("RIGHT", fast, "LEFT", -12, 0)
	ns.Flat(bar, C().well, C().well)
	ui.bar = bar
	local hint = Kit.Panel(lists, C().goldDim)
	hint:SetHeight(26)
	hint:SetPoint("TOPLEFT", 0, -40)
	hint:SetPoint("TOPRIGHT", 0, -40)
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
	list:SetPoint("TOPLEFT", 0, -42)
	list:SetPoint("BOTTOMRIGHT", 0, 40)
	list.onSort = function(key)
		if view.sort == key then view.desc = not view.desc else view.sort, view.desc = key, false end
		ns.WaylaidRefresh()
	end
	ui.list = list
	local buy = ns.FlatButton(lists, 230, 28, "primary")
	buy:SetPoint("BOTTOMRIGHT", 0, 4)
	buy:SetText(L["Buy materials for best option"])
	buy:SetScript("OnClick", function() BuyBest() end)
	Kit.Tip(buy, L["Buy materials for best option"], L["Opens the listings of the cheapest way to fill each crate shown. Every purchase stays one click."])
	local foot = Kit.Text(lists, { color = C().muted })
	foot:SetPoint("LEFT", lists, "BOTTOMLEFT", 2, 18)
	foot:SetPoint("RIGHT", buy, "LEFT", -12, 0)
	ui.foot = foot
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
		cash = w.use.cash, bags = w.use.bags, haveFavor = W.Favor() or 0 }
end

local function PlanRows(plan, kind)
	local rows = {}
	local unit = kind == "rep" and L["rep"] or L["favor"]
	for _, s in ipairs(plan.steps) do
		if s.receipt then
			rows[#rows + 1] = { cells = { L["Forged Delivery Receipts"], tostring(s.times), ("%d %s"):format(floor(s.gives + 0.5), unit), Kit.Money(0) },
				subs = { L["from the favor you have (15 favor → 50 rep, estimate)"], "", "", "" } }
		else
			local detail = MatText(s.opt.mats) .. " " .. L["each"]
			if W.Talent("perf") > 0 and kind ~= "rep" then detail = detail .. " · " .. L["with Performance Bonus"] end
			local c = s.c
			rows[#rows + 1] = { cells = { c.name or "?", tostring(s.times), ("%d %s"):format(floor(s.gives + 0.5), unit), Est(Kit.Money(s.cost), s.est) },
				subs = { detail, "", "", "" }, icon = Icon(c.id) or CRATE_ICON,
				tip = function() return { c.name or "?", SourceText(c), detail } end }
		end
	end
	local bagParts = {}
	for id, n in pairs(plan.bagsUsed) do
		bagParts[#bagParts + 1] = ("%d× %s"):format(n, (GetItemInfo(id)) or ("#" .. id))
	end
	if bagParts[1] then
		rows[#rows + 1] = { cells = { L["From your bags"], "", "", "−" .. Kit.Money(plan.bagsValue) .. " " .. ns.MARK.cheaper },
			subs = { tconcat(bagParts, ", ") .. " " .. L["already owned"], "", "", "" } }
	end
	return rows
end

local function RefreshGoal()
	W.LearnAll()
	local w = W.DB()
	local g = w.goal
	local o = GoalOptions()
	ui.goalPill:Select(g.kind == "rep" and 2 or 1)
	ui.amount:SetShown(g.kind ~= "rep")
	ui.amountUnit:SetShown(g.kind ~= "rep")
	ui.rank:SetShown(g.kind == "rep")
	if not ui.amount:HasFocus() then ui.amount:SetText(tostring(g.amount or 30)) end
	ui.rank:SetText(RANK_NAMES[g.rank or 3] .. " · " .. W.FactionName())
	local missing, have, _, known = W.GoalNeed()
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
	local plan = W.Plan(o)
	ui.plan = plan
	ui.planList:SetRows(PlanRows(plan, g.kind))
	local _, on = W.KnownCount(o)
	ui.planList:SetEmpty(missing <= 0 and L["Goal reached."]
		or not (o.crates or o.writs) and L["Crates and Writs are both switched off above: switch on at least one."]
		or on == 0 and L["No crates or writs known yet: open the auction house and click Search for this goal. VendorFloor learns them from the listings."]
		or L["No crates or writs with a known reward and price yet: open the Crates tab and run the fast scan."])
	ui.total:SetText(Kit.Money(plan.total))
	local unit = g.kind == "rep" and L["per rep"] or L["per favor"]
	Kit.Fit(ui.per, plan.achieved > 0 and (Kit.Money(plan.total / plan.achieved) .. " " .. unit) or "")
	local note = L["Cheapest per favor first, talents counted. Uses what is listed now, then the next cheapest."]
	if g.kind == "rep" then note = L["Cheapest per reputation first, Forged Delivery Receipts and talents counted. Uses what is listed now, then the next cheapest."] end
	if plan.short then note = note .. " " .. Kit.Hex(Kit.RED) .. L["%d still missing: not enough known crates or prices."]:format(floor(plan.short + 0.5)) .. "|r" end
	ui.note:SetText(note)
	local parts = {}
	for id, n in pairs(plan.mats) do parts[#parts + 1] = ("%d× %s"):format(n, (GetItemInfo(id)) or ("#" .. id)) end
	tsort(parts)
	Kit.Fit(ui.needed, parts[1] and (L["Materials needed:"] .. " " .. tconcat(parts, ", ")) or "")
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
		items[#items + 1] = { term = (GetItemInfo(id)) or names[id] or tostring(id), exact = true, qty = n, id = id }
	end
	tsort(items, function(a, b) return a.term < b.term end)
	return items
end

-- Searches the auction house for exactly what the plan uses: the crates (and writs) it turns in,
-- then its materials, each term on its own and the results grouped per term (Search tab).
local SearchGoal
function W.SearchGoal() return SearchGoal() end
SearchGoal = function()
	-- the plan of the goal as it is now (the amount may have just been typed: the refresh is deferred)
	local o = GoalOptions()
	local function Say(msg)
		W.status = msg
		if ns.Print then ns.Print(msg) end
		ns.WaylaidRefresh()
	end
	if (o.missing or 0) <= 0 then return Say(L["Goal reached: nothing to search."]) end
	W.LearnAll(true)
	local plan = W.Plan(o)
	if ui then ui.plan = plan end
	if not (o.crates or o.writs) then
		return Say(L["Crates and Writs are both switched off above: switch on at least one."])
	end
	local all, on = W.KnownCount(o)
	if on == 0 then
		-- nothing known yet: search the auction house for crates and writs; every one listed is
		-- learned from its tooltip as the results come in (ns.WaylaidSeen)
		if all > 0 then return Say(L["Only crates or writs of the kind switched off are known: switch the other one on above."]) end
		if not ns.ahOpen then
			return Say(L["No crates or writs known yet. Open the auction house and click Search for this goal again: VendorFloor then looks up the Waylaid crates and Craftsman's Writs on sale and learns them."])
		end
		local learn = {}
		if o.crates then learn[#learn + 1] = { term = "Waylaid", filters = {} } end
		if o.writs then learn[#learn + 1] = { term = "Craftsman's Writ", filters = {} } end
		W.status = L["No crates or writs known yet: searching the auction house for them. Click Search for this goal again when the results are in."]
		if ns.Print then ns.Print(W.status) end
		if ns.BuySearchList then ns.BuySearchList(learn, L["Waylaid crates and writs"]) end
		return
	end
	local terms, seen = {}, {}
	local function Add(name, qty, id)
		if name and not seen[name] then
			seen[name] = true
			terms[#terms + 1] = { term = name, filters = { exact = true, qty = qty, id = id } }
		end
	end
	for _, s in ipairs(plan.steps or {}) do
		local c = s.c
		if c and c.id and not s.receipt then -- a delivery quest (no item) is not on sale
			Add((GetItemInfo(c.id)) or c.name, s.times, c.id)
		end
	end
	for _, it in ipairs(PlanItems(plan)) do Add(it.term, it.qty, it.id) end
	if not terms[1] then
		-- no step has a price yet (Ben, Dec 24: a goal of 100 favor said "no steps"): search the
		-- materials of every crate and writ the goal may use, so their prices come in and the plan fills
		local w = W.DB()
		local any = false
		for _, c in pairs(w and w.crates or {}) do
			if (c.kind == "crate" and o.crates) or (c.kind == "writ" and o.writs) then
				any = true
				if c.id then Add((GetItemInfo(c.id)) or c.name, nil, c.id) end
				for _, opt in ipairs(c.options or {}) do
					for _, m in ipairs(opt.mats or {}) do
						Add((m.id and GetItemInfo(m.id)) or m.name, m.need, m.id)
					end
				end
			end
		end
		if not terms[1] then
			return Say(any and L["The crates and writs of this goal list no materials yet: look at their tooltips once."]
				or L["Crates and Writs are both switched off above: switch on at least one."])
		end
		W.status = L["No prices for this goal yet: searching every material of its crates and writs. The plan fills in from what is listed."]
		if ns.Print then ns.Print(W.status) end
	end
	if not ns.ahOpen then return Say(L["The auction house must be open."]) end
	W.lastSearch = terms
	if ns.BuySearchList then
		ns.BuySearchList(terms, L["Goal plan"])
	elseif ns.Print then
		ns.Print(L["Search the auction house for %s."]:format(terms[1].term))
	end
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
	local pill = Kit.Pill(left, { L["Merchant's Favor"], L["Reputation"] }, function(i)
		W.DB().goal.kind = i == 2 and "rep" or "favor"
		ns.WaylaidRefresh()
	end)
	pill:SetPoint("TOP", 0, -36)
	ui.goalPill = pill
	local reach = Kit.Text(left, { color = C().muted })
	reach:SetPoint("TOPLEFT", 14, -70)
	reach:SetText(L["Reach"])
	local amount = Kit.Edit(left, 90, true)
	amount:SetPoint("TOPLEFT", 14, -86)
	amount:SetScript("OnEnterPressed", amount.ClearFocus)
	amount:HookScript("OnEditFocusLost", function(self)
		W.DB().goal.amount = max(tonumber(self:GetText()) or 30, 1)
		ns.WaylaidRefresh()
	end)
	ui.amount = amount
	local amountUnit = Kit.Text(left, { template = "GameFontHighlight" })
	amountUnit:SetPoint("LEFT", amount, "RIGHT", 8, 0)
	amountUnit:SetPoint("RIGHT", -14, 0)
	amountUnit:SetText(L["Merchant's Favor"])
	ui.amountUnit = amountUnit
	local rank = ns.FlatButton(left, 222, 24)
	rank:SetPoint("TOPLEFT", 14, -86)
	rank:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	rank:SetScript("OnClick", function(_, button)
		local g = W.DB().goal
		g.rank = ((g.rank or 3) + (button == "RightButton" and -2 or 0)) % #W.RANKS + 1
		ns.WaylaidRefresh()
	end)
	Kit.Tip(rank, L["Reputation rank"], L["Click: next rank. Right-click: previous rank."])
	ui.rank = rank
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
	}
	for i, o in ipairs(opts) do
		local key = o[1]
		local s = Kit.Switch(left, o[2], function() return W.DB().use[key] end, function(v)
			W.DB().use[key] = v and true or false
			ns.WaylaidRefresh()
		end, o[3], 222)
		s:SetPoint("TOPLEFT", 14, -152 - (i - 1) * 26)
		ui.switches[i] = s
	end
	local talentTitle = Kit.Text(left, { color = C().muted })
	talentTitle:SetPoint("TOPLEFT", 14, -262)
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
		row:SetHeight(20)
		row:SetPoint("TOPLEFT", 14, -280 - (i - 1) * 20)
		row:SetPoint("RIGHT", -14, 0)
		local name = Kit.Text(row, {})
		name:SetPoint("LEFT")
		name:SetText(L[t.name])
		local rankB = ns.FlatButton(row, 40, 18)
		rankB:SetPoint("LEFT", name, "RIGHT", 6, 0)
		rankB:SetScript("OnClick", function()
			local tal = W.DB().talents
			tal[t.key] = ((tonumber(tal[t.key]) or 0) + 1) % (t.ranks + 1)
			ns.WaylaidRefresh()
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
	local planList = Kit.Table(right, {
		{ title = L["Plan step"] },
		{ title = L["Times"], width = 60, justify = "RIGHT" },
		{ title = L["Gives"], width = 100, justify = "RIGHT" },
		{ title = L["Cost"], width = 100, justify = "RIGHT" },
	}, 42)
	planList:SetPoint("TOPLEFT", 0, 0)
	planList:SetPoint("BOTTOMRIGHT", 0, 64)
	ui.planList = planList
	local cheap = Kit.Text(right, { justify = "RIGHT", color = C().muted })
	cheap:SetPoint("BOTTOMRIGHT", -14, 44)
	cheap:SetText(L["Cheapest plan"])
	local total = Kit.Text(right, { template = "GameFontNormalLarge", justify = "RIGHT", color = C().gold, size = 20 })
	total:SetPoint("BOTTOMRIGHT", -14, 22)
	ui.total = total
	local per = Kit.Text(right, { justify = "RIGHT", color = C().text })
	per:SetPoint("BOTTOMRIGHT", -14, 8)
	per:SetWidth(160)
	ui.per = per
	local note = Kit.Text(right, { color = C().muted, wrap = true })
	note:SetPoint("BOTTOMLEFT", 14, 10)
	note:SetPoint("RIGHT", right, "RIGHT", -190, 0)
	note:SetHeight(46)
	note:SetJustifyV("MIDDLE")
	ui.note = note
	-- footer
	local buy = ns.FlatButton(goal, 150, 28, "primary")
	buy:SetPoint("BOTTOMRIGHT", 0, 4)
	buy:SetText(L["Buy materials"])
	buy:SetScript("OnClick", function()
		local items = PlanItems()
		if items[1] and ns.Shopping then ns.Shopping.Open(ns.Shopping.Save(L["Goal plan"], items), true) end
	end)
	Kit.Tip(buy, L["Buy materials"], L["Opens the listings of the plan's materials. Every purchase stays one click."])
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
	find:SetText(L["Search for this goal"])
	find:SetWidth(max(150, math.ceil(find:GetFontString():GetStringWidth() + 32)))
	find:SetScript("OnClick", SearchGoal)
	Kit.Tip(find, L["Search for this goal"], L["Searches the auction house for exactly the crates and materials of this plan, each on its own, the results grouped per item. Every purchase stays one click."])
	ui.find = find
	local needed = Kit.Text(goal, { color = C().muted })
	needed:SetPoint("LEFT", goal, "BOTTOMLEFT", 2, 18)
	needed:SetPoint("RIGHT", find, "LEFT", -12, 0)
	ui.needed = needed
	local _ = w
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
	ui.root:SetAllPoints()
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
W.uiTest = { BuildRows = BuildRows, PlanRows = PlanRows, view = view }
