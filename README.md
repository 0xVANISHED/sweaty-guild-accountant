## *"Do your guild members often dump all kinds of shit in your bank? one raptor meat... one silver bar... well now your specific autism you didn't know existed can KICK IN and GET TO WORK!"*

![](docs/accountant.gif)

# Sells guild bank items on the auction house, keeps the books, pays the guild back. (designed specifically for Forever)

### [Install it from CurseForge](https://www.curseforge.com/wow/addons/sweaty-guild-accountant)


<img width="1707" height="1143" alt="ledger" src="https://github.com/user-attachments/assets/4a7b7849-65e1-4fb0-914e-541b969d8041" />

What it does:

- tracks everything you take out of the guild bank to sell

- ranks what's best to sell, by good money or little use to the guild (not quest mats or raid items

- list on AH or sell to a vendor, whichever pays more

- highlights undercut auctions, with a button to cancel and relist, while skipping bait prices!

- books sales, cuts, deposits and lost deposits from your mail. so when you sell something from the guild, the fees are taken out of the profit price for you

- shows what you owe the guild, and pays it in a ledger so nothing gets mixed up

- writes a receipt for Discord: what sold, what's listed, what's in the bank, who donated it

- has a leaderboard for Discord: whose items made the most, who gave the most (just for guildies)

- sorts the bank, one tab at a time. paint squares to say what goes where

- shows what each bank tab is worth, also the ones you can't take from

- shows the last known bank inventory when you're somewhere else. nice to have last know bank inventory!!

How you use it:

1. Open the guild bank. Click Grab 'n sell next to an item. Putting it back undoes it.

2. Open the auction house. Click Sell all queued, then Post for each item.

3. Open your mail. Sales are booked by themselves in the ledger.

4. Open the guild bank. Ledger > Pay the homies. If the guild owes you, it's Gimmie ma money.

## Prerequisites

Required:

