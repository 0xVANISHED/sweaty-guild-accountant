## *"Do your guild members often dump all kinds of shit in your bank? one raptor meat... one silver bar... well now your specific autism you didn't know existed can KICK IN and GET TO WORK!"*

![](docs/accountant.gif)

# Sells guild bank items on the auction house, keeps the books, pays the guild back. (designed specifically for Forever)

### [Install it from CurseForge](https://www.curseforge.com/wow/addons/sweaty-guild-accountant)


![ledger](media/ledger.png)

What it does:

- tracks everything you take out of the guild bank to sell

- ranks what's best to sell, by good money or little use to the guild (not quest mats or raid items

- list on AH or sell to a vendor, whichever pays more

- says when a green is worth more disenchanted

- uses the price addons you already have: Auctionator, TSM or a Blizzard API key

- highlights undercut auctions, with a button to cancel and relist, while skipping bait prices!

- books sales, cuts, deposits and lost deposits from your mail. so when you sell something from the guild, the fees are taken out of the profit price for you

- shows what you owe the guild, and pays it in a ledger so nothing gets mixed up

- writes a receipt for Discord: what sold, what's listed, what's in the bank, who donated it

- has a leaderboard for Discord: who gave the most, and in what way: gold, stuff that sold, stuff the guild keeps (just for guildies)

- sorts the bank, one tab at a time. paint squares to say what goes where

- shows what each bank tab is worth, also the ones you can't take from

- sells stuff from your own bank too, for the guild or for yourself

- shows the last known bank inventory when you're somewhere else. nice to have last know bank inventory!!

How you use it:

1. Open the guild bank. Click Grab 'n sell next to an item. Putting it back undoes it.

2. Open the auction house. Click Sell all queued, then Post for each item.

3. Open your mail. Sales are booked by themselves in the ledger.

4. Open the guild bank. Ledger > Pay the homies. If the guild owes you, it's Gimmie ma money.

| Guild bank | Selling |
|---|---|
| ![guild bank](media/gbank.png) | ![selling](media/selling.png) |
| **Report** | **Sort bank** |
| ![report](media/reports.png) | ![sort bank](media/sort.png) |

## Prerequisites

- World of Warcraft Forever (interface 16001)
- a guild with a bank, and permission to withdraw

For prices, any of these. With more than one it picks the most relevant price for every item:

