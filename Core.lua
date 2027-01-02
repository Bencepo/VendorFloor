-- VendorFloor
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Finds auction house listings priced below what a vendor pays and buys them on
-- click or key press. It sends its own auction house queries (and, only if the player
-- agreed, prices over a hidden addon channel: Comm.lua) and shows itself as a tab of the
-- auction house window; other auction addons keep working. Every purchase
-- needs a click or key press of its own.

local ADDON, ns = ...
-- Texts come from Locales.lua. Should it not have loaded (an outdated .toc), English is used.
local L = ns.L or setmetatable({}, { __index = function(_, key) return key end })
ns.GOLD, ns.SILVER, ns.COPPER = ns.GOLD or "g", ns.SILVER or "s", ns.COPPER or "c"
local AH = C_AuctionHouse
local GetMetadata = C_AddOns and C_AddOns.GetAddOnMetadata
local floor = math.floor

ns.VERSION = GetMetadata and GetMetadata(ADDON, "Version") or ""
if ns.VERSION == "" or ns.VERSION:find("^@") then ns.VERSION = "dev" end

local PREFIX = "|cff33ff99VendorFloor:|r "
ns.ROWS = 12 -- rows shown (as many as fit the window, see AHT.Layout)
local ROW_HEIGHT = 22
local SEND_TIMEOUT = 15
local BUY_SILENT = 5       -- seconds a purchase check waits before it tries the other item key or gives up
local keyStyle = {}        -- itemID -> "plain" when gear is only found with the plain item key
local CHECK_TIMEOUT = 1.2  -- seconds a check waits after send before it tries again later
local EMPTY_WAIT = { 0.25, 0.6 } -- seconds after the auction house answered without results: first and second try (ns.EmptyAnswer)
local CACHE_WAIT = 0.35    -- results the auction house already holds come without an event: read them after this
local FULL_COOLDOWN = 15 * 60  -- the auction house allows one full scan every 15 minutes
-- Seconds a full scan waits for the auction house to answer; no other search goes out meanwhile. Ben's log of
-- Dec 29: every answer came within 0.3 s, at 341,000 auctions too, or never (90 s were waited before).
local FULL_WAIT = 3
-- After this many seconds without an answer, read a list already there that is not our own last one.
local FULL_REUSE = 2
local FULL_PER_TICK = 400      -- fallback auctions per tick when debugprofilestop is unavailable

local MARKET_DAYS = 14         -- days of price history kept per item (one value per day)
local AH_CUT = 0.95            -- what a sale on the auction house brings after the 5% cut
local MAX_CHECKS = 150         -- checks per round at most
local TABS = { "vendor", "craft", "sell", "shop" }
-- The window's three sides (#113, #119, Sides.lua). Internal keys: "shop" is the Buy side (the
-- auction house's search, Search.lua), "buy" is the Profit side (a tab per kind of find; it was
-- called Buy before #119, so saved data and the Buy* names keep "buy"), "sell" is Sell with your
-- bags, your auctions and the statistics. db.tab is the tab shown; every Sell page shows as "sell",
-- every Buy tab as "shop".
ns.SIDE_TABS = { buy = { "vendor", "craft" }, sell = { "sell", "auctions", "stats" }, shop = { "shop" } }

