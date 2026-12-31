-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- The rest of the trade: what VendorFloor bought is remembered (units and price paid),
-- taken out of the auction house mail and sold to a vendor, each on a button click.
-- The ledger counts buys, spending, sales and the profit that sales really made.

local _, ns = ...
local L = ns.L or setmetatable({}, { __index = function(_, key) return key end })
local GetItemInfo = ns.GetItemInfo
local floor, min, max = math.floor, math.min, math.max
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)

local MAX_SELL = 80        -- stacks sold per click at most

-- Character bags plus the reagent bag (profession bag), where reagents from the mail land.
local BAGS = { 0, 1, 2, 3, 4 }
local REAGENT_BAG = (Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag) or 5
if REAGENT_BAG and REAGENT_BAG > 4 then BAGS[#BAGS + 1] = REAGENT_BAG end
ns.BAGS = BAGS
local TAKE_PACE = 0.05     -- minimum seconds between confirmed mail takes (event-driven)
local TAKE_TIMEOUT = 0.4   -- fallback wait before checking or retrying an unconfirmed take

local session = { start = time(), buys = 0, spent = 0, value = 0, sold = 0, soldCost = 0, deposits = 0 }
ns.session = session

local function Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99VendorFloor:|r " .. msg)
end

local function Money(copper)
	return ns.Money and ns.Money(copper) or tostring(floor(copper or 0))
end

-- Shared refusals of other players do not count here: the merchant decides, and a refusal
-- there is learned as this installation's own.
local function SellPrice(itemID)
	local name, _, _, _, _, _, _, _, _, _, sell = GetItemInfo(itemID)
	if not name then return nil end
	sell = sell or 0
	if sell > 0 and ns.NoVendor and ns.NoVendor(itemID, true) then sell = 0 end
	return sell
end

---------------------------------------------------------------------------
-- Ledger
---------------------------------------------------------------------------

local function Changed()
	if ns.OnLedgerChanged then ns.OnLedgerChanged() end
	if ns.UpdateTradeButtons then ns.UpdateTradeButtons() end
end

local function Add(t, field, amount) t[field] = (t[field] or 0) + amount end

local KEEP_DAYS = 120

-- Spending, sales and profit per calendar day (last 120 days).
local function Day()
	db.days = db.days or {}
	local key = date("%Y-%m-%d")
	local d = db.days[key]
	if not d then
		d = {}
		db.days[key] = d
		local keys = {}
		for k in pairs(db.days) do keys[#keys + 1] = k end
		if #keys > KEEP_DAYS then
			table.sort(keys)
			for i = 1, #keys - KEEP_DAYS do db.days[keys[i]] = nil end
		end
	end
	return d
end

-- The statistics page (#119, Stats.lua): what an item brought on this day, net, and in how many
-- sales; flip = a Market Flips sale (the page says "flips", else "stacks").
local function DayItem(d, itemID, net, n, flip)
	d.it = d.it or {}
	local e = d.it[itemID]
	if not e then
		e = { net = 0, n = 0 }
		d.it[itemID] = e
	end
	e.net, e.n = e.net + floor(net + 0.5), e.n + (n or 0)
	if flip then e.f = 1 end
end

-- Totals per item, for the best items and their holding time.
local function Item(itemID)
	db.items = db.items or {}
	local it = db.items[itemID]
	if not it then
		it = {}
		db.items[itemID] = it
	end
	if not it.name then it.name = GetItemInfo(itemID) end
	return it
end

-- The purchases of the Snipe page one by one, newest last (2.1, sketch VF-Snipe-Seite): the page lists
-- today's while there is no find. db.snipeLog = { { t, id, link (or name), n, cost, value, de } }.
local KEEP_LOG = 100
local function LogSnipe(itemID, qty, cost, value, link)
	db.snipeLog = type(db.snipeLog) == "table" and db.snipeLog or {}
	local log = db.snipeLog
	log[#log + 1] = { t = time(), id = itemID, link = link, n = qty, cost = cost or 0, value = value or 0 }
	while #log > KEEP_LOG do table.remove(log, 1) end
end

-- A purchase: qty units of itemID for cost copper, worth value copper at a vendor.
-- Disenchant purchases are kept apart: they are not sold to a merchant, only the spending counts.
local function RecordOther(itemID, qty, cost, value)
	-- to be collected from the mail: units per item until they are taken out
	db.debought = db.debought or {}
	db.debought[itemID] = (db.debought[itemID] or 0) + qty
	-- the disenchant basket: units bought for disenchanting and not disenchanted yet
	db.deBasket = db.deBasket or {}
	db.deBasket[itemID] = (db.deBasket[itemID] or 0) + qty
	db.detotal = db.detotal or { buys = 0, spent = 0 }
	Add(db.detotal, "buys", 1)
	Add(db.detotal, "spent", cost or 0)
	-- per day (2.1): value is the estimate of the materials when bought
	local day = Day()
	Add(day, "deBuys", 1)
	Add(day, "deSpent", cost or 0)
	Add(day, "deValue", value or 0)
	Changed()
end

-- link: the find's link or name, for the list of today's purchases (a random suffix is not in the ID).
function ns.RecordBuy(itemID, qty, cost, value, mode, link)
	if not db or not itemID then return end
	qty = max(floor(qty or 1), 1)
	-- every purchase counts for the spending limit and the bag slots it will take
	Add(session, "allSpent", cost or 0)
	if (ns.mailWaiting or 0) == 0 then ns.mailGot = 0 end -- a new round of purchases
	ns.mailWaiting = (ns.mailWaiting or 0) + qty -- in the mail until the mailbox was read (DayBar.lua)
	ns.mailSlots = (ns.mailSlots or 0) + (ns.SlotsFor and ns.SlotsFor(itemID, qty) or 1)
	if mode == "de" then
		RecordOther(itemID, qty, cost, value)
		return
	end
	if mode == "flips" then
		-- Market Flips are bought to post again on the auction house: collected from the mail
		-- like the others, but never offered to a merchant (db.bought is what "Sell" sells)
		db.debought = db.debought or {}
		db.debought[itemID] = (db.debought[itemID] or 0) + qty
		db.fliptotal = db.fliptotal or { buys = 0, spent = 0, value = 0 }
		Add(db.fliptotal, "buys", 1)
		Add(db.fliptotal, "spent", cost or 0)
		Add(db.fliptotal, "value", value or 0)
		local day = Day() -- per day for the statistics page (#119)
		Add(day, "fBuys", 1)
		Add(day, "fSpent", cost or 0)
		-- per item for the Sell tab (#96): units still to sell, what they cost and what they
		-- were worth after the cut when bought (value), so the price to post them at is known
		db.flipBought = db.flipBought or {}
		local f = db.flipBought[itemID] or { units = 0, cost = 0, value = 0 }
		local now = time()
		f.ts = floor(((f.ts or now) * f.units + now * qty) / (f.units + qty))
		f.units, f.cost, f.value = f.units + qty, f.cost + (cost or 0), f.value + (value or 0)
		db.flipBought[itemID] = f
		-- the sale price the net profit was counted with: the Sell tab proposes it (Targets.lua)
		if ns.Targets then ns.Targets.Set(itemID, "flip", qty, (cost or 0) / qty, ns.Targets.FromNet(value, qty)) end
		Changed()
		return
	end
	if mode == "wish" then
		-- watchlist purchases are yours to keep: collected with the others, never sold;
		-- counted apart in the statistics (#64)
		db.debought = db.debought or {}
		db.debought[itemID] = (db.debought[itemID] or 0) + qty
		db.wishtotal = db.wishtotal or { buys = 0, spent = 0 }
		Add(db.wishtotal, "buys", 1)
		Add(db.wishtotal, "spent", cost or 0)
		Changed()
		return
	end
	local b = db.bought[itemID] or { units = 0, cost = 0 }
	local now = time()
	-- average purchase time of the units held, for the holding time on sale
	b.ts = floor(((b.ts or now) * b.units + now * qty) / (b.units + qty))
	b.units, b.cost = b.units + qty, b.cost + (cost or 0)
	db.bought[itemID] = b
	for _, t in ipairs({ session, db.total, Day(), Item(itemID) }) do
		Add(t, "buys", 1)
		Add(t, "spent", cost or 0)
		Add(t, "value", value or 0)
	end
	Add(Item(itemID), "units", qty)
	LogSnipe(itemID, qty, cost, value, link)
	Changed()
end

-- A sale: qty units of itemID for income copper. The cost is the average price paid.
function ns.RecordSale(itemID, qty, income)
	local b = db and db.bought[itemID]
	if not b or b.units <= 0 then return end
	-- more units sold than bought (a stack of your own on top): only the bought ones count,
	-- for the income as for the cost
	if qty > b.units then
		income = floor((income or 0) * b.units / qty)
		qty = b.units
	end
	local cost = b.cost / b.units * qty
	local held = b.ts and max(time() - b.ts, 0) or nil
	b.units, b.cost = b.units - qty, max(b.cost - cost, 0)
	if b.units <= 0 then db.bought[itemID] = nil end
	for _, t in ipairs({ session, db.total, Day(), Item(itemID) }) do
		Add(t, "sold", income)
		Add(t, "soldCost", cost)
	end
	Add(Day(), "sales", 1)
	DayItem(Day(), itemID, (income or 0) - cost, 1)
	local it = Item(itemID)
	Add(it, "soldUnits", qty)
	if held then
		Add(it, "heldSec", held * qty)
		Add(it, "heldUnits", qty)
	end
end

-- Units of a Snipe purchase that can still be posted: bought, less those in auctions already up (Sales.lua, o.snipe).
function ns.SnipeToPost(itemID)
	local b = db and db.bought and db.bought[itemID]
	local n = b and b.units or 0
	for _, o in ipairs(n > 0 and db.open or {}) do if o.id == itemID then n = n - (o.snipe or 0) end end
	return max(n, 0)
end

-- An auction of yours sold: the units of it that Snipe had bought (o.snipe) as a sale of Snipe, after the cut.
-- Returns those units and what they had cost.
function ns.SnipeSold(o, qty, unit)
	local b = db and db.bought and db.bought[o.id]
	local n = min(o.snipe or 0, qty or 1, b and b.units or 0)
	if n <= 0 or not (unit and unit > 0) then return 0, 0 end
	local cost = b.cost / b.units * n
	o.snipe = o.snipe - n
	ns.RecordSale(o.id, n, floor(unit * n * (ns.AH_CUT or 0.95) + 0.5))
	return n, cost
end

-- An auction of yours ran out or was cancelled: its deposit is lost, and the share of the Snipe units still in it
-- comes off the Snipe profit. A sold unit got its deposit back (Sales.lua takes it out of o.snipe). o.of = the units
-- posted; older posts have it only as o.qty. Returns that share.
function ns.RecordSnipeDeposit(o)
	local b = db and db.bought and db.bought[o.id]
	local n = min(o.snipe or 0, b and b.units or 0)
	if n <= 0 or not (o.deposit and o.deposit > 0) then return 0 end
	local lost = floor(o.deposit * n / max(o.of or o.qty or n, n) + 0.5)
	o.snipe = nil -- once
	local day = Day()
	for _, t in ipairs({ session, db.total, day, Item(o.id) }) do Add(t, "deposits", lost) end
	DayItem(day, o.id, -lost, 0)
	Changed()
	return lost
end

-- One Snipe purchase was disenchanted: it moves to the books of disenchanting, on the day it was bought. value: what the
-- materials bring, an estimate and so never a profit of Snipe.
function ns.SnipeToDe(itemID, value)
	local b = db and db.bought and db.bought[itemID]
	if not b or b.units <= 0 then return false end
	local cost, vendor = b.cost / b.units, SellPrice(itemID) or 0
	local bought = b.ts and db.days and db.days[date("%Y-%m-%d", b.ts)] or nil
	local day = bought or Day()
	b.units, b.cost = b.units - 1, max(b.cost - cost, 0)
	if b.units <= 0 then db.bought[itemID] = nil end
	for _, t in ipairs({ db.total, day, Item(itemID) }) do
		t.spent = max((t.spent or 0) - cost, 0)
		t.value = max((t.value or 0) - vendor, 0)
		t.buys = max((t.buys or 0) - 1, 0)
	end
	db.detotal = db.detotal or { buys = 0, spent = 0 }
	for t, k in pairs({ [db.detotal] = { "buys", "spent" }, [day] = { "deBuys", "deSpent" } }) do
		Add(t, k[1], 1)
		Add(t, k[2], cost)
	end
	Add(day, "deValue", value or 0)
	Changed()
	return true
end

-- A Market Flips sale, read from the auction mail (Sales.lua): qty units of itemID sold at unit
-- copper each. Into the Market Flips totals (#96, 5a): what it brought after the 5% cut and what
-- those units cost. Only units bought as flips count; a stack of your own on top does not.
function ns.RecordFlipSale(itemID, qty, unit)
	local f = db and db.flipBought and db.flipBought[itemID]
	if not (f and f.units > 0 and qty and qty > 0 and unit and unit > 0) then return end
	qty = min(qty, f.units)
	if ns.Targets then ns.Targets.Consume(itemID, qty, "flip") end
	local income = floor(unit * qty * (ns.AH_CUT or 0.95) + 0.5)
	local cost = floor(f.cost / f.units * qty + 0.5)
	local value = floor((f.value or 0) / f.units * qty + 0.5)
	f.units, f.cost, f.value = f.units - qty, max(f.cost - cost, 0), max((f.value or 0) - value, 0)
	if f.units <= 0 then db.flipBought[itemID] = nil end
	db.fliptotal = db.fliptotal or { buys = 0, spent = 0, value = 0 }
	Add(db.fliptotal, "sold", income)
	Add(db.fliptotal, "soldCost", cost)
	Add(db.fliptotal, "soldUnits", qty)
	local day = Day() -- per day for the statistics page (#119)
	Add(day, "fSold", income)
	Add(day, "fCost", cost)
	Add(day, "fSales", 1)
	DayItem(day, itemID, income - cost, 1, true)
	if ns.Log then ns.Log("flip sold %s x%d at %d: %d after cut, cost %d", tostring(itemID), qty, unit, income, cost) end
	Changed()
end

-- The deposit of a Market Flips post that expired: lost, so it comes off the flip profit.
-- (A sale returns its deposit with the money.)
function ns.RecordFlipDeposit(itemID, deposit)
	if not (db and itemID and deposit and deposit > 0) then return end
	if not (db.flipBought and db.flipBought[itemID]) then return end
	db.fliptotal = db.fliptotal or { buys = 0, spent = 0, value = 0 }
	Add(db.fliptotal, "deposits", deposit)
	local day = Day()
	Add(day, "fDep", deposit)
	DayItem(day, itemID, -deposit, 0, true)
	Changed()
end

-- Materials bought for crafting (CraftPlan.lua), for the balance on the statistics page.
function ns.RecordCraftBuy(cost)
	if not (db and cost and cost > 0) then return end
	db.crafttotal = db.crafttotal or {}
	Add(db.crafttotal, "spent", cost)
	local day = Day()
	Add(day, "cBuys", 1)
	Add(day, "cSpent", cost)
	Changed()
end

-- Crafted goods sold at auction: income after the cut, cost = what their materials cost.
function ns.RecordCraftSale(itemID, income, cost)
	if not db then return end
	db.crafttotal = db.crafttotal or {}
	Add(db.crafttotal, "sold", income)
	Add(db.crafttotal, "soldCost", cost)
	local day = Day()
	Add(day, "cSold", income)
	Add(day, "cCost", cost)
	Add(day, "cSales", 1)
	DayItem(day, itemID, income - cost, 1)
	Changed()
end

-- Units still to sell and what a vendor pays for them.
function ns.Unsold()
	local units, value = 0, 0
	if not db then return 0, 0 end
	for itemID, b in pairs(db.bought) do
		units = units + b.units
		value = value + (SellPrice(itemID) or 0) * b.units
	end
	return units, value
end

-- Today's purchases: how many and what they bring over their price (vendor value minus
-- price), visible the moment they are bought, before anything is sold.
function ns.TodayGain()
	local d = db and db.days and db.days[date("%Y-%m-%d")] or {}
	return d.buys or 0, max((d.value or 0) - (d.spent or 0), 0), d
end

-- The ledger line for the window: today's result. The session and all-time lines are in
-- its tooltip (ns.LedgerTooltip).
function ns.LedgerLine()
	local buys, gain = ns.TodayGain()
	local _, unsold = ns.Unsold()
	if buys == 0 then
		return unsold > 0 and L["Today: no purchases yet, %s still to sell"]:format(Money(unsold))
			or L["Today: no purchases yet"]
	end
	return L["Today: +%s from %d buys, %s still to sell"]:format(Money(gain), buys, Money(unsold))
end

-- What Snipe earned in one of the ledger's tables (session, day, total): sales minus their cost and the lost deposits.
local function Profit(t) return (t.sold or 0) - (t.soldCost or 0) - (t.deposits or 0) end
ns.LedgerProfit = Profit

function ns.SessionLine()
	local _, unsold = ns.Unsold()
	local profit = Profit(session)
	local hours = max((time() - session.start) / 3600, 0.25)
	return L["Session: %d buys, spent %s, sold %s, profit %s (%s per hour), still to sell %s"]:format(session.buys,
		Money(session.spent), Money(session.sold), Money(profit), Money(profit / hours), Money(unsold))
end

function ns.TotalLine()
	if not (db and db.total) then return "" end
	local t = db.total
	local _, unsold = ns.Unsold()
	local line = L["Total: %d buys, spent %s, sold %s, profit %s, still to sell %s"]:format(t.buys or 0,
		Money(t.spent or 0), Money(t.sold or 0), Money(Profit(t)), Money(unsold))
	local de = db.detotal
	if de then
		line = line .. " | " .. L["Disenchant: %d buys, spent %s"]:format(de.buys or 0, Money(de.spent or 0))
	end
	local fl = db.fliptotal
	if fl then
		if (fl.sold or 0) > 0 or (fl.deposits or 0) > 0 then
			line = line .. " | " .. L["Market Flips: %d buys, spent %s, sold %s, profit %s"]:format(fl.buys or 0,
				Money(fl.spent or 0), Money(fl.sold or 0), Money((fl.sold or 0) - (fl.soldCost or 0) - (fl.deposits or 0)))
		else
			line = line .. " | " .. L["Market Flips: %d buys, spent %s"]:format(fl.buys or 0, Money(fl.spent or 0))
		end
	end
	local wl = db.wishtotal
	if wl then
		line = line .. " | " .. L["Watchlist: %d buys, spent %s"]:format(wl.buys or 0, Money(wl.spent or 0))
	end
	return line
end


-- Gold for a text people paste elsewhere (Discord, chat): no colour codes, no copper.
local function PlainGold(copper)
	copper = floor(copper or 0)
	local sign = copper < 0 and "-" or ""
	copper = math.abs(copper)
	local g, s = floor(copper / 10000), floor(copper % 10000 / 100)
	if g >= 100 then return ("%s%d%s"):format(sign, g, ns.GOLD) end
	if g > 0 then return ("%s%d%s %d%s"):format(sign, g, ns.GOLD, s, ns.SILVER) end
	return ("%s%d%s"):format(sign, s, ns.SILVER)
end
ns.PlainGold = PlainGold

-- A short text with today's and all-time results, to copy and share.
function ns.ShareText()
	if not db then return "" end
	local buys, gain, d = ns.TodayGain()
	local t = db.total or {}
	local _, unsold = ns.Unsold()
	local lines = {}
	if buys > 0 then
		lines[#lines + 1] = L["VendorFloor today: +%s from %d buys, %s still to sell."]:format(PlainGold(gain), buys,
			PlainGold(unsold))
	elseif (d.sold or 0) > 0 then
		lines[#lines + 1] = L["VendorFloor today: profit %s from sales."]:format(PlainGold(Profit(d)))
	else
		lines[#lines + 1] = L["VendorFloor: no purchases today yet."]
	end
	if (t.buys or 0) > 0 then
		lines[#lines + 1] = L["All time: %d buys, profit %s."]:format(t.buys or 0, PlainGold(Profit(t)))
	end
	lines[#lines + 1] = L["Free addon for WoW Forever: curseforge.com/wow/addons/vendorfloor"]
	return table.concat(lines, " ")
end

-- Read-only view of the ledger for other addons (LevelTrail reads it if installed).
-- Amounts in copper; days maps "YYYY-MM-DD" to { buys, spent, sold, soldCost }.
function VendorFloor_Ledger()
	if not db or not db.total then return nil end
	local t = db.total
	local units, unsold = ns.Unsold()
	local days = {}
	for k, d in pairs(db.days or {}) do
		days[k] = { buys = d.buys or 0, spent = d.spent or 0, sold = d.sold or 0, soldCost = floor(d.soldCost or 0) }
	end
	return { version = 1, buys = t.buys or 0, spent = t.spent or 0, sold = t.sold or 0,
		soldCost = floor(t.soldCost or 0), profit = floor((t.sold or 0) - (t.soldCost or 0)),
		unsoldUnits = units, unsoldValue = unsold, days = days }
end

function ns.ForgetPurchases()
	if db and db.bought then wipe(db.bought) end
	Changed()
end

---------------------------------------------------------------------------
-- Mail: take the bought items out of the auction house mail
---------------------------------------------------------------------------

local ATTACHMENTS = type(ATTACHMENTS_MAX_RECEIVE) == "number" and ATTACHMENTS_MAX_RECEIVE or 16

local function FreeSlots()
	local free = 0
	for _, bag in ipairs(BAGS) do
		local n, family = C_Container.GetContainerNumFreeSlots(bag)
		if (family or 0) == 0 then
			free = free + (n or 0)
		end
	end
	return free
end

ns.FreeSlots = FreeSlots

-- A purchase taken out of the mail by the mailbox window (Mailbox.lua).
function ns.MailTaken(itemID, count)
	ns.mailGot = (ns.mailGot or 0) + count -- for the steps at a merchant (DayBar.lua)
	local waiting = db and db.debought and db.debought[itemID]
	if not waiting then return end
	db.debought[itemID] = waiting > count and waiting - count or nil
end

-- Is this mail an auction house purchase? Reject C.O.D., empty mails, and non-buyer invoices.
-- Returns true and the attachment count (when available) so callers can stop scanning empty slots early.
local function IsPurchase(index)
	local attachCount
	if GetInboxHeaderInfo then
		local _, _, _, _, _, codAmount, _, hasItem = GetInboxHeaderInfo(index)
		if (codAmount or 0) > 0 then return false end
		if not hasItem or hasItem <= 0 then return false end
		attachCount = hasItem
	end
	if GetInboxInvoiceInfo then
		local invoiceType = GetInboxInvoiceInfo(index)
		if invoiceType ~= "buyer" then return false end
	end
	return true, attachCount
end

-- Items to collect from the mail: bought for the vendor tab, or for disenchanting.
local function Collectable(itemID)
	return db.bought[itemID] ~= nil or (db.debought and (db.debought[itemID] or 0) > 0)
end

-- The next attachment holding an item VendorFloor bought: mail index, attachment index.
local function NextMailItem(startIdx, stopIdx)
	if not db or not GetInboxNumItems then return nil end
	local num = GetInboxNumItems()
	local from = startIdx and min(startIdx, num) or num
	local to = stopIdx or 1
	for i = from, to, -1 do
		local ok, attachCount = IsPurchase(i)
		if ok then
			local seen = 0
			for a = 1, ATTACHMENTS do
				local _, itemID = GetInboxItem(i, a)
				if itemID then
					if Collectable(itemID) then return i, a end
					seen = seen + 1
					if attachCount and seen >= attachCount then break end
				end
			end
		end
	end
	return nil
end

local function MailCount()
	local n = 0
	if not db or not GetInboxNumItems then return 0 end
	for i = 1, GetInboxNumItems() do
		local ok, attachCount = IsPurchase(i)
		if ok then
			local seen = 0
			for a = 1, ATTACHMENTS do
				local _, itemID, _, count = GetInboxItem(i, a)
				if itemID then
					if Collectable(itemID) then n = n + (count or 1) end
					seen = seen + 1
					if attachCount and seen >= attachCount then break end
				end
			end
		end
	end
	return n
end

local driver = CreateFrame("Frame")
driver:Hide()

local mailButton, collecting, taken, nextTake, pendingTake, stalls, scanIdx, scanNum = nil, false, 0, 0, nil, 0, nil, nil

-- Units of one item left in the purchase mails. A take is confirmed by this total, not by the
-- mail index: new mail arriving while collecting shifts every index, and a check at the old index
-- then counted a take that never happened (the item lost its "bought" mark and stayed in the mail).
local function MailUnits(itemID)
	local n = 0
	if not GetInboxNumItems then return 0 end
	for i = 1, GetInboxNumItems() do
		local ok, attachCount = IsPurchase(i)
		if ok then
			local seen = 0
			for a = 1, ATTACHMENTS do
				local _, id, _, count = GetInboxItem(i, a)
				if id then
					if id == itemID then n = n + (count or 1) end
					seen = seen + 1
					if attachCount and seen >= attachCount then break end
				end
			end
		end
	end
	return n
end

local function ConfirmPendingTake()
	if not pendingTake then return true end
	local numMails = GetInboxNumItems and GetInboxNumItems() or 0
	local id = pendingTake.itemID
	local cnt = pendingTake.count or 1
	if MailUnits(id) > pendingTake.before - cnt then return false end
	if db and id and db.debought and db.debought[id] then
		local left = db.debought[id] - cnt
		db.debought[id] = left > 0 and left or nil
	end
	taken = taken + cnt
	ns.mailGot = (ns.mailGot or 0) + cnt
	if numMails < pendingTake.numMails then
		scanIdx, scanNum = pendingTake.i - 1, numMails
	else
		scanIdx, scanNum = pendingTake.i, numMails
	end
	local sentAt = pendingTake.sentAt or 0
	pendingTake, stalls = nil, 0
	nextTake = sentAt + TAKE_PACE
	return true
end

local function StopCollecting(msg)
	collecting, pendingTake, stalls, scanIdx, scanNum = false, nil, 0, nil, nil
	pcall(driver.UnregisterAllEvents, driver)
	driver:Hide()
	if msg then Print(msg) end
	if ns.UpdateTradeButtons then ns.UpdateTradeButtons() end
end

local function StepCollect()
	if not collecting then
		driver:Hide()
		return
	end
	local now = GetTime()
	if now < nextTake then return end
	if pendingTake then
		if not ConfirmPendingTake() then
			stalls = stalls + 1
			if stalls >= 3 then
				StopCollecting(L["Bags full. Collected %d items."]:format(taken))
				return
			end
			if stalls == 2 and FreeSlots() > 0 then
				-- look the item up again instead of taking at the old index, which may hold
				-- another attachment by now
				pendingTake, scanIdx, scanNum = nil, nil, nil
				nextTake = now
			else
				nextTake = now + TAKE_TIMEOUT
				return
			end
		end
		if now < nextTake then return end
	end
	if FreeSlots() == 0 then
		StopCollecting(L["Bags full. Collected %d items."]:format(taken))
		return
	end
	local numMails = GetInboxNumItems and GetInboxNumItems() or 0
	local startAt = (scanIdx and scanNum and numMails <= scanNum) and min(scanIdx, numMails) or numMails
	local i, a = NextMailItem(startAt, 1)
	if not (i and a) and startAt < numMails then
		-- New mail arrived and shifted indices up while collecting: sweep the remaining tail once.
		i, a = NextMailItem(numMails, startAt + 1)
	end
	if not (i and a) then
		StopCollecting(L["Collected %d items."]:format(taken))
		return
	end
	scanIdx, scanNum = i, numMails
	local _, itemID, _, count = GetInboxItem(i, a)
	pendingTake = { numMails = numMails, i = i, a = a, itemID = itemID, count = count or 1, sentAt = now,
		before = MailUnits(itemID) }
	nextTake = now + TAKE_TIMEOUT
	TakeInboxItem(i, a)
end

driver:SetScript("OnUpdate", StepCollect)
driver:SetScript("OnEvent", function(_, event, _, msg)
	if not collecting then return end
	if event == "MAIL_SUCCESS" then
		if pendingTake then ConfirmPendingTake() end
	elseif event == "UI_ERROR_MESSAGE" and pendingTake then
		if issecretvalue and issecretvalue(msg) then return end
		if ERR_INV_FULL and msg == ERR_INV_FULL then
			StopCollecting(L["Bags full. Collected %d items."]:format(taken))
		end
	end
end)

local function StartCollecting()
	if collecting then return end
	collecting, taken, nextTake, pendingTake, stalls, scanIdx, scanNum = true, 0, 0, nil, 0, nil, nil
	pcall(driver.RegisterEvent, driver, "MAIL_SUCCESS")
	pcall(driver.RegisterEvent, driver, "UI_ERROR_MESSAGE")
	driver:Show()
	if ns.UpdateTradeButtons then ns.UpdateTradeButtons() end
	StepCollect()
end

---------------------------------------------------------------------------
-- Merchant: sell the bought items, at most as many as were bought
---------------------------------------------------------------------------

local function ContainerItem(bag, slot)
	local info = C_Container.GetContainerItemInfo(bag, slot)
	if info then return info.itemID, info.stackCount or 1, info.isLocked end
	return nil
end

-- One you bought to sell in the auction house, though its item ID is also on the list for the merchant (Targets.lua).
local function Kept(bag, slot, itemID)
	if not ns.Paid then return false end
	local info = C_Container.GetContainerItemInfo(bag, slot)
	return ns.Paid.Keeps(itemID, info and info.hyperlink)
end

-- The better way of a purchase in this slot (Better.lua), or nil.
local function BetterWay(bag, slot)
	return ns.Better and ns.Better.Slot(C_Container.GetContainerItemInfo(bag, slot), nil, bag, slot) or nil
end

local function NumSlots(bag)
	return C_Container.GetContainerNumSlots(bag) or 0
end

local function UseItem(bag, slot)
	return C_Container.UseContainerItem(bag, slot)
end

-- Units in the bags that may be sold: a stack only when it is not bigger than what
-- VendorFloor bought of that item, so items of your own stay. What brings clearly more elsewhere stays too; kept: a
-- list to fill with it, { id, link, icon, way (Better.lua), n }, the most gold first.
local function SellableUnits(kept)
	local left, n = {}, 0
	if not db then return 0 end
	for itemID, b in pairs(db.bought) do left[itemID] = b.units end
	for _, bag in ipairs(BAGS) do
		for slot = 1, NumSlots(bag) do
			local itemID, count, locked = ContainerItem(bag, slot)
			if itemID and left[itemID] and not locked and count <= left[itemID] and (SellPrice(itemID) or 0) > 0
				and not Kept(bag, slot, itemID) then
				left[itemID] = left[itemID] - count
				local way = BetterWay(bag, slot)
				if not way then n = n + count elseif kept then
					local info = C_Container.GetContainerItemInfo(bag, slot)
					local key = itemID .. (info.hyperlink or "")
					local e = kept[key]
					if not e then
						e = { id = itemID, link = info.hyperlink, icon = info.iconFileID, way = way, n = 0 }
						kept[key], kept[#kept + 1] = e, e
					end
					e.n = e.n + count
				end
			end
		end
	end
	if kept then table.sort(kept, function(a, b) return a.way.more * a.n > b.way.more * b.n end) end
	return n
end

ns.SellableUnits = SellableUnits

-- Sales are counted from the bags, not from the button: whatever sells a bought item at a
-- merchant (this button, a junk seller addon, a right-click) lowers its count in the bags.
-- The counts are kept up to date outside the merchant, so a sale right when the merchant
-- opens is counted as well.
local bagCounts, merchantOpen = nil, false
local visitSold = 0 -- bought units sold at this merchant
-- Items handed to the merchant (right-click or dropped on the merchant window): only their
-- count going down is a sale. Splitting, destroying or moving items is not.
local handed = {}
local cursorItem
if C_Container and hooksecurefunc then
	if C_Container.UseContainerItem then
		hooksecurefunc(C_Container, "UseContainerItem", function(bag, slot)
			if not merchantOpen then return end
			local info = C_Container.GetContainerItemInfo(bag, slot)
			if info and info.itemID then handed[info.itemID] = GetTime() + 5 end
		end)
	end
	if C_Container.PickupContainerItem then
		hooksecurefunc(C_Container, "PickupContainerItem", function(bag, slot)
			local info = merchantOpen and C_Container.GetContainerItemInfo(bag, slot)
			cursorItem = info and info.itemID or nil
		end)
	end
end
if hooksecurefunc and PickupMerchantItem then
	hooksecurefunc("PickupMerchantItem", function()
		if merchantOpen and cursorItem then handed[cursorItem] = GetTime() + 5 end
		cursorItem = nil
	end)
end

-- The merchant refused an item handed to it: remember it, so it is never a vendor find again (#56).
-- Only when it is clear which item that was: "Sell purchases" and junk seller addons hand
-- several items over in the same frame, and the error does not name the item.
local function MerchantRefused()
	if not db then return end
	local t, id, latest, ties = GetTime(), nil, 0, 0
	for itemID, exp in pairs(handed) do
		if exp >= t then
			if exp > latest then
				id, latest, ties = itemID, exp, 1
			elseif exp == latest then
				ties = ties + 1
			end
		end
	end
	if not id or ties ~= 1 or (db.noVendor and db.noVendor[id]) then return end
	db.noVendor = db.noVendor or {}
	db.noVendor[id] = true
	handed[id] = nil
	if ns.CommNoVendor then ns.CommNoVendor(id) end
	for _, d in pairs(ns.deals) do
		if d.id == id and (d.mode or "vendor") == "vendor" then ns.RemoveDeal(d, true) end
	end
	if ns.SaveFinds then ns.SaveFinds() end
	local link = select(2, GetItemInfo(id)) or ("item:" .. id)
	Print(L["%s cannot be sold to merchants. VendorFloor no longer lists it as a vendor find."]:format(link))
	if ns.Refresh then ns.Refresh() end
end

local function CountBought()
	local c = {}
	if not (db and next(db.bought)) then return c end
	for _, bag in ipairs(BAGS) do
		for slot = 1, NumSlots(bag) do
			local itemID, count = ContainerItem(bag, slot)
			if itemID and db.bought[itemID] then c[itemID] = (c[itemID] or 0) + (count or 1) end
		end
	end
	return c
end

-- Purchases of the Buy side sold to the merchant leave their books; bought back, they return (Targets.lua).
local paidBags, paidGone = nil, {}
local function TrackPaid(t)
	local P = ns.Paid
	local went = {} -- [item ID] = units: not a sale of what Snipe bought
	if not (merchantOpen and paidBags and P) then return went end
	local now = {}
	for _, bag in ipairs(BAGS) do
		for slot = 1, NumSlots(bag) do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			local name = info and ns.LinkName(info.hyperlink)
			local key = info and info.itemID and ns.HistoryKey and ns.HistoryKey(info.itemID, name)
			if key and (paidBags[key] or paidGone[key]) then now[key] = (now[key] or 0) + (info.stackCount or 1) end
		end
	end
	for key, before in pairs(paidBags) do
		local gone, id = before - (now[key] or 0), tonumber(tostring(key):match("^%d+"))
		if gone > 0 and handed[id] and handed[id] >= t then
			local out, old = P.Out(key, gone), paidGone[key]
			if out and id then went[id] = (went[id] or 0) + out.units end
			if out and old then P.Join(old, out) elseif out then paidGone[key] = out end
		end
	end
	for key, old in pairs(paidGone) do
		local more = (now[key] or 0) - (paidBags[key] or 0)
		if more > 0 then P.Back(key, old, more) end
		if old.units <= 0 then paidGone[key] = nil end
	end
	paidBags = now
	return went
end

-- The merchant closes: nothing can be bought back into the books any more.
local function BookPaid()
	for key, old in pairs(paidGone) do ns.Paid.Book(key, old, SellPrice(tonumber(tostring(key):match("^%d+")))) end
	paidBags, paidGone = nil, {}
end

local function TrackBags()
	local now = CountBought()
	local t = GetTime()
	local went = TrackPaid(t)
	if merchantOpen and bagCounts then
		local sold = false
		for itemID, before in pairs(bagCounts) do
			local gone = before - (now[itemID] or 0) - (went[itemID] or 0)
			local exp = handed[itemID]
			local price = gone > 0 and exp and exp >= t and SellPrice(itemID)
			if price and price > 0 then
				ns.RecordSale(itemID, gone, price * gone)
				visitSold = visitSold + gone
				sold = true
				if not (db and db.bought and db.bought[itemID]) then
					now[itemID] = nil
				end
			end
		end
		if sold and ns.OnLedgerChanged then ns.OnLedgerChanged() end
	end
	for itemID, exp in pairs(handed) do
		if exp < t then handed[itemID] = nil end
	end
	bagCounts = now
end

local function Sell()
	if not db then return end
	local stacks, units, income, profit = 0, 0, 0, 0
	local left = {}
	for itemID, b in pairs(db.bought) do left[itemID] = b.units end
	for _, bag in ipairs(BAGS) do
		for slot = 1, NumSlots(bag) do
			if stacks >= MAX_SELL then break end
			local itemID, count, locked = ContainerItem(bag, slot)
			local price = itemID and SellPrice(itemID)
			if itemID and left[itemID] and not locked and count <= left[itemID] and price and price > 0
				and not Kept(bag, slot, itemID) then
				left[itemID] = left[itemID] - count
				if not BetterWay(bag, slot) then
					UseItem(bag, slot)
					local bought = db.bought[itemID]
					profit = profit + price * count - (bought and bought.units > 0 and bought.cost / bought.units * count or 0)
					stacks, units, income = stacks + 1, units + count, income + price * count
				end
			end
		end
	end
	if stacks == 0 then
		Print(L["Nothing to sell."])
	else
		Print(L["Sold %d items for %s (profit %s)."]:format(units, Money(income), Money(profit)))
	end
	Changed()
end

---------------------------------------------------------------------------
-- Buttons on the mail and merchant windows
---------------------------------------------------------------------------

local sellButton

local function MakeButton(parent, onClick, tooltip, label)
	local b = ns.FlatButton and ns.FlatButton(parent, 170, 24, "primary") or CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(170, 24)
	b:SetText(label)
	-- MERCHANT_SHOW and MAIL_SHOW fire before their window is visible: refresh once it is
	parent:HookScript("OnShow", function() if ns.UpdateTradeButtons then ns.UpdateTradeButtons() end end)
	b:SetPoint("TOPLEFT", parent, "TOPRIGHT", 4, -30)
	b:SetScript("OnClick", onClick)
	b:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine("VendorFloor")
		GameTooltip:AddLine(tooltip, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	b:HookScript("OnLeave", function(self)
		if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
	end)
	return ns.GoldButton(b)
end

function ns.UpdateTradeButtons()
	if mailButton and mailButton:IsShown() then
		if collecting then
			mailButton:SetEnabled(false)
		else
			local n = MailCount()
			mailButton:SetText(L["Collect purchases (%d)"]:format(n))
			mailButton:SetEnabled(n > 0)
		end
	end
	if sellButton and merchantOpen then
		local kept = {}
		local units = SellableUnits(kept)
		sellButton:Update(units, visitSold, kept)
	end
end

-- The steps of the day at an open merchant, with the button that sells (DayBar.lua), unless it is switched off in the settings. Sales are
-- counted from the bags (TrackBags), so they reach the ledger without the button as well.
local function ShowSellButton()
	local show = merchantOpen and db.sellButton ~= false
	if show and not sellButton and MerchantFrame and ns.DayBar then
		sellButton = ns.DayBar.Merchant(MerchantFrame, Sell)
		-- MERCHANT_SHOW fires before the window is visible: look again once it is
		MerchantFrame:HookScript("OnShow", function() ns.UpdateTradeButtons() end)
	end
	if sellButton then
		sellButton.on = show
		if not show then sellButton:Hide() end
	end
end

-- Settings: the button appears or disappears at once, also while a merchant is open.
function ns.SetSellButton(on)
	if not db then return end
	db.sellButton = on and true or false
	ShowSellButton()
	ns.UpdateTradeButtons()
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "MAIL_SHOW", "MAIL_INBOX_UPDATE", "MAIL_CLOSED", "MERCHANT_SHOW", "MERCHANT_CLOSED",
	"BAG_UPDATE_DELAYED", "PLAYER_ENTERING_WORLD", "UI_ERROR_MESSAGE" }) do
	pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event, _, msg)
	if not db then return end
	if event == "UI_ERROR_MESSAGE" then
		if merchantOpen and msg ~= nil and not (issecretvalue and issecretvalue(msg))
			and ERR_VENDOR_NOT_INTERESTED and msg == ERR_VENDOR_NOT_INTERESTED then
			MerchantRefused()
		end
		return
	elseif event == "MAIL_SHOW" then
		if not mailButton and MailFrame then
			mailButton = MakeButton(MailFrame, StartCollecting,
				L["VendorFloor takes the items it bought out of the auction house mail."], L["Collect purchases (%d)"]:format(0))
		end
		-- the mailbox window has its own (Mailbox.lua)
		if mailButton then mailButton:SetShown(not (ns.MailboxOn and ns.MailboxOn())) end
	elseif event == "MAIL_INBOX_UPDATE" then
		ns.mailWaiting = MailCount()
		if collecting then
			if pendingTake then ConfirmPendingTake() end
			return
		end
	elseif event == "MAIL_CLOSED" then
		if collecting then StopCollecting() end
		if mailButton then mailButton:Hide() end
	elseif event == "BAG_UPDATE_DELAYED" then
		-- sales are only counted at a merchant: no bag scan on every loot elsewhere
		if merchantOpen then TrackBags() end
	elseif event == "MERCHANT_SHOW" then
		-- the bags as they are when the merchant opens are the starting point for sales
		bagCounts = CountBought()
		paidBags, paidGone = ns.Paid and ns.Paid.InBags() or nil, {}
		merchantOpen, visitSold = true, 0
		ShowSellButton()
	elseif event == "MERCHANT_CLOSED" then
		TrackBags()
		BookPaid()
		wipe(handed)
		cursorItem = nil
		merchantOpen = false
		if sellButton then sellButton:Hide() end
	end
	ns.UpdateTradeButtons()
end)

-- For automated tests; unused in the game.
ns.tradeTest = {
	IsPurchase = IsPurchase, FreeSlots = FreeSlots, MailCount = MailCount, NextMailItem = NextMailItem,
	StartCollecting = StartCollecting, StepCollect = StepCollect, ConfirmPendingTake = ConfirmPendingTake,
	SellButton = function() return sellButton end,
	IsCollecting = function() return collecting end, Taken = function() return taken end,
}
