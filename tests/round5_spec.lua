local wow = require("tests.helpers.wow")

-- Ben's fifth round (Dec 24, 17:27): the exact output of /vf debug dps and /vf debug waylaid from
-- his game. Variants carry their suffix as a bonus ID; crates list their bundles in one "Use:" line
-- with line breaks and Forever's |cnIQ1: colour; writs name their item only in their own name.
describe("round 5 (Dec 24)", function()
	local ns, env, db

	local HEALING = "|cnIQ2:|Hitem:2078::::::::13:1488::1:1:12920:1:28:5254:::::|h[Northern Shortsword of Healing]|h|r"
	local MAGIC = "|cnIQ2:|Hitem:2078::::::::13:1488::1:1:12917:1:28:5254:::::|h[Northern Shortsword of Magic]|h|r"
	local HEALING_KEY = { itemID = 2078, itemLevel = 18, itemSuffix = 14315, battlePetSpeciesID = 0 }
	local MAGIC_KEY = { itemID = 2078, itemLevel = 18, itemSuffix = 14314, battlePetSpeciesID = 0 }

	local function Load(extra, setup)
		local files = { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua" }
		for _, f in ipairs(extra or {}) do files[#files + 1] = f end
		ns, env = wow.Load("VendorFloor", files, function(e)
			e.VendorFloorDB = {}
			e.VendorFloorCharDB = {}
			e.Enum = { BagIndex = { ReagentBag = 5 } }
			if setup then setup(e) end
		end)
		ns.test.Init()
		db = ns.db
	end

	-- Tooltips as in Ben's game: only a link with the variant's bonus ID shows the variant's DPS.
	local function Tooltips()
		rawset(env, "DPS_TEMPLATE", "(%s damage per second)")
		rawset(env, "C_TooltipInfo", {
			GetHyperlink = function(link)
				if link:find(":12920:", 1, true) or link:find(":12917:", 1, true) then
					return { lines = { { leftText = "Northern Shortsword" }, { leftText = "(5.9 damage per second)" } } }
				end
				return { lines = { { leftText = "Northern Shortsword" }, { leftText = "(9.1 damage per second)" } } }
			end,
			GetItemKey = function() return { lines = { { leftText = "Northern Shortsword" }, { leftText = "(9.1 damage per second)" } } } end,
		})
	end

	describe("variant DPS from learned bonus IDs", function()
		local V
		before_each(function()
			Load(nil, function(e) e.items[2078] = { name = "Northern Shortsword", classID = 2, minLevel = 13, equipLoc = "INVTYPE_WEAPON" } end)
			V = ns.Variants
			Tooltips()
		end)

		it("reads Forever's link fields: level, spec, context, the bonus list and the modifiers", function()
			local id, pre, bonus, mods = V.Parse(HEALING)
			assert.equal(2078, id)
			assert.equal("13:1488::1", pre)
			assert.equal("1:12920", bonus)
			assert.equal("1:28:5254", mods)
			assert.equal("1:12917", select(3, V.Parse(MAGIC)))
			-- plain items and old-style suffix links teach nothing
			assert.is_nil(V.Parse("|Hitem:2078::::::::13:1488::1:0:::::|h[Northern Shortsword]|h"))
			assert.is_nil(V.Parse("item:2078::::::14315"))
		end)

		it("builds the variant's link the way Forever does once a search showed one of its auctions", function()
			assert.is_nil(V.Link(HEALING_KEY, "Northern Shortsword of Healing"))
			assert.is_true(V.Learn(HEALING_KEY, HEALING))
			local link = V.Link(HEALING_KEY, "Northern Shortsword of Healing")
			assert.equal("item:2078::::::::13:1488::1:1:12920:1:28:5254", link)
			-- another item of the same level with the same suffix: same bonus, its own item ID
			env.items[2079] = { name = "Other Sword", classID = 2 }
			local other = { itemID = 2079, itemLevel = 18, itemSuffix = 14315, battlePetSpeciesID = 0 }
			assert.equal("item:2079::::::::13:1488::1:1:12920:1:28:5254", (V.Link(other, "Other Sword of Healing")))
			-- "of Magic" is another suffix: unknown until learned
			assert.is_nil(V.Link(MAGIC_KEY, "Northern Shortsword of Magic"))
			assert.equal(12920, tonumber(db.suffixBonus.id["14315:18"]:match("|1:(%d+)|")))
		end)

		it("the full scan teaches suffixes by name: the item key's itemSuffix is never in the link", function()
			assert.is_true(V.Harvest(2078, MAGIC, 18))
			assert.is_false(V.Harvest(2078, MAGIC, 18)) -- the same link again: nothing to do
			assert.equal("item:2078::::::::13:1488::1:1:12917:1:28:5254", (V.Link(MAGIC_KEY, "Northern Shortsword of Magic")))
			assert.truthy(db.suffixBonus.name["of Magic:18"])
		end)

		it("a suffix seen with other bonus IDs on another level is used only with its level", function()
			V.Learn(HEALING_KEY, HEALING)
			local high = { itemID = 2078, itemLevel = 30, itemSuffix = 14315, battlePetSpeciesID = 0 }
			V.Learn(high, "|Hitem:2078::::::::13:1488::1:1:13001:1:28:5254:::::|h[Northern Shortsword of Healing]|h")
			assert.truthy(db.suffixBonus.mixed["id:14315"])
			assert.truthy(V.Link(HEALING_KEY, "x"):find(":12920:", 1, true))
			assert.truthy(V.Link(high, "x"):find(":13001:", 1, true))
			local mid = { itemID = 2080, itemLevel = 25, itemSuffix = 14315, battlePetSpeciesID = 0 }
			assert.is_nil(V.Link(mid, "Unknown Sword of Healing"))
		end)

		it("the result list shows 5.9 for of Healing and of Magic without opening them, ? while unknown", function()
			local S = ns.shop
			local healing = { key = HEALING_KEY, id = 2078, qty = 1, unit = 500, name = "Northern Shortsword of Healing" }
			local magic = { key = MAGIC_KEY, id = 2078, qty = 1, unit = 600, name = "Northern Shortsword of Magic" }
			assert.is_true(S.Facts(healing))
			assert.is_true(healing.dpsUnknown)
			S.results = { healing, magic }
			S.Facts(magic)
			assert.is_true(magic.dpsUnknown)
			-- a full scan saw an "of Magic" auction; one search showed an "of Healing" auction
			V.Harvest(2078, MAGIC, 18)
			local AH = env.C_AuctionHouse
			AH.GetNumCommoditySearchResults = function() return 0 end
			AH.GetNumItemSearchResults = function() return 1 end
			AH.GetItemSearchResultInfo = function() return { auctionID = 1, buyoutAmount = 500, quantity = 1, itemLink = HEALING } end
			S.sel = healing
			healing.classID = 2
			S.ReadListings(false)
			assert.equal(5.9, healing.dps)
			assert.equal(5.9, magic.dps)
			assert.is_nil(magic.dpsUnknown)
			-- the next search shows both at once, also after a reload (db.variantDps)
			local again = { key = MAGIC_KEY, id = 2078, qty = 1, unit = 600, name = "Northern Shortsword of Magic" }
			S.Facts(again)
			assert.equal(5.9, again.dps)
			assert.equal(5.9, db.variantDps["2078:18:14314"])
		end)

		it("/vf debug dps names the learned link and the suffix map", function()
			V.Learn(HEALING_KEY, HEALING)
			ns.shop.sel = { key = HEALING_KEY, id = 2078, classID = 2, name = "Northern Shortsword of Healing" }
			ns.shop.listings = {}
			local out = {}
			ns.Print = function(msg) out[#out + 1] = msg end
			env.SlashCmdList.VENDORFLOOR("debug dps")
			local all = table.concat(ns.debugLast.lines, "\n")
			assert.truthy(all:find("variant link (learned bonus IDs): item:2078::::::::13:1488::1:1:12920:1:28:5254", 1, true))
			assert.truthy(all:find("tooltip DPS: 5.9", 1, true))
			assert.truthy(all:find("id 14315:18 = 13:1488::1|1:12920|1:28:5254", 1, true))
		end)
	end)

	describe("Waylaid crates and writs from Ben's tooltips", function()
		local W
		local CRATE_USE = "Use: Fill the crate with any bundle from the following list:|cnIQ1:\n - 40 Runecloth\n - 20 Thick Leather\n - 20 Rugged Leather|r"
		before_each(function()
			Load({ "Lists.lua", "Tooltip.lua", "BuyKit.lua", "Shopping.lua", "History.lua", "WaylaidData.lua", "WaylaidRoute.lua", "Waylaid.lua" }, function(e)
				e.items[14047] = { name = "Runecloth", stack = 20 }
				e.items[4304] = { name = "Thick Leather", stack = 20 }
				e.items[8170] = { name = "Rugged Leather", stack = 20 }
				e.items[4380] = { name = "Big Bronze Bomb", stack = 20 }
				e.items[248698] = { name = "Waylaid Crate: Artisan Textiles", stack = 1 }
				e.items[264036] = { name = "Craftsman's Writ: Big Bronze Bomb", stack = 1 }
				e.C_CurrencyInfo = {}
				e.C_QuestLog = { GetNumQuestLogEntries = function() return 0 end }
				e.C_TooltipInfo = { GetItemByID = function(id)
					if id == 248698 then
						return { lines = { { leftText = "Waylaid Crate: Artisan Textiles" }, { leftText = CRATE_USE }, { leftText = "Requires Level 35" } } }
					elseif id == 264036 then
						return { lines = { { leftText = "Craftsman's Writ: Big Bronze Bomb" }, { leftText = "|cFFF5EB2EJourneyman|r" },
							{ leftText = "This Item Begins a Quest" }, { leftText = "Requires Level 10" },
							{ leftText = "\"A pending crafting order. Acquire the requested items and deliver them to the customer for a reward.\"" } } }
					end
				end }
			end)
			W = ns.Waylaid
			W.DB().names = { Runecloth = 14047, ["Thick Leather"] = 4304, ["Rugged Leather"] = 8170, ["Big Bronze Bomb"] = 4380 }
		end)

		it("strips Forever's quality colour |cnIQ1:", function()
			assert.equal("Use: list:", W.Clean("Use: list:|cnIQ1:"))
			assert.equal("Journeyman", W.Clean("|cFFF5EB2EJourneyman|r"))
		end)

		it("reads each bundle of the crate's Use: line as one way to fill it", function()
			assert.is_true(W.LearnItem(248698, nil, true))
			local c = W.DB().crates["i:248698"]
			assert.equal("crate", c.kind)
			assert.equal(3, #c.options)
			assert.same({ id = 14047, name = "Runecloth", need = 40 }, c.options[1].mats[1])
			assert.same({ id = 4304, name = "Thick Leather", need = 20 }, c.options[2].mats[1])
			assert.same({ id = 8170, name = "Rugged Leather", need = 20 }, c.options[3].mats[1])
			assert.is_nil(W.unread[248698])
			assert.equal("Artisan", c.tier)
			-- no favor in the tooltip: the guides' Artisan value as an estimate
			local favor, _, est = W.Gives(c)
			assert.equal(20, favor)
			assert.is_true(est)
		end)

		it("plans the cheapest bundle per crate", function()
			W.LearnItem(248698, nil, true)
			W.listings[14047] = { a = { { 100, 1000 } }, at = os.time() } -- 40 x 100 = 4000
			W.listings[4304] = { a = { { 150, 1000 } }, at = os.time() }  -- 20 x 150 = 3000
			W.listings[8170] = { a = { { 300, 1000 } }, at = os.time() }  -- 20 x 300 = 6000
			local plan = W.Plan({ kind = "favor", missing = 20, crates = true })
			assert.equal(1, #plan.steps)
			assert.equal("Thick Leather", plan.steps[1].opt.mats[1].name)
			assert.equal(3000, plan.total)
			-- the fast scan has materials now (it said "No materials to scan")
			local mats = W.Materials(W.Rows("crate"))
			assert.equal(3, #mats)
		end)

		it("a writ asks for the item in its name, 1 until a quest tells the amount", function()
			assert.is_true(W.LearnItem(264036, nil, true))
			local c = W.DB().crates["i:264036"]
			assert.equal("writ", c.kind)
			assert.equal("Journeyman", c.tier)
			assert.same({ id = 4380, name = "Big Bronze Bomb", need = 1 }, c.options[1].mats[1])
			assert.is_true(c.amountUnknown)
			local _, rep, est = W.Gives(c)
			assert.equal(175, rep)
			assert.is_true(est)
			-- the writ's quest in the log: "0/5 Big Bronze Bomb"
			rawset(env, "C_QuestLog", {
				GetNumQuestLogEntries = function() return 2 end,
				GetInfo = function(i)
					if i == 1 then return { title = "Durotar Supply and Logistics", isHeader = true } end
					return { title = "Craftsman's Writ: Big Bronze Bomb", questID = 777 }
				end,
				GetQuestObjectives = function() return { { type = "item", text = "0/5 Big Bronze Bomb", numRequired = 5 } } end,
			})
			W.ScanQuests()
			W.Rows("writ")
			assert.equal(5, c.options[1].mats[1].need)
			assert.is_nil(c.amountUnknown)
			-- a writ read later knows the amount at once
			W.DB().crates["i:264036"] = nil
			W.LearnItem(264036, nil, true)
			assert.equal(5, W.DB().crates["i:264036"].options[1].mats[1].need)
		end)

		it("/vf debug waylaid: one chat line, every line in the saved log and the copy window", function()
			W.unread[1] = { name = "Something", lines = { "a", "b" } }
			W.DB().crates["i:248698"] = nil
			W.LearnItem(248698, nil, true)
			local out, copied = {}, nil
			ns.Print = function(msg) out[#out + 1] = msg end
			ns.ShowCopy = function(title, text) copied = { title, text } end
			env.SlashCmdList.VENDORFLOOR("debug waylaid")
			assert.equal(1, #out)
			assert.truthy(out[1]:find("full output in the window", 1, true))
			assert.truthy(copied[2]:find("40x Runecloth (14047) OR 20x Thick Leather (4304)", 1, true))
			assert.truthy(copied[2]:find("waylaid unread 1 Something:", 1, true))
			assert.truthy(db.debugLog[1]:find("/vf debug waylaid", 1, true))
			assert.truthy(db.debugLog[2]:match("^%d%d:%d%d:%d%d "))
			-- at most 500 lines are kept
			for _ = 1, 200 do env.SlashCmdList.VENDORFLOOR("debug waylaid") end
			assert.equal(500, #db.debugLog)
			-- /vf debug log shows the saved lines
			copied = nil
			env.SlashCmdList.VENDORFLOOR("debug log")
			assert.truthy(copied[2]:find("/vf debug waylaid", 1, true))
		end)
	end)
end)
