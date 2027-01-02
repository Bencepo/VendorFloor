-- VendorFloor: the Buy side (#119): the auction house's own category tree (read from the game),
-- a search with the game's filters and recent searches, the results with VendorFloor's usual
-- price, an item's listings cheapest first, and buying: one click per auction, or a quantity of
-- stackable goods for a total shown on the button (price, then confirm). Never automatic.
-- The Buy side has tabs: Search here; the other tabs plug in through ns.BuyTabs.
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.

local _, ns = ...
local AH = C_AuctionHouse
local floor, max, min, ceil = math.floor, math.max, math.min, math.ceil
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)
-- from Core.lua
local L, Money = ns.L, ns.Money
local buy, craft, full, scan = ns.buy, ns.craft, ns.full, ns.scan

local MAX_RESULTS = 500   -- browse results read at most (more pages are asked for up to this)
local SEND_WAIT = 0.6     -- seconds after a stopped Profit scan before our query goes out
local ANSWER_WAIT = 10    -- seconds a query may take
local ASK_WAIT = 4        -- seconds without an answer before a search goes out again, at most ASK_TRIES times
local ASK_TRIES = 2
local OLD_WAIT = 2        -- seconds a new search waits for the page of the old one still on its way
local LISTING_WAIT = 4    -- an item's auctions: no answer means none (the game sends none for an empty list), asked twice
local HELD_WAIT = 0.8     -- listings the client already holds come without an event: read after this
local QUOTE_KEEP = 10     -- seconds a price quote of stackable goods stays valid
local RESUME_WAIT = 2     -- seconds without a Buy query before a paused Profit scan resumes
local BUY_QUIET = 15      -- seconds the Profit side keeps still after an item was opened or bought here
local ART = "Interface\\AddOns\\VendorFloor\\Libs\\BencepoUI\\art\\"
-- the width a text needs on one line
local function TW(fs) return fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth() end

-- The Buy side's state; ns.shop for the tests and the other tabs.
local S = {
	tab = "Search", results = {}, listings = {}, nodes = {}, expanded = {},
	sort = { key = "name", desc = false }, treeOffset = 0, listOffset = 0, qty = 1,
}
ns.shop = S

-- The Buy side's tabs: Search is built here, then the tabs of ns.BuyTabOrder (BuyKit.lua:
-- ns.BuyTabs[name] = { label, icon, Build = fn(parent), Show = fn(), Hide = fn() }). A tab of the
-- approved design without a module shows "Coming soon".
-- 2.1 (Ben, Dec 28: "we have to reduce the number of entries", sketch VF-Tabs-Tagesknopf-Bilanz): four
-- tabs, Search, Groups, Crafting, Waylaid. Modules with sub = true (Search history, Shopping lists, Price
-- history) are pages of Search: opened from its start page (S.BuildHome) and from an item's auctions
-- (S.PaintHistory), with a button back to Search.
ns.BuyTabs = ns.BuyTabs or {}
ns.BuyTabOrder = ns.BuyTabOrder or {}
local FALLBACK = {
	{ key = "Waylaid", label = L["Waylaid"], icon = "basket" },
}
-- the short keys of #119's first draft
local ALIAS = { search = "Search", lists = "Shopping lists", history = "Price history", waylaid = "Waylaid" }
local TABS = {}
S.TABS = TABS

