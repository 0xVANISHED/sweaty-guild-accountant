## *"Do your guild members often dump all kinds of shit in your bank? one raptor meat... one silver bar... well now your specific autism you didn't know existed can KICK IN and GET TO WORK!"*

![](docs/accountant.gif)

# Sells guild bank items on the auction house, keeps the books, pays the guild back. (designed specifically for Forever)

### [Install it from CurseForge](https://www.curseforge.com/wow/addons/sweaty-guild-accountant)


<img width="1707" height="1143" alt="ledger" src="https://github.com/user-attachments/assets/4a7b7849-65e1-4fb0-914e-541b969d8041" />

What it does:

- tracks everything you take out of the guild bank to sell

- ranks what's best to sell, by good money or little use to the guild (not quest mats or raid items

- list on AH or sell to a vendor, whichever pays more

- says when a green is worth more disenchanted, and if the guild should keep the materials or sell them

- uses the price addons you already have (Auctionator, TSM), or a Blizzard API key. got more than one? it picks the most relevant price

- highlights undercut auctions, with a button to cancel and relist, while skipping bait prices!

- books sales, cuts, deposits and lost deposits from your mail. so when you sell something from the guild, the fees are taken out of the profit price for you

- shows what you owe the guild, and pays it in a ledger so nothing gets mixed up

- writes a receipt for Discord: what sold, what's listed, what's in the bank, who donated it

- has a leaderboard for Discord: who gave the most, and in what way: gold, stuff that sold, stuff the guild keeps (just for guildies)

- sorts the bank, one tab at a time. paint squares to say what goes where

- shows what each bank tab is worth, also the ones you can't take from

- does the same for your own bank, on a page of its own. sell it for the guild or for yourself

- shows the last known bank inventory when you're somewhere else. nice to have last know bank inventory!!

How you use it:

1. Open the guild bank. Click Grab 'n sell next to an item. Putting it back undoes it.

2. Open the auction house. Click Sell all queued, then Post for each item.

3. Open your mail. Sales are booked by themselves in the ledger.

4. Open the guild bank. Ledger > Pay the homies. If the guild owes you, it's Gimmie ma money.

## Prerequisites

Required:

- World of Warcraft Forever (interface 16001)
- a guild with a bank, and permission to withdraw

For prices, any of these. Have one? It uses it. Have more? It picks the most relevant price out of all of them, for every item:

