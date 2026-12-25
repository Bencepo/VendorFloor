local wow = require("tests.helpers.wow")

-- Ben's eleventh round (Dec 25): Fast scan of the Crates and Writs pages scans only the crates or
-- writs (materials after asking, or in the Goal planner), the crafting tab's right-click menu with
-- the ignored recipes, the window on its own closes with its X and Esc and stays in place.
describe("round 11 (Dec 25)", function()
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

	local WAYLAID = { "Lists.lua", "Tooltip.lua", "BuyKit.lua", "Shopping.lua", "History.lua", "WaylaidStatic.lua", "WaylaidData.lua", "WaylaidRoute.lua", "Waylaid.lua" }

	describe("Waylaid Fast scan", function()
		local W
		before_each(function()
			Load(WAYLAID, function(e) e.UnitFactionGroup = function() return "Horde" end end)
			W = ns.Waylaid
			for k in pairs(W.DB().crates) do W.DB().crates[k] = nil end
			W.DB().crates["i:1"] = { key = "i:1", id = 70001, name = "Waylaid Crate: One", kind = "crate", favor = 5,
				options = { { mats = { { id = 80001, name = "Mat A", need = 4 }, { id = 80002, name = "Mat B", need = 2 } } } } }
			W.DB().crates["i:2"] = { key = "i:2", id = 70002, name = "Waylaid Crate: Two", kind = "crate", favor = 10,
				options = { { mats = { { id = 80002, name = "Mat B", need = 1 }, { id = 80003, name = "Mat C", need = 1 } } } } }
			W.DB().crates["w:1"] = { key = "w:1", id = 70100, name = "Craftsman's Writ: X", kind = "writ", rep = 100,
				options = { { mats = { { id = 80009, name = "Mat W", need = 1 } } } } }
		end)

		it("queues only the crates of the page; the materials are kept apart for the question", function()
			local items, mats = W.KindItems("crate")
			local ids = {}
			for _, m in ipairs(items) do ids[#ids + 1] = m.id end
			table.sort(ids)
			assert.same({ 70001, 70002 }, ids)
			local matIds = {}
			for _, m in ipairs(mats) do matIds[#matIds + 1] = m.id end
			table.sort(matIds)
			assert.same({ 80001, 80002, 80003 }, matIds) -- no doubles, no writ material
		end)

		it("materials with a recent price are not offered again", function()
			W.listings[80001] = { a = { { 10, 5 } }, at = os.time() }
			local _, mats = W.KindItems("crate")
			for _, m in ipairs(mats) do assert.is_not.equal(80001, m.id) end
		end)

		it("after a finished scan it asks once; agreeing scans the materials, counted as scanned", function()
			local asked
			W.OfferMaterials = function(kind, mats) asked = { kind = kind, n = #mats, mats = mats } end
			ns.ahOpen = true
			rawset(env, "C_Timer", { After = function() end })
			W.FastScanKind("crate")
			local f = W.fast
			assert.truthy(f)
			-- the run as the game would end it: the build, then the last answer
			local more = f.build(f)
			assert.equal(2, #more)
			f.doneText(f)
			f.onDone(f)
			assert.equal("crate", asked.kind)
			assert.equal(3, asked.n)
			W.fast = nil
			W.FastScanMaterials(asked.mats)
			assert.truthy(W.fast)
			assert.is_true(W.fast.scanAll)
			assert.truthy(W.PricedText():find("of 3 scanned", 1, true))
		end)

		it("a stopped scan asks nothing", function()
			local asked = false
			W.OfferMaterials = function() asked = true end
			ns.ahOpen = true
			rawset(env, "C_Timer", { After = function() end })
			W.FastScanKind("crate")
			local f = W.fast
			f.build(f)
			W.StopFast()
			assert.is_false(asked)
		end)

		it("the Goal planner searches the materials of the crates it plans with", function()
			W.listings[70001] = { a = { { 100, 5 } }, at = os.time() }
			W.listings[70002] = { a = { { 100, 5 } }, at = os.time() }
			local live = W.PlanTargets({ kind = "favor", missing = 30 })
			local ids = {}
			for _, m in ipairs(live) do if m.id then ids[m.id] = true end end
			assert.is_true(ids[80001] and ids[80002] and ids[80003])
			assert.is_nil(ids[80009])
		end)
	end)

	describe("crafting tab: ignore and restore", function()
		local P
		before_each(function()
			Load({ "Craft.lua", "CraftPlan.lua" })
			P = ns.CraftPlan
			ns.RefreshWindow = function() end
			ns.SetStatus = function() end
		end)

		-- a menu description that records what MenuUtil would show
		local function Root()
			local root = { items = {} }
			local function node(label, fn)
				local n = { label = label, fn = fn, items = {} }
				n.CreateButton = function(self, l, f) local c = node(l, f) self.items[#self.items + 1] = c return c end
				n.CreateTitle = function(self, l) self.items[#self.items + 1] = { title = l } end
				n.CreateDivider = function(self) self.items[#self.items + 1] = { divider = true } end
				return n
			end
			root = node("root")
			return root
		end
		local function Find(n, label)
			for _, c in ipairs(n.items) do if c.label == label then return c end end
		end

		it("right-click menu: Ignore this recipe, then Show ignored recipes (n) with each one and Show all", function()
			local a = { id = 11, name = "Elixir A", recipe = "Elixir A" }
			local b = { id = 12, name = "Elixir B", recipe = "Elixir B" }
			local root = Root()
			P.FillMenu(root, a)
			assert.is_nil(Find(root, "Show ignored recipes (0)"))
			Find(root, "Ignore this recipe").fn()
			assert.equal(1, P.HiddenCount())
			root = Root()
			P.FillMenu(root, b)
			Find(root, "Ignore this recipe").fn()
			assert.equal(2, P.HiddenCount())
			root = Root()
			P.FillMenu(root, a)
			local sub = Find(root, "Show ignored recipes (2)")
			assert.truthy(sub)
			assert.truthy(Find(sub, "Show Elixir A"))
			Find(sub, "Show Elixir B").fn()
			assert.equal(1, P.HiddenCount())
			assert.equal("Elixir A", P.IgnoredList()[1].label)
			root = Root()
			P.FillMenu(root, b)
			Find(Find(root, "Show ignored recipes (1)"), "Show all").fn()
			assert.equal(0, P.HiddenCount())
		end)

		it("the right-click of a row opens the menu, not hides at once", function()
			local opened
			rawset(env, "MenuUtil", { CreateContextMenu = function(anchor, fn) opened = anchor fn(nil, Root()) end })
			local row = { craft = { id = 13, name = "Elixir C" } }
			ns.CraftClick(row, "RightButton")
			assert.equal(row, opened)
			assert.equal(0, P.HiddenCount())
		end)
	end)

	describe("the window on its own", function()
		before_each(function()
			Load()
			rawset(env, "InCombatLockdown", function() return false end)
		end)

		local function Frame()
			local f = { shown = true, propagate = nil, points = {} }
			function f:Hide() self.shown = false end
			function f:SetPropagateKeyboardInput(v) self.propagate = v end
			function f:ClearAllPoints() self.points = {} end
			function f:SetPoint(...) self.points[#self.points + 1] = { ... } end
			function f:SetClampedToScreen(v) self.clamped = v end
			function f:EnableKeyboard(v) self.keyboard = v end
			return f
		end

		it("Esc closes it on its own (UISpecialFrames), inside the auction house the game's Esc decides", function()
			local list = { "SomeFrame" }
			rawset(env, "UISpecialFrames", list)
			ns.SoloEsc(true)
			ns.SoloEsc(true)
			assert.same({ "SomeFrame", "VendorFloorFrame" }, list)
			ns.SoloEsc(false)
			assert.same({ "SomeFrame" }, list)
		end)

		it("opens where it was left, else next to the profession window, clamped", function()
			rawset(env, "UIParent", { GetWidth = function() return 1920 end, GetHeight = function() return 1080 end, GetEffectiveScale = function() return 1 end })
			local prof = { IsShown = function() return true end }
			rawset(env, "ProfessionsFrame", prof)
			local f = Frame()
			db.soloPoint = nil
			ns.PlaceSolo(f)
			assert.equal("TOPLEFT", f.points[1][1])
			assert.equal(prof, f.points[1][2])
			assert.is_true(f.clamped)
			db.soloPoint = { 500, 400 }
			ns.PlaceSolo(f)
			assert.same({ "CENTER", env.UIParent, "BOTTOMLEFT", 500, 400 }, f.points[1])
			-- a place off the screen (another resolution) is not used
			db.soloPoint = { 5000, 400 }
			ns.PlaceSolo(f)
			assert.equal(prof, f.points[1][2])
			-- the move saves the centre
			f.GetCenter = function() return 640, 300 end
			f.GetEffectiveScale = function() return 1 end
			ns.SaveSolo(f)
			assert.same({ 640, 300 }, db.soloPoint)
		end)
	end)
end)
