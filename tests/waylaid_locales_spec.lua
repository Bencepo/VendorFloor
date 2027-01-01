local wow = require("tests.helpers.wow")

describe("Waylaid names in the client language", function()
	local function loadFor(locale)
		local ns, env = wow.Load("VendorFloor", {
			"Locales.lua", "Locales.ruRU.lua", "MarketHistory.lua", "VendorFloor.lua", "Lists.lua",
			"Tooltip.lua", "BuyKit.lua", "Shopping.lua", "History.lua",
			"WaylaidStatic.lua", "WaylaidData.lua", "WaylaidRoute.lua", "Waylaid.lua",
		}, function(e)
			e.VendorFloorDB, e.VendorFloorCharDB = {}, {}
			e.GetLocale = function() return locale end
			e.UnitFactionGroup = function() return "Alliance" end
		end)
		ns.test.Init()
		ns.Waylaid.DB()
		return ns.Waylaid, ns, env
	end

	local function find(rows, id)
		for _, row in ipairs(rows) do if row.itemID == id then return row end end
		error("missing row " .. id)
	end

	it("prefers client names without changing the catalog, quantities, prices or search IDs", function()
		local W, ns, e = loadFor("ruRU")
		local c = W.DB().crates["i:248686"]
		local name = "Перехваченный ящик: травы подмастерья"
		e.items[248686], e.items[2453] = { name = name }, { name = "Синячник" }
		e.items[3355] = { name = "Дикий сталецвет" }
		W.listings[2453] = { a = { { 100, 50 } }, at = e.time() }
		W.uiTest.view.open[c.key] = true
		local rows = W.uiTest.BuildRows("crate")
		local crate, mat = find(rows, 248686), find(rows, 2453)
		assert.equal("Травы подмастерья", crate.cells[1])
		assert.equal(name, crate.tip()[1])
		assert.equal("10× Синячник", crate.cells[2])
		assert.equal("10× Синячник", mat.cells[1])
		assert.equal("Синячник", mat.tip()[2][1])
		assert.same({ "Дикий сталецвет", ns.L["no price yet: run the fast scan"] }, find(rows, 3355).tip()[2])
		local opened
		ns.BuySearchItem = function(id) opened = id end
		mat.onClick()
		assert.equal(2453, opened)
		assert.equal("Waylaid Crate: Journeyman Herbs", c.name)
		assert.equal("Journeyman", c.tier)
		assert.equal(1000, (W.Cost(2453, 10)))
	end)

	it("keeps price ages short in Russian rows and detailed in material tooltips", function()
		local W, _, e = loadFor("ruRU")
		e.items[2453] = { name = "Синячник" }
		W.listings[2453] = { a = { { 100, 50 } }, at = e.time() - 42 * 60, full = true }
		W.uiTest.view.open["i:248686"] = true
		local rows = W.uiTest.BuildRows("crate")
		assert.equal("Полн. 42 мин", find(rows, 248686).subs[3])
		assert.truthy(find(rows, 2453).tip()[2][2]:find("полный скан - 42 мин. назад", 1, true))
		local en, _, client = loadFor("enUS")
		en.listings[2453] = { a = { { 100, 50 } }, at = client.time() - 42 * 60, full = true }
		assert.equal("full scan · 42 min ago", en.CostSource({ mats = { { id = 2453 } } }))
	end)

	it("shows the auction shortcut for crate and writ items but not quest log entries", function()
		local W = loadFor("ruRU")
		local crates = W.DB().crates
		crates["q:1"] = { key = "q:1", kind = "crate", quest = 1, name = "Delivery", options = {} }
		local rows = W.uiTest.BuildRows("crate")
		for _, row in ipairs({ find(rows, 248686), find(W.uiTest.BuildRows("writ"), 264012) }) do
			local tip = row.tip()
			assert.equal("ЛКМ — показать или скрыть материалы и цены.", tip[#tip - 1])
			assert.equal("Shift + ЛКМ — найти предмет на аукционе.", tip[#tip])
		end
		local quest = find(rows, nil).tip()
		assert.equal("ЛКМ — показать или скрыть материалы и цены.", quest[#quest])
	end)

	it("counts known bag IDs even if the name is localized or missing, and updates the shopping plan", function()
		local W, ns, e = loadFor("ruRU")
		local w = W.DB()
		local c = w.crates["i:248686"]
		c.options = { { mats = { { id = 2453, need = 10, name = "Bruiseweed" } } } }
		w.crates = { [c.key] = c }
		W.listings[248686] = { a = { { 3000, 10 } }, at = e.time() }
		W.listings[2453] = { a = { { 100, 60 } }, at = e.time() }
		local ids = {}
		ns.BAGS = { 0 }
		e.C_Container = {
			GetContainerNumSlots = function() return #ids end,
			GetContainerItemInfo = function(_, slot) return { itemID = ids[slot], stackCount = 1 } end,
		}
		e.C_Item.GetItemCount = function() return 0 end
		e.items[248686] = { name = "Перехваченный ящик: травы подмастерья" }
		e.items[2453] = { name = "Синячник" }
		local o = { kind = "favor", missing = 5, bags = true, crates = true, crateCost = true }
		W.ScanBags()
		assert.equal(4000, W.CachedPlan(o).total)
		ids = { 248686, 264012, 2453, 999999 }
		W.ScanBags()
		assert.same({ [248686] = 1, [264012] = 1 }, W.bagCounts)
		assert.equal("Waylaid Crate: Journeyman Herbs", c.name)
		local plan = W.CachedPlan(o)
		assert.equal(1000, plan.total)
		assert.equal(1, #plan.buy)
		assert.equal(2453, plan.buy[1].id)
		W.ScanBags()
		assert.is_true(plan == W.CachedPlan(o))
		o.bags = false
		assert.equal(4000, W.CachedPlan(o).total)
		o.bags = true
		ids = {}
		W.ScanBags()
		assert.equal(4000, W.CachedPlan(o).total)
	end)

	it("refreshes one cached plan after a burst of names, including a no-price item", function()
		local W, ns, e = loadFor("ruRU")
		local w = W.DB()
		local c = w.crates["i:248682"]
		c.options = { { mats = { { id = 2447, name = "Peacebloom", need = 20 } } } }
		w.crates = { [c.key] = c }
		W.listings[248682] = { a = { { 3000, 10 } }, at = e.time() }
		W.listings[2447] = { a = { { 10, 500 } }, at = e.time() }
		local plan = W.Plan({ kind = "favor", missing = 15, crates = true, crateCost = true })
		plan.noPrice = { { id = 264012, name = "Craftsman's Writ: Elixir of Wisdom", crate = true, count = 1 } }
		ns.db.itemNames = { locale = "ruRU", names = { [2447] = "Старое название" } }
		local asked, timers = {}, {}
		e.C_Item.RequestLoadItemDataByID = function(id) asked[id] = (asked[id] or 0) + 1 end
		e.C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
		local rows
		W.shown, W.OnChange = true, function() rows = W.uiTest.PlanRows(plan, "favor") end
		W.OnChange()
		W.OnChange()
		assert.equal("Старое название", find(rows, 2447).cells[1])
		assert.equal(1, asked[2447])
		local original = plan.total
		e.items[2447] = { name = "Мироцвет" }
		e.items[248682] = { name = "Перехваченный ящик: травы ученика" }
		e.items[264012] = { name = "Задание мастера: эликсир мудрости" }
		for _, id in ipairs({ 2447, 248682, 264012 }) do
			W.test.OnEvent(nil, "ITEM_DATA_LOAD_RESULT", id, true)
			W.test.OnEvent(nil, "GET_ITEM_INFO_RECEIVED", id, true)
		end
		assert.equal(1, #timers)
		timers[1]()
		assert.equal("Травы ученика", find(rows, 248682).cells[1])
		assert.equal("Мироцвет", find(rows, 2447).cells[1])
		assert.equal("60", find(rows, 2447).cells[2])
		assert.equal("", find(rows, 2447).cells[5])
		assert.truthy(find(rows, 2447).subs[3]:find("%S"))
		assert.equal("Эликсир мудрости", find(rows, 264012).cells[1])
		assert.equal(e.items[264012].name, find(rows, 264012).tip()[1])
		assert.equal(original, plan.total)
	end)

	it("does not use a previous locale or a secret as a name", function()
		local W, ns, e = loadFor("deDE")
		ns.db.itemNames = { locale = "ruRU", names = { [2453] = "Синячник" } }
		e.issecretvalue = function(value) return value == "hidden" end
		e.C_Item.GetItemNameByID = function() return "hidden" end
		assert.equal("Bruiseweed", W.DisplayName(2453, "Bruiseweed"))
		e.C_Item.GetItemNameByID = function() return "Beulengras" end
		assert.equal("Beulengras", W.DisplayName(2453, "Bruiseweed"))
		assert.equal("Quest: A", W.ShortName("Quest: A"))
		assert.equal("Unknown", W.DisplayName(nil, "Unknown"))
		assert.same({ "Waylaid", "Craftsman's Writ" }, W.LearnTerms(true, true, true))
	end)

	it("uses localized map labels and NPCs without changing zone keys", function()
		local W, _, e = loadFor("ruRU")
		local c = W.DB().crates["i:264012"]
		local npc, zone = W.TurnIn(c)
		assert.equal("Муггол Ветробород", npc)
		assert.equal("Arathi Highlands", zone)
		e.C_Map = { GetMapInfo = function(id) if id == 1417 then return { name = "Из карты" } end end }
		assert.equal("Из карты", W.DisplayZone(zone))
		assert.equal("Из карты > Красногорье", W.RouteText({ zone, "Redridge Mountains" }))
		assert.equal("Arathi Highlands", c.zone)
		assert.equal("Muggol Breezebeard", c.npc)
	end)

	it("reads Merchant's Favor by ID with a collapsed currency list and keeps a real zero", function()
		local W, ns, e = loadFor("ruRU")
		local id, qty
		e.C_CurrencyInfo = {
			GetCurrencyInfo = function(k) id = k return { name = "Торговое обязательство", quantity = qty } end,
			GetCurrencyListSize = function() error("list not needed") end,
		}
		qty = 0
		assert.equal(0, W.Favor())
		assert.equal(3402, id)
		assert.equal("Торговое обязательство", ns.L["Merchant's Favor"])
		qty = 17
		W.DB().goal = { kind = "favor", amount = 30 }
		local missing, have, _, known = W.GoalNeed()
		assert.equal(13, missing)
		assert.equal(17, have)
		assert.is_true(known)
	end)

	it("uses an exact localized currency match on old clients and never invents a balance", function()
		local W, _, e = loadFor("ruRU")
		e.C_CurrencyInfo = {
			GetCurrencyInfo = function() error("not available") end,
			GetCurrencyListSize = function() return 2 end,
			GetCurrencyListInfo = function(i)
				if i == 1 then return { name = "Другая валюта", quantity = 999 } end
				return { name = "Торговое обязательство", quantity = 8 }
			end,
		}
		assert.equal(8, W.Favor())
		e.C_CurrencyInfo = {}
		assert.is_nil(W.Favor())
	end)

	it("discards the previous goal's message when the player changes rank", function()
		local W, ns = loadFor("ruRU")
		local calls = 0
		ns.WaylaidRefresh = function() calls = calls + 1 end
		W.goalStatus, W.status = true, "old plan"
		W.uiTest.GoalChanged()
		assert.is_nil(W.status)
		assert.is_false(W.goalStatus)
		assert.equal(1, calls)
	end)

	for _, example in ipairs({
		{ "crate", 248682, "Перехваченный ящик", "травы ученика" },
		{ "writ", 264012, "Задание мастера", "эликсир мудрости" },
	}) do
		it("keeps a known " .. example[1] .. " in localized browse results", function()
			local W, ns, e = loadFor("ruRU")
			local id, timers, query = example[2], {}, nil
			local function after(delay, fn) timers[#timers + 1] = { at = e.now + delay, fn = fn } end
			e.C_Timer = { After = after }
			local ah = e.C_AuctionHouse
			ah.IsThrottledMessageSystemReady = function() return true end
			ah.GetItemKeyInfo = function(k)
				return { itemName = k.itemID == id and example[3] .. ": " .. example[4] or "Другой товар" }
			end
			ah.GetBrowseResults = function()
				return { { itemKey = { itemID = id }, minPrice = 5000, totalQuantity = 1 },
					{ itemKey = { itemID = 99999 }, minPrice = 7, totalQuantity = 1 } }
			end
			ah.HasFullBrowseResults = function() return true end
			ah.SendBrowseQuery = function(q)
				query = q.searchString
				after(0.2, function() W.test.OnEvent(nil, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end)
			end
			ah.SendSearchQuery = function() error("unexpected search") end
			W.OfferMaterials = function() end
			ns.ahOpen = true
			W.FastScanKind(example[1])
			for _ = 1, 200 do
				if not timers[1] then break end
				table.sort(timers, function(a, b) return a.at < b.at end)
				local t = table.remove(timers, 1)
				e.now = math.max(e.now, t.at)
				t.fn()
			end
			assert.is_nil(W.fast)
			assert.equal(example[3], query)
			assert.equal(5000, W.PriceInfo(id).unit)
			assert.is_nil(W.crateAH[99999])
		end)
	end
end)
