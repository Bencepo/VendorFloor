-- lua5.1 tools/layout/pages.lua OUT [locale]   (from the repository's folder)
-- Builds the windows of the addon with geometry.lua and writes what is on each page to OUT/<page>.json.
package.path = "./?.lua;" .. package.path
local wow = require("tests.helpers.wow")
local G = require("tools.layout.geometry")
local widths = dofile("tools/layout/widths.lua")
local out, locale = arg[1] or "/tmp/layout", arg[2] or "enUS"

local files, inCore = {}, false
for line in io.lines("VendorFloor.toc") do
	line = line:gsub("%s+$", ""):gsub("\\", "/")
	if line == "Core.lua" then inCore = true end
	if line:match("%.lua$") and (not inCore or line == "VendorFloor.lua") then files[#files + 1] = line end
	if line == "VendorFloor.lua" then inCore = false end
end

local timers, now = {}, os.time()
local bags = {}
local names = { "Dream Dust", "Greater Eternal Essence", "Gothic Plate Leggings of the Knight", "Duskwoven Turban of Shadow Wrath", "Truesilver Bar", "Runecloth", "Mithril Bar" }
local owned, mails = {}, {}
local ns, env = wow.Load("VendorFloor", files, function(e)
	e.LibStub, e.strmatch = false, string.match
	G.New(e, widths)
	e.GetLocale = function() return locale end
	e.VendorFloorDB, e.VendorFloorCharDB = {}, {}
	e.Enum = { BagIndex = { ReagentBag = 5 }, AuctionStatus = { Active = 0, Sold = 1 } }
	e.GetBindingKey = function() return nil end
	e.C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end, NewTicker = function() return {} end }
	e.UnitName = function() return "Bencepo", "Balachnie" end
	e.UnitNameUnmodified, e.UnitClass, e.UnitLevel = e.UnitName, function() return "Druid", "DRUID" end, function() return 46 end
	e.UnitFactionGroup, e.GetRealmName, e.GetMoney = function() return "Horde", "Horde" end, function() return "Realm" end, function() return 3000000 end
	e.RAID_CLASS_COLORS = { ROGUE = { r = 1, g = 0.96, b = 0.41 }, DRUID = { r = 1, g = 0.49, b = 0.04 }, PRIEST = { r = 1, g = 1, b = 1 } }
	e.IsShiftKeyDown = function() return false end
	e.GetCursorPosition = function() return 0, 0 end
	e.GameTooltip = { GetOwner = function() end, IsShown = function() return false end, SetOwner = function() end, Hide = function() end, Show = function() end,
		SetText = function() end, AddLine = function() end, AddDoubleLine = function() end, HookScript = function() end, IsForbidden = function() return false end }
	for i, n in ipairs(names) do
		e.items[1000 + i] = { name = n, quality = i % 3 + 1, sell = 700 * i, stack = (i == 3 or i == 4) and 1 or 20, classID = (i == 3 or i == 4) and 4 or 7, equipLoc = (i == 3 or i == 4) and "INVTYPE_LEGS" or "", ilvl = 40 }
		bags[i] = { itemID = 1000 + i, stackCount = i == 3 and 1 or 5, quality = 2 }
	end
	e.C_Container = { GetContainerNumSlots = function(b) return b == 0 and #bags or 0 end, GetContainerNumFreeSlots = function() return 9, 0 end,
		GetContainerItemInfo = function(_, i)
			local x = bags[i]
			if x then x.hyperlink = select(2, e.GetItemInfo(x.itemID)) return x end
		end, GetContainerItemLink = function(_, i) return bags[i] and select(2, e.GetItemInfo(bags[i].itemID)) end,
		GetContainerItemID = function(_, i) return bags[i] and bags[i].itemID end }
	e.C_AuctionHouse = setmetatable({
		MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end,
		IsThrottledMessageSystemReady = function() return true end, GetNumReplicateItems = function() return 0 end,
		GetNumOwnedAuctions = function() return #owned end, GetOwnedAuctionInfo = function(i) return owned[i] end,
		GetItemCommodityStatus = function() return 2 end,
		CalculateCommodityDeposit = function() return 50 end, CalculateItemDeposit = function() return 50 end,
		GetItemKeyInfo = function(k) local n, _, q = e.GetItemInfo(k.itemID) return { itemName = n, quality = q, isCommodity = false, iconFileID = 1 } end,
		GetNumCommoditySearchResults = function() return 0 end, GetNumItemSearchResults = function() return 0 end, GetBrowseResults = function() return {} end,
		HasFullBrowseResults = function() return true end,
	}, { __index = function() return function() end end })
	for i = 1, 7 do
		owned[i] = { auctionID = i, itemKey = { itemID = 1000 + i, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, quantity = 1, buyoutAmount = 12345 * i, status = i == 7 and 1 or 0, timeLeftSeconds = 3000 }
	end
	e.AuctionHouseFrame = e.CreateFrame("Frame", "AuctionHouseFrame", e.UIParent)
	e.AuctionHouseFrame.shown = false
	e.MailFrame = e.CreateFrame("Frame", "MailFrame", e.UIParent)
	e.MailFrame:SetSize(384, 512)
	e.MailFrame:SetPoint("TOPLEFT", 60, -60)
	local subj = { "Hello", "Auction expired: Runecloth", "Auction cancelled: Mithril Bar" }
	e.AUCTION_EXPIRED_MAIL_SUBJECT, e.AUCTION_REMOVED_MAIL_SUBJECT = "Auction expired: %s", "Auction cancelled: %s"
	e.GetInboxNumItems = function() return 3, 3 end
	e.GetInboxHeaderInfo = function(i) return "", "", i == 1 and "Arne Smith" or "Auction House", subj[i], i == 1 and 52000 or 0, 0, 20, 1, false, false, false, i == 1 end
	e.GetInboxInvoiceInfo = function() end
	e.GetInboxItem = function(i, a) if a == 1 then return names[5 + i % 2], 1006, 1, 5 end end
	e.GetInboxItemLink, e.GetInboxText = function() end, function() return "Here is the dust for your enchanting.\n\nArne" end
	e.C_Mail = { IsCommandPending = function() return false end, CanCheckInbox = function() return false end }
	e.GetSendMailItem = function(i) if i <= 3 then return names[i], 1000 + i, 1, 5 end end
	e.GetSendMailItemLink, e.GetSendMailPrice = function() end, function() return 90 end
	e.CursorHasItem = function() return false end
	e.ItemLocation = { CreateFromBagAndSlot = function(_, b, i) return { bag = b, slot = i, id = bags[i] and bags[i].itemID, IsValid = function() return true end, GetBagAndSlot = function() return b, i end } end }
	e.GetItemQualityColor = function() return 1, 1, 1, "ffffffff" end
	e.ITEM_QUALITY_COLORS = { [0] = { r = 0.6, g = 0.6, b = 0.6 }, { r = 1, g = 1, b = 1 }, { r = 0.1, g = 1, b = 0 }, { r = 0, g = 0.4, b = 0.9 }, { r = 0.6, g = 0.2, b = 0.9 } }
end)
local function Drain()
	for _ = 1, 6 do
		local list = timers
		timers = {}
		for _, fn in ipairs(list) do local ok, err = pcall(fn) if not ok then io.stderr:write("timer: ", tostring(err), "\n") end end
	end
end
ns.test.Init()
local db = ns.db
db.introSeen, db.intro = true, true
Drain()
env.now = 1000

local function Str(s) return '"' .. tostring(s):gsub('[%c\\"]', function(c) return ("\\u%04x"):format(c:byte()) end) .. '"' end
local function Num(v) return v == v and math.abs(v) < 1e6 and ("%.2f"):format(v) or "0" end
local function Colour(c) if not c or type(c[1]) ~= "number" then return "null" end return ("[%.3f,%.3f,%.3f,%.3f]"):format(c[1], c[2] or 0, c[3] or 0, type(c[4]) == "number" and c[4] or 1) end

local function Dump(name, root)
	Drain()
	if not (root and root.points) then io.stderr:write(name, ": no window\n") return end
	local rows = {}
	local function Clip(o)
		local p = o.parent
		while p and p ~= env.UIParent do if p.clip then return G.Rect(p) end p = p.parent end
	end
	local function Add(o, extra)
		local r = G.Rect(o)
		if not r then return end
		local c = Clip(o)
		rows[#rows + 1] = ('{"n":%d,"p":%d,"kind":%s,"r":[%s,%s,%s,%s]%s%s}'):format(o.n, o.parent and o.parent.n or 0, Str(o.otype), Num(r[1]), Num(r[2]), Num(r[3]), Num(r[4]),
			c and (',"clip":[%s,%s,%s,%s]'):format(Num(c[1]), Num(c[2]), Num(c[3]), Num(c[4])) or "", extra)
	end
	local function Walk(f)
		if not f.shown or type(f.alpha) == "number" and f.alpha <= 0 then return end
		Add(f, (',"bg":%s,"edge":%s,"enabled":%s,"click":%s'):format(Colour(f.bgc), Colour(f.edge), tostring(f.enabled ~= false), tostring(f.scripts.OnClick ~= nil)))
		for _, layer in ipairs({ "BACKGROUND", "BORDER", "ARTWORK", "OVERLAY" }) do
			for _, o in ipairs(f.regions) do
				if o.shown and (o.layer or "OVERLAY") == layer and not (type(o.alpha) == "number" and o.alpha <= 0) then
					if o.otype == "FontString" then
						if o.text ~= "" then
							Add(o, (',"text":%s,"raw":%s,"size":%s,"jh":%s,"tw":%s,"lines":%d,"col":%s,"own":%s,"title":%s'):format(Str(G.Plain(o.text)), Str(o.text), Num(o.size or 12), Str(o.jh or "CENTER"),
								Num(G.Measure(o)), G.Lines(o, o:GetWidth()), Colour(o.color or (o.gold and { 1, 0.82, 0 }) or (o.muted and { 0.6, 0.57, 0.5 }) or { 1, 1, 1 }), tostring(f.fs == o), (o.font and tostring(o.font):find("Cinzel")) and "true" or "false"))
						end
					elseif o.tex or o.solid then
						Add(o, (',"tex":%s,"vc":%s'):format(Str(o.tex or ""), Colour(o.vc)))
					end
				end
			end
		end
		if f.otype == "EditBox" and f.text ~= "" then
			local r = G.Rect(f)
			if r then rows[#rows + 1] = ('{"n":0,"p":%d,"kind":"FontString","r":[%s,%s,%s,%s],"text":%s,"raw":"","size":12,"jh":"LEFT","tw":10,"lines":1,"col":[1,1,1,1],"own":false,"edit":true}'):format(f.n, Num(r[1] + 8), Num(r[2]), Num(r[3]), Num(r[4]), Str(f.text)) end
		end
		local kids = {}
		for i, c in ipairs(f.children) do if c.parent == f then kids[#kids + 1] = { c, c:GetFrameLevel(), i } end end
		table.sort(kids, function(a, b) if a[2] ~= b[2] then return a[2] < b[2] end return a[3] < b[3] end)
		local seen = {}
		for _, c in ipairs(kids) do if not seen[c[1]] then seen[c[1]] = true Walk(c[1]) end end
	end
	Walk(root)
	local h = assert(io.open(out .. "/" .. name .. ".json", "w"))
	h:write("[", table.concat(rows, ",\n"), "]")
	h:close()
end

local function Try(name, fn)
	local ok, root = xpcall(fn, function(e) return debug.traceback(e, 2) end)
	if not ok then io.stderr:write(name, ": ", tostring(root), "\n") return end
	ok, root = xpcall(function() Dump(name, root) end, function(e) return debug.traceback(e, 2) end)
	if not ok then io.stderr:write(name, " (dump): ", tostring(root), "\n") end
end

db.chars = { ["benscout balachnie"] = { name = "Benscout Balachnie", class = "ROGUE", level = 7, faction = "Horde" }, ["bensept balachnie"] = { name = "Bensept Balachnie", class = "PRIEST", level = 60, faction = "Horde" } }
db.mailLog = { { to = "Benscout Balachnie", from = "Bencepo Balachnie", at = now }, { to = "Arne Smith", from = "Bencepo Balachnie", at = now } }
db.recentSearches, db.searchHistory = { "Runecloth" }, { { term = "Runecloth", at = now }, { term = "Dream Dust", at = now - 4000 } }
db.wishlist = { [1001] = 500 }
db.shoppingLists = db.shoppingLists or {}

-- the main window on its own, as at the auction house
ns.ahOpen = false
Try("main_snipe", function() db.tab = "vendor" ns.ShowWindow() ns.ahOpen = true ns.Refresh() return ns.ui end)
Try("main_snipe_find", function()
	for i = 1, 4 do
		local id = 1000 + i
		local d = { k = "vendor|" .. id .. ":0:0", key = env.C_AuctionHouse.MakeItemKey(id), id = id, mode = "vendor", name = names[i], link = select(2, env.GetItemInfo(id)), icon = 1,
			price = 300 * i, sell = 700 * i, value = 700 * i, vendor = 700 * i, qty = i, count = i, units = i, profit = 400 * i * i, checked = true, checkedAt = env.now, at = env.now, unit = 300 * i }
		ns.deals[d.k] = d
		ns.order[#ns.order + 1] = d
	end
	ns.Refresh()
	return ns.ui
end)
-- today's purchases with the last 7 days and all time (Settings > Snipe)
Try("main_snipe_groups", function()
	db.snipeGroups, db.groups, db.loop = true, { { name = "Platte 40-49", type = "a:4", samples = {} } }, true
	ns.SnipeGroups.Shown, ns.SnipeGroups.Line = function() return true end, function() return "group prices from 11:02" end
	local d = ns.order[1]
	d.mode, d.name, d.link, d.profit = "group", "Glorious Sabatons of the Bear", "|cff1eff00|Hitem:14972|h[Glorious Sabatons of the Bear]|h|r", 999999
	d.c = { price = 24900, group = db.groups[1], id = d.id, name = d.name }
	if ns.order[3] then ns.order[3].mode, ns.order[3].c = "group", { price = 81000 } end
	ns.Refresh() return ns.ui
end)
for _, x in ipairs(ns.order) do x.mode = "vendor" end
db.snipeGroups, db.groups, db.loop = nil, nil, nil
Try("main_snipe_sums", function()
	db.snipeSums, db.snipeBoughtOpen = true, true
	for i = 1, 3 do ns.RecordBuy(1000 + i, 1, 300 * i, 9000 * i, "vendor", names[i]) end
	db.total = { buys = 1240, spent = 1000, value = 1636500 }
	ns.Refresh()
	return ns.ui
end)
db.snipeSums, db.snipeBoughtOpen = false, nil
-- missed finds below the ones to buy, and with nothing to buy
Try("main_snipe_gone", function()
	local at = env.GetTime()
	for i, x in ipairs({ { "Conk Hammer", 19000, 32298, 24 }, { "Naga Scale", 1430, 1650, 11 }, { "Small Silk Pack", 1500, 2000, 3 } }) do
		table.insert(ns.Snipe.gone, 1, { k = "gone" .. i, id = 5000 + i, name = x[1], price = x[2], vendor = x[3], count = 1, at = at - x[4] })
	end
	ns.Refresh()
	return ns.ui
end)
Try("main_snipe_gone_only", function()
	for i = #ns.order, 1, -1 do ns.RemoveDeal(ns.order[i], true) end
	ns.selected, db.loop, ns.scan.nextAt = nil, true, env.GetTime() + 4
	ns.Refresh()
	return ns.ui
end)
Try("sell_bags", function() ns.SetSide("sell") ns.SetSellPage("sell") ns.Refresh() return ns.ui end)
Try("sell_auctions", function() ns.SetSellPage("auctions") ns.ownTest.ReadNow() ns.Refresh() return ns.ui end)
Try("sell_stats", function() ns.SetSellPage("stats") ns.Refresh() return ns.ui end)
Try("sell_stats_sells", function() db.statsView = "sells" ns.RefreshStats(true) return ns.ui end)
Try("buy_search", function() ns.SetSide("shop") ns.ShowBuyTab("Search") ns.Refresh() return ns.ui end)
-- results of one item in several suffixes: the suffix under the name
Try("buy_results", function()
	local S, R = ns.shop, {}
	for i, text in ipairs({ "of the Monkey", "of the Tiger", "of Frozen Wrath", "", "of Nature Protection" }) do
		local suffix = text ~= "" and 14300 + i or 0
		R[i] = { id = 1003, key = { itemID = 1003, itemLevel = 17, itemSuffix = suffix, battlePetSpeciesID = 0 }, quality = 2,
			name = select(1, env.GetItemInfo(1003)) .. (text ~= "" and " " .. text or ""), level = 17, qty = i, unit = 1500 * i, facts = true }
	end
	S.results, S.queryAt, S.full = R, 1, true
	ns.Refresh()
	return ns.ui
end)
ns.shop.results = {}
Try("buy_item_goal", function()
	local S = ns.shop
	S.sel = { id = 1003, key = { itemID = 1003, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, name = names[3], commodity = false }
	S.listings = { { auctionID = 1, unit = 420, buyout = 420, qty = 14, per = 1 }, { auctionID = 2, unit = 425, buyout = 425, qty = 80, per = 1 } }
	S.pick = S.listings[1]
	S.SetQty(75)
	S.goal.got, S.goal.first = 12, 420
	S.GoalStatus()
	ns.Refresh()
	return ns.ui
end)
ns.shop.Back()
for _, tab in ipairs(ns.BuyTabOrder) do
	Try("buy_" .. tab:gsub("%W", ""), function() ns.ShowBuyTab(tab) ns.Refresh() return ns.ui end)
end
Try("buy_groups_de", function()
	local G = ns.Groups
	ns.ShowBuyTab("Groups")
	local all = {}
	for i, n in ipairs({ 12, 1, 3 }) do
		all[i] = { id = 1000 + i + 1, name = names[i + 1], unit = 1800 * i, price = 5600 * i, profit = 3800 * i, de = true, quality = 2, level = 40,
			vendor = 500, offers = { 1800 * i, n }, qty = i == 1 and 20 or n, key = { itemID = 1000 + i + 1 }, group = G.Own.de }
	end
	local view, now = G.ViewNow, G.Now
	G.ViewNow, G.Now, G.sel = function() return all, 0, {} end, function(c) return c.unit end, G.Own.de
	ns.Refresh()
	G.Refresh()
	G.ViewNow, G.Now, G.sel = view, now, nil
	return ns.ui
end)
if ns.Waylaid then
	Try("buy_waylaid_more", function() return ns.ui end)
end
Try("buy_craft", function() ns.ShowCraft() ns.Refresh() return ns.ui end)
-- extra windows
Try("mail_inbox", function() ns.Mailbox.OnEvent("MAIL_SHOW") return ns.Mailbox.win end)
Try("mail_letter", function() ns.MailLetter.Open(1) return ns.Mailbox.win end)
Try("mail_send", function() ns.MailSend.OnEvent("MAIL_SHOW") ns.Mailbox.ShowPage("send") return ns.Mailbox.win end)
Try("today", function() ns.ToggleToday() return env.VendorFloorToday end)
Try("card", function() ns.ShowCard({ id = 1003, name = names[3], link = select(2, env.GetItemInfo(1003)) }) return env.VendorFloorItemCard end)
Try("ignore", function() ns.ToggleIgnoreList() return env.VendorFloorIgnoreFrame end)
Try("sellhidden", function() ns.ToggleSellHidden() return env.VendorFloorSellHiddenFrame end)
Try("ignoredrecipes", function() ns.ToggleIgnoredRecipes() return env.VendorFloorIgnoredRecipesFrame end)
Try("copy", function() ns.ShowCopy("Purchase log", "text") return env.VendorFloorCopyFrame end)
Try("export", function() ns.ShowExport() return env.VendorFloorExportFrame end)
Try("cheapest", function() ns.ToggleCheapest(true) for k, v in pairs(env) do if type(k) == "string" and k:find("Cheap") and type(v) == "table" and v.points then return v end end end)
Try("basket", function() ns.ToggleBasket() for k, v in pairs(env) do if type(k) == "string" and k:find("Basket") and type(v) == "table" and v.points then return v end end end)
Try("intro", function() ns.ShowIntro(true) for k, v in pairs(env) do if type(k) == "string" and k:find("VendorFloorIntro") and type(v) == "table" and v.points then return v end end end)
Try("group_edit", function() ns.Groups.Edit(nil) return env.VendorFloorGroupFrame end)
Try("mat_edit", function() ns.Groups.Edit(nil, nil, "mat") return env.VendorFloorMatFrame end)
Try("mini", function() return env.VendorFloorMiniFrame end)
-- settings
Try("set_open", function() ns.ToggleSettings() return env.VendorFloorSettingsFrame end)
local win = env.VendorFloorSettingsFrame
for _, tab in ipairs(type(win) == "table" and win.tabs or {}) do
	if tab.pages and tab.pages[1] then
		for _, page in ipairs(tab.pages) do Try("set_" .. tab.key .. "_" .. page.key, function() win:SelectPage(tab.key, page.key) return win end) end
	else
		Try("set_" .. tab.key, function() win:SelectTab(tab.key) return win end)
	end
end
