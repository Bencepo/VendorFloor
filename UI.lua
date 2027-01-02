-- VendorFloor: Window: result list, refresh, scan buttons, the auction house tab, flat widgets.
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.

local _, ns = ...
local floor, min, max = math.floor, math.min, math.max
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)
-- from Core.lua
local L, Money, ROW_HEIGHT, SetStatus, Shown = ns.L, ns.Money, ns.ROW_HEIGHT, ns.BuyStatus, ns.Shown
local buy, craft, deals, full, order, queue = ns.buy, ns.craft, ns.deals, ns.full, ns.order, ns.queue
local queued, scan = ns.queued, ns.scan
-- from FullScan.lua
local FullWait = ns.FullWait

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------

local TAB_HINT = {
	vendor = L["Auctions below what a merchant pays. Scan, or a full scan every 15 minutes."],
	craft = L["Your learned recipes that make a profit: product (auction house after the cut, or merchant) minus reagents (auction house or merchant, whichever is cheaper). Open each profession window once so VendorFloor can read your recipes. \"Prices\" looks up the current price of each reagent and product; full scans and merchants you visit add to it. \"Professions\" picks which professions are shown."],
}

-- Result list columns (built in BuildUI): price, value, profit per unit, net profit and quantity per row.
function ns.RowColumns(row, price, value, unit, profit, qty)
	-- smaller rather than cut (the verdict word too)
	ns.FitLine(row.price, price)
	ns.FitLine(row.value, value)
	ns.FitLine(row.unit, unit)
	ns.FitLine(row.profit, profit)
	ns.FitLine(row.qty, qty)
end

