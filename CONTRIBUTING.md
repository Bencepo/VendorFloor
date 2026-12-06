# Contributing to VendorFloor

Thanks for wanting to help. VendorFloor is not open source (see `LICENSE`): it stays the property of Bencepo, who may relicense or sell it. Contributions are welcome under the terms below.

## Rights to your contribution

By opening a pull request you confirm that:

1. The contribution is your own work, and you have the right to submit it.
2. You grant Bencepo a perpetual, worldwide, irrevocable, royalty-free and transferable right to use, modify, publish, sublicense and sell your contribution as part of VendorFloor or any work based on it, also commercially, and to transfer these rights to others.
3. You will not claim any rights against Bencepo or later owners of VendorFloor for this use.
4. You may be credited by name in the changelog or on the addon page. Say so in the pull request if you prefer not to be.

Please state in the pull request: **"I agree to CONTRIBUTING.md."** Pull requests without that line cannot be merged.

## Translations

VendorFloor speaks English, German (Deutsch) and Russian (Русский) so far, following the game client's language. More languages are welcome. You do not need to know Lua or Git.

### The easy way (no GitHub know-how)

1. Open a [translation issue](https://github.com/Bencepo/VendorFloor/issues/new?template=translation.yml) and name your language. That way nobody translates the same language twice.
2. Download [`tools/Locales.template.lua`](tools/Locales.template.lua). It holds every text of VendorFloor, English on both sides.
3. Translate the right side of each line, between the quotes. Leave the left side as it is.
4. Attach the file to your issue (rename it to `.txt` if GitHub refuses `.lua`) and tick the box that you agree to this document.

Bencepo adds it to the addon and credits you in the changelog and on the addon page. If you like, translate the one-line addon description for the addon list as well (the `## Notes:` line in `VendorFloor.toc`) and put it in the issue.

### With a pull request

1. Copy `tools/Locales.template.lua` to `Locales.xxXX.lua` in the main folder, with your client language for `xxXX` (`frFR`, `esES`, `esMX`, `itIT`, `ptBR`, `koKR`, `zhCN`, `zhTW`). Set the same code in its `GetLocale()` line.
2. Translate the right side of each line.
3. Add the file to `VendorFloor.toc`, below the other `Locales.xxXX.lua` lines, and a line `## Notes-xxXX: ...` with the addon description in your language below the other `Notes-` lines (it shows in the game's addon list).
4. Optional: run `busted`. `tests/locales_spec.lua` checks the placeholders and the `.toc`.
5. Test in the game (see below), then open the pull request with the line **"I agree to CONTRIBUTING.md"** and say whether you checked the layout.

### Rules

- Keep every placeholder (`%s`, `%d`, `%%`, ...) in the same order. `%s` is often an amount of money or an item link, `%d` a number.
- Keep texts short where space is tight (buttons, tabs, column headers, input labels). Buttons grow with their text, labels above input fields are cut off.
- Slash commands (`/vfloor ...`) stay English.
- Amounts: VendorFloor shows and reads the coin letters of the game client (German `g s k`, Russian `з с м`, French `po pa pc`, ...); `g`, `s` and `c` always work too. Nothing to do for you. Only if your client gets them wrong, set them in your file: `ns.GOLD, ns.SILVER, ns.COPPER = "g", "s", "k"`.
- English is the source. New or changed texts appear in English until the translation is updated: translations may lag behind. `python3 tools/locales.py` lists what is missing per language.

### Testing in the game

Your translation only loads on a client in its language. To check it on another client, remove `or GetLocale() ~= "xxXX"` from the second line of your file for the test, restart the game (a new file or a changed `.toc` needs a restart, `/reload` is not enough) and look at the auction house tab, the menu, the watchlist and ignore list, the settings window and the tooltips. Put the line back afterwards.

### Keeping a translation up to date

Run `python3 tools/locales.py` (or ask in your issue): it lists the texts your language is missing. Open a new pull request or issue with the additions.

## Code

Bug reports and ideas are best opened as an issue first. Code changes must pass `busted`, `luacheck` and the LuaLS check of the CI.
