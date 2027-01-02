# Notes for Claude

VendorFloor: auction house sniper for WoW Forever (modern C_AuctionHouse API, Lua 5.1). Author and rights holder: Bencepo (Ben). All rights reserved, no open-source license.

## Area notes: read before you change that area

| File | Read when you touch |
|---|---|
| `docs/notes/sell.md` | Sell tab, price and give-up rules, sale history, own auctions, books, statistics, Today, item card |
| `docs/notes/groups.md` | Buy > Groups, group prices and finds, material groups, Market Flips, watchlist |
| `docs/notes/snipe-buy.md` | Snipe/Profit side, Buy search and purchases, crafting, disenchanting, minimums |
| `docs/notes/mailbox.md` | Mailbox, sending letters, sale mails |
| `docs/notes/waylaid.md` | Waylaid writs and crates |
| `docs/notes/scan.md` | Full scan, public scan API |
| `docs/notes/ui.md` | Windows, header, settings, tooltips, columns, BencepoUI, layout tool |

In these files and here, a newer decision wins over an older one. Also: `docs/API.md` (API contract), `docs/changes-2.1.md` and `docs/changes-2.2.md` (every single change), `CONTRIBUTING.md`.

## Rules

### Purchases and clicks
- No automated purchases. Every purchase, bid, post and cancel is the player's click, one click per purchase. Scans, big finds and timers never buy.
- Selecting never buys (Dec 30, a player bought a flip by clicking its row): `Select(d, button)` (Buy.lua) only gets a find ready (`MakeReady`) unless `button` is set, which only the gold button, its key and the small window's button do. Rows, the round and `ns.Gone` never pass it; a row click never buys. The button's text (`ns.BuyButtonState`) must always say what the click does.
- Never start a purchase, bid or cancel from a `UI:Confirm` button: the game blocked `StartCommoditiesPurchase` there (ADDON_ACTION_BLOCKED, Dec 28; cause not proven, the question had been opened by /vf click). Search.lua `Guarded` keeps the yes in `S.overOk`; the next click on the big button buys. The same happened to `DeleteCursorItem` (Jan 2): Cheapest.lua keeps the yes for the stack, the next click on its trash button deletes. Cheap stacks go with one click without a question (`Cheap.Asks`; Ben, Jan 2).
- Never register Send (mail) with `ns.GoldButton`, never resend mail by itself. The key and the macro never press Send or the small Snipe window's button.

