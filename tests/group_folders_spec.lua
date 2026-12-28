local wow = require("tests.helpers.wow")

-- 2.0.2: folders of search groups.
describe("group folders", function()
	local ns, env, G

	local function Load(more)
		local files = { "Locales.lua", "MarketHistory.lua", "VendorFloor.lua", "Trade.lua", "Sell.lua",
			"SellRows.lua", "Search.lua", "BuyKit.lua", "GroupList.lua", "Groups.lua" }
		for _, f in ipairs(more or {}) do files[#files + 1] = f end
		ns, env = wow.Load("VendorFloor", files, function(e)
			e.VendorFloorDB = {}
			e.Enum = e.Enum or {}
			rawset(e.Enum, "BagIndex", { ReagentBag = 5 })
			require("tests.helpers.frames").FrameMock(e)
		end)
		ns.test.Init()
		G = ns.Groups
	end
	before_each(function() Load() end)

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

	local function Popups()
		local asked, keep = {}, { over = false }
		env.LibStub = function() return { Confirm = function(_, _, o)
			asked[#asked + 1] = o
			return { cancelButton = { IsMouseOver = function() return keep.over end } }
		end } end
		return asked, keep
	end

	it("deleting a folder asks once: Keep groups or Delete all; closing the question does nothing", function()
		New("A", "X")
		New("B")
		local asked, keep = Popups()
		G.AskDeleteFolder("X")
		assert.equal(1, #asked)
		assert.equal("Delete all", asked[1].accept)
		assert.equal("Keep groups", asked[1].cancel)
		asked[1].onCancel() -- the x or Escape
		assert.equal("X", G.All()[1].folder)
		keep.over = true
		asked[1].onCancel()
		assert.equal(2, #G.All())
		assert.is_nil(G.All()[1].folder)
		G.MoveTo(G.All()[1], "X")
		G.AskDeleteFolder("X")
		asked[2].onAccept()
		assert.equal(1, #G.All())
		assert.equal("B", G.All()[1].name)
	end)

	-- the list widget with its rows caught
	local function Built()
		local list = { rows = {} }
		local Make = ns.GroupList
		ns.GroupList = function(parent)
			local t = Make(parent)
			local set = t.SetRows
			t.SetRows = function(self, rows) list.rows = rows set(self, rows) end
			list.widget = t
			return t
		end
		ns.RefreshWindow = function() G.Refresh() end
		ns.db.groupCatOpen = { jewelry = true } -- cloaks
		ns.BuyTabs.Groups.Build(env.CreateFrame("Frame"))
		return list
	end

	it("the x on a group asks once; Shift-click deletes at once", function()
		New("A")
		New("B")
		local asked = Popups()
		local shift = false
		rawset(env, "IsShiftKeyDown", function() return shift end)
		local list = Built()
		list.rows[2].del.onClick()
		assert.equal(1, #asked)
		assert.equal(2, #G.All())
		asked[1].onAccept()
		assert.equal(1, #G.All())
		shift = true
		list.rows[2].del.onClick()
		assert.equal(1, #asked)
		assert.equal(0, #G.All())
	end)

	it("Shift-click on a folder's x deletes it with its groups", function()
		New("A", "X")
		New("B", "X")
		New("C")
		local asked = Popups()
		rawset(env, "IsShiftKeyDown", function() return true end)
		local list = Built()
		list.rows[2].del.onClick()
		assert.equal(0, #asked)
		assert.equal(1, #G.All())
	end)

	it("the ticked groups are deleted after one question", function()
		New("A").ticked = true
		New("B")
		New("C").ticked = true
		local asked = Popups()
		G.AskDeleteTicked()
		assert.equal(3, #G.All())
		asked[1].onAccept()
		assert.equal(1, #G.All())
		assert.equal("B", G.All()[1].name)
	end)

	it("Delete all always asks, also with Shift, and offers the export first", function()
		New("A", "X")
		New("B")
		rawset(env, "IsShiftKeyDown", function() return true end)
		local buttons = {}
		ns.DialogWindow = function()
			local w = env.CreateFrame("Frame")
			w.dy, w.title = 0, w:CreateFontString()
			w:Hide()
			return w
		end
		ns.DialogButton = function(parent)
			assert.is_table(parent.title)
			local b = env.CreateFrame("Button")
			buttons[#buttons + 1] = b
			return b
		end
		local copied
		ns.ShowCopy = function(_, text) copied = text end
		local w = G.AskDeleteAll()
		assert.is_true(w:IsShown())
		assert.equal(2, #G.All())
		buttons[1].scripts.OnClick() -- Export first
		assert.is_false(w:IsShown())
		assert.equal(2, #G.ParseSet(copied).groups)
		assert.equal(2, #G.All())
		G.AskDeleteAll()
		buttons[2].scripts.OnClick() -- Cancel
		assert.equal(2, #G.All())
		G.AskDeleteAll()
		buttons[3].scripts.OnClick() -- Delete all
		assert.equal(0, #G.All())
	end)

	it("the list look: compact by default with class chips that filter, classic without", function()
		local a = New("Bear Staves 21-30", "X")
		a.class, a.text, a.min, a.max = "DRUID", "of the Bear", 21, 30
		New("Cloaks").class = "MAGE"
		assert.equal("compact", ns.db.groupLook)
		assert.is_false(ns.db.groupClassChips)
		local list = Built()
		assert.equal(0, #list.widget.chipData)
		G.filter = "MAGE"
		G.Refresh()
		assert.is_nil(G.filter) -- without the chips nothing filters
		ns.db.groupClassChips = true
		G.Refresh()
		local chips = list.widget.chipData
		assert.equal("All", chips[1].text)
		assert.equal(3, #chips)
		assert.equal("compact", list.widget.look)
		assert.equal("Bear", list.rows[3].suffix)
		assert.equal("Staves", list.rows[3].short)
		assert.equal("21–30", list.rows[3].levels)
		chips[3].onClick() -- Mage
		assert.equal("MAGE", G.filter)
		assert.equal(2, #list.rows)
		assert.equal("Cloaks", list.rows[2].cells[1])
		ns.db.groupLook = "classic"
		G.Refresh()
		assert.equal("classic", list.widget.look)
		assert.equal(0, #list.widget.chipData)
		assert.equal(4, #list.rows) -- the filter is the compact look's only
		list.widget:Scroll(-1)
	end)

	it("Select all ticks every group of the filter, a second click unticks them; folders follow", function()
		local a, b, c = New("A", "F"), New("B", "F"), New("C")
		a.class, b.class = "DRUID", "MAGE"
		ns.db.groupClassChips = true
		local list = Built()
		assert.equal("Select all", list.widget.selectAll.text)
		list.widget.selectAll.onClick()
		assert.equal(3, #G.Ticked())
		assert.equal("Unselect all", list.widget.selectAll.text)
		assert.is_true(list.rows[2].button.check) -- the folder of A
		list.widget.selectAll.onClick()
		assert.equal(0, #G.Ticked())
		for _, chip in ipairs(list.widget.chipData) do
			if chip.text == "Mage" then chip.onClick() break end
		end
		list.widget.selectAll.onClick()
		assert.same({ b }, G.Ticked())
		assert.is_nil(c.ticked)
		G.filter = nil
		G.Refresh()
		assert.equal("partial", list.rows[2].button.check)
		ns.db.groupLook = "classic"
		G.Refresh()
		assert.equal("Select all", list.widget.selectAll.text)
	end)

	it("one button closes all categories and folders, and opens them again", function()
		local a = New("A", "F")
		New("B", "F")
		New("C")
		a.ticked = true
		local list = Built()
		ns.db.wishlist = ns.db.wishlist or {}
		for _, look in ipairs({ "compact", "classic" }) do
			ns.db.groupLook = look
			G.FoldAll(false)
			G.Refresh()
			local open = #list.rows
			assert.is_true(list.widget.foldAll.open)
			assert.equal("Collapse all", list.widget.foldAll.tip[1])
			assert.is_not_nil(list.widget.fold)
			list.widget.foldAll.onClick()
			G.Refresh()
			assert.is_true(G.Folded("F"))
			for _, row in ipairs(list.rows) do
				assert.is_not_nil(row.cat)
				assert.is_not_true(row.open)
			end
			assert.is_false(list.widget.foldAll.open)
			assert.equal("Expand all", list.widget.foldAll.tip[1])
			list.widget.foldAll.onClick()
			G.Refresh()
			assert.is_false(G.Folded("F"))
			assert.equal(open, #list.rows)
			assert.is_true(open >= 5) -- category, folder, three groups
		end
		assert.same({ a }, G.Ticked(true))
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
		local Make = ns.GroupList
		ns.GroupList = function(parent)
			local t = Make(parent)
			t.SetRows = function(_, list) rows = list end
			return t
		end
		a.ticked = true
		ns.db.groupCatOpen = { jewelry = true }
		ns.BuyTabs.Groups.Build(env.CreateFrame("Frame"))
		assert.equal(5, #rows)
		assert.equal("jewelry", rows[1].cat)
		assert.equal("X (2)", rows[2].cells[1])
		assert.equal("partial", rows[2].button.check)
		assert.equal(22, rows[3].indent)
		ns.RefreshWindow = function() G.Refresh() end
		rows[2].onClick(rows[2], "LeftButton")
		assert.equal(3, #rows)
		assert.equal("X", G.folderSel)
		rows[3].onClick(rows[3], "LeftButton")
		assert.is_nil(G.folderSel)
	end)

	it("the page shows held back finds under a line of their own, closed until opened", function()
		Load({ "GroupsMat.lua", "GroupScan.lua", "GroupLearn.lua", "Sales.lua" })
		env.items[501] = { name = "Ranger Cloak", sell = 100, classID = 4, subclassID = 1, equipLoc = "INVTYPE_CLOAK", minLevel = 30, ilvl = 35, quality = 2 }
		local group = New("A")
		local function Find(name) return { id = 501, name = name, unit = 100, price = 1000, full = 1000, vendor = 100, ratio = 10, level = 35, key = { itemID = 501, itemLevel = 35, itemSuffix = 0 },
			group = group, deposit = 0, qty = 1, below = 2 } end
		local bear, owl = Find("Ranger Cloak of the Bear"), Find("Ranger Cloak of the Owl")
		G.Stock.Held = function(c) if c == bear then return "tries", 7 end end
		G.found[group], G.sel = { bear, owl }, group
		G.result = { groups = { group }, list = { bear, owl }, at = env.time() }
		local rows
		local Make = ns.Kit.Table
		ns.Kit.Table = function(...)
			local t = Make(...)
			local set = t.SetRows
			t.SetRows = function(self, list) rows = list set(self, list) end
			return t
		end
		ns.BuyTabs.Groups.Build(env.CreateFrame("Frame"))
		ns.RefreshWindow = function() G.Refresh() end
		G.Refresh()
		assert.equal(2, #rows)
		assert.equal(5, #rows[1].cells)
		assert.truthy(rows[1].subs[5]:find("h$") or rows[1].subs[5] == "new")
		assert.is_true(rows[2].wide)
		assert.is_false(rows[2].open)
		assert.truthy(rows[2].cells[1]:find("Held back (1)", 1, true))
		rows[2].onClick(rows[2], "LeftButton")
		assert.equal(3, #rows)
		assert.is_true(rows[3].dim)
		assert.is_true(rows[2].open)
	end)
end)
