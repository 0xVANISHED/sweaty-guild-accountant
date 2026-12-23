# Sweaty Guild Accountant

![](docs/accountant.gif)

World of Warcraft Forever addon. Sells guild bank items on the auction house, keeps the books, pays the guild back.

## Purpose

- tracks everything you take out of the guild bank to sell
- lists it, or sells it to a vendor, whichever pays more
- books sales, cuts, deposits and lost deposits from your mail
- keeps your own auctions out of the guild's numbers
- shows what you owe the guild, and pays it
- writes a receipt for Discord: what sold, what's listed, who donated it
- sorts the bank, one tab at a time
- shows the last known bank inventory when you're somewhere else

## Prerequisites

Required:

- World of Warcraft Forever (interface 16001)
- [Auctionator](https://www.curseforge.com/wow/addons/auctionator). scan once so there are prices
- a guild with a bank, and permission to withdraw

Optional:

| | adds |
|---|---|
| DaylightUI | its look. without it you get the game's |
| Windows + a [Blizzard API key](https://develop.battle.net) | an hourly second look at prices, sales per day. see [Auction data](#auction-data) |

## Install

1. Install Auctionator.
2. Get it from [CurseForge](https://www.curseforge.com/wow/addons/sweaty-guild-accountant), or download the zip from [releases](https://github.com/0xVANISHED/sweaty-guild-accountant/releases).
3. Zip only: extract it into `World of Warcraft\_forever_\Interface\AddOns`.
4. Restart the game.

From source: copy `SweatyGuildAccountant` and `SweatyGuildAccountant_Data` into `AddOns`.

## Use

1. Open the guild bank. Click **Sell** on an item. Putting it back undoes it.
2. Open the auction house. Click **Sell all queued**, then **Post** for each item.
3. Open your mail. Sales are booked by themselves.
4. Open the guild bank. **Ledger > Pay the guild**.

**Sort bank** tidies up one bank tab. Pick it, check the preview, click **Sort this tab**. Every kind of item gets its own columns: potions, recipes, trade goods and so on. Quest items, raid drops and keys get their own spot on the far right. All of it goes to the right, so new deposits land on the left. Drag the groups to change their order. Right-click an item to move it in or out of the quest and raid group. Inside a group it goes by rarity, value or type. Half stacks get joined. The game limits how fast things move in the guild bank, so a messy tab takes a bit. Sorting never shows up in the ledger.

Away from the bank, **Guild bank** and **Sort bank** show the last known inventory, in a big orange border. Open the guild bank to update it.

Undercut auctions say by how much, in color:

- green: a little, likely to sell anyway
- orange: may not sell in time
- red: more than 25% lower
- yellow: could be bait

**Chance** is how likely a listing sells in the time it has left. `?` means too little data.

Hover for the reason. "Check for undercuts" looks again. "Cancel & relist" shows what you lose, then takes three steps: cancel, get it from the mail, post.

Bait (a few units listed cheap, so you match them) is skipped when pricing. Turn that off in the settings. All these limits are there too.

Protected bank tabs are never touched. Pick them in the settings, on their own page. A tab named `reserve` is protected from the start. Tabs you can look at but not take from switch off by themselves.

| command | |
|---|---|
| `/sweaty` | open the window |
| `/sweaty report today\|week\|all` | Discord report |
| `/sweaty tag [item] 20` | sell something already in your bags |
| `/sweaty donor [item] Name` | set who donated it |
| `/sweaty paid 12.5` | gold you paid in by hand |
| `/sweaty undercut 5` | percent below the lowest price. default 3, 0 matches it |
| `/sweaty settings` | also under Options > AddOns |
| `/sweaty minimap` | show or hide the minimap button |
| `/sweaty daylight on\|off` | DaylightUI look |

## Auction data

Optional, everything works without it. It double-checks Auctionator's scans and the live prices, so you see when someone undercuts you. Windows only. Not in the CurseForge version.

1. Get a client ID and secret at [develop.battle.net](https://develop.battle.net).
2. Paste them in the settings, under **Blizzard auction data**. Click **Find my auction house**. Quit the game.
3. Run `World of Warcraft\_forever_\Interface\AddOns\SweatyGuildAccountant_Data\Tools\Set up auction data.cmd`. The settings have a button to copy the full path, for Win+R.
4. Start the game.

The setup makes eight more folders, `SweatyGuildAccountant_Data1` to `8`. The game reads a file only once, so each one is good for one update without a `/reload`.

It runs every 30 minutes, and also writes the ledger to `Documents\Sweaty Guild Accountant` as spreadsheets. To stop it: `"Set up auction data.cmd" remove`.

The game saves the keys as plain text in `WTF\Account\<you>\SavedVariables\SweatyGuildAccountant_Data.lua`. Don't share that file.

## Debug

- Lua errors: install BugSack and BugGrabber, or `/console scriptErrors 1`.
- Saved data: `WTF\Account\<you>\SavedVariables\SweatyGuildAccountant.lua`. Written on `/reload` and logout.
- Helper log: `%LOCALAPPDATA%\Sweaty Guild Accountant\log.txt`.
- Changed a file: `/reload`. Added a file: restart the game.
- Tests (Lua 5.1 against a fake game): `pip install lupa`, then `python tests/run.py`.
- Helper tests (against a fake Blizzard): install PowerShell 7, then `python tests/helper.py`.

| file | |
|---|---|
| `Ledger.lua` | the accounting |
| `Bank.lua` | guild bank, its logs, donors |
| `Sort.lua` | sorting a bank tab |
| `Auctions.lua` | posted auctions, mail |
| `Sell.lua`, `Vendor.lua` | posting, cancelling, vendoring |
| `Prices.lua` | every price source |
| `Rating.lua` | does the raid need it |
| `Report.lua` | Discord report, export |
| `UI.lua`, `Look.lua` | the window |

## Release

1. `git tag v1.2.3 && git push origin v1.2.3`. Tests run, then the zip goes on GitHub releases.
2. CurseForge, when you want it: Actions > curseforge > Run workflow, with the tag.

CurseForge needs the repo secret `CF_API_KEY` and the repo variable `CF_PROJECT_ID`.

## License

[MIT](LICENSE). Doesn't cover the gif (`docs/accountant.gif`, `SweatyGuildAccountant/Media/accountant.tga`), that belongs to its owner. Auction data (c) Blizzard Entertainment.
