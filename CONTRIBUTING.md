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

- English is the source language. Every text is written in English in the code; `L["..."]` returns its key when no translation exists.
- A translation is one file, `Locales.xxXX.lua` (for example `Locales.deDE.lua`), listed in `VendorFloor.toc` right after `Locales.lua`. Copy an existing translation file as a template: it must only apply when `GetLocale()` matches.
- Keep every placeholder (`%s`, `%d`, `%%`, ...) in the same order. `tests/locales_spec.lua` checks this.
- New or changed English texts appear in English until the translation is updated. That is fine: translations may lag behind.
- Translated texts are often longer. Please check buttons, tabs and the settings window in the game and keep texts short where space is tight.

## Code

Bug reports and ideas are best opened as an issue first. Code changes must pass `busted`, `luacheck` and the LuaLS check of the CI.