-- The tab list, built with the panel (every tab module has registered by then).
local function MakeTabs()
	for i = #TABS, 1, -1 do TABS[i] = nil end
	TABS[1] = { key = "Search", label = L["Search"], icon = "search" }
	local seen = {}
	for _, name in ipairs(ns.BuyTabOrder) do
		local m = ns.BuyTabs[name]
		if m and not m.sub and name ~= "Search" and not seen[name] then
			seen[name] = true
			TABS[#TABS + 1] = { key = name, label = m.label or name, icon = m.icon or "list" }
			if name == "Groups" then TABS[#TABS + 1] = { key = "Crafting", label = L["Crafting"], icon = "layers" } end
		end
	end
	for _, t in ipairs(FALLBACK) do
		if not seen[t.key] then TABS[#TABS + 1] = t end
	end
end
S.MakeTabs = MakeTabs

local function Module(t) return ns.BuyTabs[t.key] end
-- The tab lit in the bar: a page of Search lights Search.
local function BarKey()
	local m = ns.BuyTabs[S.tab]
	return m and m.sub and "Search" or S.tab
end
S.BarKey = BarKey

local function Status(msg)
	ns.ShopStatus(msg)
	if S.RefreshFooter then S.RefreshFooter() end
end

---------------------------------------------------------------------------
-- Categories: the auction house's own tree, read from the game
---------------------------------------------------------------------------

local function CopyFilters(list)
	local out = {}
	for _, f in ipairs(type(list) == "table" and list or {}) do
		if type(f) == "table" then
			out[#out + 1] = { classID = f.classID, subClassID = f.subClassID, inventoryType = f.inventoryType }
		end
	end
	return out
end

-- The game's browse categories (AuctionCategories of the auction house UI) as our own nodes:
-- { name, filters, children, parent, depth, path }. Without that table: the item classes and
-- their subclasses the auction house knows (C_AuctionHouse.GetAuctionItemSubClasses).
function S.ReadCategories()
	local roots = {}
	local function Add(list, parent, depth, into)
		for _, c in ipairs(list) do
			local token = type(c.flags) == "table" and c.flags.WOW_TOKEN_FLAG
			if type(c) == "table" and type(c.name) == "string" and c.name ~= "" and not token then
				local node = { name = c.name, filters = CopyFilters(c.filters), parent = parent, depth = depth }
				node.path = (parent and parent.path .. "\1" or "") .. c.name
				into[#into + 1] = node
				if type(c.subCategories) == "table" and c.subCategories[1] then
					node.children = {}
					Add(c.subCategories, node, depth + 1, node.children)
				end
			end
		end
	end
	local src = rawget(_G, "AuctionCategories")
	if type(src) == "table" and src[1] then Add(src, nil, 0, roots) end
	if roots[1] then return roots end
	local classInfo = C_Item and C_Item.GetItemClassInfo or rawget(_G, "GetItemClassInfo")
	local subInfo = C_Item and C_Item.GetItemSubClassInfo or rawget(_G, "GetItemSubClassInfo")
	local subs = AH and AH.GetAuctionItemSubClasses
	if not classInfo then return roots end
	for _, classID in ipairs({ 2, 4, 1, 0, 7, 6, 11, 9, 12, 15 }) do
		local name = classInfo(classID)
		if type(name) == "string" and name ~= "" then
			local node = { name = name, filters = { { classID = classID } }, depth = 0, path = name }
			for _, sub in ipairs(subs and subs(classID) or {}) do
				local sname = subInfo and subInfo(classID, sub)
				if type(sname) == "string" and sname ~= "" then
					node.children = node.children or {}
					node.children[#node.children + 1] = { name = sname, filters = { { classID = classID, subClassID = sub } },
						parent = node, depth = 1, path = name .. "\1" .. sname }
				end
			end
			roots[#roots + 1] = node
		end
	end
	return roots
end

-- The rows the tree shows: the roots, and the children of every expanded node.
function S.VisibleNodes()
	local out = {}
	local function Walk(list)
		for _, n in ipairs(list) do
			out[#out + 1] = n
			if n.children and S.expanded[n.path] then Walk(n.children) end
		end
	end
	Walk(S.nodes)
	return out
end

-- The category tree (Ben, Dec 25): the arrow at the right of a category opens or closes it and
-- nothing else (S.TreeToggle). A click on a row selects that category or sub-category as the search
-- filter (accent colour, the chip next to the search box) without a search; a click on the selected
-- row deselects it. The search waits for the Search button or Enter (an empty box browses the
-- category); a double-click selects and searches at once. Right-click: no category.
function S.TreeToggle(n)
	if not (n and n.children) then return end
	S.expanded[n.path] = not S.expanded[n.path]
	if S.RenderTree then S.RenderTree() end
end

-- Selects a category as the filter, or none (nil). The search waits.
function S.SelectNode(n)
	if n then
		S.node, S.picked = n, true
		Status(L["Press Search or Enter"])
	else
		S.node, S.picked = nil, nil
	end
	ns.RefreshShop()
end

function S.TreeClick(n, button)
	if not n then return end
	if button == "RightButton" or S.node == n then
		S.SelectNode(nil)
		return
	end
	S.SelectNode(n)
end

-- A double-click on a row selects it and searches at once (the first click of it already went
-- through TreeClick, which may have deselected it: selected again here).
function S.TreeDoubleClick(n)
	if not n then return end
	S.node = n
	S.Search(S.box and S.box:GetText() or S.text)
end

function S.Crumb(node)
	local parts = {}
	while node do
		table.insert(parts, 1, node.name)
		node = node.parent
	end
	return table.concat(parts, " › ")
end

---------------------------------------------------------------------------
-- Queries: through the shared Send, one at a time; a running Profit scan pauses (#119 4a)
---------------------------------------------------------------------------

-- The rarities the filter steps through: the lowest quality shown.
local QUALITIES = { "PoorQuality", "CommonQuality", "UncommonQuality", "RareQuality", "EpicQuality", "LegendaryQuality", "ArtifactQuality" }
local RARITY = { { 1 }, { 2 }, { 3 }, { 4 }, { 5 } } -- the lowest quality shown + 1 (0 poor ... 4 epic)
S.RARITY = RARITY
local QUALITY_NAMES = { [0] = L["Poor"], L["Common"], L["Uncommon"], L["Rare"], L["Epic"] } -- when the game has no name

local QualityRGB = ns.QualityRGB -- Core.lua
S.QualityRGB = QualityRGB

-- A quality's name in the client's language (ITEM_QUALITY2_DESC = "Uncommon").
function S.QualityName(q)
	local name = rawget(_G, "ITEM_QUALITY" .. q .. "_DESC")
	if type(name) == "string" and name ~= "" then return name end
	return QUALITY_NAMES[q] or QUALITY_NAMES[1]
end

-- A rarity filter step's label, "<Quality> or better", in the colour of its lowest quality.
function S.RarityText(i)
	local step = RARITY[i] or RARITY[1]
	local text = L["%s or better"]:format(S.QualityName(step[1] - 1))
	local r, g, b = QualityRGB(step[1] - 1)
	if not r then return text end
	return ("|cff%02x%02x%02x%s|r"):format(floor(r * 255 + 0.5), floor(g * 255 + 0.5), floor(b * 255 + 0.5), text)
end

-- The gem of the rarity button and its list (Ben's design A, Dec 24): a diamond in the quality
-- colour, drawn from rotated squares (BencepoUI has no gem art): a dark rim, the stone and a light
-- facet at the top. g:SetQuality(q) colours it with the game's colour of that quality.
local WHITE = "Interface\\Buttons\\WHITE8X8"
function S.Gem(parent, size)
	local g = CreateFrame("Frame", nil, parent)
	g:SetSize(size, size)
	local side = size / math.sqrt(2) -- a square of this side, turned 45°, spans size
	local function Layer(layer, sub, w, y)
		local t = g:CreateTexture(nil, layer, nil, sub)
		t:SetTexture(WHITE)
		t:SetSize(w, w)
		t:SetPoint("CENTER", 0, y or 0)
		if t.SetRotation then t:SetRotation(math.pi / 4) end
		return t
	end
	g.rim = Layer("ARTWORK", 1, side)
	g.stone = Layer("ARTWORK", 2, side - 2.5)
	g.facet = Layer("ARTWORK", 3, side * 0.42, size * 0.17)
	function g:SetQuality(q)
		local r, gr, b = QualityRGB(q)
		r, gr, b = r or 1, gr or 1, b or 1
		self.q, self.rgb = q, { r, gr, b }
		self.rim:SetVertexColor(r * 0.4, gr * 0.4, b * 0.4, 1)
		self.stone:SetVertexColor(r, gr, b, 1)
		self.facet:SetVertexColor(min(r + 0.45, 1), min(gr + 0.45, 1), min(b + 0.45, 1), 0.75)
	end
	g:SetQuality(1)
	return g
end

local function Filters()
	local list, F = {}, Enum and Enum.AuctionHouseFilter or {}
	local from = RARITY[S.rarity or 1] and RARITY[S.rarity or 1][1] or 1
	for i = from, #QUALITIES do
		if F[QUALITIES[i]] ~= nil then list[#list + 1] = F[QUALITIES[i]] end
	end
	if S.usable and F.UsableOnly ~= nil then list[#list + 1] = F.UsableOnly end
	if S.exact and F.ExactMatch ~= nil then list[#list + 1] = F.ExactMatch end
	return list
end

-- The query of the search box, the filters and the category picked.
function S.Query()
	return {
		searchString = S.text or "",
		minLevel = tonumber(S.minLevel) or 0,
		maxLevel = tonumber(S.maxLevel) or 0,
		filters = Filters(),
		itemClassFilters = S.node and CopyFilters(S.node.filters) or {},
		sorts = ns.SORTS,
	}
end

-- Is the auction house free for a query of ours? A Profit purchase or check, the full scan, the
-- crafting price check and the Sell side keep it; a Profit scan does not (it pauses).
local function Held()
	if not ns.ahOpen then return "closed" end
	if full.active then return L["Waiting for the full scan …"] end
	if craft.active then ns.CraftYield() end
	if buy.state and not ns.CheckYields() then return L["Waiting for Snipe's check or purchase …"] end
	local sell = ns.sell
	if sell and (sell.search or sell.posting or sell.all and sell.all.quick) or (ns.OwnBusy and ns.OwnBusy() and not ns.OwnYield()) then return L["Waiting for the Sell side …"] end
	return nil
end

-- A query of ours waits or is under way: the check of your auctions lets it by (ns.OwnYield).
function S.Asking() return ns.ahOpen and (S.pending ~= nil or S.inflight ~= nil) or false end

-- An item is open on the Buy side and was read or bought a moment ago: the Profit side's rounds and
-- checks keep still, so that continuous mode does not get between your clicks (Ben, Dec 27).
function S.Quiet()
	if not (S.sel and ns.ahOpen and ns.Side() == "shop") then return false end
	return S.buying ~= nil or GetTime() - max(S.doneAt or -BUY_QUIET, S.actAt or -BUY_QUIET) < BUY_QUIET
end

-- Queues a query: kind "browse", "more" or "listing". A newer one takes the place of one waiting.
local function Ask(kind, fn)
	if not ns.ahOpen then Status(L["The auction house must be open."]) return end
	-- another tab's query waiting steps back, it goes out afterwards
	if S.pending and S.pending.kind == "ext" then S.parked = S.pending end
	S.pending = { kind = kind, fn = fn }
	S.pendingAt, S.heldText, S.asked = GetTime(), nil, nil
	S.Tick(GetTime()) -- out at once when the auction house is free
end

-- Is something the player asked for waiting? (not the next page of a list, not another tab's query)
local function Wanted()
	local p = S.pending
	return p and (p.kind == "browse" or p.kind == "listing") and p.kind or nil
end

-- The last searches with their times, for /vf debug.
S.times = {}
local function Timed(what)
	local t = S.times[#S.times]
	if t then t[#t + 1] = ("%s %.1f"):format(what, GetTime() - t.at) end
end

-- The player asked for something else while a query is under way (Ben, Jan 1: the search waited forever):
-- an item's auctions and, for an item clicked, the next page are not waited for. A new search waits a
-- moment for the old one's page: its answer looks the same.
local function StepAside(now)
	local want = Wanted()
	if not want or S.inflight == "ext" then return end
	local unsent = ns.pendingSend ~= nil and ns.pendingSend == S.sentFn
	if not (unsent or want == "listing" or S.inflight == "listing" or now - (S.sentAt or now) > OLD_WAIT) then return end
	if unsent then ns.pendingSend = nil end
	S.inflight = nil
end

-- Every tick of the window's clock (VendorFloor.lua Tick). true: our query is under way and
-- nothing else is to be sent this tick.
function S.Tick(now)
	if S.buying == "quote" and now - (S.quoteAt or now) > QUOTE_KEEP then
		if AH.CancelCommoditiesPurchase then pcall(AH.CancelCommoditiesPurchase) end
		S.buying, S.quote = nil, nil
		Status(L["The price expired. Click Buy again."])
		ns.RefreshWindow()
	elseif (S.buying == "quoting" or S.buying == "confirming") and now - (S.buyAt or now) > 12 then
		S.buying = nil
		Status(L["No answer from the auction house."])
		ns.RefreshWindow()
	end
	-- a purchase from a row of equal auctions without its confirmation: read the listing anyway
	if S.pick and S.pick.waitAt and not (S.inflight or S.pending) and S.sel and now - max(S.pick.waitAt, S.bidAt or 0) > 3 then S.Reread() end
	-- a purchase counted for the amount that was never confirmed (somebody was faster): how it looks now
	local g = S.Goal()
	if g and g.wait and S.OnWay(g) == 0 and not (S.inflight or S.pending) then
		g.wait = nil
		S.Reread()
	end
	if S.inflight then StepAside(now) end
	if S.inflight then
		local age = now - (S.sentAt or now)
		if (S.inflight == "browse" or S.inflight == "more") and age > ASK_WAIT and not ns.pendingSend and S.sentFn
			and (S.tries or 0) < ASK_TRIES then
			S.tries, S.sentAt = (S.tries or 0) + 1, now
			Timed("again")
			ns.Send(S.sentFn)
			return true
		end
		if (S.inflight == "listing") and age > HELD_WAIT and S.ReadListings(true) then return true end
		if S.inflight == "listing" and age > LISTING_WAIT and age <= ANSWER_WAIT and not ns.pendingSend and S.sentFn then
			-- once more (another query may have taken its place), a further key of a find at once
			if S.asked or S.sel and S.sel.keys and S.sel.keys[2] then
				S.ReadListings(false)
			else
				S.asked, S.sentAt = true, now
				ns.Send(S.sentFn)
			end
			return true
		end
		if age > ANSWER_WAIT then
			local kind = S.inflight
			S.inflight, S.doneAt = nil, now
			Timed("given up")
			if kind == "listing" then
				S.loading = false
				S.ReadListings(false)
			elseif kind == "ext" then
				return false -- another tab's query (Waylaid): that tab handles its own timeout
			else
				S.searching = false
				Status(L["No answer from the auction house. Search again."])
			end
			ns.RefreshWindow()
			return false
		end
		return true
	end
	if not S.pending and S.parked then S.pending, S.parked = S.parked, nil end
	if S.pending then
		if not ns.ahOpen then S.pending, S.parked = nil, nil return false end
		-- what it waits for stands in the status line, not a search that never ends
		local held = Held()
		if held then
			if S.heldText ~= held then
				S.heldText = held
				Status(held)
			end
			return false
		end
		-- a check of the Profit round goes back into its queue; the checks go on afterwards
		if ns.YieldCheck() then S.resume = true end
		if ns.pendingSend then return false end
		if scan.active or scan.paused then
			-- the Profit scan pauses for our query and starts again afterwards
			S.resume = true
			ns.StopScan()
			S.holdUntil = now + SEND_WAIT
			ns.BuyStatus(L["Paused for a search on the Buy side; it goes on afterwards."])
			return true
		end
		if S.holdUntil and now < S.holdUntil then return true end
		local p = S.pending
		S.pending, S.holdUntil = nil, nil
		S.inflight, S.sentAt = p.kind, now
		S.sentFn, S.tries = p.fn, 0
		if #S.times >= 8 then table.remove(S.times, 1) end
		S.times[#S.times + 1] = { at = S.pendingAt or now, p.kind }
		Timed("ready")
		if p.kind == "browse" then ns.browseGen = (ns.browseGen or 0) + 1 end
		if S.heldText and p.kind == "listing" and S.sel then Status(L["Searching the auctions of %s …"]:format(S.FullName(S.sel))) end
		S.heldText = nil
		ns.Send(p.fn)
		return true
	end
	if S.resume and now - (S.doneAt or 0) > RESUME_WAIT and not S.Quiet() then
		S.resume = nil
		if ns.GroupsHold and ns.GroupsHold() then
			if db.loop or ns.queue[1] then scan.nextAt = now end -- once you leave the page
		elseif ns.ahOpen and not scan.active and not buy.state and not full.active then
			if ns.queue[1] then
				ns.BuyStatus(L["Sniping goes on."])
			elseif ns.StartScan then
				if ns.Sources.On() then ns.NextRound() else ns.StartScan() end
			end
		end
	end
	-- the checks of a Profit scan wait while the Buy side has something waiting
	return false
end

-- Another tab's query (Waylaid's fast scan) through the same queue: it waits for a Profit check,
-- the full scan, the crafting check and the Sell side, and a running Profit scan pauses for it and
-- starts again afterwards, as for a search here. fn is called when the query goes out. That tab calls
-- ns.BuyAnswered() once its answer is read (or given up). false: the auction house is closed.
function ns.BuyAsk(fn)
	if not ns.ahOpen then return false end
	if Wanted() then
		-- never in place of what the player asked for: it goes out after that
		S.parked = { kind = "ext", fn = fn }
		S.Tick(GetTime())
		return true
	end
	S.pending = { kind = "ext", fn = fn }
	S.pendingAt = GetTime()
	S.Tick(GetTime())
	return true
end

-- Is a query handed to ns.BuyAsk still waiting or under way (not replaced by another one)?
function ns.BuyWaiting(fn)
	return (S.pending and S.pending.fn == fn) or (S.parked and S.parked.fn == fn) or (S.inflight == "ext" and S.sentFn == fn) or false
end

-- Nothing waits or is under way: a query that is gone was thrown out, no other search took its place.
function ns.BuyIdle() return S.pending == nil and S.inflight == nil end

function ns.BuyAnswered()
	if S.inflight == "ext" then S.inflight, S.doneAt = nil, GetTime() end
end

-- Searches the box's text in the category picked. From the Search button, Enter, a chip or a
-- double-click in the category tree.
function S.Search(text, inBatch)
	if not inBatch then S.batch, S.maxPrice = nil, nil end
	-- a search of the player's own: no way back any more (one opened from elsewhere runs in the same frame)
	if not inBatch and S.fromAt ~= GetTime() then S.from = nil end
	S.variant = nil
	if text ~= nil then S.text = text end
	S.text = (S.text or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if S.text ~= "" then
		if ns.AddRecentSearch then
			-- Shopping.lua keeps the recent searches and the search history (with the filters, round 13)
			ns.AddRecentSearch(S.text, {
				exact = S.exact, minLevel = S.minLevel, maxLevel = S.maxLevel, usable = S.usable,
				quality = (RARITY[S.rarity or 1] or RARITY[1])[1] - 1, cat = S.node and S.node.path or nil,
			})
		else
			db.recentSearches = db.recentSearches or {}
			local list = db.recentSearches
			for i = #list, 1, -1 do
				if list[i]:lower() == S.text:lower() then table.remove(list, i) end
			end
			table.insert(list, 1, S.text)
			for i = #list, 9, -1 do list[i] = nil end
		end
	end
	if S.text == "" and not S.node then
		Status(L["Type a name or pick a category."])
		return
	end
	S.sel, S.listings, S.pick, S.picked = nil, {}, nil, nil
	S.results, S.listOffset, S.searching, S.full = {}, 0, true, false
	local q = S.Query()
	S.queryAt = GetTime()
	Status(L["Searching …"])
	Ask("browse", function() AH.SendBrowseQuery(q) end)
	ns.RefreshWindow()
end

---------------------------------------------------------------------------
-- Results
---------------------------------------------------------------------------

-- The usual price of exactly this variant: its own price key (level and suffix), for a random-suffix
-- item ("of the Eagle") also the suffix without the level. Never the base item's price for a variant
-- (Ben, Dec 24: every "of Healing" row showed the plain sword's price); nil shows "–".
local function Usual(key, id)
	if not ns.MarketValue then return nil end
	local pk = ns.DealKey and ns.DealKey(key)
	local v = pk and ns.MarketValue(pk)
	local suffix = type(key) == "table" and tonumber(key.itemSuffix) or 0
	if not v and suffix ~= 0 then v = ns.MarketValue(id .. ":0:" .. suffix .. ":0") end
	if not v and suffix == 0 and ns.PlainKey then v = ns.MarketValue(ns.PlainKey(id)) end
	return v
end
S.Usual = Usual

-- Name, quality, icon and whether it is stackable, from the item key (nil while not loaded).
local function KeyInfo(r)
	local info = AH.GetItemKeyInfo and AH.GetItemKeyInfo(r.key)
	if info and info.itemName then
		r.name, r.quality, r.icon, r.commodity = info.itemName, info.quality, info.iconFileID, info.isCommodity and true or false
		return true
	end
	local name, _, quality, _, _, _, _, _, _, icon = ns.GetItemInfo(r.id)
	if name then r.name, r.quality, r.icon = name, quality, icon end
	return name ~= nil
end

-- Weapon DPS per item ID or, for a random-suffix variant, per item key (false: none), read from the
-- game. Variants differ ("of Healing" has much lower DPS in Forever).
-- Why the earlier reads were wrong (Ben, Dec 24, twice): the item key's itemSuffix is the suffix's
-- name entry (14299 ... 14473 in Ben's price keys), not the random property of the link, so
-- item:ID::::::suffix names a property that does not exist, and the item key's own tooltip names the
-- variant but shows the base item's damage. GetItemStats gives the base damage too. The one sure
-- read is the tooltip of an auction's own link (GetItemSearchResultInfo().itemLink): it carries the
-- real random property and the scaling. So a variant's DPS comes only from there, once its auctions
-- are read, kept per item key for the session and in db.variantDps; until then the row shows "?"
-- and its tooltip says how to read it. Plain items: GetItemStats, else the "(%s damage per second)"
-- line of the item's tooltip.
local dpsCache = {}
local dpsLinks = {} -- item key string -> the auction link the variant's DPS was read from
S.dpsCache, S.dpsLinks = dpsCache, dpsLinks
local function Escape(s) return (s:gsub("[%(%)%.%%%+%-%*%?%[%]%^%$]", "%%%0")) end
local dpsPattern
local function DpsPattern()
	if dpsPattern ~= nil then return dpsPattern or nil end
	local t = rawget(_G, "DPS_TEMPLATE")
	local a, b
	if type(t) == "string" then a, b = t:match("^(.-)%%s(.*)$") end
	dpsPattern = a and (Escape(a) .. "([%d%.,]+)" .. Escape(b)) or false
	return dpsPattern or nil
end
S.DpsPattern = DpsPattern

local function Secret(v) return issecretvalue and issecretvalue(v) end

-- The link the earlier versions built for a variant: item:ID::::::suffix (nil without a suffix). Only
-- a marker now (is this a variant?) and a line of /vf debug dps: the suffix is no random property.
function S.VariantLink(key)
	local suffix = type(key) == "table" and tonumber(key.itemSuffix) or 0
	if not (key and key.itemID and suffix and suffix ~= 0) then return nil end
	return "item:" .. key.itemID .. "::::::" .. suffix
end

-- An item key as text: ID, item level and suffix (one variant).
function S.KeyString(key)
	if type(key) ~= "table" or not key.itemID then return nil end
	return key.itemID .. ":" .. (tonumber(key.itemLevel) or 0) .. ":" .. (tonumber(key.itemSuffix) or 0)
end

local function DpsFromLines(data)
	local pattern = DpsPattern()
	if not pattern then return nil end
	for _, line in ipairs(type(data) == "table" and type(data.lines) == "table" and data.lines or {}) do
		local text = type(line) == "table" and line.leftText
		if type(text) == "string" and not Secret(text) then
			local n = text:match(pattern)
			if n then return tonumber((n:gsub(",", "."))) end
		end
	end
	return nil
end
S.DpsFromLines = DpsFromLines

-- The DPS line of a link's tooltip (nil while not loaded or without one).
local function LinkDps(link)
	local tips = rawget(_G, "C_TooltipInfo")
	if not (type(link) == "string" and type(tips) == "table" and tips.GetHyperlink) then return nil end
	local ok, data = pcall(tips.GetHyperlink, link)
	return ok and DpsFromLines(data) or nil
end
S.LinkDps = LinkDps

-- A variant's DPS kept from an auction's link (this session or an earlier one), or nil.
function S.VariantDps(key)
	local ks = S.KeyString(key)
	if not ks then return nil end
	local d = dpsCache[ks]
	if d == nil and db and type(db.variantDps) == "table" then d = db.variantDps[ks] end
	return type(d) == "number" and d > 0 and d or nil
end

-- Keeps the DPS an auction's own link shows for its item key.
function S.KeepVariantDps(key, link)
	local ks = S.KeyString(key)
	if not ks then return nil end
	local d = LinkDps(link)
	if not (d and d > 0) then return nil end
	dpsCache[ks], dpsLinks[ks] = d, link
	if db then
		local saved = type(db.variantDps) == "table" and db.variantDps or {}
		local n = 0
		for _ in pairs(saved) do n = n + 1 end
		if n > 3000 then saved = {} end
		saved[ks] = d
		db.variantDps = saved
	end
	return d
end

-- The DPS of a variant from the link Variants.lua builds out of the learned bonus IDs (round 5:
-- Forever writes the suffix as a bonus ID, item:2078::::::::13:1488::1:1:12920:1:28:5254 for
-- "of Healing"), kept like an auction's own read. nil while the suffix is not learned.
S.builtLinks = {} -- item key string -> the link built for it, and how the entry was found
function S.BuiltDps(key, name)
	local V = ns.Variants
	if not V then return nil end
	local link, how = V.Link(key, name)
	if not link then return nil end
	local ks = S.KeyString(key)
	if ks then S.builtLinks[ks] = { link = link, how = how } end
	return S.KeepVariantDps(key, link)
end

-- Does the game have the item's data now? ns.GetItemInfo also answers from what it kept of a full scan, while the
-- game has long forgotten it: then neither the stats nor the tooltip know the damage.
local function Loaded(id)
	local f = C_Item and C_Item.IsItemDataCachedByID
	if not f then return true end
	local ok, yes = pcall(f, id)
	return not ok or yes and true or false
end
local DPS_TRIES = 3
S.dpsTries = {} -- item ID -> how often its data was asked for

-- id, link: the item; variant: S.VariantLink(key) (non-nil for a random-suffix variant); name: the
-- variant's full name (the full scan's name map). Second result true: the item's data is on its way, read it again
-- when it came (Ben, Jan 1: blue weapons showed no DPS, "none" was kept from a read without their data).
function S.ReadDps(id, link, variant, key, name)
	if variant then return S.VariantDps(key) or S.BuiltDps(key, name) end
	local known = dpsCache[id]
	if known ~= nil then return known or nil end
	local dps
	local tips = rawget(_G, "C_TooltipInfo")
	local stats = (type(C_Item) == "table" and rawget(C_Item, "GetItemStats")) or rawget(_G, "GetItemStats")
	if stats and link then
		local ok, t = pcall(stats, link)
		local v = ok and type(t) == "table" and t.ITEM_MOD_DAMAGE_PER_SECOND_SHORT
		if v and not Secret(v) then dps = tonumber(v) end
	end
	if not dps and type(tips) == "table" and tips.GetItemByID then
		local ok, data = pcall(tips.GetItemByID, id)
		if ok then dps = DpsFromLines(data) end
	end
	dps = dps or LinkDps(link)
	if dps and dps > 0 then
		dpsCache[id] = dps
		return dps
	end
	if not Loaded(id) and (S.dpsTries[id] or 0) < DPS_TRIES then
		S.dpsTries[id] = (S.dpsTries[id] or 0) + 1
		if C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
		return nil, true
	end
	if link then dpsCache[id] = false end -- loaded and shows no DPS
	return nil
end

-- Required level, item class and (weapons) DPS from the item's data. false while not loaded. A
-- weapon variant whose DPS is not read from an auction yet gets dpsUnknown ("?" in the list).
local function Facts(r)
	local _, link, _, _, minLevel, _, _, _, _, _, _, classID = ns.GetItemInfo(r.id)
	if not link then return false end
	r.level = type(minLevel) == "number" and minLevel or 0
	r.classID = classID
	local variant = S.VariantLink(r.key)
	r.dps, r.dpsWait = nil, nil
	if classID == 2 then r.dps, r.dpsWait = S.ReadDps(r.id, link, variant, r.key, r.name) end
	r.dpsUnknown = (classID == 2 and variant and not r.dps) and true or nil
	r.facts = true
	return true
end
S.Facts = Facts

function S.ReadBrowse()
	local list = AH.GetBrowseResults and AH.GetBrowseResults() or {}
	local out = {}
	if not S.batch then wipe(S.waiting) end -- a new search: the old rows wait for nothing
	for _, b in ipairs(list) do
		local key = b.itemKey
		if type(key) == "table" and key.itemID then
			local r = { key = key, id = key.itemID, qty = b.totalQuantity or 0, unit = b.minPrice or 0 }
			if not KeyInfo(r) then r.name, S.missing, S.waiting[r.id] = "item:" .. r.id, true, true end
			if not Facts(r) or r.dpsWait then S.missing, S.waiting[r.id] = true, true end
			if ns.WaylaidSeen and r.name then ns.WaylaidSeen(r.id, r.name) end
			r.usual = Usual(key, r.id)
			-- the cheapest listing now, for crafting costs (round 16): plain items only
			if (key.itemSuffix or 0) == 0 and (key.battlePetSpeciesID or 0) == 0 and r.unit > 0 and ns.NoteLowest
				and not b.containsOwnerItem then -- (the lowest price may be your own)
				ns.NoteLowest(r.id, r.unit)
			end
			out[#out + 1] = r
		end
	end
	if S.maxPrice then
		-- a shopping list's price limit: only what costs at most that per unit
		for i = #out, 1, -1 do
			if out[i].unit > S.maxPrice then table.remove(out, i) end
		end
	end
	if S.variant then S.VariantFilter(out) end
	S.results = out
	S.SortResults()
	if AH.HasFullBrowseResults then S.full = AH.HasFullBrowseResults() and true or false else S.full = true end
	S.searching = false
	S.inflight, S.doneAt = nil, GetTime()
	local b = S.batch
	if b then
		-- a shopping list: one page per term, the results grouped under the term
		local group = b.terms[b.i]
		b.out[#b.out + 1] = { header = group.term, n = #out, note = group.filters and group.filters.note, terms = b.i }
		for _, r in ipairs(out) do b.out[#b.out + 1] = r end
		S.results = b.out
		if b.sorted then S.SortGroups(b.out) end
		b.i = b.i + 1
		if b.terms[b.i] then
			S.ApplyFilters(b.terms[b.i].filters)
			S.Search(b.terms[b.i].term, true)
			S.results = b.out
		else
			S.searching = false
			Status(L["Shopping list %s: %d terms searched."]:format(b.name or "", #b.terms))
			ns.RefreshWindow()
		end
		return
	end
	if not S.full and #out < MAX_RESULTS and AH.RequestMoreBrowseResults and not Wanted() then
		Ask("more", AH.RequestMoreBrowseResults)
	end
	if S.variant and S.VariantDone() then return end
	Status(#out == 0 and L["Nothing on sale for this search."] or (S.full or #out >= MAX_RESULTS) and L["Click an item for its auctions, cheapest first."]
		or L["Reading more results …"])
	ns.RefreshWindow()
end

local CMP = {
	name = function(a, b) return (a.name or "") < (b.name or "") end,
	qty = function(a, b) return a.qty < b.qty end,
	usual = function(a, b) return (a.usual or -1) < (b.usual or -1) end,
	unit = function(a, b) return a.unit < b.unit end,
	level = function(a, b) return (a.level or -1) < (b.level or -1) end,
	dps = function(a, b) return (a.dps or -1) < (b.dps or -1) end,
}
-- A result's name without its suffix, and the suffix ("of the Monkey") or nil.
function S.NameParts(r)
	local V = ns.Variants
	local name = r and r.name or "?"
	local text = r and r.key and V and V.KeyText(r.key, r.name) or nil
	if text and #name > #text + 1 and name:sub(-#text - 1) == " " .. text then name = name:sub(1, -#text - 2) end
	return name, text
end
function S.FullName(r)
	local name, text = S.NameParts(r)
	return text and name .. " " .. text or name
end

-- The order of two results under the sort picked (ties: item ID, then the item key).
local function Before(a, b)
	local cmp = CMP[S.sort.key] or CMP.name
	if cmp(a, b) then return not S.sort.desc end
	if cmp(b, a) then return S.sort.desc end
	if a.id ~= b.id then return a.id < b.id end
	local x, y = S.FullName(a), S.FullName(b)
	if x ~= y then return x < y end
	return (S.KeyString(a.key) or "") < (S.KeyString(b.key) or "")
end

-- A shopping list's results (a header per term, its results under it), sorted: every group in itself,
-- the groups by their first row; a group without results goes last. In place: S.results stays b.out.
local function SortGroups(list)
	local groups, cur = {}, nil
	for _, e in ipairs(list) do
		if e.header then
			cur = { head = e, rows = {} }
			groups[#groups + 1] = cur
		elseif cur then
			cur.rows[#cur.rows + 1] = e
		end
	end
	for _, g in ipairs(groups) do table.sort(g.rows, Before) end
	table.sort(groups, function(x, y)
		local a, b = x.rows[1], y.rows[1]
		if a and b and a ~= b then
			if Before(a, b) then return true end
			if Before(b, a) then return false end
		elseif a or b then
			return a ~= nil
		end
		return (x.head.terms or 0) < (y.head.terms or 0)
	end)
	local n = 0
	for _, g in ipairs(groups) do
		n = n + 1
		list[n] = g.head
		for _, e in ipairs(g.rows) do
			n = n + 1
			list[n] = e
		end
	end
	for i = #list, n + 1, -1 do list[i] = nil end
end
S.SortGroups = SortGroups

function S.SortResults()
	local b = S.batch
	if b and S.results == b.out then
		-- a shopping list keeps the order of its terms until a column is clicked (Ben, Dec 24: a click
		-- on "Cheapest each" did nothing in the Waylaid crate search)
		if b.sorted then SortGroups(b.out) end
		return
	end
	table.sort(S.results, Before)
end

-- A click on a column: sorts the rows shown, on the tab shown (no other tab is opened).
function S.SortBy(key)
	if S.sort.key == key then S.sort.desc = not S.sort.desc else S.sort.key, S.sort.desc = key, false end
	if S.batch and S.results == S.batch.out then S.batch.sorted = true end
	S.SortResults()
	ns.RefreshWindow()
end

---------------------------------------------------------------------------
-- Listings of one item, cheapest first
---------------------------------------------------------------------------

-- Opens the listings of a result (or of any item: ns.ShopOpenItem).
function S.Open(r, requested)
	if requested and S.qtyBox and S.qtyBox:HasFocus() then S.qtyBox:ClearFocus() end
	if S.mark and S.mark.id ~= r.id then S.mark = nil end
	if S.buying == "quote" or S.buying == "quoting" then S.CancelQuote() end
	S.sel, S.listings, S.pick, S.listOffset, S.loading = r, {}, nil, 0, true
	S.qty = max(1, min(floor(tonumber(requested) or 1), 99999))
	S.requested, S.reread, S.goal = requested and S.qty or nil, nil, nil
	if S.requested then
		S.picked = nil
		S.SetGoal(S.qty) -- counts only when the item turns out not to stack
	end
	if ns.Snipe then ns.Snipe.Mini.Release() end
	local key = r.key
	Status(L["Searching the auctions of %s …"]:format(S.FullName(r)))
	Ask("listing", function() AH.SendSearchQuery(key, ns.SORTS, true) end)
	ns.RefreshWindow()
end

-- Reads the open item's auctions again after a purchase. The rows and the place in the list stay until the
-- answer is there (Ben, Dec 30: buying 75 of an item, the list started anew every other purchase).
function S.Reread()
	local key = S.sel.key
	S.reread = true
	Ask("listing", function() AH.SendSearchQuery(key, ns.SORTS, true) end)
	ns.RefreshWindow()
end

-- The auction the next click buys: the cheapest of others; at one price first a row that waits for nothing.
local function NextPick()
	local first
	for _, x in ipairs(S.listings) do
		if (x.own or 0) == 0 then
			if first and x.unit > first.unit then break end
			if not x.waitAt then return x end
			first = first or x
		end
	end
	return first
end

-- A purchase of this item sent a moment ago and not confirmed yet.
local function OnItsWay(id)
	for _, p in pairs(S.sent or {}) do
		if p.id == id and GetTime() - p.at < 3 then return true end
	end
	return false
end

-- Nothing searched or opened: the start page shows (also while a category is picked, but not searched yet).
function S.AtHome()
	return not (S.sel or S.searching or S.loading or S.batch or S.queryAt) and S.results[1] == nil
end

-- Forgets the search shown and its category; the filters stay. A purchase under way is not touched.
function S.Reset()
	if S.buying == "confirming" then return end
	if S.buying == "quote" or S.buying == "quoting" then S.CancelQuote() end
	S.sel, S.listings, S.pick, S.picked, S.batch, S.variant, S.maxPrice = nil, {}, nil, nil, nil, nil, nil
	S.from = nil
	S.results, S.listOffset, S.queryAt, S.node, S.text = {}, 0, nil, nil, ""
	S.searching, S.loading, S.full = false, false, false
	if S.pending and S.pending.kind ~= "ext" then S.pending = nil end -- not sent yet; Waylaid's own query stays
	if S.box then S.box:SetText("") end
	Status("")
	ns.RefreshWindow()
end

-- Is any criterion of the search set? (the reset button shows only then)
function S.AnyCriteria()
	return (S.box and S.box:GetText() or "") ~= "" or S.node ~= nil or (S.minLevel or "") ~= "" or (S.maxLevel or "") ~= ""
		or S.usable and true or S.exact and true or (S.rarity or 1) > 1
end

-- The reset button (Ben, Jan 1): the x in the box and every filter too.
function S.ResetAll()
	if S.buying == "confirming" then return end
	S.minLevel, S.maxLevel, S.usable, S.exact, S.rarity = "", "", false, false, 1
	if S.PaintFilters then S.PaintFilters() end
	S.Reset()
end

function S.Back()
	if S.Goal() then Status("") end -- what the rest costs says nothing without the item
	if S.buying == "quote" or S.buying == "quoting" then S.CancelQuote() end
	S.sel, S.listings, S.pick, S.listOffset = nil, {}, nil, 0
	-- the list was left before it was complete: an answer never read is searched again, missing pages are
	-- read on as long as nobody else searched meanwhile
	if S.queryAt and not S.batch and not S.variant and not S.pending and not (S.inflight and S.inflight ~= "listing") then
		if S.searching then
			S.Search()
		elseif not S.full and S.results[1] and #S.results < MAX_RESULTS and ns.lastSend == S.sentFn then
			S.ReadBrowse()
		end
	end
	ns.RefreshWindow()
end

local function ByUnit(a, b)
	if a.unit ~= b.unit then return a.unit < b.unit end
	return (a.auctionID or 0) < (b.auctionID or 0)
end

-- Reads the selected item's auctions. held: only when the client already has them (no event).
-- true when read.
function S.ReadListings(held, answered)
	local r = S.sel
	if not r then return false end
	local out = {}
	local nc = AH.GetNumCommoditySearchResults and AH.GetNumCommoditySearchResults(r.id) or 0
	local ni = AH.GetNumItemSearchResults and AH.GetNumItemSearchResults(r.key) or 0
	if held and nc == 0 and ni == 0 then return false end
	if nc > 0 and r.commodity ~= false then
		r.commodity = true
		for i = 1, nc do
			local info = AH.GetCommoditySearchResultInfo(r.id, i)
			if info and info.unitPrice and info.quantity then
				local own = ns.OwnUnits(info)
				out[#out + 1] = { auctionID = info.auctionID, unit = info.unitPrice, qty = info.quantity, own = own }
			end
		end
	else
		r.commodity = false
		local mine = ns.OwnInResults and ns.OwnInResults(r.key) or {}
		for i = 1, ni do
			local info = AH.GetItemSearchResultInfo(r.key, i)
			if info and info.buyoutAmount and info.buyoutAmount > 0 then
				-- buyoutAmount is the price of one auction; equal auctions of an item that does not
				-- stack come as one row with quantity = their number (round 18, Green Silk Pack)
				-- per: the units one purchase brings (the rest of the row are further auctions at that price)
				local unit, q, per = ns.ItemResultUnit(info.itemLink or r.id, info.buyoutAmount, info.quantity)
				out[#out + 1] = { auctionID = info.auctionID, buyout = info.buyoutAmount, qty = q, per = per, unit = floor(unit),
					link = info.itemLink, timeLeft = info.timeLeft,
					own = min(q, (mine[i] or (info.containsOwnerItem and info.quantity) or 0) * (per or 1)) }
			end
		end
	end
	table.sort(out, ByUnit)
	S.listings, S.loading = out, false
	if ns.NoteLowest and (r.key == nil or ((r.key.itemSuffix or 0) == 0 and (r.key.battlePetSpeciesID or 0) == 0)) then
		for _, a in ipairs(out) do
			if (a.own or 0) < (a.qty or 1) then ns.NoteLowest(r.id, a.unit, nil, out) break end
		end
	end
	-- A timeout with no rows is not evidence that the item has sold out.
	if ns.WaylaidSearchListings and (answered or out[1]) then ns.WaylaidSearchListings(r, out) end
	-- an auction's own link is the one sure read of a variant's DPS (see S.ReadDps): kept per item
	-- key, and the search result of the same key shows it from now on
	if r.classID == 2 and S.VariantLink(r.key) then
		-- every auction link teaches its suffix's bonus IDs: other variants in the results may show
		-- their DPS now (Variants.lua)
		local V = ns.Variants
		if V then
			for _, a in ipairs(out) do
				if a.link and V.Learn(r.key, a.link) then break end
			end
			for _, e in ipairs(S.results or {}) do
				if e.dpsUnknown and e.key then
					local d = S.BuiltDps(e.key, e.name)
					if d then e.dps, e.dpsUnknown = d, nil end
				end
			end
		end
		for _, a in ipairs(out) do
			local d = a.link and S.KeepVariantDps(r.key, a.link)
			if d then
				r.dps, r.dpsUnknown = d, nil
				local ks = S.KeyString(r.key)
				for _, e in ipairs(S.results or {}) do
					if e.key and S.KeyString(e.key) == ks then e.dps, e.dpsUnknown = d, nil end
				end
				break
			end
		end
	end
	-- a weapon without suffix whose data would not come: the auction's link shows it
	if r.classID == 2 and not r.dps and not S.VariantLink(r.key) then
		for _, a in ipairs(out) do
			local d = LinkDps(a.link)
			if d and d > 0 then
				dpsCache[r.id] = d
				for _, e in ipairs(S.results or {}) do
					if e.id == r.id and not S.VariantLink(e.key) then e.dps, e.dpsWait = d, nil end
				end
				r.dps = d
				break
			end
		end
	end
	if answered then Timed("answer") end
	S.inflight, S.doneAt, S.reread = nil, GetTime(), nil
	-- the cheapest auction of someone else is picked for the button
	S.pick = not r.commodity and NextPick() or nil
	if out[1] then
		r.unit = out[1].unit
		local units = 0
		for _, a in ipairs(out) do units = units + a.qty end
		r.qty = units
	end
	Status(#out == 0 and L["No auctions of this item any more."]
		or r.commodity and L["Set how many to buy; the button shows the total."]
		or L["The cheapest auction is picked; click another to buy that one."])
	if out[1] then S.GoalStatus() end
	ns.RefreshWindow()
	if ns.OnListings then ns.OnListings(r) end
	return true
end

-- Units of stackable goods for sale by others and what n of them cost, cheapest first.
function S.CommodityCost(n)
	local total, left, units = 0, n, 0
	for _, a in ipairs(S.listings) do
		local q = a.qty - min(a.own or 0, a.qty)
		units = units + q
		if left > 0 and q > 0 then
			local take = min(q, left)
			total, left = total + take * a.unit, left - take
		end
	end
	return total, units, left <= 0
end

---------------------------------------------------------------------------
-- Buying: every purchase one click (5a: total on the button; a question only far over usual)
---------------------------------------------------------------------------

function S.CancelQuote()
	if AH.CancelCommoditiesPurchase then pcall(AH.CancelCommoditiesPurchase) end
	S.buying, S.quote = nil, nil
end

-- A quote of the Buy side waiting for its click is let go when the side is left.
function ns.ShopLeave()
	S.from = nil
	if S.buying == "quote" or S.buying == "quoting" then
		S.CancelQuote()
		Status(L["Switched sides: the price waiting for its click was let go."])
	end
end

-- The red warning (#119 item 8): the unit price at least db.confirmOver percent over the usual.
function S.Over(unit, usual)
	usual = usual or (S.sel and S.sel.usual)
	local over = db and db.confirmOver or 50
	if not (usual and usual > 0 and over > 0 and unit) then return nil end
	local pct = floor((unit / usual - 1) * 100 + 0.5)
	return pct >= over and pct or nil
end

-- How many to buy of an item that does not stack (2.2, Ben, Dec 30: 75 Practice Locks, sketch
-- vf_zielmenge_beim_kauf): S.goal = { row, n, got, spent, first }. One auction per click stays, the button
-- counts along and ends at n. Only confirmed purchases count. Not for the finds of Groups (their own limits).
local GOAL_WAIT = 5     -- seconds a purchase without its confirmation counts as under way
local GOAL_RISE = 1.1   -- dearer than this times the first one: the click has to be repeated
local GOAL_HOLD = 0.8   -- seconds until the repeated click counts (fast clicks must not run through)

function S.Goal()
	local g = S.goal
	return g and S.sel == g.row and g.row.commodity == false and g or nil
end

function S.SetGoal(n)
	local g = S.goal
	if n < 2 or not S.sel then S.goal = nil return end
	if g and g.row == S.sel and g.got < g.n and n > g.got then g.n = n return end
	S.goal = { row = S.sel, n = n, got = 0, spent = 0 }
end

-- Units sent for the goal and not confirmed yet.
function S.OnWay(g)
	local n = 0
	for _, p in pairs(S.sent or {}) do
		if p.goal == g and GetTime() - p.at < GOAL_WAIT then n = n + p.qty end
	end
	return n
end

-- The status line while a goal counts. false: no goal.
function S.GoalStatus()
	local g = S.Goal()
	if not g then return false end
	local left = g.n - g.got - S.OnWay(g)
	if g.got >= g.n then
		Status(L["Done, paid %s."]:format(Money(g.spent)))
	elseif left > 0 then
		local total, units, enough = S.CommodityCost(left)
		if units == 0 then
			Status(L["None for sale"])
		elseif enough then
			Status(L["About %s to go."]:format(Money(total)))
		else
			Status(L["Only %d for sale, about %s."]:format(units, Money(total)))
		end
	end
	return true
end

-- A clearly dearer auction than the first one: true = this click only says so, the next one buys.
local function Dearer(g, a)
	if not g.first or a.unit <= g.first * GOAL_RISE then return false end
	Status(L["Dearer now: %s, the first was %s. Click again to buy."]:format(Money(a.unit), Money(g.first)))
	g.first, g.holdTo = a.unit, GetTime() + GOAL_HOLD
	if C_Timer and C_Timer.After then C_Timer.After(GOAL_HOLD + 0.05, function() ns.RefreshWindow() end) end
	ns.RefreshWindow()
	return true
end

-- What the button says and whether it can be clicked.
function S.ButtonState()
	local r = S.sel
	if not r then return L["Buy …"], false end
	local g = S.Goal()
	if g and g.got >= g.n then return L["%d bought"]:format(g.got), false end
	if S.reread and not S.loading and (S.inflight == "listing" or S.pending and S.pending.kind == "listing") then return L["Buying …"], false end
	if S.loading or S.inflight == "listing" then return L["Searching …"], false end
	if buy.state and not ns.CheckYields() then return L["Busy: a snipe is being bought"], false end
	if r.commodity then
		if S.buying == "quoting" then return L["Getting the price …"], false end
		if S.buying == "confirming" then return L["Buying …"], false end
		if S.buying == "quote" then return L["Confirm: %d for %s"]:format(S.qty, Money(S.quote or 0)), true end
		local total, units, enough = S.CommodityCost(S.qty)
		if units == 0 then return L["None for sale"], false end
		if not enough then return L["Only %d for sale"]:format(units), false end
		return L["Buy %d for %s"]:format(S.qty, Money(total)), true
	end
	local a = S.pick
	if not a then return S.listings[1] and L["Only your own auctions"] or L["None for sale"], false end
	if (a.own or 0) > 0 then return L["Your own auction"], false end
	-- a purchase from a row of several equal auctions: the next waits for the fresh listing
	if a.waitAt then return L["Buying …"], false end
	local per = a.per or a.qty
	if g then
		local sofar = g.got + S.OnWay(g)
		if sofar >= g.n then return L["Buying …"], false end
		return L["Buy %d of %d for %s"]:format(min(sofar + per, g.n), g.n, Money(a.buyout)), GetTime() >= (g.holdTo or 0)
	end
	if per > 1 then return L["Buy %d× for %s"]:format(per, Money(a.buyout)), true end
	return L["Buy for %s"]:format(Money(a.buyout)), true
end

local function PlaceBid(a)
	local r = S.sel
	if not (r and a and a.buyout) then return end
	if GetMoney() < a.buyout then Status(L["Not enough gold."]) return end
	ns.ExpectDbError()
	AH.PlaceBid(a.auctionID, a.buyout)
	-- one purchase is one auction (per units); a row of several equal auctions keeps the rest
	-- (Ben, Dec 25: it bought one of several at the same price and moved on). Its next auction
	-- comes from a fresh search once this purchase is confirmed (S.Tick: after 3 s at the latest),
	-- then the next click buys it. Other rows at the same price go first: they need no search.
	local per = a.per or a.qty
	local more = a.qty > per
	S.sent = S.sent or {}
	S.sent[a.auctionID] = { name = r.name, qty = per, cost = a.buyout, at = GetTime(), id = r.id, more = more, row = r }
	S.bidAt = GetTime()
	local g = S.Goal()
	if g then
		S.sent[a.auctionID].goal = g
		g.first, g.wait = g.first or a.unit, true
	end
	if more then
		a.qty, a.waitAt = a.qty - per, GetTime()
	else
		for i, x in ipairs(S.listings) do
			if x == a then table.remove(S.listings, i) break end
		end
	end
	S.pick = NextPick()
	if not S.GoalStatus() then Status(L["Purchase sent: %s ×%d for %s."]:format(a.link or r.name, per, Money(a.buyout))) end
	ns.RefreshWindow()
end

local function StartQuote()
	local r = S.sel
	local total = S.CommodityCost(S.qty)
	if GetMoney() < total then Status(L["Not enough gold."]) return end
	S.estimate, S.buying, S.buyAt = total, "quoting", GetTime()
	AH.StartCommoditiesPurchase(r.id, S.qty)
	Status(L["Getting the price of %d× %s …"]:format(S.qty, r.name or "?"))
	ns.RefreshWindow()
end

-- Asks first in our own popup when the price is far over the usual (setting); else at once.
local function Guarded(unit, go)
	local pct = S.Over(unit)
	local yes = S.overOk
	if not pct or yes and yes.r == S.sel and unit <= yes.unit then return go() end
	local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
	if not (UI and UI.Confirm) then return go() end
	local r = S.sel
	UI:Confirm(ns.ui and ns.ui.T, {
		key = "VendorFloorShopOver",
		title = L["Far over the usual price"],
		text = "|cffff5a4a" .. L["%s costs %s each: %d%% over its usual price of %s."]:format(r.name or "?", Money(unit), pct, Money(r.usual)) .. "|r",
		accept = L["Buy anyway"], cancel = L["Cancel"],
		-- the game refused a purchase started from the question's button (ADDON_ACTION_BLOCKED, Ben, Dec 28):
		-- the yes is kept for this item up to this price, the next click on the big button buys
		onAccept = function()
			if S.sel ~= r then return end
			S.overOk = { r = r, unit = unit }
			Status(L["Allowed for this item: click the button once more to buy."])
			ns.RefreshWindow()
		end,
	})
end

function S.Action()
	local r = S.sel
	local _, enabled = S.ButtonState()
	if not (r and enabled and ns.ahOpen) then return end
	S.actAt = GetTime()
	ns.YieldCheck()
	if r.commodity then
		if S.buying == "quote" then
			if GetMoney() < (S.quote or 0) then
				S.CancelQuote()
				Status(L["Not enough gold."])
				return
			end
			S.buying, S.buyAt = "confirming", GetTime()
			-- what is on its way: another item or amount may be picked before the answer
			S.confirming = { r = r, qty = S.qty, total = S.quote }
			AH.ConfirmCommoditiesPurchase(r.id, S.qty)
			ns.RefreshWindow()
			return
		end
		local total = S.CommodityCost(S.qty)
		Guarded(ceil(total / max(S.qty, 1)), StartQuote)
		return
	end
	local a = S.pick
	local g = S.Goal()
	if a and not (g and Dearer(g, a)) then Guarded(a.unit, function() PlaceBid(a) end) end
end

function S.SetQty(n)
	n = floor(tonumber(n) or 1)
	local old = S.qty
	S.qty = max(1, min(n, 99999))
	if S.sel and S.sel.commodity == false then
		S.SetGoal(S.qty)
		S.GoalStatus()
	end
	-- a price under way is for the old amount: it must not stand next to the new one
	if S.buying == "quote" or (S.buying == "quoting" and S.qty ~= old) then S.CancelQuote() end
	ns.RefreshWindow()
end

---------------------------------------------------------------------------
-- Events of our own (the main handlers only act on the Profit side's state)
---------------------------------------------------------------------------

-- The auction bought was the cheapest listed, and is gone: until the next search it is not the price of others on
-- Sell (Ben, Jan 1: 20 pieces just bought stood there as "below cost", next to their own purchase).
function S.ForgetLow(row, name, qty, cost)
	local key = row and row.key
	if type(key) ~= "table" or not key.itemID or row.mat or row.commodity or type(db and db.lows) ~= "table" or (qty or 0) < 1 then return end
	local unit, G = cost / qty, ns.Groups
	local base = ns.GetItemInfo(key.itemID)
	local suffix = (key.itemSuffix or 0) == 0 and base and name and name ~= base and name:sub(1, #base) == base and name:sub(#base + 1)
	for _, k in ipairs({ key, suffix and G and G.SuffixKey and G.SuffixKey(key.itemID, key.itemLevel, suffix) or nil }) do
		local pk = ns.DealKey(k)
		local low = db.lows[pk]
		if low and low[1] >= unit - 1 and low[1] <= unit + 1 then db.lows[pk] = nil end
	end
end

-- A purchase, for the books: the finds of the addon's own groups (GroupScan.lua), else what you paid, for
-- the break-even on Sell.
function S.Record(row, id, name, qty, cost)
	local b = S.batch
	if b then
		b.got = b.got or {}
		b.got[id] = (b.got[id] or 0) + (qty or 0)
	end
	local G = ns.Groups
	-- to disenchant: never sold as it is, so not in the books of the groups
	local group = not (row and row.de) and ns.GroupBook and ns.GroupBook.Bought(row, id, name, qty, cost) or nil
	if not (G and G.Own and G.Own.Record(row, qty, cost)) and ns.Paid then ns.Paid.Add(id, name, qty, cost, nil, group) end
	if G and G.Stock then G.Stock.Bought(id, name, qty) end
	S.ForgetLow(row, name, qty, cost)
	-- a reagent of the crafting tab's run, for the balance (CraftPlan.lua)
	if not (row and row.group) and ns.CraftPlan and ns.CraftPlan.Record then ns.CraftPlan.Record(id, qty, cost) end
end

local ev = {}
function ev.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
	if S.inflight ~= "browse" and S.inflight ~= "more" then return end
	Timed("answer")
	if not S.queryAt or Wanted() == "browse" then
		-- the answer of a search cleared meanwhile (S.Reset), or of the one before the search waiting
		S.inflight, S.doneAt = nil, GetTime()
		return
	end
	S.ReadBrowse()
end
ev.AUCTION_HOUSE_BROWSE_RESULTS_ADDED = ev.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED
function ev.COMMODITY_SEARCH_RESULTS_UPDATED(id)
	if S.inflight == "listing" and S.sel and S.sel.id == id then
		S.sel.commodity = true
		S.ReadListings(false, true)
	end
end
ev.COMMODITY_SEARCH_RESULTS_ADDED = ev.COMMODITY_SEARCH_RESULTS_UPDATED
function ev.ITEM_SEARCH_RESULTS_UPDATED(key)
	if S.inflight == "listing" and S.sel and type(key) == "table" and key.itemID == S.sel.id then
		S.sel.commodity = false
		S.ReadListings(false, true)
	end
end
ev.ITEM_SEARCH_RESULTS_ADDED = ev.ITEM_SEARCH_RESULTS_UPDATED
function ev.COMMODITY_PRICE_UPDATED(unit, total)
	if S.buying ~= "quoting" then return end
	-- a material group's row: never above its limit (GroupsMat.lua)
	if ns.QuoteRefused and ns.QuoteRefused(S.sel, S.qty, unit, total, S.estimate) then
		S.CancelQuote()
		Status(L["Not bought: the price is above the group's limit now."])
		S.Open(S.sel)
		return
	end
	S.buying, S.quote, S.quoteAt = "quote", total, GetTime()
	if total and S.estimate and total > S.estimate then
		Status(L["The price rose to %s meanwhile: confirm or change the amount."]:format(Money(total)))
	else
		Status(L["Price held for a few seconds: click Confirm to buy."])
	end
	ns.RefreshWindow()
end
function ev.COMMODITY_PRICE_UNAVAILABLE()
	if S.buying ~= "quoting" then return end
	S.buying = nil
	Status(L["No price from the auction house: fewer for sale now."])
	ns.RefreshWindow()
end
function ev.COMMODITY_PURCHASE_SUCCEEDED()
	if S.buying ~= "confirming" then return end
	local p = S.confirming
	local r, bought = p and p.r, p and p.qty or S.qty
	S.buying, S.confirming = nil, nil
	Status(L["Bought: %s ×%d for %s."]:format(r and r.name or "?", bought, Money(p and p.total or 0)))
	S.quote = nil
	if r and p then S.Record(r, r.id, r.name, bought, p.total) end
	if ns.GroupBought then ns.GroupBought(r, bought) end
	if r and S.sel == r then
		S.Open(r) -- the auctions as they are now
	else
		ns.RefreshWindow()
	end
	if r and ns.OnShopBought then pcall(ns.OnShopBought, r.id, bought) end
	if r and ns.CraftBought then pcall(ns.CraftBought, r.id, bought) end -- crafting tab (CraftPlan.lua)
end
function ev.COMMODITY_PURCHASE_FAILED()
	if S.buying ~= "confirming" and S.buying ~= "quoting" then return end
	S.buying, S.quote = nil, nil
	Status(L["Purchase failed."])
	ns.RefreshWindow()
end
function ev.AUCTION_HOUSE_PURCHASE_COMPLETED(auctionID)
	local p = S.sent and S.sent[auctionID]
	if not p then return end
	S.sent[auctionID] = nil
	S.Record(p.row, p.id, p.name, p.qty, p.cost)
	local g = p.goal
	if g then
		g.got, g.spent = g.got + p.qty, g.spent + p.cost
		if S.OnWay(g) == 0 then g.wait = nil end
	end
	if not (g and g == S.Goal() and S.GoalStatus()) then
		Status(L["Bought: %s ×%d for %s."]:format(p.name or "?", p.qty, Money(p.cost)))
	end
	if ns.OnShopBought then pcall(ns.OnShopBought, p.id, p.qty) end
	if ns.CraftBought then pcall(ns.CraftBought, p.id, p.qty) end
	-- the next click is for a row bought from: read it again for its next auction, once nothing is on its way
	-- (a watched item or one of Market Flips: always, its limit is checked again)
	local own = p.row and p.row.mat
	if own and ns.GroupBought then ns.GroupBought(p.row, p.qty) end
	if S.sel and S.sel.id == p.id and not S.inflight and (own or S.pick and S.pick.waitAt) and not OnItsWay(p.id) then S.Reread() end
	if g then ns.RefreshWindow() end
	-- the same redraw as for Groups' own list (its event handler finds nothing left to do)
	if ns.Groups and ns.Groups.Bought then ns.Groups.Bought(auctionID) end
end
-- Item data comes in bursts (hundreds of events a second while the auction house loads names,
-- Auctionator and the bags ask for theirs; Ben's SpikeSpotter log, Dec 25: 40-86 ms per frame for a
-- minute). Each event only notes its item when a result row waits for it; one flush 0.2 s later reads
-- just those rows (about 4 ms per frame, the rest on the next frame) and redraws the list once.
S.waiting, S.arrived = {}, {}
local FLUSH_DELAY, FLUSH_BUDGET = 0.2, 4
local function Clock()
	local f = rawget(_G, "debugprofilestop")
	return f and f() or 0
end
function S.FlushArrived()
	S.flushAt = nil
	local arrived = S.arrived
	if not next(arrived) then return end
	local t0, changed, resort = Clock(), false, false
	local start = S.flushRow or 1
	local results = S.results
	for i = start, #results do
		local r = results[i]
		if r.id and arrived[r.id] then
			if r.name and r.name:find("^item:") then
				if KeyInfo(r) then changed = true else S.waiting[r.id] = true end
			end
			if not r.header and (not r.facts or r.dpsWait) then
				if Facts(r) then changed, resort = true, true end
				if not r.facts or r.dpsWait then S.waiting[r.id] = true end
			end
		end
		if i < #results and Clock() - t0 > FLUSH_BUDGET then
			-- the rest on the next frame
			S.flushRow, S.flushChanged = i + 1, (S.flushChanged or changed)
			S.flushAt = true
			if C_Timer and C_Timer.After then C_Timer.After(0, S.FlushArrived) end
			return
		end
	end
	changed = changed or S.flushChanged
	S.flushRow, S.flushChanged = nil, nil
	wipe(arrived)
	S.missing = next(S.waiting) ~= nil
	if S.variant then
		S.VariantFilter(S.results)
		if S.VariantDone() then return end
		changed = true
	end
	if not changed then return end
	-- a sort by level or DPS takes the values that came in
	if resort and (S.sort.key == "level" or S.sort.key == "dps") then S.SortResults() end
	-- only the rows: the tree, chips and footer did not change
	if S.panel and S.panel:IsShown() and S.tab == "Search" and S.RenderList then S.RenderList() end
end
function ev.ITEM_KEY_ITEM_INFO_RECEIVED(id)
	if not S.missing then return end
	id = tonumber(id)
	if id then
		if not S.waiting[id] then return end
		S.waiting[id] = nil
		S.arrived[id] = true
	else
		for wid in pairs(S.waiting) do S.arrived[wid] = true end
		wipe(S.waiting)
	end
	if S.flushAt then return end
	S.flushAt = true
	if C_Timer and C_Timer.After then C_Timer.After(FLUSH_DELAY, S.FlushArrived) else S.FlushArrived() end
end
ev.GET_ITEM_INFO_RECEIVED = ev.ITEM_KEY_ITEM_INFO_RECEIVED
ev.ITEM_DATA_LOAD_RESULT = ev.ITEM_KEY_ITEM_INFO_RECEIVED
function ev.AUCTION_HOUSE_CLOSED()
	S.pending, S.inflight, S.buying, S.quote, S.resume, S.holdUntil, S.parked = nil, nil, nil, nil, nil, nil, nil
	S.loading, S.searching = false, false
end
local events = CreateFrame("Frame")
for e in pairs(ev) do pcall(events.RegisterEvent, events, e) end
events:SetScript("OnEvent", function(_, e, ...) ns.Timed("search " .. e, ns.OneRefresh, ev[e], ...) end)
S.events = ev

---------------------------------------------------------------------------
-- Opening an item or a search from elsewhere (other tabs, the tooltip, Waylaid)
---------------------------------------------------------------------------

-- Where the player comes from when an item or a search opens here from somewhere else: { label, go }; nil
-- on Search and its own pages (2.1, Ben, Dec 28: Shift-click an item on Sell, look at its prices, go back).
function S.Origin()
	local side = ns.Side()
	if side == "sell" then return { label = L["Sell"], go = function() ns.SetSide("sell") end } end
	if db and db.tab == "craft" then return { label = L["Crafting"], go = ns.ShowCraft } end
	if side == "buy" then return { label = L["Snipe"], go = function() ns.SetSide("buy") end } end
	for _, t in ipairs(TABS) do
		if t.key == S.tab and t.key ~= "Search" then return { label = t.label, go = function() S.SetTab(t.key) end } end
	end
end

-- The Back button: the same as a click on that side or tab.
function S.GoBack()
	local from = S.from
	S.from = nil
	if from then from.go() end
end

-- fresh: opened on its own, without a way back.
function ns.ShowBuyTab(name, fresh)
	if not ns.FeatureOn("buy") then return end
	S.from, S.fromAt = not fresh and (S.Origin() or S.from) or nil, GetTime()
	if ns.Side() ~= "shop" then ns.SetSide("shop") end
	S.SetTab(ALIAS[name] or name)
end

-- Buy switched off: what waits or goes on by itself is dropped.
function ns.ShopOff()
	ns.ShopLeave()
	S.pending, S.batch, S.variant, S.holdUntil = nil, nil, nil, nil
	S.loading, S.searching = false, false
end

-- The filters of a shopping list term (Shopping.lua S.Filters): exact, minLevel, maxLevel,
-- quality (the lowest, 0 = poor), maxPrice (per unit).
function S.ApplyFilters(f)
	f = f or {}
	S.exact = f.exact and true or false
	S.minLevel = f.minLevel and tostring(f.minLevel) or ""
	S.maxLevel = f.maxLevel and tostring(f.maxLevel) or ""
	S.rarity = f.quality and min(max(floor(f.quality) + 1, 1), #RARITY) or 1
	S.maxPrice = f.maxPrice and f.maxPrice > 0 and f.maxPrice or nil
	if S.PaintFilters then S.PaintFilters() end
end

-- Shows an item's auctions on the Search tab. qty: the amount to buy (the Waylaid goal planner's buy
-- list, a craft's reagents); every purchase stays the player's click.
function ns.ShopOpenItem(itemID, qty)
	if not (itemID and ns.FeatureOn("buy")) then return end
	ns.ShowBuyTab("Search")
	local key = AH.MakeItemKey and AH.MakeItemKey(itemID) or { itemID = itemID }
	local r = { key = key, id = itemID, qty = 0, unit = 0 }
	if not KeyInfo(r) then r.name = "item:" .. itemID end
	r.usual = Usual(key, itemID)
	S.Open(r)
	if tonumber(qty) and qty > 1 then
		S.qty = min(floor(qty), 99999)
		S.SetGoal(S.qty) -- counts only when the item turns out not to stack
	end
end

-- For the other tabs (BuyKit.lua, Shopping.lua, Waylaid.lua, History.lua):
-- An explicit target from Waylaid (Kit.OpenListings) also controls price-row
-- selection. Crafting still opens its own quantities through ns.ShopOpenItem.
function ns.BuySearchItem(id, target, name)
	if not target then return ns.ShopOpenItem(id) end
	if not id then return end
	local key = AH.MakeItemKey and AH.MakeItemKey(id) or { itemID = id }
	return S.OpenNamed(id, name, key, target)
end

-- The name in the search box, as if typed (shift-click: the player sees what is searched).
function S.ShowTerm(name)
	S.text = name
	if S.box then S.box:SetText(name) end
end

-- A plain item (or a variant whose exact item key is known): its auctions by that key, the name in
-- the search box and the item as the result list behind them.
function S.OpenNamed(id, name, key, target)
	if not ns.FeatureOn("buy") then return end
	ns.ShowBuyTab("Search")
	S.node, S.batch, S.maxPrice, S.variant = nil, nil, nil, nil
	if key then
		local r = { key = key, id = id, qty = 0, unit = 0 }
		if not KeyInfo(r) then r.name = name or ("item:" .. id) end
		r.usual = Usual(key, id)
		if target then name = r.name end
		S.Open(r, target)
	else
		ns.BuySearchItem(id)
	end
	if name then S.ShowTerm(name) end
	if S.sel and S.sel.id == id then S.results, S.full, S.searching = { S.sel }, true, false end
	if ns.RefreshWindow then ns.RefreshWindow() end
end

-- An item that has no key to hand (a link of a random-suffix variant, or gear, whose key carries
-- the item level): a browse search by its full name, filtered to exactly this item. base: the
-- item's own name without suffix, searched instead when the full name finds nothing.
function S.SearchExact(id, name, base)
	if not ns.FeatureOn("buy") then return end
	ns.ShowBuyTab("Search")
	S.node = nil
	S.usable = false -- "Usable only" would hide the item asked for
	S.ApplyFilters(nil)
	S.Search(name)
	S.ShowTerm(name)
	S.variant = { id = id, name = name, plain = name == base, base = base ~= name and base or nil }
end

-- Keeps the rows of the item asked for. A row whose own name is not loaded yet stays until it is.
function S.VariantFilter(out)
	local v = S.variant
	for i = #out, 1, -1 do
		local r = out[i]
		local keep = r.id == v.id
		if keep then
			local suffix = tonumber(r.key.itemSuffix) or 0
			if v.plain then
				keep = suffix == 0
			else
				local info = AH.GetItemKeyInfo and AH.GetItemKeyInfo(r.key)
				if info and info.itemName then
					keep = info.itemName == v.name
				else
					keep = suffix ~= 0
					if keep then S.missing, S.waiting[r.id] = true, true end
				end
			end
		end
		if not keep then table.remove(out, i) end
	end
end

local function NamesLoaded(out)
	if S.variant.plain then return true end
	for _, r in ipairs(out) do
		local info = AH.GetItemKeyInfo and AH.GetItemKeyInfo(r.key)
		if not (info and info.itemName) then return false end
	end
	return true
end

-- The browse answer is complete: one match opens its auctions, several stay listed, none says so
-- (after one more search by the base name). true when it took over.
function S.VariantDone()
	local v = S.variant
	if not (v and S.full and NamesLoaded(S.results)) then return false end
	local n = #S.results
	if n == 0 and v.base and not v.again then
		v.again, S.searching, S.full = true, true, false
		local q = S.Query()
		q.searchString = v.base
		Ask("browse", function() AH.SendBrowseQuery(q) end)
		ns.RefreshWindow()
		return true
	end
	S.variant = nil
	if n == 0 then
		Status(L["%s: none on sale."]:format(v.name))
	elseif n == 1 then
		S.Open(S.results[1])
	else
		return false
	end
	ns.RefreshWindow()
	return true
end

-- Shift + left-click on an item (chat link, bag, VendorFloor's lists) searches it on the Buy side
-- while VendorFloor is on screen at the auction house. item: an item ID or link, key: its item key
-- when the list has one. true when searched.
-- A focused edit box (chat, any field) keeps the game's own shift-click.
-- WoW Forever writes a random suffix as a bonus ID in the link, not in its suffix field (see
-- Variants.lua): a variant is told by its name differing from the item's own.
function ns.ShiftSearch(item, key)
	local f = ns.ui
	-- Buy switched off: the game's own shift-click stays
	if not (item and ns.ahOpen and f and f.IsVisible and f:IsVisible() and ns.FeatureOn("buy")) then return false end
	if not (IsShiftKeyDown and IsShiftKeyDown()) then return false end
	if GetMouseButtonClicked and GetMouseButtonClicked() == "RightButton" then return false end
	if GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus() then return false end
	local active = _G["ChatEdit_GetActiveWindow"] -- older clients; by name: deprecated in the annotations
	if active and active() then return false end
	if ChatFrameUtil and ChatFrameUtil.GetActiveWindow and ChatFrameUtil.GetActiveWindow() then return false end
	local link = type(item) == "string" and item or nil
	local id = tonumber(item) or (link and tonumber(link:match("item:(%d+)")))
	if not id then return false end
	local base = ns.GetItemInfo(id)
	local name = ns.LinkName(link)
	if not name or name == "" then name = base end
	local suffix = type(key) == "table" and tonumber(key.itemSuffix) or 0
	local gear = ns.KeepsLevel and ns.KeepsLevel(id)
	if type(key) == "table" and key.itemID == id and (suffix ~= 0 or (gear and (tonumber(key.itemLevel) or 0) > 0)) then
		ns.BuyOpenNamed(id, name, key)
	elseif name and (gear or (base and name ~= base)) then
		ns.BuySearchExact(id, name, base or name)
	else
		ns.BuyOpenNamed(id, name)
	end
	return true
end
ns.BuyOpenNamed, ns.BuySearchExact = S.OpenNamed, S.SearchExact
if HandleModifiedItemClick and hooksecurefunc then
	hooksecurefunc("HandleModifiedItemClick", function(link) ns.ShiftSearch(link) end)
end
-- One term with a shopping list's filters.
function ns.BuySearchTerm(term, filters)
	if not ns.FeatureOn("buy") then return end
	ns.ShowBuyTab("Search")
	S.node = nil
	S.ApplyFilters(filters)
	local maxPrice = S.maxPrice
	S.Search(term)
	S.maxPrice = maxPrice
	if S.box then S.box:SetText(S.text or "") end
end
-- A whole list in one go ({ { term, filters }, ... }), the results grouped per term.
function ns.BuySearchList(terms, name, amountFor)
	if type(terms) ~= "table" or not terms[1] or not ns.FeatureOn("buy") then return end
	ns.ShowBuyTab("Search")
	S.node = nil
	S.ApplyFilters(terms[1].filters)
	local maxPrice = S.maxPrice
	S.Search(terms[1].term)
	S.maxPrice = maxPrice
	S.batch = { name = name, terms = terms, i = 1, out = {}, amountFor = amountFor }
	if S.box then S.box:SetText("") end
end

-- /vf debug dps: what VendorFloor knows about the DPS of the result under the mouse (else the item
-- whose auctions are shown, else the first weapon of the results), for Ben to send.
function ns.ShopDebugDps()
	local P = ns.Print or print
	local row = S.hoverRow
	local r = row and (row.result or (row.listing and S.sel)) or S.sel
	if not r then
		for _, e in ipairs(S.results or {}) do
			if e.classID == 2 then r = e break end
		end
	end
	if not (r and r.key) then return P("debug dps: hover a result of the Buy side's search (or open its auctions) first.") end
	local key, tips = r.key, rawget(_G, "C_TooltipInfo")
	local function TipDps(fn, ...)
		if not (type(tips) == "table" and tips[fn]) then return "no API" end
		local ok, data = pcall(tips[fn], ...)
		if not (ok and type(data) == "table") then return "error" end
		local first = type(data.lines) == "table" and data.lines[1] and data.lines[1].leftText
		return ("%s (%d lines, \"%s\")"):format(tostring(DpsFromLines(data)), type(data.lines) == "table" and #data.lines or 0, tostring(first))
	end
	local ks = S.KeyString(key)
	P(("debug dps: %s  itemID=%s itemLevel=%s itemSuffix=%s battlePet=%s classID=%s"):format(tostring(r.name), tostring(key.itemID),
		tostring(key.itemLevel), tostring(key.itemSuffix), tostring(key.battlePetSpeciesID), tostring(r.classID)))
	local built = S.VariantLink(key)
	P(("  built link: %s  tooltip DPS: %s"):format(tostring(built), built and TipDps("GetHyperlink", built) or "-"))
	local V = ns.Variants
	local vlink, how
	if V then vlink, how = V.Link(key, r.name) end
	P(("  variant link (learned bonus IDs): %s  via %s  tooltip DPS: %s"):format(vlink and vlink or "none (suffix not learned yet: open one of its auctions or run a full scan)",
		tostring(how), vlink and TipDps("GetHyperlink", vlink) or "-"))
	if V then for _, line in ipairs(V.DebugLines(key, r.name)) do P(line) end end
	P(("  item key tooltip DPS: %s"):format(TipDps("GetItemKey", key.itemID, key.itemLevel or 0, key.itemSuffix or 0)))
	local link = (ks and dpsLinks[ks]) or (S.sel == r and S.listings[1] and S.listings[1].link) or nil
	P(("  auction link: %s  tooltip DPS: %s"):format(link and link:gsub("|", "||") or "none (open its auctions)", link and TipDps("GetHyperlink", link) or "-"))
	local saved = db and type(db.variantDps) == "table" and ks and db.variantDps[ks]
	P(("  cached: session=%s saved=%s shown=%s%s"):format(tostring(ks and dpsCache[ks]), tostring(saved), tostring(r.dps),
		r.dpsUnknown and " (?)" or ""))
end

---------------------------------------------------------------------------
-- The panel
---------------------------------------------------------------------------

local function Box(parent, w, numeric)
	local C = ns.C
	local b = CreateFrame("EditBox", nil, parent, "BackdropTemplate")
	b:SetSize(w, 26)
	b:SetAutoFocus(false)
	b:SetFontObject("ChatFontNormal")
	b:SetTextInsets(8, 8, 0, 0)
	b:SetTextColor(C.text[1], C.text[2], C.text[3])
	if numeric then b:SetNumeric(true) b:SetMaxLetters(5) b:SetJustifyH("CENTER") end
	ns.Flat(b, C.well, C.line)
	b:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	b:SetScript("OnEditFocusGained", function(self) ns.Flat(self, C.well, C.gold) end)
	b:SetScript("OnEditFocusLost", function(self) ns.Flat(self, C.well, C.line) end)
	return b
end

-- A text that fits its width: the small font, then two lines (texts are never cut, #117).
local function Fit(fs, w, normal, small)
	fs:SetFontObject(normal)
	fs:SetWidth(w)
	fs:SetWordWrap(false)
	if TW(fs) <= w then return end
	fs:SetFontObject(small)
	if TW(fs) <= w then return end
	fs:SetWordWrap(true)
	if fs.SetMaxLines then fs:SetMaxLines(2) end
end

local function QualityColor(q)
	local r, g, b = QualityRGB(q)
	if r then return r, g, b end
	local t = ns.C.text
	return t[1], t[2], t[3]
end

local ROW_H, TREE_H, LIST_TOP, FOOT = 30, 24, -80, 56 -- (a row has room for a suffix under the name)
local ARROW_HIT = 20 -- the expand arrow's hit area in the tree (Ben, Dec 25: at least 18x18, inside the 22 px row)
-- the result columns, left to right; level and DPS as in the game's auction house (DPS only when a
-- result is a weapon with a known DPS)
local COLS = { "name", "level", "dps", "qty", "usual", "unit" }
-- narrow number columns in the small font, right-aligned, so the name gets one line where the
-- window allows (Ben, Dec 24: every name wrapped)
local COL_W = { level = 30, dps = 40, qty = 52, usual = 84, unit = 100 }
-- one item's listings head this column "AVAILABLE": wider than the results' "ON SALE"
local LISTING_QTY_W = 76
local COL_GAP = 6
S.COLS = COLS

-- The Buy side's tabs: icon and text, the open one (get()) gold with a line under it. Returns the buttons and
-- the row.
local function TabBar(parent, get)
	local C = ns.C
	local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
	local art = UI and UI.Art and UI:Art("VendorFloor") or "Interface\\AddOns\\VendorFloor\\Libs\\BencepoUI\\art\\"
	local tabRow = CreateFrame("Frame", nil, parent)
	tabRow:SetPoint("TOPLEFT", 0, 0)
	tabRow:SetPoint("TOPRIGHT", 0, 0)
	tabRow:SetHeight(42)
	local base = tabRow:CreateTexture(nil, "BACKGROUND")
	base:SetHeight(1)
	base:SetPoint("BOTTOMLEFT")
	base:SetPoint("BOTTOMRIGHT")
	base:SetColorTexture(C.line[1], C.line[2], C.line[3], 1)
	local holder = CreateFrame("Frame", nil, tabRow)
	holder:SetPoint("TOP", 0, 0)
	holder:SetHeight(42)
	local buttons = {}
	local x = 0
	for _, t in ipairs(TABS) do
		local b = CreateFrame("Button", nil, holder)
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetTexture(art .. t.icon)
		b.icon:SetSize(16, 16)
		b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		b.text:SetText(t.label)
		local w = ceil(b.text:GetStringWidth() + 16 + 6 + 28)
		b:SetSize(w, 42)
		b:SetPoint("LEFT", holder, "LEFT", x, 0)
		x = x + w + 6
		b.icon:SetPoint("LEFT", (w - b.text:GetStringWidth() - 22) / 2, 0)
		b.text:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
		b.under = b:CreateTexture(nil, "ARTWORK")
		b.under:SetHeight(2)
		b.under:SetPoint("BOTTOMLEFT", 6, 0)
		b.under:SetPoint("BOTTOMRIGHT", -6, 0)
		b.under:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 1)
		b.key = t.key
		function b:Paint()
			local on = get() == self.key
			local c = on and C.gold or (self:IsMouseOver() and C.text or C.muted)
			self.text:SetTextColor(c[1], c[2], c[3])
			self.icon:SetVertexColor(c[1], c[2], c[3], 1)
			self.under:SetShown(on)
		end
		b:SetScript("OnEnter", function(self) self:Paint() end)
		b:SetScript("OnLeave", function(self) self:Paint() end)
		b:SetScript("OnClick", function(self) S.GoTab(self.key) end)
		buttons[#buttons + 1] = b
	end
	holder:SetWidth(x - 6)
	-- wider than the window: smaller as a whole, never over its edge (Ben, Dec 28)
	local wide = x - 6
	local function FitBar()
		local room = (parent:GetWidth() or 0) - 16
		holder:SetScale(room > 0 and room < wide and room / wide or 1)
	end
	tabRow:SetScript("OnSizeChanged", FitBar)
	FitBar()
	return buttons, tabRow
end

-- A click on one of them: Crafting is drawn in the window itself (ns.ShowCraft), the others in the panel.
function S.GoTab(key)
	S.from = nil
	if key == "Crafting" then return ns.ShowCraft() end
	S.SetTab(key)
	if ns.Side() ~= "shop" then ns.SetSide("shop") end
end

-- The same tabs above the crafting list.
function ns.ShowCraftTabs(on)
	local f = S.win
	if not f then return end
	if on and not S.craftBar then
		S.craftButtons, S.craftBar = TabBar(f.body, function() return "Crafting" end)
	end
	if S.craftBar then S.craftBar:SetShown(on) end
	for _, b in ipairs(on and S.craftButtons or {}) do b:Paint() end
end

function ns.BuildShop(f)
	if f.shop then return end
	local C = ns.C
	local panel = CreateFrame("Frame", nil, f.body, "BackdropTemplate")
	if f.modern then
		panel:SetPoint("TOPLEFT", f.body, "TOPLEFT", 1, 0)
		panel:SetPoint("BOTTOMRIGHT", f.body, "BOTTOMRIGHT", -1, 1)
	else
		panel:SetPoint("TOPLEFT", f.body, "TOPLEFT", 0, -42)
		panel:SetPoint("BOTTOMRIGHT", f.body, "BOTTOMRIGHT", 0, 0)
	end
	panel:SetFrameLevel(f.body:GetFrameLevel() + 40)
	ns.Flat(panel, C.bg, { 0, 0, 0, 0 })
	panel:EnableMouse(true)
	panel:EnableMouseWheel(true)
	panel:SetScript("OnMouseWheel", function() end)
	panel:Hide()
	f.shop = panel
	S.panel, S.win = panel, f
	MakeTabs()

	S.tabButtons = TabBar(panel, BarKey)

	local content = CreateFrame("Frame", nil, panel)
	content:SetPoint("TOPLEFT", 0, -43)
	content:SetPoint("BOTTOMRIGHT", 0, 0)
	S.content = content
	S.pages = {}
	local soon = content:CreateFontString(nil, "OVERLAY", "GameFontDisableLarge")
	soon:SetPoint("CENTER")
	soon:SetText(L["Coming soon"])
	S.soon = soon

	S.BuildSearch(CreateFrame("Frame", nil, content))
	S.SetTab(S.tab)
end

-- Shows a tab of the Buy side; modules of the other tabs are built when first shown.
function S.SetTab(key)
	if S.Goal() and key ~= S.tab then
		if key == "Search" then S.GoalStatus() else Status("") end -- its line belongs to the item's page
	end
	if not S.panel then S.tab = key or "Search" return end
	local t
	for _, x in ipairs(TABS) do if x.key == key then t = x end end
	local sub = ns.BuyTabs[key]
	if not t and sub and sub.sub then t = { key = key, label = sub.label or key, sub = true } end
	t = t or TABS[1]
	local old = S.tab
	S.tab = t.key
	if not S.panel then return end
	for name, page in pairs(S.pages) do
		if name ~= t.key then
			page:Hide()
			local m = ns.BuyTabs[name]
			if m and m.Hide and old == name then pcall(m.Hide) end
		end
	end
	local page = S.pages[t.key]
	local m = Module(t)
	if not page and m and m.Build then
		page = CreateFrame("Frame", nil, S.content)
		if t.sub then
			-- a page of Search: the way back above it
			page:SetPoint("TOPLEFT", 0, -40)
			page:SetPoint("BOTTOMRIGHT", 0, 0)
			local back = ns.FlatButton(page, 90, 24)
			back:SetText("‹ " .. L["Search"])
			back:SetWidth(ceil(back:GetFontString():GetStringWidth() + 28))
			back:SetPoint("BOTTOMLEFT", page, "TOPLEFT", 16, 4)
			back:SetScript("OnClick", function() S.SetTab("Search") end)
			page.back = back
		else
			page:SetAllPoints()
		end
		local ok, err = pcall(m.Build, page)
		if not ok then ns.Print(tostring(err)) end
		S.pages[t.key] = page
	end
	S.soon:SetShown(page == nil)
	if page then page:Show() end
	if m and m.Show then pcall(m.Show) end
	for _, b in ipairs(S.tabButtons) do b:Paint() end
	if t.key == "Search" then ns.RefreshShop() end
end

-- Shows or hides the Buy side's panel (Sides.lua: ns.UpdateSideControls).
-- The Profit side's own parts in the window body (list, footer buttons, ledger line) are hidden
-- while the Buy side's panel lies over them: with the window look's opacity they showed through the
-- panel (Ben, Dec 24: a faded "Share" behind the Buy button). What the Profit side shows or hides
-- meanwhile is kept and applied when the panel goes.
function ns.CoverBody(panel, on)
	local body = panel and panel:GetParent()
	-- only in the modern look, where the panel covers the whole body (the old look keeps tabs above it)
	if not (body and S.win and S.win.modern) then return end
	local parts = {}
	for _, o in ipairs({ body:GetChildren() }) do if o ~= panel then parts[#parts + 1] = o end end
	for _, o in ipairs({ body:GetRegions() }) do parts[#parts + 1] = o end
	for _, o in ipairs(parts) do
		if on then
			if not o.vfCoverHook then
				o.vfCoverHook = true
				local function hide(self) self.vfHiding = true self:Hide() self.vfHiding = nil end
				hooksecurefunc(o, "Show", function(self)
					if self.vfCovered then self.vfWant = true hide(self) end
				end)
				hooksecurefunc(o, "Hide", function(self)
					if self.vfCovered and not self.vfHiding then self.vfWant = false end
				end)
				hooksecurefunc(o, "SetShown", function(self, show)
					if not self.vfCovered then return end
					self.vfWant = show and true or false
					if show then hide(self) end
				end)
			end
			if not o.vfCovered then
				o.vfWant = o:IsShown() and true or false
				o.vfCovered = true
				o.vfHiding = true
				o:Hide()
				o.vfHiding = nil
			end
		elseif o.vfCovered then
			o.vfCovered = nil
			if o.vfWant then o:Show() end
		end
	end
end

function ns.ShowShop(on)
	local panel = S.panel
	if not panel or (panel:IsShown() and true or false) == on then return end
	panel:SetShown(on)
	ns.CoverBody(panel, on)
	if on then
		if not S.nodes[1] then S.nodes = S.ReadCategories() end
		S.SetTab(S.tab)
	end
end

function S.BuildSearch(page)
	local C = ns.C
	page:SetAllPoints()
	S.pages.Search = page

	-- row 1: search box and Search
	local row1 = CreateFrame("Frame", nil, page)
	row1:SetHeight(28)
	row1:SetPoint("TOP", 0, -12)
	local box = Box(row1, 300)
	box:SetPoint("LEFT", 0, 0)
	local hint = box:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	hint:SetPoint("LEFT", 26, 0)
	hint:SetText(L["Search, or pick a category"])
	local glass = box:CreateTexture(nil, "OVERLAY")
	glass:SetSize(14, 14)
	glass:SetPoint("LEFT", 8, 0)
	glass:SetTexture(ART .. "search")
	glass:SetVertexColor(C.muted[1], C.muted[2], C.muted[3], 1)
	box:SetTextInsets(28, 26, 0, 0)
	-- the x empties the search: back to the start page with the recent searches and the lists
	local clear = CreateFrame("Button", nil, box)
	clear:SetSize(22, 22)
	clear:SetPoint("RIGHT", -2, 0)
	clear.tex = clear:CreateTexture(nil, "OVERLAY")
	clear.tex:SetTexture(ART .. "close")
	clear.tex:SetSize(12, 12)
	clear.tex:SetPoint("CENTER")
	clear.tex:SetVertexColor(C.muted[1], C.muted[2], C.muted[3], 1)
	clear:SetScript("OnEnter", function(self)
		self.tex:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine(L["Clear the search"])
		GameTooltip:AddLine(L["Shows your recent searches and lists again."], 1, 1, 1, true)
		GameTooltip:Show()
	end)
	clear:SetScript("OnLeave", function(self)
		self.tex:SetVertexColor(C.muted[1], C.muted[2], C.muted[3], 1)
		GameTooltip:Hide()
	end)
	clear:SetScript("OnClick", function() box:ClearFocus() S.Reset() end)
	ns.TipGone(clear)
	S.clearBtn = clear
	box:SetScript("OnTextChanged", function(self)
		hint:SetShown(self:GetText() == "")
		clear:SetShown(self:GetText() ~= "" or not S.AtHome())
		if S.PaintReset then S.PaintReset() end
	end)
	box:SetScript("OnEnterPressed", function(self)
		self:ClearFocus()
		S.Search(self:GetText())
	end)
	S.box = box
	local go = ns.FlatButton(row1, 90, 28, "primary")
	go:SetText(L["Search"])
	go:SetWidth(max(90, ceil(go:GetFontString():GetStringWidth() + 32)))
	go:SetPoint("LEFT", box, "RIGHT", 8, 0)
	go:SetScript("OnClick", function() box:ClearFocus() S.Search(box:GetText()) end)
	-- round 13: the recent searches moved to their own tab (Search history, SearchHistory.lua);
	-- while typing the box suggests from that history first, then item names (the watchlist's index)
	if ns.SearchSuggest then ns.SearchSuggest(box) end
	S.row1, S.goBtn = row1, go
	-- the way back to where the item was clicked (S.Origin), left of the search box
	local from = ns.FlatButton(page, 80, 28)
	from:SetPoint("TOPLEFT", 12, -12)
	from:SetOn(true)
	from:SetScript("OnClick", S.GoBack)
	from:Hide()
	S.fromBtn = from
	-- the page has two gold buttons: Search is the one while there is nothing to buy from
	ns.GoldButton(go, function() return not S.sel and not (S.results and S.results[1]) and box:GetText() ~= "" end)
	-- the category selected in the tree as a small chip right of Search (Ben, Dec 25): it shows that
	-- the filter is set; a click removes it
	local chip = ns.FlatButton(row1, 80, 22)
	chip:SetPoint("LEFT", go, "RIGHT", 8, 0)
	chip:SetScript("OnClick", function() S.SelectNode(nil) end)
	chip:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine(S.node and S.Crumb(S.node) or "")
		GameTooltip:AddLine(L["Category filter. Click: remove it."], 1, 1, 1, true)
		GameTooltip:Show()
	end)
	chip:HookScript("OnLeave", function() GameTooltip:Hide() end)
	ns.TipGone(chip)
	chip:Hide()
	S.catChip = chip

	-- row 2: the game's filters
	local row2 = CreateFrame("Frame", nil, page)
	row2:SetHeight(26)
	row2:SetPoint("TOP", 0, -46)
	local lvl = row2:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	lvl:SetText(L["Level"])
	lvl:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
	lvl:SetPoint("LEFT", 0, 0)
	local minBox, maxBox = Box(row2, 44, true), Box(row2, 44, true)
	minBox:SetPoint("LEFT", lvl, "RIGHT", 8, 0)
	local dash = row2:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	dash:SetText("–")
	dash:SetPoint("LEFT", minBox, "RIGHT", 4, 0)
	maxBox:SetPoint("LEFT", dash, "RIGHT", 4, 0)
	for _, b in ipairs({ minBox, maxBox }) do
		b:SetScript("OnTextChanged", function()
			S.minLevel, S.maxLevel = minBox:GetText(), maxBox:GetText()
			if S.PaintReset then S.PaintReset() end
		end)
		b:SetScript("OnEnterPressed", function(self) self:ClearFocus() S.Search(box:GetText()) end)
	end
	local usable = ns.FlatButton(row2, 100, 26)
	local exact = ns.FlatButton(row2, 100, 26)
	local rarity = ns.FlatButton(row2, 30, 26)
	rarity:SetText("")
	-- design A (Ben, Dec 24): one gem in the quality colour, no text
	rarity.gem = S.Gem(rarity, 16)
	rarity.gem:SetPoint("CENTER")
	local function Toggle(b, label, get)
		b:SetText((get() and "|TInterface\\RaidFrame\\ReadyCheck-Ready:12|t " or "") .. label)
		b:SetOn(get())
		b:SetWidth(max(96, ceil(TW(b:GetFontString()) + 28)))
	end
	local function PaintFilters()
		Toggle(usable, L["Usable only"], function() return S.usable end)
		Toggle(exact, L["Exact match"], function() return S.exact end)
		rarity:SetOn((S.rarity or 1) > 1)
		rarity.gem:SetQuality((RARITY[S.rarity or 1] or RARITY[1])[1] - 1)
		rarity:SetWidth(30)
		local w = lvl:GetStringWidth() + 8 + 44 + 4 + dash:GetStringWidth() + 4 + 44 + 12 + usable:GetWidth() + 8 + exact:GetWidth() + 8 + rarity:GetWidth()
		row2:SetWidth(ceil(w))
		if S.PaintReset then S.PaintReset() end
	end
	usable:SetPoint("LEFT", maxBox, "RIGHT", 12, 0)
	exact:SetPoint("LEFT", usable, "RIGHT", 8, 0)
	rarity:SetPoint("LEFT", exact, "RIGHT", 8, 0)
	usable:SetScript("OnClick", function() S.usable = not S.usable PaintFilters() end)
	exact:SetScript("OnClick", function() S.exact = not S.exact PaintFilters() end)
	rarity:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	rarity:SetScript("OnClick", function(self, button)
		if button == "RightButton" then
			S.RarityMenu(self)
			return
		end
		local i = (S.rarity or 1) + 1
		if i > #RARITY then i = 1 end
		S.SetRarity(i)
	end)
	rarity:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine(S.RarityText(S.rarity or 1))
		GameTooltip:AddLine(L["Click: next rarity. Right-click: the list."], 1, 1, 1, true)
		GameTooltip:Show()
	end)
	S.rarityButton = rarity
	rarity:HookScript("OnLeave", function() GameTooltip:Hide() end)
	ns.TipGone(rarity)
	-- right of the row and not part of its width: nothing moves when it comes (sketch, Jan 1)
	local reset = ns.FlatButton(row2, 30, 26)
	reset:SetText("")
	reset:SetOn(true)
	reset:SetPoint("LEFT", rarity, "RIGHT", 8, 0)
	reset.icon = reset:CreateTexture(nil, "OVERLAY")
	reset.icon:SetTexture(ART .. "reset")
	reset.icon:SetSize(16, 16)
	reset.icon:SetPoint("CENTER")
	reset.icon:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)
	reset:SetScript("OnClick", function()
		box:ClearFocus()
		minBox:ClearFocus()
		maxBox:ClearFocus()
		S.ResetAll()
	end)
	reset:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine(L["Reset search"])
		GameTooltip:AddLine(L["Clears text, category, level and filters."], 1, 1, 1, true)
		GameTooltip:Show()
	end)
	reset:HookScript("OnLeave", function() GameTooltip:Hide() end)
	ns.TipGone(reset)
	S.resetBtn = reset
	S.PaintReset = function() reset:SetShown(S.AnyCriteria()) end
	PaintFilters()
	S.PaintFilters = function()
		-- both read first: the first SetText writes both back from the boxes
		local lo, hi = S.minLevel or "", S.maxLevel or ""
		minBox:SetText(lo)
		maxBox:SetText(hi)
		S.minLevel, S.maxLevel = lo, hi
		PaintFilters()
	end

	-- the category tree on the left
	local tree = CreateFrame("Frame", nil, page, "BackdropTemplate")
	tree:SetPoint("TOPLEFT", 12, LIST_TOP)
	tree:SetPoint("BOTTOMLEFT", 12, FOOT)
	tree:SetWidth(186)
	ns.Flat(tree, C.well, C.line)
	tree:EnableMouseWheel(true)
	tree:SetScript("OnMouseWheel", function(_, delta)
		S.treeOffset = S.treeOffset - delta * 3
		S.RenderTree()
	end)
	tree.rows = {}
	S.tree = tree

	-- the results / listings on the right
	local list = CreateFrame("Frame", nil, page, "BackdropTemplate")
	list:SetPoint("TOPLEFT", tree, "TOPRIGHT", 10, 0)
	list:SetPoint("BOTTOMRIGHT", -12, FOOT)
	ns.Flat(list, C.well, C.line)
	list:EnableMouseWheel(true)
	list:SetScript("OnMouseWheel", function(_, delta)
		S.listOffset = S.listOffset - delta * 3
		S.RenderList()
	end)
	list.rows = {}
	S.list = list
	local hdr = CreateFrame("Frame", nil, list)
	hdr:SetPoint("TOPLEFT", 1, -1)
	hdr:SetPoint("TOPRIGHT", -1, -1)
	hdr:SetHeight(26)
	local hl = hdr:CreateTexture(nil, "ARTWORK")
	hl:SetHeight(1)
	hl:SetPoint("BOTTOMLEFT")
	hl:SetPoint("BOTTOMRIGHT")
	hl:SetColorTexture(C.line[1], C.line[2], C.line[3], 1)
	hdr.cells = {}
	-- right-click on the header: the lowest rarity from a list (like the filter button)
	hdr:EnableMouse(true)
	hdr:SetScript("OnMouseUp", function(self, button) if button == "RightButton" and not S.sel then S.RarityMenu(self) end end)
	for i, key in ipairs(COLS) do
		local c = CreateFrame("Button", nil, hdr)
		c:SetHeight(26)
		c:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		c.text = c:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		c.text:SetAllPoints()
		c.text:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
		c.text:SetWordWrap(false)
		-- the sort arrow is a texture: the font has no arrow glyphs (they showed as an empty box)
		c.arrow = c:CreateTexture(nil, "OVERLAY")
		c.arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
		c.arrow:SetSize(9, 8)
		c.arrow:Hide()
		c.key = key
		c:SetScript("OnClick", function(self, button)
			if S.sel then return end
			if button == "RightButton" then S.RarityMenu(self) return end
			if self.sortKey then S.SortBy(self.sortKey) end
		end)
		c:SetScript("OnEnter", function(self)
			if S.sel then return end
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:AddLine(self.text:GetText() or "")
			GameTooltip:AddLine(L["Click: sort. Right-click: lowest rarity."], 1, 1, 1, true)
			GameTooltip:Show()
		end)
		c:SetScript("OnLeave", function() GameTooltip:Hide() end)
		ns.TipGone(c)
		hdr.cells[i] = c
	end
	local back = ns.FlatButton(hdr, 90, 22)
	back:SetText("‹ " .. L["All results"])
	back:SetWidth(ceil(back:GetFontString():GetStringWidth() + 24))
	back:SetPoint("LEFT", 6, 0)
	back:SetScript("OnClick", S.Back)
	back:Hide()
	hdr.back = back
	list.hdr = hdr
	list.empty = list:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	list.empty:SetPoint("TOPLEFT", 16, -44)
	list.empty:SetPoint("RIGHT", -16, 0)
	list.empty:SetJustifyH("CENTER")
	list:SetScript("OnSizeChanged", function() if page:IsShown() then ns.RefreshShop() end end)
	if ns.BuildSearchHome then S.home = ns.BuildSearchHome(list) end -- Shopping.lua
	if ns.HistoryStrip then S.strip = ns.HistoryStrip(list) end       -- History.lua
	if S.strip then
		S.strip:SetPoint("TOPLEFT", 1, -27)
		S.strip:SetPoint("TOPRIGHT", -1, -27)
	end

	-- footer: where you are and the status on the left, amount and Buy on the right
	local line = page:CreateTexture(nil, "ARTWORK")
	line:SetHeight(1)
	line:SetPoint("BOTTOMLEFT", 0, FOOT - 6)
	line:SetPoint("BOTTOMRIGHT", 0, FOOT - 6)
	line:SetColorTexture(C.line[1], C.line[2], C.line[3], 1)
	local action = ns.FlatButton(page, 180, 32, "primary")
	action:SetPoint("BOTTOMRIGHT", -12, 9)
	action:SetScript("OnClick", function() S.Action() end)
	S.action = ns.GoldButton(action)
	local qty = Box(page, 56, true)
	qty:SetPoint("RIGHT", action, "LEFT", -8, 0)
	qty:SetHeight(28)
	qty:SetScript("OnEnterPressed", function(self) self:ClearFocus() S.SetQty(self:GetText()) end)
	qty:SetScript("OnEditFocusLost", function(self)
		ns.Flat(self, C.well, C.line)
		if tonumber(self:GetText()) ~= S.qty then S.SetQty(self:GetText()) end
	end)
	qty:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(L["How many to buy"])
		if S.requested then GameTooltip:AddLine(L["%d needed"]:format(S.requested), 1, 0.82, 0, true) end
		GameTooltip:AddLine(S.sel and S.sel.commodity == false
			and L["What does not stack takes one click per auction. The button counts along and stops at this number."]
			or S.requested and L["Set how many to buy; the button shows the total."]
			or L["The cheapest units are bought first. A click on a row takes every unit up to that price."], 1, 1, 1, true)
		GameTooltip:Show()
	end)
	qty:HookScript("OnLeave", function() GameTooltip:Hide() end)
	ns.TipGone(qty)
	S.qtyBox = qty
	local qtyLabel = page:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	qtyLabel:SetPoint("RIGHT", qty, "LEFT", -6, 0)
	qtyLabel:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
	qtyLabel:SetText(L["Qty"])
	-- how far the amount is bought, on the footer's line
	local bar = page:CreateTexture(nil, "OVERLAY")
	bar:SetHeight(2)
	bar:SetPoint("BOTTOMLEFT", line, "BOTTOMLEFT")
	bar:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 1)
	bar:Hide()
	S.goalBar = bar
	-- your gold left of the amount box and the Buy button, on their line (it sat on the button's top
	-- edge, Ben, Dec 24); the texts on the left get what is left
	local gold = page:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	gold:SetJustifyH("RIGHT")
	gold:SetWordWrap(false)
	S.gold = gold
	local crumb = page:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	crumb:SetPoint("BOTTOMLEFT", 16, 30)
	crumb:SetJustifyH("LEFT")
	crumb:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
	local status = page:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	status:SetPoint("BOTTOMLEFT", 16, 12)
	status:SetJustifyH("LEFT")
	S.crumb, S.status = crumb, status
	function S.RefreshFooter()
		if not S.status then return end
		local text, enabled = S.ButtonState()
		action:SetText(text)
		action:SetWidth(max(160, ceil(TW(action:GetFontString()) + 32)))
		action:SetEnabled(enabled)
		local sel = S.sel
		qty:SetShown(sel ~= nil and not S.loading and (sel.commodity == true
			or sel.commodity == false and not (sel.group or sel.mat or sel.de)))
		qtyLabel:SetShown(qty:IsShown())
		local labelW = qty:IsShown() and TW(qtyLabel) + 6 or 0
		local g = S.Goal()
		local done = g and min(g.got / g.n, 1) or 0
		bar:SetShown(done > 0)
		if done > 0 then bar:SetWidth(max((page:GetWidth() or 0) * done, 1)) end
		local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
		gold:SetText(UI and UI.Coins and UI:Coins(GetMoney and GetMoney() or 0, 12) or Money(GetMoney and GetMoney() or 0))
		gold:ClearAllPoints()
		gold:SetPoint("RIGHT", qty:IsShown() and qtyLabel or action, "LEFT", -12, 0)
		local w = max((page:GetWidth() or 0) - 16 - 12 - action:GetWidth() - (qty:IsShown() and 64 or 0) - labelW - 12 - TW(gold) - 16, 100)
		if not qty:HasFocus() then qty:SetText(tostring(S.qty)) end
		local where
		if S.picked and S.node then
			-- picked in the tree, not searched yet: the path alone, no count of the last search
			where = S.Crumb(S.node)
		elseif S.sel then
			where = g and L["%d of %d bought"]:format(g.got, g.n) or S.sel.name or "?"
			if S.requested and not g and not S.sel.commodity then
				where = L["%d needed"]:format(S.requested) .. " - " .. where
			end
		elseif S.batch then
			where = L["Shopping list: %s"]:format(S.batch.name or "?")
		elseif S.node then
			where = S.Crumb(S.node)
		elseif S.text and S.text ~= "" then
			where = ("\"%s\""):format(S.text)
		end
		if where and not S.sel and not S.searching and not S.batch and not S.picked then
			where = where .. " · " .. (#S.results == 1 and L["1 item"] or L["%d items"]:format(#S.results))
		end
		crumb:SetText(where or "")
		Fit(crumb, w, "GameFontHighlight", "GameFontHighlightSmall")
		status:SetText(ns.sideStatus.shop or "")
		Fit(status, w, "GameFontHighlightSmall", "GameFontHighlightSmall")
	end
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------

local function TreeRow(i)
	local tree = S.tree
	local r = tree.rows[i]
	if r then return r end
	local C = ns.C
	r = CreateFrame("Button", nil, tree, "BackdropTemplate")
	r:SetHeight(TREE_H - 2)
	r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	r.text:SetJustifyH("LEFT")
	-- the arrow (Ben, Dec 25): its own button, 20x20 to hit, a 14 px chevron (1.4x the old 10 px);
	-- a click on it opens or closes the category, never selects or searches
	local arrow = CreateFrame("Button", nil, r)
	arrow:SetSize(ARROW_HIT, ARROW_HIT)
	arrow:SetPoint("RIGHT", -2, 0)
	arrow:RegisterForClicks("LeftButtonUp")
	r.chev = arrow:CreateTexture(nil, "OVERLAY")
	r.chev:SetSize(14, 14)
	r.chev:SetPoint("CENTER")
	arrow:SetScript("OnClick", function() if r.node then S.TreeToggle(r.node) end end)
	-- a quick second click on the arrow toggles again, as a click
	arrow:SetScript("OnDoubleClick", function() if r.node then S.TreeToggle(r.node) end end)
	arrow:SetScript("OnEnter", function()
		r.arrowHover = true
		r:GetScript("OnEnter")(r)
	end)
	arrow:SetScript("OnLeave", function()
		r.arrowHover = false
		r:GetScript("OnLeave")(r)
	end)
	r.arrow = arrow
	r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	r:SetScript("OnClick", function(self, button)
		if self.node then S.TreeClick(self.node, button) end
	end)
	-- the game sends the second click of a double-click here instead of OnClick
	r:SetScript("OnDoubleClick", function(self, button)
		if not self.node then return end
		if button == "RightButton" then S.TreeClick(self.node, button) else S.TreeDoubleClick(self.node) end
	end)
	r:SetScript("OnEnter", function(self)
		self.hover = true
		S.PaintTreeRow(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		if self.node then GameTooltip:AddLine(S.Crumb(self.node)) end
		GameTooltip:AddLine(self.node and self.node.children and L["Click: select · Double-click: search · Arrow: open"]
			or L["Click: select · Double-click: search"], 1, 1, 1, true)
		if S.node == self.node then GameTooltip:AddLine(L["Click again or right-click: no category."], 1, 1, 1, true)
		elseif S.node then GameTooltip:AddLine(L["Right-click: no category."], 1, 1, 1, true) end
		GameTooltip:Show()
	end)
	r:SetScript("OnLeave", function(self)
		self.hover = false
		S.PaintTreeRow(self)
		GameTooltip:Hide()
	end)
	ns.TipGone(r)
	r.C = C
	tree.rows[i] = r
	return r
end

function S.PaintTreeRow(r)
	local C, n = ns.C, r.node
	if not n then return end
	local sel = S.node == n
	local inPath = false
	local p = S.node
	while p do if p == n then inPath = true end p = p.parent end
	local accent = (ns.lookTheme and ns.lookTheme.accent) or C.gold
	if sel then
		-- the selected filter: in the accent colour, whatever its depth
		ns.Flat(r, C.goldDim, accent)
	elseif n.depth == 0 then
		ns.Flat(r, inPath and C.goldDim or C.panel, (r.hover or inPath) and C.gold or { 0, 0, 0, 0 })
	else
		ns.Flat(r, r.hover and C.panel or { 0, 0, 0, 0 }, { 0, 0, 0, 0 })
	end
	local c = sel and accent or ((n.depth == 0 and inPath) and C.gold or (n.depth == 0 and C.text or C.muted))
	if r.hover and not sel then c = C.text end
	r.text:SetTextColor(c[1], c[2], c[3])
	local a = r.arrowHover and C.text or C.muted
	r.chev:SetVertexColor(a[1], a[2], a[3], 1)
end

function S.RenderTree()
	local tree = S.tree
	if not tree then return end
	local nodes = S.VisibleNodes()
	local h = tree:GetHeight() or 0
	local fit = max(floor((h - 8) / TREE_H), 1)
	S.treeOffset = max(min(S.treeOffset, #nodes - fit), 0)
	local art = ART
	local w = (tree:GetWidth() or 186) - 12
	for i = 1, max(fit, #tree.rows) do
		local n = i <= fit and nodes[i + S.treeOffset]
		local r = (n or tree.rows[i]) and TreeRow(i)
		if r then
			r.node = n or nil
			if n then
				r:ClearAllPoints()
				r:SetPoint("TOPLEFT", tree, "TOPLEFT", 6, -4 - (i - 1) * TREE_H)
				r:SetWidth(w)
				local indent = 10 + n.depth * 12
				r.text:ClearAllPoints()
				r.text:SetPoint("LEFT", indent, 0)
				r.text:SetText(n.name)
				-- the label ends before the arrow's hit area (never under it)
				local room = w - indent - (n.children and (ARROW_HIT + 6) or 8)
				Fit(r.text, room, n.depth == 0 and "GameFontHighlight" or "GameFontHighlightSmall", "GameFontHighlightSmall")
				r.arrow:SetShown(n.children ~= nil)
				if n.children then r.chev:SetTexture(art .. (S.expanded[n.path] and "chevron_down" or "chevron_right")) end
				S.PaintTreeRow(r)
				r:Show()
			else
				r:Hide()
			end
		end
	end
	if not nodes[1] then
		tree.empty = tree.empty or tree:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		tree.empty:SetPoint("TOPLEFT", 10, -10)
		tree.empty:SetPoint("RIGHT", -10, 0)
		tree.empty:SetText(L["The categories appear once the auction house is open."])
		tree.empty:Show()
	elseif tree.empty then
		tree.empty:Hide()
	end
end

local function ListRow(i)
	local list = S.list
	local r = list.rows[i]
	if r then return r end
	local C = ns.C
	r = CreateFrame("Button", nil, list, "BackdropTemplate")
	r:SetHeight(ROW_H)
	r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	r.icon = r:CreateTexture(nil, "ARTWORK")
	r.icon:SetSize(20, 20)
	r.icon:SetPoint("LEFT", 8, 0)
	r.cells = {}
	for k, key in ipairs(COLS) do
		local fs = r:CreateFontString(nil, "OVERLAY", k == 1 and "GameFontHighlight" or "GameFontHighlightSmall")
		fs:SetJustifyH(k == 1 and "LEFT" or "RIGHT")
		fs:SetWordWrap(false)
		r.cells[key] = fs
	end
	r.suffix = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	r.suffix:SetJustifyH("LEFT")
	r.suffix:SetWordWrap(false)
	r:SetScript("OnClick", function(self, button) S.RowClick(self, button) end)
	r:SetScript("OnEnter", function(self)
		self.hover = true
		S.hoverRow = self
		S.PaintListRow(self)
		local res = self.result
		local id = res and res.id or (S.sel and S.sel.id)
		local key = not self.listing and (res and res.key or (S.sel and S.sel.key))
		-- an auction's own link: its tooltip is the true one (a variant's stats and DPS); a variant
		-- whose auctions were read shows the link they came with
		local ks = key and S.KeyString(key)
		local link = self.listing and self.listing.link or (ks and dpsLinks[ks])
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		local shown = link and pcall(GameTooltip.SetHyperlink, GameTooltip, link)
		if not shown and key and S.VariantLink(key) and GameTooltip.SetItemKey then
			shown = pcall(GameTooltip.SetItemKey, GameTooltip, key.itemID, key.itemLevel or 0, key.itemSuffix or 0)
		end
		if not shown and id then pcall(GameTooltip.SetItemByID, GameTooltip, id) end
		if res and res.dpsUnknown then
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine(L["DPS \"?\": the preview of this variant shows the base item's damage. Click the row: its auctions show the real DPS, and the list keeps it."], 1, 0.82, 0, true)
		end
		GameTooltip:Show()
	end)
	r:SetScript("OnLeave", function(self)
		if S.hoverRow == self then S.hoverRow = nil end
		self.hover = false
		S.PaintListRow(self)
		GameTooltip:Hide()
	end)
	ns.TipGone(r)
	r.C = C
	list.rows[i] = r
	return r
end

local MARKED = { 0.25, 0.65, 0.35, 0.28 }

-- Marks the listings of an item below a unit price (the Sell side's buy-below button).
function ns.BuyMark(id, below) S.mark = { id = id, below = below } end

function S.PaintListRow(r)
	local C = ns.C
	local picked = r.listing and (r.listing == S.pick or (S.sel and S.sel.commodity and r.inQty))
	-- the listings the Sell side suggests to buy (ns.BuyMark)
	local a, m = r.listing, S.mark
	local marked = a and m and S.sel and S.sel.id == m.id and a.unit < m.below and (a.own or 0) < a.qty
	local bg = picked and C.goldDim or (r.hover and C.panel or marked and MARKED or { 0, 0, 0, 0 })
	ns.Flat(r, bg, { 0, 0, 0, 0 })
end

-- Column spans { left, right } per key for the list's width: the number columns on the right (DPS
-- only with dps), the name gets what is left. Columns left out have no span.
local function Columns(w, dps, listing)
	local cols, r = {}, w - 14
	for i = #COLS, 2, -1 do
		local key = COLS[i]
		local skip = (key == "dps" and not dps) or (listing and (key == "dps" or key == "level"))
		if not skip then
			local cw = listing and key == "qty" and LISTING_QTY_W or COL_W[key]
			cols[key] = { r - cw, r }
			r = r - cw - COL_GAP
		end
	end
	cols.name = { 36, r }
	return cols
end
S.Columns = Columns

-- Does any result show a DPS? (the column is shown only then)
local function AnyDps(items)
	for _, e in ipairs(items) do
		if e.dps or e.dpsUnknown then return true end
	end
	return false
end

-- Worn or put on, but nothing to see in the dressing room.
local UNSEEN = { INVTYPE_NON_EQUIP_IGNORE = true, INVTYPE_NON_EQUIP = true, INVTYPE_NECK = true, INVTYPE_FINGER = true,
	INVTYPE_TRINKET = true, INVTYPE_RELIC = true, INVTYPE_BAG = true, INVTYPE_QUIVER = true, INVTYPE_AMMO = true }
-- What the dressing room shows: worn, and seen on the character.
local function CanTryOn(id)
	local get = C_Item and C_Item.GetItemInfoInstant
	local loc = get and id and select(4, get(id))
	return type(loc) == "string" and loc ~= "" and not UNSEEN[loc]
end

-- The most exact link for a row: the auction's own, the one its variant was read from, the one built
-- from learned bonus IDs (Variants.lua), else the plain item's.
function S.TryOnLink(r)
	local res = r.result or S.sel
	if r.listing and r.listing.link then return r.listing.link end
	local ks = S.KeyString(res.key)
	if ks and dpsLinks[ks] then return dpsLinks[ks] end
	local link = ns.Variants and S.VariantLink(res.key) and ns.Variants.Link(res.key, res.name)
	if not link then
		local _, plain = ns.GetItemInfo(res.id)
		if plain then return plain end
	end
	return ("|cffffffff|H%s|h[%s]|h|r"):format(link or ("item:" .. res.id), res.name or "?")
end

-- The game's modified click for the dressing room (Ctrl-click unless bound otherwise): tries the row's
-- item on. true: the click was this one, also with nothing to try on.
function S.TryOn(r, button)
	if button ~= "LeftButton" then return false end
	local held
	if IsModifiedClick then held = IsModifiedClick("DRESSUP") else held = IsControlKeyDown and IsControlKeyDown() end
	if held ~= true then return false end
	local res = r.result or (r.listing and S.sel)
	local show = DressUpItemLink or DressUpLink
	if res and show and CanTryOn(res.id) then show(S.TryOnLink(r)) end
	return true
end

-- How many of a result the list searched still needs (Ben, Dec 31: a recipe's reagents opened with 1): the caller's own
-- count (Waylaid), else the term's amount less what was bought from this list. nil: no amount, or all bought.
function S.Needed(r)
	local b = S.batch
	if not b then return nil end
	if b.amountFor then return b.amountFor(r.id) end
	for _, t in ipairs(b.terms) do
		local f = t.filters
		if f and tonumber(f.qty) and (f.id == r.id or not f.id and t.term == r.name) then
			local left = floor(f.qty) - (b.got and b.got[r.id] or 0)
			return left > 0 and left or nil
		end
	end
end

function S.RowClick(r, button)
	if S.TryOn(r, button) then return end
	if r.result then
		if button == "RightButton" then return ns.ShowCard({ id = r.result.id, name = r.result.name, key = r.result.key, commodity = r.result.commodity }) end
		local need = S.Needed(r.result)
		if need == 0 then Status(L["In your bags"] .. " - " .. (r.result.name or "?")) return end
		S.Open(r.result, need)
		if need and S.batch.amountFor and r.result.name then S.ShowTerm(r.result.name) end
		return
	end
	local a = r.listing
	if not a then return end
	if S.sel and S.sel.commodity then
		-- every unit of others up to this row's price, the rows after it at the same price too
		-- (Ben, Dec 25: several auctions at one price, only the first was bought)
		local n = 0
		for _, x in ipairs(S.listings) do
			if x.unit > a.unit then break end
			n = n + x.qty - min(x.own or 0, x.qty)
		end
		-- A supply row selects a maximum price. Do not select more than the
		-- requested quantity. The quantity box still accepts a manual override.
		if S.requested then n = min(n, S.requested) end
		S.SetQty(max(n, 1))
		return
	end
	S.pick = a
	if S.buying == "quote" then S.CancelQuote() end
	ns.RefreshWindow()
end

local function SetCell(fs, x0, x1, text, r, g, b)
	fs:ClearAllPoints()
	fs:SetPoint("LEFT", fs:GetParent(), "LEFT", x0, 0)
	fs:SetWidth(max(x1 - x0, 10))
	fs:SetText(text or "")
	if r then fs:SetTextColor(r, g, b) end
end

-- Sets a header cell: its text, and the texture arrow next to it when the list is sorted by it.
local function HeadCell(c, x0, x1, label, sorted, desc, justify)
	c:ClearAllPoints()
	c:SetPoint("LEFT", c:GetParent(), "LEFT", x0, 0)
	local w = max(x1 - x0, 10)
	c:SetWidth(w)
	c.text:SetJustifyH(justify)
	c.text:SetText(label)
	c.arrow:ClearAllPoints()
	c.arrow:SetShown(sorted and true or false)
	if sorted then
		local tw = min(TW(c.text), w - 12)
		-- the texture points down: flipped for an ascending sort
		c.arrow:SetTexCoord(0, 0.5625, desc and 0 or 1, desc and 1 or 0)
		if justify == "LEFT" then
			c.arrow:SetPoint("LEFT", c, "LEFT", tw + 4, 0)
		else
			c.arrow:SetPoint("RIGHT", c, "RIGHT", -tw - 4, 0)
		end
	end
	c:Show()
end

local function RenderListNow()
	local list = S.list
	if not list then return end
	local C = ns.C
	local w = list:GetWidth() or 0
	if w <= 0 then return end
	local hdr = list.hdr
	local sel = S.sel
	-- the start page instead of an empty list
	local home = S.home ~= nil and S.AtHome()
	if S.home then
		S.home:SetShown(home)
		if home then S.home:Refresh() end
	end
	if S.clearBtn then S.clearBtn:SetShown(S.box:GetText() ~= "" or not S.AtHome()) end
	if S.PaintReset then S.PaintReset() end
	-- an item's price history above its auctions
	local down = 0
	if S.strip then
		S.strip:SetShown(sel ~= nil)
		if sel then
			S.strip:SetItem(sel.id)
			down = S.strip:GetHeight()
		end
	end
	local items = sel and S.listings or S.results
	local cols = Columns(w, not sel and AnyDps(items), sel ~= nil)
	local labels
	if sel then
		labels = { name = S.FullName(sel), qty = L["Available"], usual = sel.commodity and L["Price each"] or L["Buyout"],
			unit = sel.commodity and L["Cheapest total"] or L["Price each"] }
		hdr.back:Show()
	else
		labels = { name = L["Item"], level = L["Lvl"], dps = L["DPS"], qty = L["On sale"], usual = L["Usual"], unit = L["Cheapest each"] }
		hdr.back:Hide()
	end
	for k, c in ipairs(hdr.cells) do
		local key = c.key
		local span = cols[key]
		if span then
			local x0 = key == "name" and (sel and (hdr.back:GetWidth() + 14) or 36) or span[1]
			local label = (sel and key == "name") and labels.name or (labels[key] or ""):upper()
			local sorted = not sel and S.sort.key == key
			HeadCell(c, x0, span[2], label, sorted, S.sort.desc, k == 1 and "LEFT" or "RIGHT")
			c.sortKey = not sel and key or nil
		else
			c:Hide()
			c.sortKey = nil
		end
	end
	local fit = max(floor(((list:GetHeight() or 0) - 32 - down) / ROW_H), 1)
	S.listOffset = max(min(S.listOffset, #items - fit), 0)
	local running = 0
	for i = 1, S.listOffset do
		local a = items[i]
		if sel and a then running = running + a.qty - min(a.own or 0, a.qty) end
	end
	local function Put(cells, key, text, r, g, b)
		local fs, span = cells[key], cols[key]
		if not span then fs:Hide() return end
		fs:Show()
		SetCell(fs, span[1], span[2], text, r, g, b)
	end
	for i = 1, max(fit, #list.rows) do
		local e = i <= fit and items[i + S.listOffset]
		local r = (e or list.rows[i]) and ListRow(i)
		if r then
			r.result, r.listing, r.inQty = nil, nil, nil
			r.suffix:Hide()
			if e then
				r:ClearAllPoints()
				r:SetPoint("TOPLEFT", list, "TOPLEFT", 1, -28 - down - (i - 1) * ROW_H)
				r:SetPoint("RIGHT", list, "RIGHT", -1, 0)
				local cells = r.cells
				local m = C.muted
				if e.header then
					-- a shopping list's term above its results
					r.icon:SetTexture(nil)
					local head = e.note and (e.header .. "  |cff9c8f78" .. e.note .. "|r") or e.header
					SetCell(cells.name, cols.name[1] - 28, cols.name[2], head, C.gold[1], C.gold[2], C.gold[3])
					Put(cells, "level", "")
					Put(cells, "dps", "")
					Put(cells, "qty", e.n == 0 and L["none on sale"] or "", m[1], m[2], m[3])
					Put(cells, "usual", "")
					Put(cells, "unit", "")
				elseif sel then
					r.listing = e
					r.icon:SetTexture(sel.icon or 134400)
					local others = e.qty - min(e.own or 0, e.qty)
					running = running + others
					local mine = (e.own or 0) > 0 and (" |cff9c8f78" .. L["(yours)"] .. "|r") or ""
					SetCell(cells.name, cols.name[1], cols.name[2], (e.link or S.FullName(sel)) .. mine, QualityColor(sel.quality))
					Put(cells, "level", "")
					Put(cells, "dps", "")
					Put(cells, "qty", tostring(e.qty), C.text[1], C.text[2], C.text[3])
					if sel.commodity then
						Put(cells, "usual", ns.MoneyMark(e.unit, ns.PriceMark(e.unit, sel.usual)))
						local cost = S.CommodityCost(running)
						Put(cells, "unit", running > 0 and Money(cost) or "–")
						r.inQty = running - others < S.qty
					else
						Put(cells, "usual", Money(e.buyout))
						-- coin colours; below the usual price a green up arrow, over it (plus the tolerance) a red down one
						Put(cells, "unit", ns.MoneyMark(e.unit, ns.PriceMark(e.unit, sel.usual)))
					end
					Fit(cells.name, cols.name[2] - cols.name[1], "GameFontHighlight", "GameFontHighlightSmall")
				else
					r.result = e
					r.icon:SetTexture(e.icon or 134400)
					local name, suffix = S.NameParts(e)
					local x = cols.name[1]
					SetCell(cells.name, x, cols.name[2], name, QualityColor(e.quality))
					Fit(cells.name, cols.name[2] - x, "GameFontHighlight", "GameFontHighlightSmall")
					if suffix then
						-- the suffix under the name, always (Ben, Dec 31)
						cells.name:SetWordWrap(false)
						cells.name:SetPoint("LEFT", r, "LEFT", x, 6)
						SetCell(r.suffix, x, cols.name[2], suffix, C.text[1], C.text[2], C.text[3])
						r.suffix:SetPoint("LEFT", r, "LEFT", x, -7)
						r.suffix:Show()
					end
					Put(cells, "level", (e.level and e.level > 0) and tostring(e.level) or "", C.text[1], C.text[2], C.text[3])
					-- a variant's DPS not read from an auction yet: "?" (its tooltip says how, S.ReadDps)
					if e.dps then
						Put(cells, "dps", ("%.1f"):format(e.dps), C.text[1], C.text[2], C.text[3])
					else
						Put(cells, "dps", e.dpsUnknown and "?" or "", m[1], m[2], m[3])
					end
					Put(cells, "qty", tostring(e.qty), C.text[1], C.text[2], C.text[3])
					Put(cells, "usual", e.usual and Money(e.usual) or "–", m[1], m[2], m[3])
					-- coin colours (Ben, Dec 24); below the usual price a green up arrow, over it (plus the
					-- tolerance) a red down one, normal or without history none
					Put(cells, "unit", ns.MoneyMark(e.unit, ns.PriceMark(e.unit, e.usual)))
				end
				S.PaintListRow(r)
				r:Show()
			else
				r:Hide()
			end
		end
	end
	local empty
	if sel then
		empty = S.loading and L["Searching …"] or (not items[1] and L["No auctions of this item any more."])
	else
		empty = S.searching and L["Searching …"] or (not items[1] and (S.queryAt and L["Nothing on sale for this search."]
			or L["Type a name and press Enter, or pick a category on the left. Click an item for its auctions."]))
	end
	list.empty:SetText(empty or "")
	list.empty:SetPoint("TOPLEFT", 16, -44 - down)
	list.empty:SetShown(empty and not home and true or false)
	hdr:SetShown(not home)
	if ns.UpdateScroll then ns.UpdateScroll(ns.ROWS) end
end
function S.RenderList()
	RenderListNow()
	if S.list then ns.Rehover(S.list.rows) end
end

-- The lowest rarity shown: from the filter button, its list or the results header.
function S.SetRarity(i)
	S.rarity = min(max(floor(tonumber(i) or 1), 1), #RARITY)
	if S.PaintFilters then S.PaintFilters() end
	-- a search shown is run again with it
	if S.queryAt and not S.sel and not S.batch and ((S.text or "") ~= "" or S.node) then S.Search() end
end

-- The list of rarities, each in its quality colour, the current one ticked.
function S.RarityMenu(anchor)
	local C = ns.C
	local m = S.rarityMenu
	if not m then
		-- on UIParent at the top strata, named for Escape: as a child of the panel its level followed
		-- the auction house's raises and the click-away catcher could lie over the rows, so a left-click
		-- on an entry did nothing (Ben, Dec 24)
		m = CreateFrame("Frame", "VendorFloorRarityMenu", UIParent, "BackdropTemplate")
		m:SetFrameStrata("TOOLTIP")
		m:SetClampedToScreen(true)
		m:EnableMouse(true)
		ns.Flat(m, C.panel, C.gold)
		if UISpecialFrames then tinsert(UISpecialFrames, "VendorFloorRarityMenu") end
		-- a click anywhere else closes it; the catcher sits a strata below the menu
		local catcher = CreateFrame("Button", nil, UIParent)
		catcher:SetAllPoints(UIParent)
		catcher:SetFrameStrata("FULLSCREEN_DIALOG")
		catcher:RegisterForClicks("AnyUp")
		catcher:SetScript("OnClick", function() m:Hide() end)
		catcher:Hide()
		m.catcher = catcher
		m:SetScript("OnShow", function(self)
			catcher:SetFrameLevel(1)
			catcher:Show()
			for _, row in ipairs(self.rows or {}) do row:SetFrameLevel(self:GetFrameLevel() + 2) end
		end)
		m:SetScript("OnHide", function() catcher:Hide() end)
		if S.panel and S.panel.HookScript then S.panel:HookScript("OnHide", function() m:Hide() end) end
		m.title = m:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		m.title:SetPoint("TOP", 0, -8)
		m.title:SetText(L["Lowest rarity"]:upper())
		m.title:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
		m.rows = {}
		local wide = TW(m.title)
		for i in ipairs(RARITY) do
			local b = CreateFrame("Button", nil, m, "BackdropTemplate")
			b:SetHeight(22)
			b:SetPoint("TOPLEFT", 6, -26 - (i - 1) * 22)
			b:SetPoint("TOPRIGHT", -6, -26 - (i - 1) * 22)
			b.tick = b:CreateTexture(nil, "OVERLAY")
			b.tick:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
			b.tick:SetSize(12, 12)
			b.tick:SetPoint("LEFT", 6, 0)
			b.gem = S.Gem(b, 13)
			b.gem:SetPoint("LEFT", 24, 0)
			b.gem:SetQuality(RARITY[i][1] - 1)
			b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			b.text:SetPoint("LEFT", b.gem, "RIGHT", 6, 0)
			b.text:SetText(S.RarityText(i))
			wide = max(wide, TW(b.text) + 30 + 19)
			b:SetScript("OnEnter", function(self) ns.Flat(self, C.goldDim, { 0, 0, 0, 0 }) end)
			b:SetScript("OnLeave", function(self) ns.Flat(self, { 0, 0, 0, 0 }, { 0, 0, 0, 0 }) end)
			b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
			b:SetScript("OnClick", function()
				m:Hide()
				S.SetRarity(i)
			end)
			ns.Flat(b, { 0, 0, 0, 0 }, { 0, 0, 0, 0 })
			m.rows[i] = b
		end
		m:SetSize(ceil(wide + 24), 26 + #RARITY * 22 + 8)
		m:Hide()
		S.rarityMenu = m
	end
	for i, b in ipairs(m.rows) do
		b.tick:SetShown(i == (S.rarity or 1))
		-- the game's colours as they are now (read every time, never kept)
		b.gem:SetQuality(RARITY[i][1] - 1)
		b.text:SetText(S.RarityText(i))
	end
	m:ClearAllPoints()
	m:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
	-- as large as the window it drops from (the resize grip, UI.lua ns.WinScale)
	local own, ui = anchor:GetEffectiveScale(), UIParent:GetEffectiveScale()
	if type(own) == "number" and type(ui) == "number" and ui > 0 then m:SetScale(own / ui) end
	m:Show()
end

-- Row 1's width: the box and the button, centred on the page.
-- The chip of the category selected (or hidden), as wide as its text (never cut).
function S.PaintChip()
	local chip = S.catChip
	if not chip then return end
	if not S.node then chip:Hide() return end
	chip:SetText(S.node.name .. "  |T" .. ART .. "close:10:10|t")
	local fs = chip:GetFontString()
	if fs then chip:SetWidth(ceil(max(TW(fs) + 20, 40))) end
	chip:Show()
end

local function RowWidth()
	S.PaintChip()
	local w = S.box:GetWidth() + 8 + S.goBtn:GetWidth()
	if S.catChip and S.catChip:IsShown() then w = w + 8 + S.catChip:GetWidth() end
	S.row1:SetWidth(w)
	-- centred, but never over the Back button
	local x, from = 0, S.fromBtn
	local origin = S.from ---@type { label: string, go: function }?
	from:SetShown(origin ~= nil)
	if origin then
		from:SetText("‹ " .. L["Back to %s"]:format(origin.label))
		from:SetWidth(ceil(TW(from:GetFontString()) + 24))
		x = max(12 + from:GetWidth() + 10 - ((S.row1:GetParent():GetWidth() or 0) - w) / 2, 0)
	end
	S.row1:SetPoint("TOP", x, -12)
end

-- Redraws the Search tab (ns.Refresh on the Buy side, Search.lua's own changes).
function ns.RefreshShop()
	if not (S.panel and S.panel:IsShown()) then return end
	for _, b in ipairs(S.tabButtons) do b:Paint() end
	if S.tab ~= "Search" then
		local m = ns.BuyTabs[S.tab]
		if m and m.Refresh then m.Refresh() end
		return
	end
	if not S.nodes[1] then S.nodes = S.ReadCategories() end
	RowWidth()
	S.RenderTree()
	S.RenderList()
	S.RefreshFooter()
end
