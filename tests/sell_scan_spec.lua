local wow = require("tests.helpers.wow")

-- 2.0.2: the selection over reloads, Scan all, and similar gear at the vendor level.
describe("sell list", function()
	local ns, env, S, bags, sent, results

	local function Link(id, name, level) return ("|cff1eff00|Hitem:%d::::::::%d:1488::1:1:12920|h[%s]|h|r"):format(id, level or 13, name) end
	local function Put(slot, id, link) bags[slot] = { itemID = id, stackCount = 1, hyperlink = link, iconFileID = 1 } end

	before_each(function()
		bags, sent, results = {}, {}, {}
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sell.lua",
			"SellRows.lua", "Search.lua", "BuyKit.lua", "GroupList.lua", "Groups.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			rawset(e.Enum, "ItemCommodityStatus", { Unknown = 0, Item = 1, Commodity = 2 })
			e.C_Container = {
				GetContainerNumSlots = function(bag) return bag == 0 and 4 or 0 end,
				GetContainerItemInfo = function(bag, slot) return bag == 0 and bags[slot] or nil end,
			}
			e.ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot } end }
		end)
		ns.test.Init()
		S = ns.sell
		for i, name in ipairs({ "Axe", "Bow", "Club" }) do
			env.items[900 + i] = { name = name, sell = 100, classID = 2, subclassID = 7, equipLoc = "INVTYPE_WEAPON", minLevel = 8 }
			Put(i, 900 + i, Link(900 + i, name))
		end
		local AH = env.C_AuctionHouse
		AH.GetItemKeyFromItem = function(loc)
			return { itemID = bags[loc.slot].itemID, itemLevel = 8, itemSuffix = 0, battlePetSpeciesID = 0 }
		end
		AH.SendSearchQuery = function(key) sent[#sent + 1] = key.itemID end
		AH.GetNumItemSearchResults = function() return #results end
		AH.GetItemSearchResultInfo = function(_, i) return results[i] end
		AH.IsThrottledMessageSystemReady = function() return true end
		ns.ahOpen = true
	end)

	local function Answer(id) ns.sellTest.OnEvent(nil, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = id }) end

	it("keeps the selection over a reload: new player level, a moment of not postable", function()
		ns.SellScan()
		S.sel = S.rows[2]
		Put(2, 902, Link(902, "Bow", 14))
		env.C_AuctionHouse.IsSellItemValid = function(loc) return loc.slot ~= 2 end
		ns.SellScan()
		assert.equal("Bow", S.sel.name)
		assert.equal(3, #S.rows)
	end)

	it("moves to the next row when the selected item is gone", function()
		ns.SellScan()
		S.sel = S.rows[2]
		bags[2] = nil
		ns.SellScan()
		assert.equal("Club", S.sel.name)
	end)

	local function Finish()
		while S.all do
			Answer(S.search.id)
			ns.SellScanTick()
		end
	end

	-- Ben, Dec 26: after the scan the button goes through the list from the top
	it("after the scan the top row still to do is selected and scrolled into view", function()
		ns.SellScan()
		ns.db.sellPrices = { [901] = 1000, [902] = 3000, [903] = 2000 }
		ns.db.sellSort = { key = "profit", desc = true }
		ns.SellScan()
		S.sel = S.rows[3] -- picked before the scan: not during it
		ns.offset, ns.ROWS = 2, 1
		ns.SellScanAll()
		Finish()
		assert.equal(902, S.sel.id)
		assert.equal(0, ns.offset)
		assert.is_nil(S.search) -- selected, not searched again, nothing posted
		assert.is_nil(S.posting)
		S.handled[S.sel.key] = true
		ns.SellScanAll()
		Finish()
		assert.equal(903, S.sel.id)
	end)

	-- Ben, Dec 26: the view stayed where the selection had drifted to, not at the top of the list
	it("the top pick stays the first row of the whole list when new prices sort it", function()
		ns.SellScan()
		ns.db.sellPrices = { [901] = 1000, [902] = 3000, [903] = 2000 }
		ns.db.sellSort = { key = "profit", desc = true }
		ns.SellScan()
		ns.offset, ns.ROWS = 2, 1
		ns.SellScanAll()
		Finish()
		assert.equal(902, S.sel.id)
		assert.equal(0, ns.offset)
		ns.db.sellPrices[903] = 9000 -- a price that arrives later
		ns.SellRefresh()
		assert.equal(903, S.sel.id)
		assert.equal(0, ns.offset)
		-- after your click the selection stays on its row
		ns.SellClick({ sell = S.sel })
		S.search = nil
		ns.db.sellPrices[901] = 20000
		ns.SellRefresh()
		assert.equal(903, S.sel.id)
	end)

	it("a row clicked during the scan stays selected; gone, the top one is taken", function()
		ns.SellScan()
		ns.SellScanAll()
		ns.SellClick({ sell = S.rows[2] })
		Answer(902)
		ns.SellScanTick()
		Finish()
		assert.equal("Bow", S.sel.name)
		ns.SellScanAll()
		ns.SellClick({ sell = S.rows[2] })
		Answer(902)
		bags[2] = nil
		ns.SellScanTick()
		Finish()
		assert.equal("Axe", S.sel.name)
	end)

	it("says so when nothing is left to do, also without anything to search on opening the tab", function()
		ns.SellScan()
		-- everything skipped or held once: a new Scan all is a new pass (Ben, Dec 28)
		for _, r in ipairs(S.rows) do S.handled[r.key] = true end
		ns.SellScanAll()
		Finish()
		assert.equal("Axe", S.sel.name)
		-- everything posted, the bags only have not caught up: nothing to do
		for _, r in ipairs(S.rows) do r.posted = r.count end
		ns.SellScanAll()
		Finish()
		assert.is_nil(S.sel)
		for _, r in ipairs(S.rows) do r.posted = nil end
		assert.truthy(ns.sideStatus.sell:find("All items done", 1, true))
		-- every row has a current low already: the tab opens on the top one
		S.handled = {}
		ns.db.tab = "sell"
		ns.ui = { IsVisible = function() return true end }
		ns.RefreshWindow = function() end
		ns.SellScanStep()
		assert.is_nil(S.all)
		assert.equal("Axe", S.sel.name)
	end)

	it("Scan all asks one row after the other, keeps the selection and stops", function()
		ns.SellScan()
		S.sel = S.rows[3]
		assert.is_true(ns.SellScanAll())
		assert.same({ 901 }, sent)
		ns.SellScanTick()
		assert.same({ 901 }, sent)
		Answer(901)
		ns.SellScanTick()
		assert.same({ 901, 902 }, sent)
		assert.equal("Club", S.sel.name) -- while the scan runs
		assert.truthy(ns.sideStatus.sell:find("2 of 3", 1, true))
		ns.SellStopScan()
		assert.is_nil(S.all)
		assert.is_nil(S.search)
		-- stopped with nothing selected: the top row
		S.sel = nil
		ns.SellScanAll()
		ns.SellStopScan()
		assert.equal("Axe", S.sel.name)
		S.search = nil
		S.lows[S.rows[2].key], S.lows[S.rows[3].key] = nil, nil
		-- only rows without a low of this session
		assert.is_true(ns.SellScanAll(true))
		assert.equal(902, sent[#sent])
		assert.equal(2, #S.all.keys)
	end)

	-- Ben, Dec 26: the scan goes by the sort on screen
	local function Shown()
		local out = {}
		for i, r in ipairs(ns.SellRefresh()) do out[i] = r.id end
		return out
	end

	it("Scan all goes in the order on screen; a new sort counts from the next row", function()
		ns.SellScan()
		ns.db.sellPrices = { [901] = 1000, [902] = 3000, [903] = 2000 }
		ns.db.sellSort = { key = "profit", desc = true } -- After cut, descending
		assert.same({ 902, 903, 901 }, Shown())
		ns.SellScanAll()
		for i = 1, 3 do
			Answer(sent[i])
			ns.SellScanTick()
		end
		assert.same({ 902, 903, 901 }, sent)
		assert.is_nil(S.all)
		sent = {}
		ns.SellScanAll()
		assert.same({ 902 }, sent)
		ns.db.sellSort = { key = "name" }
		Answer(902)
		ns.SellScanTick()
		assert.same({ 902, 901 }, sent) -- Axe is first by name; by After cut it would be Club
		Answer(901)
		ns.SellScanTick()
		assert.same({ 902, 901, 903 }, sent) -- Bow is done and passed by
	end)

	it("Post next goes on in the order on screen", function()
		ns.SellScan()
		ns.db.sellPrices = { [901] = 1000, [902] = 3000, [903] = 2000 }
		ns.db.sellSort = { key = "profit", desc = true }
		Shown()
		S.sel = S.rows[1]
		assert.equal(903, ns.SellNext(S.sel).id)
	end)

	it("your click during Scan all goes first; the scanned row is asked again", function()
		ns.SellScan()
		ns.SellScanAll()
		assert.is_true(ns.SellSearch(S.rows[3]))
		assert.equal(903, S.search.id)
		Answer(903)
		ns.SellScanTick()
		assert.equal(901, S.search.id)
	end)

	-- Ben's Huntsman's Cape of the Knight: nothing on sale, no cloak of the suffix, dozens of other
	-- cloaks whose low quarter sits at the vendor price
	it("similar gear: a widened search never sends an item to the vendor by its low quarter", function()
		local function Cape(values)
			env.items[950] = { name = "Cape", sell = 2919, classID = 4, subclassID = 1, equipLoc = "INVTYPE_CLOAK", minLevel = 38, ilvl = 38 }
			ns.db.lows = {}
			for i, value in ipairs(values) do
				env.items[950 + i] = { name = "Cloak " .. i, sell = 2919, classID = 4, subclassID = 1, equipLoc = "INVTYPE_CLOAK", minLevel = 38, ilvl = 38 }
				ns.db.lows[(950 + i) .. ":38:0:0"] = { value, os.time() }
			end
			ns.Groups.Forget()
			local row = { key = "k", id = 950, name = "Cape of the Knight", variant = true, count = 1,
				itemKey = { itemID = 950, itemLevel = 38, itemSuffix = 14334 } }
			return ns.SellPlan(row)
		end
		local p = Cape({ 2900, 3000, 4200, 4400, 4600 })
		assert.equal("similar", p.rule)
		assert.equal(4200, p.price)
		p = Cape({ 2900, 2950, 3000, 3050, 3100 })
		assert.equal("new", p.rule)
		assert.is_nil(p.vendor)
	end)

	local function Names()
		local t = {}
		for i, r in ipairs(ns.SellScan()) do t[i] = r.name end
		return t
	end

	it("still lists the bags after a Scan all", function()
		ns.SellScan()
		ns.SellScanAll()
		for id = 901, 903 do
			Answer(id)
			ns.SellScanTick()
		end
		assert.is_nil(S.all)
		assert.same({ "Axe", "Bow", "Club" }, Names())
	end)

	it("still lists the bags after the auto scan on opening the tab", function()
		ns.db.tab = "sell"
		ns.ui = { IsVisible = function() return true end }
		ns.RefreshWindow = function() end
		ns.SellScan()
		ns.SellScanStep()
		assert.truthy(S.all)
		for id = 901, 903 do
			Answer(id)
			ns.SellScanStep()
		end
		assert.is_nil(S.all)
		assert.same({ "Axe", "Bow", "Club" }, Names())
	end)

	it("is not emptied by a game that refuses every item", function()
		env.C_AuctionHouse.IsSellItemValid = function() return false end
		assert.same({ "Axe", "Bow", "Club" }, Names())
		bags[2].isBound = true
		assert.same({ "Axe", "Club" }, Names())
		-- one accepted item: the game's answer counts
		env.C_AuctionHouse.IsSellItemValid = function(loc) return loc.slot == 3 end
		assert.same({ "Club" }, Names())
		-- auction house closed: not asked at all
		ns.ahOpen = false
		env.C_AuctionHouse.IsSellItemValid = function() error("asked") end
		assert.same({ "Axe", "Club" }, Names())
	end)
end)