- World of Warcraft Forever (interface 16001)
- [Auctionator](https://www.curseforge.com/wow/addons/auctionator). scan once so there are prices
- a guild with a bank, and permission to withdraw

Optional:

| | adds |
|---|---|
| DaylightUI | its look. switch between that and the game's next to the cog |
| WaylaidCost | what waylaid crates and writs cost to fill. the cheap ones sell for more, so they rank higher |
| Windows + a [Blizzard API key](https://develop.battle.net) | an hourly second look at prices, sales per day. see [Auction data](#auction-data) |

## Install

1. Install Auctionator.
2. Get it from [CurseForge](https://www.curseforge.com/wow/addons/sweaty-guild-accountant), or download the zip from [releases](https://github.com/0xVANISHED/sweaty-guild-accountant/releases).
3. Zip only: extract it into `World of Warcraft\_forever_\Interface\AddOns`.
4. Restart the game.

From source: copy `SweatyGuildAccountant` and `SweatyGuildAccountant_Data` into `AddOns`.

## Use

1. Open the guild bank. Click **Grab 'n sell** next to an item. Putting it back undoes it.
2. Open the auction house. Click **Sell all queued**, then **Post** for each item.
3. Open your mail. Sales are booked by themselves.
4. Open the guild bank. **Ledger > Pay the homies**. If the guild owes you, it's **Gimmie ma money**.

**Sort bank** tidies up one bank tab. Pick it, check how it will look, click **Sort this tab**. Every kind of item gets its own columns: potions, recipes, trade goods and so on. Quest items, raid drops and keys get their own spot on the far right. All of it goes to the right, so new deposits land on the left. Drag the labels to change their order, hover an item to see its group. Right-click an item to move it in or out of the quest and raid group. Inside a group it goes by value, rarity or type. Half stacks get joined. The game limits how fast things move in the guild bank, so a messy tab takes a bit. Sorting never shows up in the ledger.

Want something in a fixed spot? Pick a label next to the picture and paint squares with it. That type fills them first, the rest goes where there's room. Click the label again to let go of it, then drag a color to move all of it. **Auto-assign** paints the whole tab for you, **Reset** clears it, **Undo** takes back the last step. Each tab has its own paint. Locked and protected tabs only show a preview.

**Reserved** squares are for what the guild keeps: never sold, never sorted, and taking something out of one by hand doesn't put it on **To sell**. What was in a square before you reserved it still gets sorted out. New deposits fill up from the left, so the right side works best.

**Guild bank** has a tab for each bank tab, with what's in it and what it's worth, also the ones you can't take from. **All** has everything. What's gray there is only to look at: protected, reserved or locked for your rank. **Vendor** also says how much less that is than the auction house, after the cut. Click it to sort by that.

**Report > Leaderboard** ranks whose items made the most, and who gave the most in all: sold or not, gold too.

Away from the bank, **Guild bank** and **Sort bank** show the last known inventory, in a big orange border. Open the guild bank to update it.

Undercut auctions say by how much, in color:

- green: a little, likely to sell anyway
- orange: may not sell in time
- red: more than 25% lower
- yellow: could be bait

**Sell chance** is how likely all of it sells in the time it has left. `no data` means too few sales to tell. Hover the column name for the colors.

Hover for the reason. "Check for undercuts" looks again. **Cancel** shows what you lose, then takes three steps: cancel, get it from the mail, post at the new price. The item stays on the list. Untick it to keep it, or **Untrack** to take it off the list. Not the guild's? **Not a guild item** takes it out of the books.

Got something of your own to sell? **To sell > My bags**, click it, then **Add**. It gets the same prices, warnings and buttons, and says **Mine**. The guild's ledger, report and leaderboard leave it out.

Bait (a few units listed cheap, so you match them) is skipped when pricing. Turn that off in the settings. All these limits are there too.

Protected bank tabs are never touched. Pick them in the settings, on their own page. A tab named `reserve` is protected from the start.

| command | |
|---|---|
| `/sweaty` | open the window |
| `/sweaty report today\|24h\|48h\|72h\|week\|all\|leaderboard` | Discord report |
| `/sweaty tag [item] 20` | sell something already in your bags |
| `/sweaty donor [item] Name` | set who donated it |
| `/sweaty paid 12.5` | gold you paid in by hand |
| `/sweaty undercut 5` | percent below the lowest price. default 3, 0 matches it |
| `/sweaty settings` | also under Options > AddOns |
| `/sweaty minimap` | show or hide the minimap button |
| `/sweaty daylight on\|off` | DaylightUI look |

### General opinions and rules

Things we just decided. Levels are for a max level of 60. (s) = you can change it in the settings.

What the guild keeps. It says **Reserve** and is never in **Best to sell**:

- what raiders use: flasks, free action potions, mongoose, wizard oil, raid food and so on. the list is in `Prices.lua`, in english
- the hard to get stuff that goes into those: black lotus, blackmouth oil, arcanite. not cloth, leather, common bars or stone
- the recipes that make them, mithril spurs too
- blue or better recipes and materials of item level 50 and up, like devilsaur leggings. enchanting formulas from 50 in any color
- blue or better gear for level 50 and up, other consumables from level 50, gear upgrades from level 50 or blue
- quest items, raid drops and keys. right-click one on **Sort bank** if we got it wrong

What goes to a vendor, whatever it says at the auction house:

- junk: anything gray, and white or green stuff the game itself calls junk. if that stacks it's probably for a quest or a reputation, so we keep it. lockboxes aren't junk
- anything a vendor sells for gold: food, drinks, dye, thread, recipes. the addon learns it from the vendors you visit. limited stock and blue or better don't count
- scrolls of agility, intellect, protection, spirit, stamina and strength. everybody has those
- raid and quest stuff stays, also when a vendor sells it, like the free action potion recipe
- everything else goes where it makes more, cooked food and potions too: a vendor, or an auction after the cut and the deposits it will likely lose

What's best to sell:

- vendor stuff first, that's quick and sure money
- then little use to the guild and good money. use is 1 to 5, and each point counts as much as four times the money
- good money is the price after the cut times the chance that it sells, plus what a vendor pays if it doesn't
- three full stacks in the bank make it one point less useful. gear gets more useful the more members near its level can wear it
- the usual price is the median of the last 14 days, and needs 3 of them. 30% below that: wait
- crates and writs that are cheap to fill go up, expensive ones go down

Prices, bait and undercuts:

- undercut by 3% (s), never yourself
- bait is a few units at least 20% (s) below both the next price and the normal one. few = 5% (s) of what others have up, at least 1
- below half (s) the normal price, up to 5 (s) can be bait, but never more than a third of what's up
- a big gap, fewer than 10 up and no history: we can't tell, so you get a warning
- an undercut of up to 5% (s) is fine if yours still sells 7 times out of 10 (s). more than 25% (s) is a lot
- undercut? wait if it still sells 3 times out of 10 (s) or has under 2 hours left. relist if not, unless a vendor pays more
- more than 3 times (s) the normal price gets a warning
- list for the time that likely loses the least in deposits. longer if that costs under 1% of the sale
- the neutral auction house has to pay 10% and 1g more, and sell at least one a day

Whose money, whose credit:

- whatever you take out of the bank is for sale, unless you untrack it or turn that off
- the cut and lost deposits are on the guild, not on you
- your own and the guild's of the same item, at different prices: the guild gets the cheaper auction
- whoever put it in the bank first gets the credit, also after somebody took it out and put it back
- crafted by a guild member: all the credit is theirs. a maker from outside doesn't count
- `/sweaty donor` beats all of that
- leaderboard: what sold counts for what it made, the rest for today's price. gold counts minus what they took out. taking your own stuff back doesn't count
- the bank is worth what it goes for at the auction house now, before the cut, or at a vendor if that's more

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
| `Auctions.lua` | your auctions, undercuts, mail, vendoring |
| `Sell.lua` | posting, the To sell list |
| `Prices.lua` | every price source, does the guild need it, what goes to a vendor |
| `Report.lua` | Discord report, export |
| `UI.lua`, `Look.lua` | the window |

## Release

1. Write what's new in `CHANGELOG.md`. It goes on GitHub and CurseForge.
2. `git tag v1.2.3 && git push origin v1.2.3`. Tests run, then the zip goes on GitHub releases.
3. CurseForge, when you want it: Actions > curseforge > Run workflow, with the tag.

CurseForge needs the repo secret `CF_API_KEY` and the repo variable `CF_PROJECT_ID`.

## License

[MIT](LICENSE). Doesn't cover the gif (`docs/accountant.gif`), that belongs to its owner. Auction data (c) Blizzard Entertainment.
