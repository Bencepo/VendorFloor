-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Sell tab (#96): what you hold to post on the auction house, and the lowest price that
-- brings back what it cost (the break-even). Below it an item is held, not dumped.

local _, ns = ...
local GetItemInfo = ns.GetItemInfo
local select = select
local ceil, floor, max = math.ceil, math.floor, math.max
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
-- The durations follow WoW Forever (2, 8 or 24 h, #96). A choice saved while they read 12, 24 or
-- 48 h (the same index 1, 2, 3) moves once to the nearest one: 12 h to 8 h, 24 h and 48 h to 24 h.
local OLD_DURATION = { 2, 3, 3 }
ns.ShareDB(function(value)
	db = value
	if type(db) ~= "table" or db.sellDurations == "forever" then return end
	if db.sellDuration then db.sellDuration = OLD_DURATION[db.sellDuration] or 3 end
	db.sellDurations = "forever"
end)

local AH_CUT = ns.AH_CUT or 0.95 -- what a sale brings after the 5% cut

-- A Market Flips purchase still to sell: units, the price paid per unit and the market value
-- per unit when it was bought (before the cut). nil when VendorFloor bought none of it as a flip.
function ns.FlipHolding(id)
	local f = db and db.flipBought and db.flipBought[id]
	if not (f and (f.units or 0) > 0) then return nil end
	return f.units, floor((f.cost or 0) / f.units + 0.5), floor((f.value or 0) / f.units / AH_CUT + 0.5)
end

-- What a vendor pays for one unit; 0 when the merchant refused it (#56).
local function VendorPrice(id)
	local sell = select(11, GetItemInfo(id)) or 0
	if sell > 0 and ns.NoVendor and ns.NoVendor(id, true) then return 0 end
	return sell
end

-- The lowest unit price at which posting `units` of the item loses nothing: after the cut it
-- brings back the deposit and, for a flip purchase, the price paid, otherwise what a vendor
-- pays (no point posting what the vendor takes for more). Returns the price and its basis:
-- "flip", "craft" or "vendor". key, held: the item's history key and the units in the bags: what you
-- paid for them on the Buy side counts, averaged with the rest (Targets.lua ns.Paid, Ben, Dec 28).
-- Third: that average cost of a unit, fourth: what the units bought there cost each, nil without any.
function ns.BreakEven(id, deposit, units, key, held)
	units = max(floor(units or 1), 1)
	local flips, paid = ns.FlipHolding(id)
	local unit, basis = paid, "flip"
	if not unit and ns.Targets then
		-- crafts started from the crafting tab: their reagent cost per product (Targets.lua)
		local target, _, kind, cost = ns.Targets.Get(id)
		if target and kind == "craft" and (cost or 0) > 0 then unit, basis = cost, "craft" end
	end
	if not unit then unit, basis = VendorPrice(id), "vendor" end
	held = max(held or units, units)
	local bought, cost = 0, 0
	if key and ns.Paid then bought, cost = ns.Paid.Of(key, held) end
	if bought > 0 then
		local rest = flips or held - bought
		unit, basis = (unit * rest + cost) / (rest + bought), "flip"
		paid = flips and unit or cost / bought
	end
	local need = unit * units + max(deposit or 0, 0)
	if need <= 0 then return 0, basis end
	return ceil(need / units / AH_CUT - 1e-6), basis, unit, paid and floor(paid + 0.5) or nil
end

-- Held, not posted: the price is below the floor (the break-even, or higher: #87).
function ns.SellHold(price, floorPrice)
	return (price or 0) < (floorPrice or 0)
end

---------------------------------------------------------------------------
-- The Sell tab: every item in the bags the auction house takes, flip purchases first
---------------------------------------------------------------------------

local AH = C_AuctionHouse
local ipairs, pcall, tonumber, type, wipe = ipairs, pcall, tonumber, type, wipe
local min, tsort = math.min, table.sort
local L = ns.L or setmetatable({}, { __index = function(_, key) return key end })
local Money = ns.Money or tostring

local COPPER = 1              -- WoW Forever takes copper prices per unit (round 14: Ben's posts at 19c sold)
local DURATIONS = { 2, 8, 24 } -- hours of the post durations 1, 2, 3 on WoW Forever (#96)
local SEARCH_WAIT = 8         -- seconds without an answer to a search: given up
local POST_WAIT = 10          -- seconds without a confirmed post: the button is free again
local FLOOR_SHARE = 0.8       -- default floor: at least 80% of the market value (#87)
local NEAR_SHARE = 0.25       -- without your own sales: a quarter of the units listed near the low sell a day (#87)
local FLIP_ICON = "|TInterface\\AddOns\\VendorFloor\\Libs\\BencepoUI\\art\\flame:14:14|t "

-- rows: the items shown; search: the item searched for its current low; posting: the post
-- sent and not confirmed yet; lows: current lows found per row key this session
-- handled: row keys skipped this session ("Skip · vendor it", round 21; "Hold · next", round 22):
-- Post next passes them by
local sell = { rows = {}, lows = {}, sel = nil, search = nil, posting = nil, handled = {} }
local todoAt, todoDirty, todoCount = nil, true, 0 -- for ns.SellTodo
ns.sell = sell

local function Secret(v) return issecretvalue and issecretvalue(v) end
local function Num(v) if type(v) == "number" and not Secret(v) then return v end end

-- Settings of the Sell tab, with their defaults.
-- Default 2 h (Ben, Dec 25): the lowest deposit, and VendorFloor posts to sell quickly.
-- Gear has a duration of its own (Ben, Dec 28). 2 h by default as well (Ben, the same day): 23 of 28 sales with a
-- known time came within the first hour, and the newest of the lowest sells first. What does not sell is
-- ended by M.GiveUp, not by a longer post.
-- id: the item to post; without one the duration of everything that is no gear.
function ns.SellDuration(id)
	if id and ns.IsGearInstant and ns.IsGearInstant(id) then
		return ns.GearDuration()
	end
	return min(max(floor(tonumber(db and db.sellDuration) or 1), 1), 3)
end
function ns.GearDuration() return min(max(floor(tonumber(db and db.gearDuration) or 1), 1), 3) end
-- The undercut (#119, WoW Forever: the newest auction at the lowest price sells first, so a post
-- matches the current low): "off" (the default), "step" (one copper) or a percent from 1 to 10.
-- The old setting (sellUndercut) is not read: 2.0 is unreleased, so it starts off again.
function ns.SellUndercut()
	local v = db and db.sellUnder
	if v == "step" then return "step" end
	v = tonumber(v)
	if v and v >= 1 then return min(floor(v), 10) end
	return "off"
end
function ns.SellFlipCap() return min(max(floor(tonumber(db and db.sellFlipCap) or 10), 0), 50) end
function ns.SellHours(duration) return DURATIONS[duration or ns.SellDuration()] end
function ns.SellPostNext() return not (db and db.sellPostNext == false) end

-- Whole copper: down for a price that has to stay below another, up for a floor. Until round 14
-- every price was rounded to whole silver and nothing went below 1 silver: Malachite and Scorpid
-- Stinger (market 15-20 copper) were proposed at 1 silver, where nobody buys them.
local function Coin(price, up)
	if up then return ceil(price / COPPER) * COPPER end
	return floor(price / COPPER) * COPPER
end

-- The price at the current low: the low itself (matched), or with an undercut set, one copper or
-- that percent below it.
function ns.PriceAtLow(low)
	local under = ns.SellUndercut()
	if under == "off" then return max(Coin(low), COPPER) end
	local price = under == "step" and low - 1 or floor(low * (100 - under) / 100)
	price = Coin(price)
	if price >= low then price = Coin(low) - COPPER end
	return max(price, COPPER)
end

-- The least to ask for something of yours that ran out unsold while others still list it at low (Ben, Dec 28:
-- "not too deep, only undercut the current price by a fixed value or a percentage, else we pull the market
-- price down"): your undercut setting, and 5 % below the low while that is off.
local UNSOLD_LEAD = 5
function ns.LeastUnder(low)
	if ns.SellUndercut() ~= "off" then return ns.PriceAtLow(low) end
	return max(Coin(floor(low * (100 - UNSOLD_LEAD) / 100)), COPPER)
end

---------------------------------------------------------------------------
-- The market value behind a proposal (round 14, Ben: Malachite was proposed at 1 silver while it
-- sits at the vendor price on the auction house and never sells higher)
-- * robust value: the median of the daily lows of the last 14 days, days below half of that median
--   left out; without daily lows the usual price.
-- * plausible low: the cheapest listing at or above half the robust value; cheaper ones are
--   outliers (a single troll or mistake listing) and are ignored, never matched.
-- * vendor level: a price up to 10 % above the vendor price, or below the break-even on the vendor
--   price (cut and deposit), gains nothing at the auction house: "Vendor it".
-- * proof: your own sales above that level (at least 5 sold, two thirds of your ended auctions)
--   allow the auction house at your last sale price.
-- * slow: under a fifth of your ended auctions found a buyer: vendor it as well.
---------------------------------------------------------------------------
-- The robust value, the plausible low and the vendor level are ns.Robust (Prices.lua, round 17:
-- shared with the craft product value); M keeps the Sell side's own numbers and the old names.
local R = ns.Robust
local M = { DAYS = R.DAYS, OUTLIER = R.OUTLIER, VENDOR_SHARE = R.VENDOR_SHARE, PROOF_SALES = 5, PROOF_RATE = 2 / 3, SLOW_RATE = 0.2 }
ns.SellMarket = M
M.TRIES = 5 -- (2 before Jan 2: tries 5 to 10 still sold 16 %, 381 posts) so many of yours ran out since the last sale before M.GiveUp weighs the deposits still to come
M.SOLD_NEAR, M.SOLD_DAYS = 0.9, 14 -- a price this near your own last sale is not held for the market value
M.FLOOR_DAYS = 3 -- the market value holds an item back only when it rests on daily lows of this many days
M.NEW_RATIO = 3 -- gear nobody offers and nothing compares with: at least this many times the vendor price
M.NEW_RATIOS = { [3] = 5, [4] = 10, [5] = 10 } -- blue and epic gear: more than green
M.Robust, M.PlausibleLow, M.VendorLimit = R.Value, R.Plausible, R.VendorLimit
-- a low is looked at as a fantasy price only from this many times the vendor price on (gear; by quality)
M.SUSPECT = { [3] = 20, [4] = 40, [5] = 40 }
M.SUSPECT_LOW = 8

-- The middle one of the similar items' prices as a share of their vendor prices (the lower one of two).
function M.MidRatio(refs)
	local all = {}
	for i, r in ipairs(refs) do all[i] = r.value / r.vendor end
	tsort(all)
	return all[ceil(#all / 2)]
end

-- Is the current low a fantasy price (Ben, Dec 27: "Rageclaw Cloak of the Beast" was proposed at 25g 25s
-- because the only other auction asked that; paid 55s)? Over 4 times what the item is worth by the best
-- reference there is: what a purchase was counted with, else for gear the median of similar items, a
-- search group, or what gear of its class and quality usually fetches. Never when you sold one at about
-- that price yourself, and a blue or epic item with its own daily lows goes by those (R.TooHigh).
-- Second: that worth. Also used for a craft's product (Craft.lua).
function M.Fantasy(row, low, basis, robust, days, from)
	if not low then return false end
	local h = row.name and ns.SellHistory and ns.SellHistory(ns.OwnKey(row))
	local sold = h and h.price or not row.variant and ns.SoldPrice and ns.SoldPrice(row.id) or nil
	if sold and low <= sold * 2 then return false end
	if basis then return low > basis * R.HIGH, basis end
	local groups, vendor = ns.Groups, VendorPrice(row.id)
	local classID = groups and vendor > 0 and groups.IsGear(row.id)
	if not classID then return false end
	local quality = groups.Quality(row.id) or 0
	if low < vendor * (M.SUSPECT[quality] or M.SUSPECT_LOW) then return false end
	if quality >= 3 and robust and from == "lows" and days >= R.HIGH_DAYS then return false end
	local ratio
	local _, refs = groups.Similar(row)
	if refs then
		ratio = M.MidRatio(refs)
	else
		_, ratio = groups.For(row.id, row.name, row.link)
		ratio = ratio or max(groups.TypicalRatio(classID, quality) or 0, M.NEW_RATIOS[quality] or M.NEW_RATIO)
	end
	return low > vendor * ratio * R.HIGH, Coin(vendor * ratio)
end

-- Your last sale price when your own sales prove buyers above limit, else nil.
-- h: the history of a suffix variant (Sales.lua); the counts per item ID mix all its suffixes.
function M.Proof(id, limit, h)
	if h then
		local fresh = h.price and time() - (h.lastSold or 0) < 3 * 86400
		return fresh and h.price > limit and h.rate and h.rate >= M.PROOF_RATE and h.sold >= M.PROOF_SALES and h.price or nil
	end
	local e = db and db.sales and db.sales[id]
	local price = ns.SoldPrice and ns.SoldPrice(id)
	local rate = ns.SellRate and ns.SellRate(id)
	if e and price and price > limit and rate and rate >= M.PROOF_RATE and (e.firstN or 0) >= M.PROOF_SALES then
		return price
	end
end

-- The share of your ended auctions that sold when it is under a fifth (no buyers), else nil.
function M.Slow(id)
	local rate = ns.SellRate and ns.SellRate(id)
	if rate and rate < M.SLOW_RATE then return rate end
end

-- The price key of the concrete item: its own item key. A random-suffix variant without one has no
-- price (never the plain item's, never another suffix's).
local function PriceKey(row)
	-- a variant whose key names no suffix shares its stored prices with every other variant
	if row.variant and row.itemKey and (row.itemKey.itemSuffix or 0) == 0 then return "-" end
	if row.itemKey and ns.DealKey then return ns.DealKey(row.itemKey) end
	if row.variant then return "-" end
	return ns.PlainKey and ns.PlainKey(row.id)
end

-- The market value of an item that is no flip purchase: Market Flips' market value, else the
-- usual price. nil without either.
local function MarketValueOf(row)
	local pk = PriceKey(row)
	if not pk then return nil end
	local st = ns.FlipStats and ns.FlipStats(pk, true)
	if st and st.marketValue then return st.marketValue end
	return ns.MarketValue and (ns.MarketValue(pk)) or nil
end

-- How many units of a row sell a day (#87): your own sales (#98, from 3 days of history), else a
-- quarter of what other players list near the low (from this session's search). nil: not known.
local function PerDay(row)
	local own = ns.SoldPerDay and ns.SoldPerDay(row.id)
	if own then return own, "yours" end
	local s = sell.lows[row.key]
	if s and s.near then return s.near * NEAR_SHARE, "market" end
	return nil
end

-- The current low of a row: from its search this session, else the last scanned low (old = true).
-- Third result: the search (its list of listings).
local function LowOf(row)
	local s = sell.lows[row.key]
	if s then return s.low, false, s end
	local pk = PriceKey(row)
	local low = pk and ns.LowValue and ns.LowValue(pk)
	if low then return low, true end
	return nil
end

-- The "no offers" ratio of a piece of gear: what items of its class and quality usually fetch, at
-- least the ratio of its quality.
local function NewRatio(id, classID)
	local quality = ns.Groups.Quality(id)
	return max(ns.Groups.TypicalRatio(classID, quality) or 0, M.NEW_RATIOS[quality] or M.NEW_RATIO)
end

-- Gear with no listing of its own that would otherwise go to the vendor (or be dragged there): the
-- median of the similar items when that is above the vendor level, else the "no offers" price.
local function Unlisted(row, p, vendor, least)
	local _, refs, step = ns.Groups.Similar(row)
	p.vendor, p.ahPrice, p.below, p.vendorPrice = nil, nil, nil, vendor
	if refs then
		local price = Coin(vendor * M.MidRatio(refs))
		if price > least then
			p.price, p.rule, p.refs, p.step = price, "similar", refs, step
			return
		end
	end
	local typical = NewRatio(row.id, ns.Groups.IsGear(row.id))
	p.price, p.rule, p.newRatio = max(Coin(vendor * typical), p.breakEven), "new", typical
end

-- Nobody else (or only a fantasy price) lists the item: its price from data (Ben, Dec 28, "Master's Vest of the
-- Channeler": the cheapest quarter of the similar ones put it at the break-even, 4g 66s, with the only other
-- one at 25g). Ben's 434 ended auctions: gear at 1.3 times the vendor price sold in 16 %, at 3 to 5 times in 20 %;
-- without a competitor the cheap price wins nothing. So: halfway (geometric) between what similar items ask
-- (their median) and what gear of its class and quality really brought you; never under the cheap quarter.
function M.Alone(row, ratio, refs)
	local G = ns.Groups
	local asked = M.MidRatio(refs)
	local sold = G.TypicalRatio and G.TypicalRatio(G.IsGear(row.id), G.Quality and G.Quality(row.id))
	if not (asked and sold and sold > 0) then return ratio end
	local both = math.sqrt(asked * sold)
	if both <= ratio then return ratio end
	return both, asked, sold
end

-- Nobody else lists it and yours ran out: never above the lowest price that did, and M.STEP less after every
-- M.STEP_TRIES tries at it, until it sells (then it starts anew). Never without a margin: M.MARGIN of what you paid is left after the cut and the deposit; one
-- that ran out below that already stays there. least: the break-even, the vendor level, your own floor.
-- Ben, Dec 29; his gear without a competitor, tried again: at the same price 12 of 115 sold, 5 to 20 % lower 7 of 50,
-- over 20 % lower 10 of 24.
-- 15 % after every try since Jan 1 (25 % before), 10 % after every third since Jan 2: without a competitor a cut did not
-- clearly help (odds x 1.09, 0.65 to 1.81, 451 posts); simulated on his posts about 12s more a piece.
-- M.SUNK_STEP: after three days, still after each try (M.Fell).
M.STEP, M.STEP_TRIES, M.SUNK_STEP, M.MARGIN = 0.10, 3, 0.15, 0.1

-- The price test (Ben, Jan 2; /vf pricetest, off for everybody else): of what was bought to sell again and ran out
-- M.STEP_TRIES times with nobody else listing it, odd item IDs keep their price, even ones go down by M.STEP. The
-- journal (Sales.lua) keeps it behind the rule: "similar+hold", "similar+step".
function M.Arm(row, p)
	if not (db and db.priceTest) or p.basis ~= "flip" then return nil end
	return row.id % 2 == 1 and "hold" or "step"
end

-- Both halves since the test began: { ended, sold, net } (after the cut, less the deposits of those that ran out).
function M.TestResult()
	local by = { hold = { 0, 0, 0 }, step = { 0, 0, 0 } }
	for _, text in ipairs(db and db.priceTest and type(db.sellLog) == "table" and db.sellLog or {}) do
		local kind, price, posted, arm, dur, vendor = tostring(text):match("^(%a+);%d+;(%d+);%d+;(%d+);[^;]*;%a*%+(%a+);(%d+);(%d+);")
		local t = arm and kind ~= "cancelled" and tonumber(posted) >= db.priceTest and by[arm]
		if t then
			t[1] = t[1] + 1
			if kind == "sold" then
				t[2], t[3] = t[2] + 1, t[3] + floor(tonumber(price) * AH_CUT)
			else
				t[3] = t[3] - floor(tonumber(vendor) * 0.05 * ns.SellHours(tonumber(dur)) / 2 + 0.5)
			end
		end
	end
	return by
end

-- A piece bought for a group, and the only ones listed ask far more than it was counted with (Ben, Jan 1). Of 164 posts
-- above 1.5 times that price 6 sold, of those up to 1.2 times about one in five: a lone high price is no market. Then
-- M.TOP_ASK times the counted price, never below the break-even. Not near a price yours sold at.
M.TOP, M.TOP_ASK = 1.5, 1.2
function M.Topped(row, p)
	if row.commodity or not row.name or not p.price or p.vendor or not ns.GroupBook then return end
	if not (ns.Paid and ns.Paid.Find(row.id, row.name)) then return end
	local target = ns.GroupBook.Target(row.id, row.name)
	if not target or p.price <= target * M.TOP then return end
	local sold = p.history and p.history.price
	if sold and p.price <= sold * M.TOP_ASK then return end
	local ask = max(Coin(floor(target * M.TOP_ASK)), p.breakEven)
	if ask < p.price then p.topped, p.counted, p.price = p.price, target, ask end
end
function M.Descend(row, p, h, least)
	-- an auction left out as unrealistic asks more, it does not make yours the only one (Ben, Dec 30, "Tracker's Gloves
	-- of the Beast": 66s next to one at 2g 48s): the small steps of ns.ResalePrice then
	if row.commodity or p.ignored or p.tooHigh or not (h and h.lowest) then return nil end
	local paid = p.basis ~= "vendor" and p.cost or 0
	local margin = min(Coin(ceil(p.breakEven + paid * M.MARGIN / AH_CUT), true), h.lowest)
	local cut = (h.atLowest or 0) >= M.STEP_TRIES
	if (h.fails or 0) >= M.STEP_TRIES then p.arm = M.Arm(row, p) end
	if p.arm == "hold" then cut = false end
	return max(cut and Coin(floor(h.lowest * (1 - M.STEP))) or h.lowest, margin, least), cut
end

-- The least a purchase is offered at while nobody competes: the break-even, the deposits until it sells (from
-- the hours your gear takes, GroupLearn.lua, at most 6 posts) and the minimum profit of Buy > Groups.
function M.Worthwhile(row, p)
	local G, extra = ns.Groups, 0
	if not G or row.commodity then return p.breakEven end
	if G.Learn and G.Learn.Of then
		local hours = G.Learn.Of(row.id, row.name)
		local posts = min(max(ceil(hours / ns.SellHours(ns.SellDuration(row.id))), 1), 6)
		extra = (p.deposit or 0) * (posts - 1)
	end
	if G.MinProfit then extra = extra + G.MinProfit((G.For(row.id, row.name, row.link))) end
	if extra <= 0 then return p.breakEven end
	local least = Coin(ceil(p.breakEven + extra / AH_CUT), true)
	-- still clearly below the fantasy price of the other one
	return max(min(least, p.tooHigh and Coin(floor(p.tooHigh * 0.9)) or least), p.breakEven)
end

-- Yours sold lately at about this price: the 80 % floor does not hold it back (Ben, Dec 29, "Defender Cloak of
-- Intellect": two sold at 10s 93c, held at 10s 38c).
function M.SoldNear(p)
	local h = p.history
	return h and p.price and h.price and time() - (h.lastSold or 0) < M.SOLD_DAYS * 86400 and p.price >= h.price * M.SOLD_NEAR
end

-- What disenchanting one brings (after the cut), 0 for a character who cannot.
function M.Disenchant(row)
	if row.commodity or not (ns.DisenchantValue and ns.KnowsDisenchant and ns.KnowsDisenchant()) then return 0 end
	return floor(ns.DisenchantValue(row.link or row.id) or 0)
end

-- Give it up for what a merchant or disenchanting brings, whichever is more (Ben, Dec 29). Not with a price or
-- a floor of your own. What you paid plays no part: it is spent either way.
-- "de": disenchanting brings at least what a sale leaves after the cut.
-- "odds": yours ran out M.TRIES times since the last sale, and the deposits until a sale (the hours yours take,
-- GroupLearn.lua) cost more than a sale brings over giving it up. Copies wait for each other: of n the average
-- one pays (n + 1) / 2 times as many deposits ("Hacking Cleaver of the Bear": 3 held, 18 ran out, none sold;
-- "Formidable Shoulder Pads of the Bandit": held below the price paid, 88c over the merchant's 96s a sale).
function M.GiveUp(row, p, vendor, held)
	if row.commodity or not p.price or p.vendor or p.rule == "yours" or p.floorBy == "yours" then return end
	local de = M.Disenchant(row)
	local out, net = max(de, vendor), floor(p.price * AH_CUT)
	if out <= 0 then return end
	local why = de > vendor and de >= net and "de" or nil
	local learn = ns.Groups and ns.Groups.Learn
	if not why and p.history and (p.history.fails or 0) >= M.TRIES and learn and learn.Of then
		local posts = max(learn.Of(row.id, row.name) / ns.SellHours(ns.SellDuration(row.id)), 1)
		local cost = floor((p.deposit or 0) * (posts * (max(held, 1) + 1) / 2 - 1) + 0.5)
		if cost >= net - out then why, p.odds, p.oddsFails = "odds", cost, p.history.fails end
	end
	if not why then return end
	p.deOut = de > vendor and de or nil
	p.vendor, p.ahPrice, p.vendorPrice, p.was = why, p.price, vendor, p.rule
	p.price, p.rule = out, why
	p.lowered, p.lead, p.raised, p.worked, p.other, p.learnt, p.below = nil, nil, nil, nil, nil, nil, nil
end

-- Bought for a group and not tried once since: posted at what it was counted with before a merchant or disenchanting
-- gets it (Ben, Jan 2, "Wanderer's Leggings of Agility": counted at 3g 79s, bought at the merchant's price, and the
-- merchant was the answer because one cheap listing stood there). One try costs a deposit.
function M.First(row, p, vendor)
	if not p.vendor or row.commodity or p.basis ~= "flip" or not (row.name and ns.GroupBook and ns.Paid and ns.Paid.Find(row.id, row.name)) then return end
	local counted = ns.GroupBook.Target(row.id, row.name)
	local _, last = M.Bought(row, 1)
	if not (counted and last) then return end
	for _, x in ipairs(p.history and p.history.log or {}) do
		if (x[1] == "expired" or x[5]) and (x[4] or 0) >= last then return end
	end
	local ask = max(Coin(counted), p.breakEven)
	if floor(ask * AH_CUT) - (p.deposit or 0) <= max(vendor, p.deOut or 0) then return end
	p.price, p.rule, p.first = ask, "counted", true
	p.vendor, p.deOut, p.ahPrice, p.odds, p.oddsFails, p.was = nil, nil, nil, nil, nil, nil
	p.floor, p.floorBy = p.breakEven, "breakeven"
end

-- The last word on giving up something you paid for (Ben, Dec 29: "that must never happen", the turban above).
-- Whatever said merchant or disenchant: when that loses more than M.LOSS of the price paid, it stands only
-- when yours ran out M.PROOFS times, and what giving it up brings still wins against the BEST value known for it (its
-- usual price, not one cheap listing of the moment), the deposits until a sale included.
-- Otherwise it goes on: posted where that pays, else held.
M.LOSS, M.PROOFS = 0.1, 3
function M.Keep(p, vendor)
	if not (p.vendor and p.cost) or p.rule == "yours" or p.basis == "vendor" then return end
	local out = max(p.deOut or 0, vendor)
	local paid = p.cost
	local net = floor(max(p.ahPrice or 0, p.robust or 0) * AH_CUT)
	if paid - out <= paid * M.LOSS then return end
	local fails = p.history and p.history.fails or 0
	if fails >= M.PROOFS and out + (p.odds or 0) >= net then return end
	p.kept = paid - out
	local ask = p.ahPrice or p.low or p.robust or 0
	-- nobody else lists it: tried at the break-even at least
	if not p.low and not p.ignored then ask = max(ask, p.breakEven) end
	p.rule = p.was or p.low and "low" or ask == p.breakEven and "new" or p.vendor ~= "slow" and p.vendor ~= "de" and p.vendor ~= "odds" and p.vendor or "market"
	p.newRatio = p.rule == "new" and vendor > 0 and ask / vendor or p.newRatio
	p.price, p.vendor, p.deOut, p.ahPrice, p.odds, p.oddsFails = max(ask, COPPER), nil, nil, nil, nil, nil
	if (p.floor or 0) < p.breakEven then p.floor, p.floorBy = p.breakEven, "breakeven" end
end

-- The deposits lost so far, for the tooltip. They ended the posting from Dec 28 on once they reached the profit; not any
-- more (Ben, Jan 1): they are gone either way. Whether another try pays is M.GiveUp's question (gear) and that of the
-- slow sellers (ns.SellRate).
function M.Fees(p, key, held)
	local lost, posts = 0, 0
	if ns.FeesLost then lost, posts = ns.FeesLost(key, held) end
	p.fees, p.feePosts = lost > 0 and lost or nil, posts
end

-- The price a row is posted at and the rule that set it (#96):
-- flips: their market value at purchase, at most the cap above the current low; with the low
-- above the market value at the low. Other items: at the current low (below it only with an
-- undercut set), the market value when nothing is listed. Your own price comes first. Below the break-even: held.
-- The floor (#87): your own floor for the item, else the higher of the break-even and 80% of the
-- market value. How much one post takes: commodities post what sells during the duration (at
-- least 1, at most what is in the bags); the rest waits. Without a sales speed: everything.
-- Returns a table: price, rule, low, lowOld, mv, breakEven, basis, floor, floorBy, hold, units,
-- post, perDay, perDayFrom, deposit, postDeposit, paid.
-- sunk, unfloored: the second look of M.Fell (what you paid does not count; the 80 % floor does not hold it).
local function Plan(row, sunk, unfloored)
	local p = row.plan or {}
	row.plan = p
	wipe(p)
	local units = row.commodity and row.count or 1
	-- the deposit of the duration the Sell tab posts with (round 18, Ben: the vendor decision was
	-- weighed against a 24 h deposit): the game's after a search, until then the same estimate
	local deposit = row.deposit
	if deposit and row.depositDur and row.depositDur ~= ns.SellDuration(row.id) then deposit = nil end -- the duration was changed
	if not deposit then
		local one = ns.UnitDeposit and ns.UnitDeposit(row.id, ns.SellDuration(row.id))
		deposit = one and floor(one * units + 0.5) or 0
	end
	p.units, p.deposit = units, deposit
	-- the average of all you hold, in the bags and up already (Ben, Dec 28: two of one item went up at two
	-- prices): with the first one posted, the second was counted with its own purchase alone
	local up, upCount
	if ns.OwnUp then up, upCount = ns.OwnUp(row) end
	if sunk then
		p.breakEven, p.basis = ceil((VendorPrice(row.id) * units + max(p.deposit, 0)) / units / AH_CUT - 1e-6), "vendor"
	else
		p.breakEven, p.basis, p.cost, p.paid = ns.BreakEven(row.id, p.deposit, units, ns.OwnKey(row), (row.count or 1) + (upCount or 0))
	end
	p.breakEven, p.up = Coin(p.breakEven, true), upCount
	p.perDay, p.perDayFrom = PerDay(row)
	-- everything goes up (round 8, Ben: with many of an item only a few were posted): a commodity in
	-- one auction of the whole quantity, other items one auction per click until none is left
	p.post = units
	p.copies = row.count or 1
	p.postDeposit = units > 0 and floor(p.deposit * p.post / units + 0.5) or p.deposit
	local flipMV = not sunk and select(3, ns.FlipHolding(row.id)) or nil
	local low, old, search = LowOf(row)
	-- the robust value and the plausible low (round 14): an outlier low is shown, never matched
	p.mv = flipMV or MarketValueOf(row)
	local value, src
	local _
	value, src, p.ignored, p.robust, p.robustDays, p.robustFrom, _, p.tooHigh = ns.RobustPrice(row.id, {
		pk = PriceKey(row), low = low or false, list = search and search.list, fallback = not flipMV and p.mv or nil })
	low = src == "listing" and value or nil
	-- a remembered target (below) is as good a reference as a flip's market value
	local basis = flipMV or not sunk and ns.Targets and (ns.Targets.Get(row.id)) or nil
	if low and M.Fantasy(row, low, basis, p.robust, p.robustDays, p.robustFrom) then p.tooHigh, low = low, nil end
	if p.tooHigh then
		old = nil
		-- the same auction, seen for days, is no market value either
		if p.robust and p.robust * R.HIGH > p.tooHigh then p.robust, p.mv = nil, flipMV end
	end
	p.low, p.lowOld = low, old
	local histKey = ns.SellHistory and row.name and ns.OwnKey(row) or nil
	p.history = histKey and ns.SellHistory(histKey) or nil
	local ownKey = db and db.sellPrices and ns.OwnKey(row)
	local own = ownKey and db.sellPrices[ownKey]
	if flipMV then
		if not low then
			p.price, p.rule = Coin(flipMV), "market"
		elseif low > flipMV then
			p.price, p.rule = ns.PriceAtLow(low), "low"
		else
			local cap = Coin(floor(low * (100 + ns.SellFlipCap()) / 100))
			if flipMV > cap then p.price, p.rule = cap, "cap" else p.price, p.rule = Coin(flipMV), "market" end
		end
	else
		if low then
			p.price, p.rule = ns.PriceAtLow(low), "low"
		elseif p.robust then
			p.price, p.rule = Coin(p.robust), "market"
		end
	end
	-- a remembered target (Targets.lua, Ben, Dec 24): the sale price a flip purchase or a craft was
	-- counted with. Proposed as it is, never below the break-even; a current low above it is matched.
	-- A low below it is matched further down while it pays; one that does not is only shown (p.below).
	local target, tUnits, tKind = nil, nil, nil
	if ns.Targets and not sunk then target, tUnits, tKind = ns.Targets.Get(row.id) end
	if target then
		target = max(Coin(target, true), p.breakEven)
		p.target, p.targetUnits, p.targetKind = target, tUnits, tKind
		if low and low > target then
			p.price, p.rule = max(ns.PriceAtLow(low), target), "low"
		else
			p.price, p.rule = target, "target"
			if low and low < target then p.below = low end
		end
	end
	-- the vendor level (round 14, Ben: many items sit on the auction house at the vendor price and
	-- never sell higher): no auction house price above it without proof from your own sales
	local vendor = VendorPrice(row.id)
	if not flipMV and not target and vendor > 0 then
		local limit = M.VendorLimit(vendor, p.basis == "vendor" and p.breakEven or nil)
		p.vendorPrice, p.vendorLimit = vendor, limit
		-- your sales are counted per item ID, all suffixes together: they say nothing about one suffix
		local slow = not row.variant and M.Slow(row.id) or nil
		p.slow = slow
		if slow or (p.price and p.price <= limit)
			or (p.robust and p.robust <= limit) then
			local proof = not slow and (not row.variant and M.Proof(row.id, limit) or row.variant and p.history and M.Proof(row.id, limit, p.history))
			if proof then
				p.price, p.rule = Coin(proof), "sold"
			else
				p.vendor, p.ahPrice = slow and "slow" or "market", p.price
				p.price, p.rule = vendor, "vendor"
			end
		end
	elseif vendor <= 0 then
		p.slow = M.Slow(row.id)
	end
	-- without a current low of the item itself (live, else the last scan's) nobody competes: similar
	-- items price it (Groups.lua G.Similar, the search widening step by step), else a search group.
	-- Gear with neither gets a "no offers" price; the vendor only when the references are at the
	-- vendor level, or your own sales say it does not sell
	-- rarely sold gear stays with the vendor only when similar items would have priced it
	local slowGear = p.slow and p.rule == "vendor" and ns.Groups and ns.Groups.IsGear(row.id)
	local ownLeads = not p.low and row.itemKey and ns.Groups and ns.Groups.OwnValue and select(3, ns.Groups.OwnValue(row.id, row.itemKey, row.name))
	if vendor > 0 and ns.Groups and not p.low and not (ownLeads and p.rule == "market") and p.rule ~= "sold" and (slowGear or not (p.slow and p.rule == "vendor")) then
		local ratio, refs, step
		if not flipMV and not target then ratio, refs, step = ns.Groups.Similar(row) end
		-- a widened search (other suffixes, step 3 and 4) is no proof for the vendor: its low quarter at
		-- the vendor level gives way to the typical reference, else there is nothing to compare with
		local limit = M.VendorLimit(vendor, p.basis == "vendor" and p.breakEven or nil)
		if ratio and step >= 3 and Coin(vendor * ratio) <= limit then
			ratio = M.MidRatio(refs)
			if Coin(vendor * ratio) <= limit then ratio, refs, step = nil, nil, nil end
		end
		local group, groupRatio
		if not ratio and not slowGear then group, groupRatio = ns.Groups.For(row.id, row.name, row.link) end
		local price, rule
		if ratio then
			p.refs, p.step = refs, step
			ratio, p.asked, p.sold = M.Alone(row, ratio, refs)
			price, rule = Coin(vendor * ratio), "similar"
		elseif group then
			p.group, p.groupRatio = group.name, groupRatio
			price, rule = Coin(ns.Groups.Price(row.id, vendor, groupRatio, ns.Groups.Rivals(ns.Groups.comps[group], row.id, row.name, row.itemKey and row.itemKey.itemLevel))), "group"
		end
		if price then
			p.vendorPrice = vendor
			p.price, p.rule, p.vendor, p.below, p.ahPrice = price, rule, nil, nil, nil
			if not flipMV and not target and price <= M.VendorLimit(vendor, p.basis == "vendor" and p.breakEven or nil) then
				p.price, p.rule, p.vendor, p.ahPrice = vendor, "vendor", rule, price
			end
		elseif not flipMV and not target and (not p.price or p.rule == "vendor") then
			local classID = ns.Groups.IsGear(row.id)
			-- rarely sold, but similar items were not even found: not a reason for the vendor
			if classID then
				local typical = NewRatio(row.id, classID)
				p.vendorPrice, p.newRatio = vendor, typical
				p.price, p.rule, p.vendor, p.below, p.ahPrice = max(Coin(vendor * typical), p.breakEven), "new", nil, nil, nil
			end
		end
	end
	-- a price worked out without a listing of the item itself: how fast yours of this kind sell is part of
	-- it (GroupLearn.lua, Ben, Dec 28); never down to the vendor level or the break-even
	local function Learnt()
		p.learnt = nil
		if flipMV or target or p.low or p.vendor or not p.price then return end
		if not (p.rule == "similar" or p.rule == "group" or p.rule == "new" or p.rule == "market") then return end
		local f = ns.Groups and ns.Groups.Learn and ns.Groups.Learn.Factor(row.id, row.name) or 1
		local least = p.breakEven
		if vendor > 0 then least = max(least, Coin(M.VendorLimit(vendor, p.basis == "vendor" and p.breakEven or nil), true)) end
		local price = f < 1 and max(Coin(p.price * f), min(least, p.price)) or f > 1 and Coin(p.price * f) or p.price
		if price ~= p.price then p.price, p.learnt = price, f end
	end
	Learnt()
	-- suffix gear: a cheaper substitute on offer caps the price (buyers take it instead); not for a
	-- purchase with its own target
	local what = vendor > 0 and ns.Groups and ns.Groups.Describes(row)
	if what and not flipMV and not target and p.price and p.rule ~= "vendor" then
		-- a substitute lowers a price, never to the vendor level: there is nothing to win against one
		-- that does not pay itself (G.Cap leaves those out), and without a listing of your own item
		-- one that low does not price it at all (Ben, Dec 26: "Sage's Robe of the Eagle")
		local cap, ref, refs = ns.Groups.Cap(what, true)
		local least = max(Coin(M.VendorLimit(vendor, p.basis == "vendor" and p.breakEven or nil), true), p.breakEven)
		if cap then p.sub, p.subCount = ref, refs end
		cap = cap and Coin(cap)
		if cap and cap < p.price then
			if cap >= least or p.low or p.ignored then
				if max(cap, least) < p.price then
					p.price, p.rule, p.vendor, p.ahPrice = max(cap, least), "substitute", nil, nil
					p.vendorPrice = vendor
				end
			else
				Unlisted(row, p, vendor, least)
				Learnt()
			end
		end
	end
	-- the item's own live low that pays wins over everything worked out from other data (Ben, Dec 26:
	-- "Acrobatic Staff of the Beast" said "vendor" at 1g 50s with a break-even of 89s 39c, a cheaper
	-- similar item having capped it): no similar, substitute, market or slow verdict then. Nor a craft's
	-- target (Ben, Dec 28: "Moonsight Rifle" stayed at 1g 20s over a low of 1g 19s 99c). A flip
	-- purchase is posted at it from its break-even on, anything else above the vendor level.
	local live = not p.lowOld and p.low
	-- under FLOOR_DAYS days of daily lows the market value is no evidence (Ben, Dec 26: "Spiked Club of
	-- the Monkey" was held at 24s 10c against a value from 2 days): no floor from it
	local trusted = p.robustFrom == "lows" and (p.robustDays or 0) >= M.FLOOR_DAYS
	local flip = flipMV or tKind == "flip"
	local pays = live and live >= p.breakEven
		and (flip or vendor <= 0 or live > M.VendorLimit(vendor)) and true or false
	-- what other data had decided: a verdict against that low (a flip: any price but it)
	local overruled = pays and (flip or p.rule == "target" or p.rule == "vendor" or p.rule == "substitute" or p.rule == "sold")
	p.liveAbove = pays and not flip or nil
	if overruled then
		p.price, p.rule = max(ns.PriceAtLow(live), p.breakEven), "low"
		p.vendor, p.ahPrice, p.below = nil, nil, nil
	end
	local ownFloor = db and db.sellFloors and db.sellFloors[row.id]
	-- yours ran out unsold at that price (Sales.lua): a step below it, never under the break-even, the
	-- vendor level or your own floor, and just under the current low when others ask more (ns.LeastUnder)
	local function Lower()
		if not (p.price and not p.vendor and p.history) then return end
		local least = max(p.breakEven, ownFloor or 0)
		if vendor > 0 and not flip then
			least = max(least, Coin(M.VendorLimit(vendor, p.basis == "vendor" and p.breakEven or nil), true))
		end
		local lead = p.low and p.low > 0 and min(ns.LeastUnder(p.low), p.price) or 0
		-- a lone high price is none to stay close to: yours ran out far below it (M.Topped)
		if p.topped then lead = 0 end
		local h = p.history ---@type any
		p.lead = lead > least and h.limit and h.limit < lead and lead or nil
		-- nobody else lists it: its own steps, down to a margin (M.Descend); the small steps of ns.ResalePrice only
		-- for a day in the auction house without a sale
		local ask, cut
		if not p.low then ask, cut = M.Descend(row, p, h, least) end
		if not ask or h.stale then
			local price, unsold = ns.ResalePrice(p.price, histKey, max(least, lead))
			if unsold then p.lowered, p.unlowered, p.staleHours, p.price = unsold.failed, p.price, unsold.stale, price end
		end
		if ask and ask < p.price then
			p.unlowered, p.lowered, p.staleHours, p.price, p.stepped = p.unlowered or p.price, h.lowest, nil, ask, cut or nil
		end
	end
	if not own and not ownFloor and not flipMV and not target then M.Topped(row, p) end
	Lower()
	if own then p.suggested, p.price, p.rule, p.vendor, p.lowered = p.price, own, "yours", nil, nil p.lead = nil end
	-- 80 % of the robust value (round 14: the usual price is the median of all listings, Scorpid
	-- Stinger's 34c against a low of 20c held it); a flip keeps its market value at purchase
	-- (a flip: the market value at purchase)
	local base
	if flipMV then base = flipMV elseif trusted then base = p.robust end
	-- bought for a group: what it was counted with is enough (Ben, Jan 1: "Revenant Boots of the Physician", paid 1g,
	-- counted at 2g 89s, was held below 3g 19s)
	local counted = base and not flipMV and p.cost and p.basis ~= "vendor" and ns.GroupBook and row.name and ns.GroupBook.Target(row.id, row.name)
	local share = base and Coin(ceil(min(base, counted or base) * FLOOR_SHARE * min(p.learnt or 1, 1)), true)
	if ownFloor then
		p.floor, p.floorBy = ownFloor, "yours"
	elseif p.lowered or p.topped or p.rule == "new" then
		p.floor, p.floorBy = p.breakEven, "breakeven"
	elseif overruled then
		p.floor, p.floorBy = p.breakEven, "breakeven"
	elseif p.rule == "group" or p.rule == "similar" or p.rule == "substitute" then
		p.floor, p.floorBy = p.breakEven, "breakeven"
		-- below (vendor price + deposit) / 0.95 the vendor pays more (a purchase: it is held)
		if p.price < p.floor and p.basis == "vendor" then p.vendor, p.ahPrice, p.price = p.rule, p.price, vendor end
	elseif target then
		p.floor, p.floorBy = p.breakEven, "breakeven"
	elseif share and share > p.breakEven and not unfloored and not M.SoldNear(p) then
		p.floor, p.floorBy = share, "market"
	else
		p.floor, p.floorBy = p.breakEven, "breakeven"
	end
	-- never the vendor for lack of offers (only your own sales may say that of gear nobody lists)
	-- a low left out as an outlier is no offer either (Ben, Dec 27: "Spiked Chain Slippers of the Defender"
	-- said "vendor" with no current low): it is far below the usual price and soon gone
	if p.vendor and not (p.low or p.slow) and vendor > 0 and ns.Groups and ns.Groups.IsGear(row.id) then
		Unlisted(row, p, vendor, max(Coin(M.VendorLimit(vendor, p.basis == "vendor" and p.breakEven or nil), true), p.breakEven))
		Learnt()
		p.floor, p.floorBy = p.breakEven, "breakeven"
		Lower()
	end
	-- a purchase nobody else lists, worth less than you paid by the prices of others: tried at the break-even
	-- instead of held (Ben, Dec 28, "Master's Vest of the Channeler"). Also after it ran out there (Ben, Dec 29, "Duskwoven Turban of
	-- Shadow Wrath": "below cost" with no other auction): held it never sells. M.GiveUp ends it, or the steps down after three days (M.Fell).
	p.raised = nil
	local open = not p.low and (p.basis == "flip" or p.tooHigh) and not p.lowered
	local worth = open and M.Worthwhile(row, p) or p.breakEven
	if p.price and p.price < worth and p.basis == "flip" and not (p.low or p.ignored or p.vendor or ownFloor)
		and p.rule ~= "yours" then
		p.raised, p.price = p.price, worth
	end
	-- the only listing asks a fantasy price: whoever looks for the item sees that and yours. So it is not held
	-- (Ben, Dec 28, "Cutthroat's Cape of the Channeler": 73s listed, held at a break-even of 18s 22c), but
	-- offered at what it is worth, at the break-even when that is higher; also after it ran out unsold there.
	-- What a vendor would take without a loss still goes to the vendor.
	if p.tooHigh and p.price and not (p.low or ownFloor or flip) and p.rule ~= "yours"
		and (p.vendor and p.basis ~= "vendor" and p.vendor ~= "slow" or not p.vendor and p.price < worth) then
		p.raised = p.raised or p.ahPrice or p.price
		if p.vendor then p.rule = p.vendor ~= "market" and p.vendor or "market" end
		p.price, p.vendor, p.ahPrice = max(p.raised, worth), nil, nil
		p.floor, p.floorBy = p.breakEven, "breakeven"
		if p.raised >= worth then p.raised = nil end
	end
	-- one item, one price: with one of yours up, the next goes up at the same price. Not when that one is
	-- undercut by others or below the break-even: then the old one is to be posted again (p.other names it).
	if up and p.price and not p.vendor and p.rule ~= "yours" and up ~= p.price then
		if up >= p.breakEven and up >= (ownFloor or 0) and not (p.low and p.low < up) then
			p.worked, p.price, p.rule, p.raised, p.lowered = p.price, up, "same", nil, nil
			p.floor, p.floorBy = p.breakEven, "breakeven"
		else
			p.other = up
		end
	end
	M.Fees(p, histKey, (row.count or 1) + (upCount or 0))
	M.GiveUp(row, p, vendor, (row.count or 1) + (upCount or 0))
	-- every vendor verdict: disenchanted when that brings more (Ben, Dec 29)
	if p.vendor and not p.deOut then
		local de = M.Disenchant(row)
		if de > vendor then p.deOut, p.price = de, de end
	end
	M.First(row, p, vendor)
	M.Keep(p, vendor)
	if p.price then
		p.price = max(p.price, COPPER)
		p.hold = p.vendor and true or ns.SellHold(p.price, p.floor)
		p.waits = not p.hold and p.rule ~= "yours" and ns.SellWaits(row) or nil
	end
	return p
end

-- Tied up for too long (Ben, Dec 31: "7 days are too long for tied-up capital, go down to 3"): what you paid is spent,
-- holding does not bring it back. A row held or stuck at its break-even is looked at once more without it:
--   "low":   every day with a listing since you bought it (M.MARKS of them, today's low too) was below what it holds
--            for. The day of the purchase never counts: its lowest price is the one you bought (Ben's data: 47 of 145
--            purchases looked fallen the day after, 16 were).
--   "tries": M.PROOFS of yours ran out since the last sale, and nobody asks less than the break-even.
-- Both only M.TIED days after the purchase. Then it goes up at what the market pays, or the merchant or disenchanting
-- when they bring more. The 80 % floor (also for items of your own) lets go after M.TIED days with a lower low.
-- Never with a price or floor of your own. Still your click, with the loss shown.
M.TIED, M.MARKS, M.LOOK = 3, 2, 7

-- Was the lowest price of each of the last days below limit? since: a time, only later days count.
function M.LowsUnder(pk, limit, since, need, now)
	local days = pk and db and type(db.lowDays) == "table" and db.lowDays[pk]
	if not days then return false end
	local today, n = floor(now / 86400), 0
	local first = max(today - M.LOOK + 1, since and floor(since / 86400) + 1 or 0)
	for d, v in ns.Days.Each(days) do
		if d >= first and d <= today and type(v) == "number" and v > 0 then
			if v >= limit then return false end
			n = n + 1
		end
	end
	return n >= need
end

-- When the units held were bought: the first and the last purchase; nil: not bought to sell again.
function M.Bought(row, held)
	local first, last
	local f = db and db.flipBought and db.flipBought[row.id]
	if f and (f.units or 0) > 0 and f.ts then first, last = f.ts, f.ts end
	local a, b
	if ns.Paid and ns.Paid.When then a, b = ns.Paid.When(ns.OwnKey(row), held) end
	if a then first, last = min(first or a, a), max(last or b, b) end
	return first, last
end

function M.Fell(row, p)
	if not p.price or p.vendor or p.rule == "yours" or p.floorBy == "yours" or p.basis == "craft" then return nil end
	local now = time()
	local first, last = M.Bought(row, (row.count or 1) + (p.up or 0))
	if p.hold and p.floorBy == "market" and p.low then
		return M.LowsUnder(PriceKey(row), p.floor, last, M.TIED, now) and "open" or nil
	end
	if not (first and p.basis == "flip") or now - first < M.TIED * 86400 then return nil end
	if p.low and p.low < p.breakEven then
		local tried = p.history and (p.history.fails or 0) >= M.PROOFS
		return (tried or M.LowsUnder(PriceKey(row), p.breakEven, last, M.MARKS, now)) and "low" or nil
	end
	return p.history and (p.history.fails or 0) >= M.PROOFS and "tries" or nil
end

function ns.SellPlan(row)
	row.pass = sell.pass
	local p = Plan(row)
	local why = M.Fell(row, p)
	if why == "open" then
		local floorWas = p.floor
		p = Plan(row, nil, true)
		p.opened = not p.hold and floorWas or nil
		return p
	elseif not why then
		return p
	end
	local was, breakEven, cost, paid, basis = p.price, p.breakEven, p.cost, p.paid, p.basis
	local held = p.hold
	p = Plan(row, true, true)
	-- step by step: what similar items or a merchant bring is no answer to three tries at the break-even alone
	local vendor, h = VendorPrice(row.id), p.history
	if why == "tries" and p.price and not p.low and h and h.lowest then
		local ask = Coin(floor(h.lowest * (1 - M.SUNK_STEP)))
		if (p.vendor or p.price < ask) and ask > M.VendorLimit(vendor, p.breakEven) and floor(ask * AH_CUT) > max(vendor, M.Disenchant(row)) then
			p.unlowered, p.lowered, p.stepped, p.price, p.rule = was, h.lowest, true, ask, "market"
			p.vendor, p.deOut, p.ahPrice, p.odds, p.oddsFails, p.hold = nil, nil, nil, nil, nil, false
			p.waits = ns.SellWaits(row) or nil
		end
	end
	-- it brought nothing new: as it was
	if not p.price or p.hold and not p.vendor or not p.vendor and not held and p.price >= was then return Plan(row) end
	p.breakEven, p.cost, p.paid, p.basis = breakEven, cost, paid, basis
	local loss = floor((cost or 0) - (p.vendor and p.price or p.price * AH_CUT) + 0.5)
	p.fell, p.loss = why, loss > 0 and loss or nil
	return p
end

-- The plan of a row nothing happened to is kept for a few seconds (only in the game: sell.keep, UI.lua): a post, a search
-- or a bag change concerns one row, not the prices of all 60. Anew at once: the selected row, another low, number, auction
-- of yours up, deposit or setting. The age differs by row, so that they do not all run out in one redraw.
M.PLAN_AGE = 5
local function PlanMark(row)
	local low, n
	if ns.OwnUp then low, n = ns.OwnUp(row) end
	return table.concat({ row.count or 1, row.name or "", row.deposit or -1, low or -1, n or 0, row.flip or 0,
		tostring(db.sellUnder), tostring(db.sellDuration), tostring(db.gearDuration), tostring(db.sellFlipCap), tostring(db.sellOne) }, "|")
end
function ns.SellPlanNow(row)
	local p = row.plan
	if sell.drawing and row.pass == sell.pass and p then return p end
	if not sell.keep then return ns.SellPlan(row) end
	local now, mark = GetTime(), PlanMark(row)
	if p and p.post and row ~= sell.sel and row.planLow == sell.lows[row.key] and row.planMark == mark
		and now - (row.planAt or -99) < M.PLAN_AGE + (row.id % 16) * 0.5 then
		row.pass = sell.pass
		return p
	end
	p = ns.SellPlan(row)
	row.planAt, row.planLow, row.planMark = now, sell.lows[row.key], mark
	return p
end

local RULE_TEXT = {
	market = L["the market value"],
	cap = L["%d%% above the current low (cap)"],
	low = L["the current low"],
	under = L["below the current low (your undercut setting)"],
	yours = L["your price"],
	target = L["your target from the purchase"],
	craftTarget = L["your target from the crafting tab"],
	sold = L["your recent sales"],
	vendor = L["the vendor price"],
	group = L["the search group %s"],
	similar = L["similar items (%d)"],
	substitute = L["a cheaper similar item"],
	new = L["no offers yet"],
	same = L["the same as your auction that is up"],
	fees = L["the deposits lost so far"],
	odds = L["the deposits until a sale"],
	de = L["the disenchant value"],
	counted = L["what you counted on when you bought it"],
}

function ns.SellRuleText(p)
	local text = RULE_TEXT[p.rule]
	if p.rule == "low" and ns.SellUndercut() ~= "off" then text = RULE_TEXT.under end
	if p.rule == "cap" then return text:format(ns.SellFlipCap()) end
	if p.rule == "group" then return text:format(p.group or "?") end
	if p.rule == "similar" then return text:format(p.refs and #p.refs or 0) end
	if p.rule == "target" and p.targetKind == "craft" then return RULE_TEXT.craftTarget end
	return text
end

local STEP_TEXT = { L["same suffix, level ±3"], L["same suffix, level ±5"], L["same stats, level ±5"],
	L["any suffix, level ±5"] }
-- What a price in the list comes from, small under it (Ben, Dec 30, sketch "vf_sell_preisherkunft" B; the short tags
-- "sim", "mkt" and so on explained nothing). nil: the current low, your own price, or no price at all, which says why
-- itself. The second value: it was changed by what your auctions did.
local SOURCE_NOTE = { substitute = L["like similar items"], similar = L["like similar items"], group = L["from your group"],
	market = L["usual price"], cap = L["capped by the low"], target = L["your target"], sold = L["your last sales"],
	new = L["no offers yet"], same = L["same as yours"], counted = L["as planned"] }
function ns.SellPriceNote(p)
	if not (p and p.price) or p.vendor or p.hold or p.waits or p.rule == "yours" then return nil end
	if p.loss then return L["at a loss of %s"]:format(Money(p.loss)), true end
	if p.fell == "low" or p.opened then return L["market fell"], true end
	if p.lowered then
		if p.staleHours then return L["%d h unsold"]:format(p.staleHours), true end
		local n = p.history and p.history.fails or 0
		return n > 1 and L["%d tries unsold"]:format(n) or n == 1 and L["1 try unsold"] or L["ran out unsold"], true
	end
	if p.raised then return L["raised to cover your cost"], true end
	if p.topped then return L["below a lone high price"], true end
	return SOURCE_NOTE[p.rule]
end

-- The same under the current low: an offer that does not count, or one that was not looked up now.
function ns.SellLowNote(p)
	if not p then return nil end
	if p.low then return p.lowOld and L["last scan"] or nil end
	return p.tooHigh and L["too high, ignored"] or p.ignored and L["too low, ignored"] or nil
end

-- Where such a price comes from, with its reference, for the tooltip.
function ns.SellSourceText(p)
	local ref = p.rule == "substitute" and p.sub or p.rule == "similar" and p.refs and p.refs[1] or nil
	if p.rule == "substitute" and ref then
		return L["Capped by a similar item: %s, lvl %d, %s (references: %d)"]:format(ref.name, ref.level,
			Money(ref.listed or ref.value), p.subCount or 1)
	elseif p.rule == "similar" and ref then
		return L["Priced from similar items, e.g. %s, lvl %d, %s (references: %d)"]:format(ref.name, ref.level,
			Money(ref.listed or ref.value), #p.refs) .. (p.step and " - " .. L["step %d of 4: %s"]:format(p.step, STEP_TEXT[p.step]) or "")
	elseif p.rule == "new" then
		return L["No offers and nothing similar: %s × vendor price"]:format(("%.1f"):format(p.newRatio or M.NEW_RATIO))
	elseif p.rule == "group" then
		return L["Priced by the search group %s: vendor price × %s"]:format(p.group or "?",
			("%.1f"):format(p.groupRatio or 0))
	elseif p.rule == "market" then
		return L["Priced at the market value, not the current low"]
	end
end

-- Why a row is held: the reason for the tooltip and the status line.
function ns.SellHoldText(p)
	local function Out()
		return p.deOut and L["Disenchant it: about %s."]:format(Money(p.deOut)) or L["Vendor it: %s."]:format(Money(p.vendorPrice))
	end
	if p.vendor == "odds" then
		return L["Yours ran out %d times without a sale. At that rate the deposits until one sells (about %s) cost more than a sale brings on top."]
			:format(p.oddsFails, Money(p.odds)) .. " " .. Out()
	elseif p.vendor == "de" or p.deOut then
		return L["Disenchanting brings more than a sale after the cut or a vendor."] .. " " .. Out()
	elseif p.vendor == "group" then
		return L["Vendor it: the price of the group %s (%s) is below the floor %s. A vendor pays %s."]:format(p.group or "?",
			Money(p.ahPrice), Money(p.floor), Money(p.vendorPrice))
	elseif p.vendor == "similar" or p.vendor == "substitute" then
		return L["Vendor it: similar items are at %s, below the floor %s. A vendor pays %s."]:format(Money(p.ahPrice),
			Money(p.floor), Money(p.vendorPrice))
	elseif p.vendor == "slow" then
		return L["Vendor it: under %d%% of your auctions of it sold. A vendor pays %s."]:format(floor(M.SLOW_RATE * 100),
			Money(p.vendorPrice))
	elseif p.vendor then
		return L["Vendor it: the auction house sells it at about the vendor price (%s). After the cut and the deposit a post gains nothing."]
			:format(Money(p.vendorPrice))
	end
	if p.floorBy == "yours" then
		return L["Hold: %s is below your floor %s."]:format(Money(p.price), Money(p.floor))
	elseif p.floorBy == "market" then
		return L["Hold: %s is below the floor %s (80%% of the market value)."]:format(Money(p.price), Money(p.floor))
	end
	return L["Hold: %s is below the break-even %s (%s)."]:format(Money(p.price), Money(p.breakEven),
		p.basis == "flip" and L["price paid, deposit and cut"] or p.basis == "craft" and L["reagent cost, deposit and cut"]
			or L["vendor price, deposit and cut"])
end

function ns.SellWaitText()
	return L["One of yours is up. The next one goes up once it sold or ran out: more at once do not sell faster and only cost deposits."]
end

-- The line for a current low below the remembered target (red down: selling there loses against it).
function ns.SellBelowText(p)
	if not (p and p.below) then return nil end
	return L["Market below your target: %s (target %s)."]:format(ns.MoneyMark and ns.MoneyMark(p.below, "loss") or Money(p.below),
		Money(p.target))
end

---------------------------------------------------------------------------
-- The items in the bags
---------------------------------------------------------------------------

local function Location(bag, slot)
	return ItemLocation and ItemLocation.CreateFromBagAndSlot and ItemLocation:CreateFromBagAndSlot(bag, slot)
end

local function Nameless(link) return link ~= nil and link:find("|h[]|h", 1, true) ~= nil end

-- items the game has called postable this session: a later "no" (during a post, a lock, a load)
-- does not take them off the list
local granted = {}

-- May this item be posted? Never a bound one. With the auction house open the game says so (ask).
-- Second return: the game refused it; third: the game said yes (now or earlier).
local function Postable(info, loc, ask)
	if info.isBound then return false, false end
	if ask and loc and AH and AH.IsSellItemValid then
		local ok, valid = pcall(AH.IsSellItemValid, loc, false)
		if ok and valid ~= nil and not Secret(valid) then
			local id = info.itemID
			if valid then granted[id] = true end
			if granted[id] then return true, false, true end
			-- a "no" about an item still loading or locked says nothing
			if info.isLocked or Nameless(info.hyperlink) or not GetItemInfo(id) then return nil, false end
			return false, true
		end
	end
	return true, false
end

-- Without the game's answer: quest items are never offered.
local function QuestItem(id)
	return C_Item and C_Item.GetItemInfoInstant and select(6, C_Item.GetItemInfoInstant(id)) == 12
end

-- what the game said once per item: while item data loads it answers "unknown" again, and a row
-- must not change its kind (and with it its key and the selection) on a reload
local commodityOf = {}
local function IsCommodityLoc(loc, id)
	if loc and AH and AH.GetItemCommodityStatus and Enum and Enum.ItemCommodityStatus then
		local ok, status = pcall(AH.GetItemCommodityStatus, loc)
		if ok and status ~= nil and status ~= Enum.ItemCommodityStatus.Unknown then
			commodityOf[id] = status == Enum.ItemCommodityStatus.Commodity
			return commodityOf[id]
		end
	end
	if commodityOf[id] ~= nil then return commodityOf[id] end
	return (select(8, GetItemInfo(id)) or 1) > 1
end

-- The key a row keeps over reloads: the item ID of a commodity, else the link's item string
-- (level, suffix and bonus IDs) without the name, your level and your specialisation.
local function RowKey(id, commodity, link)
	local text = not commodity and link and (link:match("|H(item:[^|]+)|h") or link)
	if not text then return tostring(id) end
	local parts, n = {}, 0
	for part in (text .. ":"):gmatch("([^:]*):") do
		n = n + 1
		parts[n] = (n == 10 or n == 11) and "" or part -- "item", ID, ..., link level, spec
	end
	return table.concat(parts, ":")
end

-- Copies of one item are one row (Ben, Dec 26: four "Gleaming Claymore of the Monkey" came as two rows
-- of two): their links can differ (unique ID, where it dropped, bonus list) while name, level, suffix
-- and enchant, all the auction house and the price go by, are the same. nil while a name is missing.
local function SameKey(link, k)
	local name = ns.LinkName(link)
	local start = link:match("item:%d*:?%d*:?%d*:?%d*:?%d*:?%d*")
	if not (name and name ~= "" and start and k) then return nil end
	return start .. "@" .. (Num(k.itemLevel) or 0) .. ":" .. (Num(k.itemSuffix) or 0) .. "@" .. name
end

-- Does a row hold the bag item of this link key?
local function Holds(row, linkKey)
	return row.key == linkKey or (row.links ~= nil and row.links[linkKey] == true)
end

local byKey, byLink = {}, {}
local function ByFlipThenName(a, b)
	if (a.flip ~= nil) ~= (b.flip ~= nil) then return a.flip ~= nil end
	if a.name ~= b.name then return (a.name or "") < (b.name or "") end
	return a.key < b.key
end

-- The sort picked by a click on a column (db.sellSort, UI.lua ns.SortBy): what each column shows. A row
-- without a value there ("–", "hold", "vendor") comes last either way.
local SORT = {
	name = function(r) return (r.name or ""):lower() end,
	price = function(_, p) return not (p.vendor or p.hold) and p.price or nil end,
	value = function(_, p) return p.low end,
	unit = function(_, p) return p.breakEven end,
	profit = function(_, p) return p.price and not p.hold and floor(p.price * AH_CUT * p.post + 0.5) or nil end,
	qty = function(r) return r.count end,
}

-- Price and After cut (Ben, Dec 31: "a mess"): what can be posted comes first, then the rest by what the price column
-- says (NoPrice), each kind by its price. Was: rows "already listed" stood between the ones to post.
local BY_KIND = { price = true, profit = true }
local function Kind(p)
	if not p.price then return 9 end
	if p.vendor then return p.deOut and 6 or 7 end
	if p.hold then return p.floorBy == "market" and 3 or p.floorBy == "yours" and 5 or 4 end
	return p.waits and 2 or 1
end

-- kept: rows whose plan is already worked out are sorted by it (the list was just drawn)
local function SortRows(rows, kept)
	local s = db and db.sellSort
	local get = s and SORT[s.key]
	if not get then return tsort(rows, ByFlipThenName) end
	local value, kind = {}, {}
	for _, r in ipairs(rows) do
		local p = kept and r.plan or ns.SellPlanNow(r)
		value[r] = get(r, p)
		if BY_KIND[s.key] then
			kind[r] = Kind(p)
			if kind[r] > 1 then value[r] = p.price end
		end
	end
	tsort(rows, function(a, b)
		if kind[a] ~= kind[b] then return kind[a] < kind[b] end
		local x, y = value[a], value[b]
		if x == y then return ByFlipThenName(a, b) end
		if x == nil or y == nil then return x ~= nil end
		if s.desc then return x > y end
		return x < y
	end)
end

-- Item data of the listed rows (names, vendor price): asked for once per item, and the list is read
-- again once, 0.2 s after the first of it arrived, however many events the game sends.
local NAME_DELAY, NAME_WAIT, RETRIES = 0.2, 3, 10
local names = { asked = {}, waiting = {}, tries = 0 }

local function WantData(row)
	local id = row.id
	if not names.asked[id] then
		names.asked[id] = GetTime()
		local request = C_Item and C_Item.RequestLoadItemDataByID
		if request then pcall(request, id) end
	end
	names.waiting[id] = (not GetItemInfo(id) or Nameless(row.link)) or nil
end

local function FlushNames()
	names.flush = nil
	if db and db.tab == "sell" then ns.RefreshWindow() end
end

-- One reread a moment later, however many reasons for it.
local function Later()
	if names.flush then return end
	names.flush = true
	if C_Timer and C_Timer.After then C_Timer.After(NAME_DELAY, FlushNames) else FlushNames() end
end

local function DataArrived(id)
	if not (id and names.waiting[id]) then return end
	names.waiting[id] = nil
	Later()
end

-- A listed item still loads (asked a moment ago): other item requests wait (Groups.lua).
function ns.SellNamesWaiting()
	local now = GetTime()
	for id in pairs(names.waiting) do
		if now - (names.asked[id] or 0) < NAME_WAIT then return true end
	end
	return false
end

-- Nothing left to do with it this session: skipped, or posted and only still listed because the bags
-- have not caught up.
-- Of a piece of gear one at a time (Ben, Dec 29; Settings > Sell): with 1, 2 or 3 up at once his sold as often,
-- about one in four rounds; the others only cost their deposit. The next one goes up once yours sold or ran
-- out. Returns how many are up. Not with a price of your own.
function ns.SellOne() return not (db and db.sellOne == false) end
function ns.SellWaits(row)
	if not (row and ns.SellOne() and ns.OwnUp) or row.commodity or row.auctionID then return nil end
	if not (ns.IsGearInstant and ns.IsGearInstant(row.id)) then return nil end
	if db and db.sellPrices and row.name and db.sellPrices[ns.OwnKey(row)] then return nil end
	local _, n = ns.OwnUp(row)
	return (n or 0) > 0 and n or nil
end

local function Done(r)
	return sell.handled[r.key] or r.posted ~= nil or ns.SellWaits(r) ~= nil
end

-- A row goes on under another key with all that is known of it.
local function Rename(r, key)
	local old, all = r.key, sell.all
	byKey[old], byKey[key], r.key = nil, r, key
	sell.lows[key], sell.lows[old] = sell.lows[old], nil
	sell.handled[key], sell.handled[old] = sell.handled[old], nil
	if all then
		all.want[key], all.want[old] = all.want[old], nil
		if all.picked == old then all.picked = key end
	end
end

-- Reads the bags into sell.rows: one row per commodity, one per item (name, level, suffix) otherwise.
-- reuse: rows that have a plan are sorted by it (only their number is asked for, ns.SellTodo).
---@param reuse boolean?
function ns.SellScan(reuse)
	local rows = sell.rows
	if not ns.FeatureOn("sell") then -- switched off: the bags are not read
		wipe(rows)
		return rows
	end
	local C = C_Container
	if not (C and C.GetContainerNumSlots and C.GetContainerItemInfo) then return rows end
	-- the backpack always has slots: none at all is a read in the middle of a change, not empty bags
	local slots = 0
	for _, bag in ipairs(ns.BAGS or { 0, 1, 2, 3, 4 }) do slots = slots + (C.GetContainerNumSlots(bag) or 0) end
	if slots == 0 then return rows end
	wipe(byKey)
	wipe(byLink)
	-- the order before the reload: where the selection goes when its item is gone
	local before, at = {}, nil
	for i, r in ipairs(rows) do
		byKey[r.key] = r
		for linkKey in pairs(r.links or {}) do byLink[linkKey] = r end
		before[i] = r.key
		if r == sell.sel then at = i end
	end
	wipe(rows)
	-- missing: items whose slot could not be read yet (no info or no link)
	local seen, refused, yes, missing = {}, 0, 0, {}
	local function Read(ask)
		for _, bag in ipairs(ns.BAGS or { 0, 1, 2, 3, 4 }) do
			for slot = 1, C.GetContainerNumSlots(bag) or 0 do
				local info = C.GetContainerItemInfo(bag, slot)
				local id = info and Num(info.itemID)
				if not info and C.GetContainerItemID then
					local pending = Num(C.GetContainerItemID(bag, slot))
					if pending then missing[pending] = true end
				elseif id and not info.hyperlink then
					missing[id] = true -- never a row without its link
				elseif id then
					local loc = Location(bag, slot)
					local commodity = IsCommodityLoc(loc, id)
					local linkKey, itemKey = RowKey(id, commodity, info.hyperlink), nil
					if not commodity and loc and AH and AH.GetItemKeyFromItem then
						local ok, k = pcall(AH.GetItemKeyFromItem, loc)
						if ok and type(k) == "table" and type(k.itemID) == "number" then itemKey = k end
					end
					local key = not commodity and SameKey(info.hyperlink, itemKey) or linkKey
					-- its name or level arrived since the last read: the same row under its new key
					local old = byLink[linkKey]
					if old and old.key ~= key and not byKey[key] and not seen[key] and not seen[old.key] then Rename(old, key) end
					-- the selected item stays while it is in the bags: the game calls it unpostable for a
					-- moment while it is locked or loading
					local kept = sell.sel and Holds(sell.sel, commodity and key or linkKey) and not info.isBound
					local post, no, said = Postable(info, loc, ask)
					-- not answered yet (nil) or a kept selection: listed, unless a quest item
					if post == nil or (post and not ask) or (kept and not post) then post = not QuestItem(id) end
					if said then yes = yes + 1 end
					if no and not kept then refused = refused + 1 end
					if post and not (db.sellHidden and db.sellHidden[id]) then
						local r = seen[key]
						if not r then
							r = byKey[key] or {}
							r.key, r.id, r.commodity, r.count = key, id, commodity, 0
							r.links = {}
							r.link, r.icon = info.hyperlink, info.iconFileID
							-- a random-suffix item goes by its full name ("... of the Knight"): the link's
							local base = GetItemInfo(id)
							local full = ns.LinkName(r.link)
							if full == "" then full = nil end
							r.name = full or base or r.name or ("item:" .. id)
							r.variant = (not commodity and full and base and full ~= base) and true or nil
							-- the item's own key from the start: prices of exactly this level and suffix
							r.itemKey = itemKey or r.itemKey
							r.bag, r.slot = bag, slot
							r.flip = ns.FlipHolding(id)
							seen[key] = r
							rows[#rows + 1] = r
						end
						if not commodity then r.links[linkKey] = true end
						r.count = r.count + (Num(info.stackCount) or 1)
					end
				end
			end
		end
	end
	Read(ns.ahOpen)
	-- The game saying yes to nothing while it refuses items is no answer about them (Ben: a full bag,
	-- an empty list or only the selected row): list what is not bound, the post itself still goes
	-- through the game's own check.
	if yes == 0 and refused > 0 then
		if not sell.refusedAll then ns.Log("sell: the game refused all %d bag slots, listing the unbound items", refused) end
		sell.refusedAll = true
		wipe(rows)
		wipe(seen)
		Read(false)
	else
		sell.refusedAll = nil
	end
	-- a row whose slot could not be read stays as it was until it can
	for i = 1, #before do
		local r = byKey[before[i]]
		if r and missing[r.id] and not seen[r.key] then
			seen[r.key] = r
			rows[#rows + 1] = r
		end
	end
	for _, r in ipairs(rows) do WantData(r) end
	if next(missing) then
		for id in pairs(missing) do names.waiting[id] = true end
		if names.tries < RETRIES then
			names.tries = names.tries + 1
			Later()
		end
	else
		names.tries = 0
	end
	-- the bags changed since the post: what is there now is still to do
	for _, r in ipairs(rows) do if r.posted and r.count ~= r.posted then r.posted = nil end end
	SortRows(rows, reuse)
	if sell.sel then
		local found = seen[sell.sel.key]
		if not found and at then
			-- gone (posted, sold out): the next one in the order you saw, as "Post next" picks it
			-- (behind the last one: from the top again)
			for i = 1, #before - 1 do
				local r = seen[before[(at + i - 1) % #before + 1]]
				if r and not Done(r) then found = r break end
			end
		end
		sell.sel = found
	end
	return rows
end

-- Where a row's item lies now (bags change between the scan and the click).
local function FindItem(row)
	local C = C_Container
	if not (C and C.GetContainerItemInfo) then return nil end
	for _, bag in ipairs(ns.BAGS or { 0, 1, 2, 3, 4 }) do
		for slot = 1, C.GetContainerNumSlots(bag) or 0 do
			local info = C.GetContainerItemInfo(bag, slot)
			if info and Num(info.itemID) == row.id and (row.commodity or Holds(row, RowKey(row.id, false, info.hyperlink)))
				and not info.isLocked then
				return Location(bag, slot), bag, slot
			end
		end
	end
end

-- The deposit for posting a row as planned, from the game (auction house open), else 0.
local function Deposit(row, loc)
	if not (AH and loc) then return 0 end
	local dur = ns.SellDuration(row.id)
	row.depositDur = dur
	local ok, v
	if row.commodity and AH.CalculateCommodityDeposit then
		ok, v = pcall(AH.CalculateCommodityDeposit, row.id, dur, row.count)
	elseif AH.CalculateItemDeposit then
		ok, v = pcall(AH.CalculateItemDeposit, loc, dur, 1)
	end
	return ok and Num(v) or 0
end

---------------------------------------------------------------------------
-- Current low: one search of the clicked item, as "Check" does for finds
---------------------------------------------------------------------------

local function Busy()
	local buy, full, scan, craft = ns.buy or {}, ns.full or {}, ns.scan or {}, ns.craft or {}
	return buy.state or full.active or scan.active or craft.active or (ns.queue and ns.queue[1])
		or (ns.OwnBusy and ns.OwnBusy())
end

-- Only the Buy side's scan, checks, full scan or price check hold the auction house: no purchase,
-- no search or post of the Sell side. A Sell search then waits for it (#113).
function ns.BuyScanHolds()
	local buy, full, scan, craft = ns.buy or {}, ns.full or {}, ns.scan or {}, ns.craft or {}
	if sell.search or sell.posting or (ns.OwnBusy and ns.OwnBusy()) then return false end
	if buy.state and buy.purpose ~= "check" then return false end
	return (full.active or scan.active or craft.active or (ns.queue and ns.queue[1]) or buy.purpose == "check") and true or false
end

-- What the Sell side waits to send: { fn, arg }, one at a time (a newer one takes its place).
function ns.SellWait(fn, arg, msg)
	sell.pending = { fn = fn, arg = arg }
	ns.SellStatus(msg)
	ns.RefreshWindow()
end
-- Sends what waits once the auction house is free (every tick, VendorFloor.lua).
function ns.SellPendingTick()
	if ns.SellScanStep then ns.SellScanStep() end
	local p = sell.pending
	if not p then return end
	if not ns.ahOpen then sell.pending = nil return end
	if Busy() then return end
	sell.pending = nil
	p.fn(p.arg)
end
-- The Sell side has a search, post, check or cancel under way, or one waiting: continuous mode
-- holds its next Buy round until it is done.
function ns.SellBusy()
	return (sell.search or sell.posting or sell.pending or sell.all or (ns.OwnBusy and ns.OwnBusy())) and true or false
end

-- A search of Scan all gives way to yours: its row is asked again afterwards.
local function DropAuto()
	if sell.search and sell.search.auto then
		local all, row = sell.all, sell.search.row
		sell.search = nil
		if all then all.i, all.want[row.key] = all.i - 1, true end
	end
end

-- A search of Scan all without an answer (Ben, Dec 31: the row counted as scanned): asked once more at the end of
-- the scan, then the status line says how many are missing.
local function Unanswered(all, row)
	if not all or sell.all ~= all then return end
	if all.again[row.key] then
		all.missed = all.missed + 1
	else
		all.again[row.key], all.i = row, all.i - 1
	end
end

-- The full scan or a purchase in the small Snipe window starts: what the Sell side was searching is asked
-- again after it.
function ns.SellMakeWay(why)
	local s, all = sell.search, sell.all
	if s and s.auto then
		DropAuto()
	elseif s then
		sell.search = nil
		ns.SellWait(ns.SellSearch, s.row, why or L["Waiting for the full scan …"])
	end
	local q = all and all.quick
	if q and q.keys then
		for i, row in ipairs(q.rows) do table.insert(q.todo, i, row) end
		q.keys, q.rows, q.ids, q.sent = nil, nil, nil, nil
	end
end

-- Sell switched off: its scan, what waits and the rows go; your prices and history stay.
function ns.SellOff()
	ns.SellStopScan(true)
	sell.search, sell.pending, sell.restock, sell.opened = nil, nil, nil, nil
	sell.sel, sell.top, sell.auto = nil, nil, nil
	wipe(sell.rows)
	todoDirty, todoAt = true, nil
end

-- auto: a search of Scan all (quiet, and it never stands in your way).
function ns.SellSearch(row, auto)
	if not row then return false end
	if not ns.ahOpen then ns.SellStatus(L["The auction house must be open."]) return false end
	if not auto and ns.SnipeRest then ns.SnipeRest() end
	if not auto and ns.Snipe then ns.Snipe.Mini.Release() end
	-- sniping steps aside at once (Ben, Dec 29); a full scan is waited for
	if Busy() and not (ns.SnipePause and ns.SnipePause() and not Busy()) then
		if ns.BuyScanHolds() or ns.Snipe and ns.Snipe.Mini.Buying() then
			ns.SellWait(ns.SellSearch, row, L["Sniping: the search waits until the round is done."])
		else
			ns.SellStatus(L["Busy: try again once the scan, the checks or the purchase are done."])
		end
		return false
	end
	local loc = FindItem(row)
	local key
	if row.commodity then
		key = AH.MakeItemKey and AH.MakeItemKey(row.id)
	elseif loc and AH.GetItemKeyFromItem then
		key = AH.GetItemKeyFromItem(loc)
	end
	if not key then ns.SellStatus(L["Item not found in your bags."]) return false end
	row.itemKey = key
	row.deposit = Deposit(row, loc)
	if not auto then DropAuto() end
	local s = { row = row, id = row.id, key = key, commodity = row.commodity, at = GetTime(), auto = auto or nil, all = auto and sell.all or nil }
	sell.search = s
	ns.Send(function() AH.SendSearchQuery(key, ns.SORTS, true) end)
	-- right after a reload the bag's link has no name yet ("[]")
	local named = row.link and not row.link:find("[]", 1, true) and row.link
	if not auto then ns.SellStatus(L["Searching the current low of %s …"]:format(named or row.name or "")) end
	if C_Timer and C_Timer.After then
		C_Timer.After(SEARCH_WAIT, function()
			if sell.search == s then
				sell.search = nil
				if s.auto then Unanswered(s.all, row) else ns.SellStatus(L["No answer from the auction house. Click the item again."]) end
				ns.RefreshWindow()
			end
		end)
	end
	ns.RefreshWindow()
	return true
end

-- Is a search result exactly the item searched (not another suffix of it)? The item key's suffix
-- and, for a variant, the auction link's own name: one item key can hold several variants.
local function SameItem(s, info)
	local k = info.itemKey
	if type(k) == "table" and k.itemSuffix and s.key.itemSuffix and k.itemSuffix ~= s.key.itemSuffix then return false end
	local want = s.row.variant and s.row.name
	local have = want and ns.LinkName(info.itemLink)
	return not have or have == "" or have == want
end

-- The listing of the searched item: { unit price, units of other players } cheapest first,
-- and the cheapest of your own auctions.
local function ReadListing(s)
	local a, ownLow = {}, nil
	if s.commodity then
		for i = 1, (AH.GetNumCommoditySearchResults and AH.GetNumCommoditySearchResults(s.id) or 0) do
			local info = AH.GetCommoditySearchResultInfo(s.id, i)
			local unit, qty = info and Num(info.unitPrice), info and Num(info.quantity)
			if info and unit and qty then
				local own = Num(ns.OwnUnits(info)) or 0
				if qty - own > 0 then a[#a + 1] = { unit, qty - own } end
				if own > 0 and not ownLow then ownLow = unit end
			end
		end
	else
		local mine = ns.OwnInResults and ns.OwnInResults(s.key, s.row.variant and s.row.name or nil) or {}
		for i = 1, (AH.GetNumItemSearchResults and AH.GetNumItemSearchResults(s.key) or 0) do
			local info = AH.GetItemSearchResultInfo(s.key, i)
			local buyout, qty = info and Num(info.buyoutAmount), info and Num(info.quantity) or 1
			if info and buyout and SameItem(s, info) then
				local unit
				unit, qty = ns.ItemResultUnit(info.itemLink or s.id, buyout, qty)
				unit = floor(unit)
				local yours = mine[i] or (info.containsOwnerItem and qty) or 0
				if yours > 0 and (not ownLow or unit < ownLow) then ownLow = unit end
				if qty - yours > 0 then a[#a + 1] = { unit, qty - yours } end
			end
		end
		tsort(a, function(x, y) return x[1] < y[1] end)
	end
	return a, ownLow
end

local function SearchAnswered(s)
	sell.search = nil
	local a, ownLow = ReadListing(s)
	local row = s.row
	-- searched by your click while Scan all runs: passed by there
	local all = sell.all
	if all and all.want[row.key] then all.i, all.want[row.key] = all.i + 1, nil end
	local n = 0
	for _, e in ipairs(a) do n = n + e[2] end
	sell.lows[row.key] = { low = a[1] and a[1][1] or nil, units = n, auctions = #a, ownLow = ownLow, at = GetTime(), list = a }
	local mixed = row.variant and (s.key.itemSuffix or 0) == 0
	if a[1] and ns.RecordListing and not mixed then ns.RecordListing(s.commodity and s.id or s.key, a) end
	-- units other players list near the low (up to the market value, at least 10% above the low, #87)
	local flipMV = select(3, ns.FlipHolding(row.id))
	sell.lows[row.key].near = a[1] and ns.ListingDepth and ns.ListingDepth(a, a[1][1], flipMV or MarketValueOf(row)) or nil
	local p = ns.SellPlan(row)
	if s.auto then -- luacheck: ignore 542
		-- the status line shows the progress of Scan all
	elseif not a[1] and not ownLow and not p.hold then
		ns.SellStatus(L["%s: none on sale."]:format(row.link or row.name))
	elseif not a[1] then
		ns.SellStatus(L["%s: no auctions by other players."]:format(row.link or row.name))
	elseif p.hold then
		ns.SellStatus(ns.SellHoldText(p))
	elseif p.below then
		ns.SellStatus(ns.SellBelowText(p))
	elseif not s.summary then -- (else the line keeps what Scan all did)
		ns.SellStatus(L["%s: current low %s."]:format(row.link or row.name, Money(a[1][1])))
	end
	ns.RefreshWindow()
end

---------------------------------------------------------------------------
-- Scan all (Ben: rows said "vendor" until clicked): the same search a click runs, one row after
-- the other; the selection stays
---------------------------------------------------------------------------

-- The rows go in the order of the list on screen (Ben, Dec 26), read again at every step: a new
-- sort, or a row moved by its new price, counts from the next row on.
local view = {}
local function NextToScan(want)
	wipe(view)
	for i, r in ipairs(sell.rows) do view[i] = r end
	SortRows(view, true)
	for _, r in ipairs(view) do if want[r.key] then return r end end
end

-- Scrolls a row of the Sell list into view.
local function RevealRow(row)
	if ns.SellPage() ~= "sell" then return end
	for i, r in ipairs(sell.rows) do
		if r == row then
			local offset, shown = ns.offset or 0, ns.ROWS or #sell.rows
			if i <= offset then ns.offset = i - 1
			elseif i > offset + shown then ns.offset = i - shown end
			return
		end
	end
end

-- The list is searched (Ben, Dec 26): its top row still to do is selected, so that the button goes
-- through all of it, one click each. A row you picked during the scan (picked) stays selected while
-- it is there. false: nothing left to do. A price from the quick look (below) is searched exactly
-- for the row the button is about to post.
local function Exact()
	local s = sell.sel and sell.lows[sell.sel.key]
	if s and s.quick then ns.SellSearch(sell.sel) end
	return true
end

local function SelectTop(picked)
	ns.SellScan()
	if picked and sell.sel and sell.sel.key == picked then return Exact() end
	for i, r in ipairs(sell.rows) do
		if not Done(r) then
			-- sell.top: picked as the top of the list, it stays with the top until you click
			sell.sel, sell.top, sell.auto, sell.at = r, r, nil, i
			ns.offset = 0
			RevealRow(r)
			return Exact()
		end
	end
	sell.sel = nil
	return false
end

---------------------------------------------------------------------------
-- The quick look (Ben, Dec 26: 40 items took a minute): one query for all the items at once gives the
-- lowest price of each. Searched one by one are only those where that price does not tell enough:
-- your own auction may be the lowest, it looks like an outlier, or the item's key does not name its
-- suffix. The selected row is always searched exactly before it can be posted.
---------------------------------------------------------------------------

local QUICK = { MOST = 50, LEAST = 3, WAIT = 4, UNSENT = 12 } -- items a query, items it is worth it for, seconds

local function QuickKey(row)
	if row.commodity then return AH.MakeItemKey and AH.MakeItemKey(row.id) end
	local k = row.itemKey
	if not k or row.variant and (k.itemSuffix or 0) == 0 then return nil end
	return k
end

-- Is a result of the item list this row's item? A level the key does not tell matches any.
local function IsRow(row, k)
	if k.itemID ~= row.id then return false end
	if row.commodity then return true end
	local own = row.itemKey
	local a, b = own.itemLevel or 0, k.itemLevel or 0
	return (own.itemSuffix or 0) == (k.itemSuffix or 0) and (a == 0 or b == 0 or a == b)
end

-- The next query of the quick look; none left: the scan goes on one by one with what still needs it.
local function QuickSend(all)
	local q = all.quick
	q.keys, q.rows, q.ids = {}, {}, {}
	while q.todo[1] and #q.keys < QUICK.MOST do
		local row = table.remove(q.todo, 1)
		local key = all.want[row.key] and QuickKey(row)
		if key then
			q.keys[#q.keys + 1], q.rows[#q.rows + 1], q.ids[row.id] = key, row, true
		end
	end
	if not q.keys[1] then all.quick = nil return end
	q.sent, q.at = false, GetTime()
	ns.Send(function()
		if all.quick ~= q then return end
		q.sent, q.at = true, GetTime()
		AH.SearchForItemKeys(q.keys, ns.SORTS)
	end)
end

local function QuickRead(all)
	local q = all.quick
	local list = AH.GetBrowseResults and AH.GetBrowseResults() or {}
	-- not our answer, or one without anything: one by one, as before
	if not list[1] then all.quick = nil return end
	for _, b in ipairs(list) do
		if not (type(b.itemKey) == "table" and q.ids[b.itemKey.itemID]) then all.quick = nil return end
	end
	local now = GetTime()
	for _, row in ipairs(q.rows) do
		local hit
		for _, b in ipairs(list) do
			if IsRow(row, b.itemKey) and (not hit or (b.minPrice or 0) < (hit.minPrice or 0)) then hit = b end
		end
		local price = hit and Num(hit.minPrice)
		local ownLow = not row.commodity and ns.OwnLowest and ns.OwnLowest(row.itemKey, row.variant and row.name or nil) or nil
		local sure = true
		if hit then
			sure = price ~= nil and price > 0
			-- one of yours is among them: sure only when all of yours are known and dearer
			if sure and (hit.containsOwnerItem or hit.containsAccountItem or ownLow) then
				sure = ownLow ~= nil and not hit.containsAccountItem and ownLow > price
			end
		end
		if sure and all.want[row.key] then
			local units = hit and Num(hit.totalQuantity) or 0
			sell.lows[row.key] = { low = price and floor(price) or nil, units = units, auctions = hit and 1 or 0, ownLow = ownLow,
				at = now, list = price and { { floor(price), 1 } } or {}, quick = true }
			if ns.SellPlan(row).ignored then
				sell.lows[row.key] = nil -- which listing counts then is in the whole list only
			else
				all.want[row.key], all.i = nil, all.i + 1
				-- (a fantasy price is no day's low)
				if price and not row.commodity and ns.StoreLow and not row.plan.tooHigh then ns.StoreLow(ns.DealKey(row.itemKey), price) end
			end
		end
	end
	QuickSend(all)
end

local function QuickAnswered()
	local all = sell.all
	if not (all and all.quick and all.quick.sent) then return end
	-- a page of the round that stepped aside: ours still comes, or QUICK.WAIT ends the quick look
	local list = AH.GetBrowseResults and AH.GetBrowseResults() or {}
	for _, b in ipairs(list) do
		if not (type(b.itemKey) == "table" and all.quick.ids[b.itemKey.itemID]) then return end
	end
	if AH.HasFullBrowseResults and AH.HasFullBrowseResults() == false and AH.RequestMoreBrowseResults then
		all.quick.at = GetTime()
		return ns.Send(AH.RequestMoreBrowseResults)
	end
	QuickRead(all)
	ns.RefreshWindow()
end

-- fresh: only rows without a current low of this session (when the Sell tab opens).
function ns.SellScanAll(fresh)
	if not ns.ahOpen then ns.SellStatus(L["The auction house must be open."]) return false end
	if sell.all then return false end
	-- your click after you went through the whole list: a new pass over what you skipped or held. Without it
	-- nothing was left to select after the scan (Ben, Dec 28). Skipped ones stay out while others are to do.
	if not fresh then
		local left = false
		for _, r in ipairs(sell.rows) do left = left or not Done(r) end
		if not left then wipe(sell.handled) end
	end
	local keys, want = {}, {}
	for _, r in ipairs(sell.rows) do
		if not (fresh and sell.lows[r.key]) then keys[#keys + 1], want[r.key] = r.key, true end
	end
	if not keys[1] then return false end
	if ns.Snipe then ns.Snipe.Mini.Release() end -- your click goes before a find waiting for one
	sell.all = { keys = keys, want = want, i = 0, again = {}, missed = 0, began = GetTime() }
	if type(AH.SearchForItemKeys) == "function" and #keys >= QUICK.LEAST then
		sell.all.quick = { todo = {} }
		for i, r in ipairs(sell.rows) do sell.all.quick.todo[i] = r end
	end
	ns.SellScanTick()
	return true
end

-- quiet: no status line (the Sell side or the auction house was left).
function ns.SellStopScan(quiet)
	if not sell.all then return end
	sell.all = nil
	if sell.search and sell.search.auto then sell.search = nil end
	if not quiet then
		ns.SellStatus(L["Scan stopped."])
		-- nothing selected yet: the top row, searched when it has no current low (Ben, Dec 28)
		if not sell.sel and SelectTop() and not sell.lows[sell.sel.key] then ns.SellSearch(sell.sel) end
	end
	ns.RefreshWindow()
end

-- The next row, once nothing else is under way (the query itself waits for the game's throttle).
function ns.SellScanTick()
	local all = sell.all
	if not all or sell.search or sell.posting or sell.pending then return end
	if Busy() and not (ns.SnipePause and ns.SnipePause() and not Busy()) then return end
	local q = all.quick
	if q then
		if not q.keys then
			ns.SellStatus(L["Scanning %d items …"]:format(#all.keys))
			QuickSend(all)
		elseif GetTime() - q.at >= (q.sent and QUICK.WAIT or QUICK.UNSENT) then
			all.quick = nil -- no answer: one by one
		end
		if all.quick then return end
	end
	all.atOnce = all.atOnce or all.i -- what the quick look answered
	while true do
		local row = NextToScan(all.want)
		if not row and next(all.again) and not all.second then
			all.second = true
			for key in pairs(all.again) do all.want[key] = true end
			row = NextToScan(all.want)
		end
		if not row then
			sell.all = nil
			if SelectTop(all.picked) then
				local text = all.missed > 0 and L["Scanned: %d of %d items. No answer for the rest, scan again."]:format(#all.keys - all.missed, #all.keys)
					or L["Scanned: %d items."]:format(#all.keys)
				ns.SellStatus(text)
				if sell.search then sell.search.summary = true end
				ns.Log("sell: %d items in %.0f s, %d searched one by one", #all.keys, GetTime() - (all.began or 0), all.single or 0)
			else
				ns.SellStatus(L["All items done."])
			end
			break
		end
		all.i, all.want[row.key] = all.i + 1, nil
		if ns.SellSearch(row, true) then
			all.single = (all.single or 0) + 1
			if all.atOnce > 0 then
				ns.SellStatus(L["%d of %d priced at once. Now the rest: %d of %d …"]:format(all.atOnce, #all.keys, all.i - all.atOnce, #all.keys - all.atOnce))
			else
				ns.SellStatus(L["Scanning %d of %d …"]:format(all.i, #all.keys))
			end
			break
		end
		Unanswered(all, row) -- not found in the bags right now (locked)
	end
	ns.RefreshWindow()
end

-- Every tick: the Sell tab just opened (Settings > Selling: scan its bags), left, or a scan goes on.
function ns.SellScanStep()
	if not (ns.ahOpen and db and db.tab == "sell") then
		sell.opened = nil
		ns.SellStopScan(true)
		return
	end
	if not sell.opened and sell.rows[1] and ns.SellPage() == "sell" and ns.ui and ns.ui:IsVisible()
		and not (ns.OwnKnown and not ns.OwnKnown()) then
		sell.opened = true
		-- everything has its current low already: straight to the top of the list
		if db.sellAutoScan ~= false and not ns.SellScanAll(true) then SelectTop() end
	end
	-- back from buying the cheap listings (SellRows.lua): that row is searched again
	if sell.restock and ns.SellPage() == "sell" and not sell.posting and not Busy() then
		local key = sell.restock
		sell.restock = nil
		for _, r in ipairs(ns.SellScan()) do
			if r.key == key then
				sell.sel, sell.top = r, nil
				if sell.all then sell.all.picked = r.key end
				ns.SellSearch(r)
			end
		end
	end
	ns.SellScanTick()
end

---------------------------------------------------------------------------
-- Posting: one post per click on the button (a hardware event), never on its own
---------------------------------------------------------------------------

-- The button's text and whether it can be clicked.
function ns.SellActionState()
	local row = sell.sel
	if not row then return L["Click an item"], false end
	if sell.posting then return L["Posting …"], false end
	if sell.search and not sell.search.auto then return L["Searching …"], false end
	local p = row.plan or ns.SellPlan(row)
	if not p.price then return L["Search the current low"], true end
	if p.hold and p.rule ~= "yours" then
		-- round 21 (Ben): a vendor verdict no longer stops the list: the button goes to the next item
		if p.vendor then return p.deOut and L["Skip · disenchant it"] or L["Skip · vendor it"], true end
		-- round 22 (Ben): a held row does not stop the list either: the button goes to the next item
		-- and posts nothing (the reason is in the status line and the tooltip)
		return L["Hold · next"], true
	end
	if p.waits then return L["One is up · next"], true end
	local hours = ns.SellHours(ns.SellDuration(row.id))
	if row.commodity then
		return L["Post %d× at %s (%d h)"]:format(p.units, Money(p.price), hours), true
	end
	if (row.count or 1) > 1 then
		return L["Post 1 of %d at %s (%d h)"]:format(row.count, Money(p.price), hours), true
	end
	return L["Post 1 at %s (%d h)"]:format(Money(p.price), hours), true
end

-- No confirmation in time: the button is free again. Not while the warning's question is open: its
-- answer must still count.
local function AwaitPost(post)
	if not (C_Timer and C_Timer.After) then return end
	C_Timer.After(POST_WAIT, function()
		if sell.posting == post and not post.asking then
			sell.posting = nil
			ns.RefreshWindow()
		end
	end)
end

-- all: post the whole stack (Shift-click on the button), not only what sells during the duration.
function ns.SellPost(row, all)
	row = row or sell.sel
	if not row or sell.posting or (sell.search and not sell.search.auto) then return false end
	sell.top = nil
	if not ns.ahOpen then ns.SellStatus(L["The auction house must be open."]) return false end
	local p = row.plan or ns.SellPlan(row)
	if not p.price then return ns.SellSearch(row) end
	local known = sell.lows[row.key]
	if known and known.quick and p.rule ~= "yours" then return ns.SellSearch(row) end
	if p.hold and p.rule ~= "yours" then
		ns.SellStatus(ns.SellHoldText(p))
		return false
	end
	if p.waits then
		ns.SellStatus(ns.SellWaitText())
		return false
	end
	local loc = FindItem(row)
	if not loc then ns.SellStatus(L["Item not found in your bags."]) return false end
	local dur, units = ns.SellDuration(row.id), all and p.units or p.post
	if row.commodity and AH.GetAvailablePostCount then
		local ok, n = pcall(AH.GetAvailablePostCount, loc)
		local have = ok and Num(n) or nil
		if have and have > 0 then units = min(units, have) end
	end
	DropAuto()
	if ns.SnipeRest then ns.SnipeRest() end
	local post = { row = row, loc = loc, dur = dur, units = units, price = p.price, at = GetTime() }
	sell.posting = post
	if row.commodity then
		ns.postInfo = { low = p.low, rule = p.arm and (p.rule or "") .. "+" .. p.arm or p.rule, dur = dur } -- for the journal (Sales.lua)
		AH.PostCommodity(loc, dur, units, p.price)
	else
		ns.postInfo = { low = p.low, rule = p.arm and (p.rule or "") .. "+" .. p.arm or p.rule, dur = dur }
		AH.PostItem(loc, dur, 1, nil, p.price)
	end
	ns.SellStatus(L["Posting %s ×%d at %s …"]:format(row.link or row.name, units, Money(p.price)))
	AwaitPost(post)
	ns.RefreshWindow()
	return true
end

-- The auction house warns before a post far below the market: post only after your click.
local function PostWarning()
	local post = sell.posting
	if not post then return end
	local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
	if not (UI and UI.Confirm) then
		sell.posting = nil
		if ns.PostNotSent then ns.PostNotSent(post.row.id) end
		ns.SellStatus(L["The auction house warns about this price. Not posted."])
		return
	end
	post.asking = true
	UI:Confirm(ns.ui and ns.ui.T, {
		title = "VendorFloor", key = "sellWarning",
		text = L["The auction house warns that %s is far below the usual price of %s. Post anyway?"],
		args = { Money(post.price), post.row.link or post.row.name },
		accept = L["Post"],
		onAccept = function()
			post.asking = nil
			AwaitPost(post)
			if post.row.commodity and AH.ConfirmPostCommodity then
				AH.ConfirmPostCommodity(post.loc, post.dur, post.units, post.price)
			elseif AH.ConfirmPostItem then
				AH.ConfirmPostItem(post.loc, post.dur, 1, nil, post.price)
			end
		end,
		onCancel = function()
			if sell.posting == post then sell.posting = nil end
			if ns.PostNotSent then ns.PostNotSent(post.row.id) end
			ns.SellStatus(L["Not posted."])
			ns.RefreshWindow()
		end,
	})
end

local function Posted()
	local post = sell.posting
	if not post then return end
	sell.posting = nil
	local row = post.row
	if ns.OwnPosted then ns.OwnPosted(row, post.price) end
	-- crafted products: their remembered target covers as many as were made (Targets.lua)
	if ns.Targets then ns.Targets.Consume(row.id, post.units or 1, "craft") end
	-- more of the same item left in the bags (more stacks of a commodity than one post took, or more
	-- copies of an item): the button stays on it at the same price, the next click posts the next
	-- (round 8, Ben: with many of an item only a few went up)
	-- counted from the post, not from the bags: their update can come after this event
	local left = (row.count or 1) - (post.units or 1)
	if left > 0 and ns.SellWaits(row) then
		row.count = left
		sell.lows[row.key] = nil
		local text = L["Posted: %s ×%d at %s. %d wait until it sold or ran out."]:format(row.link or row.name, post.units, Money(post.price), left)
		if ns.SellPostNext() then ns.SellNext(row) end
		ns.SellStatus(text)
		ns.RefreshWindow()
		return
	end
	if left > 0 then
		row.count = left
		sell.sel = row
		ns.SellStatus(L["Posted: %s ×%d at %s. %d left: click the button for the next."]:format(row.link or row.name, post.units, Money(post.price), left))
		ns.RefreshWindow()
		return
	end
	ns.SellStatus(L["Posted: %s ×%d at %s."]:format(row.link or row.name, post.units, Money(post.price)))
	-- your own auction is now the low: the next search shows it
	sell.lows[row.key] = nil
	row.posted = row.count
	if ns.SellPostNext() and not ns.SellNext(row) then
		ns.SellStatus(L["Posted: %s ×%d at %s. All items done."]:format(row.link or row.name, post.units, Money(post.price)))
	end
	ns.RefreshWindow()
end

-- "Post next" (#87): after a post or a skip, select the next item of the list still to do (behind
-- the last one, from the top again) and search its current low. A held one is stopped at too, its
-- button skips it (Ben, Dec 26: the clicks go through every item). Posting takes the next click on
-- the button: nothing posts on its own.
function ns.SellNext(after)
	local rows, start = sell.rows, nil
	for i, r in ipairs(rows) do if r == after or r.key == after.key then start = i end end
	if not start then
		-- the bags were read before this: the selection is on the next one already (SellScan)
		if sell.sel then
			if sell.all then sell.all.picked = sell.sel.key end
			ns.SellSearch(sell.sel)
		end
		return sell.sel
	end
	for i = 1, #rows - 1 do
		local r = rows[(start + i - 1) % #rows + 1]
		if not Done(r) then
			sell.sel, sell.top, sell.auto = r, nil, r
			if sell.all then sell.all.picked = r.key end
			RevealRow(r)
			ns.SellSearch(r)
			return r
		end
	end
	sell.sel = nil
	return nil
end

---------------------------------------------------------------------------
-- Clicks, tooltip and your own price
---------------------------------------------------------------------------

-- The key your own price is kept under (2.0.2, Ben: the suffix makes the item's value): the item ID
-- of a plain item (the entries from before stay these), the ID and the full name of a variant
-- ("... of the Knight"). nil while the item's own name is not loaded.
function ns.OwnKey(row)
	if row.commodity then return row.id end
	if not GetItemInfo(row.id) then return nil end
	if row.variant then return row.id .. ":" .. row.name end
	return row.id
end

function ns.SellSetPrice(key, price)
	if not key then return end
	db.sellPrices = db.sellPrices or {}
	db.sellPrices[key] = (price and price > 0) and Coin(price, true) or nil
	for _, r in ipairs(sell.rows) do if ns.OwnKey(r) == key then ns.SellPlan(r) end end
	ns.RefreshWindow()
end

function ns.SellSetFloor(id, price)
	db.sellFloors = db.sellFloors or {}
	db.sellFloors[id] = (price and price > 0) and Coin(price, true) or nil
	for _, r in ipairs(sell.rows) do if r.id == id then ns.SellPlan(r) end end
	ns.RefreshWindow()
end

-- Asks for an amount per unit of a row (your price or your floor) and hands it to set.
local function AskMoney(row, key, text, default, accept, set)
	local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
	if not (UI and UI.Confirm) then return end
	UI:Confirm(ns.ui and ns.ui.T, {
		title = "VendorFloor", key = key, text = text, args = { row.link or row.name },
		edit = { default = default and ns.PlainMoney(default) or "" },
		accept = accept,
		onAccept = function(_, text2)
			local v = ns.ParseMoney(text2 or "")
			if v and v > 0 then set(v) else ns.SellStatus(L["Price not recognised."]) end
		end,
	})
end

local function AskFloor(row)
	local p = row.plan or ns.SellPlan(row)
	AskMoney(row, "sellFloor",
		L["Your floor per unit for %s (e.g. 12g 50s): below it the item is held. It is kept for this item until you clear it."],
		p.floor and p.floor > 0 and p.floor or nil, L["Set floor"], function(v) ns.SellSetFloor(row.id, v) end)
end

local function AskPrice(row)
	local p = row.plan or ns.SellPlan(row)
	AskMoney(row, "sellPrice", L["Your price per unit for %s (e.g. 12g 50s). It is kept for this item until you clear it."],
		p.price, L["Set price"], function(v) ns.SellSetPrice(ns.OwnKey(row), v) end)
end
ns.SellAskPrice = AskPrice

-- How many prices you set yourself, and all of them gone at once (SellRows.lua asks first).
function ns.SellOwnCount()
	local n = 0
	for _ in pairs(db and db.sellPrices or {}) do n = n + 1 end
	return n
end

function ns.SellClearPrices()
	db.sellPrices = {}
	for _, r in ipairs(sell.rows) do ns.SellPlan(r) end
	ns.RefreshWindow()
end

-- Hides an item on the Sell tab for good (Menu > Hidden on the Sell tab shows it again).
function ns.SellHide(row)
	db.sellHidden = db.sellHidden or {}
	db.sellHidden[row.id] = row.name or true
	if sell.sel and sell.sel.id == row.id then sell.sel = nil end
	ns.SellScan()
	ns.SellStatus(L["Hidden on the Sell tab: %s. Settings > Hidden brings it back."]:format(row.link or row.name))
	ns.RefreshWindow()
end

-- Left click on a row (frame.sell): select it and search its current low. Right click: your price.
function ns.SellClick(frame, button)
	local row = frame and frame.sell
	if not row then return end
	if row.auctionID then return ns.OwnClick(frame) end -- your auctions (Auctions.lua)
	sell.top = nil -- your click: the selection stays on its row
	if button == "RightButton" then
		if IsShiftKeyDown and IsShiftKeyDown() then return AskFloor(row) end -- Shift-right-click: your floor
		if MenuUtil and MenuUtil.CreateContextMenu then
			MenuUtil.CreateContextMenu(frame, function(_, root)
				root:CreateTitle(row.name)
				root:CreateButton(L["Item card"], function() ns.ShowCard(row) end)
				root:CreateButton(L["Set your price"], function() AskPrice(row) end)
				local key = ns.OwnKey(row)
				if key and db.sellPrices and db.sellPrices[key] then
					root:CreateButton(L["Clear your price"], function() ns.SellSetPrice(key, nil) end)
				end
				root:CreateButton(L["Set your floor"], function() AskFloor(row) end)
				if db.sellFloors and db.sellFloors[row.id] then
					root:CreateButton(L["Clear your floor"], function() ns.SellSetFloor(row.id, nil) end)
				end
				root:CreateDivider()
				root:CreateButton(L["Hide from this list"], function() ns.SellHide(row) end)
			end)
		else
			AskPrice(row)
		end
		return
	end
	sell.sel = row
	if sell.all then sell.all.picked = row.key end
	ns.SellSearch(row)
end

function ns.SellAction()
	if sell.page == "stats" then return end
	if sell.page == "auctions" then return ns.OwnAction() end -- check, or one cancel per click (Auctions.lua)
	local row = sell.sel
	if not row then return end
	sell.top = nil
	local p = row.plan or ns.SellPlan(row)
	if not p.price then ns.SellSearch(row) return end
	-- held (vendor verdict, below the floor or the break-even): on to the next item (rounds 21, 22)
	if p.hold and p.rule ~= "yours" or p.waits then return ns.SellSkip(row) end
	ns.SellPost(row, true) -- everything (round 8): a commodity's whole quantity
end

-- "Skip · vendor it" (round 21, Ben): an item valued at the vendor price is marked as handled for
-- this session and the next item is selected and searched, as after a post (ns.SellNext). It stays
-- in the bags for the merchant (Trade.lua's sell button there is unchanged).
-- "Hold · next" (round 22, Ben): a row held below its floor or break-even goes the same way: marked
-- as handled for this session, the next item selected and searched, nothing posted; it stays in
-- the bags for a later session or a market that comes back.
function ns.SellSkip(row)
	row = row or sell.sel
	if not row or sell.posting or (sell.search and not sell.search.auto) then return nil end
	local p = row.plan or ns.SellPlan(row)
	-- one that waits is free again as soon as yours is gone
	if not p.waits then sell.handled[row.key] = true end
	local nextRow = ns.SellNext(row)
	local name = row.link or row.name
	if p.waits then
		ns.SellStatus(nextRow and L["%s: one is up already. Next: %s."]:format(name, nextRow.link or nextRow.name)
			or L["%s: one is up already. All items done."]:format(name))
	elseif p.deOut then
		ns.SellStatus(L["%s: disenchant it (about %s each)."]:format(name, Money(p.deOut)))
	elseif p.vendor then
		if nextRow then
			ns.SellStatus(L["%s: vendor it (%s each). Next: %s."]:format(name, Money(p.vendorPrice or 0), nextRow.link or nextRow.name))
		else
			ns.SellStatus(L["%s: vendor it (%s each). All items done."]:format(name, Money(p.vendorPrice or 0)))
		end
	elseif nextRow then
		ns.SellStatus(L["%s: held, not posted. Next: %s."]:format(name, nextRow.link or nextRow.name))
	else
		ns.SellStatus(L["%s: held, not posted. All items done."]:format(name))
	end
	ns.RefreshWindow()
	return nextRow
end

-- The tooltip of a row: the price and how it comes about (#92 style).
function ns.SellTip(tt, row)
	if row.auctionID then return ns.OwnTip(tt, row) end
	local p = row.plan or ns.SellPlan(row)
	local function Line(label, amount, r, g, b)
		if amount then tt:AddDoubleLine(label, Money(amount), 0.7, 0.7, 0.7, r or 1, g or 1, b or 1) end
	end
	tt:AddLine(" ")
	if row.flip then
		tt:AddLine(L["Market Flips purchase: %d still to sell"]:format(row.flip), 0.88, 0.66, 0.23)
		Line(L["Price paid per unit"], p.paid)
		Line(L["Market value when bought"], p.mv)
	elseif p.robustFrom == "lows" then
		local days = p.robustDays or 0
		Line((days < M.FLOOR_DAYS and L["Market value (daily lows, %d days, not used yet)"]
			or L["Market value (daily lows, %d days)"]):format(days), p.robust)
	else
		Line(L["Market value"], p.mv)
	end
	if p.low then
		Line(p.lowOld and L["Current low (last scan)"] or L["Current low"], p.low)
	elseif not (p.ignored or p.tooHigh) then
		tt:AddDoubleLine(L["Current low"], L["no auctions by other players"], 0.7, 0.7, 0.7, 1, 1, 1)
	end
	if p.ignored then
		tt:AddLine(L["Ignored as an outlier: %s (below half the market value)."]:format(Money(p.ignored)), 0.7, 0.7, 0.7, true)
	end
	if p.tooHigh then
		tt:AddLine(L["Ignored as unrealistic: %s, far above what it is worth."]:format(Money(p.tooHigh)), 0.7, 0.7, 0.7, true)
	end
	Line(L["Vendor price"], p.vendorPrice)
	if p.sub and p.rule ~= "substitute" then tt:AddLine(ns.Groups.SubstituteText(p.sub), 1, 0.82, 0, true) end
	if p.refs then
		tt:AddLine(L["Similar items: %d"]:format(#p.refs), 0.88, 0.66, 0.23)
		for i = 1, math.min(#p.refs, 6) do Line(p.refs[i].name, p.refs[i].value) end
		if #p.refs > 6 then tt:AddLine(L["and %d more"]:format(#p.refs - 6), 0.7, 0.7, 0.7) end
	end
	local learnt = p.learnt and p.rule ~= "yours" and p.rule ~= "substitute" and ns.Groups.Learn.FactorText(p.learnt, row.id, row.name)
	if learnt then tt:AddLine(learnt, 1, 0.82, 0, true) end
	if p.slow and not p.vendor then
		tt:AddLine(L["Slow: under %d%% of your auctions of it sold."]:format(floor(M.SLOW_RATE * 100)), 1, 0.82, 0, true)
	end
	local s = sell.lows[row.key]
	if s and s.ownLow then Line(L["Your cheapest auction"], s.ownLow) end
	if p.history then
		tt:AddDoubleLine(L["Your auctions of it"], ns.HistoryText(p.history), 0.7, 0.7, 0.7, 1, 1, 1)
		local speed = ns.SellSpeed(p.history)
		if speed then tt:AddDoubleLine(L["Sold after, on average"], speed, 0.7, 0.7, 0.7, 1, 1, 1) end
	end
	-- how fast it sells (#87): your own sales per day (#98) and what other players list near the low
	local perDay = ns.SoldPerDay and ns.SoldPerDay(row.id)
	if perDay then
		tt:AddDoubleLine(L["You sell per day"], L["about %.1f"]:format(perDay), 0.7, 0.7, 0.7, 1, 1, 1)
	else
		tt:AddDoubleLine(L["You sell per day"], L["not known yet (3 days of sales needed)"], 0.7, 0.7, 0.7, 0.7, 0.7, 0.7)
	end
	if s and s.near then
		tt:AddDoubleLine(L["Listed near the low by others"], tostring(s.near), 0.7, 0.7, 0.7, 1, 1, 1)
	end
	-- how much this post takes (round 8): everything you have of it
	if row.commodity and p.units > 1 then
		tt:AddLine(L["Posts all %d in one auction."]:format(p.units), 0.7, 0.7, 0.7, true)
	elseif not row.commodity and (row.count or 1) > 1 then
		tt:AddLine(L["%d in your bags: one auction per click; the button stays on this item until all are posted."]:format(row.count), 0.7, 0.7, 0.7, true)
	end
	Line(L["Deposit (%d h)"]:format(ns.SellHours(ns.SellDuration(row.id))), p.postDeposit > 0 and p.postDeposit or nil)
	if p.fees then
		Line(L["Deposits lost so far (%d posts)"]:format(p.feePosts), p.fees, 1, 0.82, 0)
	end
	if p.target then
		Line(p.targetKind == "craft" and L["Your target (crafting tab)"] or L["Your target (purchase)"], p.target)
		if p.below then tt:AddLine(ns.SellBelowText(p), 1, 0.35, 0.35, true) end
	end
	Line(L["Break-even per unit"], p.breakEven)
	if p.floorBy == "yours" then
		Line(L["Your floor per unit"], p.floor)
	elseif p.floorBy == "market" then
		Line(L["Floor per unit (80% of the market value)"], p.floor)
	end
	if p.price then
		local hold = p.hold
		local mark = hold and not p.vendor and (" " .. ns.MARK.loss) or ""
		tt:AddDoubleLine(p.deOut and L["Disenchanting brings about"] or p.vendor and L["A vendor pays per unit"] or L["Price per unit"], Money(p.price) .. mark, 1, 1, 1, 1, 1, 1)
		tt:AddLine(L["Set by: %s"]:format(ns.SellRuleText(p) or "?"), 0.7, 0.7, 0.7, true)
		local from = ns.SellSourceText(p)
		if from then tt:AddLine(from, 1, 0.82, 0, true) end
		if p.rule == "similar" and p.asked then
			tt:AddLine(L["No competition: between what similar items ask (%s) and what your gear of this kind really brought (%s)."]:format(
				Money(floor(p.asked * (p.vendorPrice or 0))), Money(floor(p.sold * (p.vendorPrice or 0)))), 0.8, 0.8, 0.8, true)
		end
		if p.lowered and p.staleHours then
			tt:AddLine(L["Lowered hard from %s: %d hours in the auction house without a sale."]:format(Money(p.unlowered), p.staleHours), 1, 0.82, 0, true)
		elseif p.lowered then
			tt:AddLine(L["Lowered from %s: yours ran out unsold at %s."]:format(Money(p.unlowered), Money(p.lowered)), 1, 0.82, 0, true)
			if p.stepped then
				tt:AddLine((p.fell and L["Nobody else lists it: %d%% less after each try."] or L["Nobody else lists it: %d%% less after every %d tries, never without a margin."])
					:format(floor((p.fell and M.SUNK_STEP or M.STEP) * 100 + 0.5), M.STEP_TRIES), 0.8, 0.8, 0.8, true)
			end
		end
		if p.first then tt:AddLine(L["Not tried yet since you bought it: once at this price, then a merchant or disenchanting."], 1, 0.82, 0, true) end
		if p.arm then
			tt:AddLine(p.arm == "hold" and L["Price test: this one keeps its price."] or L["Price test: this one gets cheaper."], 0.8, 0.8, 0.8, true)
		end
		if p.topped then
			tt:AddLine(L["Lowered from %s: you counted on %s when you bought it, and far above that hardly anything sells."]:format(Money(p.topped), Money(p.counted)), 1, 0.82, 0, true)
		end
		if p.lead then
			tt:AddLine(L["Not lower: others ask more, and a much cheaper one of yours would pull the market price down."], 1, 0.82, 0, true)
		end
		if p.worked then
			tt:AddLine(L["One of yours is up at this price: identical items get one price. Worked out alone: %s."]:format(Money(p.worked)), 0.8, 0.8, 0.8, true)
		elseif p.other and not p.hold then
			tt:AddLine(L["Yours at %s is still up. Cancel it on Your auctions and post it again, so both ask the same."]:format(Money(p.other)), 1, 0.82, 0, true)
		end
		if p.raised then
			tt:AddLine((p.tooHigh and L["Raised from %s: break-even, the deposits until it sells and your minimum profit. The only other price is unrealistic."]
				or L["Raised from %s: break-even, the deposits until it sells and your minimum profit. Nobody else lists it."]):format(Money(p.raised)), 1, 0.82, 0, true)
		end
		if p.rule == "yours" and p.suggested then Line(L["Suggested price"], p.suggested) end
		if p.vendor and p.ahPrice then Line(L["Auction house price left out"], p.ahPrice) end
		if p.fell == "low" then
			tt:AddLine(L["The market fell: for days it has been listed below what it cost you. Better sold now than held."], 1, 0.82, 0, true)
		elseif p.fell then
			local h = p.history ---@type any
			tt:AddLine(L["Bought %d days ago or more, and yours ran out %d times. Better sold for less than held."]:format(M.TIED, h and h.fails or M.PROOFS), 1, 0.82, 0, true)
		elseif p.opened then
			tt:AddLine(L["The market fell: below %s for %d days, so it is no longer held for its usual price."]:format(Money(p.opened), M.TIED), 1, 0.82, 0, true)
		end
		if p.loss then Line(L["Loss per unit"], p.loss, 1, 0.35, 0.35) end
		if hold then tt:AddLine(ns.SellHoldText(p), 1, 0.35, 0.35, true) end
		if p.kept then
			tt:AddLine(L["Not given up: a merchant or disenchanting would lose %s of what you paid for it."]:format(Money(floor(p.kept))), 1, 0.82, 0, true)
		end
		if p.waits then tt:AddLine(ns.SellWaitText(), 1, 0.82, 0, true) end
		local net = floor(p.price * AH_CUT * p.post + 0.5) - p.postDeposit
		if p.vendor then
			Line((p.deOut and L["Disenchanted (%d×)"] or L["At a vendor (%d×)"]):format(p.post), p.price * p.post)
		else
			Line(L["After cut and deposit (%d×)"]:format(p.post), net)
		end
		if p.paid and not p.loss then Line(L["Profit (%d×)"]:format(p.post), net - floor(p.cost * p.post + 0.5), 0.25, 1, 0.25) end
	else
		tt:AddLine(L["No price yet: click to search the current low."], 0.7, 0.7, 0.7, true)
	end
	tt:AddLine(L["Click: search the current low. Right-click: your price."], 0.7, 0.7, 0.7, true)
	tt:AddLine(L["Shift-right-click: your floor."], 0.7, 0.7, 0.7, true)
end

-- Ready to post: searched in this session, and the verdict is an auction house price (not the
-- vendor, not held).
function ns.SellReady(row)
	if not row or row.auctionID or not sell.lows[row.key] then return false end
	local p = row.plan or ns.SellPlan(row)
	return p.price ~= nil and not p.vendor and not p.hold and not p.waits
end

-- How many rows are worth posting and still to do, for the bar for the day (DayBar.lua). Away from the Sell
-- list the bags are read again after they changed, at most every 2 seconds.
function ns.SellTodo()
	if not ns.FeatureOn("sell") then return 0 end
	if db and (db.tab ~= "sell" or not ns.ahOpen) and todoDirty and not (sell.posting or sell.all) and GetTime() - (todoAt or -9) >= 2 then
		-- the similar items behind the prices are read in slices first (178 ms at once, when the auction
		-- house opened on the Snipe page); until then the number of before counts
		local G = ns.Groups
		if G and G.stale and not G.stale.Ready() then return todoCount end
		todoAt, todoDirty = GetTime(), false
		ns.SellScan(true)
	end
	local n = 0
	for _, r in ipairs(sell.rows) do
		if not Done(r) then
			local p = r.plan and r.plan.post and r.plan or ns.SellPlan(r)
			if p.price and not p.vendor and not p.hold then n = n + 1 end
		end
	end
	todoCount = n
	return n
end

-- Selects the top row still to do unless one is selected (the bar's "Next").
function ns.SellTop()
	if not sell.sel and not sell.all and SelectTop() and not sell.lows[sell.sel.key] then ns.SellSearch(sell.sel) end
end

-- Why there is no price to post at, in the price column (Ben, Dec 29: "waits" and "hold" said too little): what is
-- up already, what the price would be below of, and what giving it up brings.
local function NoPrice(p)
	if p.vendor then
		return "|cffb0b0b0" .. (p.deOut and L["disenchant"] .. "|r ~" or L["vendor"] .. "|r ") .. Money(p.price)
	elseif p.hold then
		return "|cffff5555" .. (p.floorBy == "yours" and L["below your floor"] or p.floorBy == "market" and L["below usual price"] or L["below cost"]) .. "|r"
	elseif p.waits then
		return "|cffe0b45a" .. L["%d already listed"]:format(max(p.up or 1, 1)) .. "|r"
	end
end

-- The columns of a row: price (or why there is none), current low, break-even, after cut, units.
function ns.SellColumns(row)
	if row.auctionID then return ns.OwnColumns(row) end
	local p = ns.SellPlanNow(row) -- while the list is drawn: the one SellScan has just sorted it by
	local price = not p.price and "–" or NoPrice(p) or Money(p.price)
	-- a listing left out (far too high or too low): the note under it says that it sets no price
	local left = not p.low and (p.tooHigh or p.ignored)
	local low = p.low and (p.below and ns.MoneyMark(p.low, "loss") or Money(p.low))
		or left and Money(left) or "–"
	-- coin colours and a small arrow (Ben, Dec 24), not the whole number in green
	-- price x units after the 5% cut; the deposit comes back with a sale and is named in the tooltip
	local net = p.price and not p.hold and not p.waits and ns.Gain(floor(p.price * AH_CUT * p.post + 0.5)) or "–"
	-- a link without its name yet ("[]") would show nothing: the row's name until it has one
	local shown = ns.ColouredName(row.link, row.name, row.id)
	return (row.flip and FLIP_ICON or "") .. shown, price, low, Money(p.breakEven), net, row.count .. "×"
end

-- The tab: rows from the bags, the summary and the button.
function ns.SellRefresh()
	sell.pass = (sell.pass or 0) + 1
	local function Place()
		for i, r in ipairs(sell.rows) do if r == sell.sel then return i end end
	end
	-- the selected row stays where it is on screen when a new price sorts the list anew
	local was = sell.sel and Place()
	local rows = ns.SellScan()
	-- the top pick goes with the top of the list when prices or names that arrive sort it anew
	if sell.top and sell.sel == sell.top and not (sell.search or sell.posting) then
		for _, r in ipairs(rows) do
			if not Done(r) then
				if r ~= sell.sel then
					sell.sel, sell.top, was = r, r, nil
					ns.offset = 0
				end
				break
			end
		end
	end
	local now = sell.sel and Place()
	local offset = ns.offset or 0
	if now and (sell.sel == sell.top or sell.sel == sell.auto) then
		-- our pick: the list does not move with it, it is only kept in view
		if now ~= sell.at then RevealRow(sell.sel) end
	elseif now and was and was > offset and was <= offset + (ns.ROWS or 0) then
		ns.offset = max(offset + now - was, 0)
	end
	sell.at = now
	local flips = 0
	for _, r in ipairs(rows) do if r.flip then flips = flips + 1 end end
	return rows, flips
end

---------------------------------------------------------------------------
-- Events of our own frame: the handlers table of VendorFloor.lua stays as it is
---------------------------------------------------------------------------

local function OnEvent(_, event, arg)
	if event == "ITEM_DATA_LOAD_RESULT" or event == "GET_ITEM_INFO_RECEIVED" then
		DataArrived(arg)
	elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" or event == "COMMODITY_SEARCH_RESULTS_ADDED" then
		local s = sell.search
		if s and s.commodity and s.id == arg then SearchAnswered(s) end
	elseif event == "ITEM_SEARCH_RESULTS_UPDATED" or event == "ITEM_SEARCH_RESULTS_ADDED" then
		local s = sell.search
		-- not a late answer for another suffix of the same item
		if s and not s.commodity and type(arg) == "table" and arg.itemID == s.id
			and (not arg.itemSuffix or not s.key.itemSuffix or arg.itemSuffix == s.key.itemSuffix) then SearchAnswered(s) end
	elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
		QuickAnswered()
	elseif event == "AUCTION_HOUSE_AUCTION_CREATED" then
		Posted()
	elseif event == "AUCTION_HOUSE_POST_WARNING" then
		PostWarning()
	elseif event == "BAG_UPDATE_DELAYED" then
		todoDirty = true
		if db and db.tab == "sell" then Later() end
	elseif event == "AUCTION_HOUSE_CLOSED" then
		sell.search, sell.posting, sell.pending, sell.all, sell.opened = nil, nil, nil, nil, nil
		sell.restock = nil
	end
end

if CreateFrame then
	local frame = CreateFrame("Frame")
	for _, e in ipairs({ "COMMODITY_SEARCH_RESULTS_UPDATED", "COMMODITY_SEARCH_RESULTS_ADDED", "ITEM_SEARCH_RESULTS_UPDATED",
		"ITEM_SEARCH_RESULTS_ADDED", "AUCTION_HOUSE_AUCTION_CREATED", "AUCTION_HOUSE_POST_WARNING", "BAG_UPDATE_DELAYED",
		"AUCTION_HOUSE_CLOSED", "ITEM_DATA_LOAD_RESULT", "GET_ITEM_INFO_RECEIVED", "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED",
		"AUCTION_HOUSE_BROWSE_RESULTS_ADDED" }) do
		pcall(frame.RegisterEvent, frame, e)
	end
	frame:SetScript("OnEvent", function(_, e, ...) ns.Timed("sell " .. e, OnEvent, _, e, ...) end)
end

-- For the automated tests; unused in the game.
ns.sellTest = { OnEvent = OnEvent, Coin = Coin }
