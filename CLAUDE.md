# Notes for Claude

VendorFloor: auction house sniper for WoW Forever (modern C_AuctionHouse API, Lua 5.1). Author and rights holder: Bencepo. All rights reserved, no open-source license.

## Layout

- Core modules, loaded in this order (`.toc`); each file only needs the ones it works on:
  - `Core.lua`: constants, defaults, shared state tables, money formatting, log, query sending (`Send`).
  - `Finds.lua`: candidates, the find list, watch list, hot items. `Scan.lua`: browse, quick and watchlist rounds. `Buy.lua`: checking and buying.
  - `Prices.lua`: price history and usual prices. `Disenchant.lua`: disenchant table, learned results, values.
  - `FullScan.lua`: full scan, price check of the crafting tab and of disenchant materials.
  - `UI.lua`: result list, refresh, AH tab, flat widgets. `Window.lua`: `BuildUI`, text windows. `Settings.lua`: settings window.
  - `VendorFloor.lua`: entry point: `Tick`, events (`handlers`), slash commands, `ns.test` (internals for the tests).
- `Trade.lua` (purchases, mail collection, merchant sales), `Basket.lua` (disenchant basket), `Craft.lua` (crafting tab), `Sales.lua` (own auctions), `Export.lua` (ledger export, minimap button), `Locales.lua` (item info shims and `L`, which returns its key), `Locales.xxXX.lua` (translations, loaded only on that client language).
- `Libs/BencepoUI`: shared settings-window toolkit of all Bencepo addons; must be the same file in each (canonical: minor 6, Nov 2026). Change it in one repo, bump the LibStub minor, copy it to the others: two different copies with the same minor make the result depend on load order.
- `web/index.html`: the ledger page on bencepo.github.io/vendorfloor.

## Rules

- Sharing between the core modules goes through `ns`. A file-level local another module needs is exported at the end of its file (`ns.X = X`, block "Shared with the files loaded after this one") and aliased at the top of the later file (`local X = ns.X`). State that is reassigned (`ns.selected`, `ns.offset`, `ns.ahOpen`, ...) and functions called from files loaded earlier (`ns.Refresh`, `ns.StartScan`, `ns.Tick`, ...) live on `ns` only. `db` is an upvalue in every file, set through `ns.SetDB` at ADDON_LOADED (`ns.ShareDB` registers a file). Every file stays below Lua 5.1's 200 locals per chunk (`luac5.1 -p`). Never add a key to `handlers` that is not an event: every key there is registered as one.
- Tests that load `VendorFloor.lua` get all core modules (tests/helpers/wow.lua expands it from the `.toc`). The mock answers unknown globals with a stub, so a reference broken by moving code does not fail a test: check with `luacheck --no-config --std lua51` that a moved file reads no former local as a global.
- English is the source language: every UI text is written in English in the code, commands and descriptions stay English. Translations (since Dec 2026) live in `Locales.xxXX.lua`, listed in the .toc right after `Locales.lua`; missing texts fall back to English, so they may lag behind. German (`deDE`) is checked by Ben. Translators work from `tools/Locales.template.lua`: after adding or changing an English text, run `python3 tools/locales.py` (rewrites the template, lists missing texts per language; a test fails when the template lacks a text). Translations sent as an issue (template `translation.yml`) are committed by Claude with the translator credited in the CHANGELOG. Outside contributions only with the line "I agree to CONTRIBUTING.md" in the pull request (rights transfer). Each translation has a `## Notes-xxXX` line in the .toc (the addon list text in that language). Coin letters come from the client (`GOLD_AMOUNT_SYMBOL` etc., set in `Locales.lua` as `ns.GOLD`/`ns.SILVER`/`ns.COPPER`); ParseMoney reads them and always g/s/c too. Buttons in the UI instead of chat commands. Never `SetFont` with the file from `GetFont()`: it replaces the font family (other alphabets) by one file; use font objects (`SetFontObject`, templates).
- `C_AuctionHouse.ReplicateItems` (full scan) is a throttled message: sent while a search is still under way it is dropped without an answer. Only send it when `IsThrottledMessageSystemReady()` is true, and resend on `AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED`. Since 0.9.2 continuous mode leaves the full scan to the button. Tested by Ben (Nov 2026): the full scan only comes when the player clicks; one started without a click is not answered. Keep it on the button.
- Test before release: `busted` (tests/*_spec.lua, WoW mock in tests/helpers/wow.lua). CI also runs luacheck and LuaLS with the WoW API annotations.
- Release: new version heading at the top of `CHANGELOG.md` (`## 0.9.2`), push to `main`; the workflow tags, builds and uploads to CurseForge and Wago. The release reaches players right away, so test changes in the game before pushing.
- Release rhythm (Ben, Nov 2026): at most one release per addon per week. Tested changes are collected under `## Unreleased` at the top of `CHANGELOG.md` (the workflow only releases a numbered heading, so pushes to `main` with `## Unreleased` release nothing); the weekly release renames it to the version. Exception: hotfixes for Lua errors or a broken core feature go out at once.
