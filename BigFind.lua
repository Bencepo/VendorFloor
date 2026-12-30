-- VendorFloor: Big finds shown at once (round 23, Ben, Dec 25: Profit sniping is about speed).
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- A candidate with a big profit is checked before the others (ns.CmpQueue, ns.TakeBig in
-- ns.PumpCheck, the urgent checks of a paused browse), and once its check confirms it, it is
-- presented at once instead of at the end of the round: on top of the list, selected, the find
-- sound and a chat line, the buy button ready for one click (ns.PresentBig from FinishCheck).
-- The round waits meanwhile (a paused browse, the check queue, the next round all wait while a
-- purchase is ready) and goes on where it stopped once the find is bought, another find is
-- clicked, or after the watchdog's 20 seconds without a click. Nothing is bought without a click.

local _, ns = ...
local max = math.max
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)
-- from Core.lua
local L, Money, Print, buy, queue, scan = ns.L, ns.Money, ns.Print, ns.buy, ns.queue, ns.scan

ns.BIG_PROFIT = 2500   -- copper: a find with at least this profit is big (default; the field on the Snipe page).
                       -- 2.1 (Ben, Dec 28): the one rule. A price 50 % below the value made a find big, too,
                       -- unseen on the page; that went.
ns.BIG_AGAIN = 600     -- seconds the same find at the same price is not presented a second time

function ns.BigOn() return db ~= nil and db.bigOn ~= false end

-- The threshold: profit in copper, 0: nothing is big.
function ns.BigLimit() return db and db.bigProfit or ns.BIG_PROFIT end

-- How big a find is: its profit (copper) when it counts as big, else nil.
-- checked: after the check (the checked cheapest unit price, the profit of every unit below the
-- value); otherwise the browse candidate (cheapest price, profit per unit).
function ns.BigScore(d, checked)
	-- vendor finds only (Ben, Dec 25): disenchant, flips, crafting and the watchlist wait for the round
	if not (d and ns.BigOn() and (d.mode or "vendor") == "vendor" and d.vendor and not d.dropped) then return nil end
	local price = checked and d.price or d.browsePrice or d.price
	if not price or price < 1 or d.vendor <= price then return nil end
	local gain = d.vendor - price
	local profit = checked and max(d.profit or 0, gain) or gain
	local least = ns.BigLimit()
	return least > 0 and profit >= least and profit or nil
end

-- The biggest big candidate of list, taken out of it (nil when there is none).
function ns.TakeBig(list)
	if not ns.BigOn() then return nil end
	local bi, bs
	for i, d in ipairs(list) do
		if not d.dropped then
			local s = ns.BigScore(d)
			if s and (not bs or s > bs) then bi, bs = i, s end
		end
	end
	if bi then return table.remove(list, bi) end
	return nil
end

-- A big find can be clicked on the Snipe page, and on the others in the small window (Snipe.lua).
local function Mini() return ns.Snipe ~= nil and ns.Snipe.Mini.Shown() end
local function OnScreen()
	if Mini() then return true end
	return ns.ahOpen and ns.ui and ns.ui:IsVisible() and (not ns.Side or ns.Side() == "buy") and true or false
end

-- Sound, taskbar flash and a chat line, at once (not the round's once-a-minute alert).
local function Announce(d, ready)
	ns.Alert("snipe", true)
	local what, profit = d.link or d.name or "?", Money(d.profit or 0)
	Print(ready and L["Big find: %s, profit about %s. Ready to buy with one click."]:format(what, profit)
		or L["Big find: %s, profit about %s. Open VendorFloor's Snipe page to buy it."]:format(what, profit))
end

-- FinishCheck has confirmed d (in the list already) and buy still holds its check with the fresh
-- results. true: d is presented and the round waits for the player; false: the round goes on as
-- before (not a big find, shown before at this price, or the window not on the Profit side).
function ns.PresentBig(d)
	if not ns.BigScore(d, true) then return false end
	local now = GetTime()
	if d.bigPrice == d.price and d.bigAt and now - d.bigAt < ns.BIG_AGAIN then return false end
	d.bigPrice, d.bigAt = d.price, now
	if not OnScreen() then
		Announce(d, false)
		return false
	end
	ns.Log("big find %s: profit %s, shown at once", tostring(d.name), tostring(d.profit))
	Announce(d, true)
	-- the check was the round's last: the round is over (its summary now, the next round waits
	-- for this purchase), so nothing is left to resume afterwards
	if not scan.paused and not scan.active and not queue[1] and ns.RoundDone then ns.RoundDone() end
	-- on its tab, on top of the list (ns.PinBig), selected
	local tab, prev = d.mode or "vendor", nil
	if db.tab ~= tab and not Mini() then prev, db.tab = db.tab, tab end
	ns.big = { d = d, tab = prev }
	ns.selected = d
	if not Mini() then ns.offset = 0 end
	-- the check's results are fresh: read them again as a purchase, which makes the buy button
	-- ready (or says why it cannot buy: gold, max price, ...). No query of its own.
	buy.purpose, buy.big, buy.chain, buy.deal, buy.t = "buy", true, nil, d, now
	ns.cueClick = now -- the find sound has just played: no ready tone on top of it
	ns.ReadResults()
	return true
end

-- Puts the find being presented first in a list of finds (after the list's own sort).
function ns.PinBig(list)
	local b = ns.big and buy.big and buy.deal
	if not b or list[1] == b then return end
	for i = 2, #list do
		if list[i] == b then
			table.remove(list, i)
			table.insert(list, 1, b)
			return
		end
	end
end

-- Clock (ns.Tick): the presentation ends once the find is bought, let go (watchdog, another
-- find clicked, side or tab changed) or gone. The tab shown before comes back if it was
-- switched for the find and nobody changed it since; the round goes on by itself.
function ns.BigTick()
	local b = ns.big
	if not b or (buy.big and buy.deal == b.d) then return end
	ns.big = nil
	local back = b.tab
	if back and db then
		local tab = b.d.mode or "vendor"
		if db.tab == tab then
			db.tab, ns.offset = b.tab, 0
		end
		if ns.selected == b.d then ns.selected = nil end
	end
	if back then ns.Refresh() else ns.FindsChanged() end
end
