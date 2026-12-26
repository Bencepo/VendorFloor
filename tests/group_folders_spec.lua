local wow = require("tests.helpers.wow")

-- 2.0.2: folders of search groups.
describe("group folders", function()
	local ns, env, G

	before_each(function()
		ns, env = wow.Load("VendorFloor", { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sell.lua",
			"SellRows.lua", "Search.lua", "BuyKit.lua", "Groups.lua" }, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			require("tests.helpers.frames").FrameMock(e)
		end)
		ns.test.Init()
		G = ns.Groups
	end)

	local function New(name, folder)
		return G.Save(nil, { name = name, text = "", type = "cloak", min = 0, max = 0, folder = folder })
	end

	it("an imported set goes into a folder of its name; a group's own folder= wins; old texts stay", function()
		local set = G.ParseSet("VFGS1:name=Feral Druid~name=A;type=cloak~name=B;type=cloak;folder=Other")
		assert.equal("Feral Druid", set.groups[1].folder)
		assert.equal("Other", set.groups[2].folder)
		assert.is_nil(G.ParseSet("VFGS1:name=~name=A;type=cloak").groups[1].folder)
		assert.is_nil(G.Parse("VFG1:name=A;type=cloak").folder)
		assert.is_nil((G.Parse("VFG1:name=A;type=cloak;folder=a%7Cb")))
		G.AddSet(set)
		assert.same({ "Feral Druid", "Other" }, G.Folders())
	end)

	it("a folder exports as a set and comes back as that folder", function()
		New("A", "Druid; 1")
		New("B", "Druid; 1")
		local text = G.ExportSet(G.InFolder("Druid; 1"), "Druid; 1")
		assert.is_nil(text:find("folder=", 1, true))
		assert.equal("Druid; 1", G.ParseSet(text).groups[2].folder)
		assert.equal("Druid; 1", G.Parse(G.Export(G.All()[1])).folder)
	end)

	it("move, rename, tick, delete; editing keeps the folder", function()
		local a, b = New("A", "X"), New("B")
		G.Save(a, { name = "A2", text = "", type = "cloak", min = 0, max = 0 })
		assert.equal("X", a.folder)
		G.MoveTo(b, "X")
		assert.equal(2, #G.InFolder("X"))
		a.ticked = true
		G.TickFolder("X")
		assert.is_true(a.ticked and b.ticked)
		G.TickFolder("X")
		assert.is_nil(a.ticked or b.ticked)
		G.ToggleFolder("X")
		G.RenameFolder("X", " Y| ")
		assert.same({ "Y" }, G.Folders())
		assert.is_true(G.Folded("Y"))
		assert.is_false(G.Folded("X"))
		G.MoveTo(b)
		assert.is_nil(b.folder)
		G.DeleteFolder("Y", false)
		assert.is_nil(a.folder)
		assert.equal(2, #G.All())
		assert.is_nil(next(ns.db.groupFolded))
		G.MoveTo(a, "Z")
		G.DeleteFolder("Z", true)
		assert.same({ b }, G.All())
	end)

	it("deleting asks twice; closing the second question keeps the groups", function()
		New("A", "X")
		local asked = {}
		env.LibStub = function() return { Confirm = function(_, _, o) asked[#asked + 1] = o end } end
		G.AskDeleteFolder("X")
		asked[1].onAccept()
		asked[2].onCancel()
		assert.equal(1, #G.All())
		assert.is_nil(G.All()[1].folder)
	end)

	it("the right-click menu moves a group", function()
		local a = New("A", "X")
		New("B", "Y")
		local entries = {}
		local function Node()
			return { CreateTitle = function() end, CreateButton = function(_, text, fn)
				entries[text] = fn
				return Node()
			end }
		end
		rawset(env, "MenuUtil", { CreateContextMenu = function(_, fill) fill(nil, Node()) end })
		G.GroupMenu(nil, a)
		assert.is_nil(entries.X)
		entries.Y()
		assert.equal("Y", a.folder)
	end)

	it("the list shows folder rows, hides a closed folder's groups and marks a partial tick", function()
		local a = New("A", "X")
		New("B", "X")
		New("C")
		local rows
		local Table = ns.Kit.Table
		ns.Kit.Table = function(parent, cols, h)
			local t = Table(parent, cols, h)
			if not rows then
				rows = {}
				t.SetRows = function(_, list) rows = list end
			end
			return t
		end
		a.ticked = true
		ns.BuyTabs.Groups.Build(env.CreateFrame("Frame"))
		assert.equal(4, #rows)
		assert.equal("X (2)", rows[1].cells[1])
		assert.equal("partial", rows[1].button.check)
		assert.equal(10, rows[2].indent)
		ns.RefreshWindow = function() G.Refresh() end
		rows[1].onClick(rows[1], "LeftButton")
		assert.equal(2, #rows)
		assert.equal("X", G.folderSel)
		rows[2].onClick(rows[2], "LeftButton")
		assert.is_nil(G.folderSel)
	end)
end)
