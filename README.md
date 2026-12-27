# VendorFloor

**Buy for less than a merchant pays, sell to the merchant, keep the difference.** VendorFloor is an auction house sniper for WoW Forever. It finds auctions that are worth more than they cost: below vendor price, below disenchant value, far below their usual price, or the reagents for a profitable craft. A tab of its own in the auction house window; every purchase is your own click.

**Website and live demo:** https://bencepo.github.io/vendorfloor/

![VendorFloor in the auction house](https://bencepo.github.io/media/vendorfloor/demo.gif)

## What it does

- **Vendor finds.** Auctions below what a merchant pays. Buy, collect from the mail and sell, each with one button.
- **Disenchant finds.** Green and blue gear below its disenchant value, from Forever's tables and your own results.
- **Market Flips.** Auctions far below their usual price (median of up to 14 days of price history, 3 days minimum), with the net profit after the 5% auction house cut. Can be switched off in the settings.
- **Disenchant basket.** Enchanters disenchant the bought items one click or one key at a time.
- **Crafting profits.** Which of your recipes make a profit right now, reagents from the cheapest source.
- **Realistic values.** Materials count at the cheapest listings and at what your auctions really sold for.
- **Ledger.** Spent, sold and real profit per session, day and item. The window shows today's result right away: "Today: +X from Y buys", what your purchases bring over their price.
- **One key for everything.** A key binding or a macro clicks the main button on screen: check, buy, post, skip, cancel.
- **Continuous mode.** Rescans on its own and announces new finds with an optional sound.
- **Watchlist alert.** A sound of its own the moment a watched item turns up within your price limit.
- **Ready sound.** A short sound the moment the Check or Buy button can be clicked, so you are faster than the others.
- **Share.** Today's and all-time profit as a short text for Discord or chat; the website makes a share image from the export.
- **Community prices in game.** VendorFloor players of your faction swap the auction prices they see over a hidden addon channel, live and without a website. Quick rounds start with the items other players find right now, so a new character has quick rounds from the first visit. Only if you agree: the first steps and Settings > Prices.
- **Prices from Auctionator.** With Auctionator installed, VendorFloor uses its latest prices for items it has no prices of its own for yet: Market Flips from the first day, values for disenchant materials and the crafting tab without a scan. Gear is left out; Settings > Prices switches it off.
- **Purchase limits.** Optional: a maximum price per purchase and the units bought per click for stackable goods.

## How to use

- Open the auction house and click the VendorFloor tab. The first time, four short callouts show the way: Scan, Check, Buy, and turning on price sharing.
- Pick a list and press Scan.
- Click a find to check it against the live auctions, then Buy. At the mailbox: Collect purchases; at a merchant: Sell purchases.
- Menu (top right): statistics, watchlist, ignore list, export and settings.

## Good to know

- The full scan reads every auction at once. The auction house allows it every 15 minutes, and only after your click.
- Market Flips are bought to post again on the auction house, so "Sell" never offers them to a merchant.
- All auction addons share one search channel: stop the scan before searching elsewhere.
- Export the ledger and paste it on the website for profit per day and per item.
- Price sharing sends item prices only (item, price, day) and your most frequent finds: no gold, purchases or ledger. A shared price counts from 3 players. It pauses in combat and instances.

## Languages

English, German (Deutsch) and Russian (Русский), following your game client's language. Texts not yet translated stay English. Thanks to the translators: Russian by Nafancheg.

Your language is missing? Translations are welcome, and you do not need to code: [how to translate VendorFloor](https://github.com/Bencepo/VendorFloor/blob/main/CONTRIBUTING.md#translations).

## Feedback and bug reports

Found a bug or have an idea? [Open an issue](https://github.com/Bencepo/VendorFloor/issues/new/choose), it takes a minute. No GitHub account? Comment on [CurseForge](https://www.curseforge.com/wow/addons/vendorfloor#comments). Every report gets read.

## More from Bencepo

All addons, live demos and guides: **https://bencepo.github.io**

Like the addons? Support them on Ko-fi: **https://ko-fi.com/bencepo**

## AI disclosure

The code was written with the help of an AI assistant (Claude). Bencepo designed the features, tests everything in game and maintains the addon.

## Development

- Ledger page: `web/index.html`, published from `Bencepo/bencepo.github.io` (folder `vendorfloor/`).
- Tests: `busted`. Release: new version heading at the top of `CHANGELOG.md`, push to `main`; the workflow checks the code and uploads to CurseForge and Wago. Changes wait under `## Unreleased` for the weekly release.

## License

All rights reserved, see [LICENSE](LICENSE).