### Items and prices
- Identify items and spells by their ID (Ben, Dec 2026). Never build a price key by hand (`id .. ":" .. level`): use `DealKey`/`ns.PlainKey`, `ns.NormKey(text)` for saved strings. Purchases through `ns.Paid.Find(id, name)`, never `db.paid[...]` by hand.
- Never divide a buyout by `quantity` by hand (see API quirks).
- Own auctions are never an offer of others (`ns.OwnInResults(key, name)`, `ns.OwnUnits(info)`, both include the account's other characters).
- A new place that values an item for resale has to use `ns.ResalePrice(price, key, least)`.
- Never at a loss without proof (Ben, Dec 29): a new verdict or button that sells to a merchant or disenchants must go through `M.Keep` or `ns.Paid.Keeps(id, link)`. Relaxed by tied-up capital (Dec 31, 3 days; `docs/notes/sell.md`).
- A new way to sell or buy goes into exactly one row of the daily balance; a new way to earn gets a function in `T.Data` and a line in `KINDS` (Today.lua).

### UI and language
- English is the source language: every UI text in the code is English; commands and descriptions stay English.
- Buttons in the UI instead of chat commands. Texts are never cut (`ns.FitLine`). No filter that no field on the page shows. A minimum stands where its finds are, never a second time in the settings.
- Amounts always in coin colours (`ns.Money`, `UI:Coins`), never a grey, green or red number. At most one small arrow next to an amount: green up = cheaper than usual or a profit; none = normal (usual price up to `ns.USUAL_TOLERANCE` = 10 % over it) or zero; red down = more expensive than usual or a loss. No green down, no red up.
- A new page with a primary button registers it with `ns.GoldButton(b, when)` (Buy.lua). Never call it "gold" in texts (other styles have other colours).
- Never build an extra window with a fixed or default theme: use `ns.DialogWindow` / `ns.ListWindow` (Lists.lua).
- Never call `AuctionHouseFrame:SetScale` in an addon: BencepoUI does it (`UI:AHScaleHold`), shared size with TransmogSweep.

### BencepoUI
`Libs/BencepoUI` is the shared toolkit of all Bencepo addons (nine addons) and must be the identical file in each (canonical: minor 39). Change it in one repo, bump the LibStub minor, copy it to the others: two different copies with the same minor make the result depend on load order. API summary: `docs/notes/ui.md`.

### Translations
- Translations live in `Locales.xxXX.lua`, listed in the .toc right after `Locales.lua`, each with a `## Notes-xxXX` line in the .toc; missing texts fall back to English, so they may lag. `L` returns its key.
- German (`deDE`) is checked by Ben. Russian (`ruRU`) is translated by Nafancheg: whenever Russian texts are missing, tag @Nafancheg in the pull request or issue that lists them.
- After adding or changing an English text run `python3 tools/locales.py` (rewrites `tools/Locales.template.lua`, which translators work from, lists missing texts per language; "no longer used" translations: delete; a test fails when the template lacks a text). `--carry` keeps the translation of a slightly changed text and marks it `-- review: was ...`; different placeholders are never carried.
- Texts in a table are marked in the table (`L["..."]`), never looked up through `L[variable]` (the tool does not see them; a test allows only the talent names and BencepoUI's sounds).
- Translations sent as an issue (template `translation.yml`) are committed by Claude with the translator credited in the CHANGELOG. Outside contributions only with the line "I agree to CONTRIBUTING.md" in the pull request.
- Coin letters come from the client (`GOLD_AMOUNT_SYMBOL` etc., `ns.GOLD`/`ns.SILVER`/`ns.COPPER`); ParseMoney reads them and always g/s/c too.

### Waylaid data (Ben, Dec 24)
Wowhead data (wowhead.com/forever or similar) is allowed only for the Waylaid tables: `tools/waylaid_data.json` (source per entry) -> `python3 tools/waylaid_data.py` -> `WaylaidStatic.lua` (generated, `--check` tells when stale). No value made up from a pattern. The rest of the addon stays on its own data.

### Release, versions, comments
- Release: new version heading at the top of `CHANGELOG.md` (`## 0.9.2`), push to `main`; the workflow tags, builds and uploads to CurseForge and Wago. It reaches players right away, so test changes in the game before pushing.
- At most one release per addon per week (Ben, Nov 2026). Collect tested changes under `## Unreleased` (releases nothing); the weekly release renames it to the version. Exception: hotfixes for Lua errors or a broken core feature go out at once.
- Versions (Ben, Dec 29): patch versions (2.1.1) only for fixes; new features always raise the middle number (2.2.0). No feature goes into a patch version.
- No betas (Ben, Dec 30: nobody tests them): every version goes out as stable.
- The changelog of a feature version is short (what is new, where things went, what was fixed); every single change goes into `docs/changes-<version>.md`.
- `WhatsNew.lua` is generated from `CHANGELOG.md`: `python3 tools/whatsnew.py` (`--check`; a test compares).
- Comments (Ben, Dec 2026): before each release read the comments on CurseForge (and Wago) and take open requests and bug reports into the release. After the release reply to everyone whose topic it covers (what changed, which version). Every reply is drafted first and posted only after Ben's go.

## Ben's standing decisions (details in the area notes)

- Profit sniping is about speed; a big find holds the round (Dec 25). Snipe finds are vendor finds, and with "Group finds" on (Jan 2, off by default) gear of your groups after them (`GroupSnipe.lua`); gear to disenchant is its own group (Dec 29).
- No gold tied up for long: after 3 days a bought item may be offered at today's price or go to merchant/disenchant, loss shown (Dec 31).
- One identical piece of gear up at a time (`ns.SellWaits`, `db.sellOne`; Dec 29). Never held only for lack of a buyer (Dec 29).
- A tick in Groups is no precondition (none ticked = all); no watchlist items are ever "held back" (Dec 28).
- The group "rest" is called Market Flips (Dec 28).
- The "Auction house (Blizzard)" style is gone (Dec 27).
- The ledger export for the website, `VendorFloor_Ledger()` and `web/` are gone (Jan 1 2027); Statistics shows the numbers. Nothing another Bencepo addon already does is built or kept here.
- The full scan button stays in the header; the scan starts with a click (retry after a long break: `docs/notes/scan.md`).

## API quirks of the Forever client (measured)

- `C_AuctionHouse.ReplicateItems` is throttled: sent while a search is under way it is dropped without an answer. Send only when `IsThrottledMessageSystemReady()`, resend on `AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED`; allowed every 15 minutes; details in `docs/notes/scan.md`.
- Item (non-commodity) search results group equal auctions of an unstackable item into one row: `quantity` = number of auctions, `buyoutAmount` = one auction's price. Use `ns.ItemResultUnit(item, buyout, quantity)` (Finds.lua; divides only by `ns.StackOf`). Commodities stay per unit.
- Item data events (ITEM_KEY_ITEM_INFO_RECEIVED, GET_ITEM_INFO_RECEIVED, ITEM_DATA_LOAD_RESULT) come in bursts: never loop over a list or redraw per event.
- Item data is forgotten within seconds when thousands were read: never rely on `C_Item.GetItemInfo` or `IsItemDataCachedByID` for an item read a while ago; `ns.GetItemInfo(id)` / `ns.KeepItemInfo(id)` (Locales.lua) keep it for the session.
- Never wait for `GetItemKeyInfo` of every browse row (24,000 rows, a few hundred names a second).
- Random suffixes: the link has no suffix field (it is a bonus ID); a variant is told by its name differing from the item's own. Browse rows carry it as `itemSuffix`, those of weapons too (checked Jan 2: suffix numbers in Snipe purchases since Dec 6, in every group search since Jan 1; the notes of Dec 27 said never). Never put weapons and armour into one group query (Dec 29: 19,370 rows and no weapon; cause inferred).
- A plain item's game item key carries its level only once the item is loaded.
- The game's item key is needed to open a find; browse results of other items during a `SearchForItemKeys` quick look are a late page of another round, never an answer: ignore them and let the wait run out.
- Prices are whole copper; Forever takes copper unit prices (19c sold), no 1 silver minimum.
- The owned auction list is empty until asked for (`ns.OwnKnown()`, at most 3 s).
- Merchant prices: `C_MerchantFrame.GetItemInfo` (Forever has no legacy `GetMerchantItemInfo`).
- `MenuUtil` exists on Forever 1.60.1 (one build noted an assert in `Blizzard_Menu.AcquireMenu`); without it a right-click ignores and says so.
- Anchoring a region to one that depends on it errors ("Cannot anchor to a region dependent on it", #146).
- `SetPropagateKeyboardInput` is banned by the taint guard. Buttons: `SetPushedTextOffset(0, 0)` (`ns.FlatButton`).
- `UnitName` returns first name and SURNAME; a mail recipient is "First Surname" (`S.Norm`). The game's 12 attachment slots hold at most 11 while composing.
- Mail: a mail whose gold was taken stays briefly with 0 gold; a sale mail's expiry counts from the sale. Hiding `MailFrame` closes the mailbox.

## Code invariants

- Sharing between core modules goes through `ns`. A file-level local another module needs is exported at the end of its file (`ns.X = X`, block "Shared with the files loaded after this one") and aliased at the top of the later file (`local X = ns.X`). Reassigned state (`ns.selected`, `ns.offset`, `ns.ahOpen`, ...) and functions called from earlier files (`ns.Refresh`, `ns.StartScan`, `ns.Tick`, ...) live on `ns` only. `db` is an upvalue in every file, set through `ns.SetDB` at ADDON_LOADED (`ns.ShareDB` registers a file).
- Every file stays below Lua 5.1's 200 locals per chunk (`luac5.1 -p`).
- Never add a key to `handlers` that is not an event: every key there is registered as one.
- Loops over group results: call `G.Step()` after each unit of work (processing is one coroutine, 4 ms a slice), never inside a sort comparator or pcall. Frame rate: no `RefreshWindow` from `G.ScanStatus`.
- Round, check and Snipe purchase code calls `ns.FindsChanged()` or sets `ns.findsSoon`, never `ns.Refresh()` (40 to 60 ms on the Sell side).
- The name in an item link only through `ns.LinkName`, item facts through `G.facts.Instant`; `ns.RefreshWindow` needs no guard.
- Best find: `ns.BestFind(list)`, never `view[1]` (column sort orders only the list).
- `ns.OwnQuery` never replaces a pending query.
- Never anchor to `row.price` or `row.value` in the Sell list (they move up for a note); use `row.colX`, `row.nameX`. A new price rule needs its note.
- Never keep anything only in a search group that cannot be found again from the stored prices.
- Features (Ben, Dec 28): Buy and Sell can be switched off, Snipe stays. `db.featureBuy`/`db.featureSell` (nil = on), read `ns.FeatureOn(key)`, set only `ns.SetFeature(key, on)`. A new way into Buy or Sell, or new background work of theirs, has to check the feature. Sales recording, price data, public API and price sharing run whatever is off. `tests/features_spec.lua`.
- Public API `VendorFloorAPI` (version 1, `docs/API.md`; Ben, Dec 24: VendorFloor's scans are the data base of his other addons): the contract only grows, never rename or remove a field.
- Price keys: one key per item. `DealKey` writes level 0 for everything that is no weapon or armour (`ns.KeepsLevel`), has no suffix and no battle pet. Shared prices go by item ID on the wire and in `db.share`.
- `db.lowDays[pk]`, `db.prices[pk]`, `.days`/`.units` of `db.marketHistory[pk]` are packed strings or tables: only through `ns.Days` (`DayPack.lua`; `docs/notes/scan.md`). The saved file may hold at most 262,144 different constants.
- Saved data is migrated once with a flag (e.g. `ns.MigratePriceKeys`, `db.priceKeys`, `db.minsSplit`, `db.saleMailFix`).

## Layout

Load order is the `.toc`; each file only needs the ones it works on. `Libs/` holds the libraries.

| File | Content |
|---|---|
| `Core.lua` | constants, defaults, shared state, money formatting, log, query sending (`Send`), `ns.FitLine` |
| `DayPack.lua` | price history by day as packed strings: `ns.Days`, migration, `/vf history pack` and `unpack`, bundles in the saved file |
| `Variants.lua` | links of random-suffix variants (suffix by bonus ID) |
| `Finds.lua` | candidates, find list, watch list, hot items, `ns.MINS`, `DealKey` |
| `Sources.lua` | parts of the item list, which round is next, what became of each find |
| `Scan.lua` / `Buy.lua` / `BigFind.lua` | browse, quick and watchlist rounds / checking and buying / big finds |
| `Prices.lua` / `Targets.lua` | price history, usual and believable prices (`ns.Robust`) / what you paid (`ns.Paid`), group books |
| `MarketHistory.lua` | daily lows for Market Flips |
| `AtrImport.lua` / `Disenchant.lua` | one-time read-only import of Auctionator's history / disenchant table and values |
| `FullScan.lua` / `API.lua` | full scan, price check of crafting and disenchant materials / public scan API |
| `UI.lua` / `Window.lua` / `Settings.lua` / `Sides.lua` | list, refresh, AH tab, widgets / `BuildUI`, text windows / settings window / the three sides and the switch (keys `"shop"` = Buy, `"buy"` = Profit/Snipe, `"sell"` = Sell) |
| `Search.lua` / `Stats.lua` | Buy side (tabs, search, buying) / statistics |
| `VendorFloor.lua` | entry point: `Tick`, events (`handlers`), slash commands, `ns.test` |
| `Trade.lua` / `Basket.lua` | purchases, mail collection, merchant sales / disenchant basket |
| `Craft.lua` / `CraftPlan.lua` / `CraftInfo.lua` | crafting tab, `ns.CraftPrice` / reagent runs, ignored recipes, stock / lines in the profession window |
| `Sales.lua` / `Sell.lua` / `SellRows.lua` | own sales and history / Sell tab and price logic / row decoration, own price |
| `Auctions.lua` / `AuctionsSum.lua` | your auctions, undercut check, cancel / summary bar, sold in the mail |
| `Export.lua` / `Community.lua` / `Comm.lua` | realm name, own prices for sharing, minimap button (right-click: Statistics) / community prices / price sharing in game (opt-in) |
| `Lists.lua` / `Tooltip.lua` / `Cheapest.lua` / `Intro.lua` | extra and list windows / item tooltip lines / cheapest bag items / first steps |
| `BuyKit.lua` / `SearchHistory.lua` / `Shopping.lua` / `History.lua` | Buy tab widgets (`Kit.Register`, `Kit.Table`) / search history / shopping lists, Search home / price history |
| `GroupList.lua` / `Groups.lua` / `GroupsEdit.lua` / `GroupsMat.lua` / `GroupScan.lua` / `GroupLearn.lua` / `GroupSnipe.lua` | group list / Groups tab / texts, folders, edit window / material groups / groups from the full scan, own groups / learning, held back / group finds on Snipe |
| `Snipe.lua` / `DayBar.lua` | Snipe page, small window / bar for the day, merchant panel |
| `Mailbox.lua` / `MailSend.lua` / `MailLetter.lua` | mailbox page / send / read letters |
| `ItemCard.lua` / `Better.lua` / `Today.lua` | item card / worth more than the merchant pays / Today |
| `WaylaidStatic.lua` (generated) / `WaylaidData.lua` / `WaylaidRoute.lua` / `Waylaid.lua` | Waylaid writs and crates |
| `Locales.lua` / `Locales.xxXX.lua` / `WhatsNew.lua` (generated) | item info shims and `L` / translations / What's new lines |

`docs`, `tests`, `tools`, `media` and `*.md` are excluded from the package (`.pkgmeta`).

## Not built on purpose (Dec 29)

One list for watchlist, shopping lists and material groups, and one price store (both change saved data: deferred to 2.2 then); sales numbers from Blizzard's API (terms of use not checked).

## Tests

- Before release: `busted` (`tests/*_spec.lua`, WoW mock in `tests/helpers/wow.lua`). CI also runs luacheck and LuaLS with the WoW API annotations.
- Tests that load `VendorFloor.lua` get all core modules (the helper expands the `.toc`; it also loads `GroupsEdit.lua` with `Groups.lua`). The mock answers unknown globals with a stub, so a reference broken by moving code does not fail a test: check with `luacheck --no-config --std lua51` that a moved file reads no former local as a global.
- `tests/settings_window_spec.lua` builds the whole settings window with the real BencepoUI.
- Pages outside the game: `lua5.1 tools/layout/pages.lua DIR`, then `python3 tools/layout/draw.py DIR` (pictures, lists uncentred button contents). Run after layout changes, before asking Ben to look. Font widths differ a few %; not covered: disenchant basket, first steps.
- `tests/work_budget_spec.lua` counts game reads, redraws and queries per action: when it fails, make the action do less work; raise a budget only for work the action really needs, and say why in its comment.
- Area tests are named in the notes files.
