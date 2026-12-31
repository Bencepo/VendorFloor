# VendorFloor

**Snipe, buy and sell at the auction house.** VendorFloor is a full auction house addon for WoW Forever. Search and buy with price history and shopping lists, find auctions that are worth more than they cost, and post your goods at the right price. A tab of its own in the auction house window; every purchase is your own click.

**Website:** https://bencepo.github.io/vendorfloor/

![VendorFloor 2.0](https://bencepo.github.io/media/vendorfloor/v2-action.jpg)

## Buy

- **Search.** The game's categories and filters, a search box with suggestions, and results with what is on sale, the usual price and the cheapest price. Search history included.
- **Buying.** One auction per click, or stackable goods by amount. For goods that do not stack the button counts along to the number you set. A question comes only when the price is far over the usual price.
- **Groups.** What you want to flip, by type, suffix and level, or as a list of materials with a limit. Sorted into categories with one tick each and filled by the full scan.
- **Disenchant.** A group of its own: green and blue gear below its disenchant value, from Forever's tables and your own results, filled by the full scan. The disenchant basket takes the bought items one click at a time.
- **Market Flips.** Auctions far below their usual price, with the net profit after the 5% auction house cut. Can be switched off.
- **Watchlist.** Items you want, each up to your own limit.
- **Crafting.** Which of your recipes make a profit right now, and whether buying the product ready-made is cheaper. Reagent costs and profit also show in the game's profession window.
- **Shopping lists.** Named lists with price limit, level, quality and quantity. Search a whole list in one go; import and export as text.
- **Price history.** A chart of the last 21 days and a table of the days.
- **Waylaid.** Every Waylaid Crate and Craftsman's Writ with what it asks for, gives and costs. The goal planner finds the cheapest way to an amount of favor or a reputation rank and buys the materials one click at a time.

## Snipe

- **Vendor finds.** Auctions below what a merchant pays. Buy, collect from the mail and sell, each with one button.
- **Continuous mode.** Rescans on its own and announces finds with a sound. Big finds are checked first and shown at once.
- **Missed finds and profit.** Finds that were gone before you could buy stay in view for 30 seconds. Today's purchases show their profit; the last 7 days and all time can be switched on.
- **Purchase limits.** Optional: a maximum price per purchase and the units bought per click.

## Sell

- **Post.** Everything in your bags the auction house takes, your flips first. Click to see the current low, post with one click, "Post next" goes on. Items below your break-even are held back.
- **Your auctions.** Your running auctions with the lowest price of others, undercut ones in red. Cancel them one click each.
- **Mailbox.** Sales, purchases and expired auctions at a glance, collected with one click. Write letters to your characters, with as many items as you like.
- **Statistics.** Today, week, month or all: net profit, sold, bought, profit per day and your best items.
- **Cheapest bag items.** For full bags: your stacks, cheapest first by vendor, auction or disenchant value.

## Prices

- **Your own scans.** The full scan reads every auction at once. The auction house allows it every 15 minutes, and only after your click.
- **Community prices.** Optional: VendorFloor players of your faction swap auction prices over a hidden addon channel, live in the game. A shared price counts from 3 players. Sent are item prices and your most frequent finds: no gold, purchases or ledger.
- **Auctionator.** With Auctionator installed, VendorFloor uses its latest prices where it has none of its own, and can import its price history once.
- **Item tooltips.** Vendor, auction and disenchant value, each switchable.

## How to use

- Open the auction house and click the VendorFloor tab, then pick Snipe, Buy or Sell at the top.
- Snipe: press "Start sniping". The best find shows on top; its button buys it: an item takes one click, stackable goods two. At the mailbox: Collect purchases; at a merchant: Sell.
- One key for everything: a key binding or a macro clicks the main button on screen: check, buy, post, skip, cancel.
- `/vf` shows or hides VendorFloor at the auction house, `/vf menu` opens the menu with all settings.

## Good to know

- Market Flips are bought to post again on the auction house, so the sell button at a merchant never takes them.
- All auction addons share one search channel: stop the scan before searching elsewhere.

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

- Ledger page: `web/index.html`, published from `Bencepo/bencepo.github.io`.
- Tests: `busted`. Release: new version heading at the top of `CHANGELOG.md`, push to `main`; the workflow checks the code and uploads to CurseForge and Wago. Changes wait under `## Unreleased` for the weekly release.

## License

All rights reserved, see [LICENSE](LICENSE).