local defaults = {
	minPercent = 0,       -- vendor finds: minimum profit in percent of the price (0: off). Every kind has its own
	                      -- minimums (Finds.lua ns.MINS); the others start from these (ns.SplitMins)
	deMargin = 10,        -- disenchant finds: minimum profit in percent of the price (0: off)
	minNet = 0,           -- old: once the net minimum of every kind (Finds.lua ns.SplitMins still reads it)
	flash = true,         -- flash the taskbar icon on new finds while the game is in the background
	tab = "vendor",       -- the tab shown: vendor, de (disenchant), flips (Market Flips), craft or wish
	minProfit = 100,      -- Snipe: least profit of a find, all its units together, in copper: 1 silver
	minEach = 10,         -- Snipe: least profit of one unit, in copper (Ben, Dec 29: 2c each times many units is no find)
	minProfitSilver = 1,  -- the same in silver, for the slider in the settings
	sound = true,         -- sound on a new find
	style = "logo",       -- colours of the window and the settings (UI.lua ns.STYLES); applied at login
	findSoundPick = "kit:RAID_WARNING",          -- which sound (Finds.lua ns.PlayPick): find
	wishSoundPick = "kit:ALARM_CLOCK_WARNING_3", -- watchlist find
	readySoundPick = "kit:READY_CHECK",          -- action button ready
	wishSound = true,     -- sound of its own (and taskbar flash) when a watched item is found within its price limit
	introSeen = false,    -- the first-steps panel was closed once
	readySound = true,    -- short sound each time the action button (Check, Buy, Get quote) becomes clickable
	loop = false,         -- continuous mode: scan again after each round
	interval = 20,        -- seconds between two rounds
	spendLimit = 0,       -- gold that may be spent per session (0: no limit)
	keepSlots = 0,        -- bag slots to keep free, counting purchases still in the mail (0: off)
	maxPrice = 0,         -- copper one purchase may cost at most; finds above it are hidden (0: off)
	maxUnits = 0,         -- units of stackable goods bought per purchase at most (0: all below the price)
	sellButton = true,    -- the steps with the sell button at merchants
	tooltip = true,       -- VendorFloor's values in item tooltips (#119, 8a: on by default)
	useAuctionator = true, -- Auctionator's latest prices where VendorFloor has none of its own (Prices.lua)
	confirmOver = 50,
	bigOn = true,         -- big finds shown at once, the round waits (BigFind.lua, round 23)
	bigProfit = 2500,     -- big find: profit from 25 silver (copper)
	snipeSums = false,    -- the last 7 days and all time under "Bought today" on the Snipe page (Snipe.lua P.Sums)
	snipeGone = true,     -- missed finds stay on the Snipe page for 30 s (Snipe.lua P.GONE)
	groupLoopPause = 30,  -- Buy > Groups, continuous mode: seconds between two rounds
	groupMinProfit = 0,   -- Buy > Groups: the least profit of a find, in copper; a group's own counts when it is higher
	groupTied = 0,        -- Buy > Groups: the most gold in unsold gear of one suffix or one piece without (0: no limit)
	groupBelow = 20,      -- Buy > Groups: a row shows from this many percent below the group price     -- Buy side (#119 5a): ask first when the unit price is this many percent over the usual price (0: never)
	groupLook = "compact", -- Buy > Groups, the list: "compact" or "classic"
	groupClassChips = false, -- Buy > Groups: the class filter chips of the compact list
}
local db
-- Every file keeps db as an upvalue of its own; ns.SetDB updates them all at once.
ns.dbSetters = {}
function ns.ShareDB(setter) ns.dbSetters[#ns.dbSetters + 1] = setter end
function ns.SetDB(value)
	db = value
	for _, set in ipairs(ns.dbSetters) do set(value) end
end

local deals, order = {}, {}   -- confirmed finds: by key and as a sorted list
local queue, queued = {}, {}  -- finds still to be checked (list and by key)
local pendingInfo = {}        -- itemID -> browse results whose item data is still loading
local noOffer = {}            -- deal key -> { price, at }: checked, no buyout below vendor price (e.g. bid-only)
local NO_OFFER_KEEP = 30 * 60  -- seconds such a key is skipped while its browse price stays the same
local pendingBuys = {}        -- auctionID -> item purchase waiting for confirmation
local triedBids = {}          -- auctionID -> true: bought already, or the auction house refused it
local scan = { active = false, seen = 0, round = 0 }
local full = { active = false } -- the full scan (every auction at once)
local craft = {} -- price check of the crafting tab
local buy = {}                -- state of the find being checked or bought
ns.pendingSend, ns.lastSend, ns.sentAt, ns.tries = nil, nil, nil, 0
ns.ahOpen = false
ns.offset = 0
ns.statusText = ""
ns.sideStatus = { buy = "", sell = "", shop = "" } -- the status line of each side (#113, Sides.lua)
ns.refreshSoon = false -- the window is refreshed on the next tick
ns.findsSoon = false -- the same for what shows Snipe's finds (ns.FindsChanged)

-- Scratch tables and hoisted comparators (kept in ns to stay under Lua 5.1's 200-local limit).
ns.viewList = {}
ns.craftView = {}
ns.tabCounts = { vendor = 0, de = 0 }
ns.qScratch = {}
ns.pScratch = {}
ns.CmpDealProfit = function(a, b)
	local pa, pb = a.profit or 0, b.profit or 0
	if pa ~= pb then return pa > pb end
	return a.k < b.k
end
ns.CmpScore = function(x, y) return x.score > y.score end
-- Big finds (BigFind.lua, round 23) go before everything else, the biggest first.
ns.CmpQueue = function(a, b)
	if (a.mode == "group") ~= (b.mode == "group") then return b.mode == "group" end -- vendor finds first
	local ba, bb = ns.BigScore and ns.BigScore(a) or 0, ns.BigScore and ns.BigScore(b) or 0
	if ba ~= bb then return ba > bb end
	-- nil and false both mean "not a commodity": compared raw, nil ~= false made both orders
	-- true, and table.sort stops with "invalid order function for sorting"
	local ca, cb = a.commodity and true or false, b.commodity and true or false
	if ca ~= cb then return not ca end
	local ga, gb = (a.vendor or 0) - (a.price or 0), (b.vendor or 0) - (b.price or 0)
	if ga ~= gb then return ga > gb end
	return (a.k or "") < (b.k or "")
end
ns.CmpListingPrice = function(p, q) return p[1] < q[1] end
ns.CmpDeCount = function(a, b) return a.e.n > b.e.n end

-- The finds of the tab shown, in list order.
-- A find passes the minimums of its kind (per unit, in percent, net: all units; Snipe: net only). These are filters on
-- the list, so a change shows at once in both directions: raised, finds hide; lowered, they come back.
local function Shown(d)
	if ns.OverCap(d) then return false end -- above the max price per purchase (settings)
	if d.mode == "group" then return ns.SnipeGroups.Shown(d) end
	local net = db and ns.GetMin and ns.GetMin(d.mode, "net") or 0
	local gain = d.profit or d.vendor and d.price and d.vendor - d.price
	if net > 0 and gain and gain < net then return false end
	if not (db and ns.Worth and d.price and d.vendor) or d.price <= 0 then return true end
	return ns.Worth(d.vendor, d.price, d.mode)
end

-- The tab a find stands on: Snipe shows those of your groups as well (GroupSnipe.lua).
function ns.TabOf(d) return d.mode ~= "group" and d.mode or "vendor" end

-- tab: that tab's finds instead ("vendor": Snipe's, whichever side shows).
local function View(tab)
	local list = {}
	tab = tab or db and db.tab or "vendor"
	for _, d in ipairs(order) do
		if ns.TabOf(d) == tab and Shown(d) then list[#list + 1] = d end
	end
	if ns.SortList then ns.SortList(list) end
	return list
end

local function Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. msg)
end
ns.Print = Print

local function Money(copper)
	copper = floor(copper or 0)
	local sign = ""
	if copper < 0 then sign, copper = "-", -copper end
	local g, s, c = floor(copper / 10000), floor(copper % 10000 / 100), copper % 100
	local text = sign
	if g > 0 then text = text .. ("|cffffd700%d%s|r "):format(g, ns.GOLD) end
	if g > 0 or s > 0 then text = text .. ("|cffc7c7cf%d%s|r "):format(s, ns.SILVER) end
	return text .. ("|cffeda55f%d%s|r"):format(c, ns.COPPER)
end
ns.Money = Money

-- Marks next to an amount (Ben, Dec 24, one meaning since round 3): the amount keeps its gold,
-- silver and copper colours; next to it at most one small arrow:
--   green, up:  cheaper than usual, or a profit
--   none:       normal (from the usual price up to USUAL_TOLERANCE percent over it), about zero
--   red, down:  more expensive than usual (over the tolerance), or a loss
-- There are no other arrows (no green down, no red up). Red only ever for the symbol, never the number.
local USUAL_TOLERANCE = 10 -- percent over the usual price that still counts as normal (no arrow)
ns.USUAL_TOLERANCE = USUAL_TOLERANCE
do
	local CHEVRON = "Interface\\AddOns\\VendorFloor\\Libs\\BencepoUI\\art\\chevron_down"
	local function arrow(up, r, g, b)
		-- the texture points down; up flips it (top and bottom swapped)
		return ("|T%s:12:12:0:0:32:32:0:32:%d:%d:%d:%d:%d|t"):format(CHEVRON, up and 32 or 0, up and 0 or 32, r, g, b)
	end
	local up, down = arrow(true, 108, 197, 140), arrow(false, 230, 92, 80)
	ns.MARK = {
		up = up, down = down,
		cheaper = up,  -- below the usual price
		gain = up,     -- a profit
		dearer = down, -- over the usual price plus the tolerance
		loss = down,   -- a loss
	}
end
-- Which mark a price gets against the usual price: "cheaper", "dearer" or nil (normal, no history).
function ns.PriceMark(price, usual)
	if not (price and usual and usual > 0) then return nil end
	if price < usual then return "cheaper" end
	if price > usual * (1 + USUAL_TOLERANCE / 100) then return "dearer" end
	return nil
end
-- An amount with its mark: MoneyMark(12345, "cheaper") -> coin colours and a small green up arrow.
function ns.MoneyMark(copper, mark)
	local m = mark and ns.MARK[mark]
	return Money(copper) .. (m and (" " .. m) or "")
end
-- A short amount for tiles and charts (no copper; from 100 gold no silver) in coin colours.
function ns.ShortMoney(copper)
	copper = floor(copper or 0)
	local sign = copper < 0 and "-" or ""
	copper = math.abs(copper)
	local g, s = floor(copper / 10000), floor(copper % 10000 / 100)
	local G, S = ("|cffffd700%d%s|r"):format(g, ns.GOLD), ("|cffc7c7cf%d%s|r"):format(s, ns.SILVER)
	if g >= 100 then return sign .. G end
	if g > 0 then return sign .. G .. " " .. S end
	return sign .. S
end
-- A profit or loss: the amount in coin colours, a green up arrow for a profit, a minus and a red
-- down arrow for a loss, no arrow for zero.
function ns.Gain(copper)
	copper = floor(copper or 0)
	if copper > 0 then return Money(copper) .. " " .. ns.MARK.gain end
	if copper < 0 then return "-" .. Money(-copper) .. " " .. ns.MARK.loss end
	return Money(0)
end

-- Amount without colours, for the input field: "1g 20s 5c"
local function PlainMoney(copper)
	copper = floor(copper or 0)
	local g, s, c = floor(copper / 10000), floor(copper % 10000 / 100), copper % 100
	local parts = {}
	if g > 0 then parts[#parts + 1] = g .. ns.GOLD end
	if s > 0 then parts[#parts + 1] = s .. ns.SILVER end
	if c > 0 or #parts == 0 then parts[#parts + 1] = c .. ns.COPPER end
	return table.concat(parts, " ")
end

-- Reads "5s", "1g 20s", "1.5g", "50c" or a bare number (copper), with the client's coin letters
-- as well (German "50k", Russian "1з 20с 50м"). nil when not readable:
-- negative amounts and text left over ("1g 20", "50k") are refused instead of half-read.
local function ParseMoney(text)
	text = (text or ""):lower()
	if text:find("-", 1, true) then return nil end
	local plain = tonumber(text)
	if plain then return floor(plain) end
	local total, found = 0, false
	-- the client's coin letters become g, s and c (longest first: French "po", "pa", "pc")
	local coins = {}
	for unit, symbol in pairs({ g = ns.GOLD, s = ns.SILVER, c = ns.COPPER }) do
		symbol = type(symbol) == "string" and symbol:lower() or unit
		if symbol ~= unit and symbol ~= "" then coins[#coins + 1] = { symbol, unit } end
	end
	table.sort(coins, function(a, b) return #a[1] > #b[1] end)
	for _, coin in ipairs(coins) do
		text = text:gsub((coin[1]:gsub("%p", "%%%0")), coin[2])
	end
	local rest = text:gsub("(%d+%.?%d*)%s*([gsc])", function(number, unit)
		local value = tonumber(number) or 0
		if unit == "g" then value = value * 10000 elseif unit == "s" then value = value * 100 end
		total, found = total + value, true
		return ""
	end)
	if not found or rest:find("%S") then return nil end
	return floor(total + 0.5)
end
ns.ParseMoney, ns.PlainMoney = ParseMoney, PlainMoney

-- What happened during the last purchases: Menu > Purchase log, for bug reports.
ns.log = {}
function ns.Log(fmt, ...)
	local ok, text = pcall(string.format, fmt, ...)
	ns.log[#ns.log + 1] = ("%s  %s"):format(date("%H:%M:%S"), ok and text or fmt)
	ns.logAt = GetTime()
	if #ns.log > 80 then table.remove(ns.log, 1) end
end

-- Forever's auction house shows "Internal auction error" with purchases that go through.
-- Right after our own bid that red line is taken off the screen; should the purchase really
-- fail, it is shown after all (Tick).
ns.hideDbErrorUntil = 0
function ns.ShowError(msg)
	if UIErrorsFrame and msg then UIErrorsFrame:AddMessage(msg, 1, 0.1, 0.1, 1) end
end
function ns.ExpectDbError() ns.hideDbErrorUntil = GetTime() + 1.5 end
if UIErrorsFrame and hooksecurefunc then
	local function OnErrorShown(_, msg)
		if ns.hideDbErrorUntil == 0 then return end
		if GetTime() >= ns.hideDbErrorUntil then
			ns.hideDbErrorUntil = 0
			return
		end
		if issecretvalue and issecretvalue(msg) then return end
		if msg == ERR_AUCTION_DATABASE_ERROR then
			ns.hideDbErrorUntil = 0
			UIErrorsFrame:Clear()
		end
	end
	if UIErrorsFrame.AddExternalErrorMessage then hooksecurefunc(UIErrorsFrame, "AddExternalErrorMessage", OnErrorShown) end
	hooksecurefunc(UIErrorsFrame, "AddMessage", OnErrorShown)
end

-- The status line. Each side of the window keeps its own (#113): a message of the side not shown
-- waits there until you switch. Without a side it belongs to the side shown.
-- An item quality's colour (0 poor ... 5 legendary) from the game, or nil. Never a colour of our
-- own (Ben, Dec 24: the game's quality colours of WoW Forever).
function ns.QualityRGB(q)
	if type(q) ~= "number" then return nil end
	local get = C_Item and C_Item.GetItemQualityColor
	if get then
		local ok, r, g, b = pcall(get, q)
		if ok and type(r) == "number" then return r, g, b end
	end
	local t = rawget(_G, "ITEM_QUALITY_COLORS")
	t = type(t) == "table" and t[q]
	if type(t) == "table" and type(t.r) == "number" then return t.r, t.g, t.b end
	return nil
end

-- A name in its item quality's colour (group finds, Sell, Your auctions).
function ns.Coloured(name, quality)
	local r, g, b = ns.QualityRGB(quality)
	if not r then return name end
	return ("|cff%02x%02x%02x%s|r"):format(math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5), name)
end

-- The name shown in an item link ("Bandit Cinch of the Monkey"), nil without one.
function ns.LinkName(link) return type(link) == "string" and link:match("|h%[(.-)%]|h") or nil end

-- An item's quality, from its link or ID; nil while its data is not loaded.
function ns.ItemQuality(link, id)
	local get = C_Item and C_Item.GetItemQualityByID
	if get then
		local ok, q = pcall(get, link or id)
		if ok and type(q) == "number" then return q end
	end
	local q = select(3, ns.GetItemInfo(link or id))
	return type(q) == "number" and q or nil
end

-- The name of a row: the link when it brings its own colour (and a name), else in the quality's.
function ns.ColouredName(link, name, id)
	local shown = link and not link:find("%[%]") and link or name
	if not shown or shown:find("^|c") then return shown end
	return ns.Coloured(shown, ns.ItemQuality(link, id))
end

-- Frames of VendorFloor's own that took long, for /vf debug (Ben, Jan 2: SpikeSpotter names the addon, not the
-- function): db.slowLog, the last SLOW_KEEP calls over SLOW_MS ms, with the memory change (falling: the game tidied up).
local SLOW_MS, SLOW_KEEP = 25, 80
function ns.Timed(what, fn, ...)
	local clock = rawget(_G, "debugprofilestop")
	local t0 = clock and clock()
	if type(t0) ~= "number" then return fn(...) end
	local kb = collectgarbage("count")
	fn(...)
	local ms = clock() - t0
	if ms < SLOW_MS or not db then return end
	local log = type(db.slowLog) == "table" and db.slowLog or {}
	db.slowLog = log
	log[#log + 1] = ("%s %s %.0f ms, %+.1f MB, side %s%s"):format(date("%d.%m. %H:%M:%S"), what, ms, (collectgarbage("count") - kb) / 1024,
		tostring(db.tab), full.active and (", full scan " .. tostring(full.phase)) or "")
	while #log > SLOW_KEEP do table.remove(log, 1) end
end

-- A one-line text that never runs out of its room (Ben: texts are never cut): the whole text, the
-- font made smaller (down to 8) only when it does not fit at its size.
-- A redraw mostly finds the same texts: measuring and setting the font again is the dearest part of a row. True when
-- exactly this text stands there, fitted to this width and font; with font, size and width: remembers it.
function ns.Fitted(fs, text, least, font, size, w)
	if font then
		fs.vfFit, fs.vfFitFont, fs.vfFitSize, fs.vfFitW, fs.vfFitBase, fs.vfFitLeast = text, font, size, w, fs.vfSize, least
		return true
	end
	if fs.vfFit ~= text or fs.vfFitBase ~= fs.vfSize or fs.vfFitLeast ~= least or type(fs.vfFitW) ~= "number" then return false end
	if fs:GetText() ~= text then return false end
	local f, s = fs:GetFont()
	return f == fs.vfFitFont and s == fs.vfFitSize and fs:GetWidth() == fs.vfFitW
end

function ns.FitLine(fs, text)
	if not fs then return end
	if ns.Fitted(fs, text or "", 8) then return end
	fs:SetText(text or "")
	if not (fs.GetFont and fs.GetWidth and fs.GetStringWidth) then return end
	local font, size, flags = fs:GetFont()
	if type(size) ~= "number" then return end
	fs.vfSize = fs.vfSize or size
	if font and fs.vfSize and size ~= fs.vfSize then
		fs:SetFont(font, fs.vfSize, flags)
		size = fs.vfSize
	end
	local w = fs:GetWidth()
	if not (font and type(w) == "number" and w > 0) then return end
	-- the unbounded width: GetStringWidth of a cut line can stop at the room's edge
	while ((fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth()) or fs:GetStringWidth()) > w + 0.5 and size > 8 do
		size = size - 1
		fs:SetFont(font, size, flags)
	end
	ns.Fitted(fs, text or "", 8, font, size, w)
end

-- The status line at the bottom: a text too long for it even in the smallest font loses its last
-- sentences instead of ending in "..."; the whole text is in the tooltip then.
local function TooLong(fs)
	if not (fs and fs.GetWidth and fs.GetStringWidth) then return false end
	local w = fs:GetWidth()
	local text = (fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth()) or fs:GetStringWidth()
	return type(w) == "number" and w > 0 and type(text) == "number" and text > w + 0.5
end
function ns.FitStatus(msg)
	local ui = ns.ui
	if not (ui and ui.status) then return end
	msg = msg or ""
	ns.FitLine(ui.status, msg)
	local cut = msg
	while TooLong(ui.status) do
		local shorter = cut:match("^(.+[%.!%?]) .+$")
		if not shorter then break end
		cut = shorter
		ns.FitLine(ui.status, cut)
	end
	ui.statusFull = (cut ~= msg or TooLong(ui.status)) and msg or nil
	if ui.statusFull and not ui.statusTip then
		local tip = CreateFrame("Frame", nil, ui.status:GetParent())
		tip:SetAllPoints(ui.status)
		tip:EnableMouse(true)
		if tip.SetMouseClickEnabled then tip:SetMouseClickEnabled(false) end
		tip:SetScript("OnEnter", function(self)
			if not ui.statusFull then return end
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:AddLine(ui.statusFull, 1, 1, 1, true)
			GameTooltip:Show()
		end)
		tip:SetScript("OnLeave", function(self) if GameTooltip:GetOwner() == self then GameTooltip:Hide() end end)
		ns.TipGone(tip)
		ui.statusTip = tip
	end
	if ui.statusTip then ui.statusTip:SetShown(ui.statusFull ~= nil) end
end

local function SetStatus(msg, side)
	msg = msg or ""
	local shown = ns.Side and ns.Side() or "buy"
	side = side or shown
	ns.sideStatus[side] = msg
	if side ~= shown then return end
	ns.statusText = msg
	ns.FitStatus(msg)
end

-- The character's key in db.recipes and db.craftOff: "Name-Realm". On Forever GetRealmName()
-- can be empty (see Export.lua): the first complete key is kept for the session.
local charKey
local function CharKey()
	if charKey then return charKey end
	local name = UnitName and UnitName("player")
	local realm = GetRealmName and GetRealmName() or ""
	if type(name) == "string" and name ~= "" and name ~= "Unknown" and type(realm) == "string" and realm ~= "" then
		charKey = name .. "-" .. realm
		return charKey
	end
	return (type(name) == "string" and name or "?") .. "-" .. (type(realm) == "string" and realm or "")
end

---------------------------------------------------------------------------
-- Queries: only one at a time, and only once the auction house is ready
---------------------------------------------------------------------------

ns.pendingAt = 0
local SEND_FORCE = 10 -- seconds a query waits for the throttle before it is sent anyway

-- The full scan's request goes first and alone (Ben, Dec 27): nothing else goes out until it was
-- answered, or the auction house drops it without a word.
-- The mouse on the Full scan button does the same for a few seconds: the line is free when the click
-- comes, and the request goes out straight from it (Ben, Dec 28: one sent 0.4 s later got no answer).
local HOVER_HOLD = 6
function ns.FullHover(on) ns.fullHover = on and GetTime() or nil end
function ns.FullFirst()
	if ns.fullHover and GetTime() - ns.fullHover < HOVER_HOLD then return true end
	-- a try of ns.WarmTick on its way
	local warm = ns.fullWarm
	if warm and warm.sent and GetTime() - warm.sent < 1.5 then return true end
	return full and full.active and (full.phase == "sending" or full.phase == "waiting") or false
end

function ns.FlushSend()
	if not ns.pendingSend or ns.FullFirst() or (ns.CancelFirst and ns.CancelFirst())
		or (ns.BuyFirst and ns.BuyFirst()) then return false end
	local now = GetTime()
	if AH.IsThrottledMessageSystemReady() or now - ns.pendingAt > SEND_FORCE then
		local fn = ns.pendingSend
		ns.pendingSend, ns.sentAt = nil, now
		if buy.state == "verifying" then buy.t = now end
		if craft.active and craft.cur then craft.t = now end
		-- the Buy side waits for its answer from now on
		local shop = ns.shop
		if shop and shop.inflight and shop.sentFn == fn then shop.sentAt = now end
		fn()
		return true
	end
	return false
end

local function Send(fn, deferSend)
	ns.pendingSend, ns.lastSend, ns.pendingAt, ns.dropResends = fn, fn, GetTime(), 0
	if not deferSend then ns.FlushSend() end
end

local PRICE_SORT = Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 0
-- Have the commodity results of this item arrived? (APIs missing on a client: no)
local function CommodityReady(id)
	if AH.HasFullCommoditySearchResults and AH.HasFullCommoditySearchResults(id) then return true end
	return AH.GetCommoditySearchResultsQuantity and (AH.GetCommoditySearchResultsQuantity(id) or 0) > 0 or false
end

local SORTS = { { sortOrder = PRICE_SORT, reverseSort = false } }

-- The item list to read: all of it, or one class ({ classID, subClassID }, Sources.lua).
local function BrowseQuery(class)
	local qualities = { "PoorQuality", "CommonQuality", "UncommonQuality", "RareQuality",
		"EpicQuality", "LegendaryQuality", "ArtifactQuality" }
	local classes = class and { { classID = class.classID, subClassID = class.subClassID } } or {}
	local filters = {}
	for _, name in ipairs(qualities) do
		local value = Enum.AuctionHouseFilter and Enum.AuctionHouseFilter[name]
		if value ~= nil then filters[#filters + 1] = value end
	end
	return { searchString = "", minLevel = 0, maxLevel = 0, filters = filters, itemClassFilters = classes, sorts = SORTS }
end


-- Shared with the files loaded after this one.
ns.AH_CUT = AH_CUT
ns.BUY_SILENT = BUY_SILENT
ns.BrowseQuery = BrowseQuery
ns.CACHE_WAIT = CACHE_WAIT
ns.CHECK_TIMEOUT = CHECK_TIMEOUT
ns.EMPTY_WAIT = EMPTY_WAIT
ns.CharKey = CharKey
ns.CommodityReady = CommodityReady
ns.FULL_COOLDOWN = FULL_COOLDOWN
ns.FULL_PER_TICK = FULL_PER_TICK
ns.FULL_REUSE = FULL_REUSE
ns.FULL_WAIT = FULL_WAIT
ns.L = L
ns.MARKET_DAYS = MARKET_DAYS
ns.MAX_CHECKS = MAX_CHECKS
ns.Money = Money
ns.NO_OFFER_KEEP = NO_OFFER_KEEP
ns.ParseMoney = ParseMoney
ns.PlainMoney = PlainMoney
ns.Print = Print
ns.ROW_HEIGHT = ROW_HEIGHT
ns.SEND_TIMEOUT = SEND_TIMEOUT
ns.SORTS = SORTS
ns.Send = Send
ns.SetStatus = SetStatus
function ns.BuyStatus(msg) SetStatus(msg, "buy") end   -- the scan, checks and purchases
function ns.SellStatus(msg) SetStatus(msg, "sell") end -- searches, posts, checks and cancels

-- Features that can be switched off (Settings > General > Features): db.featureBuy, db.featureSell and so
-- on, nil = on. Snipe is always there.
function ns.FeatureKey(key) return "feature" .. key:sub(1, 1):upper() .. key:sub(2) end
function ns.FeatureOn(key) return not (db and db[ns.FeatureKey(key)] == false) end
function ns.ShopStatus(msg) SetStatus(msg, "shop") end -- the Buy side's searches and purchases (#119)
ns.Shown = Shown
ns.TABS = TABS
ns.View = View
ns.buy = buy
ns.craft = craft
ns.deals = deals
ns.defaults = defaults
ns.full = full
ns.keyStyle = keyStyle
ns.noOffer = noOffer
ns.order = order
ns.pendingBuys = pendingBuys
ns.pendingInfo = pendingInfo
ns.queue = queue
ns.queued = queued
ns.scan = scan
ns.triedBids = triedBids

-- A frame that is hidden while its tooltip is up gets no OnLeave: the tooltip goes with it (a page
-- change, a reused row, a closed window).
function ns.TipGone(frame)
	if not frame.HookScript then return end
	frame:HookScript("OnHide", function(self)
		local tip = GameTooltip
		if tip and tip.GetOwner and tip:GetOwner() == self then tip:Hide() end
	end)
end

-- After a list scrolled or redrew (Ben, Dec 24): the tooltip follows the row now under the cursor,
-- and goes when no row is under it any more. rows: the list's row frames (array or table).
function ns.Rehover(rows)
	local tip = GameTooltip
	if not (tip and type(rows) == "table") then return end
	local owner = tip.GetOwner and tip:GetOwner()
	local over, ours
	for _, r in pairs(rows) do
		if type(r) == "table" and r.IsShown then
			if r == owner then ours = true end
			-- IsVisible: a row of a page that is not on screen is "shown" too and would get a tooltip
			-- that nothing takes away
			local seen
			if r.IsVisible then seen = r:IsVisible() else seen = r:IsShown() end
			if not over and seen and r.IsMouseOver and r:IsMouseOver() then over = r end
		end
	end
	if not (ours or (over and not tip:IsShown())) then return end
	if ours then tip:Hide() end
	local enter = over and over.GetScript and over:GetScript("OnEnter")
	if enter then enter(over) end
end
