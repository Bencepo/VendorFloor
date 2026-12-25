local wow = require("tests.helpers.wow")

-- Ben's twelfth round (Dec 25): a permanent place for the ignored crafting recipes (a button on the
-- crafting tab and a list window), Waylaid Fast scan with one browse look-up per kind instead of one
-- search per crate or writ, and the product searched together with a recipe's reagents.
describe("round 12 (Dec 25)", function()
	local ns, env, db

	local function Load(extra, setup)
		local files = { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua" }
		for _, f in ipairs(extra or {}) do files[#files + 1] = f end
		ns, env = wow.Load("VendorFloor", files, function(e)
			e.VendorFloorDB = {}
			e.VendorFloorCharDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			if setup then setup(e) end
		end)
		ns.test.Init()
		db = ns.db
	end

	local function Clock()
		local timers = {}
		local c = {}
		function c.After(delay, fn) timers[#timers + 1] = { at = env.now + (delay or 0), fn = fn, n = #timers } end
		function c.run(limit)
			for _ = 1, limit or 2000 do
				if not timers[1] then return end
				table.sort(timers, function(a, b) if a.at ~= b.at then return a.at < b.at end return a.n < b.n end)
				local t = table.remove(timers, 1)
				env.now = math.max(env.now, t.at)
				t.fn()
			end
		end
		return c
	end

	local WAYLAID = { "Lists.lua", "Tooltip.lua", "BuyKit.lua", "Shopping.lua", "History.lua", "WaylaidStatic.lua", "WaylaidData.lua", "WaylaidRoute.lua", "Waylaid.lua" }

	describe("Waylaid Fast scan: one browse look-up per kind", function()
		local W, AH, clock, browse, more, items, pages, full

		before_each(function()
			Load(WAYLAID, function(e) e.UnitFactionGroup = function() return "Horde" end end)
			W = ns.Waylaid
			local crates = W.DB().crates
			for k in pairs(crates) do crates[k] = nil end
			for i = 1, 5 do
				local id = 71000 + i
				crates["w:" .. i] = { key = "w:" .. i, id = id, name = "Craftsman's Writ: W" .. i, kind = "writ", rep = 100,
					options = { { mats = { { id = 81000 + i, name = "Mat " .. i, need = 1 } } } } }
				env.items[id] = { name = "Craftsman's Writ: W" .. i, stack = 1 }
			end
			crates["c:1"] = { key = "c:1", id = 70001, name = "Waylaid Crate: One", kind = "crate", favor = 5,
				options = { { mats = { { id = 80001, name = "Mat A", need = 4 } } } } }
			clock = Clock()
			rawset(env, "C_Timer", { After = clock.After })
			AH = env.C_AuctionHouse
			AH.IsThrottledMessageSystemReady = function() return true end
			browse, more, items = {}, 0, {}
			-- pages[n]: the results the auction house holds after n answers; full: whether the n-th is the last
			pages, full = {}, {}
			local answered = 0
			AH.GetItemKeyInfo = function(key) local it = env.items[key.itemID] return it and { itemName = it.name } end
			AH.HasFullBrowseResults = function() return full[answered] ~= false end
			AH.GetBrowseResults = function() return pages[answered] or {} end
			local function Answer(event)
				clock.After(0.2, function()
					answered = answered + 1
					W.test.OnEvent(nil, event)
				end)
			end
			AH.SendBrowseQuery = function(q) browse[#browse + 1] = q Answer("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end
			AH.RequestMoreBrowseResults = function() more = more + 1 Answer("AUCTION_HOUSE_BROWSE_RESULTS_ADDED") end
			AH.SendSearchQuery = function(key) items[#items + 1] = key.itemID end
			AH.GetNumItemSearchResults = function() return 0 end
			AH.GetNumCommoditySearchResults = function() return 0 end
			ns.ahOpen = true
			W.OfferMaterials = function() end
		end)

		local function R(id, price, qty) return { itemKey = { itemID = id }, minPrice = price, totalQuantity = qty or 1 } end

		it("maps the results to the writs by item ID with one query; the missing ones are not on sale", function()
			pages[1] = { R(71001, 5000, 2), R(71003, 7000, 1), R(99999, 10, 1) } -- 99999: something else named so
			env.items[99999] = { name = "Unrelated Thing" }
			W.listings[71002] = { a = { { 4000, 1 } }, at = os.time() } -- sold out since its last search
			W.FastScanKind("writ")
			clock.run()
			assert.is_nil(W.fast)
			assert.equal(1, #browse)
			assert.equal("Craftsman's Writ", browse[1].searchString)
			assert.same({}, items) -- no search per writ
			assert.equal(5000, W.PriceInfo(71001).unit)
			assert.is_true(W.PriceInfo(71001).browse)
			assert.equal(7000, W.PriceInfo(71003).unit)
			-- rule: missing from a complete answer = not on sale, no search
			assert.same({}, W.Listing(71002).a)
			assert.is_nil(W.PriceInfo(71002))
			assert.truthy(W.status:find("2 of 5 on sale (auction house queries: 1)", 1, true))
			assert.equal("browse scan", W.SrcName("browse"))
		end)

		it("pages through the results until the auction house has given them all", function()
			pages[1] = { R(71001, 5000) }
			full[1] = false
			pages[2] = { R(71001, 5000), R(71004, 6000) }
			full[2] = false
			pages[3] = { R(71001, 5000), R(71004, 6000), R(71005, 6500) }
			W.FastScanKind("writ")
			clock.run()
			assert.equal(1, #browse)
			assert.equal(2, more)
			assert.same({}, items)
			assert.equal(6500, W.PriceInfo(71005).unit)
			assert.truthy(W.status:find("3 of 5 on sale (auction house queries: 3)", 1, true))
		end)

		it("shows the progress as found of known while the pages come in", function()
			pages[1] = { R(71001, 5000), R(71002, 5000) }
			full[1] = false
			pages[2] = pages[1]
			W.FastScanKind("writ")
			clock.run(2) -- the first answer
			assert.truthy(W.status:find("page 1, 2 of 5 on sale", 1, true))
			assert.truthy(W.Progress() > 0)
			clock.run()
		end)

		it("an incomplete answer: only the missing ones without a recent price get their own search", function()
			AH.SendBrowseQuery = function(q) browse[#browse + 1] = q end -- the auction house never answers
			W.listings[71002] = { a = { { 4000, 1 } }, at = os.time() } -- recent: no search
			W.FastScanKind("writ")
			clock.run()
			table.sort(items)
			assert.same({ 71001, 71003, 71004, 71005 }, items)
			assert.equal(4000, W.PriceInfo(71002).unit) -- kept: the answer could not tell
		end)

		it("crates use \"Waylaid\" and keep the material question afterwards", function()
			pages[1] = { R(70001, 900) }
			local offered
			W.OfferMaterials = function(kind, mats) offered = { kind = kind, mats = mats } end
			W.FastScanKind("crate")
			clock.run()
			assert.equal("Waylaid", browse[1].searchString)
			assert.equal(1, #browse)
			assert.equal("crate", offered.kind)
			assert.equal(80001, offered.mats[1].id)
		end)

		it("a dropped browse query is sent again", function()
			W.FastScanKind("writ")
			local sent = #browse
			AH.IsThrottledMessageSystemReady = function() return false end
			ns.test.handlers.AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED()
			AH.IsThrottledMessageSystemReady = function() return true end
			ns.FlushSend()
			assert.equal(sent + 1, #browse)
			clock.run()
		end)
	end)

	describe("ignored crafting recipes", function()
		local P
		before_each(function()
			Load({ "Lists.lua", "Craft.lua", "CraftPlan.lua" }, function(e)
				require("tests.helpers.frames").FrameMock(e)
				-- the template's title text does not exist here: the window makes its own
				local create = e.CreateFrame
				e.CreateFrame = function(...)
					local f = create(...)
					rawset(f, "TitleText", false)
					return f
				end
				e.UISpecialFrames = {}
				e.UnitName = function() return "Tester" end
				e.GetRealmName = function() return "Forever" end
			end)
			P = ns.CraftPlan
			ns.RefreshWindow = function() end
			ns.SetStatus = function() end
			db.recipes = { ["Tester-Forever"] = { Engineering = { list = {
				{ id = 3946, name = "Heavy Dynamite", out = 4378, qty = 2, r = { { 1, 1 } } },
				{ id = 3922, name = "Handful of Copper Bolts", out = 4359, qty = 1, r = { { 2, 1 } } },
			} } } }
		end)

		it("the list window restores one recipe and all", function()
			ns.CraftHide({ id = 3946, recipe = "Heavy Dynamite" })
			ns.CraftHide({ id = 3922, recipe = "Handful of Copper Bolts" })
			ns.CraftHide({ id = 5555, recipe = "Unknown Recipe" }) -- no product known: no item, own text
			ns.ShowIgnoredRecipes()
			local w = P.win
			assert.truthy(w and w:IsShown())
			assert.equal(3, #w.items)
			assert.equal("Handful of Copper Bolts", w.items[1].text)
			assert.equal("Engineering", w.items[1].detail)
			assert.equal(4359, w.items[1].id)
			assert.is_nil(w.items[3].id)
			assert.equal("Restore", w.rows[1].remove.text)
			assert.equal("Right-click a recipe in the list to ignore it.", w.hint.text)
			-- Restore on the first row
			w.rows[1].remove.scripts.OnClick(w.rows[1].remove)
			assert.equal(2, P.HiddenCount())
			assert.is_nil(P.Hidden()[3922])
			assert.equal(2, #w.items)
			-- Restore all
			w.restoreAll.scripts.OnClick(w.restoreAll)
			assert.equal(0, P.HiddenCount())
			assert.equal(0, #w.items)
			assert.is_true(w.empty.shown)
		end)

		it("the crafting tab's button is always there, also with nothing ignored", function()
			local summary = env.CreateFrame("Frame")
			local share = env.CreateFrame("Button")
			local points = {}
			summary.SetPoint = function(_, ...) points[#points + 1] = { ... } end
			ns.ui = { summary = summary, share = share }
			ns.FlatButton = function(parent) return env.CreateFrame("Button", nil, parent) end
			P.UpdateIgnored(true)
			local b = ns.ui.ignored
			assert.truthy(b)
			assert.is_true(b:IsShown())
			assert.equal("Ignored recipes (0)", b.text)
			assert.equal(b, points[#points][2]) -- the summary ends left of it
			ns.CraftHide({ id = 3946, recipe = "Heavy Dynamite" })
			P.UpdateIgnored(true)
			assert.equal("Ignored recipes (1)", b.text)
			-- a click opens the list
			b.scripts.OnClick(b)
			assert.is_true(P.win:IsShown())
			-- other tabs: hidden, the summary reaches the Share button again
			P.UpdateIgnored(false)
			assert.is_false(b:IsShown())
			assert.equal(share, points[#points][2])
		end)

		it("without MenuUtil a right-click ignores and says in chat where it comes back", function()
			rawset(env, "MenuUtil", false)
			local lines = {}
			rawset(env, "DEFAULT_CHAT_FRAME", { AddMessage = function(_, m) lines[#lines + 1] = m end })
			ns.CraftClick({ craft = { id = 3946, name = "Heavy Dynamite" } }, "RightButton")
			assert.equal(1, P.HiddenCount())
			assert.truthy(lines[1]:find("Ignored recipes", 1, true))
		end)
	end)

	describe("the product searched with the reagents", function()
		it("the profession window's Search lists the product first, marked", function()
			Load({ "Craft.lua", "CraftInfo.lua" })
			env.items[4339] = { name = "Bolt of Mageweave" }
			env.items[4338] = { name = "Mageweave Cloth" }
			local r = { out = 4339, qty = 1, priced = true, cost = 2000, reagents = { { id = 4338, need = 5, have = 0 } } }
			local terms = ns.CraftInfo.Terms(r)
			assert.equal(2, #terms)
			assert.equal("Bolt of Mageweave", terms[1].term)
			assert.is_true(terms[1].filters.product)
			assert.truthy(terms[1].filters.note:find("Product", 1, true))
			assert.equal("Mageweave Cloth", terms[2].term)
			assert.equal(5, terms[2].filters.qty)
		end)
	end)
end)
