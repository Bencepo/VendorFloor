-- VendorFloor: Settings window (BencepoUI) and the Options > AddOns entry.
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.

local _, ns = ...
local floor = math.floor
local db -- the saved variables, set at ADDON_LOADED (ns.SetDB)
ns.ShareDB(function(value) db = value end)
-- from Core.lua
local L, Money, Print, queue = ns.L, ns.Money, ns.Print, ns.queue
local queued = ns.queued
-- from Finds.lua
-- from UI.lua
local AHT, C = ns.AHT, ns.C

---------------------------------------------------------------------------
-- Settings: a window of its own (BencepoUI) that can be dragged anywhere and stays
-- open while you play. Options > AddOns > VendorFloor only points to it. No
-- predicates or proxy getters there: they would run addon code inside Blizzard's
-- options search.
---------------------------------------------------------------------------

local settingsWin

-- A yes/no question in the BencepoUI look. Never StaticPopupDialogs or StaticPopup_Show: the
-- game's popup frames are shared, and once addon code filled one, Blizzard code reading it later
-- (Escape, the character frame) ran tainted by VendorFloor (#115).
local function Ask(key, text, onAccept)
	local UI = _G.LibStub and _G.LibStub("BencepoUI-1.0", true)
	if not (UI and UI.Confirm) then return end
	return UI:Confirm(ns.ui and ns.ui.T, {
		title = "VendorFloor", key = key, text = text,
		accept = YES, cancel = NO, onAccept = onAccept,
	})
end

local function AskForget()
	Ask("forget", L["Forget all purchases VendorFloor still counts as to sell? The ledger of past sales stays."], function()
		ns.ForgetPurchases()
		Print(L["Tracked purchases cleared."])
	end)
end
-- The flip finds leave the list and the check queue; a flip waiting for its buy click is let go.
local function DropFlips()
	ns.DropFinds(nil, "flips")
	for k, d in pairs(queued) do
		if d.mode == "flips" then queued[k] = nil end
	end
	for i = #queue, 1, -1 do
		if queue[i].mode == "flips" then table.remove(queue, i) end
	end
end

local function AskResetFlips()
	Ask("resetFlips", L["Clear the Market Flips price history? Flips need 3 new days of prices afterwards."], function()
		if ns.Market then ns.Market:Reset(db) end
		DropFlips()
		Print(L["Market Flips price history cleared."])
		ns.RefreshWindow()
	end)
end
-- The tabs of the side shown (#113), The other
-- side's tabs are only hidden: switching shows them again as they were.
function ns.LayoutTabs(tabs)
	tabs = tabs or (ns.ui and ns.ui.tabs)
	if not tabs then return end
	local side = ns.Side and ns.Side() or "buy"
	for key, tab in pairs(tabs) do
		if (ns.SideOf and ns.SideOf(key) or "buy") ~= side then tab:Hide() end
	end
	local i, segment = 0, nil
	-- Snipe has no tabs, Crafting shows the Buy side's (Search.lua ns.ShowCraftTabs)
	if side == "buy" then
		for _, mode in ipairs(ns.SIDE_TABS.buy) do if tabs[mode] then tabs[mode]:Hide() end end
		return
	end
	for _, mode in ipairs(ns.SIDE_TABS[side]) do
		local tab = tabs[mode]
		if tab then
			tab:SetShown(true)
			do
				tab:ClearAllPoints()
				segment = tab.segWidth and tab:GetParent() or nil
				if segment then
					-- the menu look: side by side in a row centred in the window
					tab:SetWidth(tab.segWidth)
					tab:SetPoint("LEFT", segment, "LEFT", i, 0)
					i = i + tab.segWidth + 8
				else
					tab:SetPoint("TOPLEFT", 6, -52 - i * 24)
					i = i + 1
				end
			end
		end
	end
	if segment and i > 0 then segment:SetWidth(i - 8) end
end

-- Switch Market Flips of Buy > Groups (once Market Flips) on or off; off, no price history is kept.
function ns.SetFlips(on)
	if not (db and ns.Market) then return end
	ns.Market:EnsureDB(db).marketSettings.enabled = on and true or false
	if not on then
		DropFlips()
		if ns.selected and ns.selected.mode == "flips" then ns.selected = nil end
	end
	ns.LayoutTabs()
	ns.RefreshWindow()
end

-- The macro of the main button on the cursor, to drag onto an action bar: one press, one step. It was
-- called "VF Buy" while it only bought (Ben, Dec 27): that one is renamed, on the bars it stays.
local MACRO, OLD_MACRO = "VF Main Button", "VF Buy"
function ns.RenameBuyMacro()
	if InCombatLockdown() or not (GetMacroIndexByName and GetMacroInfo and EditMacro) then return end
	local index = GetMacroIndexByName(OLD_MACRO)
	if not index or index == 0 or GetMacroIndexByName(MACRO) ~= 0 then return end
	local _, _, body = GetMacroInfo(index)
	if type(body) == "string" and body:match("^%s*/vf buy%s*$") then EditMacro(index, MACRO, nil, "/vf click") end
end
do
	local f = CreateFrame("Frame")
	f:RegisterEvent("PLAYER_ENTERING_WORLD")
	f:SetScript("OnEvent", function() pcall(ns.RenameBuyMacro) end)
end

function ns.CreateBuyMacro()
	if InCombatLockdown() then Print(L["Not in combat."]) return end
	ns.RenameBuyMacro()
	local index = GetMacroIndexByName(MACRO)
	if index == 0 then
		if GetNumMacros() >= (MAX_ACCOUNT_MACROS or 120) then
			Print(L["No free macro slot: delete a general macro first."])
			return
		end
		index = CreateMacro(MACRO, "INV_Misc_Coin_02", "/vf click", nil)
	end
	if index and index > 0 then
		PickupMacro(index)
		Print(L["The macro \"VF Main Button\" is on your cursor: drop it on an action bar. Each press is a click on the main button: buy, post, cancel and so on."])
	end
end

-- Where the key binding is set. The game's options are not opened from here: Settings.OpenToCategory
-- (and ShowUIPanel) from addon code taint the game's panels, so later the Escape menu and the
-- character frame ran tainted by VendorFloor (#115).
function ns.OpenKeyBindings()
	Print(L["Key Bindings > AddOns > VendorFloor > \"Main button\"."])
end

-- Two columns per section (x 16 and 270): a switch label or a slider title stays in its column and
-- never runs under the controls on the right. Too long: the smaller font, then two lines.
local COLUMN = 200   -- room for a switch label (column width minus the switch)
local TITLE = 236    -- room for a slider title
local function FitColumn(fs, room)
	if not (fs and fs.GetStringWidth) then return end
	if fs:GetStringWidth() <= room then return end
	fs:SetFontObject("GameFontHighlightSmall")
	if fs:GetStringWidth() > room then
		fs:SetWidth(room)
		fs:SetJustifyH("LEFT")
		fs:SetWordWrap(true)
	end
end
local function Check(sec, x, y, ...)
	local b = sec:Check(x, y, ...)
	FitColumn(b.label, COLUMN)
	if b.label then b:SetHitRectInsets(0, -(math.min(b.label:GetStringWidth(), COLUMN) + 10), -3, -3) end
	return b
end
local function Slider(sec, x, y, ...)
	local s = sec:Slider(x, y, ...)
	local _, title = s:GetPoint(1)
	if type(title) == "table" and title.GetObjectType and title:GetObjectType() == "FontString" then
		FitColumn(title, TITLE)
	end
	return s
end
ns.SettingsCheck, ns.SettingsSlider = Check, Slider

local function BuildSettings()
	local UI = _G.LibStub("BencepoUI-1.0")
	-- a settings window stays opaque: the style's background has an alpha of 0.97 (for the addon's
	-- own windows), so the settings get a copy at full alpha and nothing of the game shows through
	local bg = C.bg.base or C.bg
	local solidTheme = setmetatable({ bg = { bg[1], bg[2], bg[3], 1 } }, { __index = C })
	settingsWin = UI:CreateWindow({ solid = true,
		name = "VendorFloorSettingsFrame", title = "VendorFloor", addon = "VendorFloor",
		subtitle = ns.VERSION, width = 520, height = 400, theme = solidTheme, accent = C.gold,
		db = db, posKey = "settingsPoint",
		bugUrl = "https://github.com/Bencepo/VendorFloor/issues/new/choose",
		tabs = true, site = "https://bencepo.github.io/vendorfloor/",
	})
	local w = settingsWin
	-- Six tabs (Ben, Dec 27, sketch "VF: Today, item card, settings order"): Flips and Scanning are pages
	-- of Profit, Look and Alerts pages of General, the ignore lists have a tab of their own. A tab or page
	-- saved with the old order opens its new place (the key "share" stays, its label is Prices).
	local pages = type(db.uiPage) == "table" and db.uiPage or nil
	local moved = { flips = "profit", alerts = "general", look = "general" }
	if moved[db.uiTab] then
		db.uiPage = pages or {}
		db.uiPage[moved[db.uiTab]], db.uiTab = db.uiTab, moved[db.uiTab]
	elseif pages and (pages.sell == "ah" or pages.sell == "tooltip") then
		if db.uiTab == "sell" then db.uiTab, pages.general = "general", pages.sell end
		pages.sell = nil
	end
	for _, t in ipairs({ { "general", L["General"], "gear" }, { "buy", L["Buying"], "coin" }, { "profit", L["Snipe"], "target" },
		{ "sell", L["Selling"], "bag" }, { "share", L["Prices"], "users" }, { "hidden", L["Hidden"], "ban" } }) do
		w:Tab(t[1], t[2], t[3])
	end
	-- pages in a tab (BencepoUI 34, Ben's design A: a small switch inside the tab, each page fits)
	local mcfg = ns.Market and ns.Market:EnsureDB(db).marketSettings
	local genPages = w:Tab("general"):SubTabs({ { "ah", L["Auction house"], "gavel" }, { "tooltip", L["Tooltip"], "eye" },
		{ "look", L["Look"], "palette" }, { "alerts", L["Alerts"], "bell" } })
	local profitTabs = { { "mins", L["Minimum profit"], "coin" }, { "scanning", L["Scanning"], "search" }, { "limits", L["Limits"], "clock" } }
	if mcfg then table.insert(profitTabs, 3, { "flips", L["Market Flips"], "chart" }) end
	local profitPages = w:Tab("profit"):SubTabs(profitTabs)
	local sellPages = w:Tab("sell"):SubTabs({ { "sell", L["Sell tab"], "bag" }, { "bags", L["Bags"], "trash" } })
	w:Tab("buy")
	local function percent(v) return v .. " %" end

	-- always visible: buying is one key press, by key binding or macro
	-- always visible: the buy key as a card, then lists and tools as tiles
	local tip = w:Banner(100)
	local card = CreateFrame("Frame", nil, tip, "BackdropTemplate")
	card:SetPoint("TOPLEFT", 0, 0)
	card:SetPoint("TOPRIGHT", 0, 0)
	card:SetHeight(64)
	ns.Flat(card, C.panel, { C.gold[1], C.gold[2], C.gold[3], 0.45 })
	local cap = CreateFrame("Frame", nil, card, "BackdropTemplate") -- the key, drawn as a key cap
	cap:SetPoint("LEFT", 12, 0)
	cap:SetSize(44, 44)
	ns.Flat(cap, C.well, C.gold)
	local capText = cap:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	capText:SetPoint("CENTER", 0, 1)
	capText:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
	local keyHead = card:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	keyHead:SetPoint("TOPLEFT", cap, "TOPRIGHT", 12, -6)
	keyHead:SetText(L["Everything with one key"])
	local keyText = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	keyText:SetPoint("TOPLEFT", keyHead, "BOTTOMLEFT", 0, -4)
	keyText:SetWidth(230)
	keyText:SetJustifyH("LEFT")
	keyText:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
	local bind = tip:Button(L["Set key binding"], 130, ns.OpenKeyBindings,
		L["Shows where to set it in the game's options: Key Bindings > AddOns > VendorFloor."])
	bind:SetParent(card)
	bind:SetPoint("TOPRIGHT", -10, -8)
	local macro = tip:Button(L["Create macro"], 130, ns.CreateBuyMacro,
		L["Creates the macro \"VF Main Button\" (/vf click) and puts it on your cursor, to drop on an action bar. Each press is a click on the main button on screen, the coloured one: buy, post, cancel and so on. The key binding \"Main button\" does the same."])
	macro:SetParent(card)
	macro:SetPoint("TOPRIGHT", -10, -34)
	tip:OnRefresh(function()
		local key = GetBindingKey("VENDORFLOOR_BUYNEXT")
		local name = key and (GetBindingText and GetBindingText(key) or key)
		capText:SetText(name or "?")
		cap:SetWidth(math.max(44, capText:GetStringWidth() + 18))
		keyText:SetText(name and L["%s clicks the main button on screen: buy, post, cancel and so on."]:format(name)
			or L["Set a key binding or put the macro on an action bar."])
	end)
	-- lists and tools (what the old menu held), as tiles three per row
	tip:Caption(2, -80, L["Lists and tools"])
	local tiles = {}
	for i, e in ipairs(ns.MENU_ENTRIES) do
		tiles[i] = { e[3], e[1], e.feature and function()
			if not ns.FeatureOn(e.feature) then return ns.FeatureOffLine(e.feature) end
			e[2]()
		end or e[2] }
	end
	-- the banner is as tall as all its rows of tiles, so the sections below never lie under them
	local tilesH, tileButtons = tip:Tiles(0, -100, 496, 3, tiles, 54)
	-- what belongs to a feature switched off is greyed
	tip:OnRefresh(function()
		for i, e in ipairs(ns.MENU_ENTRIES) do
			local b = tileButtons and tileButtons[i]
			if b and e.feature then b:SetAlpha(ns.FeatureOn(e.feature) and 1 or 0.4) end
		end
	end)
	tip.h = 100 + tilesH + 4
	tip:SetHeight(tip.h)
	w:Relayout()

	-- collapsible sections: short at first, open what you need (all closed at first)
	-- the sound pickers: every change plays the sound, so you hear what you picked
	local soundTip = L["Game sounds, or your own: sounds of SharedMedia addons appear here too. The mouse wheel scrolls long lists."]
	local function SoundPick(sec, y, label, key, fallback, channel)
		sec:Dropdown(270, y, label, 200, ns.SoundChoices, function() return db[key] end, function(v)
			db[key] = v
			ns.PlayPick(v, fallback, channel)
		end, soundTip)
	end
	local sec = genPages.alerts:Section("alerts", L["Alerts"], 146, "bell")
	Check(sec, 16, -8, L["Alert sound"], L["Play a sound when a new vendor or disenchant find appears."],
		function() return db.sound end, function(v) db.sound = v end)
	-- each alert switch next to its sound (menu audit); the taskbar flash under the find alert it goes with
	Check(sec, 16, -54, L["Watchlist alert"], L["A sound of its own when a watched item is found within your price limit, on the Master channel. The taskbar flashes too if that is on."],
		function() return db.wishSound end, function(v) db.wishSound = v and true or false end)
	Check(sec, 16, -100, L["Sound when ready to click"], L["Short sound each time the Check or Buy button becomes clickable, so you can react at once. Quiet right after your own click."],
		function() return db.readySound end, function(v) db.readySound = v end)
	Check(sec, 16, -32, L["Flash the taskbar"], L["Flash the game's taskbar icon on new finds while the game is in the background."],
		function() return db.flash end, function(v) db.flash = v end)
	SoundPick(sec, -6, L["Find sound"], "findSoundPick", "RAID_WARNING", "SFX")
	SoundPick(sec, -52, L["Watchlist sound"], "wishSoundPick", "ALARM_CLOCK_WARNING_3", "Master")
	SoundPick(sec, -98, L["Ready sound"], "readySoundPick", "READY_CHECK", "Master")

	sec = genPages.look:Section("style", L["Window"], 56, "palette")
	sec:Dropdown(16, -6, L["Style"], 200, function()
		local list = {}
		for _, st in ipairs(ns.STYLES) do list[#list + 1] = { st[1], st[2] } end
		return list
	end, function() return db.style or "logo" end, function(v)
		if v == (db.style or "logo") then return end
		db.style = v
		UI:AskReload(w.T, L["The new style applies after reloading the interface. Reload now?"])
	end, L["Colours of the VendorFloor window and of this window. Applies after reloading the interface."])
	sec:Text(270, -10, L["A new style applies after reloading the interface (/reload)."], 230)
	sec:WindowLook(UI:Look(db))
	-- the minimap switch sits here in every Bencepo addon (menu audit, Dec 25)
	sec = genPages.look:Section("general", L["General"], 32, "gear")
	Check(sec, 16, -8, L["Minimap button"], L["Shows VendorFloor's button at the minimap. The addon menu next to the minimap has it either way."],
		function() return not (db.minimap and db.minimap.hide) end, function(v)
			if v == (db.minimap and db.minimap.hide or false) then ns.ToggleMinimap() end
		end)

	sec = profitPages.scanning:Section("scanning", L["Scanning"], 52, "search")
	Slider(sec, 16, -8, L["Pause between rounds (seconds)"], 1, 120, 1, function() return db.interval end,
		function(v) db.interval = v end, L["How long continuous mode waits before the next round."], 190,
		function(v) return v .. " s" end)

	w:Tab("buy")
	sec = w:Section("groups", L["Groups"], 96, "grid")
	Slider(sec, 270, -8, L["Group search: pause (seconds)"], 5, 300, 5, function() return ns.Groups.LoopPause() end,
		function(v) db.groupLoopPause = v end, L["How long Buy > Groups waits between two rounds of its continuous mode."], 190,
		function(v) return v .. " s" end)
	sec:Dropdown(16, -10, L["Groups list look"], 200, { { "compact", L["Compact"] }, { "classic", L["Classic"] } },
		function() return db.groupLook or "compact" end,
		function(v)
			db.groupLook = v
			ns.RefreshWindow()
		end, L["The list of search groups on Buy > Groups. Compact: one line per group. Classic: folder bands and class colours."])
	Check(sec, 16, -58, L["Show class filter"], L["Chips on top of the compact group list that show one class, or only groups with finds."],
		function() return db.groupClassChips end,
		function(v)
			db.groupClassChips = v
			ns.RefreshWindow()
		end)

	-- the Buy side (#119 5a): a question first when an item costs far more than usual
	Slider(sec, 270, -48, L["Ask before buying far over usual"], 0, 200, 10, function() return db.confirmOver or 50 end,
		function(v) db.confirmOver = v end,
		L["On the Buy side a purchase asks first, with a red warning, when the price per unit is this many percent over VendorFloor's usual price. Every other purchase stays one click. 0 never asks."], 190,
		function(v) return v > 0 and ("+" .. v .. "%") or L["off"] end)

	-- the minimums of each kind of find (Ben, Dec 27): the same fields as in the auction house
	sec = profitPages.mins:Section("profit", L["Minimum profit"], 180, "coin")
	do
		local COLS = { { "unit", 170, L["per unit"] }, { "pct", 288, L["in percent"] }, { "net", 406, L["per find, net"] } }
		local NAMES = { vendor = L["Vendor"], de = L["Disenchant"], flips = L["Market Flips"], craft = L["Crafting"] }
		local ICONS = { vendor = "coin", de = "sparkle", flips = "chart", craft = "layers" }
		for _, c in ipairs(COLS) do sec:Text(c[2], -4, c[3], 108):SetJustifyH("CENTER") end
		for i, kind in ipairs(ns.MIN_ORDER) do
			local y = -22 - (i - 1) * 28
			local icon = UI and UI.ArtTex and UI:ArtTex(sec, UI:Art("VendorFloor"), ICONS[kind], "ARTWORK", 16, sec.T.accent)
			if icon then icon:SetPoint("TOPLEFT", 16, y - 4) end
			local name = sec:Text(40, y - 5, NAMES[kind])
			name:SetFontObject("GameFontHighlight")
			name:SetTextColor(sec.T.text[1], sec.T.text[2], sec.T.text[3])
			for _, c in ipairs(COLS) do
				-- vendor and disenchant finds have the one minimum of the Snipe page (ns.DropHiddenMins)
				if c[1] == "unit" or kind == "flips" or kind == "craft" then
					local box = ns.MinBox(sec, c[1], kind, 108)
					box:SetHeight(24)
					box:SetPoint("TOPLEFT", c[2], y)
					box:SetJustifyH("CENTER")
				end
			end
		end
		sec:OnRefresh(function() ns.ShowMins() end)
	end
	sec:Text(16, -140, L["Groups keep their own minimum, set in each group."], 480)
	sec:Text(16, -158, L["VendorFloor never buys on its own: every purchase is your click or key."], 480)

	sec = profitPages.limits:Section("limits", L["Limits"], 92, "clock")
	Slider(sec, 16, -8, L["Spending limit per session (gold)"], 0, 1000, 10, function() return db.spendLimit or 0 end,
		function(v) db.spendLimit = v end, L["VendorFloor stops buying once this session's purchases reach it. 0 turns it off."], 190,
		function(v) return v > 0 and (v .. " g") or L["off"] end)
	Slider(sec, 270, -8, L["Keep bag slots free"], 0, 40, 1, function() return db.keepSlots or 0 end,
		function(v) db.keepSlots = v end, L["Stops buying when fewer bag slots would stay free. Purchases still in the mail count until you visit the mailbox. 0 turns it off."], 190,
		function(v) return v > 0 and tostring(v) or L["off"] end)
	Slider(sec, 16, -48, L["Max price per purchase"], 0, #ns.MAX_PRICE_STEPS - 1, 1,
		function() return ns.StepIndex(ns.MAX_PRICE_STEPS, db.maxPrice) end,
		function(v)
			db.maxPrice = ns.MAX_PRICE_STEPS[v + 1] or 0
			ns.RefreshWindow()
		end, L["Hides finds whose cheapest purchase costs more, and buys stackable goods only up to it. 0 turns it off."], 190,
		function(v) local c = ns.MAX_PRICE_STEPS[v + 1] or 0; return c > 0 and Money(c) or L["off"] end)
	Slider(sec, 270, -48, L["Units per purchase (stackable goods)"], 0, #ns.MAX_UNIT_STEPS - 1, 1,
		function() return ns.StepIndex(ns.MAX_UNIT_STEPS, db.maxUnits) end,
		function(v) db.maxUnits = ns.MAX_UNIT_STEPS[v + 1] or 0 end,
		L["Buys at most this many units of stackable goods per click. Off buys every unit below the price. Single auctions are sold whole and stay as they are."], 190,
		function(v) local n = ns.MAX_UNIT_STEPS[v + 1] or 0; return n > 0 and (n .. "×") or L["all"] end)

	-- General (menu audit, Dec 25): how VendorFloor shows up in the auction house, and in item tooltips
	sec = genPages.ah:Section("ah", L["Auction house"], 84, "gavel")
	-- where the auction house opens (Ben, Dec 24: Sell > Sell to sell quickly)
	local starts = {}
	for i, e in ipairs(ns.START_TABS or {}) do starts[i] = { e[1], e[2] } end
	-- without the pages switched off
	local function Starts()
		local list = {}
		for _, e in ipairs(starts) do
			local side = ns.START_SIDES[e[1]]
			if not side or ns.SideOn(side) then list[#list + 1] = e end
		end
		return list
	end
	sec:Dropdown(16, -6, L["Start on"], 200, Starts, function()
		local v = ns.StartTab()
		return ns.START_SIDES[v] and not ns.SideOn(ns.START_SIDES[v]) and "profit" or v
	end,
		function(v) db.startTab = v ~= "last" and v or nil end,
		L["The side and page VendorFloor shows when you open the auction house; its tab is selected even when another addon (Auctionator) selects its own. Last used keeps the one you had open."])
	Check(sec, 16, -58, L["Open VendorFloor when the auction house opens"], L["Selects VendorFloor's tab whenever the auction house opens, also with Start on at Last used (then on the page you had open). A click on another tab right away is never undone."],
		function() return db.openVF == true end, function(v) db.openVF = v and true or nil end)
	Check(sec, 270, -14, L["Small tab"], L["Makes the VendorFloor tab in the auction house as narrow as its text, so more addon tabs fit in one row. Unset, it follows Auctionator's \"Small tabs\" setting."],
		function() return AHT.SmallTab() end, function(v)
			db.smallTab = v and true or false
			AHT.SizeTab()
		end)

	-- Features (Ben, Dec 28): what can be switched off, at once; one line here per feature
	local FEATURES = {
		{ "buy", L["Buy"], L["Off: Search, Groups, Crafting and Waylaid go, with their searches, alerts and tooltip lines, and shift-click is the game's own again. Nothing saved is lost."] },
		{ "sell", L["Sell"], L["Off: your bags, your auctions and the statistics go; bags are not read and your auctions are not checked. Sales from the mail are still recorded. Nothing saved is lost."] },
		{ "mail", L["Mailbox"], L["Off: the game's own mail window as always, with a button that collects your purchases. Sales from the mail are still recorded."] },
	}
	local rows = math.ceil(#FEATURES / 2)
	sec = genPages.ah:Section("features", L["Features"], 28 + rows * 26, "grid")
	for i, e in ipairs(FEATURES) do
		local key = e[1]
		Check(sec, i % 2 == 1 and 16 or 270, -8 - floor((i - 1) / 2) * 26, e[2], e[3],
			function() return ns.FeatureOn(key) end, function(v) ns.SetFeature(key, v) end)
	end
	sec:Text(16, -12 - rows * 26, L["Snipe always stays."], 480)

	-- Tooltip: the master switch on top, then each line (#119 item 4; Tooltip.lua)
	local lines = ns.TOOLTIP_LINES or {}
	sec = genPages.tooltip:Section("tooltip", L["Tooltip"], 42 + math.ceil(#lines / 2) * 24 + 6, "eye")
	Check(sec, 16, -8, L["Values in item tooltips"], L["Adds VendorFloor's values to item tooltips: vendor price, the latest auction price and the disenchant value, and your watchlist limit. The switches below pick the lines."],
		function() return db.tooltip end, function(v) db.tooltip = v and true or false end)
	for i, line in ipairs(lines) do
		local key = line[1]
		Check(sec, i % 2 == 1 and 16 or 270, -42 - floor((i - 1) / 2) * 24, line[2], line[3],
			function() return not (db.tipOff and db.tipOff[key]) end,
			function(v)
				db.tipOff = db.tipOff or {}
				db.tipOff[key] = (not v) or nil
			end)
	end

	-- Market Flips: auctions far below their market value (MarketHistory.lua)
	if mcfg then
		sec = profitPages.flips:Section("flips", L["Market Flips"], 156, "chart")
		Check(sec, 16, -8, L["Look for them in the full scan"], L["Buy > Groups > Market Flips: what none of your groups covers (recipes, bags, pets), far below its usual lowest price. No grey items, gear only if you sold it before. VendorFloor keeps a price history for it."],
			function() return mcfg.enabled ~= false end, function(v) ns.SetFlips(v) end)
		Slider(sec, 16, -36, L["Market value window (days)"], 7, 14, 1, function() return mcfg.windowDays end,
			function(v)
				mcfg.windowDays = v
				ns.RefreshWindow()
			end, L["How many recent days the market value is the median of. Fewer days follow price changes faster, e.g. after a patch; more days resist single outliers. Applies to Auctionator's price history too."], 190, function(v) return v .. " d" end)
		local resetFlips = sec:Button(L["Reset flip history"], 200, AskResetFlips,
			L["Clears VendorFloor's Market Flips price history. Your other prices and the ledger stay."])
		resetFlips:SetPoint("TOPLEFT", 270, -40)
		-- thin markets (#95)
		Slider(sec, 16, -76, L["Minimum days of price history"], 3, 14, 1, function() return ns.Market:MinDays(db) end,
			function(v)
				mcfg.minDays = v
				ns.RefreshWindow()
			end, L["Days of price history an item needs before its auctions count as flips. More days keep out thin markets whose market value rests on a few readings."], 190, function(v) return v .. " d" end)
		-- how many count: what the market takes (#95)
		Slider(sec, 16, -116, L["Count what sells in (days)"], 1, 7, 1, function() return ns.Market:VolumeDays(db) end,
			function(v)
				mcfg.volumeDays = v
				ns.RefreshWindow()
			end, L["A flip counts (and buys) only as many units as sell in this many days: your own sales of the item per day where you sell it, else 10% of the units other players list on a day. Applies from the next check of a flip."], 190, function(v) return v .. " d" end)
		Slider(sec, 270, -116, L["Minimum auctions by other players"], 1, 10, 1, function() return ns.Market:MinListings(db) end,
			function(v)
				mcfg.minListings = v
				ns.RefreshWindow()
			end, L["A listing with fewer auctions by other players is a thin market: no flip. Applies from the next check of a flip."], 190)
	end

	-- the Sell tab (#96): duration, undercut (off by default, #119), how far above the current low a flip may go
	sec = sellPages.sell:Section("sell", L["Sell tab"], 154, "bag")
	local function Duration(x, field, label, text, get)
		Slider(sec, x, -8, label, 1, 3, 1, get, function(v)
			db[field] = v
			if ns.ui and ns.ui.sellDur then
				ns.ui.sellDur:Update()
				ns.ui.gearDur:Update()
			end
			ns.RefreshWindow()
		end, text, 190, function(v) return ns.SellHours(v) .. " h" end)
	end
	Duration(16, "gearDuration", L["Post gear for (hours)"],
		L["How long your posts of weapons and armour run: 2, 8 or 24 hours. Most sales come within the first hour, and the newest auction at a price sells first; longer posts cost a higher deposit."], ns.GearDuration)
	Duration(270, "sellDuration", L["Post goods for (hours)"],
		L["How long your posts of materials and everything else run: 2, 8 or 24 hours. Longer posts cost a higher deposit."], ns.SellDuration)
	sec:Dropdown(270, -48, L["Undercut"], 190, {
		{ "off", L["Off: post at the current low"] },
		{ "step", L["One step (1 copper)"] },
		{ 1, "1 %" }, { 2, "2 %" }, { 3, "3 %" }, { 5, "5 %" }, { 10, "10 %" },
	}, function() return ns.SellUndercut() end,
		function(v)
			db.sellUnder = v
			ns.RefreshWindow()
		end, L["Off by default: on WoW Forever the newest auction at the lowest price sells first, so a post at the current low is enough. With an undercut the Sell tab suggests a price that far below it. Never below the floor."])
	Slider(sec, 16, -48, L["Flips: at most above the current low"], 0, 50, 5, function() return ns.SellFlipCap() end,
		function(v)
			db.sellFlipCap = v
			ns.RefreshWindow()
		end, L["A Market Flips purchase is suggested at its market value, but at most this far above the current low. With the low above the market value: at the low."], 190, percent)
	Check(sec, 270, -94, L["Post next"], L["After a post, select the next item in the list that is not held and search its current low. Posting it still takes your click on the button."],
		function() return ns.SellPostNext() end, function(v) db.sellPostNext = v and true or false end)
	Check(sec, 16, -94, L["Scan bags when the Sell tab opens"], L["Searches the current low of every item not searched yet since the game started, one after the other. The button next to the big one stops it."],
		function() return db.sellAutoScan ~= false end, function(v) db.sellAutoScan = v and true or false end)
	Check(sec, 16, -120, L["Gear: one of a kind at a time"], L["Of several identical weapons or pieces of armor one is posted, the others wait until it sold or ran out. More at once do not sell faster and only cost their deposits. Off: every click posts the next one. A price of your own always posts them all."],
		function() return ns.SellOne() end, function(v)
			db.sellOne = v and true or false
			ns.RefreshWindow()
		end)

	-- purchases still to sell: the merchant's sell button and forgetting them (were under Auction house)
	sec = sellPages.sell:Section("purchases", L["Purchases"], 40, "coin")
	Check(sec, 16, -10, L["Sell button at merchants"], L["Shows the steps of the day with the sell button next to the merchant window, while there is something to sell. Off, sell them yourself or with another addon: sales still count in the ledger."],
		function() return db.sellButton ~= false end, function(v) ns.SetSellButton(v) end)
	local forget = sec:Button(L["Forget unsold purchases"], 200, AskForget,
		L["Clears the purchases VendorFloor still counts as to sell, e.g. items you kept or sold elsewhere. Your ledger stays."])
	forget:SetPoint("TOPLEFT", 270, -8)

	-- Bags: the cheapest bag items (#100, Cheapest.lua)
	w:Tab("sell"):Page("bags")
	if ns.CheapSettings then ns.CheapSettings(w) end

	-- Prices (was Sharing, menu audit): both outside price sources, and the Auctionator history import
	w:Tab("share")
	sec = w:Section("community", L["Community prices"], 40, "users")
	Check(sec, 16, -8, L["Share prices in game"], L["Exchanges auction prices with other VendorFloor players of your faction over a hidden addon channel: you send what you see on your auction house (item, price, day) and your most frequent finds, and get theirs. No gold, purchases or ledger. Others see your character name as the sender, as with any addon message. Pauses in combat and instances. A shared price counts from 3 players."],
		function() return db.peerShare == true end, function(v) ns.SetPeerShare(v) end)
	sec:Text(270, -8, L["Prices come from VendorFloor players online now: the more share, the better it works."], 230)
	sec = w:Section("auctionator", "Auctionator", mcfg and 82 or 40, "chart")
	Check(sec, 16, -8, L["Prices from Auctionator"], L["When Auctionator is installed, VendorFloor uses its prices. Market Flips: the median of the daily lows in Auctionator's price history (from 3 days), when it covers more days than VendorFloor's own history; its latest price alone makes no flips. Disenchant materials and the crafting tab: its latest price (at most 3 days old) where VendorFloor has none. Not used for gear."],
		function() return db.useAuctionator ~= false end, function(v)
			db.useAuctionator = v and true or false
			wipe(ns.matCache)
			ns.RefreshWindow()
		end)
	sec:Text(270, -10, ns.AuctionatorAPI() and L["Auctionator found."] or L["Auctionator is not installed."], 230)
	if mcfg then
		-- Auctionator's price history into VendorFloor's own (#97)
		local atrNote = sec:Text(270, -50, "", 230)
		local function ShowImportNote()
			local r = db.atrImport
			if ns.ImportingAuctionator() then
				atrNote:SetText(L["Importing …"])
			elseif r then
				atrNote:SetText(L["Imported %s: %d items, %d days (%s)."]:format(date("%d %b %Y %H:%M", r.at or 0),
					r.items or 0, r.days or 0, r.realm or "?"))
			elseif ns.CanImportAuctionator() then
				atrNote:SetText(L["Not imported yet."])
			else
				atrNote:SetText(L["Auctionator is not loaded."])
			end
		end
		local importAtr = sec:Button(L["Import Auctionator history"], 200, function()
			local ok, why = ns.ImportAuctionator(function()
				ShowImportNote()
				ns.RefreshWindow()
			end)
			if not ok then
				atrNote:SetText(why == "off" and L["Market Flips are off."] or why == "running" and L["Importing …"]
					or L["Auctionator is not loaded."])
			else
				ShowImportNote()
			end
		end, L["Copies Auctionator's price history of this realm (daily lows and listed amounts) into VendorFloor's own Market Flips history, so it keeps working without Auctionator. Days VendorFloor already has keep its own reading. Auctionator's data is only read. Into your faction auction house's history."])
		importAtr:SetPoint("TOPLEFT", 16, -46)
		ShowImportNote()
	end
	-- Hidden: everything the player told VendorFloor to leave out, with the way back (Ben, Dec 27)
	w:Tab("hidden")
	local function Count(t)
		local n = 0
		for _ in pairs(type(t) == "table" and t or {}) do n = n + 1 end
		return n
	end
	local hiddenRows = {
		{ L["Ignored finds"], function() return db.ignore end, ns.ToggleIgnoreList, L["Items Profit never shows as a find."] },
		{ L["Hidden on the Sell tab"], function() return db.sellHidden end, ns.ToggleSellHidden, L["Items the Sell tab leaves out of your bags."] },
		{ L["Ignored recipes"], function() return db.craftHidden and db.craftHidden[ns.CharKey()] end, ns.ToggleIgnoredRecipes, L["Recipes the crafting tab leaves out, per character."] },
		{ L["Ignored bag items"], function() return db.cheapIgnore end, ns.ToggleCheapest, L["Items the list of cheapest bag items leaves out. Restore them with the button in that list."] },
	}
	sec = w:Section("hidden", L["Hidden"], #hiddenRows * 32 + 6, "ban")
	for i, r in ipairs(hiddenRows) do
		local y = -8 - (i - 1) * 32
		local name = sec:Text(16, y - 5, r[1], 300)
		name:SetFontObject("GameFontHighlight")
		name:SetTextColor(sec.T.text[1], sec.T.text[2], sec.T.text[3])
		local open = sec:Button(L["Show"], 150, function() if r[3] then r[3]() end end, r[4])
		open:SetPoint("TOPLEFT", 330, y)
		sec:OnRefresh(function() name:SetText(("%s (%d)"):format(r[1], Count(r[2]()))) end)
	end
	-- footer: Export and Import of the settings (BencepoUI 33)
	w:Footer()
end

function ns.ToggleSettings()
	if not settingsWin then BuildSettings() end
	settingsWin:Toggle()
end

-- Opens the settings on a tab and, with sectionKey, on the page of that section, scrolled to it
-- (e.g. Bags from the Cheapest bag items window; BencepoUI 34 win:ShowSection).
function ns.ShowSettingsTab(tab, sectionKey)
	if not settingsWin then BuildSettings() end
	settingsWin:Show()
	if sectionKey and settingsWin:ShowSection(sectionKey) then return end
	settingsWin:SelectTab(tab)
end

-- Report a bug, What's new and settings strings (BencepoUI 33): the options and the lists the player
-- made (watchlist, ignore lists, hidden items); no histories, ledgers, totals or positions.
local SHARED = { "sound", "wishSound", "readySound", "flash", "findSoundPick", "wishSoundPick", "readySoundPick",
	"interval", "groupBelow", "groupMinProfit", "groupMatPct", "groupLoopPause", "groupLook", "groupClassChips", "minProfit", "minProfitSilver", "deMinProfit",
	"flipMinNet", "craftMinProfit", "craftMinPercent", "craftMinNet",
	"spendLimit", "keepSlots", "maxPrice", "maxUnits", "smallTab", "tooltip", "sellButton", "marketDays",
	"marketSettings", "sellDuration", "gearDuration", "sellUnder", "sellFlipCap", "sellPostNext", "sellOne", "sellAutoScan", "peerShare", "useAuctionator",
	"noDE", "noVendor", "craftOff", "style", "look", "wishlist", "ignore", "hidden", "sellHidden",
	"startTab", "openVF", "confirmOver", "bigOn", "bigProfit", "featureBuy", "featureSell", "featureMail" }
local function RegisterShared()
	local UI = _G.LibStub("BencepoUI-1.0")
	if not (UI and UI.Register and db) then return end
	UI:Register("VendorFloor", { sv = db, theme = C, bugUrl = "https://github.com/Bencepo/VendorFloor/issues/new/choose",
		site = "https://bencepo.github.io/vendorfloor/", whatsNew = ns.WhatsNew,
		share = { version = 1, db = function() return db end, keys = SHARED,
			labels = { wishlist = L["Watchlist"], ignore = L["Ignore list"], look = "Window look" } } })
end

local function RegisterSettings()
	pcall(RegisterShared)
	if not (Settings and Settings.RegisterVerticalLayoutCategory and Settings.RegisterAddOnCategory) then return end
	local category, layout = Settings.RegisterVerticalLayoutCategory("VendorFloor")
	if layout and CreateSettingsButtonInitializer then
		layout:AddInitializer(CreateSettingsButtonInitializer(L["VendorFloor has its own settings window"], L["Open"], function()
			-- the game's options stay open under it: HideUIPanel from addon code taints the game's
			-- panels (as closing the auction house did, BencepoUI minor 14)
			if not settingsWin then BuildSettings() end
			settingsWin:Show()
		end, L["Opens the VendorFloor settings. The window can be dragged anywhere and stays open while you play."], true))
	end
	Settings.RegisterAddOnCategory(category)
end


-- Shared with the files loaded after this one.
ns.RegisterSettings = RegisterSettings