| | |
|---|---|
| [Auctionator](https://www.curseforge.com/wow/addons/auctionator) | prices from your own scans. scan once so there are some |
| [TSM](https://www.curseforge.com/wow/addons/tradeskill-master) (TradeSkillMaster) + its desktop app | prices without scanning |
| a [Blizzard API key](https://develop.battle.net), on Windows | prices from Blizzard, every hour. see [Auction data](#auction-data) |

Have none? It still checks the live price when you sell, you just don't see any prices before that.

Optional:

| | adds |
|---|---|
| DaylightUI | its look. switch between that and the game's next to the cog |
| WaylaidCost | what waylaid crates and writs cost to fill. the cheap ones sell for more, so they rank higher |

## Install

1. Get it from [CurseForge](https://www.curseforge.com/wow/addons/sweaty-guild-accountant), or download the zip from [releases](https://github.com/0xVANISHED/sweaty-guild-accountant/releases).
2. Zip only: extract it into `World of Warcraft\_forever_\Interface\AddOns`.
3. Restart the game.

From source: copy `SweatyGuildAccountant` and `SweatyGuildAccountant_Data` into `AddOns`.

## Use

1. Open the guild bank. Click **Grab 'n sell** next to an item. Putting it back undoes it.
2. Open the auction house. Click **Sell all queued**, then **Post** for each item.
3. Open your mail. Sales are booked by themselves.
4. Open the guild bank. **Ledger > Pay the homies**. If the guild owes you, it's **Gimmie ma money**.

**Sort bank** tidies up one bank tab. Pick it, check how it will look, click **Sort this tab**. Every kind of item gets its own columns: potions, recipes, trade goods and so on. Quest items, raid drops and keys get their own spot on the far right, writs and waylaid crates the one next to it. All of it goes to the right, so new deposits land on the left. **Align** is for inside a group: it fills up from the left, the right, the top or the bottom, and the groups stay where they are. Drag the labels to change their order, hover an item to see its group, click it to pick that group. With nothing picked, right-click an item to move it in or out of the quest and raid group. Inside a group it goes by type, value or rarity. Click the same one again to turn it around. Half stacks get joined. The game limits how fast things move in the guild bank, so a messy tab takes a bit. Sorting never shows up in the ledger.

Want something in a fixed spot? Pick a label next to the picture, or click an item of that type, and paint squares with it. That type fills them first, the rest goes where there's room. Right-click a square or click the label again to let go of it, then drag a color to move all of it. **Auto-assign** paints the whole tab for you, **Reset** clears it, **Undo** takes back the last step. Each tab has its own paint. Locked and protected tabs only show a preview.

**Reserved** squares are for what the guild keeps: never sold, never sorted, and taking something out of one by hand doesn't put it on **Selling**. What was in a square before you reserved it still gets sorted out. New deposits fill up from the left, so the right side works best.

**Guild bank** shows what's in the bank and what it's worth. The bank tabs hang on the right side of the window, also the ones you can't take from. It opens on the first one you can sell from, so not on a protected or locked one. The one you pick counts for **Sort bank** too, until you close the window. **All** has everything. What's gray there is only to look at. It says **Reserved** in red, because it's on a reserved square, or in a tab that's protected or locked for your rank. **Auction house** is what the whole row realistically brings there, after the cut. Hover a row for the price of one, and where that's from. **Vendor** also says how much less that is. Click it to sort by that. **Advice** says what to do with it. **Reserve it** means the guild needs it, so better keep it. You can still sell it. **Vendor it!** pays the same or more than an auction. **Vendor...?** is a close call: nearly as much, right away. **DE + Sell** means disenchant it, the materials bring more than that. **DE** too, but the guild needs those, so keep them. Hover for what you get and what it's worth. **In bank** is how long the oldest one has been in there. Click it for what's been collecting dust the longest. Taking something out and putting it back doesn't count. `2+ days` means at least that long: it's older than the bank's log, or the game dropped the line before you came by.

**Report** is a **Receipt** or a **Leaderboard**, for today, the last few days or all time. The leaderboard ranks everybody by all they gave, and then for each way to help: gold, items that sold, and items that didn't, at least not yet. For all time it also says who's hot this week, once the bank's log is two weeks old.

**Format for Discord** is ready to paste in a channel. **Format for Sheets** goes straight into Google Sheets or Excel, **Format CSV** is the same with commas. For a receipt those two have the ledger rows behind it, so **All time** is the whole ledger. On the right you see how it comes out.

**Who** on **Ledger** says who sold it, paid it or took it. That's also what others took out of the guild bank and didn't put back, it's under **Taken**. **Unknown** means it was gone when you came back, and the bank's log didn't say who took it. The receipt has who did the selling.

Sorting works the same on every page. The most expensive is on top, on **Ledger** the newest, and on **Best to sell** the best. **Sold** goes by status: gold on the way, owed to the guild, paid. Click a column's title to sort by it, again to turn it around, a third time to go back to how it was. It stays like that when you pick another filter. What's the same in a column keeps the page's own order, so click **Advice** on **Guild bank**, and you get the most expensive ones of each advice on top. Names start at A, numbers with the most. Shift-click more titles to sort by those too, the numbers next to the arrows say which one counts first. **Advice**, **Donor**, **Status**, **What** and **Who** group things: they always count first, and the rest sorts what's in a group.

Away from the bank, **Guild bank** and **Sort bank** show the last known inventory, with an orange banner on top. Open the guild bank to update it.

**Selling** opens on what's still to sell, with the same **Auction house**, **Vendor** and **Advice** as the guild bank. **Status** says where it is: in your bags, in your own bank, or probably in the mail. Time left and sell chance are under **Listed**. **Profit** is there once something lost a deposit: what's left after the cut and every deposit it lost so far. **Auction it** on a row shows you the price before you post it, **Vendor it** sells it to a vendor. While you're listing, the auction house's own **Sell** page shows the same item, so you see what else is up. That's only to look at: its price box is the game's, so post from ours.

Undercut auctions say by how much, in color:

- green: a little, likely to sell anyway
- orange: may not sell in time
- red: more than 25% lower
- yellow: could be bait

**Matched** means somebody listed at your price after you did. The newest sells first, so those count in the sell chance.

**Sell chance** is how likely all of it sells in the time it has left. `no data` means too few sales to tell. Hover the column name for the colors.

**Advice** says **Relist**, **Wait** or **Cancel and vendor it**, or nothing when it's fine. Hover for the reason. "Check for undercuts" looks again. **Cancel** shows what you lose, then takes three steps: cancel, get it from the mail, then post it at the new price or vendor it. The item goes back on **To sell**. Untick it to keep it, or **Untrack** to take it off the list. Not the guild's? **Not a guild item** takes it out of the books.

Got something of your own to sell? **Selling > My bag** works just like **To sell**: same columns, tick box and buttons. The donor is your own name, in blue, and the guild's ledger, report and leaderboard leave it out. Tick it and it's on **To sell** too, for **Sell all queued**. If you took it out of the guild bank, it asks first. **Donate** gives it to the guild instead: it goes in the guild's ledger and on **To sell**, with you as the donor. Soulbound things are there too, with a gray name. Those can only go to a vendor or an enchanter.

**My bank** shows what's in your own bank, with the same **Auction house**, **Vendor** and **Advice**. There are two ways to sell it. **Sell for guild** is a gift: it goes in the guild's ledger, with you as the donor. **Sell for myself** stays out of it, and the money is yours. Both take a stack to your bags and put it on **To sell**, shift-click takes all of it. Soulbound things have a gray name and no buttons. Somewhere else you see what was in your bank last time. Without a guild you can still sell for yourself.

Bait (a few units listed cheap, so you match them) is skipped when pricing. So is a huge markup on something vendors always have: it says **Bait AH Pricing** instead of a price. Turn that off in the settings. All these limits are there too.

Protected bank tabs are never touched. Pick them in the settings, under **Data**. A tab named `reserve` is protected from the start.

Characters in different guilds? Every guild has its own ledger, logs, protected tabs and sort settings. An alt in the same guild shares them, but only sells what it's carrying: mail it the items and it can. Your own sales are kept per guild too. Two guilds with the same name on different rulesets stay apart. So do two WoW accounts, the game saves those separately. Prices follow the auction house of the character you're on.

Leave a guild and its books stay: sales still on the way get booked there, and items you still have for it show up as **From the guild bank?** in your next one. **Data** in the settings has every guild, also the ones you left, with what you still owe. Got a new name? It asks if that's the same guild.

Every guild has a backup too. With the helper from the GitHub version you get one after you log out, in `Documents\Sweaty Guild Accountant\<guild>\Backups`. Without it, use **Copy backup** and keep the text somewhere. **Restore / add guild data** puts it back: paste the text, and it tells you what goes away before it does anything. **Undo restore** works for two weeks. Your own items and other guilds stay as they are.

Somebody else takes over the books? Send them the guild's backup, with the gold and the items. There's nothing of your own in it, and nothing you marked as "Not a guild item". It's a handover: two people can't work in the same books.

**Everything**, at the end of that list, is the backup for yourself: all guilds, your own items and sales, and the settings. The helper puts it in `Documents\Sweaty Guild Accountant\Everything (private)\Backups`, so don't share that folder. Putting it back takes all of it back to that day. Your Blizzard keys are never in a backup.

The window opens by itself at the guild bank and the auction house. Under **Auto-open** in the settings you can turn that off, or turn it on for your own bank and vendors. Each one can open on its own page and filter, like **Selling: Listed** at the auction house. Your own bank opens on **My bank**. You can pick one for when you open it yourself too.

| command | |
|---|---|
| `/sweaty` | open the window |
| `/sweaty report today\|24h\|48h\|72h\|week\|all` | Discord report, all time if you don't say |
| `/sweaty report leaderboard week` | the leaderboard, same ranges |
| `/sweaty tag [item] 20` | sell something already in your bags |
| `/sweaty donor [item] Name` | set who donated it |
| `/sweaty paid 12.5` | gold you paid in by hand. `-12.5` for gold you took out, or to undo a typo |
| `/sweaty undercut 5` | percent below the lowest price. default 0, that matches it. the most it takes off is in the settings |
| `/sweaty settings` | also under Options > AddOns |
| `/sweaty debug` | copies all there is to know when you find a bug, see below |
| `/sweaty minimap` | show or hide the minimap button |
| `/sweaty daylight on\|off` | DaylightUI look |

### General opinions and rules

Things we just decided. Levels are for a max level of 60. (s) = you can change it in the settings.

What the guild should keep. It says **Reserve it** and is never in **Best to sell**:

- what raiders use: flasks, free action potions, mongoose, wizard oil, raid food and so on. the list is in `Prices.lua`, in english
- the hard to get stuff that goes into those: black lotus, blackmouth oil, arcanite. not cloth, leather, common bars or stone
- the recipes that make them, mithril spurs too
- blue or better recipes and materials of item level 50 and up, like devilsaur leggings. enchanting formulas from 50 in any color
- blue or better gear for level 50 and up, other consumables from level 50, gear upgrades from level 50 or blue
- quest items, raid drops and keys. right-click one on **Sort bank** if we got it wrong

What goes to a vendor (**Vendor it!**), whatever it says at the auction house:

- junk: anything gray, and white or green stuff the game itself calls junk. if that stacks it's probably for a quest or a reputation, so we keep it. lockboxes aren't junk
- anything a vendor sells for gold: food, drinks, dye, thread, recipes. Auctionator learns it from the vendors you visit, so it takes that addon. limited stock and blue or better don't count
- scrolls of agility, intellect, protection, spirit, stamina and strength. everybody has those
- raid and quest stuff stays, also when a vendor sells it, like the free action potion recipe
- vendors won't take it, like craftsman's writs? then never, and the vendor column is empty. some of those have a vendor price in the game's data, but the game's own tooltip doesn't show one, so that's what we go by
- everything else goes where it makes more, cooked food and potions too: a vendor, or an auction after the cut and the deposits it will likely lose
- a vendor pays up to 20% (s) less than an auction after the cut? then it says **Vendor...?**. one lost deposit can eat that

What to disenchant:

- green, blue and purple gear, if the materials bring more on average than a vendor or an auction, after the cut. nobody has one up? then only a vendor counts
- price just low right now? then the materials have to beat the usual price too
- **DE** is when at least half of the time you get something the guild keeps (see above): dream dust, illusion dust, greater eternal essence, brilliant shards, nexus crystals. the rest is **DE + Sell**
- on **My bank** and for your own stuff it's always **DE + Sell**
- what it gives goes by item level, with the chances of the original game. green weapons of 21 to 30 give greater magic essence in Forever, not astral. blues up to 20 give something else too, so we don't say anything there
- gear for raiders still says **Reserve it**. crafted wands can't be disenchanted
- it only says so. no enchanter around? turn it off (s)

What's best to sell:

- vendor stuff first, that's quick and sure money
- then little use to the guild and good money. use is 1 to 5, and each point counts as much as four times the money
- good money is the realistic price after the cut times the chance that it sells, plus what a vendor pays if it doesn't
- three full stacks in the bank make it one point less useful. gear gets more useful the more members near its level can wear it
- the usual price is the median of the last 14 days, and needs 3 of them. until then it's TSM's, if you have it: the lower one of its market value and its historical price. 30% below that: wait
- crates and writs that are cheap to fill go up, expensive ones go down
- **DE + Sell** counts for what the materials bring. **DE** isn't in there, that's to keep
- on **My bank** only the money counts, not what the guild could use, and nothing says **Reserve it**

Prices, bait and undercuts:

- one realistic price, everywhere: the cheapest one that's up, unless that's more than it usually goes for. then it's the usual price, or TSM's average of real sales if that's higher. nobody has it up? then it's the usual one
- **Auction it** fills in that same price each, before the cut. it checks the live price first, so it goes down when somebody is cheaper. at the neutral auction house it only goes by the lowest price there
- the cheapest one is the first one of these that you have:
  1. your own search from the last hour
  2. today's Auctionator scan
  3. Blizzard's hourly data
  4. TSM. it only gets new prices when you log in or `/reload`
  5. an older scan or search
- want Auctionator or TSM to always go first, or neither? (s)
- sales per day come from Blizzard's data for your auction house. without it, TSM's average for your region
- when you sell something it always checks the live price
- match the lowest price (s). at the same price the newest sells first, the game says so itself. rather go below? set a percentage, it takes off at most 1g (s) an item. never undercuts yourself
- bait is a few units at least 20% (s) below both the next price and the normal one. few = 5% (s) of what others have up, at least 1
- 30% (s) below the normal price, up to 5 (s) can be bait, but never more than a third of what's up
- nothing else up to compare with, or a price from an addon or Blizzard that doesn't say how many? then only below half the normal price
- a big gap, fewer than 10 up and no history: we can't tell, so you get a warning
- vendors always have it? more than 3 times (s) what they ask is bait too, however many are up. it doesn't count as a price anywhere. up to that it does, people pay a bit extra to skip the trip. takes Auctionator, limited stock doesn't count
- no vendor buys it back, like arrows? then it says **No price**. post it anyway and it goes for the usual price, or for what a vendor asks
- an undercut of up to 5% (s) is fine if yours still sells 7 times out of 10 (s). more than 25% (s) is a lot
- undercut? wait if it still sells 3 times out of 10 (s) or has under 2 hours left. relist if not, unless that likely won't bring more than a vendor: then cancel and vendor it, or disenchant it if that's more
- matched? no alarm. relist only if yours likely won't sell, and going first again is worth more than the deposit
- the game doesn't say who listed first. so what's at your price when you list is older, and what gets added is newer
- nobody cheaper? cancel and vendor it if a vendor pays more than the sale and the deposit you'd get back. also if it likely won't sell, and a vendor pays the same or more than the sale
- more than 3 times (s) the normal price gets a warning
- list for the time that likely loses the least in deposits. longer if that costs under 1% of the sale
- the neutral auction house has to pay 10% and 1g more, and sell at least one a day

Whose money, whose credit:

- whatever you take out of the bank is for sale, unless you untrack it or turn that off
- the cut and lost deposits are on the guild, not on you. rather pay for lost deposits yourself? turn it on in the settings, under **Data**. it's per guild, only counts for new ones, and those go in your own ledger
- your own and the guild's of the same item, at different prices: the guild gets the cheaper auction
- whoever put it in the bank first gets the credit, also after somebody took it out and put it back
- crafted by a guild member: all the credit is theirs. a maker from outside doesn't count
- `/sweaty donor` beats all of that
- leaderboard: what sold counts for what it made, the rest for today's price: in the bank, for sale, or used by somebody else. gold counts minus what they took out. repairs are on the guild. the game calls some of those withdrawals, so a withdrawal with copper in it counts as a repair. the same amount out and back in within the hour was only moved. taking your own stuff back doesn't count
- the bank is worth what it goes for at the auction house now, before the cut, or at a vendor if that's more

## Auction data

Optional, everything works without it. It gets the prices from Blizzard every hour, so you see when someone undercuts you. Windows only. Not in the CurseForge version.

1. Get a client ID and secret at [develop.battle.net](https://develop.battle.net).
2. Paste them in the settings, under **Blizzard auction data**. Click **Find my auction house**. Quit the game.
3. Run `World of Warcraft\_forever_\Interface\AddOns\SweatyGuildAccountant_Data\Tools\Set up auction data.cmd`. The settings have a button to copy the full path, for Win+R.
4. Start the game.

It gets the auction houses of all your characters. A new one counts once you've logged in and out with it.

The setup makes three more folders, `SweatyGuildAccountant_Data1` to `3`. The game reads a file only once, so each one is good for one update without a `/reload`.

It runs every 30 minutes, and also writes the ledger to `Documents\Sweaty Guild Accountant` as spreadsheets, with a folder for each guild and its backups. Your own ledger and the backup of everything are in `Everything (private)`. It keeps the last backup of a day, for the last 5 days you played. To stop it: `"Set up auction data.cmd" remove`.

The game saves the keys as plain text in `WTF\Account\<you>\SavedVariables\SweatyGuildAccountant_Data.lua`. Don't share that file.

## Debug

Found a bug? Open **Debug** in the settings, or type `/sweaty debug`, and send me what you copy there. It's long, but Discord turns it into a file by itself. It has your whole ledger, your own items and sales, your settings, the prices it sees, its last errors and a list of your addons, so don't post it in public. Your Blizzard keys are never in it.

Somebody sent you one? **Read debug data** on the same page shows what's in it. It only reads: your own books stay as they are, and it can't be restored like a backup.

- Lua errors: install BugSack and BugGrabber, or `/console scriptErrors 1`.
- Saved data: `WTF\Account\<you>\SavedVariables\SweatyGuildAccountant.lua`. Written on `/reload` and logout. When an update changes how it's saved, a copy of the old one stays in there for two weeks, under `backup`.
- Helper log: `%LOCALAPPDATA%\Sweaty Guild Accountant\log.txt`.
- Changed a file: `/reload`. Added a file: restart the game.
- Tests (Lua 5.1 against a fake game): `pip install lupa`, then `python tests/run.py`.
- Helper tests (against a fake Blizzard): install PowerShell 7, then `python tests/helper.py`.

| file | |
|---|---|
| `Ledger.lua` | the accounting |
| `Bank.lua` | guild bank, its logs, donors, your own bank |
| `Sort.lua` | sorting a bank tab |
| `Auctions.lua` | your auctions, undercuts, mail, vendoring |
| `Sell.lua` | posting, the Selling page's list |
| `Prices.lua` | every price source, does the guild need it, what goes to a vendor |
| `Report.lua` | Discord report, export |
| `UI.lua`, `Look.lua` | the window |

## Release

1. Write what's new in `releases/v1.2.3.md`. It goes on GitHub and CurseForge.
2. Actions > release > Run workflow. It takes the newest version in `releases`: runs the tests, tags it, puts the zip on GitHub releases, then the addon on CurseForge. Pushing a tag yourself, or publishing a release on GitHub with a new tag, does the same.
3. CurseForge failed? Actions > curseforge > Run workflow. It takes the last tag, and only if that one failed, so nothing goes up twice.

CurseForge needs the repo secret `CF_API_KEY` and the repo variable `CF_PROJECT_ID`.

## License

[MIT](LICENSE). Doesn't cover the gif (`docs/accountant.gif`), that belongs to its owner, or the font of the preview: [Source Code Pro](https://github.com/adobe-fonts/source-code-pro) by Adobe, under its [own license](SweatyGuildAccountant/Font/LICENSE.txt). Auction data (c) Blizzard Entertainment.
