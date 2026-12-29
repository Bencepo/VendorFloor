local wow = require("tests.helpers.wow")

-- Ben: the Sell list jumped to a single row named "[]" while the bags still held many items.
describe("sell list does not collapse", function()
	local ns, env, S, bags, valid, slots

	local function Link(id, name) return "|cff1eff00|Hitem:" .. id .. "::::::::13:1488|h[" .. name .. "]|h|r" end
	local function Item(id, name)
		env.items[id] = { name = name, sell = 100, classID = 2, subclassID = 7, equipLoc = "INVTYPE_WEAPON", minLevel = 8 }
	end

	before_each(function()
		bags, valid, slots = {}, true, 4
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sell.lua" },
			function(e)
				e.VendorFloorDB = {}
				e.Enum = e.Enum or {}
				rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
				rawset(e.Enum, "ItemCommodityStatus", { Unknown = 0, Item = 1, Commodity = 2 })
				e.C_Container = {
					GetContainerNumSlots = function(bag) return bag == 0 and slots or 0 end,
					GetContainerItemInfo = function(bag, slot) return bag == 0 and bags[slot] or nil end,
				}
				e.ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot } end }
			end)
		env.C_AuctionHouse.IsSellItemValid = function() return valid end
		ns.test.Init()
		S = ns.sell
		ns.ahOpen = true
		for i, name in ipairs({ "Axe", "Bow", "Club" }) do
			Item(900 + i, name)
			bags[i] = { itemID = 900 + i, stackCount = 1, iconFileID = 1, hyperlink = Link(900 + i, name) }
		end
	end)

	it("keeps every row when the game suddenly refuses all but the selected one", function()
		ns.SellScan()
		S.sel = S.rows[2]
		valid = false
		ns.SellScan()
		assert.equal(3, #S.rows)
		assert.equal("Bow", S.sel.name)
	end)

	it("lists unbound items when the first answer is a refusal of all", function()
		valid = false
		S.sel = { key = "item:902::::::::::1488" }
		ns.SellScan()
		assert.equal(3, #S.rows)
	end)

	it("keeps an item still loading, and shows no empty name", function()
		env.items[902] = nil
		bags[2].hyperlink = Link(902, "")
		env.C_AuctionHouse.IsSellItemValid = function(loc) return loc.slot ~= 2 end
		ns.SellScan()
		assert.equal(3, #S.rows)
		for _, r in ipairs(S.rows) do
			assert.is_nil((ns.SellColumns(r)):find("[]", 1, true))
		end
	end)

	it("keeps the rows over a half read bag", function()
		ns.SellScan()
		local bow, club = bags[2], bags[3]
		bags[2] = { itemID = 902, stackCount = 1 } -- no link yet
		ns.SellScan()
		assert.equal(3, #S.rows)
		env.C_Container.GetContainerItemID = function(bag, slot) return bag == 0 and slot == 3 and 903 or nil end
		bags[2], bags[3] = bow, nil
		ns.SellScan()
		assert.equal(3, #S.rows)
		bags[3] = club
		slots = 0
		ns.SellScan()
		assert.equal(3, #S.rows)
	end)

	it("never makes a row without a link", function()
		bags[1].hyperlink = nil
		ns.SellScan()
		assert.equal(2, #S.rows)
	end)
end)