| | |
|---|---|
| [Auctionator](https://www.curseforge.com/wow/addons/auctionator) | prices from your own scans |
| [TSM](https://www.curseforge.com/wow/addons/tradeskill-master) (TradeSkillMaster) + its desktop app | prices without scanning |
| a [Blizzard API key](https://develop.battle.net), on Windows | prices from Blizzard every hour. see [Auction data](#auction-data) |

Optional:

- DaylightUI for its look
- WaylaidCost to rank waylaid crates and writs by what they cost to fill

## Install

1. Get it from [CurseForge](https://www.curseforge.com/wow/addons/sweaty-guild-accountant) or download the zip from [releases](https://github.com/0xVANISHED/sweaty-guild-accountant/releases).
2. Extract the zip into `World of Warcraft\_forever_\Interface\AddOns`. CurseForge does this for you.
3. Restart the game.

From source: copy `SweatyGuildAccountant` and `SweatyGuildAccountant_Data` from this folder into `AddOns`.

## Good to know

- hover the advice to see why it says that
- protected bank tabs are never touched. pick them in the settings under **Data**
- a tab named `reserve` is protected from the start
- paint **Reserved** squares on **Sort bank** for what the guild keeps. they're never sold or sorted
- **My bag** and **My bank** sell your own stuff. that stays out of the guild's books
- every guild has its own ledger and its own backup
- **Copy backup** and **Restore** are in the settings under **Data**
- to hand over the books, send that guild's backup with the gold and the items

## Commands

| command | |
|---|---|
| `/sweaty` | open the window |
| `/sweaty report today\|24h\|48h\|72h\|week\|all` | Discord report. all time if you don't say |
| `/sweaty report leaderboard week` | the leaderboard. same ranges |
| `/sweaty tag [item] 20` | sell something already in your bags |
| `/sweaty donor [item] Name` | set who donated it |
| `/sweaty paid 12.5` | gold you paid in by hand |
| `/sweaty paid -12.5` | gold you took out, or to undo a typo |
| `/sweaty undercut 5` | percent below the lowest price. the default is 0, which matches it |
| `/sweaty settings` | also under Options > AddOns |
| `/sweaty debug` | copies everything I need for a bug report |
| `/sweaty minimap` | show or hide the minimap button |
| `/sweaty daylight on\|off` | DaylightUI look |

## How it works

The addon keeps a ledger of everything that leaves the guild bank to be sold. It fills that in from the bank's log, your mail and the auction house.

- what you take out is on **Selling** until it's sold or back in the bank
- everything that happens to it gets a row in the ledger ([single-entry bookkeeping](https://en.wikipedia.org/wiki/Single-entry_bookkeeping)). every total is those rows added up
- it's all saved on your own PC. nobody else needs the addon

### Booking sales

- the auction house mails an invoice for every sale. it has the price, the cut and the deposit
- the addon reads those at the mailbox. you don't have to open anything
- what comes back unsold is booked as a lost deposit
- every mail counts once. reading it again changes nothing ([idempotence](https://en.wikipedia.org/wiki/Idempotence))
- what you owe the guild is all of that added up minus what you paid in

### Prices and bait

- the price is the cheapest one at the auction house. it's the usual price if that's lower
- the usual price is the middle one of the last 14 days ([median](https://en.wikipedia.org/wiki/Median)). each day counts with its lowest price
- bait is a few units listed far below the rest ([outliers](https://en.wikipedia.org/wiki/Outlier)). it skips those

### Sell chance

How likely it is that an auction sells before it runs out.

- it starts with how many of the item sell per day. that's from Blizzard, TSM or your own sales
- cheaper ones sell first. so do newer ones at the same price
- that and the time left make the chance ([exponential distribution](https://en.wikipedia.org/wiki/Exponential_distribution))
- your last 200 auctions correct it when it guessed too high or too low ([calibration](https://en.wikipedia.org/wiki/Calibration_(statistics)))

### Who gave what

- the guild bank's log only has the last 25 moves of each tab. the addon saves them while the bank is open
- it goes through the saved log from the start to work out whose items are in there
- whoever put an item in first gets the credit. taking it out and putting it back changes nothing
- what went in last counts as taken out first ([LIFO](https://en.wikipedia.org/wiki/FIFO_and_LIFO_accounting))

## General opinions and rules

Things we just decided. Most of the numbers are in the settings. The [full list](docs/rules.md) has all of them.

- **Reserve it**: what raiders use, what it's made of, and good recipes and gear from level 50
- **Vendor it!**: junk, stuff vendors sell themselves, and anything a vendor pays more for than an auction
- **DE + Sell**: the disenchanted materials bring more
- **DE**: the guild needs those materials
- it matches the lowest price instead of undercutting
- the guild pays the auction house cut and the lost deposits

## Auction data

Gets the prices from Blizzard every hour. It's optional and Windows only. It's not in the CurseForge version.

1. Get a client ID and secret at [develop.battle.net](https://develop.battle.net).
2. Paste them in the settings under **Blizzard auction data**.
3. Click **Find my auction house**. Quit the game.
4. Run `World of Warcraft\_forever_\Interface\AddOns\SweatyGuildAccountant_Data\Tools\Set up auction data.cmd`. The settings have a button to copy the full path.
5. Start the game.

It runs every 30 minutes. It also puts the ledger and backups in `Documents\Sweaty Guild Accountant`. To stop it: `"Set up auction data.cmd" remove`.

Don't share these:

- `WTF\Account\<you>\SavedVariables\SweatyGuildAccountant_Data.lua`. your Blizzard keys are in there as plain text
- `Documents\Sweaty Guild Accountant\Everything (private)`. your own items and sales are in there

## Debug

To report a bug, type `/sweaty debug` and send me what you copy there. Don't post it in public. It has your whole ledger, your own sales and a list of your addons. Your Blizzard keys are never in it.

## License

[MIT](../LICENSE). It doesn't cover:

- the gif (`docs/accountant.gif`). it belongs to its owner
- the font of the preview. it's [Source Code Pro](https://github.com/adobe-fonts/source-code-pro) by Adobe under its [own license](SweatyGuildAccountant/Font/LICENSE.txt)

Auction data (c) Blizzard Entertainment.