-- Column widths of the list, from the right, each with COL_GAP px of air on its left. Your auctions
-- needs more for "Undercut by" (amount, arrow and verdict) and less for the time left (Ben, Dec 28:
-- the amounts of two columns touched).
local COL_ORDER, COL_GAP = { "qty", "profit", "unit", "value", "price" }, 14
ns.COL_WIDTHS = {
	default = { qty = 44, profit = 100, unit = 96, value = 104, price = 104 },
	auctions = { qty = 44, profit = 80, unit = 150, value = 104, price = 104 },
	sell = { qty = 44, profit = 100, unit = 96, value = 104, price = 172 }, -- the price or why there is none
}
-- The Sell list's rows are taller: under a price stands in small what it comes from (Ben, Dec 30; SellRows.lua).
ns.ROW_HEIGHTS = { sell = 32 }
function ns.RowHeight() return ns.ROW_HEIGHTS[ns.ui and ns.ui.colKind or "default"] or ROW_HEIGHT end
function ns.LayoutColumns(auctions, sell)
	local ui = ns.ui
	local kind = auctions and "auctions" or sell and "sell" or "default"
	-- (Blizzard's look has a narrow list next to the categories: it keeps its columns)
	if not (ui and ui.modern and ui.hdrCells and ui.hdrCells.price and ui.rows) or ui.colKind == kind then return end
	ui.colKind = kind
	local widths = ns.COL_WIDTHS[kind]
	local x = -6
	for i, row in ipairs(ui.rows) do
		row:SetHeight(ns.RowHeight())
		row:SetPoint("TOPLEFT", 12, -ns.LIST_TOP() - (i - 1) * ns.RowHeight())
		row.colX = row.colX or {}
	end
	for _, key in ipairs(COL_ORDER) do
		local w = widths[key]
		ui.hdrCells[key]:SetWidth(w)
		for _, row in ipairs(ui.rows) do
			local fs = row[key]
			row.colX[key] = x
			fs:ClearAllPoints()
			fs:SetPoint("RIGHT", x, 0)
			fs:SetWidth(w - COL_GAP)
		end
		x = x - w
	end
	-- the name ends at the column's edge, not at the price: that one moves up for its note
	for _, row in ipairs(ui.rows) do
		row.nameX = x + COL_GAP - 6
		row.name:SetPoint("RIGHT", row, "RIGHT", row.nameX, 0)
	end
	ns.LayoutRows()
end

-- Profit per unit: net profit spread over the units (several price levels: the average),
-- without a count the distance of the cheapest price to the value. Crafts: per product.
function ns.UnitProfit(x)
	if x.revenue then return floor((x.profit or 0) / max(x.qty or 1, 1)) end
	if x.count and x.count > 0 and x.profit then return floor(x.profit / x.count) end
	return max((x.vendor or 0) - (x.price or 0), 0)
end

ns.HEADERS = {
	vendor = { L["Price"], L["Vendor price"], L["Per unit"], L["Net profit"], L["Qty"] },
	craft = { L["Reagents"], L["Sells for"], L["Per item"], L["Profit"], L["Via"] },
	sell = { L["Price"], L["Current low"], L["Break-even"], L["After cut"], L["Qty"] },
	auctions = { L["Your price"], L["Lowest other"], L["Undercut by"], L["Time left"], L["Qty"] },
}
-- Scroll bar of the result list follows the offset.
function ns.UpdateScroll(total)
	local sb = ns.ui and ns.ui.scrollBar
	if not sb then return end
	local maxOffset = max(total - ns.ROWS, 0)
	sb.updating = true
	sb:SetMinMaxValues(0, maxOffset)
	sb:SetValue(ns.offset)
	sb.updating = false
	if sb.ScrollUpButton then sb.ScrollUpButton:SetEnabled(ns.offset > 0) end
	if sb.ScrollDownButton then sb.ScrollDownButton:SetEnabled(ns.offset < maxOffset) end
	if ns.ui.sellDur then
		local on = db.tab == "sell" and ns.SellPage() == "sell"
		ns.ui.sellDur:SetShown(on)
		ns.ui.gearDur:SetShown(on)
	end
end

-- Sorting by a column header (click: sort, again: reverse). Unsorted: best profit first.
ns.SORT_FIELDS = {
	name = function(x) return (x.name or ""):lower() end,
	price = function(x) return x.price or x.cost or 0 end,
	value = function(x) return x.vendor or x.revenue or 0 end,
	unit = ns.UnitProfit,
	profit = function(x) return x.profit or 0 end,
	qty = function(x) return x.count or (x.route == "ah" and 1 or 0) end,
}
function ns.SortCmp(a, b)
	local x, y = ns.sortGet(a), ns.sortGet(b)
	if x == y then return (a.profit or 0) > (b.profit or 0) end
	if ns.sortDesc then return x > y end
	return x < y
end
function ns.SortList(list)
	local s = db and db.sort
	local get = s and ns.SORT_FIELDS[s.key]
	if get then
		ns.sortGet, ns.sortDesc = get, s.desc
		table.sort(list, ns.SortCmp)
	end
	if ns.PinBig then ns.PinBig(list) end -- a big find shown at once stays on top (BigFind.lua)
end

-- The best of a list of finds: a big one just shown (BigFind.lua), else the highest profit. A click on a
-- column orders the list, never which find is the best (Dec 29: sorted by name, the button bought by name).
function ns.BestFind(list)
	local big = ns.big and buy.big and buy.deal
	local best
	for _, d in ipairs(list) do
		if d == big then return d end
		if not best or (d.profit or 0) > (best.profit or 0) then best = d end
	end
	return best
end

-- The bag list of the Sell tab keeps a sort of its own.
local function SortSlot()
	if db.tab ~= "sell" then return "sort" end
	return ns.SellPage() == "auctions" and "ownSort" or "sellSort"
end

function ns.SortBy(key)
	local slot = SortSlot()
	local s = db[slot]
	if s and s.key == key then
		s.desc = not s.desc
	else
		db[slot] = { key = key, desc = key ~= "name" and key ~= "price" }
	end
	ns.offset = 0
	ns.Refresh()
end

function ns.ListHeader(tab)
	local auctions = tab == "sell" and ns.SellPage() == "auctions"
	local h, t = ns.ui and ns.ui.hdr, ns.HEADERS[auctions and "auctions" or tab] or ns.HEADERS.vendor
	if not h then return end
	ns.LayoutColumns(auctions, tab == "sell")
	local s = db[auctions and "ownSort" or tab == "sell" and "sellSort" or "sort"]
	for key, cell in pairs(ns.ui.hdrCells) do
		local on = s and s.key == key
		cell.arrow:SetShown(on and true or false)
		if on then cell.arrow:SetTexCoord(0, 0.5625, s.desc and 0 or 1, s.desc and 1 or 0) end
	end
	h.price:SetText(t[1])
	h.value:SetText(t[2])
	h.unit:SetText(t[3])
	h.profit:SetText(t[4])
	h.qty:SetText(t[5])
	h.name:SetText(tab == "craft" and L["Recipe"] or auctions and L["Your auctions"] or tab == "sell" and L["In your bags"] or L["Name"])
end

-- Progress bar and scan/full buttons: lightweight update for FullTick / CraftTick.
function ns.UpdateProgress()
	if not ns.ui then return end
	local checking = buy.purpose == "check" or (queue[1] ~= nil and not buy.state)
	-- still reading the item list: finds wait for their check, nothing is being checked
	local browsing = scan.active and buy.purpose ~= "check"
	ns.UpdateFullButton()

	-- progress: full scan (auctions read), check phase (candidates checked), browsing (no total known)
	local fraction
	if full.active then
		fraction = full.phase == "reading" and full.count and full.count > 0 and full.index / full.count
			or (full.phase == "loading" or full.phase == "finishing") and 1 or 0
	elseif craft.active then
		fraction = craft.i / max(#craft.list, 1)
	elseif checking and not browsing and ((scan.checked or 0) + #queue) > 0 then
		fraction = (scan.checked or 0) / ((scan.checked or 0) + #queue)
	elseif scan.active then
		fraction = 0
	end
	-- the Sell side shows no progress of the Buy side: a mark at the switch says it runs (Sides.lua)
	ns.ui.bar:SetShown(fraction ~= nil and ns.Side() == "buy")
	if fraction then
		fraction = max(0, min(1, fraction))
		ns.ui.bar:SetValue(fraction)
		local label
		if full.active then
			label = full.phase == "reading" and L["Full scan %d%%"]:format(floor(fraction * 100))
				or full.phase == "loading" and L["Full scan: loading item data"]
				or full.phase == "finishing" and L["Full scan: evaluating"]
				or L["Full scan: waiting for the auction house"]
		elseif craft.active then
			label = L["Prices %d of %d (%d%%)"]:format(craft.i, #craft.list, floor(fraction * 100))
		elseif browsing and queue[1] then
			label = L["Reading auctions: %d; %d finds waiting"]:format(scan.seen or 0, #queue)
		elseif checking and not browsing and ((scan.checked or 0) + #queue) > 0 then
			label = L["Checking %d of %d (%d%%)"]:format(scan.checked or 0, (scan.checked or 0) + #queue, floor(fraction * 100))
		else
			label = L["Reading auctions: %d"]:format(scan.seen or 0)
		end
		ns.ui.bar.text:SetText(label)
	end
end

-- A profit in the list: coin colours with a small green up arrow (a loss: a small red down arrow).
local function Gain(copper) return ns.Gain(copper) end

-- The units column: "?" before a check.
function ns.CountText(d) return d.count and d.count .. "×" or "?" end

-- Render only the visible rows from the cached view (for mousewheel and scrollbar drag).
local function RenderRowsNow()
	if not ns.ui then return end
	if ns.cachedStats then return ns.RenderStats() end -- the Sell side's statistics page (Sides.lua)
	local list = ns.cachedView or ns.viewList
	local maxOffset = max(#list - ns.ROWS, 0)
	ns.offset = max(min(ns.offset, maxOffset), 0)
	if ns.cachedSell then
		-- Sell tab (Sell.lua): the items in the bags
		for i = 1, ns.ROWS do
			local row, s = ns.ui.rows[i], list[i + ns.offset]
			row.deal, row.craft, row.sell = nil, nil, s
			if s then
				local name, price, low, breakEven, net, qty = ns.SellColumns(s)
				row.icon:SetTexture(s.icon)
				row.name:SetText(name)
				-- the row Scan all is asking about right now
				local search = ns.sell.search
				if search and search.auto and search.row == s then price = "|cffffd100…|r" end
				ns.RowColumns(row, price, low, breakEven, net, qty)
				row.mark:SetShown(s == ns.sell.sel or (ns.own ~= nil and s == ns.own.sel))
				row.alert:SetShown(s.auctionID ~= nil and ns.OwnVerdict(s) == "cancel")
				row:Show()
			else
				row:Hide()
			end
			if ns.DecorateRow then ns.DecorateRow(row, s) end
		end
	elseif ns.cachedCraft then
		for i = 1, ns.ROWS do
			local row, c = ns.ui.rows[i], list[i + ns.offset]
			row.deal, row.craft, row.sell = nil, c, nil
			if ns.DecorateRow then ns.DecorateRow(row, nil) end
			if c then
				row.icon:SetTexture(c.icon)
				row.name:SetText((c.link or c.name) .. (c.qty ~= 1 and (" ×" .. c.qty) or "") .. (ns.CraftPlan and ns.CraftPlan.StockText(c) or ""))
				ns.RowColumns(row, Money(c.cost), Money(c.revenue), Gain(ns.UnitProfit(c)), Gain(c.profit),
					c.route == "ah" and L["AH"] or L["merchant"])
				row.mark:Hide()
				row.alert:Hide()
				row:Show()
			else
				row:Hide()
			end
		end
	else
		for i = 1, ns.ROWS do
			local row, d = ns.ui.rows[i], list[i + ns.offset]
			row.deal, row.craft, row.sell = d, nil, nil
			if ns.DecorateRow then ns.DecorateRow(row, nil) end
			if d then
				row.icon:SetTexture(d.icon)
				row.name:SetText(d.link or d.name or ("item:" .. d.id))
				ns.RowColumns(row, Money(d.price), Money(d.vendor),
					Gain(ns.UnitProfit(d)), Gain(d.profit or 0), ns.CountText(d))
				row.mark:SetShown(d == ns.selected)
				row.alert:Hide()
				row:Show()
			else
				row:Hide()
			end
		end
	end
	ns.ui.count:SetText(#list > ns.ROWS and L["%d–%d of %d"]:format(ns.offset + 1, min(ns.offset + ns.ROWS, #list), #list) or "")
	ns.UpdateScroll(#list)
end
function ns.RenderRows()
	RenderRowsNow()
	if ns.ui then ns.Rehover(ns.ui.rows) end
end

-- Crafting tab: rows show recipes instead of auctions.
local missShown = 0 -- recipes without prices last named in the status line
local missNote      -- that line: it belongs to the crafting tab and goes with it

local function DropMissNote()
	if missNote and ns.sideStatus.buy == missNote then
		ns.BuyStatus("")
		missShown = 0 -- named again on the next visit
	end
	missNote = nil
end
local function RefreshCraft()
	local src, miss = {}, 0
	if ns.CraftResults then src, miss = ns.CraftResults() end
	local list = src
	if db and db.sort and ns.SORT_FIELDS[db.sort.key] then
		list = ns.craftView
		wipe(list)
		for i = 1, #src do list[i] = src[i] end
		ns.SortList(list)
	end
	ns.cachedView, ns.cachedCraft = list, true
	ns.ui.empty:SetShown(#list == 0)
	ns.ui.empty:SetText(TAB_HINT.craft)
	ns.RenderRows()
	local all = ns.CraftProfessions and ns.CraftProfessions() or {}
	local on = ns.CraftProfessions and ns.CraftProfessions(true) or all
	local profText = table.concat(on, ", ")
	-- first: the button takes its room from the summary's line, which is fitted to what is left
	if ns.CraftPlan then ns.CraftPlan.UpdateIgnored(true) end
	local short = (#list == 1 and L["1 craft with profit"] or L["%d crafts with profit"]):format(#list)
	local summary = ns.ui.summary
	ns.FitLine(summary, #list == 0 and "" or profText == "" and short
		or (#list == 1 and L["1 craft with profit; %s"] or L["%d crafts with profit; %s"]):format(#list, profText))
	-- still too long in the smallest font: without the professions (the button's menu lists them)
	local room = summary.GetWidth and summary:GetWidth()
	local need = summary.GetUnboundedStringWidth and summary:GetUnboundedStringWidth()
	if #list > 0 and type(room) == "number" and type(need) == "number" and room > 0 and need > room + 0.5 then
		ns.FitLine(summary, short)
	end
	-- only when the number changes: a refresh must not overwrite other messages (#68)
	if not craft.active and miss ~= missShown then
		missShown = miss
		if miss > 0 then
			missNote = L["%d recipes have no prices yet (reagent or product never seen in a full scan)."]:format(miss)
			SetStatus(missNote)
		else
			DropMissNote()
		end
	end
	-- with recipes read, the button picks the professions to show
	ns.ui.action:SetText(#all == 0 and L["Read recipes: open a profession window"]
		or L["Professions (%d of %d)"]:format(#on, #all))
	ns.ui.action:SetEnabled(#all > 0)
	ns.cueReady = false
end

-- Sell tab: the items in the bags to post (Sell.lua), the button posts the selected one.
-- The big button greyed but still clickable (a disabled button takes no Shift-click).
function ns.DimAction(on)
	local b = ns.ui and ns.ui.action
	if not b or (b.dim or false) == on then return end
	b.dim = on
	b:Restyle()
	if not on and GameTooltip and GameTooltip:GetOwner() == b then GameTooltip:Hide() end
end

-- The Sell tab with the "Your auctions" switch on (Auctions.lua, #97).
local function RefreshOwnAuctions()
	local rows, cancel, keep = ns.OwnRefresh()
	if ns.OwnFind then ns.OwnFind.Update() end
	ns.cachedView, ns.cachedCraft, ns.cachedSell = rows, false, true
	ns.ui.empty:SetShown(#rows == 0)
	ns.ui.empty:SetText(ns.own.read and L["You have no auctions on the auction house."] or L["Reading your auctions …"])
	ns.RenderRows()
	ns.FitSummary(#rows == 0 and "" or L["%d auctions: %d worth cancelling, %d undercut but kept."]:format(#rows, cancel, keep))
	local text, enabled = ns.OwnActionState()
	ns.ui.action:SetText(text)
	ns.ui.action:SetEnabled(enabled)
	ns.DimAction(ns.OwnHeld() ~= nil)
end

-- The frames counted, to know a second redraw in the same one (stays 0 in the automated tests).
local frameNo, sellOn, sellAgain = 0, false, false
if CreateFrame then
	ns.frameCounter = CreateFrame("Frame")
	ns.frameCounter:SetScript("OnUpdate", function() frameNo = frameNo + 1 end)
end

function ns.RefreshSellTab()
	local page = ns.SellPage()
	if page == "stats" then return ns.RefreshStats() end
	if page == "auctions" then return RefreshOwnAuctions() end
	if frameNo > 0 and sellOn then
		-- the list is on screen: what happens in this frame (a post asks two or three times, each with every price
		-- worked out anew, up to 144 ms, Ben, Dec 29) is drawn once, in the next one. The button says it at once.
		ns.cachedView, ns.cachedCraft, ns.cachedSell = ns.sell.rows, false, true
		local text, enabled = ns.SellActionState()
		ns.ui.action:SetText(text)
		ns.ui.action:SetEnabled(enabled)
		if not sellAgain then
			sellAgain = true
			C_Timer.After(0, function()
				sellAgain = false
				if not (sellOn and ns.ui:IsShown() and db.tab == "sell" and ns.SellPage() == "sell") then return end
				ns.Timed("sell list", ns.DrawSell)
			end)
		end
		return
	end
	-- the similar items behind the prices are not read yet (a long time since the last visit): the list comes once
	-- they are, half a second later, not with one frame of 400 ms
	local G = ns.Groups
	if frameNo > 0 and G and G.stale and not G.stale.Ready() then
		G.stale.rush = true
		ns.cachedView, ns.cachedCraft, ns.cachedSell = {}, false, true
		ns.ui.empty:SetShown(true)
		ns.ui.empty:SetText(L["Reading your bags …"])
		ns.RenderRows()
		if not sellAgain then
			sellAgain = true
			C_Timer.After(0.05, function()
				sellAgain = false
				if db.tab == "sell" and ns.SellPage() == "sell" then ns.RefreshWindow() end
			end)
		end
		return
	end
	if G and G.stale then G.stale.rush = nil end
	sellOn = true
	ns.DrawSell()
end

function ns.DrawSell()
	ns.sell.keep = frameNo > 0
	local rows, flips = ns.SellRefresh()
	ns.cachedView, ns.cachedCraft, ns.cachedSell = rows, false, true
	ns.ui.empty:SetShown(#rows == 0)
	ns.ui.empty:SetText(L["Nothing in your bags to post on the auction house. Items you can post appear here, your Market Flips purchases first."])
	ns.sell.drawing = true
	ns.RenderRows()
	ns.sell.drawing = nil
	-- again: reading the bags can move the selection to another row
	if ns.UpdateRestock then ns.UpdateRestock(true) end
	if ns.PlaceSummary then ns.PlaceSummary(true) end
	ns.FitSummary(#rows == 0 and "" or L["%d items to post, %d of them Market Flips. Click one for its current low."]:format(#rows, flips))
	local text, enabled = ns.SellActionState()
	ns.ui.action:SetText(text)
	ns.ui.action:SetEnabled(enabled)
	ns.UpdateSellButton() -- "Scan all" goes by the rows just read
end

-- Counts the finds shown into ns.tabCounts; those of tab also into view.
local function CountFinds(tab, view)
	local counts = ns.tabCounts
	counts.vendor = 0
	for _, d in ipairs(order) do
		if Shown(d) then
			local m = d.mode or "vendor"
			if counts[m] ~= nil then counts[m] = counts[m] + 1 end
			if view and m == tab then view[#view + 1] = d end
		end
	end
	return counts
end

-- Something about Snipe's finds, its round or its purchase changed. With the Sell side on screen only the
-- small window, the number at the switch and the progress show it: drawing the whole window worked out the
-- price of every item in the bags again for each find (40 to 60 ms each, Ben, Dec 29).
function ns.FindsChanged()
	if not ns.ui then return end
	if ns.Side() ~= "sell" then return ns.Refresh() end
	if ns.Snipe then ns.Snipe.Mini.Update() end
	CountFinds()
	if ns.ui.side then ns.ui.side:Update() end
	ns.UpdateProgress()
end

ns.Refresh = function()
	if not ns.ui then return end
	ns.DimAction(false) -- only Your auctions greys it (RefreshOwnAuctions)
	if ns.Snipe then ns.Snipe.Mini.Update() end
	local curTab = db.tab or "vendor"
	ns.ListHeader(curTab)
	-- Build current tab's view and count the finds in a single pass.
	local view = ns.viewList
	wipe(view)
	local counts = CountFinds(curTab, view)
	for _, mode in ipairs(ns.SIDE_TABS.buy) do
		local n = mode == "craft" and (ns.CraftResults and #(ns.CraftResults()) or 0) or (counts[mode] or 0)
		local tab = ns.ui.tabs[mode]
		tab:SetText(n > 0 and ("%s (%d)"):format(tab.label, n) or tab.label)
		tab:SetOn(curTab == mode)
	end
	if ns.ui.side then ns.ui.side:Update() end -- the number of finds next to Snipe
	-- the Sell side's pages (#113): its tab is "sell" whichever page shows
	local page = ns.SellPage()
	if curTab ~= "sell" or page ~= "sell" then sellOn = false end
	for _, key in ipairs(ns.SIDE_TABS.sell) do
		local tab = ns.ui.tabs[key]
		if tab then
			tab:SetText(tab.label)
			tab:SetOn(curTab == "sell" and page == key)
		end
	end
	ns.UpdateProgress()
	if curTab ~= "craft" then
		DropMissNote()
		if ns.CraftPlan then ns.CraftPlan.UpdateIgnored(false) end
	end
	ns.cachedSell, ns.cachedStats = nil, nil
	ns.ShowStats(curTab == "sell" and page == "stats")
	if ns.ShowOwnSummary then ns.ShowOwnSummary(curTab == "sell" and page == "auctions") end
	if ns.OwnFind then ns.OwnFind.Show(curTab == "sell" and page == "auctions") end
	if ns.UpdateClearAll then ns.UpdateClearAll(curTab == "sell" and page == "sell") end
	if ns.ShowMins then ns.ShowMins() end -- the minimums of the tab shown
	if ns.UpdateRestock then ns.UpdateRestock(curTab == "sell" and page == "sell") end
	if ns.PlaceSummary then ns.PlaceSummary(curTab == "sell" and page ~= "stats") end
	if curTab == "shop" then
		-- the Buy side draws its own panel over the list (Search.lua)
		ns.cachedView, ns.cachedCraft = ns.viewList, false
		if ns.RefreshShop then ns.RefreshShop() end
		return
	end

	if curTab == "craft" then
		RefreshCraft()
		return
	end
	if curTab == "sell" and ns.SellRefresh then
		ns.RefreshSellTab()
		return
	end

	if ns.SortList then ns.SortList(view) end
	ns.cachedView, ns.cachedCraft = view, false
	ns.ui.empty:SetShown(#view == 0)
	ns.ui.empty:SetText(full.active and L["Full scan running: every auction is read at once. The first finds appear in about a minute."]
		or TAB_HINT[curTab] or TAB_HINT.vendor)
	ns.RenderRows()

	-- summary: what the whole list of this tab would cost and bring
	local cost, profit = 0, 0
	for _, d in ipairs(view) do
		local n = d.count or 1
		cost, profit = cost + (d.price or 0) * n, profit + (d.profit or 0)
	end
	ns.FitLine(ns.ui.summary, #view == 0 and ""
		or #view == 1 and L["1 find; cost %s; profit %s"]:format(Money(cost), Money(profit))
		or L["%d finds; cost %s; profit %s"]:format(#view, Money(cost), Money(profit)))

	local text, enabled = ns.BuyButtonState(view)
	ns.ui.action:SetText(text)
	ns.ui.action:SetEnabled(enabled)
	ns.ReadyCue(enabled and (buy.state == "item_ready" or buy.state == "commodity_ready" or buy.state == "quote_ok"))
	if ns.Snipe then ns.Snipe.Refresh(view, text, enabled) end
end

-- The buy button of Snipe's finds (view: those on screen): its text, and whether a click does something.
function ns.BuyButtonState(view)
	local state, text, enabled = buy.state, L["Click a find"], false
	if not state or buy.purpose == "check" then
		-- the find a click takes (Buy.lua VendorFloor_BuyNext). The text says what the click does: a find checked
		-- before is bought at once, "Check" is left for one never checked (Ben, Dec 30)
		local d = ns.selected and deals[ns.selected.k] and Shown(ns.selected) and ns.selected or view[1] and ns.BestFind(view)
		if d then
			local kind, qty, cost = ns.QuickBuy(d)
			enabled = true
			text = kind == "item" and L["Buy: %d× for %s"]:format(qty, Money(cost))
				or kind == "commodity" and L["Get quote: %d× (about %s)"]:format(qty, Money(cost)) or L["Check"]
		end
	elseif state == "verifying" then
		text = L["Checking …"]
	elseif state == "item_ready" then
		text, enabled = L["Buy: %d× for %s"]:format(buy.qty, Money(buy.buyout)), true
	elseif state == "commodity_ready" then
		text, enabled = L["Get quote: %d× (about %s)"]:format(buy.qty, Money(buy.cost)), true
	elseif state == "quoting" then
		text = L["Getting quote …"]
	elseif state == "quote_ok" then
		text, enabled = L["Buy: %d× for %s"]:format(buy.qty, Money(buy.total)), true
	else
		text = L["Buying …"]
	end
	return text, enabled
end

-- Scan button: "Stop" while a round runs, while finds are checked and while continuous
-- mode waits for the next round (with the seconds left), otherwise "Scan".
local function UpdateScanButton()
	local checking = buy.purpose == "check" or (queue[1] ~= nil and not buy.state)
	local waiting = scan.nextAt and not scan.active and not checking and not craft.active
	local running = scan.active or checking or waiting or craft.active
	if waiting then
		ns.ui.scan:SetText(L["Stop (%d)"]:format(max(0, math.ceil(scan.nextAt - GetTime()))))
	elseif running then
		ns.ui.scan:SetText(L["Stop"])
	else
		ns.ui.scan:SetText(db.tab == "craft" and L["Prices"] or L["Scan"])
	end
	ns.ui.scan:SetEnabled(not full.active and (running or not buy.state))
	-- while something runs the button is shown switched on
	ns.ui.scan:SetOn(running)
end

-- The full scan button: its countdown runs once a second (the scan button's as well).
-- The Full scan pill in the header (Window.lua): built here, painted with the text button.
-- Ago text of a time() stamp for its tooltip.
local function AgoText(at)
	if not at or at <= 0 then return L["never"] end
	local s = max(time() - at, 0)
	if s < 90 then return L["just now"] end
	if s < 5400 then return L["%d min ago"]:format(floor(s / 60 + 0.5)) end
	if s < 129600 then return L["%d h ago"]:format(floor(s / 3600 + 0.5)) end
	return L["%d days ago"]:format(floor(s / 86400 + 0.5))
end

-- What the Full scan pill shows: "run" (with fraction or nil), "done" (for ns.FULL_DONE_SHOW
-- seconds after the end), "ready", "busy" (clicked during a purchase, it starts after that) or "wait" (with the seconds left).
-- Kept apart for the tests.
function ns.FullRoundState()
	if full.active then
		return "run", ns.FullFraction()
	end
	if full.doneAt and GetTime() - full.doneAt < (ns.FULL_DONE_SHOW or 5) then return "done" end
	if not ns.FullReady() then return "wait", FullWait() end
	if ns.fullWant then return "busy" end
	if ns.fullWarm then return "warm", GetTime() - ns.fullWarm.at end
	return "ready"
end

-- How far the full scan is (0 to 1, nil while waiting for the auction house). Reading the list is
-- 80 %, loading item data the next 15 %, evaluating the rest: it shows 100 % only when done (round 7,
-- Ben: it stood at 100 % for a long while).
function ns.FullFraction()
	if not full.active then return nil end
	local phase, v = full.phase, nil
	if phase == "reading" then
		v = full.count and full.count > 0 and 0.8 * min((full.index or 0) / full.count, 1) or 0
	elseif phase == "loading" then
		full.pendStart = max(full.pendStart or 0, full.pendN or 0)
		local start = full.pendStart
		local done = start > 0 and 1 - (full.pendN or 0) / start or 1
		v = 0.8 + 0.15 * min(max(done, 0), 1)
	elseif phase == "finishing" then
		-- evaluating: two passes over every item (prices, then finds), counted per item
		local fin = full.fin
		local total = fin and fin.total or 0
		local done = fin and (total > 0 and (fin.done or 0) / (2 * total)) or 0
		v = 0.95 + 0.04 * min(max(done, 0), 1)
	end
	if v == nil then return nil end
	-- never backwards (Dec 25: a share that jumps back looks like a stuck scan)
	if full.shareMax and full.shareMax > v then v = full.shareMax end
	full.shareMax = v
	return v
end

-- The Full scan button in the header (round 21, Ben chose design D, Dec 25): a pill of 138 x 28 px
-- with the scan icon and the words "Full scan", between the sharing pill and the gear.
-- Ready: icon, text and rim in the accent colour. Running: the accent fills it from the left (at
-- 38 % opacity) as far as the scan is, the share in the text ("Full scan 42 %"). Cooldown: a dim
-- fill for the part of the 15 minutes gone and "Full scan 12:34". Done (ns.FULL_DONE_SHOW seconds
-- after the end): full, a tick instead of the icon, "Full scan done". Busy: greyed. The tooltip
-- gives the state, the share, the last full scan and the time left. Compact (ns.LayoutHeader, a
-- narrow header): the smaller font and only as wide as its widest text. Never narrower than its
-- text: a longer translation makes it wider.
local PILL_W, PILL_H, PILL_ICON, PILL_GAP = 138, 28, 14, 6
local PILL_FONT = { 12, 11 } -- normal, compact
local CHECK = "Interface\\Buttons\\UI-CheckBox-Check"
ns.FULL_DONE_SHOW = 5
function ns.BuildFullPill(f, UI)
	local C = ns.C
	local art = f.art or (UI and UI.Art and UI:Art("VendorFloor")) or "Interface\\AddOns\\VendorFloor\\Libs\\BencepoUI\\art\\"
	local b = CreateFrame("Button", nil, f)
	b:SetSize(PILL_W, PILL_H)
	if b.SetMotionScriptsWhileDisabled then b:SetMotionScriptsWhileDisabled(true) end
	local Pill = ns.Pill
	local rim = Pill(b, art, "BACKGROUND", 0)
	local track = Pill(b, art, "BACKGROUND", 1)
	local glow = Pill(b, art, "HIGHLIGHT", 0)
	-- the fill: the three pieces of the library's pill, cut at the share (round left end, straight
	-- edge, the round right end only near 100 %)
	local fill, COORDS = {}, { { 0, 0.25 }, { 0.25, 0.75 }, { 0.75, 1 } }
	for i = 1, 3 do
		local t = b:CreateTexture(nil, "BORDER")
		t:SetTexture(art .. "pill")
		t:Hide()
		fill[i] = t
	end
	local icon = b:CreateTexture(nil, "ARTWORK")
	icon:SetSize(PILL_ICON, PILL_ICON)
	local text = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	text:SetWordWrap(false)
	b.icon, b.text, b.fill = icon, text, fill
	b.compact = false

	-- inner width w x h at (1, 1); share 0..1 of it filled
	local function PlaceFill(share, w, h)
		local fw = floor(w * min(max(share or 0, 0), 1) + 0.5)
		local cap = h / 2
		local parts = {
			{ 0, min(fw, cap) }, -- left end: x, width
			{ cap, min(max(fw - cap, 0), w - 2 * cap) },
			{ w - cap, max(fw - (w - cap), 0) },
		}
		for i, t in ipairs(fill) do
			local x, pw = parts[i][1], parts[i][2]
			if pw >= 1 then
				local c = COORDS[i]
				local span = i == 2 and 1 or pw / cap -- the ends are cut, the middle stretches
				t:ClearAllPoints()
				t:SetPoint("TOPLEFT", b, "TOPLEFT", 1 + x, -1)
				t:SetSize(pw, h)
				t:SetTexCoord(c[1], c[1] + (c[2] - c[1]) * span, 0, 1)
				t:Show()
			else
				t:Hide()
			end
		end
		return fw
	end

	local function SetFontSize(size)
		local path, _, flags = text:GetFont()
		if path then text:SetFont(path, size, flags) end
	end
	-- what the pill reads; plain text for the tooltip and the tests
	function b:Label(state, v)
		if state == "run" then
			if v then return L["Full scan %s"]:format(("%d %%"):format(floor(v * 100))) end
			-- the button is on every page: it says itself what the scan waits for (Ben, Dec 27)
			if full.phase == "sending" or full.phase == "waiting" then
				return L["Waiting %d s"]:format(floor(GetTime() - (full.began or GetTime())))
			end
			return L["Full scan …"]
		elseif state == "wait" then
			return L["Full scan %s"]:format(("%d:%02d"):format(floor((v or 0) / 60), (v or 0) % 60))
		elseif state == "done" then
			return L["Full scan done"]
		elseif state == "warm" then
			return L["Waiting %d s"]:format(floor(v))
		end
		return L["Full scan"]
	end
	-- the filled share: the scan's fraction while it runs, the part of the 15 minutes gone during
	-- the cooldown, all of it when done
	function b:FillShare(state, v)
		if state == "run" then return v or 0 end
		if state == "wait" then return min(max(1 - (v or 0) / (ns.FULL_COOLDOWN or 900), 0), 1) end
		if state == "done" then return 1 end
		return 0
	end
	-- the width: the widest of its texts plus icon and padding, at least 138 px (compact: as wide
	-- as that, in the smaller font), so the pill keeps one width whatever it shows
	function b:Measure()
		SetFontSize(PILL_FONT[self.compact and 2 or 1])
		local widest = 0
		for _, s in ipairs({ self:Label("ready"), self:Label("wait", 3599), self:Label("run", 1), self:Label("done"), L["Full scan …"], L["Waiting %d s"]:format(88), self:Label("warm", 188) }) do
			text:SetText(s)
			widest = max(widest, text:GetStringWidth() or 0)
		end
		local need = math.ceil(widest + PILL_ICON + PILL_GAP + (self.compact and 24 or 28))
		local w = self.compact and need or max(PILL_W, need)
		self:SetWidth(w)
		self.w = w
		rim:Place(0, 0, w, PILL_H)
		track:Place(1, 1, w - 2, PILL_H - 2)
		glow:Place(1, 1, w - 2, PILL_H - 2)
		return w
	end
	-- compact on or off; returns the width
	function b:SetCompact(on)
		on = on and true or false
		if on ~= self.compact or not self.w then
			self.compact = on
			self:Measure()
			self:Paint()
		end
		return self.w
	end
	function b:Paint()
		local state, v = ns.FullRoundState()
		local ac = (ns.lookTheme and ns.lookTheme.accent) or C.gold
		local dim = { ac[1] * 0.62, ac[2] * 0.62, ac[3] * 0.62 }
		self.state, self.label = state, self:Label(state, v)
		self.share = self:FillShare(state, v)
		local w = self.w or PILL_W
		self.fillW = PlaceFill(self.share, w - 2, PILL_H - 2)
		local rc, tc, ic, fc, fa
		if state == "ready" or state == "warm" then
			rc, tc, ic = ac, ac, ac
		elseif state == "run" then
			rc, tc, ic, fc, fa = dim, C.text, C.text, ac, 0.38
		elseif state == "done" then
			rc, tc, ic, fc, fa = dim, C.text, ac, ac, 0.22
		elseif state == "wait" then
			rc, tc, ic, fc, fa = C.line, C.muted, C.muted, C.muted, 0.16
		else -- busy
			rc, tc, ic = C.line, C.muted, C.muted
		end
		rim:Color(rc, 1)
		track:Color(C.well, 1)
		glow:Color(ac, 0.12)
		for _, t in ipairs(fill) do
			if fc then t:SetVertexColor(fc[1], fc[2], fc[3], fa) end
		end
		icon:SetTexture(state == "done" and CHECK or (art .. "scan"))
		icon:SetSize(state == "done" and PILL_ICON + 4 or PILL_ICON, state == "done" and PILL_ICON + 4 or PILL_ICON)
		icon:SetVertexColor(ic[1], ic[2], ic[3], (state == "wait" or state == "busy") and 0.7 or 1)
		text:SetText(self.label)
		text:SetTextColor(tc[1], tc[2], tc[3])
		-- icon and text centred together
		local total = PILL_ICON + PILL_GAP + (text:GetStringWidth() or 0)
		icon:ClearAllPoints()
		icon:SetPoint("CENTER", self, "LEFT", floor((w - total) / 2 + PILL_ICON / 2 + 0.5), 0)
		text:ClearAllPoints()
		text:SetPoint("LEFT", self, "LEFT", floor((w - total) / 2 + PILL_ICON + PILL_GAP + 0.5), 0)
		self:SetEnabled(state == "ready" or state == "warm")
	end
	b:SetScript("OnClick", function()
		local state = ns.FullRoundState()
		if state == "ready" or state == "warm" then ns.StartFull() end
	end)
	b:SetScript("OnEnter", function(self)
		local state, v = ns.FullRoundState()
		if state == "ready" then ns.FullHover(true) end
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:SetText(L["Full scan"], 1, 1, 1)
		GameTooltip:AddLine(L["Every auction of the auction house at once: prices, variants and Waylaid prices. The auction house allows one every 15 minutes."], nil, nil, nil, true)
		GameTooltip:AddDoubleLine(L["Last full scan"], AgoText(db and db.lastFull), 0.8, 0.8, 0.8, 1, 1, 1)
		if state == "wait" then
			GameTooltip:AddDoubleLine(L["Available again in"], ("%d:%02d"):format(floor(v / 60), v % 60), 0.8, 0.8, 0.8, 1, 1, 1)
		elseif state == "run" then
			GameTooltip:AddLine(v and L["Full scan %d%%"]:format(floor(v * 100)) or L["Full scan: waiting for the auction house"], 1, 0.82, 0)
		elseif state == "done" then
			GameTooltip:AddLine(L["Full scan done"], 1, 0.82, 0)
			GameTooltip:AddDoubleLine(L["Available again in"], ("%d:%02d"):format(floor(FullWait() / 60), FullWait() % 60), 0.8, 0.8, 0.8, 1, 1, 1)
		elseif state == "warm" then
			GameTooltip:AddLine(L["Full scan: the auction house needs a moment after a long break. It starts by itself, usually within two minutes."], 1, 0.82, 0, true)
			GameTooltip:AddLine(L["Click: ask again now."], 0.7, 0.7, 0.7, true)
		elseif state == "busy" then
			GameTooltip:AddLine(L["Full scan: starts right after the purchase."], 1, 0.82, 0, true)
		else
			GameTooltip:AddLine(L["Click: start the full scan."], 0.7, 0.7, 0.7, true)
		end
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function(self)
		ns.FullHover(false)
		if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
	end)
	b:SetScript("OnHide", function() ns.FullHover(false) end)
	-- the cooldown counts down every second, the running scan's share ten times a second
	b:SetScript("OnUpdate", function(self, el)
		self.tick = (self.tick or 0) + el
		if self.tick < ((self.state == "run" or self.state == "done") and 0.1 or 1) then return end
		self.tick = 0
		self:Paint()
	end)
	ns.fullPill = b
	b:Measure()
	b:Paint()
	return b
end

function ns.UpdateFullButton()
	if ns.fullPill then ns.fullPill:Paint() end
	if not ns.ui then return end
	UpdateScanButton()
	ns.UpdateSellButton()
end

local function StopAll(msg)
	if buy.purpose == "check" then wipe(buy) end
	wipe(queue)
	wipe(queued)
	ns.StopScan(msg)
end

-- Inside the auction house window VendorFloor is a tab of its own, added with LibAHTab
-- (the library Auctionator uses as well): tabs of all addons share one row and Blizzard's
-- tab list stays untouched, which would otherwise taint the bags. Selecting the tab
-- hides Blizzard's content; VendorFloor's panel fills the window.
-- (one table: the main chunk of this file is close to Lua's limit of 200 locals)
local AHT = {
	ID = "VendorFloor",
	inset = { 4, -24, -4, 27 },  -- left, top, right, bottom inside the auction house window
	tab = nil,                   -- our tab button (LibAHTab)
	hooked = {},                 -- other tab buttons whose clicks are hooked
	maxRows = 24,                -- rows built; a tall auction house window shows more of them
	top = 73,                    -- body: first list row below its top
	bottom = 74,                 -- body: room below the list (lines and the buy button)
	dialog = { bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
		tile = true, tileSize = 32, edgeSize = 32, insets = { left = 11, right = 12, top = 12, bottom = 11 } },
}

function AHT.Layout(f)
	f = f or ns.ui
	if not f or not f.rows then return end
	local high = f.body:GetHeight()
	if type(high) ~= "number" then return end
	ns.ROWS = max(3, min(AHT.maxRows, floor((high - AHT.top - AHT.bottom) / ns.RowHeight())))
	for i = ns.ROWS + 1, AHT.maxRows do f.rows[i]:Hide() end
end

function AHT.Lib()
	return _G.LibStub and _G.LibStub("LibAHTab-1-0", true)
end

function AHT.Embedded()
	return AuctionHouseFrame ~= nil and AuctionHouseFrame:IsShown() and AHT.Lib() ~= nil
end

-- The lower edge of the window's body in the menu look: above the bar for the day while that shows (DayBar.lua).
function ns.PlaceBody()
	ns.ui.body:SetPoint("BOTTOMRIGHT", 0, ns.DayBar and ns.DayBar.Room() or 0)
end
function ns.LayoutRows() AHT.Layout() end
function ns.LIST_TOP() return AHT.top end

local function PlaceWindow()
	ns.ui:ClearAllPoints()
	local standalone = { ns.ui.title, ns.ui.version, ns.ui.head, ns.ui.close }
	if AHT.Embedded() then
		-- the auction house window draws frame, title and background: only the content here
		ns.ui.embedded = true
		ns.ui:SetParent(AuctionHouseFrame)
		ns.ui:SetFrameStrata(AuctionHouseFrame:GetFrameStrata())
		ns.ui:SetFrameLevel(AuctionHouseFrame:GetFrameLevel() + 5)
		if ns.ui.modern then
			-- the menu look covers the auction house's frame, title and portrait with its own
			ns.ui:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPLEFT", 0, 0)
			ns.ui:SetPoint("BOTTOMRIGHT", AuctionHouseFrame, "BOTTOMRIGHT", 0, 0)
			ns.Flat(ns.ui, ns.C.bg, ns.C.line)
			ns.ui.body:ClearAllPoints()
			ns.ui.body:SetPoint("TOPLEFT", 0, -AHT.head)
			ns.PlaceBody()
		else
			ns.ui:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPLEFT", AHT.inset[1], AHT.inset[2])
			ns.ui:SetPoint("BOTTOMRIGHT", AuctionHouseFrame, "BOTTOMRIGHT", AHT.inset[3], AHT.inset[4])
			ns.Flat(ns.ui, ns.C.bg, ns.C.bg)
			ns.ui.body:ClearAllPoints()
			ns.ui.body:SetAllPoints(ns.ui)
		end
		for _, r in ipairs(standalone) do r:Hide() end
		ns.SoloEsc(false) -- the auction house has its own Esc
	else
		-- away from the auction house (the crafting button of a profession window): a window of its own
		ns.ui.embedded = false
		ns.ui:SetParent(UIParent)
		ns.ui:SetFrameStrata("HIGH")
		ns.ui:SetSize(800, 42 + AHT.top + AHT.bottom + 12 * ROW_HEIGHT)
		ns.ui.body:ClearAllPoints()
		if ns.ui.modern then
			ns.ui:SetSize(800, AHT.head + AHT.top + AHT.bottom + 12 * ROW_HEIGHT)
			ns.ui.body:SetPoint("TOPLEFT", 0, -AHT.head)
			ns.PlaceBody()
		else
			ns.ui.body:SetPoint("TOPLEFT", 12, -30)
			ns.ui.body:SetPoint("BOTTOMRIGHT", -12, 12)
		end
		ns.ui:SetScale(ns.WinScale.Saved()) -- before it is placed: offsets are in its own units
		ns.PlaceSolo(ns.ui)
		ns.Flat(ns.ui, ns.C.bg, ns.ui.modern and ns.C.line or ns.C.gold)
		for _, r in ipairs(standalone) do r:SetShown(not ns.ui.modern) end
	end
	AHT.Layout()
	ns.WinScale.Apply()
end

-- The window on its own (the crafting button of a profession window; round 11, Ben: it jumped to the
-- top-right corner of the screen, its X and Esc did not close it). Its place: where the player left
-- it (db.soloPoint, its centre in UIParent units), else right of the profession window, else right of
-- the screen's centre; always clamped to the screen. The old db.point (an anchor saved while another
-- layout was active) is no longer read.
function ns.PlaceSolo(f)
	f:ClearAllPoints()
	if f.SetUserPlaced then pcall(f.SetUserPlaced, f, false) end -- not the game's layout cache
	local p = db.soloPoint
	local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
	local prof = rawget(_G, "ProfessionsFrame") or rawget(_G, "TradeSkillFrame")
	if type(p) == "table" and type(p[1]) == "number" and type(p[2]) == "number"
		and (not (type(sw) == "number" and type(sh) == "number") or (p[1] > 0 and p[2] > 0 and p[1] < sw and p[2] < sh)) then
		local ui = UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()
		local own = f.GetEffectiveScale and f:GetEffectiveScale()
		local k = type(ui) == "number" and type(own) == "number" and own > 0 and ui / own or 1
		f:SetPoint("CENTER", UIParent, "BOTTOMLEFT", p[1] * k, p[2] * k)
	elseif prof and prof.IsShown and prof:IsShown() then
		f:SetPoint("TOPLEFT", prof, "TOPRIGHT", 8, 0)
	else
		f:SetPoint("CENTER", UIParent, "CENTER", 300, 0)
	end
	f:SetClampedToScreen(true)
	ns.SoloEsc(true)
end

-- The window's own move ends here (Window.lua OnDragStop): its centre is kept.
function ns.SaveSolo(f)
	local x, y = f:GetCenter()
	local scale, ui = f:GetEffectiveScale(), UIParent:GetEffectiveScale()
	if type(x) == "number" and type(y) == "number" and scale and ui and ui > 0 then
		db.soloPoint = { floor(x * scale / ui + 0.5), floor(y * scale / ui + 0.5) }
	end
end

-- Esc closes the window on its own (round 11): its name in UISpecialFrames, as the list windows do
-- (Lists.lua); key handlers on our frame (SetPropagateKeyboardInput) tainted the game's Esc (#115).
-- Inside the auction house the name comes out again: there the auction house's own Esc closes both.
function ns.SoloEsc(on)
	local list = rawget(_G, "UISpecialFrames")
	if type(list) ~= "table" then return end
	local at
	for i, name in ipairs(list) do if name == "VendorFloorFrame" then at = i break end end
	if on and not at then
		table.insert(list, "VendorFloorFrame")
	elseif not on and at then
		table.remove(list, at)
	end
end

-- Clicks on any other tab (Blizzard's or another addon's) leave VendorFloor: the next
-- visit opens there again.
function AHT.HookOthers()
	local lib = AHT.Lib()
	local own = lib and lib.internalState and lib.internalState.Tabs or {}
	for _, list in ipairs({ AuctionHouseFrame.Tabs or {}, own }) do
		for _, tab in ipairs(list) do
			if tab ~= AHT.tab and not AHT.hooked[tab] then
				AHT.hooked[tab] = true
				tab:HookScript("OnClick", function(self)
					-- another addon selecting its own tab right after the show is not the player (round 10)
					local f = ns.StartForce
					if f and not f.stopped then
						f.OtherClicked(self)
						if not f.stopped then return end
					end
					db.hidden = true
				end)
			end
		end
	end
end

-- Our tab, once per session (the auction house window lives on after closing).
function AHT.CreateTab()
	local lib = AHT.Lib()
	if not lib or not AuctionHouseFrame or not ns.ui then return end
	if not AHT.tab then
		ns.ui:SetParent(AuctionHouseFrame)
		if not lib:DoesIDExist(AHT.ID) then lib:CreateTab(AHT.ID, ns.ui, "VendorFloor", "VendorFloor") end
		AHT.tab = lib:GetButton(AHT.ID)
		---@diagnostic disable-next-line: undefined-field, param-type-mismatch
		AHT.tab:HookScript("OnClick", function()
			db.hidden = false
			ns.ShowWindow()
		end)
		---@diagnostic disable-next-line: undefined-field, param-type-mismatch
		AHT.tab:HookScript("OnShow", AHT.SizeTab)
	end
	AHT.SizeTab()
	AHT.HookOthers()
end

-- "Small tab" (settings): as narrow as the text allows, like Auctionator's small tabs.
-- Unset, it follows Auctionator's setting when Auctionator is installed.
function AHT.SmallTab()
	if db.smallTab ~= nil then return db.smallTab end
	local A = _G["Auctionator"]
	local ok, small = pcall(function() return A.Config.Get(A.Config.Options.SMALL_TABS) end)
	return ok and small and true or false
end

function AHT.SizeTab()
	if not AHT.tab or not PanelTemplates_TabResize then return end
	if AHT.SmallTab() then
		PanelTemplates_TabResize(AHT.tab, 0, nil, 36)
	else
		PanelTemplates_TabResize(AHT.tab, 20, nil, 70)
	end
end

---------------------------------------------------------------------------
-- Window size (Ben, Dec 26): the grip at the bottom right scales the whole window, so every
-- proportion, centre and alignment stays; nothing is laid out again. db.winScale, 0.7 to 1.6,
-- double-click: 1. On its own VendorFloor's frame is scaled. In the auction house the window is
-- the auction house (header, close button, tabs below it): BencepoUI scales it while our tab
-- shows (UI:AHScaleHold), with one size shared by every addon with a tab there (db.winScale,
-- db.winScaleAt = time of the save).
---------------------------------------------------------------------------

local Scale = { MIN = 0.7, MAX = 1.6 }
ns.WinScale = Scale

function Scale.Clamp(s)
	return max(Scale.MIN, min(Scale.MAX, tonumber(s) or 1))
end

function Scale.Saved()
	return Scale.Clamp(db and db.winScale)
end

local function Number(v)
	return type(v) == "number" and v or nil
end

-- The top left corner and the screen's size, in screen pixels (nil while unknown).
local function Corner(frame)
	local l, t, e = Number(frame:GetLeft()), Number(frame:GetTop()), Number(frame:GetEffectiveScale())
	if l and t and e then return l * e, t * e end
end

local function Screen()
	local w, h, e = Number(UIParent:GetWidth()), Number(UIParent:GetHeight()), Number(UIParent:GetEffectiveScale())
	if w and h and e then return w * e, h * e end
end

local function Pin(frame, x, y)
	local e = frame:GetEffectiveScale()
	frame:ClearAllPoints()
	frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / e, y / e)
end

-- The frame's size in screen pixels.
local function Size(frame)
	local w, h, e = Number(frame:GetWidth()), Number(frame:GetHeight()), Number(frame:GetEffectiveScale())
	if w and h and e and w > 0 and h > 0 then return w * e, h * e end
end

-- frame at base * s, never larger than the screen; its top left corner stays, moved only as far
-- as it takes to keep it on the screen. base: the frame's scale before ours.
function Scale.Resize(frame, s, base)
	if not (frame.GetScale and frame.GetEffectiveScale) then return end
	local now = Number(frame:GetScale()) or 1
	local w, h = Size(frame)
	local sw, sh = Screen()
	if w and sw then s = min(s, max(Scale.MIN, min(sw * now / (w * base), sh * now / (h * base)))) end
	if math.abs(now - base * s) < 0.0005 then return end
	local x, y = Corner(frame)
	frame:SetScale(base * s)
	if not x then return end
	if w and sw then
		local k = base * s / now
		x = max(0, min(x, sw - w * k))
		y = min(sh, max(y, h * k))
	end
	Pin(frame, x, y)
end

-- BencepoUI scales the auction house (minor 37): one size, shared with the other addons' tabs there
function Scale.Lib()
	local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
	return UI and UI.AHScaleHold and UI or nil
end

-- The saved size for the window as it stands now (PlaceWindow, and when it shows or hides).
function Scale.Apply()
	local f = ns.ui
	if not f then return end
	Scale.Raise(f)
	local UI = Scale.Lib()
	if UI then UI:AHScaleHold("VendorFloor", f.embedded and f:IsVisible()) end
	if f.embedded then f:SetScale(1) else Scale.Resize(f, Scale.Saved(), 1) end
end

-- The grip's drag: the top left corner stays, the window grows to the bottom right, aspect locked.
function Scale.StartDrag()
	local f = ns.ui
	if not f then return end
	if f.embedded then
		local UI = Scale.Lib()
		if UI then UI:AHScaleStart() end
		return
	end
	local x, y = Corner(f)
	local w, h = Size(f)
	local cx, cy = GetCursorPosition()
	if not (x and w and Number(cx)) then return end
	local s = Number(f:GetScale()) or 1
	Scale.drag = { x = x, y = y, w = w, h = h, cx = cx, cy = cy, s = s, now = s }
end

function Scale.Drag()
	local f = ns.ui
	if f.embedded then
		local UI = Scale.Lib()
		if UI then UI:AHScaleMove() end
		return
	end
	local d = Scale.drag
	if not d then return end
	local cx, cy = GetCursorPosition()
	local dx, dy = cx - d.cx, d.cy - cy
	local s = Scale.Clamp(d.s * (1 + (dx * d.w + dy * d.h) / (d.w * d.w + d.h * d.h)))
	local sw = Screen()
	-- no further than the screen's right and bottom edges
	if sw then s = min(s, max(Scale.MIN, d.s * min((sw - d.x) / d.w, d.y / d.h))) end
	if math.abs(s - 1) < 0.015 then s = 1 end
	if s == d.now then return end
	d.now = s
	f:SetScale(s)
	Pin(f, d.x, d.y)
end

local function Keep(s)
	db.winScale = s ~= 1 and s or nil
	local UI = Scale.Lib()
	if UI then UI:AHScaleSave(s) end
	ns.SaveSolo(ns.ui)
end

function Scale.StopDrag()
	local d, UI = Scale.drag, Scale.Lib()
	Scale.drag = nil
	if d and d.now ~= d.s then Keep(d.now) end
	if UI then UI:AHScaleStop() end
end

function Scale.Reset()
	Scale.drag = nil
	if ns.ui.embedded then
		local UI = Scale.Lib()
		if UI then UI:AHScaleReset() end
		return
	end
	db.winScale = nil
	Scale.Apply()
	Keep(1)
end

-- The grip over everything in the window: the Buy side's panel and the statistics page lie dozens
-- of levels above the window, and the window's level changes with where it is placed.
function Scale.Raise(f)
	if f.grip then f.grip:SetFrameLevel(f:GetFrameLevel() + 200) end
end

-- The grip, in the game's resize look and the style's accent colour.
function Scale.Grip(f)
	local g = CreateFrame("Button", nil, f)
	-- the very corner, and small: the footers keep clear of it
	g:SetSize(12, 12)
	g:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
	local path = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-"
	g:SetNormalTexture(path .. "Up")
	g:SetPushedTexture(path .. "Down")
	g:SetHighlightTexture(path .. "Highlight")
	for _, t in ipairs({ g:GetNormalTexture(), g:GetPushedTexture(), g:GetHighlightTexture() }) do
		t:SetVertexColor(ns.C.gold[1], ns.C.gold[2], ns.C.gold[3], 1)
	end
	g:SetScript("OnMouseDown", function(self, button)
		if button ~= "LeftButton" then return end
		GameTooltip:Hide()
		Scale.StartDrag()
		self:SetScript("OnUpdate", Scale.Drag)
	end)
	local function Stop(self)
		self:SetScript("OnUpdate", nil)
		Scale.StopDrag()
	end
	g:SetScript("OnMouseUp", Stop)
	g:SetScript("OnHide", Stop)
	g:SetScript("OnDoubleClick", function(self)
		self:SetScript("OnUpdate", nil)
		Scale.Reset()
	end)
	g:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
		GameTooltip:AddLine(L["Drag to resize, double-click to reset"])
		GameTooltip:Show()
	end)
	g:SetScript("OnLeave", function(self)
		if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
	end)
	f:HookScript("OnShow", Scale.Apply)
	f:HookScript("OnHide", function()
		local UI = Scale.Lib()
		if UI then UI:AHScaleHold("VendorFloor", false) end
	end)
	f.grip = g
	Scale.Raise(f)
end

---------------------------------------------------------------------------
-- Look: flat dark panels in the colours of bencepo.github.io
---------------------------------------------------------------------------

local WHITE = "Interface\\Buttons\\WHITE8X8"
local C = { -- taken from the logo (media/logo.png): warm black, gold rim, light gold
	bg = { 0.067, 0.055, 0.043, 0.97 },   -- #110e0b
	panel = { 0.118, 0.098, 0.071, 1 },   -- #1e1912
	line = { 0.239, 0.188, 0.118, 1 },    -- #3d301e
	well = { 0.039, 0.031, 0.027, 1 },    -- #0a0807
	gold = { 0.878, 0.706, 0.353, 1 },    -- #e0b45a
	goldDim = { 0.173, 0.133, 0.078, 1 }, -- #2c2214
	text = { 0.949, 0.918, 0.847, 1 },    -- #f2ead8
	muted = { 0.612, 0.561, 0.471, 1 },   -- #9c8f78
	dark = { 0.102, 0.071, 0.020, 1 },    -- #1a1205
}
ns.C = C

-- The selected row of a list (Profit, Sell, Buy > Groups): one look for all.
function ns.PaintMark(mark)
	mark:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 0.22)
end

-- Styles the player can pick (Settings > General > Look). "logo" is the default: the colours above.
-- A style overwrites C's colours in place, at login, so every frame built later uses it.
-- The names are written as L["..."] so tools/locales.py finds them for the translations.
ns.STYLES = {
	{ "logo", L["Logo (gold)"] },
	{ "slate", L["Slate (blue grey)"] },
	{ "graphite", L["Graphite (neutral)"] },
	{ "copper", L["Copper"] },
}
local STYLE_COLORS = {
	slate = {
		bg = { 0.059, 0.075, 0.094, 0.97 }, panel = { 0.110, 0.137, 0.173, 1 }, line = { 0.157, 0.192, 0.235, 1 },
		well = { 0.043, 0.055, 0.071, 1 }, gold = { 0.878, 0.659, 0.227, 1 }, goldDim = { 0.165, 0.141, 0.086, 1 },
		text = { 0.902, 0.914, 0.933, 1 }, muted = { 0.553, 0.592, 0.647, 1 },
	},
	graphite = {
		bg = { 0.071, 0.071, 0.071, 0.97 }, panel = { 0.125, 0.125, 0.125, 1 }, line = { 0.220, 0.220, 0.220, 1 },
		well = { 0.047, 0.047, 0.047, 1 }, gold = { 0.878, 0.706, 0.353, 1 }, goldDim = { 0.160, 0.140, 0.100, 1 },
		text = { 0.925, 0.925, 0.925, 1 }, muted = { 0.580, 0.580, 0.580, 1 },
	},
	copper = { -- the copper coin of the logo as accent
		bg = { 0.067, 0.055, 0.043, 0.97 }, panel = { 0.118, 0.098, 0.071, 1 }, line = { 0.271, 0.176, 0.118, 1 },
		well = { 0.039, 0.031, 0.027, 1 }, gold = { 0.804, 0.471, 0.282, 1 }, goldDim = { 0.180, 0.110, 0.070, 1 },
		text = { 0.949, 0.918, 0.847, 1 }, muted = { 0.612, 0.561, 0.471, 1 },
	},
}
function ns.ApplyStyle()
	-- the look "Auction house (Blizzard)" is gone (Ben, Dec 27): back to the default
	if db and db.style == "blizzard" then db.style = nil end
	local colors = STYLE_COLORS[db and db.style or "logo"]
	if colors then
		for key, rgba in pairs(colors) do
			for i = 1, 4 do C[key][i] = rgba[i] end
		end
	end
	-- the player's window look (Settings > General > Look): opacity, background and accent colour
	local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
	if UI and UI.ApplyLook and db then
		ns.lookTheme = ns.lookTheme or { bg = C.bg, panel = C.panel, well = C.well, accent = C.gold }
		UI:ApplyLook(ns.lookTheme, UI:Look(db))
	end
end

local FLAT_BACKDROP = { bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 }
local function Flat(frame, bg, border)
	if not frame.SetBackdrop then Mixin(frame, BackdropTemplateMixin) end
	-- buttons restyle on every hover and state change: build the backdrop once, then only recolour
	if not frame.vfFlat then
		frame:SetBackdrop(FLAT_BACKDROP)
		frame.vfFlat = true
	end
	local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
	if UI and UI.Paint then
		UI:Paint(frame, bg or C.panel, nil, border or C.line)
	else
		frame:SetBackdropColor(unpack(bg or C.panel))
		frame:SetBackdropBorderColor(unpack(border or C.line))
	end
end
ns.Flat = Flat

-- A flat button. kind "primary": gold with dark text (the main action).
-- :SetOn(true) shows it switched on (gold border and text), e.g. while a scan runs.
local function FlatButton(parent, width, height, kind, name, template)
	local b = CreateFrame("Button", name, parent, template and (template .. ", BackdropTemplate") or "BackdropTemplate")
	b:SetSize(width or 80, height or 22)
	local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	fs:SetPoint("CENTER", 0, 0)
	b:SetFontString(fs)
	-- the game moves a pressed button's text by itself and takes that off again on release: on top of our
	-- own move below the text stayed too high after every click (Ben, Dec 26)
	b:SetPushedTextOffset(0, 0)
	b.kind, b.on, b.hover = kind, false, false
	if kind == "primary" then
		fs:SetShadowOffset(0, 0)
		local font, size = fs:GetFont()
		if font then fs:SetFont(font, (size or 12) + 1, "") end
		-- dark text on gold: drop the colour codes of money amounts, they would vanish on gold
		local setText = b.SetText
		function b:SetText(text)
			if text then
				-- drop the money colours and force dark text: colour codes win over font colours
				text = "|cff1a1205" .. tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. "|r"
			end
			setText(self, text)
		end
	end
	function b:Restyle()
		local enabled = self:IsEnabled()
		local bg, border, text
		if self.kind == "primary" then
			bg, border, text = C.gold, C.gold, C.dark
		elseif self.on then
			bg, border, text = C.goldDim, C.gold, C.gold
		else
			bg, border, text = C.panel, self.hover and C.gold or C.line, C.text
		end
		Flat(self, bg, border)
		fs:SetTextColor(unpack(text))
		self:SetAlpha(enabled and not self.dim and 1 or 0.45)
		if self.kind == "primary" and self.hover and enabled and not self.dim then self:SetBackdropColor(0.95, 0.75, 0.32, 1) end
	end
	function b:SetOn(on) self.on = on and true or false self:Restyle() end
	b:HookScript("OnEnter", function(self) self.hover = true self:Restyle() end)
	b:HookScript("OnLeave", function(self) self.hover = false self:Restyle() end)
	b:HookScript("OnEnable", function(self) self:Restyle() end)
	-- greyed or hidden while pressed: no OnMouseUp comes
	b:HookScript("OnDisable", function(self) self:Restyle() fs:SetPoint("CENTER", self.textX or 0, 0) end)
	b:HookScript("OnHide", function(self) fs:SetPoint("CENTER", self.textX or 0, 0) end)
	b:SetScript("OnMouseDown", function(self) if self:IsEnabled() then fs:SetPoint("CENTER", 0, -1) end end)
	b:SetScript("OnMouseUp", function() fs:SetPoint("CENTER", 0, 0) end)
	b:Restyle()
	return b
end
ns.FlatButton = FlatButton

-- The big button and the one above it (Ben, Dec 26): the text (an arrow inside it counts as text)
-- centred in the button both ways, and never cut: a long one gets a smaller font. most: the button
-- grows with its text up to this width.
function ns.CentreText(b, most)
	local fs = b:GetFontString()
	if not fs then return end
	local setText, shown = b.SetText, ""
	local function Fit()
		fs:ClearAllPoints()
		fs:SetPoint("CENTER", 0, 0)
		fs:SetJustifyH("CENTER")
		fs:SetJustifyV("MIDDLE")
		fs:SetWordWrap(false)
		local text = fs:GetText() or shown -- as the button wrote it (the primary one drops the colours)
		if most then
			fs:SetWidth(0)
			ns.FitLine(fs, text) -- full size, so the text can be measured
			local w = fs:GetStringWidth()
			if type(w) == "number" then b:SetWidth(math.min(most, math.ceil(w) + 24)) end
		end
		local w = b:GetWidth()
		if type(w) == "number" and w > 16 then fs:SetWidth(w - 16) end
		ns.FitLine(fs, text)
	end
	function b:SetText(text)
		setText(self, text)
		shown = text or ""
		Fit()
	end
	if not most then b:HookScript("OnSizeChanged", Fit) end
end

-- A switch with a label (checked = on), with SetChecked/GetChecked like a check button.
local function FlatToggle(parent, label, width)
	local b = FlatButton(parent, width or 96, 24)
	b.checked = false
	function b:SetChecked(v) self.checked = v and true or false self:SetText((self.checked and "|TInterface\\RaidFrame\\ReadyCheck-Ready:12|t " or "") .. label) self:SetOn(self.checked) end
	function b:GetChecked() return self.checked end
	b:SetScript("PreClick", function(self) self:SetChecked(not self.checked) end)
	b:SetChecked(false)
	return b
end


-- Shared with the files loaded after this one.
ns.AHT = AHT
ns.C = C
ns.Flat = Flat
ns.FlatButton = FlatButton
ns.FlatToggle = FlatToggle
ns.PlaceWindow = PlaceWindow
ns.StopAll = StopAll
