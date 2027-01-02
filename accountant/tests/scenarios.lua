local out = print
local W = dofile(TEST_DIR .. "/mock_wow.lua")

-- is it on the screen, with everything it sits in?
local function Visible(f)
  while f do
    if not f.shown then return false end
    f = f.parent
  end
  return true
end
-- the row of an item on the page you're on
local function RowOf(name)
  for i = #W.frames, 1, -1 do
    local f = W.frames[i]
    if f.cells and f.item and f.item.name == name and Visible(f) then return f end
  end
end
-- where the columns are on the Guild bank and Selling pages
local BANK = { Item = 1, Auction = 4, Vendor = 5, Advice = 6, InBank = 7, Donor = 8 }
local SELL = { Tick = 1, Item = 2, Auction = 4, Vendor = 5, Advice = 6, Status = 7, When = 8, Chance = 10,
  Profit = 11, Donor = 12 }
-- what a row says in a column, coins and all
local function InCell(row, i)
  local says = {}
  for _, text in ipairs(row.cells[i]) do if text.text ~= "" then says[#says + 1] = text.text end end
  return #says == 1 and says[1] or table.concat(says, " ")
end
-- the button on the page that starts with this
local function Under(text)
  for i = #W.frames, 1, -1 do
    local f = W.frames[i]
    if f.scripts.OnClick and not f.cells and Visible(f) then
      local words = f.label or f.text
      local says = type(words) == "table" and words:GetText() or words
      if type(says) == "string" and says:find(text, 1, true) == 1 then return f end
    end
  end
end
local function Clicks(row) row.scripts.OnClick(row, "LeftButton") end
-- a filter on the page. the one you're on can be a disabled button
local function Pick(text) local b = Under(text) if b.enabled ~= false then b:Click() end end

local function Load(saved)
  W.events, W.timers = {}, {}
  SweatyGuildAccountantDB = saved
  local ns = {}
  for line in io.lines(ADDON_DIR .. "/SweatyGuildAccountant.toc") do
    local file = line:match("^(%S+%.lua)%s*$")
    if file then assert(loadfile(ADDON_DIR .. "/" .. file))("SweatyGuildAccountant", ns) end
  end
  W.Fire("ADDON_LOADED", "SweatyGuildAccountant")
  return ns
end

local function Reset()
  W.bags, W.bank, W.inbox, W.prints, W.log, W.roster, W.money = {}, {}, {}, {}, {}, {}, 1000000
  W.moneyLog, W.bankGold, W.goldLimit = {}, nil, nil
  SweatyGuildAccountantFeed, SweatyGuildAccountantKeys, TSM_API = nil, nil, nil
  W.me, W.surname, W.guild, W.rules, W.faction, W.ownBank = nil, nil, nil, nil, nil, nil
  W.ownTabs, W.ownOpen, W.coming = nil, false, nil
  W.bankRefuses, W.shift, W.reserve = false, false, nil
  W.market, W.owned, W.posts, W.buyback, W.popup = {}, {}, {}, {}, nil
  W.ResetHouse()
  W.moves, W.lag, W.limit, W.remaining, W.noDeposit, W.cursor, W.currentTab, W.combat, W.locked = 0, nil, nil, nil, nil,
    nil, nil, nil, nil
  W.answers, W.asked, W.log2 = nil, 0, nil
  W.takeFromBags, W.warn, W.silent, W.throttled, W.merchantRefuses, W.bidCost, W.rate = nil, nil, nil, nil, nil, nil,
    nil
  local ns = Load(nil)
  ns.db.settings.undercut = 5
  return ns
end

-- the helper's file for Horde, RP PvP. half an hour old if you don't say when it's from
local function Feed(faction, neutral, t)
  faction, neutral = faction or {}, neutral or {}
  faction.t, neutral.t = t or W.now - 1800, t or W.now - 1800
  SweatyGuildAccountantFeed = { version = 2, houses = { [124] = faction, [125] = neutral } }
end

-- TSM with these numbers: { [item ID] = { DBMinBuyout = 100 } }. as picky as the real one
local function GiveTSM(numbers)
  TSM_API = { GetCustomPriceValue = function(source, item)
    local id = type(item) == "string" and item:match("^i:(%d+)$")
    assert(id and tostring(source):find("^DB%a+$"), "TSM would call this an error")
    local value = (numbers[tonumber(id)] or {})[source]
    if value then return value end
    return nil, "No value was returned by the custom price for the specified item."
  end }
end

local ORE, SWORD, FLASK, JUNK = 10, 20, 30, 40
W.items = {
  [ORE] = { "Copper Ore", 1, 0, 20, 5, 7, 7 }, [SWORD] = { "Sword of Testing", 2, 20, 1, 1000, 2, 7 },
  [FLASK] = { "Flask of Tests", 1, 58, 5, 200, 0, 3 }, [JUNK] = { "Broken Tooth", 0, 0, 5, 3, 15, 0 },
}

local tests, failed = {}, 0
local function Test(name, fn) tests[#tests + 1] = { name, fn } end
local function Eq(got, want, what)
  if got ~= want then error(("%s: got %s, want %s"):format(what or "value", tostring(got), tostring(want)), 2) end
end
local function OpenBank() W.Fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 10) W.Advance(2) end
-- the tab of a bank tab on the page that's open
local function BankTab(name)
  for _, f in ipairs(W.frames) do if f.tab and f.tab.name == name and Visible(f) then return f end end
end
local function CloseBank() W.Fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 10) W.Advance(1) end
local function Take(ns, id, all) ns.TakeToSell({ key = tostring(id), link = W.Link(id) }, all) W.Advance(8) end
local function Mail() W.Fire("MAIL_INBOX_UPDATE") end
-- "|cffc7c7cf30|r|A:coin-silver:12:12|a" -> "30s"
local function Plain(text) return (text:gsub("|cff%x%x%x%x%x%x(%d+)|r|A:coin%-(%a)%a+:12:12|a", "%1%2")) end
-- is this on the page, in exactly these words?
local function Says(text)
  for _, t in ipairs(W.texts) do
    if type(t.text) == "string" and Plain(t.text) == text and Visible(t) then return true end
  end
  return false
end
local function Lot(ns, i) return ns.Guild().lots[i] end
-- real deposits: 5, 20 and 60% of the vendor price, five times that at a neutral house
local function Deposits(times)
  W.rate = function(id, d, qty) return math.floor(W.items[id][5] * qty * ({ 0.05, 0.2, 0.6 })[d] * times) end
end
local function PostOre(qty, unit) C_AuctionHouse.PostCommodity({ slot = 1 }, 2, qty, unit) W.Advance(1) end

Test("item keys tell random bonuses apart", function()
  local ns = Reset()
  Eq(ns.ItemKey("|cnIQ2:|Hitem:1705::::::::38:1485:::::::::|h[Lesser Moonstone]|h|r"), "1705")
  Eq(ns.ItemKey("|Hitem:12040::::::::38:1485::1:1:12724:1:28:5247:::::|h[Forest Pendant of the Falcon]|h"),
    "12040+12724")
  Eq(ns.ItemKey("|Hitem:7975::::::::38:1485::1::1:28:5253:::::|h[x]|h"), "7975")
  Eq(ns.ItemKey("|Hitem:15210:0:0:0:0:0:584:123:38|h[x of the Bear]|h"), "15210:584")
end)

Test("links without a name get one", function()
  local ns = Reset()
  Eq(ns.Label("|Hitem:10::::|h[]|h"), "|Hitem:10::::|h[Copper Ore]|h")
  Eq(ns.Label("|Hitem:10::::|h[x]|h"), "|Hitem:10::::|h[x]|h")
end)

Test("putting back an item with no known donor doesn't credit you", function()
  local ns = Reset()
  W.bank = { { id = ORE, qty = 20 } }
  OpenBank() Take(ns, ORE) W.Deposit(1) W.Advance(2)
  W.log = { { "withdraw", "Tester Ashford", W.Link(ORE), 20, nil, nil, 0, 0, 0, 0 },
    { "deposit", "Tester Ashford", W.Link(ORE), 20, nil, nil, 0, 0, 0, 0 } }
  W.Fire("GUILDBANKLOG_UPDATE") Eq(ns.MainDonor("10", 20), nil)
end)

Test("the window is as big as what's on the page", function()
  local ns = Reset() W.frames = {} ns.RedrawWindow()
  local f, long, names = nil, "Pattern: Extremely Long Name of the Whole Entire Guild Bank", W.items[SWORD][1]
  local function Page(id) ns.ShowTab(id) f = SweatyGuildAccountantFrame end
  OpenBank() Page("bank") local small = { f.w, f.h } Page("sort") local least = f.w Eq(f.h, 494, "sort bank")
  Eq(small[1], least)
  -- lots of things, and one with a long name
  for i = 1, 60 do W.items[1000 + i] = { "Thing " .. i, 1, 0, 1, 5, 7, 7 } W.bank[i] = { id = 1000 + i, qty = 1 } end
  W.items[SWORD][1] = long W.bank[61] = { id = SWORD, qty = 1 } W.Fire("GUILDBANKBAGSLOTS_CHANGED") W.Advance(1)
  Page("bank") Eq(f.h, 630, "as high as it gets")
  local cell
  for _, row in ipairs(W.frames) do
    if row.shown and row.item and row.item.name == long and row.cells then cell = row.cells[BANK.Item][1] end
  end
  assert(cell.w >= 230, "the name fits: " .. tostring(cell.w))
  local wide = f.w assert(wide <= 1190)
  -- it stays while you look at it, and gets smaller when you open it again
  W.bank = {} W.Fire("GUILDBANKBAGSLOTS_CHANGED") W.Advance(1) ns.Refresh() Eq(f.h, 630) Eq(f.w, wide)
  Page("bank") Eq(f.h, small[2]) Eq(f.w, small[1])
  -- nothing new to show: nothing moves, however often it looks again
  local function Sizes()
    local said = { f.w, f.h }
    for _, row in ipairs(W.frames) do
      for _, c in ipairs(row.shown and row.item and row.cells or {}) do said[#said + 1] = c.w end
    end
    return table.concat(said, " ")
  end
  for i = 1, 12 do W.bank[i] = { id = 1000 + i, qty = 1 } end
  W.bank[13] = { id = SWORD, qty = 1 } W.Fire("GUILDBANKBAGSLOTS_CHANGED") W.Advance(1) Take(ns, SWORD)
  for _, id in ipairs({ "bank", "sell", "ledger", "report", "sort", "mybank" }) do
    Page(id) local before = Sizes() for _ = 1, 50 do ns.Refresh() end Eq(Sizes(), before, id)
  end
  -- every page, with nothing on it and with a lot
  for _, id in ipairs({ "bank", "sell", "ledger", "report", "sort", "mybank" }) do
    Page(id) assert(f.w >= least and f.w <= 1190 and f.h >= 494 and f.h <= 630, id)
  end
  W.items[SWORD][1] = names for i = 1, 60 do W.items[1000 + i] = nil end
end)

Test("columns are as wide as what's in them", function()
  local ns = Reset() W.frames = {} ns.RedrawWindow()
  W.bank = { { id = ORE, qty = 20 } } OpenBank() Take(ns, ORE) ns.ShowTab("sell")
  local function Row()
    for _, f in ipairs(W.frames) do if f.shown and f.item and f.item.stage and f.cells then return f end end
  end
  local row = Row() local used = 0
  for i, cell in ipairs(row.cells) do
    if cell.shown then
      used = used + cell.w + 14
      if i > 1 then assert(cell.w >= math.min(cell:GetUnboundedStringWidth(), 184), i .. " is cut off") end
    end
  end
  assert(row.cells[SELL.Status][1].w < 200, row.cells[SELL.Status][1].w) assert(used + 35 + 20 <= row.w, used)
  Eq(row.cells[SELL.Tick][1].w, 26, "room for the tick box")
end)

Test("money text", function()
  local ns = Reset()
  Eq(ns.Money(123456), "12g 34s 56c") Eq(ns.Money(0), "0c") Eq(ns.Money(-10050), "-1g 50c")
  Eq(ns.Money(1000005), "100g")
end)

Test("taking a stack tags it, putting it back undoes it", function()
  local ns = Reset()
  W.bank = { { id = ORE, qty = 20 }, { id = ORE, qty = 7 } }
  OpenBank() Take(ns, ORE)
  Eq(#ns.Guild().lots, 1) Eq(Lot(ns, 1).hand, 20)
  W.Deposit(1) W.Advance(2)
  Eq(Lot(ns, 1).hand, 0) Eq(Lot(ns, 1).returned, 20)
  Eq(#ns.db.journal, 2) Eq(ns.db.journal[2].type, "Returned")
  Take(ns, ORE, true)
  Eq(ns.InHand("10"), 27, "take every stack")
end)

Test("a refused withdrawal tags nothing", function()
  local ns = Reset()
  W.bank = { { id = ORE, qty = 20 } } W.bankRefuses = true
  OpenBank() Take(ns, ORE)
  Eq(#ns.Guild().lots, 0)
end)

Test("normal withdrawals are tagged only when asked", function()
  for _, on in ipairs({ false, true }) do
    local ns = Reset()
    ns.Guild().autoTag = on
    W.bank = { { id = ORE, qty = 20 } }
    OpenBank() AutoStoreGuildBankItem(1, 1) W.Advance(3)
    Eq(#ns.Guild().lots, on and 1 or 0)
  end
end)

Test("expire twice, then sell: only lost deposits are reimbursed", function()
  local ns = Reset()
  W.bank = { { id = SWORD, qty = 1 } }
  W.log = { { "deposit", "Hrothgar", W.Link(SWORD), 1, nil, nil, 0, 0, 1, 0 } }
  OpenBank() W.Fire("GUILDBANKLOG_UPDATE") Take(ns, SWORD) CloseBank()
  Eq(Lot(ns, 1).donor, "Hrothgar")
  for _ = 1, 2 do
    C_AuctionHouse.PostItem({ slot = 1 }, 2, 1, nil, 10000) W.Advance(1)
    Eq(Lot(ns, 1).listed, 1)
    W.Advance(25 * 3600) W.BackMail("expired", "Sword of Testing", 1) Mail() Mail()
    Eq(Lot(ns, 1).hand, 1)
  end
  C_AuctionHouse.PostItem({ slot = 1 }, 2, 1, nil, 9000) W.Advance(3600)
  W.SaleMail("Sword of Testing", 1, 9000, 450, 50) Mail() Mail() Mail()
  local lot = Lot(ns, 1)
  Eq(lot.sold, 1) Eq(lot.fees, 100) Eq(lot.gross, 9000) Eq(lot.cut, 450) Eq(lot.tries, 3)
  Eq(ns.OwedToGuild(), 9000 - 450 - 100) Eq(#ns.db.auctions, 0)
end)

Test("cash check: the seller ends up exactly even", function()
  local ns = Reset()
  W.bank = { { id = SWORD, qty = 1 } }
  OpenBank() Take(ns, SWORD) CloseBank()
  local start = W.money
  W.money = W.money - 50 C_AuctionHouse.PostItem({ slot = 1 }, 2, 1, nil, 10000) W.Advance(25 * 3600)
  W.BackMail("cancelled", "Sword of Testing", 1) Mail()
  W.money = W.money - 50 C_AuctionHouse.PostItem({ slot = 1 }, 2, 1, nil, 10000) W.Advance(3600)
  W.SaleMail("Sword of Testing", 1, 10000, 500, 50) Mail() W.money = W.money + 10000 - 500 + 50
  OpenBank() ns.SettleUp() W.Advance(6)
  Eq(W.money, start) Eq(ns.OwedToGuild(), 0)
end)

Test("a 2 hour listing can expire after 2 hours", function()
  local ns = Reset()
  W.bags = { { id = SWORD, qty = 1 } }
  ns.TagFromBags(W.Link(SWORD), 1)
  C_AuctionHouse.PostItem({ slot = 1 }, 1, 1, nil, 10000) W.Advance(2 * 3600 + 60)
  W.BackMail("expired", "Sword of Testing", 1) Mail()
  Eq(ns.InHand("20"), 1) Eq(#ns.db.auctions, 0)
end)

Test("mixed stack: guild stock sells first, the rest is personal", function()
  local ns = Reset()
  W.bank = { { id = ORE, qty = 20 } }
  OpenBank() Take(ns, ORE) CloseBank()
  W.bags[1].qty = 30 -- ten of my own
  PostOre(30, 100)
  W.SaleMail("Copper Ore", 25, 2500, 125, 250) Mail()
  Eq(Lot(ns, 1).sold, 20)
  local me = ns.Totals("personal")
  Eq(me.gross, 500) Eq(me.cut, 25)
  W.Advance(25 * 3600) W.BackMail("expired", "Copper Ore", 5) Mail()
  Eq(#ns.db.auctions, 0)
  local g = ns.Totals("guild", ns.GuildKey())
  me = ns.Totals("personal")
  Eq(g.gross + me.gross, 2500) Eq(g.cut + me.cut, 125) Eq(g.fees + me.fees, 50, "lost deposit split adds up")
end)

Test("identical sales in one batch are each booked once", function()
  local ns = Reset()
  W.bank = { { id = SWORD, qty = 1 }, { id = SWORD, qty = 1 }, { id = SWORD, qty = 1 } }
  OpenBank() Take(ns, SWORD, true) CloseBank()
  Eq(ns.InHand("20"), 3)
  C_AuctionHouse.PostItem({ slot = 1 }, 2, 3, nil, 10000) W.Advance(3600)
  Eq(#ns.db.auctions, 3)
  for _ = 1, 3 do W.SaleMail("Sword of Testing", 1, 10000, 500, 50) end
  Mail() table.remove(W.inbox, 1) W.Advance(5) Mail() table.remove(W.inbox, 1) Mail()
  Eq(ns.Totals("guild", ns.GuildKey()).gross, 30000)
end)

Test("sales are not booked again after a reload", function()
  local ns = Reset()
  W.SaleMail("Copper Ore", 5, 500, 25, 10) Mail()
  ns = Load(ns.db) W.Advance(86400) Mail()
  Eq(ns.Totals("personal").gross, 500) Eq(ns.OwedToGuild(), 0)
end)

Test("a pending sale is shown, then booked once", function()
  local ns = Reset()
  W.PendingMail("Copper Ore", 500, 25, 10) Mail() Mail()
  Eq(#ns.db.journal, 0) Eq(ns.db.pending[ns.Me()].money, 485)
  W.Advance(3600) table.remove(W.inbox, 1) W.SaleMail("Copper Ore", 5, 500, 25, 10) Mail()
  Eq(#ns.db.journal, 1) Eq(ns.db.pending[ns.Me()].n, 0)
end)

Test("another member's deposit plus food eaten is not a put-back", function()
  local ns = Reset()
  W.bank = { { id = ORE, qty = 20 } }
  OpenBank() Take(ns, ORE)
  W.bank[5] = { id = ORE, qty = 5 } W.Fire("GUILDBANKBAGSLOTS_CHANGED") W.Advance(8)
  W.bags[1].qty = 15 W.Fire("BAG_UPDATE_DELAYED") W.Advance(8)
  Eq(ns.InHand("10"), 20)
  W.Deposit(1) W.Advance(2)
  Eq(Lot(ns, 1).returned, 15, "a real put-back still works")
end)

Test("put-back is seen when the bank reports first", function()
  local ns = Reset()
  W.bank = { { id = ORE, qty = 20 } }
  OpenBank() Take(ns, ORE)
  W.bank[1] = W.bags[1] W.Fire("GUILDBANKBAGSLOTS_CHANGED") W.Advance(1)
  W.bags[1] = nil W.Fire("BAG_UPDATE_DELAYED") W.Advance(1)
  Eq(ns.InHand("10"), 0)
end)

Test("own put-backs keep the donor, with two-word names", function()
  for _, log in ipairs({ "Tester", "Tester Ashford", "Tester Ashford-RPPvP" }) do
    local ns = Reset()
    W.me = "Tester Ashford"
    W.log = { { "deposit", "Mirelle Dawn", W.Link(ORE), 20, nil, nil, 0, 0, 0, 5 } }
    OpenBank() W.Fire("GUILDBANKLOG_UPDATE")
    W.log[2] = { "withdraw", log, W.Link(ORE), 20, nil, nil, 0, 0, 0, 0 }
    W.log[3] = { "deposit", log, W.Link(ORE), 20, nil, nil, 0, 0, 0, 0 } W.Fire("GUILDBANKLOG_UPDATE")
    Eq(ns.MainDonor("10", 20), "Mirelle Dawn")
    W.me = nil
  end
end)

Test("no withdrawals left", function()
  local ns = Reset()
  W.bank = { { id = ORE, qty = 20 } } W.remaining = 0
  OpenBank() Take(ns, ORE) W.remaining = nil
  Eq(#ns.Guild().lots, 0) assert(W.prints[#W.prints]:find("withdrawals"))
end)

Test("vendoring and untagging", function()
  local ns = Reset()
  W.bags = { { id = ORE, qty = 20 } }
  ns.TagFromBags(W.Link(ORE), 50)
  Eq(ns.InHand("10"), 20, "can't tag more than you have")
  ns.Vendored("10", 12) ns.Untag("10", 8)
  Eq(ns.OwedToGuild(), 60) Eq(ns.InHand("10"), 0)
end)

Test("usual price needs three days, then uses the median", function()
  local ns = Reset()
  local price, changed = 100, nil
  Auctionator = { API = { v1 = {
    GetAuctionPriceByItemLink = function() return price end, GetAuctionAgeByItemLink = function() return 0 end,
    RegisterForDBUpdate = function(_, fn) changed = fn end,
  } } }
  W.Fire("PLAYER_LOGIN")
  local w = ns.Worth(W.Link(ORE))
  Eq(w.now, 100) Eq(w.usual, nil) Eq(w.days, 1)
  for _, p in ipairs({ 300, 120 }) do price = p W.Advance(86400) changed() W.Advance(3) end
  w = ns.Worth(W.Link(ORE))
  Eq(w.usual, 120) Eq(w.now, 120) Eq(ns.Advice({ key = "10", worth = w }), "Auction it")
  Eq(ns.Advice({ worth = w, raid = true }), "Reserve it")
  Auctionator = W.auctionator
end)

Test("ratings: only raid items go over 3", function()
  local ns = Reset()
  W.roster = { { "A", 20, "WARRIOR" }, { "B", 22, "ROGUE" }, { "C", 60, "MAGE" } }
  Eq((ns.Rate(W.Link(JUNK), 1)), 1)
  local score, why, raid = ns.Rate(W.Link(FLASK), 1)
  Eq(score, 4) Eq(why, "Raid consumable.") Eq(raid, true)
  score, why, raid = ns.Rate(W.Link(SWORD), 1)
  Eq(score, 2) Eq(why, "Not raid gear. 2 members near level 20 could use it.") Eq(raid, nil)
  Eq((ns.Rate(W.Link(ORE), 20)), 2) Eq((ns.Rate(W.Link(ORE), 60)), 1)
end)

Test("what raiders use is kept, with its recipe and what goes into it. other materials and recipes aren't", function()
  local ns = Reset()
  local function Rate(...)
    W.items[41] = { ... }
    local score, why, raid = ns.Rate(W.Link(41), 500)
    W.items[41] = nil
    return score, why, raid
  end
  local function Kept(why, ...) local score, got, raid = Rate(...) Eq(got, why) assert(raid and score >= 4, ...) end
  local function Sold(want, ...) local score, _, raid = Rate(...) Eq(score, want, (...)) Eq(raid, nil, (...)) end
  Kept("For Free Action Potion.", "Oily Blackmouth", 1, 0, 20, 1, 7, 8)
  Kept("For Flask of the Titans and 3 more.", "Black Lotus", 2, 0, 20, 1, 7, 9)
  Kept("Raiders use it.", "Free Action Potion", 1, 20, 5, 1, 0, 1)
  Kept("Raiders use what it makes.", "Recipe: Free Action Potion", 1, 0, 1, 1, 9, 6, 30)
  Kept("Raiders use what it makes.", "Plans: Mithril Spurs", 2, 0, 1, 1, 9, 4, 47)
  Kept("Recipe for raid gear.", "Pattern: Devilsaur Leggings", 3, 0, 1, 1, 9, 1, 60)
  Kept("Recipe for raid gear.", "Formula: Enchant Bracer - Superior Stamina", 2, 0, 1, 1, 9, 8, 60)
  Kept("Rare material for raid gear.", "Shard of Tests", 3, 0, 20, 1, 7, 12, 60)
  Kept("For raid enchants.", "Righteous Orb", 2, 0, 20, 1, 15, 0, 50)
  Sold(1, "Mageweave Cloth", 1, 0, 20, 1, 7, 5, 40) Sold(1, "Gold Bar", 2, 0, 20, 1, 7, 7, 25)
  Sold(2, "Pattern: Felcloth Robe", 2, 0, 1, 1, 9, 2, 61) Sold(3, "Pattern: Dusky Boots", 3, 0, 1, 1, 9, 1, 40)
  Sold(2, "Formula: Enchant Bracer - Minor Spirit", 2, 0, 1, 1, 9, 8, 17) Sold(1, "Big Catfish", 1, 0, 1, 1, 15, 0)
end)

Test("what a quest needs is never for sale or for a vendor, also when the game calls it junk", function()
  local POUCH, TUSK, BOX = 21, 22, 23
  W.items[POUCH], W.items[TUSK] = { "Fur Pouch", 1, 0, 250, 2, 15, 0 }, { "Ogre Tusk", 1, 0, 20, 5000, 12, 0 }
  W.items[BOX] = { "Steel Lockbox", 2, 0, 1, 150, 15, 0 }
  local prices = { [POUCH] = 2000, [TUSK] = 100, [BOX] = 3000 }
  Auctionator = { API = { v1 = { GetAuctionAgeByItemLink = function() return 0 end,
    GetAuctionPriceByItemLink = function(_, link) return prices[tonumber(link:match("item:(%d+)"))] end } } }
  local ns = Reset() W.frames, W.texts = {}, {} ns.RedrawWindow()
  W.bank = { { id = POUCH, qty = 5 }, { id = TUSK, qty = 1 }, { id = BOX, qty = 1 } }
  OpenBank() ns.ShowTab("bank")
  for _, name in ipairs({ "Fur Pouch", "Ogre Tusk" }) do
    local item = RowOf(name).item
    Eq(item.advice, "Reserve it", name) Eq(item.likely, nil, name) Eq(item.why, "Quest item, raid drop or key.")
  end
  Eq(RowOf("Steel Lockbox").item.advice, "Auction it", "somebody wants what's in it")
  Under("Best to sell 1"):Click() Eq(RowOf("Fur Pouch"), nil) assert(RowOf("Steel Lockbox"))
  -- it's yours to say: moved out of the quest stuff on the Sort bank page it's junk after all
  Under("All 3"):Click() ns.ToggleSpecial(W.Link(POUCH)) ns.Refresh() Eq(RowOf("Fur Pouch").item.advice, "Vendor it!")
  Auctionator = W.auctionator for id = POUCH, BOX do W.items[id] = nil end
end)

Test("junk only counts at its vendor price: gray stuff and what the game calls junk", function()
  local FISH, ORB, TOKEN = 41, 42, 43
  W.items[FISH], W.items[ORB] = { "Big Catfish", 1, 0, 1, 7, 15, 0 }, { "Righteous Orb", 2, 0, 20, 7, 15, 0 }
  W.items[TOKEN] = { "Odd Token", 3, 0, 1, 0, 15, 0 }
  Auctionator = { API = { v1 = { GetAuctionAgeByItemLink = function() return 0 end,
    GetAuctionPriceByItemLink = function() return 990000 end, RegisterForDBUpdate = function() end } } }
  local ns = Reset()
  for id, vendor in pairs({ [JUNK] = 3, [FISH] = 7 }) do
    local worth = ns.Worth(W.Link(id))
    Eq(worth.now, nil) Eq(worth.usual, nil) Eq(worth.afterCut, nil) Eq(worth.vendor, vendor)
    Eq(ns.Advice({ worth = worth }), "Vendor it!") Eq(ns.Value(W.Link(id)), vendor)
  end
  for _, id in ipairs({ ORB, TOKEN, ORE }) do Eq(ns.Worth(W.Link(id)).now, 990000, W.items[id][1]) end
  -- raid drops and what you moved to the raid stuff on the Sort bank page aren't junk either
  ns.ToggleSpecial(W.Link(FISH)) Eq(ns.Worth(W.Link(FISH)).now, 990000)
  -- the report counts it the same
  W.bank = { { id = JUNK, qty = 5 } } OpenBank()
  local text = ns.DiscordReport("week") assert(text:find("Tab 1 +15c\n"), text)
  Auctionator = W.auctionator for id = 41, 43 do W.items[id] = nil end
end)

Test("the reserve tab is never listed, taken or tagged", function()
  local ns = Reset()
  ns.Guild().autoTag = true
  W.bank, W.reserve = { { id = ORE, qty = 20 } }, { { id = ORE, qty = 15 }, { id = FLASK, qty = 5 } }
  OpenBank()
  Eq(ns.ScanBank()["10"].qty, 20) Eq(ns.ScanBank()["30"], nil)
  Take(ns, FLASK) Take(ns, ORE, true)
  Eq(ns.InHand("10"), 20) Eq(#W.reserve, 2) Eq(#ns.Guild().lots, 1)
  AutoStoreGuildBankItem(2, 2) W.Advance(5) AutoStoreGuildBankItem(2, 1) W.Advance(5)
  Eq(#ns.Guild().lots, 1, "raid supplies taken by hand are not tagged")
end)

Test("guild gets the lower price when you both list the same item", function()
  for _, cheapFirst in ipairs({ false, true }) do
    local ns = Reset()
    W.bags = { { id = ORE, qty = 40 } }
    ns.TagFromBags(W.Link(ORE), 20)
    PostOre(20, cheapFirst and 80 or 100) PostOre(20, cheapFirst and 100 or 80)
    W.SaleMail("Copper Ore", 20, 2000, 100, 200) W.SaleMail("Copper Ore", 20, 1600, 80, 200) Mail()
    Eq(ns.Totals("guild", ns.GuildKey()).gross, 1600) Eq(ns.Totals("personal").gross, 2000)
    Eq(Lot(ns, 1).sold, 20) Eq(Lot(ns, 1).listed, 0) Eq(ns.OwedToGuild(), 1520)
  end
end)

Test("lower price split across uneven stacks", function()
  local ns = Reset()
  W.bags = { { id = ORE, qty = 40 } }
  ns.TagFromBags(W.Link(ORE), 15)
  PostOre(10, 100) PostOre(10, 90) PostOre(10, 80)
  for _, price in ipairs({ 100, 90, 80 }) do W.SaleMail("Copper Ore", 10, price * 10, 0, 100) end
  Mail()
  Eq(ns.Totals("guild", ns.GuildKey()).gross, 800 + 450) Eq(ns.Totals("personal").gross, 450 + 1000)
  Eq(Lot(ns, 1).sold, 15)
end)

Test("your own and the guild's at the same price: the deposit that comes back says whose a sale was", function()
  local ns
  -- 28 of the guild's, then 20 of your own. one costs 10 for 2h and 40 for 8h
  local function Start(guildTime, ownTime)
    ns = Reset() Deposits(1)
    W.bags = { { id = FLASK, qty = 48 } }
    ns.TagFromBags(W.Link(FLASK), 28)
    C_AuctionHouse.PostCommodity({ slot = 1 }, guildTime, 28, 2043) W.Advance(1200)
    C_AuctionHouse.PostCommodity({ slot = 1 }, ownTime, 20, 2043) W.Advance(1)
    Eq(ns.db.auctions[1].guildQty, 28) Eq(ns.db.auctions[2].guildQty, 0)
  end
  local function Sells(n, refund) W.SaleMail("Flask of Tests", n, 2043 * n, 0, refund) Mail() end
  local function Sold(guild, own)
    Eq(ns.Totals("guild", ns.GuildKey()).gross, 2043 * guild, "guild")
    Eq(ns.Totals("personal").gross, 2043 * own, "own")
  end

  -- three mails, and the last one has some of both
  Start(2, 1)
  Sells(5, 200) Sold(5, 0)
  Sells(21, 840) Sold(26, 0)
  Sells(11, 170) Sold(28, 9)
  Eq(Lot(ns, 1).sold, 28) Eq(Lot(ns, 1).listed, 0) Eq(#ns.db.auctions, 1)
  W.Advance(2 * 3600) W.BackMail("expired", "Flask of Tests", 11) Mail()
  Eq(#ns.db.auctions, 0) Eq(ns.Totals("guild", ns.GuildKey()).fees, 0) Eq(ns.Totals("personal").fees, 110)

  -- yours sells first
  Start(2, 1)
  Sells(20, 200) Sold(0, 20)
  -- up for the same time: the guild's go first, if the game didn't say which ones are sold
  Start(2, 2)
  Sells(20, 800) Sold(20, 0)
  Start(2, 2)
  ns.db.auctions[1].soldSoon, ns.db.auctions[2].soldSoon = 2, 9
  Sells(11, 440) Sold(2, 9)
  -- the deposit doesn't add up, and it's more than one auction has left
  Start(2, 1)
  Sells(40, 1) Sold(28, 12)
end)

Test("one mail for three of the guild's auctions: all of it is the guild's", function()
  local ns = Reset()
  Deposits(1)
  W.bags = { { id = FLASK, qty = 30 } }
  ns.TagFromBags(W.Link(FLASK), 30)
  for i = 1, 3 do C_AuctionHouse.PostCommodity({ slot = 1 }, i, 10, 500) W.Advance(1) end
  W.SaleMail("Flask of Tests", 25, 12500, 625, 200 + 100 + 1200) Mail()
  Eq(ns.OwedToGuild(), 11875) Eq(ns.Totals("personal").gross, 0) Eq(Lot(ns, 1).sold, 25)
end)

Test("a cancelled or expired mail closes the right one of two auctions, so the guild keeps the cheaper one", function()
  local ns, cheap, dear
  -- the guild's sword and one of your own, both up for the same time. the mail only says "Sword of Testing"
  local function Start(hours)
    ns = Reset() Deposits(1)
    W.bags = { { id = SWORD, qty = 1 }, { id = SWORD, qty = 1 } }
    ns.TagFromBags(W.Link(SWORD), 1)
    C_AuctionHouse.PostItem({ slot = 1 }, hours, 1, nil, 10000) W.Advance(60)
    C_AuctionHouse.PostItem({ slot = 2 }, hours, 1, nil, 15000) W.Advance(60)
    cheap, dear = ns.db.auctions[1], ns.db.auctions[2]
    Eq(cheap.guild, ns.GuildKey()) Eq(dear.guild, nil)
  end
  local function Cancel(a) C_AuctionHouse.CancelAuction(a.id) W.Advance(1) W.BackMail("cancelled", "Sword of Testing", 1) end
  local function Notes()
    local notes = {}
    for _, r in ipairs(ns.db.journal) do if r.type == "Lost deposit" then notes[#notes + 1] = r.side .. " " .. r.note end end
    return table.concat(notes, ", ")
  end
  -- you cancel your own: the guild's is still up, and its sale is the guild's
  Start(3) Cancel(dear) Mail()
  Eq(#ns.db.auctions, 1) Eq(ns.db.auctions[1], cheap) Eq(ns.InHand("20"), 0) Eq(Notes(), "personal Cancelled")
  table.remove(W.inbox, 1) W.SaleMail("Sword of Testing", 1, 10000, 500, 600) Mail()
  Eq(ns.OwedToGuild(), 9500) Eq(ns.Totals("personal").gross, 0)
  -- you cancel the guild's: it's in your bags again and the lost deposit is the guild's. the other one stays yours
  Start(3) Cancel(cheap) Mail()
  Eq(ns.db.auctions[1], dear) Eq(dear.guild, nil) Eq(ns.InHand("20"), 1) Eq(Notes(), "guild Cancelled")
  table.remove(W.inbox, 1) W.SaleMail("Sword of Testing", 1, 15000, 750, 600) Mail()
  Eq(ns.OwedToGuild(), -600) Eq(ns.Totals("personal").gross, 15000)
  -- the guild's ran out, and the one you cancelled is in the same mailbox
  Start(1) Cancel(dear) W.Advance(2 * 3600) W.BackMail("expired", "Sword of Testing", 1) Mail()
  Eq(#ns.db.auctions, 0) Eq(ns.InHand("20"), 1) Eq(Notes(), "personal Cancelled, guild Expired")
end)

Test("sold out: nothing of the deposit is lost, also when a copper didn't come back", function()
  local ns = Reset()
  W.bags = { { id = ORE, qty = 12 } } ns.TagFromBags(W.Link(ORE))
  W.rate = function() return 86 end
  PostOre(12, 361) W.SaleMail("Copper Ore", 12, 4332, 216, 85) Mail()
  Eq(#ns.db.auctions, 0) Eq(ns.Totals("guild", ns.GuildKey()).fees, 0) Eq(ns.OwedToGuild(), 4116)
  Eq(ns.db.journal[#ns.db.journal].type, "Sale")
end)

local function Letters(s) return select(2, s:gsub("[^\128-\191]", "")) end -- Discord counts these, not bytes

Test("Discord report fits in one message", function()
  local ns = Reset()
  for i = 1, 40 do
    W.items[1000 + i] = { "A Very Long Item Name Number " .. i, 1, 0, 20, 5, 7, 7 }
    W.bags = { { id = 1000 + i, qty = 20 } }
    ns.TagFromBags(W.Link(1000 + i), 20) PostOre(20, 1000 * i)
    W.SaleMail(W.items[1000 + i][1], 20, 20000 * i, 1000 * i, 200) Mail()
  end
  local text = ns.DiscordReport("all")
  assert(Letters(text) <= 2000, Letters(text))
  assert(text:find("\n    %+ %d+ more +%d+g") and Letters(text) > 1960, "as many as fit") -- a line is 39
  assert(text:find("^```\n") and text:find("\n```$"), text)
  for line in text:gmatch("[^\n]+") do assert(Letters(line) <= 38, line) end
end)

Test("the receipt adds up, and long names stay on their line", function()
  local ns = Reset() ns.Guild()
  local function Row(kind, name, gross, cut, fee, donor) table.insert(ns.db.journal,
    { type = kind, side = "guild", guild = ns.GuildKey(), donor = donor, name = name, qty = 1,
    gross = gross, cut = cut, fee = fee, net = gross - cut - fee, t = W.now }) end
  Row("Sale", "Copper Ore", 3000, 150, 0, "Mirelle") Row("Vendored", "Junk", 200, 0, 0)
  Row("Lost deposit", "Copper Ore", 0, 0, 50)
  Row("Sale", "Extravagant Pantaloons of the Falcon", 10000, 500, 0, "Hrothgar")
  local text = ns.DiscordReport("today")
  assert(text:find("\nQTY ITEM +AMOUNT\n  1 Extravagant Pantaloons of th%.%.%. 1g\n  1 Copper Ore +30s\n  1 Junk +2s\n"), text)
  assert(text:find("Auction House +1g 30s\nVendor +2s\nSUBTOTAL +1g 32s\nTroll Toll %(AH fees%) +%-7s\n=+\n +TOTAL\n"), text)
  assert(text:find("=\nGUILD MADE +1g 25s\nstill owe the homies +1g 25s\n=+\n +# ITEMS SOLD 3\n +no refunds. keep juicein' the bank\n```$"), text)
  assert(text:find("BIG UPS TO\n%* Hrothgar +95s\n%* Mirelle +28s 50c\n%* no idea who +1s 50c\n%-"), text)
  Row("Sale", ("\195\169"):rep(40), 100, 5, 0)
  text = ns.DiscordReport("today") assert(text:find("  1 " .. ("\195\169"):rep(28) .. "... 1s\n", 1, true), text)
  -- all of them, as long as it fits
  for i = 1, 8 do Row("Sale", "Item " .. i, i, 0, 0, "Donor " .. i) end
  text = ns.DiscordReport("today") assert(not text:find(" more ") and text:find("Item 1 ") and text:find("Donor 1 "), text)
end)

Test("sold before midnight, in your mail after it: that's on today's receipt, with what you pay in", function()
  local ns = Reset()
  W.bags = { { id = ORE, qty = 20 } } ns.TagFromBags(W.Link(ORE)) PostOre(20, 100)
  local day = date("*t") day.day, day.hour, day.min, day.sec = day.day + 1, 23, 50, 0
  W.Advance(time(day) - W.now) W.SaleMail("Copper Ore", 20, 2000, 100, ns.db.auctions[1].deposit)
  W.Advance(20 * 60) Mail() Eq(ns.OwedToGuild(), 1900) ns.RecordPayment(1900)
  local text = ns.DiscordReport("today")
  assert(text:find("GUILD MADE +19s\npaid the homies +19s\n"), text) assert(not text:find("owe"), text)
  Eq(ns.db.journal[#ns.db.journal - 1].t, W.now)
end)

Test("the total is the biggest thing on the receipt, whatever it is", function()
  local ns = Reset() ns.Guild()
  local function Total(net)
    ns.db.journal = { { type = "Sale", side = "guild", guild = ns.GuildKey(), name = "Copper Ore", qty = 1, gross = net,
      net = net, t = W.now } }
    local text = ns.DiscordReport("today")
    for line in text:gmatch("[^\n]+") do assert(Letters(line) <= 38, line) end
    return text:match("TOTAL\n([^\n]+\n[^\n]+\n[^\n]+)\n\n=") or text
  end
  Eq(Total(12345), (" "):rep(5) .. "▄▄     ▄▄▄ ▄▄▄    ▄ ▄ ▄▄▄\n" .. (" "):rep(6) .. "█     ▄▄█ ▄▄█    █▄█ █▄▄\n"
    .. (" "):rep(5) .. "▄█▄ g  █▄▄ ▄▄█ s    █ ▄▄█ c")
  Eq(Total(0), (" "):rep(16) .. "▄▄▄\n" .. (" "):rep(16) .. "█ █\n" .. (" "):rep(16) .. "█▄█ c")
  assert(Total(-50):find("\n +▄▄ █▄▄ █ █\n"), Total(-50))
  -- a small loss up to way too much gold
  for _, net in ipairs({ -999999, 1, 999999, 1000000, 123456789, 1234567890, 98765432100 }) do
    assert(Total(net):find("[gc]"), net)
  end
  local _, coins = Total(98765432100):gsub("[gsc]", "") Eq(coins, 1, "no room for silver")
end)

Test("every tab draws", function()
  local ns = Reset()
  W.bank = { { id = ORE, qty = 20 }, { id = SWORD, qty = 1 } }
  OpenBank() Take(ns, ORE)
  for _, id in ipairs({ "bank", "sell", "ledger", "report" }) do ns.ShowTab(id) end
  SlashCmdList.SWEATYGUILDACCOUNTANT("report today") SlashCmdList.SWEATYGUILDACCOUNTANT("help")
  SlashCmdList.SWEATYGUILDACCOUNTANT("")
  assert(W.editbox:GetText():find("Test Guild\n", 1, true))
  for _, f in ipairs(W.frames) do if f.item and f.scripts.OnEnter then f.scripts.OnEnter(f) end end
end)

local function OpenAH() W.takeFromBags = true W.Fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 21) W.Advance(1) end
local function CloseAH() W.Fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 21) end
local function Stages(ns)
  local t = {}
  for _, r in ipairs(ns.SellList()) do t[#t + 1] = r.qty .. " " .. r.name .. ": " .. r.text end
  return table.concat(t, "; ")
end
local function Tagged(...)
  local ns = Reset()
  for _, item in ipairs({ ... }) do W.bags[#W.bags + 1] = { id = item[1], qty = item[2] } end
  for _, item in ipairs({ ... }) do if ns.InHand(tostring(item[1])) == 0 then ns.TagFromBags(W.Link(item[1])) end end
  return ns
end

Test("sell from the list: undercuts, posts, tracks", function()
  local ns = Tagged({ ORE, 20 })
  ns.StartSale("10") Eq(ns.sale, nil, "needs the auction house")
  W.market[ORE] = { { 100 }, { 110 } } Deposits(1)
  OpenAH() ns.StartSale("10")
  Eq(ns.SaleSummary().canPost, false, "not before the price is known")
  W.Advance(1)
  Eq(ns.sale.unit, 95) Eq(ns.sale.qty, 20)
  local s = ns.SaleSummary() Eq(s.total, 1805) Eq(s.deposit, 60) Eq(s.canPost, true)
  ns.PostSale() ns.PostSale() W.Advance(1)
  Eq(#W.posts, 1, "a double click posts once") Eq(ns.sale, nil)
  Eq(Stages(ns), "20 Copper Ore: Listed") Eq(ns.SellList()[1].left, "24h")
  Eq(ns.db.auctions[1].deposit, 60) Eq(ns.db.auctions[1].unit, 95)
end)

Test("undercut: a percentage, but never more than the most you set", function()
  local ns = Tagged({ SWORD, 1 }) Eq(ns.db.settings.undercutMost, 10000)
  Eq(ns.Beat(100), 95) Eq(ns.Beat(100000), 95000) Eq(ns.Beat(200000), 190000) Eq(ns.Beat(200100), 190100)
  Eq(ns.Beat(1000000), 990000) Eq(ns.Beat(1), 1)
  -- in the panel, and in the advice to relist
  W.market[SWORD] = { { 1000000 }, { 1100000 } } Deposits(1) OpenAH() ns.StartSale("20") W.Advance(1)
  Eq(ns.sale.unit, 990000) ns.PostSale() W.Advance(1) Eq(W.posts[1].unit, 990000)
  local a = ns.db.auctions[1] Eq(ns.RelistAdvice(a, 1, { price = 900000, level = "real" }).price, 890000)
  Eq(ns.RelistAdvice(a, 1, { price = 9000, level = "real" }).price, 8550)
  ns.db.settings.undercutMost = 5000 Eq(ns.Beat(1000000), 995000)
  ns.db.settings.undercutMost = 0 Eq(ns.Beat(1000000), 950000, "no limit")
  ns.db.settings.undercut, ns.db.settings.undercutMost = 0, 10000 Eq(ns.Beat(1000000), 1000000, "matches")
  -- 1%: cheap things still go a copper below
  ns.db.settings.undercut = 1
  for price, ours in pairs({ [1] = 1, [2] = 1, [10] = 9, [99] = 98, [100] = 99, [101] = 99, [4749] = 4701,
    [1000000] = 990000, [1000100] = 990100 }) do Eq(ns.Beat(price), ours, price) end
  -- a save from before this keeps its percentage
  ns.db.settings.undercut, ns.db.settings.undercutMost = 5, nil ns = Load(ns.db)
  Eq(ns.db.settings.undercut, 5) Eq(ns.db.settings.undercutMost, 10000)
end)

Test("matches the lowest price, unless you want to go below", function()
  local ns = Tagged({ ORE, 20 }) ns.ResetSelling() Eq(ns.db.settings.undercut, 0)
  for _, price in ipairs({ 1, 99, 4749, 1000000 }) do Eq(ns.Beat(price), price) end
  W.market[ORE] = { { 101, qty = 40 }, { 110 } } Deposits(1) OpenAH() ns.StartSale("10") W.Advance(1)
  Eq(ns.sale.unit, 101) ns.PostSale() W.Advance(1) Eq(W.posts[1].unit, 101)
  SlashCmdList.SWEATYGUILDACCOUNTANT("undercut 1") Eq(ns.Beat(101), 99)
  assert(Plain(W.prints[#W.prints]):find("Undercut: 1%, at most 1g 0s 0c.", 1, true), W.prints[#W.prints])
  SlashCmdList.SWEATYGUILDACCOUNTANT("undercut 0") Eq(ns.Beat(101), 101)
  assert(W.prints[#W.prints]:find("matches the lowest price"), W.prints[#W.prints])
end)

Test("matches your own auction, and edits stick", function()
  local ns = Tagged({ ORE, 20 })
  W.market[ORE] = { { 100, true } }
  OpenAH() ns.StartSale("10") W.Advance(1)
  Eq(ns.sale.unit, 100)
  ns.EditSale("unit", 77) ns.EditSale("qty", 5) ns.EditSale("duration", 1)
  W.Fire("COMMODITY_SEARCH_RESULTS_UPDATED", ORE)
  Eq(ns.sale.unit, 77)
  ns.EditSale("qty", 21) Eq(ns.SaleSummary().canPost, false) ns.EditSale("qty", 0) Eq(ns.SaleSummary().canPost, false)
  ns.EditSale("qty", 5) ns.PostSale() W.Advance(1)
  Eq(W.posts[1].unit, 77) Eq(Stages(ns), "15 Copper Ore: In your bags; 5 Copper Ore: Listed")
end)

Test("nobody selling: no price, no post, until you set one", function()
  local ns = Tagged({ SWORD, 1 })
  OpenAH() ns.StartSale("20") W.Advance(1)
  Eq(ns.SaleSummary().canPost, false)
  ns.EditSale("unit", 900) assert(ns.SaleSummary().warning:find("vendor")) ns.EditSale("unit", 5000)
  Eq(ns.SaleSummary().warning, nil) ns.PostSale() W.Advance(1)
  Eq(W.posts[1].unit, 5000)
end)

Test("gear is priced against the same random bonus first", function()
  local ns = Tagged({ SWORD, 1 })
  W.market[SWORD] = { { 1500, false, "|Hitem:20::::::::38:1485::1:1:12724:|h[Sword of Testing of the Falcon]|h" },
    { 4000 } }
  OpenAH() ns.StartSale("20") W.Advance(1)
  Eq(ns.sale.lowest, 4000) Eq(ns.sale.other, false)
end)

Test("the game's posting warning needs its own click", function()
  local ns = Tagged({ ORE, 20 })
  W.market[ORE], W.warn = { { 100 } }, true
  OpenAH() ns.StartSale("10") W.Advance(1) ns.PostSale() W.Advance(1)
  Eq(ns.sale.state, "confirm") Eq(#W.posts, 0)
  W.Advance(8) ns.PostSale() Eq(ns.sale.state, "posting") W.Advance(1) Eq(#W.posts, 1) Eq(ns.InHand("10"), 0)
end)

Test("a post that never happens changes nothing", function()
  local ns = Tagged({ ORE, 20 })
  W.market[ORE], W.silent = { { 100 } }, true
  OpenAH() ns.StartSale("10") W.Advance(1) ns.PostSale() W.Advance(11)
  Eq(ns.sale.state, "ready") Eq(ns.sale.failed, true) Eq(ns.InHand("10"), 20)
end)

Test("sell all queued: one click each, skips held items and junk", function()
  local PEARL = 45 W.items[PEARL] = { "Odd Pearl", 2, 0, 5, 3, 7, 0 }
  local ns = Tagged({ ORE, 20 }, { SWORD, 1 }, { FLASK, 5 }, { PEARL, 5 }, { JUNK, 5 })
  W.market = { [ORE] = { { 100 } }, [SWORD] = { { 9000 } }, [FLASK] = { { 5000 } }, [PEARL] = { { 50 } },
    [JUNK] = { { 90000 } } }
  ns.SetHold("20", true) assert(Stages(ns):find("5 Broken Tooth: In your bags", 1, true), Stages(ns))
  OpenAH() ns.StartSale("10") ns.CancelSale() Eq(#ns.Queue(), 3)
  ns.SellAll() Eq(ns.sale.key, "10")
  W.Advance(1.2) ns.PostSale() W.Advance(0.15)
  Eq(ns.sale.key, "30") ns.PostSale() W.Advance(0.5) ns.PostSale() Eq(#W.posts, 1, "a fast second click does nothing")
  W.Advance(1) ns.SkipSale() Eq(ns.sale.key, "45")
  W.Advance(1.2) ns.PostSale() W.Advance(1)
  Eq(ns.sale, nil) Eq(ns.run, nil) Eq(#W.posts, 2) Eq(W.posts[2].id, PEARL)
  Eq(ns.InHand("20"), 1) Eq(ns.InHand("30"), 5) Eq(ns.InHand("40"), 5)
end)

Test("the auction house's own Sell page shows what you're listing", function()
  local house = AuctionHouseFrame
  local function OnPage()
    local item = house.ItemSellFrame.item or house.CommoditiesSellFrame.item
    return item and tostring(W.bags[item.slot].id)
  end
  local ns = Tagged({ ORE, 20 }, { SWORD, 1 }, { SWORD, 1 }, { FLASK, 5 })
  W.market = { [ORE] = { { 100 } }, [SWORD] = { { 9000 } }, [FLASK] = { { 5000 } } }
  OpenAH() Eq(OnPage(), nil) ns.SellAll()
  for n = 1, 3 do
    Eq(OnPage(), ns.sale.key, "item " .. n) Eq(house.displayMode, nil, "or your bags stop working in combat")
    for slot, s in pairs(W.bags) do Eq(s.locked, nil, "slot " .. slot) end
    W.Advance(2) assert(ns.SaleSummary().canPost, ns.SaleSummary().warning) ns.PostSale()
    Eq(OnPage(), nil, "on its way") W.Advance(1)
  end
  Eq(#W.posts, 3) Eq(ns.sale, nil) Eq(OnPage(), nil)
  -- one item, closed again
  ns = Tagged({ ORE, 20 }, { SWORD, 1 }) W.market = { [ORE] = { { 100 } }, [SWORD] = { { 9000 } } }
  OpenAH() ns.StartSale("10") Eq(OnPage(), "10") ns.StartSale("20") Eq(OnPage(), "20") ns.CancelSale() Eq(OnPage(), nil)
  -- you moved it to another slot, then took it out of your bags
  ns.StartSale("20") W.bags[7], W.bags[2] = W.bags[2], nil W.Fire("BAG_UPDATE_DELAYED") W.Advance(1)
  Eq(house.ItemSellFrame.item.slot, 7) local sword = W.bags[7]
  W.bags[7] = nil W.Fire("BAG_UPDATE_DELAYED") Eq(OnPage(), nil) W.bags[7] = sword W.Advance(1)
  -- what you put there yourself stays
  ns.StartSale("20") house:SetPostItem({ slot = 1 }) ns.CancelSale() Eq(OnPage(), "10")
  -- a post that never happens
  ns.StartSale("20") W.Advance(2) W.silent = true ns.PostSale() Eq(OnPage(), nil) W.Advance(11) Eq(OnPage(), "20")
  -- closed halfway: it's off the page before the game closes your bags
  CloseAH() Eq(W.leftOnPage, nil) Eq(ns.sale, nil)
  -- another addon's window instead of the game's
  OpenAH() house:Hide() ns.StartSale("10") Eq(OnPage(), nil) Eq(ns.sale.key, "10") ns.CancelSale()
  AuctionHouseFrame = nil ns.StartSale("10") Eq(ns.sale.key, "10") ns.CancelSale() AuctionHouseFrame = house
end)

Test("holding the last queued item back mid-run ends the run", function()
  local ns = Tagged({ ORE, 20 })
  OpenAH() ns.SellAll() ns.SetHold("10", true) ns.SkipSale()
  Eq(ns.sale, nil) Eq(ns.run, nil) Eq(Stages(ns), "20 Copper Ore: On hold (tick to sell)")
end)

Test("three of one gear item go up as three auctions", function()
  local ns = Tagged({ SWORD, 1 }, { SWORD, 1 }, { SWORD, 1 })
  W.market[SWORD] = { { 10000 } }
  OpenAH() ns.StartSale("20") W.Advance(1) Eq(ns.sale.qty, 3) ns.PostSale() W.Advance(1)
  Eq(#ns.db.auctions, 3) Eq(ns.sale, nil) Eq(ns.InHand("20"), 0)
end)

Test("a stored price shows at once, and a late answer can't slip under a click", function()
  local ns = Tagged({ SWORD, 1 })
  local age = 0
  Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function() return 10000 end,
    GetAuctionAgeByItemLink = function() return age end } } }
  local function Line()
    ns.Refresh()
    for i = #W.texts, 1, -1 do -- newest first: earlier tests left windows behind
      local text = tostring(W.texts[i].text)
      if text:find("^Last price") or text:find("^Lowest now") then return text end
    end
  end
  OpenAH() W.market[SWORD] = { { 8000 } }
  ns.StartSale("20") Eq(ns.sale.state, "ready") Eq(ns.sale.unit, 9500) assert(ns.SaleSummary().canPost, "no waiting")
  assert(Line():find("Auctionator, today", 1, true), Line())
  W.Advance(0.5) Eq(ns.sale.unit, 7600) assert(not ns.SaleSummary().canPost, "a pause after a change")
  assert(Line():find("^Lowest now") and Line():find("Your price: "), Line())
  W.Advance(1.2) assert(ns.SaleSummary().canPost) ns.CancelSale()
  -- your own price stays. so does one that needs a second click
  ns.StartSale("20") ns.EditSale("unit", 9000) W.Advance(2) Eq(ns.sale.unit, 9000) Eq(ns.sale.lowest, 8000)
  ns.CancelSale()
  -- what you saw in the last hour beats the scan
  W.warn, W.market[SWORD] = true, { { 7000 } } ns.StartSale("20") Eq(ns.sale.unit, 7600)
  assert(Line():find("your last search", 1, true), Line()) ns.PostSale() Eq(ns.sale.state, "confirm") W.Advance(2)
  Eq(ns.sale.unit, 7600) ns.PostSale() W.Advance(1) Eq(W.posts[1].unit, 7600)
  Eq(ns.PriceNow(W.Link(SWORD)), 7000) W.Advance(3600) Eq(ns.PriceNow(W.Link(SWORD)), 10000)
  -- an old scan loses to Blizzard's newer data, and Post waits while the game is busy
  ns = Tagged({ SWORD, 1 }) age = 5 OpenAH()
  Feed({ ["20"] = "6000,3,1,600" }, {}, W.now - 1800)
  W.warn, W.throttled = nil, true ns.StartSale("20") Eq(ns.sale.unit, 5700)
  assert(not ns.SaleSummary().canPost and ns.SaleSummary().warning)
  W.throttled = nil W.Fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY") assert(ns.SaleSummary().canPost)
  Auctionator, SweatyGuildAccountantFeed = W.auctionator, nil
end)

Test("warns before you post at a price that shot up", function()
  local ns = Tagged({ SWORD, 1 })
  local price = 3000
  Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function() return price end,
    GetAuctionAgeByItemLink = function() return 0 end } } }
  Eq(ns.Worth(W.Link(SWORD)).normal, 3000)
  OpenAH() W.market[SWORD] = { { 90000 } } price = 90000 -- scanned again since, so the stored price is high too
  ns.ShowTab("sell") ns.StartSale("20") W.Advance(2)
  local s = ns.SaleSummary()
  assert(s.spike and s.canPost and Plain(s.warning):find("28 times the normal price of 30s"), s.warning)
  ns.EditSale("unit", 8000) Eq(ns.SaleSummary().spike, false) ns.CancelSale()
  Auctionator = W.auctionator
end)

Test("stages follow an item to paid", function()
  local ns = Tagged({ ORE, 20 })
  W.market[ORE] = { { 100 } }
  OpenAH() ns.StartSale("10") W.Advance(1) ns.PostSale() W.Advance(120)
  W.owned[1].quantity = 12 OpenAH() Eq(Stages(ns), "20 Copper Ore: Listed (8 sold)")
  W.owned[1].status = 1 OpenAH() Eq(Stages(ns), "20 Copper Ore: Sold (gold on the way)")
  Eq(ns.OwedToGuild(), 0, "stages never touch the books")
  W.SaleMail("Copper Ore", 20, 1900, 95, 200) Mail() Eq(Stages(ns), "20 Copper Ore: Sold (owed to guild)")
  ns.RecordPayment(1805) Eq(Stages(ns), "20 Copper Ore: Sold (guild paid)")
  W.Advance(8 * 86400) Eq(Stages(ns), "")
end)

Test("expired auctions send you to the mail", function()
  local ns = Tagged({ ORE, 20 })
  W.market[ORE] = { { 100 } }
  OpenAH() ns.StartSale("10") W.Advance(1) ns.PostSale() W.Advance(120)
  W.owned = {} OpenAH() Eq(Stages(ns), "20 Copper Ore: Likely sold (check your mail)")
  W.Advance(90000) W.BackMail("expired", "Copper Ore", 20) Mail()
  Eq(Stages(ns), "20 Copper Ore: Not in bags (check mail)")
  W.bags[1] = { id = ORE, qty = 20 } Eq(Stages(ns), "20 Copper Ore: In your bags")
end)

Test("a pending sale mail marks the auction sold", function()
  local ns = Tagged({ ORE, 20 })
  PostOre(20, 100) W.PendingMail("Copper Ore", 2000, 100, 200) Mail()
  Eq(Stages(ns), "20 Copper Ore: Sold (gold on the way)")
end)

Test("cancel: stays on the list, ready to sell again, and books the lost deposit", function()
  local ns = Tagged({ ORE, 20 })
  W.market[ORE] = { { 100 } }
  OpenAH() ns.StartSale("10") W.Advance(1) ns.PostSale() W.Advance(120)
  ns.CancelAuction(ns.SellList()[1]) assert(Plain(W.popup.text):find("lose the 2s 0c deposit"))
  Eq(#W.owned, 1, "asks first")
  W.Accept() W.Advance(1) Eq(#W.owned, 0) Eq(Stages(ns), "20 Copper Ore: 2 of 3, Get from mail")
  W.BackMail("cancelled", "Copper Ore", 20) Mail() W.bags[1] = { id = ORE, qty = 20 }
  Eq(Stages(ns), "20 Copper Ore: 3 of 3, Ready to post") Eq(#ns.Queue(), 1) Eq(ns.OwedToGuild(), -200)
  ns.SetHold("10", true) Eq(Stages(ns), "20 Copper Ore: On hold (tick to sell)") Eq(#ns.Queue(), 0)
  W.popup = nil ns.Untrack(ns.SellList()[1]) Eq(W.popup, nil) Eq(ns.InHand("10"), 0)
end)

Test("selling times are recorded", function()
  local ns = Tagged({ ORE, 20 }) Deposits(1)
  PostOre(20, 100) W.Advance(4 * 3600) W.SaleMail("Copper Ore", 20, 2000, 100, 20) Mail() -- sold after 3 hours
  C_AuctionHouse.PostCommodity({ slot = 1 }, 3, 20, 100) W.Advance(24 * 3600 + 60)
  W.BackMail("expired", "Copper Ore", 20) Mail()
  C_AuctionHouse.PostCommodity({ slot = 1 }, 3, 20, 100) W.Advance(3600) W.BackMail("cancelled", "Copper Ore", 20)
  Mail()
  Eq(#ns.MyMarket().outcomes, 3) Eq(ns.MyMarket().outcomes[1].house, "Orgrimmar") Eq(ns.MyMarket().outcomes[2].hours, 24)
  assert(math.abs(ns.MyMarket().outcomes[1].took - 3 * 3600) < 60)
  local function Within(h) return table.concat({ ns.SoldWithin("10", h) }, "/") end
  Eq(Within(2), "0/2") Eq(Within(8), "1/2") Eq(Within(24), "1/2", "a cancelled one says nothing past an hour")
end)

Test("cancel refuses when someone has bid", function()
  local ns = Tagged({ ORE, 20 })
  W.takeFromBags = true PostOre(20, 100) OpenAH() W.bidCost = 50
  ns.CancelAuction(ns.SellList()[1]) Eq(W.popup, nil)
end)

Test("vendor this: sells the tagged amount only, buyback undoes it", function()
  local ns = Tagged({ ORE, 20 }, { ORE, 20 })
  ns.Untag("10", 15) -- 25 the guild's, 15 my own
  ns.VendorThis(ns.SellList()[1]) Eq(W.popup, nil, "needs a merchant")
  W.Fire("MERCHANT_SHOW") ns.VendorThis(ns.SellList()[1]) Eq(ns.InHand("10"), 25, "asks first")
  local before = W.money W.Accept() W.Advance(6)
  Eq(ns.BagCounts()["10"], 15) Eq(ns.InHand("10"), 0) Eq(ns.OwedToGuild(), 125) Eq(W.money - before, 125)
  BuybackItem(1) W.Advance(1) Eq(ns.InHand("10"), 20) Eq(ns.OwedToGuild(), 25)
  BuybackItem(1) W.Advance(1) Eq(ns.OwedToGuild(), 0) Eq(ns.InHand("10"), 25)
end)

local MAUL, AXE = 50, 60
-- all of it from the guild bank, and gone from the page once it's sold
local function Junk()
  W.items[MAUL], W.items[AXE] = { "Bulky Maul", 0, 0, 1, 4000, 2, 5 }, { "Balanced War Axe", 0, 0, 1, 3000, 2, 1 }
  return Tagged({ MAUL, 1 }, { AXE, 1 })
end
local function Sold(ns, id) return ns.InHand(tostring(id)) == 0 and ns.VendoredSinceLogin(tostring(id)) == 1 end

Test("junk another addon sells when the vendor opens, the first one before we hear about it", function()
  W.frames, W.texts = {}, {}
  local ns = Junk()
  C_Container.UseContainerItem(0, 1) W.Fire("MERCHANT_SHOW") W.Advance(0.15) C_Container.UseContainerItem(0, 2) W.Advance(6)
  assert(Sold(ns, MAUL)) assert(Sold(ns, AXE)) Eq(ns.OwedToGuild(), 7000)
  for _, f in ipairs(W.frames) do assert(not (f.cells and Visible(f)), "the window stays closed") end
  -- looking again books nothing twice, and buying one back undoes just that one
  W.Fire("MERCHANT_CLOSED") W.Fire("MERCHANT_SHOW") W.Advance(6) ns = Load(ns.db)
  W.Fire("MERCHANT_SHOW") W.Advance(6) Eq(ns.OwedToGuild(), 7000)
  BuybackItem(1) W.Advance(6) Eq(ns.InHand("50"), 1) Eq(ns.OwedToGuild(), 3000)
  -- one stack is the guild's, the other one mine
  ns = Tagged({ JUNK, 5 }, { JUNK, 5 }) ns.Untag("40", 5)
  C_Container.UseContainerItem(0, 1) W.Fire("MERCHANT_SHOW") W.Advance(0.15) C_Container.UseContainerItem(0, 2) W.Advance(6)
  Eq(ns.InHand("40"), 0) Eq(ns.OwedToGuild(), 15)
end)

Test("the game's sell junk button counts too", function()
  local ns = Junk() W.bags[3] = { id = JUNK, qty = 5 }
  W.Fire("MERCHANT_SHOW") C_MerchantFrame.SellAllJunkItems() W.Advance(6)
  assert(Sold(ns, MAUL)) assert(Sold(ns, AXE)) Eq(ns.OwedToGuild(), 7000, "the teeth were my own")
end)

Test("a sale we missed is booked at the next vendor, from the buyback list", function()
  local ns = Junk()
  C_Container.UseContainerItem(0, 1) W.Advance(1) Eq(ns.InHand("50"), 1)
  assert(Stages(ns):find("Not in bags"), Stages(ns))
  ns = Load(ns.db) W.Fire("PLAYER_ENTERING_WORLD", false, true) W.Fire("MERCHANT_SHOW")
  assert(Sold(ns, MAUL)) Eq(ns.OwedToGuild(), 4000) assert(not Stages(ns):find("Not in bags"))
  assert(W.prints[#W.prints]:find("Vendored 1 x .*Bulky Maul"))
end)

Test("the buyback list only counts for what's really gone, once", function()
  -- the same thing vendored before you logged in doesn't hide a new sale
  local ns = Tagged({ ORE, 20 }, { ORE, 20 })
  ns.Vendored("10", 20) W.bags[1] = nil W.now = W.now + 60 W.Fire("PLAYER_ENTERING_WORLD", true, false)
  Eq(ns.VendoredSinceLogin("10"), 0) Eq(ns.InHand("10"), 20)
  -- my own ore in the list, the guild's still in the bags
  table.insert(W.buyback, { id = ORE, qty = 20 }) W.Fire("MERCHANT_SHOW") Eq(ns.InHand("10"), 20)
  -- one booked, one in the mail
  C_Container.UseContainerItem(0, 2) W.Advance(6) Eq(ns.InHand("10"), 0) Eq(ns.OwedToGuild(), 200)
  W.buyback = { W.buyback[2] } W.bags[1] = { id = ORE, qty = 20 } ns.TagFromBags(W.Link(ORE)) W.bags[1] = nil
  W.Fire("MERCHANT_SHOW") Eq(ns.InHand("10"), 20) Eq(ns.OwedToGuild(), 200)
end)

Test("buying your own back from a vendor leaves last week's guild sale in the books", function()
  local ns = Tagged({ ORE, 20 })
  W.Fire("MERCHANT_SHOW") ns.VendorThis(ns.SellList()[1]) W.Accept() W.Advance(6) W.Fire("MERCHANT_CLOSED")
  Eq(ns.OwedToGuild(), 100) ns.RecordPayment(100)
  local rows = #ns.db.journal
  -- a week later the buyback list is empty again. you sell 20 of your own, and take them back
  W.Advance(7 * 86400) W.buyback = {} W.Fire("PLAYER_ENTERING_WORLD", true, false)
  W.bags = { { id = ORE, qty = 20 } } W.Fire("BAG_UPDATE_DELAYED") W.Advance(1)
  W.Fire("MERCHANT_SHOW") C_Container.UseContainerItem(0, 1) W.Advance(6) Eq(ns.OwedToGuild(), 0) Eq(#W.buyback, 1)
  BuybackItem(1) W.Advance(6) Eq(ns.OwedToGuild(), 0) Eq(#ns.db.journal, rows) Eq(ns.InHand("10"), 0)
end)

Test("grab 'n sell: all ten stacks get on Selling, also when the bank is slow", function()
  for _, sellAll in ipairs({ false, true }) do
    local ns = Reset()
    ns.Guild().autoTag = sellAll
    for i = 1, 10 do W.bank[i] = { id = ORE, qty = 20 } end
    OpenBank()
    local take = AutoStoreGuildBankItem
    AutoStoreGuildBankItem = function(tab, slot) C_Timer.After(0.25, function() take(tab, slot) end) end
    ns.TakeToSell({ key = "10", link = W.Link(ORE) }, true) W.Advance(30)
    AutoStoreGuildBankItem = take
    Eq(ns.InHand("10"), 200) Eq((ns.Guild().withdrawn[ns.Me()] or {})["10"], nil)
    for _, line in ipairs(W.prints) do assert(not line:find("didn't leave the bank"), line) end
    -- one that really stays in the bank still says so, once
    W.bank[1] = { id = SWORD, qty = 1 } W.Advance(1)
    AutoStoreGuildBankItem = function() end
    ns.TakeToSell({ key = "20", link = W.Link(SWORD) }) W.Advance(8)
    AutoStoreGuildBankItem = take
    assert(W.prints[#W.prints]:find("didn't leave the bank"), W.prints[#W.prints]) Eq(ns.InHand("20"), 0)
  end
end)

Test("/sweaty paid takes a typo back with a minus", function()
  local ns = Tagged({ ORE, 20 }) PostOre(20, 10000) W.SaleMail("Copper Ore", 20, 200000, 10000, 200) Mail()
  Eq(ns.OwedToGuild(), 190000)
  SlashCmdList.SWEATYGUILDACCOUNTANT("paid 125") Eq(ns.OwedToGuild(), 190000 - 1250000)
  SlashCmdList.SWEATYGUILDACCOUNTANT("paid -112.5") Eq(ns.OwedToGuild(), 190000 - 125000)
  local row = ns.db.journal[#ns.db.journal] Eq(row.type, "Paid to you") Eq(row.paid, -1125000)
  local rows = #ns.db.journal
  SlashCmdList.SWEATYGUILDACCOUNTANT("paid 0") SlashCmdList.SWEATYGUILDACCOUNTANT("paid lots") Eq(#ns.db.journal, rows)
end)

Test("a merchant that refuses books nothing", function()
  local ns = Tagged({ ORE, 20 })
  W.Fire("MERCHANT_SHOW") W.merchantRefuses = true ns.VendorThis(ns.SellList()[1]) W.Accept() W.Advance(6)
  Eq(ns.InHand("10"), 20) Eq(ns.OwedToGuild(), 0) assert(W.prints[#W.prints]:find("didn't sell"))
end)

Test("right-clicking stacks at a merchant: your own units go first", function()
  local ns = Tagged({ ORE, 20 }, { ORE, 20 }, { ORE, 20 })
  ns.Untag("10", 30) -- 30 the guild's, 30 my own
  W.Fire("MERCHANT_SHOW") C_Container.UseContainerItem(0, 1) W.Advance(1)
  Eq(ns.InHand("10"), 30)
  C_Container.UseContainerItem(0, 2) C_Container.UseContainerItem(0, 3) W.Advance(6)
  Eq(ns.InHand("10"), 0) Eq(ns.OwedToGuild(), 150)
end)

Test("the sell tab draws with every stage and an open panel", function()
  local ns = Tagged({ ORE, 20 }, { SWORD, 1 }, { FLASK, 5 })
  W.market = { [ORE] = { { 100 } }, [SWORD] = { { 9000 } }, [FLASK] = { { 5000 } } }
  OpenAH() ns.SellAll() W.Advance(1.5) ns.Refresh()
  Eq(SweatyGuildAccountantPrice.copper, 95)
  SweatyGuildAccountantPrice.copper = 80 SweatyGuildAccountantPrice.changed() Eq(ns.sale.unit, 80)
  local click
  for _, f in ipairs(W.frames) do if f:GetText() == "Post" then click = f end end
  click:Click() W.Advance(2)
  Eq(W.posts[1].unit, 80) Eq(SweatyGuildAccountantPrice.copper, 8550)
  for _, f in ipairs(W.frames) do if f.scripts.OnEnter then f.scripts.OnEnter(f) end end
  ns.db.settings.undercut = 10 SlashCmdList.SWEATYGUILDACCOUNTANT("undercut 7%") Eq(ns.db.settings.undercut, 7)
end)

Test("sold items are under Sold, and are pending in the ledger until the gold arrives", function()
  W.frames, W.texts = {}, {}
  local ns = Tagged({ ORE, 20 }, { SWORD, 1 })
  W.market[SWORD] = { { 9000 } }
  OpenAH() ns.StartSale("20") W.Advance(1) ns.PostSale() W.Advance(1)
  local unit = ns.db.auctions[1].unit
  W.PendingMail(W.items[SWORD][1], unit, math.floor(unit * 0.05), 50) Mail() ns.ShowTab("sell")
  local seen = {}
  for _, t in ipairs(W.texts) do if t.shown then seen[Plain(tostring(t:GetText()))] = true end end
  assert(seen["Nothing listed"]
    and seen["|cff66ff661 sold|r, " .. ns.Money(math.floor(unit * 0.95)) .. " on the way by mail"],
    "the gold you wait for")
  assert(RowOf("Copper Ore")) Eq(RowOf("Sword of Testing"), nil) Pick("Sold 1") assert(RowOf("Sword of Testing"))
  Eq(RowOf("Copper Ore"), nil)
  local function Pending(side) return (ns.OpenAuctions(side, ns.GuildKey())) end
  Eq(#Pending("guild"), 1) Eq(#Pending("personal"), 0) Eq(Pending("guild")[1].gross, unit)
  Eq(ns.OwedToGuild(), 0, "pending gold doesn't count")
  ns.ShowTab("ledger")
  local found
  for _, f in ipairs(W.frames) do if f.shown and f.item and f.item.row and f.item.row.pending then found = f end end
  assert(InCell(found, 1):find("Pending")) found.scripts.OnEnter(found)
  W.SaleMail(W.items[SWORD][1], 1, unit, math.floor(unit * 0.05), 50) Mail()
  Eq(#Pending("guild"), 0) Eq(ns.OwedToGuild(), unit - math.floor(unit * 0.05), "booked once")
end)

Test("listings get a ledger row that costs nothing", function()
  local ns = Tagged({ ORE, 20 })
  local function Listed()
    local t = {}
    for _, r in ipairs(ns.db.journal) do
      if r.type == "Listed" then
        t[#t + 1] = r.side .. " " .. r.qty .. " at " .. r.unit .. " dep " .. r.deposit .. " " .. r.hours .. "h"
      end
    end
    return table.concat(t, "; ")
  end
  PostOre(30, 100) Eq(Listed(), "guild 20 at 100 dep 200 8h; personal 10 at 100 dep 100 8h")
  Eq(ns.OwedToGuild(), 0) Eq(ns.Totals("personal").net, 0)
  W.Advance(60) PostOre(5, 90) -- cheaper, so it becomes the guild's
  Eq(Listed(), "guild 15 at 100 dep 150 8h; personal 15 at 100 dep 150 8h; guild 5 at 90 dep 50 8h")
  ns.ShowTab("ledger")
  for _, f in ipairs(W.frames) do if f.shown and f.item and f.item.row then f.scripts.OnEnter(f) end end
  ns.BuildExport()
end)

Test("auctions we didn't see going up are found in the game's own list", function()
  local ns = Tagged({ SWORD, 1 }, { ORE, 20 })
  local id = 900000
  local function Up(item, qty, price, more) -- posted unseen
    id = id + 1
    local info = { auctionID = id, itemKey = { itemID = item }, itemLink = W.Link(item), status = 0, quantity = qty,
      buyoutAmount = price, timeLeftSeconds = 86000 }
    for k, v in pairs(more or {}) do info[k] = v end
    table.insert(W.owned, info)
    return id
  end
  local function Rows()
    local t = {}
    for _, r in ipairs(ns.db.journal) do
      if r.type == "Listed" then t[#t + 1] = r.side .. " " .. r.qty .. " " .. r.name .. " " .. r.hours .. "h" end
    end
    table.sort(t) return table.concat(t, "; ")
  end
  local sword = W.items[SWORD][1]
  W.Advance(500) W.bags = { [2] = W.bags[2] } Up(SWORD, 1, 9000) Up(FLASK, 5, 200)
  OpenAH() Eq(Rows(), "", "gives a normal post time to be booked") W.Advance(6)
  Eq(Rows(), "guild 1 " .. sword .. " 24h; personal 5 " .. W.items[FLASK][1] .. " 24h") Eq(ns.InHand("20"), 0)
  Eq(ns.InHand("10"), 20)
  OpenAH() W.Advance(6) Eq(#ns.db.auctions, 2, "only once") Eq(ns.OwedToGuild(), 0)
  W.SaleMail(sword, 1, 9000, 450, 123) Mail()
  Eq(ns.OwedToGuild(), 8550, "an estimated deposit is never booked on a sale")
  OpenAH() W.Advance(6) Eq(#ns.db.auctions, 1, "still in the list after the gold came: not added again")
  -- tagged after it went up, or still in your bags: your own
  Up(ORE, 20, 100, { timeLeftSeconds = 3600 }) OpenAH() W.Advance(6) Eq(ns.InHand("10"), 20)

  -- an item that came back before may be in the mail, so ask
  ns = Tagged({ SWORD, 1 }) W.Advance(500) W.bags = {} ns.Guild().lots[1].tries = 1
  local a = Up(SWORD, 1, 9000) OpenAH() W.Advance(6)
  Eq(Stages(ns), "1 " .. sword .. ": Listed (whose is it?); 1 " .. sword .. ": Not in bags (check mail)")
  Eq(Rows(), "personal 1 " .. sword .. " 24h")
  ns.Refresh() ns.SettleOwner(ns.SellList()[1], true) Eq(Rows(), "guild 1 " .. sword .. " 24h") Eq(ns.InHand("20"), 0)
  Eq(ns.SellList()[1].text, "Listed") Eq(ns.SellList()[1].left, "24h")
  W.SaleMail(sword, 1, 9000, 450, 0) Mail() Eq(ns.OwedToGuild(), 8550)

  -- sold before we ever saw the auction
  ns = Tagged({ SWORD, 1 }) W.Advance(5000) W.bags = {}
  W.SaleMail(sword, 1, 9000, 450, 0) Mail() Eq(ns.OwedToGuild(), 0)
  Eq(ns.SellList()[1].text, "Sold (whose was it?)") ns.SettleOwner(ns.SellList()[1], true)
  Eq(ns.OwedToGuild(), 8550) Eq(ns.Totals("personal").net, 0) Eq(ns.InHand("20"), 0)
end)

Test("the report ends with what's still listed, apart from the profit", function()
  local ns = Tagged({ ORE, 20 }, { SWORD, 1 })
  PostOre(20, 100) ns.db.auctions[1].soldSoon = 5
  C_AuctionHouse.PostItem({ slot = 2 }, 2, 1, nil, 10000) W.Advance(1)
  for _, a in ipairs(ns.db.auctions) do a.neutral = false end -- 5% cut
  local text = ns.DiscordReport("week")
  assert(text:find("nothing sold. sweating.", 1, true) and text:find("IN TRANSIT %(AH%)\nQTY ITEM +AMOUNT\n  1 Sword")
    and text:find("\n 15 Copper Ore +14s 25c") and text:find("\n  1 Sword of Testing +95s"), text)
  assert(text:find("\nif it all sells +1g 9s 25c\nsold, in the mail +4s 75c\n")
    and text:find("GUILD MADE +0c"), text)
  assert(not ns.DiscordReport("week", "personal"):find("if it all sells"), "guild items stay out of your own report")
  W.Advance(9 * 3600) assert(not ns.DiscordReport("week"):find("if it all sells"), "over, so back in the mail")
  for i = 1, 60 do table.insert(ns.db.auctions, { id = i, char = "Tester", key = "x",
    name = "A very long item name number " .. i, qty = 1, unit = 100, deposit = 0,
    guild = ns.GuildKey(), guildQty = 1, sold = 0, back = 0, refund = 0, t = W.now, ends = W.now + 9999,
      parts = { { lot = 1, left = 1, qty = 1 } } })
    table.insert(ns.db.journal, { type = "Sale", side = "guild", guild = ns.GuildKey(),
      name = "Another long item name " .. i, qty = 1, gross = 100, cut = 5, net = 95, t = W.now,
      donor = "Donor Number " .. i }) end
  for tab = 1, 8 do ns.Guild().bank[tab], ns.Guild().tabs[tab] = { t = 1, items = {} }, "A long tab name " .. tab end
  text = ns.DiscordReport("week") assert(Letters(text) <= 2000, Letters(text))
  assert(text:find("if it all sells +57s") and text:find("A long tab name 8 +0c\nall of it +0c\n"), text)
  assert(text:find("%* Donor Number 1 +95c\n") and text:find("\n    %+ 57 more +54s 15c\n%-"), text)
end)

Test("the report says what the bank is worth, every tab, locked or not", function()
  local ns = Reset() assert(not ns.DiscordReport("week"):find("IN THE GUILD BANK"), "never been there")
  Auctionator = { API = { v1 = { GetAuctionAgeByItemLink = function() return 3 end,
    GetAuctionPriceByItemLink = function(_, link) return link:find("item:10:") and 100 or link:find("item:20:") and 500 or nil end } } }
  W.bank, W.reserve, W.locked = { { id = ORE, qty = 20 }, [50] = { id = SWORD, qty = 1 } }, { { id = FLASK, qty = 5 } }, { [2] = true }
  local worth = "TAB +WORTH\nTab 1 +30s\nReserve +10s\nall of it +40s\n=" -- a vendor pays more for the sword
  OpenBank() local text = ns.DiscordReport("week")
  assert(text:find("IN THE GUILD BANK\n" .. worth) and text:find("GUILD MADE +0c"), text)
  assert(not ns.DiscordReport("week", "personal"):find("IN THE GUILD BANK"))
  CloseBank() W.Advance(26 * 3600) text = ns.DiscordReport("week")
  assert(text:find("IN THE GUILD BANK\n +last seen %a+ %d+, %d+\n" .. worth), text)
  -- after a restart the game has to load the items first
  local info, asked = C_Item.GetItemInfo, {}
  C_Item.GetItemInfo = function(link) asked[ns.ItemKey(link)] = true return info(link) end
  Auctionator = W.auctionator Load(ns.db) W.Fire("PLAYER_LOGIN") C_Item.GetItemInfo = info
  Eq(asked["10"] and asked["20"] and asked["30"], true)
end)

Test("the report's time has its time zone, short, whatever the computer calls it", function()
  local ns, real = Reset(), date
  W.now = math.floor(W.now)
  local function Zone(name, hours)
    date = function(f, t)
      if f == "!*t" then return real("*t", t - (hours or 0) * 3600) end
      return real(f:gsub("%%Z", name), t)
    end
    local text = ns.DiscordReport("week")
    date = real
    for line in text:gmatch("[^\n]+") do assert(#line:gsub("[\128-\191]", "") <= 38, line) end
    return text:match("%d%d:%d%d [AP]M (%S+)\n")
  end
  Eq(Zone("Pacific Standard Time", -8), "PST") Eq(Zone("Pacific Daylight Time", -7), "PDT")
  Eq(Zone("Eastern Daylight Time", -4), "EDT") Eq(Zone("PST", -8), "PST") Eq(Zone("CEST", 2), "CEST")
  Eq(Zone("Central Europe Standard Time", 1), "UTC+1") Eq(Zone("GMT Standard Time"), "UTC")
  Eq(Zone("India Standard Time", 5.5), "UTC+5:30") Eq(Zone("Newfoundland Standard Time", -3.5), "UTC-3:30")
  Eq(Zone("", 10), "UTC+10")
end)

Test("the donor comes from the item's own line in the log, and stays with it", function()
  local ns = Reset()
  local function Line(kind, name, id, qty, hours) return { kind, name, W.Link(id), qty, nil, nil, 0, 0, 0, hours } end
  W.bank = { { id = ORE, qty = 15 }, { id = SWORD, qty = 1 } }
  W.log = { Line("deposit", "Mirelle Dawn", ORE, 15, 5) }
  OpenBank() W.Fire("GUILDBANKLOG_UPDATE")
  -- the withdrawal is in the log before the item is noticed in the bags
  table.insert(W.log, Line("withdraw", "Tester Ashford", ORE, 15, 0)) W.Fire("GUILDBANKLOG_UPDATE")
  Take(ns, ORE) Eq(Lot(ns, 1).donor, "Mirelle Dawn")
  Take(ns, SWORD) Eq(Lot(ns, 2).donor, nil)
  -- a wrong donor gets put right by the log
  ns.SetDonor(Lot(ns, 2), "Tester Ashford") Eq(ns.db.journal[2].donor, "Tester Ashford")
  table.insert(W.log, Line("withdraw", "Tester Ashford", SWORD, 1, 0)) W.Fire("GUILDBANKLOG_UPDATE")
  Eq(Lot(ns, 2).donor, nil) Eq(ns.db.journal[2].donor, nil)
  local rows = ns.SellList() Eq(rows[1].donors[1].name, "Mirelle Dawn") Eq(rows[2].donors[1].name, nil)
  -- it follows the item to the auction house, the sale and the report
  W.bags = { { id = ORE, qty = 15 }, { id = SWORD, qty = 1 } }
  C_AuctionHouse.PostItem({ slot = 2 }, 2, 1, nil, 10000) W.Advance(1) Eq(ns.db.journal[#ns.db.journal].donor, nil)
  SlashCmdList.SWEATYGUILDACCOUNTANT("donor " .. W.Link(SWORD) .. " Aldrun Ash")
  Eq(ns.db.journal[#ns.db.journal].donor, "Aldrun Ash")
  W.Fire("GUILDBANKLOG_UPDATE") Eq(Lot(ns, 2).donor, "Aldrun Ash", "what you say wins")
  W.SaleMail(W.items[SWORD][1], 1, 10000, 500, 50) Mail() Eq(ns.db.journal[#ns.db.journal].donor, "Aldrun Ash")
  assert(ns.DiscordReport("week"):find("Aldrun Ash"))
  ns.ShowTab("sell")
  for _, f in ipairs(W.frames) do if f.shown and f.item and f.item.donors then f.scripts.OnEnter(f) end end
end)

Test("a sold out stack isn't cancelled, and its unopened mail is booked once", function()
  local ns = Tagged({ ORE, 20 })
  PostOre(20, 100) OpenAH() local id = ns.db.auctions[1].id
  W.owned = {} W.Fire("AUCTION_CANCELED", id) Eq(Stages(ns), "20 Copper Ore: Likely sold (check your mail)")
  Eq(ns.OwedToGuild(), 0)
  -- two mails, one of them still loading, neither says how many were sold
  W.SaleMail("Copper Ore", nil, 1400, 70, 140) W.SaleMail("Copper Ore", nil, 600, 30, 60) W.inbox[1].loading = true
  Mail() Eq(ns.Totals("guild", ns.GuildKey()).units, 14) Eq(ns.db.auctions[1].sold, 14)
  W.inbox[1].loading = nil W.Advance(1.5) local t = ns.Totals("guild", ns.GuildKey())
  Eq(t.units, 20) Eq(t.gross, 2000) Eq(t.fees, 0) Eq(ns.OwedToGuild(), 1900) Eq(#ns.db.auctions, 0)
  -- gold taken: the mail stays a while, empty, and may run out sooner
  TakeInboxMoney(1) W.inbox[1].expires = W.now + 3 * 86400 Mail() W.Advance(3) Mail() Eq(ns.OwedToGuild(), 1900)
  ns = Load(ns.db) Mail() Eq(ns.OwedToGuild(), 1900)
  -- taken before the list ever told us: caught as the gold is taken
  W.SaleMail("Copper Ore", 5, 500, 25, 10) TakeInboxMoney(1) table.remove(W.inbox, 1) Mail()
  Eq(ns.Totals("personal").gross, 500)
end)

Test("the ledger shows real items, old rows included", function()
  local ns = Tagged({ ORE, 20 })
  PostOre(20, 100) W.SaleMail("Copper Ore", 20, 2000, 100, 200) Mail() ns.RecordPayment(100)
  for _, r in ipairs(ns.db.journal) do if r.type ~= "Listed" then r.link = nil end end
  ns.ShowTab("ledger")
  local sold, gold = RowOf("Copper Ore"), RowOf("Gold") sold.scripts.OnEnter(sold) gold.scripts.OnEnter(gold)
  assert(InCell(sold, 4):find("^|cnIQ1:|Hitem:10:.-|hCopper Ore|h"), InCell(sold, 4))
  Eq(InCell(gold, 4), "Gold")
  Eq(sold.icon.texture, 134400) assert(gold.icon.texture:find("Coin_01"))
  Eq(ns.RowLink({ key = "20+99" }), W.Link(20), "falls back to the base item")
end)

local function Past(ns, key, result, hours, took, n, neutral)
  for _ = 1, n do
    table.insert(ns.MyMarket().outcomes, { t = W.now, key = key, result = result, hours = hours, took = took * 3600,
      neutral = neutral })
  end
end

Test("listing time follows how fast an item sells", function()
  local function Best(unit, setup)
    local ns = Tagged({ SWORD, 1 })
    Deposits(1) if setup then setup(ns) end
    W.market[SWORD] = { { unit } } OpenAH() ns.StartSale("20") W.Advance(1)
    return ns.sale.duration, ns.sale.why, ns
  end
  local d, why = Best(1500) Eq(d, 3) assert(why:find("guess"))
  d, why = Best(1500, function(ns) Past(ns, "20", "Sold", 24, 1, 6) Past(ns, "20", "Expired", 24, 24, 2) end) Eq(d, 1)
  assert(why:find("about an hour"))
  d, why = Best(1500, function(ns) Past(ns, "20", "Sold", 24, 5, 6) Past(ns, "20", "Expired", 24, 24, 2) end) Eq(d, 2)
  assert(why:find("about 5 hours"))
  d, why = Best(900000, function(ns) Past(ns, "20", "Sold", 24, 1, 6) end) Eq(d, 3) assert(why:find("Small deposit"))
  local _, _, ns = Best(1500)
  ns.EditSale("duration", 1) ns.EditSale("unit", 1400) Eq(ns.sale.duration, 1, "your own pick stays")
  Eq(ns.sale.best, 3)
end)

Test("lost deposits can make a vendor the better choice", function()
  local ns = Tagged({ SWORD, 1 })
  Deposits(1) Past(ns, "20", "Expired", 24, 24, 9) Past(ns, "20", "Sold", 24, 20, 1)
  W.market[SWORD] = { { 1500 } } OpenAH() ns.StartSale("20") W.Advance(1)
  assert(ns.SaleSummary().total > 1000) assert(ns.SaleSummary().warning:find("vendor"))
end)

Test("neutral house: own cut, own history, compared with the faction price", function()
  local ns = Tagged({ SWORD, 1 })
  Deposits(1) W.market[SWORD] = { { 100000 } } OpenAH() ns.StartSale("20") W.Advance(1)
  Eq(ns.sale.neutral, false) Eq(ns.SaleSummary().total, 90250) ns.CancelSale()
  Deposits(5) ns.StartSale("20") W.Advance(1)
  Eq(ns.sale.neutral, true) Eq(ns.SaleSummary().total, 80750)
  assert(ns.SaleSummary().warning:find("at your faction's auction house"))
  W.market[SWORD] = { { 300000 } } ns.StartSale("20") W.Advance(2) Eq(ns.SaleSummary().warning, nil)
  ns.PostSale() W.Advance(1) Eq(ns.db.auctions[1].neutral, true)
  Past(ns, "20", "Sold", 24, 20, 1, true) Eq(ns.SoldWithin("20", 24), 0)
  Deposits(1) W.bags[1] = { id = SWORD, qty = 1 } ns.TagFromBags(W.Link(SWORD))
  W.market[SWORD] = { { 100000 } } ns.StartSale("20") W.Advance(1)
  assert(ns.SaleSummary().warning:find("at the neutral auction house"))
end)

local function Dep(name, id, qty, days, hours, kind)
  return { kind or "deposit", name, W.Link(id), qty, nil, nil, 0, 0, days, hours or 0 }
end

Test("the bank's log is saved once per line, across visits", function()
  local ns = Reset()
  W.bank = { { id = ORE, qty = 20 } }
  local function Visit()
    OpenBank() W.Fire("GUILDBANKLOG_UPDATE") W.Fire("GUILDBANKLOG_UPDATE") CloseBank() return ns.Guild().log[1]
  end
  W.log = { Dep("Mirelle", ORE, 5, 1, 2), Dep("Mirelle", ORE, 5, 1, 2), Dep(nil, SWORD, 1, 0, 3) }
  W.moneyLog = { { "deposit", "Mirelle", 5000, 0, 0, 1, 0 }, { "repair", "Hrothgar", 70, 0, 0, 0, 2 } }
  Eq(#Visit(), 3)
  W.Advance(5 * 3600)
  W.log = { Dep("Mirelle", ORE, 5, 1, 7), Dep("Hrothgar", SWORD, 1, 0, 8), Dep("Hrothgar", SWORD, 1, 0, 1, "withdraw"),
    Dep("Mirelle", ORE, 5, 0, 0) }
  W.moneyLog = { { "repair", "Hrothgar", 70, 0, 0, 0, 7 }, { "withdraw", "Mirelle", 1, 0, 0, 0, 0 } }
  local log = Visit() Eq(#log, 5) Eq(log[3].name, "Hrothgar", "a late name is filled in") Eq(log[4].kind, "withdraw")
  Eq(#ns.Guild().moneyLog, 3) Eq(ns.Guild().tabs[1], "Tab 1")
  W.log = {} Eq(#Visit(), 5, "an empty answer loses nothing")
  local text = table.concat(ns.BuildExport(), "\n")
  assert(text:find("#sheet|Bank items", 1, true))
  assert(text:find("|Hrothgar|Withdrew|Sword of Testing|1|Tab 1", 1, true))
  assert(text:find("|Hrothgar|Repairs|0.0070", 1, true))
end)

Test("the bank's log: 40 deposits in a minute, and only the last 25 lines to see", function()
  local ns = Reset() W.answers = true OpenBank()
  for i = 1, 40 do
    W.log[#W.log + 1] = Dep("Hrothgar", ORE, i, 0) if #W.log > 25 then table.remove(W.log, 1) end
    W.Advance(1.5)
  end
  W.Advance(5) CloseBank() local log = ns.Guild().log[1]
  Eq(#log, 40) for i, line in ipairs(log) do Eq(line.qty, i) end
end)

Test("the bank's log: an answer from hours ago isn't new, and a late one still counts", function()
  local ns = Reset()
  local function Lines() return #(ns.Guild().log and ns.Guild().log[1] or {}) end
  W.log = { Dep("Mirelle", ORE, 5, 0, 1), Dep("Hrothgar", SWORD, 1, 0) }
  OpenBank() W.Fire("GUILDBANKLOG_UPDATE") CloseBank() Eq(Lines(), 2)
  W.Advance(9 * 3600) OpenBank() W.Fire("GUILDBANKLOG_UPDATE") Eq(Lines(), 2, "the old answer again")
  W.log = { Dep("Mirelle", ORE, 5, 0, 10), Dep("Hrothgar", SWORD, 1, 0, 9), Dep("Hrothgar", ORE, 3, 0) }
  CloseBank() W.Fire("GUILDBANKLOG_UPDATE") Eq(Lines(), 3, "it came after you left")
end)

Test("the bank's log: asked for away from the bank too, as long as the game answers", function()
  local ns = Reset() W.Fire("PLAYER_LOGIN") W.Advance(3600)
  Eq(W.asked, 1, "no tabs known yet, only the money, and no answer")
  OpenBank() CloseBank() W.Advance(10) W.asked = 0 W.Advance(3600) Eq(W.asked, 0, "not asked again and again")
  W.answers, W.log = true, { Dep("Mirelle", ORE, 5, 0) }
  ns = Load(ns.db) W.Fire("PLAYER_LOGIN") W.Advance(11) Eq(#ns.Guild().log[1], 1) Eq(ns.AtBank(), false)
  W.log[2] = Dep("Hrothgar", ORE, 3, 0) W.asked = 0 W.Advance(3600) Eq(#ns.Guild().log[1], 2)
  Eq(W.asked, 24, "every five minutes, one tab and the money")
end)

Test("likely donors: several names, the rest unknown", function()
  local ns = Reset()
  W.bank = { { id = ORE, qty = 20 } }
  W.log = { Dep("Mirelle", ORE, 10, 3), Dep("Hrothgar", ORE, 8, 2), Dep("Hrothgar", ORE, 4, 1, 0, "withdraw") }
  OpenBank() W.Fire("GUILDBANKLOG_UPDATE")
  local d = ns.Donors("10", 20)
  Eq(d[1].name .. d[1].qty, "Hrothgar4") Eq(d[2].name .. d[2].qty, "Mirelle10") Eq(d[3].name, nil) Eq(d[3].qty, 6)
  Eq(#ns.Donors("10", 0), 1, "a slot that is still loading")
  Eq(#ns.Donors("10", 3), 1) Eq(ns.MainDonor("10", 14), "Mirelle") Eq(ns.MainDonor("20", 1), nil)
end)

-- who gave what's in the bank, as "Mirelle 10, ? 5", newest first
local function Credit(ns, id, qty)
  local text = {}
  for i, d in ipairs(ns.Donors(tostring(id), qty)) do text[i] = (d.name or "?") .. " " .. d.qty end
  return table.concat(text, ", ")
end

Test("whoever put it in first keeps the credit, for all or a part of it, and more is your own", function()
  local ns = Reset() OpenBank()
  local function Log(...) W.log = { ... } W.Fire("GUILDBANKLOG_UPDATE") end
  local gave, took = Dep("Mirelle", ORE, 20, 2), Dep("Hrothgar", ORE, 20, 1, 0, "withdraw")
  Log(gave, took, Dep("Hrothgar", ORE, 20, 0, 5)) Eq(Credit(ns, ORE, 20), "Mirelle 20")
  ns = Reset() OpenBank() Log(gave, took, Dep("Hrothgar", ORE, 5, 0, 5)) Eq(Credit(ns, ORE, 5), "Mirelle 5")
  ns = Reset() OpenBank() Log(gave, took, Dep("Hrothgar", ORE, 5, 0, 5), Dep("Hrothgar", ORE, 25, 0, 4))
  Eq(Credit(ns, ORE, 30), "Hrothgar 10, Mirelle 20")
  -- out and in again, a few times over
  ns = Reset() OpenBank()
  Log(gave, took, Dep("Hrothgar", ORE, 20, 0, 5), Dep("Aldrun", ORE, 20, 0, 4, "withdraw"),
    Dep("Aldrun", ORE, 20, 0, 3))
  Eq(Credit(ns, ORE, 20), "Mirelle 20")
  -- it was there before the log: nobody knows, but it's not whoever put it back
  ns = Reset() OpenBank() Log(took, Dep("Hrothgar", ORE, 20, 0, 5)) Eq(Credit(ns, ORE, 20), "? 20")
  -- the same item from somebody who never took any is theirs
  ns = Reset() OpenBank() Log(gave, took, Dep("Aldrun", ORE, 20, 0, 5)) Eq(Credit(ns, ORE, 20), "Aldrun 20")
  -- the log's order counts, even when a time is off
  ns = Reset() OpenBank() Log(gave, took, Dep("Hrothgar", ORE, 20, 0, 5)) ns.Guild().log[1][2].t = W.now
  ns.ForgetDonors() Eq(Credit(ns, ORE, 20), "Mirelle 20")
end)

Test("the credit goes along to another tab, and out of a protected one", function()
  for _, late in ipairs({ 0, 5, -5 }) do -- both lines came in at once, or a bit apart
    local ns = Reset() W.reserve = {} W.bank = { { id = ORE, qty = 20 } } OpenBank()
    ns.Guild().tabs = { "Tab 1", "Reserve" } Eq(ns.Guild().protected[2], true)
    ns.Guild().log = {
      { { t = W.now - 60, kind = "deposit", name = "Aldrun", key = "20", qty = 1 },
        { t = W.now, kind = "deposit", name = "Hrothgar", key = "10", qty = 20 } },
      { { t = W.now - 90, kind = "deposit", name = "Mirelle", key = "10", qty = 20 },
        { t = W.now + late, kind = "deposit", name = "Hrothgar", key = "30", qty = 1 },
        { t = W.now + late, kind = "withdraw", name = "Hrothgar", key = "10", qty = 20 } } }
    ns.ForgetDonors() Eq(Credit(ns, ORE, 20), "Mirelle 20", late)
    Eq(Credit(ns, FLASK, 1), "? 1", "what's in a protected tab doesn't count")
    ns.ProtectTab(2, false) Eq(Credit(ns, FLASK, 1), "Hrothgar 1")
  end
  -- hours later it's just somebody who gives some and takes some
  local ns = Reset() W.reserve = {} OpenBank() ns.ProtectTab(2, false)
  ns.Guild().log = { { { t = W.now - 9000, kind = "deposit", name = "Hrothgar", key = "10", qty = 20 } },
    { { t = W.now - 9999, kind = "deposit", name = "Mirelle", key = "10", qty = 20 },
      { t = W.now, kind = "withdraw", name = "Hrothgar", key = "10", qty = 20 } } }
  ns.ForgetDonors() Eq(Credit(ns, ORE, 20), "Hrothgar 20")
  -- moved from tab to tab. both tabs may show that line
  local move = { t = W.now, kind = "move", name = "Hrothgar", key = "10", qty = 15, from = 2, to = 1 }
  ns.Guild().log = { { move }, { { t = W.now - 9999, kind = "deposit", name = "Mirelle", key = "10", qty = 20 },
    move } }
  ns.ForgetDonors() ns.ProtectTab(2, true) Eq(Credit(ns, ORE, 15), "Mirelle 15")
  -- a whole stack moved inside its tab is still whose it was
  ns.Guild().log = { { { t = W.now - 9999, kind = "deposit", name = "Mirelle", key = "10", qty = 20 },
    { t = W.now, kind = "move", name = "Hrothgar", key = "10", qty = 20, from = 1, to = 1 } } }
  ns.ForgetDonors() Eq(Credit(ns, ORE, 20), "Mirelle 20")
end)

Test("what a guild member made is all to their credit, an outsider gets none", function()
  local MAKER = "Player-1-00AB"
  local function Bank(roster)
    local ns = Reset() W.roster = roster W.bank = { { id = SWORD, qty = 1, by = MAKER } }
    W.log = { Dep("Mirelle", SWORD, 1, 0, 5) } OpenBank() W.Fire("GUILDBANKLOG_UPDATE")
    return ns, ns.ScanBank(false, "All")["20"]
  end
  local ns, item = Bank({ { "Aldrun Ash", 60, "MAGE", MAKER } })
  local d = ns.Donors("20", 1, item.made) Eq(#d, 1) Eq(d[1].name, "Aldrun Ash") ns.ShowTab("bank")
  for _, f in ipairs(W.frames) do if f.item and f.item.made and f.shown then f.scripts.OnEnter(f) end end
  Take(ns, SWORD) W.log[2] = Dep("Tester Ashford", SWORD, 1, 0, 0, "withdraw") W.Fire("GUILDBANKLOG_UPDATE")
  Eq(Lot(ns, 1).donor, "Aldrun Ash")
  C_AuctionHouse.PostItem({ slot = 1 }, 2, 1, nil, 10000) W.Advance(1) W.SaleMail(W.items[SWORD][1], 1, 10000, 500, 50)
  Mail() W.roster = {}
  ns.ForgetDonors() ns.ResolveDonors() for _, r in ipairs(ns.db.journal) do Eq(r.donor, "Aldrun Ash", r.type) end
  ns.TellDonor("20", "Hrothgar") ns.ResolveDonors() Eq(Lot(ns, 1).donor, "Hrothgar", "what you say wins")
  -- not in the guild: it's whoever put it in
  ns, item = Bank({ { "Aldrun Ash", 60, "MAGE", "Player-1-00AC" } }) Eq(next(item.made), nil)
  Eq(ns.Donors("20", 1, item.made)[1].name, "Mirelle")
  Take(ns, SWORD) W.log[2] = Dep("Tester Ashford", SWORD, 1, 0, 0, "withdraw") W.Fire("GUILDBANKLOG_UPDATE")
  Eq(Lot(ns, 1).donor, "Mirelle") Eq(Lot(ns, 1).madeBy, nil)
  -- sold before the addon knew about this: put right at the next login
  C_AuctionHouse.PostItem({ slot = 1 }, 2, 1, nil, 10000) W.Advance(1) W.SaleMail(W.items[SWORD][1], 1, 10000, 500, 50)
  Mail() CloseBank()
  W.roster = { { "Aldrun Ash", 60, "MAGE", MAKER } } ns = Load(ns.db) W.Fire("PLAYER_LOGIN") W.Advance(11)
  local last = ns.db.journal[#ns.db.journal] Eq(last.type, "Sale") Eq(last.donor, "Aldrun Ash")
  assert(ns.DiscordReport("week"):find("Aldrun Ash"))
  -- by hand, without selling it
  ns = Bank(W.roster) ns.Guild().autoTag = false AutoStoreGuildBankItem(1, 1) W.Advance(5)
  Eq(ns.db.journal[1].type, "Withdrawn") Eq(ns.db.journal[1].donor, "Aldrun Ash")
end)

Test("a donor you set by hand stays when you put it back and take it out again", function()
  local ns = Reset() W.bank = { { id = SWORD, qty = 1 } } W.log = {}
  local function Log(kind)
    W.log[#W.log + 1] = Dep("Tester Ashford", SWORD, 1, 0, 0, kind) W.Fire("GUILDBANKLOG_UPDATE")
  end
  OpenBank() Take(ns, SWORD) Log("withdraw") Eq(Lot(ns, 1).donor, nil)
  ns.TellDonor("20", "Aldrun Ash") W.Advance(3 * 3600) W.log[1][10] = 3
  W.Deposit(1) W.Advance(2) Log("deposit") Eq(Lot(ns, 1).returned, 1)
  W.Advance(3 * 3600) W.log[1][10], W.log[2][10] = 6, 3
  Take(ns, SWORD) Log("withdraw") Eq(#ns.Guild().lots, 2) Eq(Lot(ns, 2).donor, "Aldrun Ash")
  Eq(Lot(ns, 1).donor, "Aldrun Ash")
end)

-- the batches in hand or sold, as "Hrothgar 5, ? 3"
local function Batches(ns)
  local text = {}
  for i, lot in ipairs(ns.Guild().lots) do text[i] = (lot.donor or "?") .. " " .. lot.taken end
  return table.concat(text, ", ")
end

Test("a stack that several people gave is a batch for each of them, and each gets what theirs made", function()
  local ns
  local function Start(one)
    ns = Reset()
    W.bank = { { id = ORE, qty = 20 } }
    W.log = { Dep("Mirelle", ORE, one and 20 or 12, 0, 5), not one and Dep("Hrothgar", ORE, 5, 0, 4) or nil }
    OpenBank() W.Fire("GUILDBANKLOG_UPDATE") Take(ns, ORE)
  end
  local function LogsIt()
    table.insert(W.log, Dep("Tester Ashford", ORE, 20, 0, 0, "withdraw")) W.Fire("GUILDBANKLOG_UPDATE")
  end
  Start() Eq(Batches(ns), "Mirelle 20", "a guess until the log has your withdrawal")
  -- what went in last leaves first, and 3 were there before the log
  LogsIt() Eq(Batches(ns), "Hrothgar 5, Mirelle 12, ? 3") Eq(ns.InHand("10"), 20)
  local rows = {}
  for i, r in ipairs(ns.db.journal) do rows[i] = r.type .. " " .. r.qty .. " " .. (r.donor or "?") .. " " .. r.lot end
  Eq(table.concat(rows, ", "), "Taken 5 Hrothgar 1, Taken 12 Mirelle 2, Taken 3 ? 3")
  Eq(#ns.SellList(), 1, "still one line on To sell") Eq(ns.SellList()[1].qty, 20)
  -- one auction, three sales
  W.bags = { { id = ORE, qty = 20 } } PostOre(20, 100)
  W.SaleMail("Copper Ore", 20, 2000, 100, 200) Mail() Eq(ns.OwedToGuild(), 1900)
  local text = ns.DiscordReport("today")
  assert(text:find("BIG UPS TO\n%* Mirelle +11s 40c\n%* Hrothgar +4s 75c\n%* no idea who +2s 85c\n%-"), text)
  -- looking at the log again leaves them as they are
  ns.ForgetDonors() ns.ResolveDonors() Eq(Batches(ns), "Hrothgar 5, Mirelle 12, ? 3") Eq(#ns.db.journal, 7)
  -- sold with a donor: that one stays, whatever you say later
  Eq(ns.TellDonor("10", "Aldrun Ash"), 3) Eq(Batches(ns), "Hrothgar 5, Mirelle 12, Aldrun Ash 3")
  -- already listed when the log gets there: it stays one batch, for whoever gave most of it
  Start() W.bags = { { id = ORE, qty = 20 } } PostOre(20, 100)
  LogsIt() Eq(Batches(ns), "Mirelle 20") Eq(ns.db.journal[1].qty, 20)
  -- what you say wins here too
  Start() ns.TellDonor("10", "Aldrun Ash") LogsIt() Eq(Batches(ns), "Aldrun Ash 20")
  -- one donor: nothing to split
  Start(true) LogsIt() Eq(Batches(ns), "Mirelle 20")
end)

Test("report: what each donor's items made in this period, just the gold", function()
  local ns = Reset() ns.Guild()
  local key = ns.GuildKey()
  local function Row(kind, donor, net, days, name) table.insert(ns.db.journal,
    { type = kind, side = "guild", guild = key, donor = donor, net = net,
    gross = net, qty = 2, name = name or "Copper Ore", t = W.now - days * 86400, fee = kind == "Lost deposit" and -net
      or nil }) end
  Row("Sale", "Mirelle Dawn", 5000, 30) Row("Sale", "Mirelle Dawn", 300, 1) Row("Sale", nil, 700, 1, "Mystery")
  Row("Lost deposit", "Hrothgar", -20, 1)
  local text = ns.DiscordReport("week")
  assert(text:find("BIG UPS TO\n%* no idea who +7s\n%* Mirelle Dawn +3s\n%-") and text:find("GUILD MADE +9s 80c"), text)
  assert(not text:find("Hrothgar"), "only a lost deposit")
  assert(not ns.DiscordReport("week", "personal"):find("BIG UPS"))
  for i = 1, 60 do Row("Sale", "Generous Person " .. i, 100 * i, 1, "Item with a fairly long name " .. i) end
  text = ns.DiscordReport("week") assert(Letters(text) <= 2000, Letters(text)) assert(text:find("%+ %d+ more"))
end)

Test("Blizzard's data: selling speed picks the listing time", function()
  local function Best(row, qty, rows)
    local ns = Tagged({ ORE, qty })
    W.items[ORE][5] = 1 -- a deposit that matters, but not a neutral one
    W.rate = function(_, d, n) return math.max(1, math.floor(n * ({ 1, 4, 12 })[d] / 10)) end
    Feed({ ["10"] = row }) W.market[ORE] = rows or { { 10 } }
    OpenAH() ns.StartSale("10") W.Advance(1) W.items[ORE][5] = 5
    return ns.sale.best, ns.sale.why, ns
  end
  local best, why = Best("20,500,24000,1440", 100) Eq(best, 1) Eq(why, "About 24000 sell per day.")
  best, why = Best("20,500,60,1440", 100) Eq(best, 3) assert(why:find("Consider listing fewer"))
  best, why = Best("20,500,0,1440", 100) Eq(best, 3) assert(why:find("None sold"))
  best, why = Best("20,500,9,60", 100) assert(why:find("guess"), "an hour of watching is too little")
  local _, _, ns = Best("20,500,24000,1440", 100, { { 10, qty = 100000 }, { 30 } })
  Eq(ns.sale.best, 1) ns.EditSale("unit", 25) Eq(ns.sale.best, 3, "a long line of cheaper ones first")
end)

Test("Blizzard's data: compares both houses, and fills in for old scans", function()
  local ns = Tagged({ SWORD, 1 })
  Deposits(1) Feed({ ["20"] = "100000,3,48,1440" }, { ["20"] = "300000,2,30,1440" })
  assert(ns.BetterAtNeutral("20", 1, 1000):find("Neutral"))
  Eq(Plain(ns.MarketLines("20")[1][2]), "10g 0s 0c each, 48 sold per day")
  W.market[SWORD] = { { 100000 } } OpenAH() ns.StartSale("20") W.Advance(1)
  assert(ns.SaleSummary().warning:find("neutral auction house"))
  Feed({ ["20"] = "100000,3,48,1440" }, { ["20"] = "300000,2,0,1440" })
  Eq(ns.BetterAtNeutral("20", 1, 1000), nil, "a high price nobody pays") Eq(ns.SaleSummary().warning, nil)
  Feed({ ["20+3+7"] = "5,1,0,0" }) Eq(ns.Market("20+7+3").price, 5)
  Eq(Plain(ns.MarketLines("20+7+3")[1][2]), "5c each, still counting sales")
  SweatyGuildAccountantFeed.houses[124].t = W.now - 2 * 86400 Eq(ns.Market("20+3+7"), nil, "too old")
end)

Test("settings: keys are masked, saved apart, and never exported", function()
  local ns = Tagged({ ORE, 20 })
  ns.ShowTab("bank") W.OpenPage("Blizzard auction data")
  local boxes = {}
  for i = #W.frames, 1, -1 do
    if W.frames[i].scripts.OnEditFocusGained and #boxes < 2 then table.insert(boxes, 1, W.frames[i]) end
  end
  local function Type(box, text)
    box.scripts.OnEditFocusGained(box) Eq(box.text, "") box.text = text box.scripts.OnEditFocusLost(box)
  end
  Type(boxes[1], " abcdef123456 ") Type(boxes[2], "Secret999xyZ")
  Eq(SweatyGuildAccountantKeys.clientId, "abcdef123456") Eq(boxes[1].text, "a*********56")
  Eq(boxes[2].text, "S*********yZ")
  Type(boxes[2], "") Eq(SweatyGuildAccountantKeys.secret, "Secret999xyZ", "leaving it empty keeps the old one")
  Type(boxes[2], 'bad"key') Eq(SweatyGuildAccountantKeys.secret, "Secret999xyZ")
  boxes[2].scripts.OnEditFocusGained(boxes[2]) boxes[2].text = "Other1234567" boxes[2].scripts.OnEscapePressed(boxes[2])
  boxes[2].scripts.OnEditFocusLost(boxes[2])
  Eq(boxes[2].text, "S*********yZ", "Escape changes nothing")
  local function Leaks(v)
    if type(v) == "table" then for _, x in pairs(v) do if Leaks(x) then return true end end return false end
    return tostring(v):find("Secret999", 1, true) ~= nil
  end
  Eq(Leaks(ns.db) or Leaks(ns.BuildExport()) or Leaks(W.prints), false)
  Eq(ns.HouseNumber("faction"), 124) ns.SetHouse("faction", 123) Eq(ns.HouseNumber("faction"), 123)
end)

Test("settings fit other guilds, regions and factions", function()
  local ns = Reset() W.region, W.faction = 3, "Alliance" W.Fire("PLAYER_LOGIN")
  Eq(SweatyGuildAccountantKeys.region, "eu") Eq(SweatyGuildAccountantKeys.houses, "123 125")
  ns.SetKey("region", "kr") ns.SetHouse("faction", 110) W.region, W.faction = nil, nil ns = Load(ns.db)
  W.Fire("PLAYER_LOGIN") Eq(SweatyGuildAccountantKeys.houses, "110 125")
  Eq(ns.Region(), "kr", "your pick stays") Eq(ns.HouseNumber("faction"), 110) W.OpenPage("Blizzard auction data")
  W.bank, W.reserve = { { id = ORE, qty = 20 } }, { { id = FLASK, qty = 5 } }
  OpenBank() Eq(ns.ScanBank()["30"], nil)
  ns.ShowTab("ledger")
  for _, f in ipairs(W.frames) do
    if f.shown and f.scripts.OnUpdate then for _ = 1, 30 do f.scripts.OnUpdate(f, 0.1) end end
  end
end)

Test("find my auction house, from the game's rules or your pick", function()
  local ns = Reset() W.Fire("PLAYER_LOGIN") Eq(ns.RealmType(), "RP PvP")
  Eq(ns.HouseName(ns.HouseNumber("faction")), "Horde, RP PvP") Eq(ns.HouseName(125), "Neutral, RP PvP")
  W.rules = {} Eq(ns.FindHouses(), "Normal")
  Eq(ns.HouseNumber("faction"), 114) Eq(ns.HouseNumber("neutral"), 117)
  W.rules = { [214] = true } W.faction = "Alliance" Eq(ns.FindHouses(), "RP") Eq(ns.HouseNumber("faction"), 119)
  W.faction = nil
  W.rules = { [10] = true, [213] = true } Eq(ns.FindHouses(), "Hardcore") Eq(ns.HouseNumber("faction"), 115)
  W.rules = nil local rules = Enum.GameRule Enum.GameRule = nil ns = Load(nil) W.Fire("PLAYER_LOGIN")
  Eq(ns.FindHouses(), nil) Eq(ns.HouseNumber("faction"), nil, "no guessing") W.OpenPage("Blizzard auction data")
  Eq(ns.FindHouses("PvP"), "PvP") Eq(ns.HouseNumber("faction"), 113) Eq(ns.HouseNumber("neutral"), 116)
  Enum.GameRule = rules
  Eq(ns.ToolPath("Set up auction data.cmd"),
    [["C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\SweatyGuildAccountant_Data\Tools\Set up auction data.cmd"]])
end)

-- a few days of history at this price
local function History(ns, id, price)
  local days = {}
  for i = 1, 5 do days[math.floor(W.now / 86400) - i] = price end
  ns.MyMarket().prices[tostring(id)] = { link = W.Link(id), days = days }
end

Test("bait: skipped with history, a real drop isn't, and no history says so", function()
  local ns = Tagged({ ORE, 20 }) ns.db.settings.undercut = 0
  History(ns, ORE, 100)
  W.market[ORE] = { { 10, qty = 2 }, { 95, qty = 40 }, { 100, qty = 60 } }
  OpenAH() ns.ShowTab("sell") ns.StartSale("10") W.Advance(2)
  Eq(ns.sale.unit, 95) Eq(ns.sale.bait.unit, 10) Eq(ns.sale.bait.qty, 2) Eq(ns.SaleSummary().low, nil)
  ns.EditSale("unit", 10) ns.PostSale() Eq(#W.posts, 0, "asks first")
  assert(Plain(W.popup.text):find("real price is about 95c"), W.popup.text)
  W.Accept() W.Advance(2) Eq(W.posts[1].unit, 10)
  -- lots of units that low, or a price sliding down: that's the price now
  local function Unit(rows) local at = ns.RealPrice(W.Link(ORE), rows) return at and at.unit end
  Eq(Unit({ { unit = 10, qty = 200 }, { unit = 95, qty = 40 } }), 10)
  Eq(Unit({ { unit = 40, qty = 2 }, { unit = 60, qty = 5 }, { unit = 95, qty = 40 } }), 60)
  Eq(Unit({ { unit = 10, qty = 2, mine = true }, { unit = 95, qty = 40 } }), 10, "your own is never bait")
  Eq(Unit({ { unit = 10, qty = 1 } }), nil, "nothing but bait")
  ns.db.settings.ignoreBait = false Eq(Unit({ { unit = 10, qty = 2 }, { unit = 95, qty = 40 } }), 10)
  -- a real drop goes up without asking, all the way through the queue
  ns = Tagged({ ORE, 20 }) History(ns, ORE, 100) W.market[ORE] = { { 10, qty = 200 }, { 95, qty = 40 } } W.posts = {}
  OpenAH() ns.StartSale("10") W.Advance(2) Eq(ns.sale.bait, nil) ns.PostSale() W.Advance(2) Eq(#W.posts, 1)
  ns = Tagged({ ORE, 20 }) W.market[ORE] = { { 10, qty = 1 }, { 95, qty = 4 } }
  OpenAH() ns.StartSale("10") W.Advance(2) local s = ns.SaleSummary() Eq(ns.sale.bait, "unsure")
  assert(s.warning:find("too little"), s.warning)
end)

Test("undercut: shows who's cheaper, but not your own listings or bait", function()
  local ns = Tagged({ ORE, 20 }) Deposits(1) W.market[ORE] = { { 100, qty = 50 } }
  OpenAH() ns.StartSale("10") W.Advance(1) ns.PostSale() W.Advance(3)
  local function Text() return Stages(ns) end
  W.market[ORE] = { { 95, true, qty = 20 }, { 100, qty = 50 } }
  local function Look() CloseAH() W.Advance(60) OpenAH() W.Advance(5) end
  Look() assert(Text():find("Listed"), Text())
  W.market[ORE] = { { 90, qty = 30 }, { 95, true, qty = 20 }, { 100, qty = 50 } }
  Look() assert(Text():find("Undercut"), Text()) Eq(ns.SellList()[1].cheaper.price, 90)
  assert(Plain(Text()):find("Undercut by 5c (30 cheaper)", 1, true), Plain(Text())) ns.ShowTab("sell")
  History(ns, ORE, 100) W.market[ORE] = { { 5, qty = 1 }, { 95, true, qty = 20 }, { 100, qty = 50 } }
  Look() assert(Plain(Text()):find("Bait? by 90c (1 cheaper)", 1, true), Plain(Text()))
  Eq(ns.SellList()[1].cheaper.bait, true)
  -- a real one above the bait still counts
  W.market[ORE] = { { 5, qty = 1 }, { 80, qty = 10 }, { 95, true, qty = 20 }, { 100, qty = 50 } }
  Look() Eq(ns.SellList()[1].cheaper.price, 80) Eq(ns.SellList()[1].cheaper.bait, nil)
  -- away from the auction house, Blizzard's data and Auctionator's next scan count too
  W.Advance(600)
  Feed({ ["10"] = "80,30,0,60" }, {}, W.now)
  Eq(ns.SellList()[1].cheaper.from, "Blizzard") SweatyGuildAccountantFeed.houses[124]["10"] = "5,1,0,60"
  Eq(ns.SellList()[1].cheaper.bait, true)
  SweatyGuildAccountantFeed = nil W.Advance(60)
  Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function() return 85 end,
    GetAuctionAgeByItemLink = function() return 0 end } } }
  ns.NoteScans() W.Advance(1) Eq(Plain(ns.SellList()[1].text), "Undercut by 10c") Eq(ns.SellList()[1].advice, "Relist")
  Eq(ns.SellList()[1].cheaper.price, 85)
  Eq(ns.SellList()[1].cheaper.from, "Auctionator") Auctionator = W.auctionator
end)

Test("bait: the edges", function()
  local ns = Reset() History(ns, ORE, 100)
  local function Judge(rows)
    local real, bait = ns.RealPrice(W.Link(ORE), rows)
    return real and real.unit, type(bait) == "table" and bait.qty or bait
  end
  local function Check(what, rows, unit, bait)
    local u, b = Judge(rows) Eq(u, unit, what) Eq(b, bait, what .. ", bait")
  end
  Check("nothing listed", {}, nil, nil)
  Check("a few well below the next", { { unit = 70, qty = 2 }, { unit = 100, qty = 40 } }, 100, 2)
  Check("a few just below the next", { { unit = 85, qty = 2 }, { unit = 100, qty = 40 } }, 85, nil)
  Check("more than 5 percent", { { unit = 70, qty = 3 }, { unit = 100, qty = 40 } }, 70, nil)
  Check("cheap, but what it normally goes for", { { unit = 85, qty = 1 }, { unit = 300, qty = 40 } }, 85, nil)
  Check("only one, a bit low", { { unit = 60, qty = 1 } }, 60, nil)
  Check("only one, far too low", { { unit = 49, qty = 1 } }, nil, 1)
  Check("three in a small market", { { unit = 65, qty = 3 }, { unit = 100, qty = 20 } }, 100, 3)
  Check("five in a small market", { { unit = 60, qty = 5 }, { unit = 100, qty = 20 } }, 100, 5)
  Check("six is a real one", { { unit = 60, qty = 6 }, { unit = 100, qty = 20 } }, 60, nil)
  Check("five, but not that cheap", { { unit = 75, qty = 5 }, { unit = 100, qty = 20 } }, 75, nil)
  Check("the price is sliding", { { unit = 62, qty = 3 }, { unit = 65, qty = 4 }, { unit = 100, qty = 40 } }, 62, nil)
  Check("others next to yours count too", { { unit = 60, qty = 4 }, { unit = 100, qty = 12, mine = true, own = 2 } },
    100, 4)
  Check("just under half", { { unit = 49, qty = 1 }, { unit = 110, qty = 40 } }, 110, 1)
  Check("several baits", { { unit = 5, qty = 1 }, { unit = 8, qty = 3 }, { unit = 100, qty = 40 } }, 100, 4)
  Check("a third of what's listed", { { unit = 5, qty = 4 }, { unit = 100, qty = 8 } }, 100, 4)
  Check("more than a third", { { unit = 5, qty = 5 }, { unit = 100, qty = 8 } }, 5, nil)
  Check("five of many", { { unit = 5, qty = 5 }, { unit = 100, qty = 90 } }, 100, 5)
  Check("six is no bait", { { unit = 5, qty = 6 }, { unit = 100, qty = 100 } }, 5, nil)
  Check("one of two", { { unit = 5, qty = 1 }, { unit = 100, qty = 1 } }, 100, 1)
  Check("in any order", { { unit = 100, qty = 40 }, { unit = 5, qty = 1 } }, 100, 1)
  Check("your own is the next one", { { unit = 5, qty = 1 }, { unit = 95, qty = 20, mine = true } }, 95, 1)
  Check("a lot of it and nothing else", { { unit = 5, qty = 200 } }, 5, nil)
  Check("everything got expensive", { { unit = 400, qty = 3 }, { unit = 900, qty = 40 } }, 400, nil)
  ns.MyMarket().prices["10"] = nil
  Check("no history, few listed", { { unit = 5, qty = 1 }, { unit = 100, qty = 8 } }, 5, "unsure")
  Check("no history, enough listed", { { unit = 5, qty = 1 }, { unit = 100, qty = 9 } }, 100, 1)
  Check("no history, no gap", { { unit = 85, qty = 1 }, { unit = 100, qty = 40 } }, 85, nil)
  Check("dreamfoil", { { unit = 2350, qty = 1 }, { unit = 3731, qty = 747 } }, 3731, 1)
  Check("no history, one listing", { { unit = 5, qty = 1 } }, 5, nil)
  -- one day of our own prices is enough once Blizzard's data agrees
  ns.MyMarket().prices["10"] = { link = W.Link(ORE), days = { [math.floor(W.now / 86400) - 1] = 100 } }
  Eq(ns.NormalPrice(W.Link(ORE)), nil)
  Feed({ ["10"] = "90,30,0,60" }, {}, W.now)
  Eq(ns.NormalPrice(W.Link(ORE)), 90) Check("two sources", { { unit = 5, qty = 1 }, { unit = 100, qty = 40 } }, 100, 1)
end)

Test("bait: gear, the queue, and a stored price that is bait", function()
  local ns = Tagged({ SWORD, 1 }, { ORE, 20 }) ns.db.settings.undercut = 0 Deposits(1)
  History(ns, SWORD, 9000) History(ns, ORE, 100)
  W.market = { [SWORD] = { { 1200 }, { 9000 }, { 9500 } }, [ORE] = { { 10, qty = 1 }, { 100, qty = 30 } } }
  OpenAH() ns.ShowTab("sell") ns.SellAll() W.Advance(2)
  local seen = {}
  for _ = 1, 2 do
    seen[ns.sale.key] = ns.sale.unit ns.PostSale() Eq(W.popup, nil, "a real price doesn't ask") W.Advance(3)
  end
  Eq(seen["20"], 9000) Eq(seen["10"], 100) Eq(ns.run, nil) Eq(#W.posts, 2)
  -- the last scan caught the bait and the auction house doesn't answer
  ns = Tagged({ ORE, 20 }) ns.db.settings.undercut = 0 Deposits(1) History(ns, ORE, 100) W.market = {}
  Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function() return 10 end,
    GetAuctionAgeByItemLink = function() return 1 end } } }
  local search = C_AuctionHouse.SendSearchQuery C_AuctionHouse.SendSearchQuery = function() end
  OpenAH() ns.StartSale("10") W.Advance(12) Eq(ns.sale.unit, 10) ns.PostSale() Eq(#W.posts, 0)
  assert(W.popup.text:find("real price"))
  -- changed your mind while it asked: the answer is for the old price
  ns.EditSale("unit", 12) W.Accept() Eq(#W.posts, 0)
  -- switched off, nothing asks
  ns.db.settings.ignoreBait = false ns.PostSale() Eq(#W.posts, 1)
  C_AuctionHouse.SendSearchQuery, Auctionator = search, W.auctionator
end)

Test("undercut: gear and the neutral house", function()
  local ns = Tagged({ SWORD, 1 }) Deposits(5) W.market[SWORD] = { { 9000 } }
  OpenAH() ns.StartSale("20") W.Advance(1) ns.PostSale() W.Advance(3) Eq(ns.db.auctions[1].neutral, true)
  ns.MyMarket().houses = {} W.Advance(60)
  Feed({ ["20"] = "2000,3,0,60" }, { ["20"] = "8800,3,0,60" }, W.now)
  Eq(ns.SellList()[1].cheaper, nil, "the faction house doesn't matter")
  SweatyGuildAccountantFeed.houses[125]["20"] = "8000,3,0,60" Eq(ns.SellList()[1].cheaper.price, 8000)
  SweatyGuildAccountantFeed = nil
  local other = "|Hitem:20::::::::38:1485::1:1:12724:|h[Sword of Testing of the Falcon]|h"
  W.market[SWORD] = { { 3000, false, other }, { 8550, true } } CloseAH() W.Advance(60) OpenAH() W.Advance(4)
  Eq(ns.SellList()[1].cheaper, nil, "another bonus is another item")
  W.market[SWORD] = { { 7000 }, { 8550, true } } CloseAH() W.Advance(60) OpenAH() W.Advance(4)
  Eq(ns.SellList()[1].cheaper.price, 7000)
  W.frames = {} ns.RedrawWindow() ns.ShowTab("sell") Pick("Listed") local said = {} local add = GameTooltip.AddLine
  GameTooltip.AddLine = function(_, l) said[#said + 1] = l end
  for _, f in ipairs(W.frames) do if f.item and f.item.cheaper and f.scripts.OnEnter then f.scripts.OnEnter(f) end end
  GameTooltip.AddLine = add
  assert(Plain(table.concat(said, " ")):find("1 cheaper. Lowest is 70s"), table.concat(said, " "))
end)

-- the newest frame with this text, or its label next to it
local function Named(text)
  for i = #W.frames, 1, -1 do
    local f = W.frames[i]
    if f.text == text and f.scripts.OnClick and Visible(f) then return f end
  end
  error("no button " .. text)
end

-- 17 at 10s, 7 at 29s and 8 at 35s under ours at 47s 49c
local function Cheap(ns)
  W.market[ORE] = { { 1000, qty = 17 }, { 2900, qty = 7 }, { 3500, qty = 8 }, { 4749, true, qty = 17 },
    { 5000, qty = 40 } }
  CloseAH() W.Advance(60) OpenAH() W.Advance(5) ns.ShowTab("sell") Pick("Listed")
end
local function OursAt4749(vendor)
  local ns = Tagged({ ORE, 17 }) ns.db.settings.undercut = 0 Deposits(1) History(ns, ORE, 5000)
  W.market[ORE] = { { 4749, qty = 1 }, { 5000, qty = 40 } }
  OpenAH() ns.StartSale("10") W.Advance(2) ns.PostSale() W.Advance(3) Eq(ns.db.auctions[1].unit, 4749)
  return ns
end
local function RowFrame()
  for i = #W.frames, 1, -1 do local f = W.frames[i] if f.item and f.tint and f.shown then return f end end
end

local function Hover()
  local said, one, two = {}, GameTooltip.AddLine, GameTooltip.AddDoubleLine
  GameTooltip.AddLine = function(_, l) said[#said + 1] = l end
  GameTooltip.AddDoubleLine = function(_, l, r) said[#said + 1] = l .. "=" .. r end
  local row = RowFrame() row.scripts.OnEnter(row) GameTooltip.AddLine, GameTooltip.AddDoubleLine = one, two
  local text = table.concat(said, "\n"):gsub("^|cff%x%x%x%x%x%x", "")
  return Plain(text)
end

Test("undercut: a pile at 10s is real, not bait, and says so in red", function()
  local ns = OursAt4749() W.frames = {} ns.RedrawWindow() Cheap(ns)
  local item = ns.SellList()[1] Eq(Plain(item.text), "Undercut by 37s 49c (32 cheaper)") Eq(item.advice, "Relist")
  Eq(item.cheaper.bait, nil)
  Eq(#item.cheaper.tiers, 3) Eq(item.cheaper.tiers[2].qty, 7) Eq(item.cheaper.tiers[3].unit, 3500)
  local row = RowFrame() Eq(item.cheaper.level, "huge") Eq(row.tint.shown, false, "the color says it")
  assert(Under("Undercut 1")) assert(not Under("Undercut 0"))
  assert(Hover():find("Red: 32 cheaper. Lowest is 10s 0c each. Yours likely won't sell at 47s 49c.", 1, true), Hover())
  assert(Hover():find("17 listed at=10s", 1, true), Hover())
  assert(InCell(row, SELL.Status):find("^|cffff4040") and not InCell(row, SELL.Status):find("cffc7c7cf"), "all red")
  -- one at 10s is probably bait: yellow
  W.market[ORE] = { { 1000, qty = 1 }, { 4749, true, qty = 17 }, { 5000, qty = 40 } }
  CloseAH() W.Advance(60) OpenAH() W.Advance(5) Pick("Listed")
  Eq(Plain(ns.SellList()[1].text), "Bait? by 37s 49c (1 cheaper)") Eq(ns.SellList()[1].advice, "Wait")
  assert(InCell(RowFrame(), SELL.Status):find("^|cffffe066"), "yellow")
  assert(Hover():find("Yellow: 1 cheaper. Lowest is 10s 0c each. Could be bait"), Hover())
  -- a few copper is a normal market: quiet, as long as it should sell
  W.market[ORE] = { { 4740, qty = 10 }, { 4749, true, qty = 17 }, { 5000, qty = 40 } }
  CloseAH() W.Advance(60) OpenAH() W.Advance(5) Pick("Listed")
  Eq(ns.SellList()[1].cheaper.level, "small") Eq(Plain(ns.SellList()[1].text), "Undercut by 9c (10 cheaper)")
  Eq(ns.SellList()[1].advice, "Wait")
  assert(InCell(RowFrame(), SELL.Status):find("^|cff66ff66"))
  assert(Hover():find("Green: 10 cheaper. Lowest is 47s 40c each. Only a little below yours."), Hover())
  Feed({ ["10"] = "4740,67,500,1440" }, {}, W.now - 3600)
  ns.Refresh()
  assert(Hover():find("Green: 10 cheaper. Lowest is 47s 40c each. Yours will likely still sell.", 1, true), Hover())
  SweatyGuildAccountantFeed.houses[124]["10"] = "4740,67,2,1440"
  Eq(ns.SellList()[1].cheaper.level, "real", "a few copper, but it won't sell in time")
  SweatyGuildAccountantFeed = nil
  W.market[ORE] = { { 4200, qty = 10 }, { 4749, true, qty = 17 }, { 5000, qty = 40 } }
  CloseAH() W.Advance(60) OpenAH() W.Advance(5) Pick("Listed") Eq(ns.SellList()[1].cheaper.level, "real")
  assert(InCell(RowFrame(), SELL.Status):find("^|cffff9933"), "orange")
  -- chat says it once, and only for a real one
  local n = 0 for _, p in ipairs(W.prints) do if p:find("Undercut on 1 item") then n = n + 1 end end
  Eq(n, 2, "once, and again after it was fine")
  W.market[ORE] = { { 4749, true, qty = 17 }, { 5000, qty = 40 } }
  CloseAH() W.Advance(60) OpenAH() W.Advance(5) Pick("Listed") Eq(ns.SellList()[1].cheaper, nil)
  Eq(ns.SellList()[1].text, "Listed (cheapest)") Eq(InCell(RowFrame(), SELL.Status), "|cff33ccffListed (cheapest)|r")
end)

Test("matched: whoever lists at your price after you sells first", function()
  local ns = Tagged({ ORE, 20 }) ns.db.settings.undercut = 0 Deposits(1) W.frames = {} ns.RedrawWindow()
  W.market[ORE] = { { 4749, qty = 40 }, { 5000, qty = 40 } }
  OpenAH() ns.StartSale("10") W.Advance(2) ns.PostSale() W.Advance(3) local a = ns.db.auctions[1]
  Eq(a.unit, 4749) Eq(a.older, 40, "all there before you")
  -- the game puts all of them in one row
  local function Look(others, cheaper)
    W.market[ORE] = { { 4749, true, qty = 20 + others, own = 20 }, { 5000, qty = 40 } }
    if cheaper then table.insert(W.market[ORE], 1, { 4700, qty = cheaper }) end
    CloseAH() W.Advance(60) OpenAH() W.Advance(5) ns.ShowTab("sell") Pick("Listed")
    return ns.SellList()[1]
  end
  local function Text() return Plain(ns.SellList()[1].text) end
  Look(40) Eq(Text(), "Listed (cheapest)", "those are older")
  local row = Look(55) Eq(Text(), "Matched (15 sell first)") Eq(row.cheaper, nil) Eq(row.advice, nil)
  assert(Hover():find("15 at your price were listed after yours, so they sell first.", 1, true), Hover())
  Eq(InCell(RowFrame(), SELL.Status), "|cff33ccffMatched (15 sell first)|r", "no alarm")
  assert(Under("Undercut 0") or not Under("Undercut 1")) ns.CheckUndercuts() W.Advance(5)
  for _, p in ipairs(W.prints) do assert(not p:find("Undercut on"), p) end
  assert(W.prints[#W.prints]:find("Nobody is undercutting"), W.prints[#W.prints])
  -- they count in the chance to sell
  Feed({ ["10"] = "4749,95,40,1440" }, {}, W.now - 3600) row = ns.SellList()[1]
  Eq(row.odds.ahead, 15) assert(row.odds.chance < ns.SellChance(a, 0).chance) ns.Refresh()
  assert(Hover():find("Others that sell first=15", 1, true), Hover())
  -- and together with cheaper ones
  row = Look(55, 10) Eq(Text(), "Undercut by 49c (10 cheaper)") Eq(row.cheaper.ahead, 10) Eq(row.odds.ahead, 25)
  -- it stays after a login, and goes once they're gone
  Look(55) ns = Load(ns.db) W.Fire("PLAYER_LOGIN") Eq(Text(), "Matched (15 sell first)")
  Look(38) Eq(Text(), "Listed (cheapest)") Eq(ns.db.auctions[1].older, 38) Look(41) Eq(Text(), "Matched (3 sell first)")
end)

Test("matched: gear, your alts, and what you listed somewhere else", function()
  local ns = Tagged({ SWORD, 1 }) ns.db.settings.undercut = 0 Deposits(1)
  W.market[SWORD] = { { 9000 }, { 9000 }, { 9500 } }
  OpenAH() ns.StartSale("20") W.Advance(2) ns.PostSale() W.Advance(3) local a = ns.db.auctions[1] Eq(a.older, 2)
  local function Look(rows) W.market[SWORD] = rows CloseAH() W.Advance(60) OpenAH() W.Advance(5) return a.newer end
  Eq(Look({ { 9000 }, { 9000, true }, { 9000 } }), nil, "a row for each")
  Eq(Look({ { 9000 }, { 9000, true }, { 9000 }, { 9000 } }), 1)
  Eq(Look({ { 9000, true, qty = 5 } }), 2, "one row for all, and one of those is yours")
  -- an alt's aren't somebody else's
  local alt = CopyTable(a) alt.id, alt.char, alt.older, alt.newer = 7, "Alt", nil, nil
  ns.db.chars.Alt = CopyTable(ns.db.chars.Tester) table.insert(ns.db.auctions, alt)
  Eq(Look({ { 9000, true, qty = 5 } }), 1) table.remove(ns.db.auctions)
  -- not from our panel: the first look counts as what was there before
  a.older, a.newer = nil, nil Eq(Look({ { 9000, true, qty = 4 } }), nil) Eq(Look({ { 9000, true, qty = 6 } }), 2)
  -- it's not up any more
  W.owned, a.newer = {}, nil Eq(Look({ { 9000, qty = 9 } }), nil) Eq(a.ended, "Likely sold")
end)

Test("matched: list it again only when going first is worth the deposit", function()
  local ns = OursAt4749() local a = ns.db.auctions[1] a.deposit = 1700
  W.market[ORE] = { { 4749, true, qty = 217, own = 17 }, { 5000, qty = 40 } } a.older = 0
  CloseAH() W.Advance(60) OpenAH() W.Advance(5) Eq(a.newer, 200)
  local function Row(perDay)
    Feed({ ["10"] = "4749,257," .. perDay .. ",1440" }, {}, W.now - 3600) return ns.SellList()[1]
  end
  Eq(Row(400).advice, nil, "it may still sell") Eq(Row(40).advice, "Relist")
  -- all of it brings 76696. going first makes it 90% instead of 17%
  a.deposit = 100000 Eq(Row(40).advice, "Relist") a.deposit = 10000000 Eq(Row(40).advice, nil, "costs more than it brings")
  a.deposit = 1700 a.ends = W.now + 3600 Eq(Row(40).advice, nil, "nearly over anyway") a.ends = W.now + 86000
  local _, _, advice = ns.ListedAdvice(a) Eq(advice.price, 4749)
  ns.CancelAuction(Row(40)) local text = Plain(W.popup.text)
  assert(text:find("200 at your price sell before yours. List it again and yours goes first.", 1, true), text)
  assert(text:find("Worth it", 1, true) and not text:find("New price"), text)
  assert(not text:find("within the hour")) a.relisted = true ns.CancelAuction(Row(40))
  assert(W.popup.text:find("within the hour"))
  W.items[ORE][5] = 4600 Eq(Row(40).advice, "Cancel and vendor it") W.items[ORE][5] = 5
end)

Test("cancel and relist: three steps, first in line, at the new price", function()
  local ns = OursAt4749() Cheap(ns)
  W.bags[2] = { id = SWORD, qty = 1 } ns.TagFromBags(W.Link(SWORD)) W.market[SWORD] = { { 9000 } }
  local deposit = ns.db.auctions[1].deposit
  local function Row() for _, i in ipairs(ns.SellList()) do if i.key == "10" then return i end end end
  W.popup = nil ns.CancelAuction(Row())
  local text = Plain(W.popup.text) assert(text:find("lose the " .. ns.Money(deposit) .. " deposit", 1, true), text)
  assert(text:find("New price: about 10s 0c each, was 47s 49c", 1, true), text) Eq(#W.owned, 1, "asks first")
  W.popup.accept = nil W.Accept() Eq(Row().text, "1 of 3, Cancelling") W.Advance(1)
  Eq(#W.owned, 0) Eq(Row().text, "2 of 3, Get from mail") Eq(ns.OnHold("10"), false)
  -- opening the mailbox takes it out
  W.BackMail("cancelled", "Copper Ore", 17) Mail() W.Advance(1) Eq(#W.inbox, 0)
  Eq(Row().text, "3 of 3, Ready to post") Eq(ns.Queue()[1], "10") Eq(#ns.Queue(), 2)
  W.market[ORE] = { { 1000, qty = 17 }, { 2900, qty = 7 } }
  ns.SellAll() W.Advance(2) Eq(ns.sale.key, "10") Eq(ns.sale.unit, 1000) ns.PostSale() W.Advance(3)
  Eq(Row().stage, "listed") Eq(ns.Relisting("10"), false)
  Eq(-ns.OwedToGuild(), deposit, "the lost deposit is booked once")
end)

Test("relist: only takes what you relist, and forgets a cancel that never happened", function()
  local ns = OursAt4749() W.BackMail("cancelled", "Sword of Testing", 1) W.BackMail("expired", "Copper Ore", 3)
  Mail() W.Advance(1) Eq(#W.inbox, 2)
  Cheap(ns) local cancel = C_AuctionHouse.CancelAuction C_AuctionHouse.CancelAuction = function() end
  ns.CancelAuction(ns.SellList()[1]) W.Accept() C_AuctionHouse.CancelAuction = cancel
  Eq(ns.SellList()[1].text, "1 of 3, Cancelling") CloseAH() assert(Plain(ns.SellList()[1].text):find("Undercut"))
  -- sold in the meantime: nothing to cancel
  W.popup = nil ns.CancelAuction({ auction = 12345 }) Eq(W.popup, nil)
end)

Test("check for undercuts: every listing at once, and says how it went", function()
  local ns = Tagged({ ORE, 17 }, { SWORD, 1 }) ns.db.settings.undercut = 0 Deposits(1)
  W.market = { [ORE] = { { 100, qty = 40 } }, [SWORD] = { { 9000 } } }
  W.frames = {} ns.RedrawWindow() OpenAH()
  for _, key in ipairs({ "10", "20" }) do ns.StartSale(key) W.Advance(2) ns.PostSale() W.Advance(3) end
  CloseAH() W.Advance(60) ns.ShowTab("sell") Eq(Named("Check for undercuts").enabled, false) OpenAH() W.Advance(15)
  local done, all = ns.Checked() Eq(done, 2) Eq(all, 2)
  ns.Refresh() Named("Check for undercuts"):Click() ns.Refresh() assert(Named("Checking 2 of 2"))
  W.Advance(5) Eq(ns.Checked(), 2) assert(W.prints[#W.prints]:find("Nobody is undercutting"), W.prints[#W.prints])
  W.market = { [ORE] = { { 60, qty = 40 } }, [SWORD] = { { 8000 } } }
  ns.Refresh() Named("Check for undercuts"):Click() W.Advance(5)
  assert(W.prints[#W.prints]:find("Undercut on 2 items"), W.prints[#W.prints])
  local texts = {} for _, r in ipairs(ns.SellList()) do texts[#texts + 1] = Plain(r.text) end
  assert(table.concat(texts, "|"):find("Undercut by 10s 0c (1 cheaper)", 1, true), table.concat(texts, "|"))
end)

Test("our undercut check stays out of another addon's way", function()
  local ns = OursAt4749() CloseAH() W.Advance(60)
  local sent, search = 0, C_AuctionHouse.SendSearchQuery
  hooksecurefunc(C_AuctionHouse, "SendSearchQuery", function() sent = sent + 1 end)
  -- another addon scans for 20 seconds from the moment you open the auction house
  C_AuctionHouse.SendBrowseQuery() OpenAH()
  for _ = 1, 20 do C_AuctionHouse.SendBrowseQuery() W.Advance(1) Eq(sent, 0, "it waits") end
  W.Advance(8) Eq(sent, 1, "then asks once") W.Advance(10) Eq(sent, 1)
  -- the game is busy: no request at all, not even in line
  CloseAH() W.Advance(60) W.throttled = true OpenAH() W.Advance(10) Eq(sent, 1) W.throttled = nil
  W.Fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY") W.Advance(4) Eq(sent, 2)
  -- somebody else already looked it up: no need to ask again
  CloseAH() W.Advance(60) C_AuctionHouse.SendBrowseQuery() OpenAH() W.Advance(0.5)
  W.Fire("COMMODITY_SEARCH_RESULTS_UPDATED", ORE) W.Advance(15) Eq(sent, 2)
  C_AuctionHouse.SendSearchQuery = search
end)

Test("relist: tells you when waiting or a vendor is better", function()
  local ns = OursAt4749() Cheap(ns) local a = ns.db.auctions[1]
  local function Best(price, level, chance)
    return ns.RelistAdvice(a, 17, { price = price, level = level or "huge" }, chance and { chance = chance }).best
  end
  Eq(Best(1000), "relist") Eq(Best(1000, "bait"), "bait") Eq(Best(4700, "small"), "wait") Eq(Best(5), "vendor")
  Eq(Best(1000, "huge", 0.31), "wait") Eq(Best(1000, "huge", 0.2), "relist")
  Eq(ns.RelistAdvice(a, 17, { price = 1000 }).net, 16150)
  -- 32 cheaper and our 17: 500 a day goes through that, 5 a day doesn't
  Feed({ ["10"] = "1000,32,500,1440" }, {}, a.t - 60)
  local c = ns.Undercut(a) Eq(c.ahead, 32) assert(c.chance > 0.9)
  SweatyGuildAccountantFeed.houses[124]["10"] = "1000,32,5,1440" c = ns.Undercut(a)
  assert(c.chance > 0 and c.chance < 0.25, c.chance)
  ns.CancelAuction(ns.SellList()[1])
  assert(W.popup.text:find("Chance yours still sells") and W.popup.text:find("Worth it: yours likely"))
  SweatyGuildAccountantFeed = nil
  assert(not W.popup.text:find("within the hour")) a.relisted = true ns.CancelAuction(ns.SellList()[1])
  assert(W.popup.text:find("within the hour"))
  a.ends = W.now + 3600 Eq(Best(1000), "wait", "nearly over anyway")
end)

Test("cancel and vendor it: only when a sale won't bring more", function()
  local ns = OursAt4749() W.market[ORE] = { { 4749, true, qty = 17 }, { 5000, qty = 40 } }
  CloseAH() W.Advance(60) OpenAH() W.Advance(5) local a = ns.db.auctions[1] a.deposit = 17000
  -- a sale brings 76696 after the cut, and the deposit back. the next seller asks 50s
  local function Best(vendor, chance, cheaper, qty)
    W.items[ORE][5] = vendor
    return ns.RelistAdvice(a, qty or 17, cheaper, chance and { chance = chance }).best
  end
  Eq(Best(5512, 0.99), "vendor", "pays more than the sale and the deposit") Eq(Best(5511, 0.99), nil)
  Eq(Best(4512, 0.2), "vendor", "it won't sell, and a vendor pays the same") Eq(Best(4511, 0.2), nil)
  Eq(Best(4512, 0.3), nil, "it might still sell") Eq(Best(4512), nil, "can't tell")
  Eq(Best(5512, 0.5, { price = 1000, level = "bait" }), "vendor", "whoever is cheaper")
  Eq(Best(4512, 0.5, { price = 1000, level = "huge" }), "wait")
  Eq(Best(4512, nil, { price = 1000, level = "huge" }), "vendor")
  Eq(Best(0, nil, { price = 1000, level = "huge" }), "relist", "no vendor buys it")
  -- a part of it sold, with its share of the deposit
  a.refund = 10000 Eq(Best(5512, 0.99, nil, 7), "vendor") Eq(Best(5511, 0.99, nil, 7), nil) a.refund = 0
  -- the neutral house takes more
  a.neutral = true Eq(Best(4037, 0.2), "vendor") Eq(Best(4036, 0.2), nil) a.neutral = nil
  -- you asked far too little, so list it again for more
  local rows = ns.MyMarket().houses["10"].faction.rows rows[#rows].unit = 20000 Eq(Best(5512, 0.99), nil)
  rows[#rows].unit = 5000
  a.ends = W.now + 3600 Eq(Best(4512, 0.2), nil, "nearly over anyway") Eq(Best(5512, 0.2), "vendor") W.items[ORE][5] = 5
end)

Test("limits: yours count right away, pairs stay in order, and reset brings back ours", function()
  local ns = OursAt4749() Cheap(ns) W.market = {} local limits = ns.db.settings.limits
  local function Level() return ns.SellList()[1].cheaper.level end
  Eq(Level(), "huge") ns.SetLimit("red", 80) Eq(Level(), "real") ns.SetLimit("green", 79) Eq(Level(), "small")
  ns.SetLimit("red", 60) Eq(limits.green, 59, "red takes green along") ns.SetLimit("green", 90) Eq(limits.red, 91)
  ns.SetLimit("maybe", 80) Eq(limits.likely, 81) ns.SetLimit("likely", 10) Eq(limits.maybe, 9) Eq(limits.baitUnits, 5)
  local function Real(rows) return ns.RealPrice(W.Link(ORE), rows).unit end
  local few, near, share = { { unit = 1000, qty = 6 }, { unit = 5000, qty = 60 } },
    { { unit = 4400, qty = 1 }, { unit = 5000, qty = 60 } }, { { unit = 3000, qty = 6 }, { unit = 5000, qty = 60 } }
  Eq(Real(few), 1000) ns.SetLimit("baitUnits", 6) Eq(Real(few), 5000)
  Eq(Real(near), 4400) ns.SetLimit("baitNext", 10) Eq(Real(near), 5000)
  ns.SetLimit("baitNormal", 50) Eq(Real(share), 3000) ns.SetLimit("baitNormal", 30) Eq(Real(share), 5000)
  ns.SetLimit("baitNormal", 50)
  ns.SetLimit("baitShare", 10) Eq(Real(share), 5000)
  -- the sliders move along too, and stay in range
  for _, l in ipairs(ns.LIMITS) do
    local c = W.Control(l.label)
    for _, n in ipairs({ c.options.low, c.options.high }) do
      c.setting.SetValue(n) Eq(ns.db.settings.limits[l.id], n)
    end
    for id, n in pairs(ns.db.settings.limits) do
      for _, o in ipairs(ns.LIMITS) do if o.id == id then assert(n >= o.low and n <= o.high, id .. " " .. n) end end
    end
    Eq(c.options.format(5.0001), l.shownAs:format(5))
  end
  local green, red = W.Control("Undercut green up to").setting, W.Control("Undercut red over").setting
  green.SetValue(40.0001) red.SetValue(20) Eq(ns.db.settings.limits.green, 19) Eq(green.shown, 19)
  local most = W.Control("Undercut at most").setting most.SetValue(0) ns.db.settings.ignoreBait = false
  W.Control("Reset to defaults").click() limits = ns.db.settings.limits Eq(red.shown, 25)
  Eq(ns.db.settings.undercut, 0) Eq(ns.db.settings.undercutMost, 10000) Eq(most.shown, 10000)
  Eq(ns.db.settings.ignoreBait, true)
  Eq(limits.green, 5) Eq(limits.red, 25) Eq(limits.baitNext, 20) Eq(limits.baitNormal, 30) Eq(limits.baitUnits, 5)
  Eq(limits.baitShare, 5) Eq(limits.high, 3) Eq(limits.likely, 70) Eq(limits.maybe, 30) Eq(Level(), "huge")
  ns.SetLimit("high", 9) ns = Load(ns.db) Eq(ns.db.settings.limits.high, 9, "kept") Eq(ns.db.settings.limits.red, 25)
  ns.ResetSelling() Eq(ns.db.settings.limits.high, 3) ns.SetLimit("high", 9) ns.ResetSelling()
  Eq(ns.db.settings.limits.high, 3, "defaults stay ours")
end)

Test("settings: in the game's own menu, and the window comes back after", function()
  local ns = Tagged({ ORE, 20 }) W.Fire("PLAYER_LOGIN") ns.db.settings.undercut = 5 local saved = ns.db.settings
  Eq(W.settings.listed, true) Eq(W.settings.name, "Sweaty Guild Accountant")
  W.Control("Undercut by").setting.SetValue(12.0001) Eq(saved.undercut, 12)
  SlashCmdList.SWEATYGUILDACCOUNTANT("undercut 7") Eq(W.Control("Undercut by").setting.shown, 7)
  assert(Plain(W.prints[#W.prints]):find("Undercut: 7%, at most 1g 0s 0c.", 1, true), Plain(W.prints[#W.prints]))
  local most = W.Control("Undercut at most") most.setting.SetValue(50000) Eq(saved.undercutMost, 50000)
  local labels = {} for i, choice in ipairs(most.options()) do labels[i] = Plain(choice.label) end
  Eq(table.concat(labels, ", "), "10s 0c, 25s 0c, 50s 0c, 1g 0s 0c, 2g 0s 0c, 5g 0s 0c, 10g 0s 0c, No limit")
  -- everything about selling is in one section
  local section, sections = nil, {}
  for _, c in ipairs(W.SettingsList()) do
    if c.setting or c.click then sections[c.label] = section else section = c.name end
  end
  for _, limit in ipairs(ns.LIMITS) do Eq(sections[limit.label], "Selling", limit.label) end
  for _, label in ipairs({ "Undercut by", "Undercut at most", "Ignore bait prices", "Recommend disenchanting",
    "Reset to defaults" }) do
    Eq(sections[label], "Selling", label)
  end
  W.Control("Ignore bait prices").setting.SetValue(false) Eq(saved.ignoreBait, false)
  W.Control("Minimap button").setting.SetValue(false) Eq(SweatyGuildAccountantMinimapButton.shown, false)
  SlashCmdList.SWEATYGUILDACCOUNTANT("minimap") Eq(W.Control("Minimap button").setting.shown, true)
  Eq(pcall(W.Control, "Match DaylightUI"), false, "not installed")
  -- the cog, a right-click on the coin and /sweaty settings all open it
  ns.ShowTab("ledger") SettingsPanel:Hide() SlashCmdList.SWEATYGUILDACCOUNTANT("settings") Eq(SettingsPanel.shown, true)
  Eq(SweatyGuildAccountantFrame.shown, false)
  -- the game closes one window when its settings close, or opens its menu when there's none
  SettingsPanel:Hide() SettingsPanel.scripts.OnHide(SettingsPanel)
  Eq(SweatyGuildAccountantFrame.shown, true, "something to close") SweatyGuildAccountantFrame:Hide()
  W.Advance(0) Eq(SweatyGuildAccountantFrame.shown, true) SweatyGuildAccountantFrame:Hide()
  SweatyGuildAccountantMinimapButton.scripts.OnClick(nil, "RightButton") Eq(SettingsPanel.shown, true)
  SettingsPanel:Hide() SettingsPanel.scripts.OnHide(SettingsPanel) W.Advance(0)
  Eq(SweatyGuildAccountantFrame.shown, false, "it was closed")
  W.combat = true ns.OpenSettings() W.combat = nil Eq(SettingsPanel.shown, false)
  assert(W.prints[#W.prints]:find("combat"))
end)

Test("the game's Defaults button never unprotects a bank tab", function()
  local ns = Reset() ns.db.settings.undercut = 5
  W.frames = {} W.OpenPage("Data") local boxes = {}
  for _, f in ipairs(W.frames) do if f.scripts.OnClick and f.name then boxes[#boxes + 1] = f end end
  Eq(#boxes, 8) for _, box in ipairs(boxes) do Eq(box.shown, false) end
  W.bank, W.reserve = { { id = ORE, qty = 20 } }, { { id = FLASK, qty = 5 } } OpenBank()
  W.OpenPage("Data")
  Eq(boxes[1].checked, false) Eq(boxes[2].checked, true) Eq(boxes[2].name.text, "Reserve") Eq(boxes[3].shown, false)
  local function Tick(box, on) box.checked = on box.scripts.OnClick(box) end
  Tick(boxes[1], true) Eq(ns.KnownTabs()[1].protected, true)
  for _, s in pairs(W.settings.all) do s.Default() end
  Eq(ns.KnownTabs()[1].protected, true) Eq(ns.KnownTabs()[2].protected, true) Eq(ns.db.settings.undercut, 0)
  Eq(ns.db.settings.limits.red, 25)
  Tick(boxes[1], false) Eq(ns.KnownTabs()[1].protected, false)
end)

Test("chance to sell: color, reason, and no data without sales", function()
  local ns = OursAt4749() W.frames = {} ns.RedrawWindow() ns.ShowTab("sell") Pick("Listed") W.Advance(1)
  local a, key = ns.db.auctions[1], ns.db.auctions[1].key
  local function Cell() ns.Refresh() return InCell(RowFrame(), SELL.Chance) end
  Eq(Cell(), "|cff9d9d9dno data|r") assert(Hover():find("Chance to sell=too few sales to tell", 1, true))
  Eq(a.chance, nil)
  -- 24 hours left and 17 units: 48, 12 and 2 sold per day
  local function Sold(perDay)
    Feed({ [key] = "4749,17," .. perDay .. ",1440" }, {}, a.t - 60)
    a.ends = W.now + 86400
  end
  Sold(48) Eq(Cell(), "|cff66ff6694%|r") Sold(12) Eq(Cell(), "|cffff993351%|r") Sold(2) Eq(Cell(), "|cffff404011%|r")
  for _, line in ipairs({ "Time left=24h", "Chance all of it sells in time=|cffff404011%",
    "Chance at least one sells=86%", "Sold per day, by everyone=2.0", "Based on=24 hours of sales data" }) do
    assert(Hover():find(line, 1, true), Hover())
  end
  -- less time left, or cheaper ones first: less of a chance
  Sold(48) a.ends = W.now + 6 * 3600 Eq(Cell(), "|cffff993351%|r") a.ends = W.now + 86400
  Eq(math.floor(ns.SellChance(a, 31).chance * 100), 63) a.sold = 16 assert(ns.SellChance(a, 0).chance >= 0.99)
  a.sold = 0
  ns.SetLimit("likely", 95) Eq(Cell(), "|cffff993394%|r") ns.ResetSelling()
  -- no data: your own sales, three or more, and only while nobody is cheaper
  SweatyGuildAccountantFeed = nil
  Past(ns, key, "Sold", 24, 24, 2) Eq(Cell(), "|cff9d9d9dno data|r")
  Past(ns, key, "Sold", 24, 24, 1) Eq(Cell(), "|cffff993363%|r") assert(Hover():find("your last 3 sales"))
  Eq(ns.SellChance(a, 1), nil)
end)
local function TipOf(frame)
  local said, one, two = {}, GameTooltip.AddLine, GameTooltip.AddDoubleLine
  GameTooltip.AddLine = function(_, l) said[#said + 1] = Plain(l):gsub("|cff%x%x%x%x%x%x", ""):gsub("|r", "") end
  GameTooltip.AddDoubleLine = function(_, l, r) said[#said + 1] = Plain(l .. "=" .. r) end
  frame.scripts.OnEnter(frame) GameTooltip.AddLine, GameTooltip.AddDoubleLine = one, two
  return table.concat(said, "\n")
end

Test("chance to sell: hover the column name to see what it means", function()
  local ns = OursAt4749() W.frames = {} ns.RedrawWindow() ns.ShowTab("sell")
  local function About()
    for _, f in ipairs(W.frames) do
      local tip = f.scripts.OnEnter and not f.item and not f.tab and TipOf(f)
      if tip and tip:find("^Chance to sell") then return tip end
    end
    error("no tooltip on the column")
  end
  Eq(About(), "Chance to sell\nHow likely all of it sells before the time runs out.\n70% or more: likely\n30% or more: maybe\nLess: unlikely\nNo data: too few sales to tell\n"
    .. "Shift-click to sort by more than one column.")
  ns.SetLimit("likely", 90) ns.SetLimit("maybe", 40)
  assert(About():find("90% or more: likely\n40% or more: maybe", 1, true), About())
end)

Test("chance to sell: the undercut line says the same as the percent", function()
  local ns = OursAt4749() W.frames = {} ns.RedrawWindow() Cheap(ns)
  local function Sold(perDay)
    Feed({ ["10"] = "1000,72," .. perDay .. ",1440" }, {}, W.now - 3600)
    ns.Refresh() return InCell(RowFrame(), SELL.Chance), Hover()
  end
  -- far below yours all three times, so the row stays red
  for perDay, want in pairs({ [100] = { "ff66ff6687%", "Yours will likely still sell." },
    [40] = { "ffff993356%", "Yours might still sell." },
    [5] = { "ffff404010%", "Yours likely won't sell in time." } }) do
    local cell, tip = Sold(perDay) Eq(cell, "|c" .. want[1] .. "|r")
    assert(tip:find("Red: 32 cheaper. Lowest is 10s 0c each. " .. want[2], 1, true), tip)
  end
  Sold(40) Under("Cancel"):Click()
  assert(W.popup.text:find("still sells in time: about 56%.", 1, true), W.popup.text)
  SweatyGuildAccountantFeed = nil
end)

Test("one button to cancel: says what happens, and keeps the item on the list", function()
  local ns = OursAt4749() W.frames = {} ns.RedrawWindow() ns.ShowTab("sell") Pick("Listed")
  local cancel = Under("Cancel") Eq(cancel.parent, RowFrame(), "on the row") Eq(cancel.enabled, true)
  assert(TipOf(cancel):find("goes back on your To sell list.")
    and TipOf(cancel):find("lose the deposit"), TipOf(cancel))
  -- nobody is cheaper: a short question. undercut: the new price and advice too
  cancel:Click() local text = Plain(W.popup.text)
  assert(text:find("^Cancel the auction of 17 x") and text:find("goes back on your To sell list, ready to sell again")
    and not text:find("New price"), text)
  Cheap(ns) Under("Cancel"):Click()
  assert(Plain(W.popup.text):find("New price: about 10s 0c each, was 47s 49c", 1, true), W.popup.text)
  -- "cancel the auction?" with a cancel button would be a trap
  local dialog = StaticPopupDialogs.SWEATYGUILDACCOUNTANT Eq(dialog.button1, "Yes") Eq(dialog.button2, "No")
  W.Accept() W.Advance(1) W.BackMail("cancelled", "Copper Ore", 17) Mail() W.bags[1] = { id = ORE, qty = 17 }
  W.Advance(1) ns.ShowTab("sell") Pick("To sell")
  Eq(Stages(ns), "17 Copper Ore: 3 of 3, Ready to post") Eq(#ns.Queue(), 1)
  Eq(Under("Untrack"), nil, "click it first") Clicks(RowFrame()) Eq(Under("Cancel"), nil)
  local untrack = Under("Untrack")
  assert(TipOf(untrack):find("^Take it off this list"), TipOf(untrack))
  untrack:Click() Eq(#ns.SellList(), 0) Eq(ns.Relisting("10"), false, "a fresh batch starts over")
end)

Test("cancel and vendor it: says why, and To sell goes on from there", function()
  local ns = OursAt4749() ns.db.auctions[1].deposit = 17000
  W.frames = {} ns.RedrawWindow() ns.ShowTab("sell") Pick("Listed")
  local function Advice() return Plain(InCell(RowFrame(), SELL.Advice)) end
  Eq(Advice(), "") W.items[ORE][5] = 4700 ns.Refresh() Eq(Advice(), "", "it might sell")
  Feed({ ["10"] = "4749,40,2,1440" }, {}, W.now - 3600) ns.Refresh()
  Eq(Advice(), "|cffffcc66Cancel and vendor it|r") Eq(ns.SellList()[1].cheaper, nil)
  assert(TipOf(RowFrame()):find("Cancel and vendor it: Cancel it and vendor it, a sale likely won't bring more.", 1, true), TipOf(RowFrame()))
  Under("Cancel"):Click() local text = Plain(W.popup.text)
  assert(text:find("If it sells you get 9g 36s 96c, with the deposit back.\nA vendor pays 7g 99s 0c.", 1, true)
    and text:find("Chance yours still sells in time: about") and text:find("Better to cancel and vendor it"), text)
  -- undercut, and listing it again would bring a little more than a vendor, but not with a deposit to lose
  SweatyGuildAccountantFeed = nil W.items[ORE][5] = 948 ns.db.auctions[1].deposit = 51 Cheap(ns)
  Eq(ns.SellList()[1].advice, "Cancel and vendor it") assert(TipOf(RowFrame()):find("a sale likely won't bring more."))
  Under("Cancel"):Click() assert(W.popup.text:find("New price") and W.popup.text:find("Better to cancel and vendor it"))
  W.popup.accept = nil W.Accept() Eq(ns.SellList()[1].text, "1 of 3, Cancelling") Eq(ns.SellList()[1].advice, nil)
  W.Advance(1) Eq(ns.SellList()[1].text, "2 of 3, Get from mail")
  W.BackMail("cancelled", "Copper Ore", 17) Mail() W.bags[1] = { id = ORE, qty = 17 } W.Advance(1) CloseAH()
  ns.ShowTab("sell") Pick("To sell") Eq(Stages(ns), "17 Copper Ore: 3 of 3, Vendor it") Eq(#ns.Queue(), 0)
  Eq(RowFrame().item.advice, "Vendor it!") W.Fire("MERCHANT_SHOW") ns.Refresh() Eq(Under("Vendor it").enabled, true)
  -- half an hour later it goes by the price again
  W.Advance(1900) ns.Refresh() Eq(RowFrame().item.advice, "Wait", "10s is low for ore")
  Eq(Stages(ns), "17 Copper Ore: 3 of 3, Ready to post")
  W.items[ORE][5] = 5
end)

Test("cancel: an item you put on hold stays on hold", function()
  local ns = Tagged({ ORE, 20 }) W.market[ORE] = { { 100 } }
  OpenAH() ns.StartSale("10") ns.EditSale("qty", 5) W.Advance(1) ns.PostSale() W.Advance(120) ns.SetHold("10", true)
  local listed for _, r in ipairs(ns.SellList()) do if r.stage == "listed" then listed = r end end
  ns.CancelAuction(listed) assert(W.popup.text:find("To sell list, on hold.", 1, true), W.popup.text)
  W.Accept() W.Advance(1) Eq(ns.OnHold("10"), true) Eq(#ns.Queue(), 0)
end)

Test("chance to sell: learns from what really sold", function()
  local ns = OursAt4749() local a = ns.db.auctions[1]
  Feed({ ["10"] = "4749,17,12,1440" }, {}, a.t - 60)
  local first = ns.SellChance(a, 0).chance Eq(a.chance, first)
  for i = 1, 10 do ns.MyMarket().chances[i] = { t = W.now, chance = 0.5, sold = false } end
  local lower = ns.SellChance(a, 0) Eq(lower.chance, first * 0.5) assert(lower.from:find("and your last 10 auctions"))
  Eq(a.chance, first, "the first guess stays")
  for i = 1, 10 do ns.MyMarket().chances[i].sold = true end
  assert(math.abs(ns.SellChance(a, 0).chance - math.min(0.99, first * 1.5)) < 1e-9)
  -- written down when an auction ends: sold, ran out, but not when you cancel
  ns.MyMarket().chances = {} W.SaleMail("Copper Ore", 17, 17 * 4749, 4036, a.deposit) Mail() Eq(#ns.db.auctions, 0)
  Eq(#ns.MyMarket().chances, 1) Eq(ns.MyMarket().chances[1].sold, true) Eq(ns.MyMarket().chances[1].chance, first)
  ns = OursAt4749() ns.db.auctions[1].chance = 0.4 W.Advance(90000) W.BackMail("expired", "Copper Ore", 17) Mail()
  Eq(#ns.MyMarket().chances, 1) Eq(ns.MyMarket().chances[1].sold, false)
  ns = OursAt4749() ns.db.auctions[1].chance = 0.4 ns.CancelAuction(ns.SellList()[1]) W.Accept() W.Advance(1)
  W.BackMail("cancelled", "Copper Ore", 17) Mail() Eq(#ns.db.auctions, 0) Eq(#ns.MyMarket().chances, 0)
  SweatyGuildAccountantFeed = nil
end)

Test("the icon is there, in a size the game can read", function()
  local toc = io.open(ADDON_DIR .. "/SweatyGuildAccountant.toc")
  local path = toc:read("*a"):match("IconTexture: Interface\\AddOns\\SweatyGuildAccountant\\(%S+)") toc:close()
  local file = assert(io.open(ADDON_DIR .. "/" .. path .. ".tga", "rb")) local head = file:read(18)
  local size = file:seek("end") file:close()
  Eq(head:byte(3), 2, "not compressed") Eq(head:byte(13) + head:byte(14) * 256, 64)
  Eq(head:byte(15) + head:byte(16) * 256, 64) Eq(head:byte(17), 32) assert(size >= 18 + 64 * 64 * 4)
end)

Test("coins in the game, plain text in the report", function()
  local ns = Reset() Eq(Plain(ns.Coins(123456)), "12g 34s 56c") Eq(ns.Money(123456), "12g 34s 56c")
  Eq(Plain(ns.Coins(-50)), "-50c") Eq(Plain(ns.Coins(0)), "0c")
  -- no gaps after the first coin. the report has little room, so it leaves them out
  Eq(Plain(ns.Coins(290000)), "29g 0s 0c") Eq(ns.Money(290000), "29g") Eq(Plain(ns.Coins(20022)), "2g 0s 22c")
  Eq(Plain(ns.Coins(-7500)), "-75s 0c") Eq(Plain(ns.Coins(1234056)), "123g 40s 56c") Eq(ns.Money(1234056), "123g 40s")
  ns = OursAt4749() assert(not ns.DiscordReport("week"):find("coin%-"))
  assert(not table.concat(ns.BuildExport(), "\n"):find("coin%-"))
  W.frames = {} ns.RedrawWindow() ns.ShowTab("sell") Pick("Listed") W.Advance(1)
  Eq(Plain(InCell(RowFrame(), SELL.Auction)), "7g 66s 96c", "after the cut")
end)

Test("settings: every button does what it says", function()
  W.frames = {}
  local ns = Reset() W.Fire("PLAYER_LOGIN") W.bank, W.reserve = { { id = ORE, qty = 20 } }, {} OpenBank() CloseBank()
  W.OpenPage("Blizzard auction data")
  Named("EU"):Click() Eq(ns.Region(), "eu") Named("Hardcore"):Click() Eq(ns.HouseNumber("faction"), 115)
  Eq(ns.HouseNumber("neutral"), 118)
  Named("Find my auction house"):Click() Eq(ns.HouseNumber("faction"), 124) Eq(ns.HouseNumber("neutral"), 125)
  ns.SetKey("clientId", "abc") ns.SetKey("secret", "def") Named("Forget keys"):Click()
  Eq(SweatyGuildAccountantKeys.clientId, nil) Eq(SweatyGuildAccountantKeys.secret, nil)
  Eq(ns.HouseNumber("faction"), 124)
  -- the copy box opens with everything selected
  local function Copied(button)
    Named(button):Click()
    local box = { SetMaxLetters = function() end, SetText = function(b, t) b.text = t end,
      SetFocus = function(b) b.focus = true end, HighlightText = function(b) b.all = true end }
    StaticPopupDialogs[W.popup.which].OnShow({ GetEditBox = function() return box end }, W.popup.data)
    Eq(box.focus and box.all, true) return box.text
  end
  for button, file in pairs({ ["Copy setup path"] = "Set up auction data.cmd",
    ['Copy "run it now" path'] = "Get auction data now.cmd", ["Copy spreadsheet path"] = "Export ledger.cmd" }) do
    local text = Copied(button) Eq(text, ns.ToolPath(file)) assert(text:find('^"C:\\.*"$'), text)
    local f = assert(io.open(ADDON_DIR .. "_Data/Tools/" .. file), file .. " is gone") f:close()
  end
  Eq(Copied("Copy key website"), "https://develop.battle.net/access/clients")
end)

Test("new auction data: the button is in the settings, not in the window", function()
  W.frames = {} local ns = Reset() W.Fire("PLAYER_LOGIN") W.spares = { SweatyGuildAccountant_Data1 = true }
  local reloads = 0 ReloadUI = function() reloads = reloads + 1 end
  for _, id in ipairs({ "bank", "sell", "ledger", "report", "sort", "mybank" }) do ns.ShowTab(id) end
  Eq(pcall(Named, "Get new auction data"), false) Eq(pcall(Named, "Reload for auction data"), false)
  W.OpenPage("Blizzard auction data") W.fetched = function() Feed({ ["20"] = "7000,3,1,600" }, {}, W.now - 600) end
  Named("Get new auction data"):Click() Eq(ns.Market("20").price, 7000) Eq(reloads, 0)
  local said = false for _, t in ipairs(W.texts) do said = said or t.text == "Listings as of 10 min ago." end Eq(said, true)
  Named("Reload for auction data"):Click() Eq(reloads, 1) W.spares, W.fetched, SweatyGuildAccountantFeed = nil, nil, nil
end)

Test("slash commands", function()
  local ns = Tagged() local Slash = SlashCmdList.SWEATYGUILDACCOUNTANT
  W.bags[1] = { id = ORE, qty = 20 } Slash("tag " .. W.Link(ORE) .. " 5") Eq(ns.InHand("10"), 5)
  Slash("tag") assert(W.prints[#W.prints]:find("Usage")) Slash("paid nope") assert(W.prints[#W.prints]:find("Usage"))
  Slash("paid 1.5") Eq(ns.OwedToGuild(), -15000) Slash("nonsense") assert(W.prints[#W.prints]:find("/sweaty"))
end)

Test("cancel: not when it can't be cancelled or somebody bid", function()
  local ns = Tagged({ ORE, 20 }) W.market[ORE] = { { 100 } } OpenAH() ns.StartSale("10") W.Advance(1) ns.PostSale()
  W.Advance(2)
  local can = C_AuctionHouse.CanCancelAuction C_AuctionHouse.CanCancelAuction = function() return false end
  ns.CancelAuction(ns.SellList()[1]) Eq(W.popup, nil) assert(W.prints[#W.prints]:find("can't cancel"))
  C_AuctionHouse.CanCancelAuction = can
  W.bidCost = 500 ns.CancelAuction(ns.SellList()[1]) Eq(W.popup, nil) assert(W.prints[#W.prints]:find("bid on it"))
  Eq(#W.owned, 1)
end)

Test("the auction house says something sold or ran out", function()
  local ns = Tagged({ SWORD, 1 }) W.market[SWORD] = { { 9000 } } OpenAH() ns.StartSale("20") W.Advance(1) ns.PostSale()
  W.Advance(2) CloseAH()
  local id = ns.db.auctions[1].id
  W.Fire("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION", 4, nil, id)
  assert(Stages(ns):find("Sold (gold on the way)", 1, true), Stages(ns)) Eq(ns.OwedToGuild(), 0)
  ns.db.auctions[1].soldSoon = nil ns.db.auctions[1].ends = W.now
  W.Fire("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION", 5, nil, id)
  assert(Stages(ns):find("Expired (check your mail)", 1, true), Stages(ns))
end)

Test("paying the guild: two clicks, and nothing is booked if the gold stays", function()
  W.frames = {}
  local ns = Tagged() SlashCmdList.SWEATYGUILDACCOUNTANT("paid 1") ns.db.journal[1].net = 0
  local ledger = ns.OwedToGuild ns.OwedToGuild = function() return 5000 end
  ns.SettleUp() assert(W.prints[#W.prints]:find("Open the guild bank"))
  OpenBank() local rows, deposit = #ns.db.journal, DepositGuildBankMoney DepositGuildBankMoney = function() end
  ns.SettleUp() W.Advance(6) Eq(#ns.db.journal, rows) assert(W.prints[#W.prints]:find("Nothing was recorded"))
  DepositGuildBankMoney = deposit
  W.money = 10 ns.SettleUp() assert(W.prints[#W.prints]:find("only have")) ns.OwedToGuild = ledger
end)

-- 20 Copper Ore sold and paid for, then crossed out, so the guild owes you 19s
local function Overpaid()
  local ns = Tagged({ ORE, 20 }) PostOre(20, 100) W.SaleMail("Copper Ore", 20, 2000, 100, 200) Mail()
  OpenBank() ns.SettleUp() W.Advance(6) Eq(ns.OwedToGuild(), 0)
  for _, r in ipairs(ns.db.journal) do if r.type == "Sale" then ns.Strike(r) end end
  Eq(ns.OwedToGuild(), -1900) return ns
end

Test("the guild owes you: two clicks take it out of the bank, and the books are even", function()
  local ns = Overpaid() W.frames, W.texts = {}, {} ns.RedrawWindow() ns.ShowTab("ledger") W.bankGold = 1e6
  CloseBank() W.Advance(1) ns.Refresh() Eq(Under("Gimmie ma money").enabled, false) Eq(Under("Paid out"), nil)
  assert(ns.DiscordReport("all"):find("the homies owe me +19s"))
  OpenBank() ns.ShowTab("ledger") local before = W.money Eq(Under("Gimmie ma money").enabled, true)
  Under("Gimmie ma money"):Click() Eq(W.money, before, "one click does nothing") Under("Click to confirm"):Click()
  Eq(W.money, before + 1900) Eq(W.bankGold, 1e6 - 1900)
  assert(W.prints[#W.prints]:find("Took " .. ns.Coins(1900) .. " out of the guild bank", 1, true))
  W.Advance(6) ns.Refresh() assert(Says("All paid up")) Eq(Under("Pay the homies").enabled, false)
  assert(W.prints[#W.prints]:find("Took"), "no late complaint") assert(Says("Guild profit 0c"))
  Eq(Says("19s paid"), false)
  Under("Paid out 1"):Click() Eq(InCell(RowOf("Gold"), 6), ns.Coins(1900)) local row = ns.db.journal[#ns.db.journal]
  Eq(row.type, "Paid to you") Eq(row.paid, -1900) Eq(ns.CanStrike(row), false)
  Eq(ns.Totals("guild", ns.GuildKey()).paid, 0)
  assert(not ns.DiscordReport("all"):find("homies"))
end)

Test("the guild owes you: only what the bank has and your rank can take, the rest stays owed", function()
  local ns = Overpaid() local start, rows = W.money, #ns.db.journal
  local function Refused() ns.SettleUp() Eq(W.money, start) Eq(#ns.db.journal, rows) return W.prints[#W.prints] end
  assert(Refused():find("out of gold")) W.bankGold, W.goldLimit = 5000, 0 assert(Refused():find("your rank"))
  W.goldLimit = 700 ns.SettleUp() Eq(W.money, start + 700) Eq(ns.OwedToGuild(), -1200)
  -- again right away: the first one's timer leaves it alone
  W.goldLimit, W.bankGold = nil, 200 W.Advance(4) local withdraw = WithdrawGuildBankMoney
  WithdrawGuildBankMoney = function(c) C_Timer.After(2, function() withdraw(c) end) end
  ns.SettleUp() ns.SettleUp() W.Advance(3) Eq(W.money, start + 900) Eq(ns.OwedToGuild(), -1000)
  -- the game says no
  W.bankGold, WithdrawGuildBankMoney, start, rows = 5000, function() end, W.money, #ns.db.journal
  ns.SettleUp() W.Advance(6) assert(W.prints[#W.prints]:find("Nothing was recorded")) Eq(#ns.db.journal, rows)
  WithdrawGuildBankMoney = withdraw ns.SettleUp() Eq(ns.OwedToGuild(), 0) Eq(W.money, start + 1000)
end)

Test("the guild owes you for a lost deposit", function()
  local ns = Tagged({ SWORD, 1 }) C_AuctionHouse.PostItem({ slot = 1 }, 2, 1, nil, 10000) W.Advance(90000)
  W.BackMail("expired", "Sword of Testing", 1) Mail() Eq(ns.OwedToGuild(), -50) W.bankGold = 1e6
  OpenBank() ns.SettleUp() Eq(ns.OwedToGuild(), 0) W.frames, W.texts = {}, {} ns.RedrawWindow() ns.ShowTab("ledger")
  assert(Says("50c Troll Toll   ·   50c paid out")) assert(ns.DiscordReport("all"):find("the homies paid me +50c"))
end)

Test("the window only opens by itself with a guild bank", function()
  local inGuild, info, count = IsInGuild, GetGuildInfo, GetNumGuildBankTabs
  local ns, shown = nil, nil
  local function Opens(open, tabs, guild)
    IsInGuild = function() return guild ~= nil end GetGuildInfo = function() return guild, "Officer", 1 end
    GetNumGuildBankTabs = function() return tabs end
    ns = Reset() W.bags, shown = { { id = ORE, qty = 20 } }, nil
    if guild then ns.AddMine({ key = "10", link = W.Link(ORE), name = "Copper Ore", qty = 5 }) end
    ns.ShowTab = function(id) shown = id end open() return shown
  end
  Eq(Opens(OpenBank, 1, "Test Guild"), "bank") Eq(Opens(OpenBank, 0, "Test Guild"), nil)
  Eq(Opens(OpenBank, 0, nil), nil)
  Eq(Opens(OpenAH, 1, "Test Guild"), "sell") Eq(Opens(OpenAH, 0, "Test Guild"), nil) Eq(Opens(OpenAH, 0, nil), nil)
  -- away from the bank the game may not know its tabs, but we've seen them. and on a first visit they can come late
  Opens(OpenBank, 1, "Test Guild") CloseBank() GetNumGuildBankTabs, shown = function() return 0 end, nil
  OpenAH() Eq(shown, "sell")
  local function Visit() W.Fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 10) end
  Eq(Opens(Visit, 0, "Test Guild"), nil) GetNumGuildBankTabs = count W.Advance(2) Eq(shown, "bank")
  -- closed by hand: stays closed, and you can always open it yourself
  Eq(Opens(Visit, 1, "Test Guild"), "bank") shown = nil W.Advance(2) Eq(shown, nil)
  Opens(OpenAH, 0, "Test Guild") ns.ToggleWindow() Eq(shown, "sell")
  -- ticking a place in the settings doesn't change that
  Opens(OpenAH, 0, nil) for _, place in ipairs({ "bank", "vendor" }) do ns.db.settings.autoOpen[place] = true end
  W.Fire("BANKFRAME_OPENED") W.Fire("MERCHANT_SHOW") Eq(shown, nil)
  IsInGuild, GetGuildInfo, GetNumGuildBankTabs = inGuild, info, count
end)

Test("other windows can go in front of it", function()
  local ns = Tagged({ ORE, 20 }) ns.ShowTab("sell")
  local window, bags = SweatyGuildAccountantFrame, CreateFrame("Frame", nil, UIParent)
  Eq(window.strata, nil, "in the same layer as the game's windows") Eq(window.toplevel, true, "a click brings it back")
  Eq(W.front, window, "in front when you open it")
  bags:Raise() W.Fire("BAG_UPDATE_DELAYED") W.Advance(5) Eq(W.front, bags, "stays behind when something changes")
  -- when it opens by itself, the game's window and your bags come right after it
  for _, kind in ipairs({ 10, 21 }) do
    window:Hide() W.Fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", kind) bags:Raise() W.Advance(0)
    Eq(window:IsShown(), true) Eq(W.front, window, "in front when it opens by itself")
    bags:Raise() W.Advance(30) Eq(W.front, bags, "only once") W.Fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", kind)
  end
end)

Test("settings: where the window opens by itself", function()
  local ns, shown = Tagged({ ORE, 20 }), nil
  ns.ShowTab = function(id) shown = id end ns.db.settings.openOn.bank = "sell:To sell"
  local places = {
    { "Guild bank", true, "bank", function() OpenBank() CloseBank() end },
    { "Your bank", false, "sell", function() W.OpenOwnBank() W.CloseOwnBank() end },
    { "Auction house", true, "sell", function() OpenAH() CloseAH() end },
    { "Vendors", false, "sell", function() W.Fire("MERCHANT_SHOW") W.Fire("MERCHANT_CLOSED") end },
  }
  local function Visits(want, why)
    for _, p in ipairs(places) do
      shown = nil p[4]() Eq(shown, want(p) and p[3] or nil, p[1] .. ", " .. why)
    end
  end
  local function Tick(want)
    for _, p in ipairs(places) do W.Control(p[1]).setting.SetValue(want(p)) end
  end
  local function On(p) return p[2] end
  local function Off(p) return not p[2] end
  Visits(On, "from the start")
  Tick(Off) Visits(Off, "the other way around")
  ns = Load(ns.db) ns.ShowTab = function(id) shown = id end Visits(Off, "kept")
  for _, p in ipairs(places) do W.Control(p[1]).setting.Default() end Visits(On, "back to defaults")
  -- somebody updating has no such setting yet
  ns.db.settings.autoOpen = nil ns = Load(ns.db) ns.ShowTab = function(id) shown = id end Visits(On, "after an update")
  -- only the guild bank opens with nothing to sell, and your listings only matter at the auction house
  Tick(function() return true end)
  W.takeFromBags = nil PostOre(20, 100) Eq(ns.SellList()[1].stage, "listed")
  Visits(function(p) return p[1] ~= "Your bank" and p[1] ~= "Vendors" end, "all listed")
  ns = Reset() ns.ShowTab = function(id) shown = id end Tick(function() return true end)
  ns.db.settings.openOn.bank = "sell:To sell" Visits(function(p) return p[1] == "Guild bank" end, "nothing to sell")
  -- My bank is worth a look anyway, and that's what it opens on from the start
  W.Control("Show at your bank").setting.Default() W.OpenOwnBank() Eq(shown, "mybank") W.CloseOwnBank()
  shown = nil W.Control("Your bank").setting.Default() W.OpenOwnBank() Eq(shown, nil) W.CloseOwnBank()
end)

Test("settings: what the window opens on, for each place", function()
  local ns = Tagged({ ORE, 20 }) W.frames, W.texts = {}, {} ns.RedrawWindow()
  local function On() -- the page and filter you see
    local t = {}
    for _, f in ipairs(W.frames) do
      if f.enabled == false and f.scripts.OnClick and Visible(f) and type(f.text) == "string" then
        for _, name in ipairs({ "Guild bank", "Selling", "Ledger", "Report", "Sort bank", "All ", "Best to sell ",
          "Listed ", "Vendor it! ", "To sell ", "Lost deposits " }) do
          if f.text:find(name, 1, true) == 1 then t[#t + 1] = f.text end
        end
      end
    end
    return table.concat(t, ", ")
  end
  local function Choose(label, value) W.Control(label).setting.SetValue(value) end
  -- every page and filter is there to pick, once
  local seen, n = {}, 0
  for _, choice in ipairs(W.Control("Show at the guild bank").options()) do
    assert(not seen[choice.value], choice.value) seen[choice.value], n = choice.label, n + 1
  end
  Eq(n, 26) Eq(seen["bank:Best to sell"], "Guild bank: Best to sell") Eq(seen["sell:My bag"], "Selling: My bag")
  Eq(seen["ledger:Lost deposits"], "Ledger: Lost deposits") Eq(seen.report, "Report") Eq(seen.sort, "Sort bank")
  for place, value in pairs(ns.db.settings.openOn) do
    local there = false
    for _, choice in ipairs(W.Control(place == "byHand" and "Show when you open it" or place == "bank" and "Show at your bank"
      or "Show at vendors").options()) do there = there or choice.value == value end
    assert(there, place)
  end
  -- your own bank has nothing to do with the guild's, so it's only there for your bank
  for _, label in ipairs({ "Show at the guild bank", "Show at the auction house", "Show at vendors" }) do
    for _, choice in ipairs(W.Control(label).options()) do assert(not choice.label:find("^My bank"), label) end
  end
  local yours = 0
  for _, choice in ipairs(W.Control("Show at your bank").options()) do
    if choice.label:find("^My bank: ") then yours = yours + 1 end
  end
  Eq(yours, 8)
  -- one for the auction house, another for the guild bank. whatever you looked at last
  W.bank = { { id = SWORD, qty = 1 } }
  Choose("Show at the guild bank", "bank:Best to sell") Choose("Show at the auction house", "sell:Listed")
  OpenBank() Eq(On(), "Guild bank, Best to sell 1") Under("All 1"):Click() Eq(On(), "Guild bank, All 1") CloseBank()
  OpenAH() Eq(On(), "Selling, Listed 0") CloseAH() OpenBank() Eq(On(), "Guild bank, Best to sell 1") CloseBank()
  -- nothing in it right now: it stays there until you click something else
  Choose("Show at the guild bank", "bank:Vendor it!") OpenBank() Eq(On(), "Guild bank, Vendor it! 0")
  W.Advance(5) Eq(On(), "Guild bank, Vendor it! 0") Under("All 1"):Click() Eq(Under("Vendor it!"), nil) CloseBank()
  -- pages without filters, and the ledger
  Choose("Show at the guild bank", "sort") OpenBank() Eq(On(), "Sort bank") CloseBank()
  Choose("Show at the guild bank", "ledger:Lost deposits") OpenBank() Eq(On(), "Ledger, Lost deposits 0") CloseBank()
  W.Control("Vendors").setting.SetValue(true) Choose("Show at vendors", "report") W.Fire("MERCHANT_SHOW")
  Eq(On(), "Report, All time") W.Fire("MERCHANT_CLOSED")
  -- a filter that got another name since: the page still opens
  ns.db.settings.openOn.guildBank = "bank:Vendor!!" OpenBank() assert(On():find("^Guild bank, ")) CloseBank()
  -- the game's Defaults button, and somebody updating
  W.Control("Show at the guild bank").setting.Default() OpenBank() Eq(On(), "Guild bank, All 1") CloseBank()
  ns.db.settings.openOn = nil ns = Load(ns.db) Eq(ns.db.settings.openOn.auctionHouse, "sell:To sell")
  -- My bag was called My bags, and then My stuff
  for _, old in ipairs({ "sell:My bags", "sell:My stuff" }) do
    ns.db.settings.openOn.auctionHouse = old ns = Load(ns.db) Eq(ns.db.settings.openOn.auctionHouse, "sell:My bag")
  end
  W.frames = {} Eq(ns.db.settings.openOn.bank, "mybank:All")
  OpenAH() ns.Refresh() Eq(Under("My bag").enabled, false, "that's the one you're on")
end)

Test("settings: what the window opens on by hand", function()
  local ns, shown = Tagged({ ORE, 20 }), nil W.Fire("PLAYER_LOGIN")
  local function Watch() ns.ShowTab = function(id, filter) shown = id .. ":" .. (filter or "") end end
  local function ByHand() shown = nil SweatyGuildAccountant_Toggle() return shown end
  local control = W.Control("Show when you open it") Eq(control.setting.GetValue(), "none")
  local choices = control.options() Eq(#choices, 35) Eq(choices[1].label, "None") Eq(choices[1].value, "none")
  -- none: by where you are, or the page you had last
  ns.ShowTab("report") SweatyGuildAccountantFrame:Hide() Watch() Eq(ByHand(), "report:")
  W.Fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 10) Eq(ByHand(), "bank:") CloseBank()
  W.Fire("MERCHANT_SHOW") Eq(ByHand(), "sell:") W.Fire("MERCHANT_CLOSED")
  W.OpenOwnBank() Eq(ByHand(), "mybank:") W.CloseOwnBank() Eq(ByHand(), "report:")
  -- your pick, wherever you are. what opens by itself has its own
  control.setting.SetValue("ledger:Sold") Eq(ByHand(), "ledger:Sold")
  OpenBank() Eq(shown, "bank:All") Eq(ByHand(), "ledger:Sold") CloseBank()
  shown = nil SlashCmdList.SWEATYGUILDACCOUNTANT("") Eq(shown, "ledger:Sold")
  shown = nil SweatyGuildAccountantMinimapButton.scripts.OnClick(nil, "LeftButton") Eq(shown, "ledger:Sold")
  ns = Load(ns.db) Watch() Eq(ByHand(), "ledger:Sold", "kept")
  W.Control("Show when you open it").setting.Default() Eq(ns.db.settings.openOn.byHand, "none")
  -- somebody updating keeps what they picked for the places
  ns.db.settings.openOn = { guildBank = "sort", bank = "report", auctionHouse = "sell:Listed", vendor = "sell:Sold" }
  local on = Load(ns.db).db.settings.openOn Eq(on.byHand, "none") Eq(on.guildBank, "sort") Eq(on.bank, "report")
  Eq(on.auctionHouse, "sell:Listed") Eq(on.vendor, "sell:Sold")
end)

Test("vendor sales are booked with the window off at vendors", function()
  local ns, shown = Tagged({ ORE, 20 }), nil
  ns.ShowTab = function(id) shown = id end W.Fire("MERCHANT_SHOW") Eq(shown, nil)
  C_Container.UseContainerItem(0, 1) W.Advance(6) Eq(ns.InHand("10"), 0) Eq(ns.OwedToGuild(), 100)
end)

Test("any number of tabs can be protected", function()
  W.frames = {}
  local ns = Reset() ns.Guild().autoTag = true Eq(#ns.KnownTabs(), 0)
  W.bank, W.reserve = { { id = ORE, qty = 20 } }, { { id = FLASK, qty = 5 } }
  OpenBank()
  local tabs = ns.KnownTabs() Eq(#tabs, 2) Eq(tabs[1].protected, false)
  Eq(tabs[2].protected, true, "a tab named reserve")
  ns.ProtectTab(1, true) Eq(next(ns.ScanBank()), nil) Eq(ns.ScanBank(true)["10"].qty, 20)
  AutoStoreGuildBankItem(1, 1) W.Advance(5) Eq(#ns.Guild().lots, 0, "protected while the bank was open")
  W.Deposit(1) W.Advance(5)
  ns.ProtectTab(1, false) ns.ProtectTab(2, false) Eq(ns.ScanBank()["30"].qty, 5) Eq(ns.ScanBank()["10"].qty, 20)
  CloseBank() OpenBank() Eq(ns.KnownTabs()[2].protected, false, "your pick stays")
  AutoStoreGuildBankItem(2, 1) W.Advance(5) Eq(#ns.Guild().lots, 1)
end)

Test("taking items out by hand is logged, and putting them back too", function()
  local ns = Reset() ns.Guild().autoTag = false
  local function Rows()
    local t = {} for _, r in ipairs(ns.db.journal) do t[#t + 1] = r.type .. " " .. r.qty end
    return table.concat(t, ", ")
  end
  W.bank, W.reserve = { { id = ORE, qty = 20 } }, { { id = FLASK, qty = 5 } }
  W.log = { Dep("Mirelle", ORE, 20, 1) }
  OpenBank() W.Fire("GUILDBANKLOG_UPDATE")
  AutoStoreGuildBankItem(1, 1) W.Advance(5) Eq(Rows(), "Withdrawn 20") Eq(ns.db.journal[1].donor, "Mirelle")
  Eq(#ns.Guild().lots, 0)
  W.Deposit(1) W.Advance(5) Eq(Rows(), "Withdrawn 20, Put back 20")
  W.bags[3] = { id = SWORD, qty = 1 } W.Fire("BAG_UPDATE_DELAYED") W.Advance(5) W.Deposit(3) W.Advance(5)
  Eq(#ns.db.journal, 2, "a new donation isn't a put-back")
  AutoStoreGuildBankItem(2, 1) W.Advance(5) Eq(ns.db.journal[3].note, "Reserved or protected") Eq(#ns.Guild().lots, 0)
  AutoStoreGuildBankItem(1, 1) W.Advance(5) ns.TagFromBags(W.Link(ORE)) W.Deposit(2) W.Advance(5)
  Eq(Rows(), "Withdrawn 20, Put back 20, Withdrawn 5, Withdrawn 20, Taken 20, Returned 20")
  Eq(ns.OwedToGuild(), 0) ns.DiscordReport("all") ns.BuildExport() ns.ShowTab("ledger")
end)

Test("a sale whose item hasn't loaded is booked once, under its name", function()
  local ns = Tagged({ ORE, 20 }) PostOre(20, 100)
  W.SaleMail("Copper Ore", 20, 2000, 100, 200) local mail = W.inbox[1]
  mail.invoice[2], mail.subject = "", "Auction successful: " Mail() Eq(#ns.db.seenMail, 0)
  mail.invoice[2] = "Copper Ore" W.Advance(1.5) Eq(ns.OwedToGuild(), 1900)
  mail.invoice[2], mail.subject = "", "Auction successful: Copper Ore (20)" ns = Load(ns.db) Mail() W.Advance(5)
  Eq(ns.OwedToGuild(), 1900)
  Eq(#ns.db.seenMail, 1) Eq(ns.Totals("personal").sales, 0)
end)

-- a stand-in with the calls DaylightUI's API.md documents, and nothing else
local function FakeDaylight(broken)
  local made = { sizes = {} }
  local function Make(kind) return function(parent, text)
    if broken == kind then error("changed") end
    made[kind] = (made[kind] or 0) + 1
    local w = CreateFrame("Button", nil, parent)
    w.text = w:CreateFontString() w.text:SetText(type(text) == "string" and text or "") w.kind, w.parent = kind, parent
    return w
  end end
  local function With(kind, add) return function(...) local w = Make(kind)(...) add(w, ...) return w end end
  local function Text(parent, size) made.sizes[size] = true return Make("Text")(parent) end
  local API = { major = 1, minor = 32, Skin = function() made.Skin = true end, Text = Text,
    Accent = function() return 0.6, 0.8, 0.5 end,
    Button = With("Button", function(b) function b.SetOff(off) b:SetEnabled(not off) end end),
    Close = Make("Close"), Rule = Make("Rule"), MainButton = function(b) made.main = made.main or b end,
    Tab = With("Tab", function(b) function b.Pick(on) b.picked = on end end),
    Chip = With("Chip", function(b) function b.SetOn(on) b.on = on end end),
    Switch = With("Switch", function(b) function b.SetOn(on) b.on = on end end),
    Input = With("Input", function(b, _, o) function b.Type(t) b:SetText(t) o.onChange(tostring(t)) end end),
    Money = With("Money", function(b) b.c = 0 function b.Set(c) b.c = c end function b.Copper()
    return b.c end made.money = b end),
    Scroll = With("Scroll", function(b) function b.Update() end end),
    Colors = function() return { VALUE = { 1, 1, 1 }, LABEL = { 1, 1, 1 }, OFF = { 1, 1, 1 } } end,
    Font = function() return "font" end, On = function() made.On = (made.On or 0) + 1 end }
  DaylightUI = { API = API }
  return made
end

Test("the sweating face is left of the title, in both looks", function()
  for _, daylight in ipairs({ false, true }) do
    if daylight then FakeDaylight() end
    W.textures = {} Reset().ShowTab("ledger") local face
    for _, t in ipairs(W.textures) do if t.parent == SweatyGuildAccountantFrame and t.texture then face = t end end
    assert(face.texture:find("SweatyGuildAccountant\\icon", 1, true)) Eq(face.point[1], "RIGHT")
    Eq(face.point[2].text, "Sweaty Guild Accountant") Eq(face.point[3], "LEFT")
  end
  DaylightUI = nil
end)

Test("the minimap button opens the window, and can be hidden", function()
  local ns = Reset() W.Fire("PLAYER_LOGIN") local own = SweatyGuildAccountantMinimapButton
  Eq(own.shown, true) own.scripts.OnEnter(own) own:Click() Eq(SweatyGuildAccountantFrame.shown, true) own:Click()
  Eq(SweatyGuildAccountantFrame.shown, false)
  W.cursor = { 0, 50 } own.scripts.OnDragStart() own.scripts.OnUpdate() own.scripts.OnDragStop()
  Eq(ns.db.settings.minimap.minimapPos, 90)
  SlashCmdList.SWEATYGUILDACCOUNTANT("minimap") Eq(own.shown, false)
  ns = Load(ns.db) W.Fire("PLAYER_LOGIN") Eq(SweatyGuildAccountantMinimapButton.shown, false, "stays hidden")
  SlashCmdList.SWEATYGUILDACCOUNTANT("minimap") Eq(SweatyGuildAccountantMinimapButton.shown, true)
end)

Test("the minimap button stays off LibDBIcon's list, or a second collector empties its slot", function()
  LibStub = function() error("asked for a library", 0) end
  local ok, err = pcall(function()
    Reset() W.Fire("PLAYER_LOGIN")
    Eq(SweatyGuildAccountantMinimapButton.shown, true)
  end)
  LibStub = nil
  if not ok then error(err, 0) end
end)

Test("DaylightUI's look: every tab, and selling through its controls", function()
  local made = FakeDaylight()
  local ns = Tagged({ ORE, 20 }, { SWORD, 1 })
  W.Control("Match DaylightUI").setting.SetValue(false) Eq(ns.db.settings.daylight, false)
  W.Control("Match DaylightUI").setting.SetValue(true)
  W.market = { [ORE] = { { 100 } }, [SWORD] = { { 9000 } } }
  OpenAH() for _, id in ipairs({ "bank", "ledger", "report", "mybank", "sell" }) do ns.ShowTab(id) end
  W.OpenPage("Blizzard auction data")
  ns.StartSale("10") W.Advance(1) ns.Refresh()
  Eq(made.money.c, 95) made.money.scripts.OnUpdate() Eq(ns.sale.edited, nil, "filling isn't typing")
  made.money.c = 80 made.money.scripts.OnUpdate() Eq(ns.sale.unit, 80)
  made.main:Click() W.Advance(1) Eq(W.posts[1].unit, 80)
  for _, f in ipairs(W.frames) do if f.scripts.OnEnter then f.scripts.OnEnter(f) end end
  local switches = {}
  for _, f in ipairs(W.frames) do if f.kind == "Switch" then table.insert(switches, f) end end
  local held
  for _, f in ipairs(switches) do if f.parent and f.parent.item and f.parent.item.key == "20" then held = f end end
  Eq(held.checked, true) held:Click() Eq(ns.OnHold("20"), true)
  DaylightUI = nil
end)

Test("the buttons under the list are for the row you click", function()
  for _, daylight in ipairs({ false, true }) do
    if daylight then FakeDaylight() end
    local ns = Tagged({ ORE, 20 }, { SWORD, 1 }) W.frames = {} ns.RedrawWindow() ns.ShowTab("sell")
    Eq(Under("Sell all").enabled, false) Eq(Under("Untrack"), nil) Eq(Under("Cancel"), nil)
    Clicks(RowOf("Copper Ore")) assert(Under("Untrack")) assert(Under("Not a guild item"))
    Eq(RowOf("Copper Ore").tint.shown, true) Eq(RowOf("Sword of Testing").tint.shown, false)
    Clicks(RowOf("Sword of Testing")) assert(Under("Untrack")) Eq(RowOf("Copper Ore").tint.shown, false)
    -- a second click lets go
    Clicks(RowOf("Sword of Testing")) Eq(Under("Untrack"), nil) Eq(RowOf("Sword of Testing").tint.shown, false)
    -- what you do most is on each row. not at the auction house, or on hold: nothing to list
    local auction = RowOf("Sword of Testing").auction Eq(auction.enabled, false)
    Eq(TipOf(auction), "List it on the auction house\nYou see the price first. Needs the auction house open.")
    Clicks(RowOf("Sword of Testing")) W.market = { [SWORD] = { { 9000 } } } OpenAH()
    Eq(auction.enabled, true) ns.SetHold("20", true) ns.Refresh() Eq(auction.enabled, false)
    ns.SetHold("20", false) ns.Refresh() auction:Click() W.Advance(1) Eq(ns.sale.key, "20")
    -- the panel is open: its row stays lit, and the buttons make room
    Eq(RowOf("Sword of Testing").tint.shown, true) Eq(Under("Untrack"), nil)
    ns.PostSale() W.Advance(1) Eq(Under("Untrack"), nil)
    Eq(Under("Not a guild item"), nil, "click it first") Eq(RowOf("Sword of Testing"), nil, "not here any more")
    Pick("Listed") Clicks(RowOf("Sword of Testing")) assert(Under("Not a guild item"))
    local cancel = Under("Cancel") Eq(cancel.parent, RowOf("Sword of Testing"))
    Eq(cancel.enabled, true) CloseAH() W.Advance(1) Eq(cancel.enabled, false) Eq(Under("Cancel (Open AH)"), cancel)
    OpenAH() W.Advance(1) Eq(Under("Cancel (Open AH)"), nil) Eq(cancel.enabled, true) CloseAH()
    -- only for what this character listed itself
    ns.db.auctions[1].char = "Somebody Else" ns.Refresh() Eq(Under("Cancel"), nil)
    DaylightUI = nil
  end
end)

Test("filters: how many there are, and only those in the list", function()
  local ns = Tagged({ ORE, 20 }, { SWORD, 1 }, { FLASK, 5 }) W.frames, W.texts = {}, {} ns.RedrawWindow()
  W.market = { [ORE] = { { 100 } }, [SWORD] = { { 9000 } } } OpenAH()
  for _, key in ipairs({ "10", "20" }) do ns.StartSale(key) W.Advance(1) ns.PostSale() W.Advance(1) end
  local function List()
    local t = {}
    for _, name in ipairs({ "Copper Ore", "Sword of Testing", "Flask of Tests" }) do
      if RowOf(name) then t[#t + 1] = name end
    end
    return table.concat(t, ", ")
  end
  ns.ShowTab("sell") Eq(List(), "Flask of Tests", "what's still to sell") Eq(Under("All"), nil)
  assert(Says("2 listed"))
  local both = 0 for _, i in ipairs(ns.SellList()) do both = both + (i.stage == "listed" and i.total or 0) end
  assert(Says(ns.Money(both) .. " if it all sells"), "after the cut")
  Under("Listed 2"):Click() Eq(List(), "Copper Ore, Sword of Testing") Under("To sell 1"):Click()
  Eq(List(), "Flask of Tests") Under("Listed 2"):Click()
  Eq(Under("Whose is it?"), nil, "nothing in it") Eq(Under("Check your mail"), nil) assert(Under("Undercut 0"))
  -- what you clicked is gone from the list, so are its buttons
  Under("To sell 1"):Click() Clicks(RowOf("Flask of Tests")) assert(Under("Untrack"))
  Under("Listed 2"):Click() Eq(Under("Untrack"), nil)
  -- a filter that goes away again takes you back to what's still to sell
  W.Advance(90000) ns.Refresh() Under("Check your mail 2"):Click() Eq(List(), "Copper Ore, Sword of Testing")
  W.BackMail("expired", "Copper Ore", 20) W.BackMail("expired", "Sword of Testing", 1) Mail() W.Advance(1)
  Eq(Under("Check your mail"), nil) Eq(List(), "Copper Ore, Sword of Testing, Flask of Tests")
  assert(Says("Nothing listed"))
  -- the bank: by advice
  W.bank, W.reserve = { { id = ORE, qty = 20 }, { id = FLASK, qty = 5 } }, nil OpenBank() ns.ShowTab("bank")
  Eq(List(), "Copper Ore, Flask of Tests") assert(Says("2 items")) Under("Reserve it 1"):Click()
  Eq(List(), "Flask of Tests")
  assert(Says("1 item"))
end)

Test("what vendors refuse only goes to the auction house, whatever its vendor price says", function()
  local WRIT, RELIC, SCRAP = 21, 22, 23
  W.items[WRIT] = { "Written Order", 3, 10, 1, 1, 0, 8 }
  W.items[RELIC], W.items[SCRAP] = { "Old Relic", 2, 0, 1, 1717, 15, 0 }, { "Gray Scrap", 0, 0, 5, 0, 15, 0 }
  W.items[WRIT].refused, W.items[RELIC].refused = true, true
  local prices = { [WRIT] = 1, [RELIC] = 900, [SCRAP] = 5000, [SWORD] = 1 }
  Auctionator = { API = { v1 = { GetAuctionAgeByItemLink = function() return 0 end,
    GetAuctionPriceByItemLink = function(_, link) return prices[tonumber(link:match("item:(%d+)"))] end } } }
  local ns = Tagged({ WRIT, 1 }, { SWORD, 1 }) W.frames, W.texts = {}, {} ns.RedrawWindow()
  W.bank = { { id = WRIT, qty = 1 }, { id = RELIC, qty = 1 }, { id = SCRAP, qty = 5 }, { id = SWORD, qty = 1 } }
  local function Check(name, columns, advice)
    local row = RowOf(name)
    Eq(row.item.advice, advice, name) Eq(InCell(row, columns.Vendor) ~= "-", advice == "Vendor it!", name)
    local said, one, two = {}, GameTooltip.AddLine, GameTooltip.AddDoubleLine
    GameTooltip.AddLine = function(_, l) said[l] = true end GameTooltip.AddDoubleLine = GameTooltip.AddLine
    row.scripts.OnEnter(row) GameTooltip.AddLine, GameTooltip.AddDoubleLine = one, two
    Eq(said["Vendors won't buy it."], advice ~= "Vendor it!" or nil, name)
    Eq(said["Vendor pays, each"], advice == "Vendor it!" or nil, name)
    return row
  end
  OpenBank() ns.ShowTab("bank") BankTab("All"):Click()
  for _, name in ipairs({ "Written Order", "Old Relic", "Gray Scrap" }) do Check(name, BANK, "Auction it") end
  Check("Sword of Testing", BANK, "Vendor it!")
  -- the button too, and "Sell all queued" doesn't leave it for a vendor
  W.market = { [WRIT] = { { 1 } }, [SWORD] = { { 1 } } }
  CloseBank() OpenAH() ns.ShowTab("sell") Pick("To sell")
  for _ = 1, 2 do
    Eq(Visible(Check("Written Order", SELL, "Auction it").vendor), false)
    Eq(Visible(Check("Sword of Testing", SELL, "Vendor it!").vendor), true)
    Eq(tContains(ns.Queue(), "21"), true) ns.StartSale("21") W.Advance(2)
    Eq(ns.VendorPaysMore("21"), false) assert(not (ns.SaleSummary().warning or ""):find("vendor")) ns.CancelSale()
  end
  -- a click on it at a vendor doesn't count as sold
  W.prints = {} CloseAH() W.Fire("MERCHANT_SHOW") C_Container.UseContainerItem(0, 1) W.Advance(6)
  Eq(ns.InHand("21"), 1) Eq(#W.prints, 0, W.prints[1]) W.Fire("MERCHANT_CLOSED")
  -- deposits still go by the price in the game's data. and a tooltip that's still loading says nothing about it
  Eq(ns.BasePrice(W.Link(RELIC)), 1717) Eq(ns.VendorPrice(W.Link(RELIC)), 0)
  local Read = C_TooltipInfo.GetHyperlink
  C_TooltipInfo.GetHyperlink = function() return { lines = { { type = 0, leftText = RETRIEVING_ITEM_INFO } } } end
  Eq(ns.VendorPrice(W.Link(ORE)), 5) C_TooltipInfo.GetHyperlink = Read Eq(ns.VendorPrice(W.Link(ORE)), 5)
  Auctionator = W.auctionator for id = WRIT, SCRAP do W.items[id] = nil end
end)

Test("Vendor it on each row still to sell", function()
  for _, daylight in ipairs({ false, true }) do
    if daylight then FakeDaylight() end
    W.items[90] = { "Worthless Thing", 1, 0, 1, 0, 7, 0 }
    local ns = Tagged({ ORE, 20 }, { SWORD, 1 }, { FLASK, 5 }, { 90, 1 }) W.frames = {} ns.RedrawWindow()
    ns.SetHold("30", true) ns.ShowTab("sell")
    local function Can() local t = {}
      for _, name in ipairs({ "Copper Ore", "Sword of Testing", "Flask of Tests", "Worthless Thing" }) do
        local row = RowOf(name)
        t[#t + 1] = not row and "gone" or not Visible(row.vendor) and "-" or row.vendor.enabled and "yes" or "gray"
      end
      return table.concat(t, " ")
    end
    Eq(Can(), "gray gray gray -", "nobody buys the last one")
    Eq(TipOf(RowOf("Copper Ore").vendor), "Sell all of it to a vendor\nNeeds a vendor open. Buy it back to undo.")
    W.Fire("MERCHANT_SHOW") W.Advance(1) Eq(Can(), "yes yes gray -", "one is on hold")
    -- no need to click the row first. it asks, and the others stay
    RowOf("Copper Ore").vendor:Click() Eq(ns.InHand("10"), 20) W.Accept() W.Advance(6)
    Eq(ns.InHand("10"), 0) Eq(ns.InHand("20"), 1) Eq(Can(), "gone yes gray -") Eq(ns.OwedToGuild(), 100)
    BuybackItem(1) W.Advance(1) Eq(Can(), "yes yes gray -", "bought back")
    -- not in your bags
    W.bags[2] = nil W.Fire("BAG_UPDATE_DELAYED") W.Advance(1) Eq(Can(), "yes gray gray -")
    W.Fire("MERCHANT_CLOSED") W.Advance(1) Eq(Can(), "gray gray gray -")
    -- a listed one has Cancel there
    PostOre(20, 100) W.Advance(1) Pick("Listed") Eq(Visible(RowOf("Copper Ore").vendor), false)
    Eq(Visible(RowOf("Copper Ore").cancel), true)
    -- every filter works with a vendor open
    W.bags[9] = { id = JUNK, qty = 1 } W.Fire("MERCHANT_SHOW") W.Advance(1)
    Eq(Visible(RowOf("Copper Ore").vendor), false) Pick("Undercut") Pick("Sold")
    Pick("My bag") Eq(Visible(RowOf(W.items[JUNK][1]).vendor), true)
    W.Fire("MERCHANT_CLOSED") W.items[90] = nil DaylightUI = nil
  end
end)

-- how long that has been in the guild bank, as the page says it
local function InBank(ns, name)
  ns.ShowTab("bank") ns.Refresh()
  return InCell(RowOf(name or "Copper Ore"), BANK.InBank)
end

Test("In bank: how long the oldest one is there, whoever had it out for a bit", function()
  local function After(qty, ...)
    local ns = Reset() W.frames, W.texts = {}, {} ns.RedrawWindow()
    W.bank, W.log = { { id = ORE, qty = qty } }, { ... } OpenBank() W.Fire("GUILDBANKLOG_UPDATE")
    return InBank(ns)
  end
  local gave, more = Dep("Mirelle", ORE, 5, 9), Dep("Mirelle", ORE, 3, 0, 5)
  Eq(After(5, gave), "9 days") Eq(After(8, gave, more), "9 days", "more of it doesn't make it younger")
  local tip = TipOf(RowOf("Copper Ore")) assert(tip:find("Mirelle (8)=" .. date("%b %d", W.now - 9 * 86400), 1, true), tip)
  local function Took(...) return Dep("Hrothgar", ORE, 5, ...) end
  Eq(After(3, gave, more, Took(0, 3, "withdraw")), "9 days", "what went in last leaves first")
  Eq(After(5, gave, Took(2, 0, "withdraw"), Took(0, 1)), "9 days", "put back")
  Eq(After(5, gave, Took(2, 0, "withdraw"), Dep("Tolvar", ORE, 5, 0, 1)), "1 hour", "not the same ones")
end)

Test("In bank: longest first when you click it, and the hover says what the + means", function()
  local ns = Reset() W.frames, W.texts = {}, {} ns.RedrawWindow()
  W.bank = { { id = ORE, qty = 5 }, { id = SWORD, qty = 1 }, { id = FLASK, qty = 2 } }
  W.log = { Dep("Mirelle", SWORD, 1, 6), Dep("Mirelle", ORE, 5, 4), Dep("Mirelle", FLASK, 1, 1) }
  OpenBank() W.Fire("GUILDBANKLOG_UPDATE") ns.ShowTab("bank")
  Eq(InBank(ns, "Flask of Tests"), "6+ days", "one of the two is from before the log")
  local title for _, t in ipairs(W.texts) do if t.text == "In bank" and Visible(t) then title = t.parent end end
  assert(TipOf(title):find("collecting dust.*2%+ days: at least that long"))
  local function List()
    local names = {}
    for _, f in ipairs(W.frames) do if f.cells and f.item and Visible(f) then names[#names + 1] = f.item.name end end
    return table.concat(names, ", ")
  end
  title:Click() Eq(List():match("[^,]+$"), " Copper Ore")
  title:Click() Eq(List():match("^[^,]+"), "Copper Ore")
end)

Test("In bank: with lines missing in the log, only what we know for sure", function()
  local ns = Reset() W.frames, W.texts = {}, {} ns.RedrawWindow()
  W.bank = { { id = ORE, qty = 5 } } W.log = { Dep("Bilbo", SWORD, 1, 0, 0, "withdraw") }
  local start = W.now OpenBank() W.Fire("GUILDBANKLOG_UPDATE") W.Advance(6) CloseBank()
  Eq(ns.Guild().bank[1].since["10"] <= start + 6, true)
  -- ten days later a lot has happened, and the game only has the last 25 lines. the sword came in before those
  W.now = W.now + 10 * 86400 W.log = {}
  for i = 1, 25 do W.log[i] = Dep("Mirelle", FLASK, 1, 2) end
  W.bank = { { id = ORE, qty = 5 }, { id = SWORD, qty = 1 }, { id = FLASK, qty = 25 } }
  OpenBank() W.Fire("GUILDBANKLOG_UPDATE") W.Advance(6)
  Eq(InBank(ns, "Sword of Testing"), "2+ days", "not 10, it wasn't there then") Eq(InBank(ns, "Flask of Tests"), "2 days")
  Eq(InBank(ns), "10+ days", "it was there on both visits") CloseBank()
  -- and the same again. now the last visit saw the sword too
  W.now = W.now + 7 * 86400 for i = 1, 25 do W.log[i] = Dep("Mirelle", FLASK, 1, 1) end
  W.bank[3].qty = 50 OpenBank() W.Fire("GUILDBANKLOG_UPDATE") W.Advance(6)
  Eq(InBank(ns, "Sword of Testing"), "7+ days") Eq(InBank(ns), "17+ days")
  -- away from the bank and after an update it's the same
  CloseBank() Eq(InBank(ns), "17+ days")
  local db, look = CopyTable(ns.db), ns.Guild().bank[1].t
  for _, guild in pairs(db.guilds) do guild.bank[1].since = nil end
  W.frames, W.texts = {}, {} ns = Load(db) ns.RedrawWindow()
  W.now = look + 3 * 86400 OpenBank() W.Advance(6) Eq(ns.Guild().bank[1].since["10"], look, "from the last look on")
  Eq(ns.Guild().bank[1].since["10"], ns.Guild().bank[1].since["20"])
end)

Test("Selling only has the columns that say something about what you're looking at", function()
  for _, daylight in ipairs({ false, true }) do
    if daylight then FakeDaylight() end
    W.frames, W.texts = {}, {}
    local ns = Tagged({ ORE, 20 }, { SWORD, 1 }) W.bags[9] = { id = FLASK, qty = 5 }
    local function Title(name)
      for _, f in ipairs(W.frames) do
        if f.label and f.label:GetText() == name and Visible(f) and Visible(f.label) then return f end
      end
    end
    local function Columns()
      local t = {}
      for _, name in ipairs({ "Item", "Qty", "Auction house", "Vendor", "Advice", "Status", "When", "Time left",
        "Sell chance", "Profit", "Donor" }) do t[#t + 1] = Title(name) and name end
      return table.concat(t, ", ")
    end
    ns.ShowTab("sell") Eq(Columns(), "Item, Qty, Auction house, Vendor, Advice, Status, Donor")
    W.market = { [SWORD] = { { 9000 } } } OpenAH() ns.StartSale("20") W.Advance(1) ns.PostSale() W.Advance(3)
    local unit = ns.db.auctions[1].unit
    Pick("Listed 1") Eq(Columns(), "Item, Qty, Auction house, Vendor, Status, Time left, Sell chance, Donor")
    -- undercut: now there's advice too
    W.market[SWORD] = { { 5000 }, { unit, true } } CloseAH() W.Advance(60) OpenAH() W.Advance(5) Pick("Listed 1")
    Eq(Columns(), "Item, Qty, Auction house, Vendor, Advice, Status, Time left, Sell chance, Donor")
    Eq(InCell(RowOf("Sword of Testing"), SELL.Advice), "|cffff9966Wait|r", "just one, so maybe bait")
    Pick("My bag 1") Eq(Columns(), "Item, Qty, Auction house, Vendor, Advice, Status, Donor", "the same as To sell")
    W.SaleMail("Sword of Testing", 1, unit, 0, 50) Mail() W.Advance(1) Pick("Sold 1")
    Eq(Columns(), "Item, Qty, Auction house, Status, When, Donor") Pick("To sell 1")
    -- sorted by a column that isn't there everywhere
    Title("Vendor"):Click() for _, f in ipairs({ "Sold 1", "My bag 1", "To sell 1" }) do Pick(f) end
    ns.Untrack(ns.SellList()[1]) W.Advance(1) Eq(Columns(), "")
    assert(daylight or Says("Nothing to sell. Take something out of the guild bank, or sell your own from My bag or My bank."))
    DaylightUI = nil
  end
end)

Test("close to what a vendor pays: it says so on both pages, and you decide how close", function()
  local prices, id = { 1000, 1300, 1329, 1400, 9000 }, 50
  for i in ipairs(prices) do W.items[id + i] = { "Thing " .. i, 2, 20, 1, 1000, 2, 7 } end
  Auctionator = { API = { v1 = { GetAuctionAgeByItemLink = function() return 0 end,
    GetAuctionPriceByItemLink = function(_, link) return prices[tonumber(link:match("item:(%d+)")) - id] end } } }
  local ns = Reset() W.frames, W.texts = {}, {} ns.RedrawWindow() W.bank = {}
  for i in ipairs(prices) do W.bank[i] = { id = id + i, qty = 1 } end
  local want = { { "Vendor it!", "ffffcc66(+5%)" }, { "Vendor...?", "ffffff66(-19%)" },
    { "Auction it", "ff9d9d9d(-21%)" }, { "Auction it", "ff9d9d9d(-25%)" }, { "Auction it", "ff9d9d9d(-88%)" } }
  local function Check(columns)
    for i, w in ipairs(want) do
      local row = RowOf("Thing " .. i)
      Eq(Plain(InCell(row, columns.Vendor)), "10s 0c |c" .. w[2] .. "|r", i)
      assert(InCell(row, columns.Advice):find(w[1] .. "|r", 1, true), i)
    end
  end
  OpenBank() ns.ShowTab("bank") Check(BANK) assert(Under("Vendor...? 1")) assert(Under("Vendor it! 1"))
  assert(TipOf(RowOf("Thing 1")):find("Vendor it! A vendor pays the same or more.", 1, true), TipOf(RowOf("Thing 1")))
  assert(TipOf(RowOf("Thing 2")):find("Vendor...? A vendor pays nearly as much, right away.", 1, true),
    TipOf(RowOf("Thing 2")))
  for i in ipairs(prices) do Take(ns, id + i) end ns.ShowTab("sell") Check(SELL)
  -- your own limit, and none at all
  ns.SetLimit("vendor", 21) want[3] = { "Vendor...?", "ffffff66(-21%)" } ns.Refresh() Check(SELL)
  ns.SetLimit("vendor", 0) want[2], want[3] = { "Auction it", "ff9d9d9d(-19%)" }, { "Auction it", "ff9d9d9d(-21%)" }
  ns.Refresh() Check(SELL)
  Auctionator = W.auctionator for i in ipairs(prices) do W.items[id + i] = nil end
end)

Test("the status says where it is, also in your own bank", function()
  local ns = Tagged({ ORE, 20 }) Eq(Stages(ns), "20 Copper Ore: In your bags")
  W.bags[1].qty = 5 Eq(Stages(ns), "20 Copper Ore: 5 of 20 in your bags")
  W.bags, W.ownBank = {}, { [ORE] = 20 } Eq(Stages(ns), "20 Copper Ore: Not in bags (in your bank)")
  ns.SetHold("10", true) Eq(Stages(ns), "20 Copper Ore: On hold (in your bank)")
  W.ownBank = nil Eq(Stages(ns), "20 Copper Ore: On hold (check mail)")
  ns.SetHold("10", false) Eq(Stages(ns), "20 Copper Ore: Not in bags (check mail)")
end)

Test("best to sell is a stack rank: for a vendor first, then little use to the guild and good money", function()
  local BELT, FANCY, FANG, HORN, SHIELD, HELMET, RECIPE = 21, 22, 23, 24, 25, 26, 27
  local function Things() return {
    [BELT] = { "Plain Belt", 2, 20, 1, 100, 4, 1 }, [FANCY] = { "Fancy Belt", 2, 20, 1, 4000, 4, 1 },
    [FANG] = { "Broken Fang", 0, 0, 5, 30, 15, 0 }, [HORN] = { "Ogre Horn", 1, 0, 1, 5000, 12, 0 },
    [SHIELD] = { "Old Shield", 2, 20, 1, 9000, 4, 6 }, [HELMET] = { "Epic Helmet", 4, 60, 1, 9000, 4, 4 },
    [RECIPE] = { "Rare Recipe", 3, 0, 1, 100, 9, 0 } } end
  for id, item in pairs(Things()) do W.items[id] = item end
  local prices = { [BELT] = 10000, [FANCY] = 10000, [HORN] = 90000, [SHIELD] = 8000, [HELMET] = 990000, [ORE] = 100,
    [RECIPE] = 20000, [FANG] = 990000 }
  Auctionator = { API = { v1 = { GetAuctionAgeByItemLink = function() return 0 end,
    GetAuctionPriceByItemLink = function(_, link) return prices[tonumber(link:match("item:(%d+)"))] end } } }
  local ns = Reset() W.frames, W.texts = {}, {} ns.RedrawWindow()
  W.bank, W.reserve = {}, { { id = BELT, qty = 1 } }
  for i, id in ipairs({ BELT, FANCY, FANG, HORN, SHIELD, HELMET, ORE, RECIPE }) do
    W.bank[i] = { id = id, qty = id == ORE and 20 or 1 }
  end
  OpenBank() ns.ShowTab("bank") BankTab("All"):Click()
  local function List()
    local names = {}
    for _, f in ipairs(W.frames) do if f.cells and f.item and Visible(f) then names[#names + 1] = f.item.name end end
    return table.concat(names, ", ")
  end
  local function Title(text) for _, t in ipairs(W.texts) do if t.text == text and Visible(t) then return t.parent end end end
  -- the same columns whatever you look at
  local function Columns()
    local t = {} for _, name in ipairs({ "#", "Item", "Qty", "Use", "Auction house", "Vendor", "Advice", "In bank", "Donor" }) do t[#t + 1] = Title(name) and name end
    return table.concat(t, " ")
  end
  local columns = Columns() Eq(columns, "Item Qty Use Auction house Vendor Advice In bank Donor")
  for _, filter in ipairs({ "Auction it 4", "Reserve it 2", "Reserved 1", "Vendor it! 2", "Best to sell 6", "All 9" }) do
    Under(filter):Click() Eq(Columns(), columns, filter)
  end
  -- the horn is a quest item, and raiders want the helmet. a vendor pays more for the shield than the auction house
  local tip = TipOf(Under("Best to sell 6")) assert(tip:find("^Best to sell\nWhat the guild"), tip)
  -- the recipe brings the most, but it's more use to the guild than a belt
  Under("Best to sell 6"):Click()
  Eq(List(), "Old Shield, Broken Fang, Fancy Belt, Plain Belt, Rare Recipe, Copper Ore")
  assert(RowOf("Rare Recipe").item.likely > RowOf("Fancy Belt").item.likely)
  local fancy, plain = RowOf("Fancy Belt"), RowOf("Plain Belt")
  Eq(Plain(InCell(fancy, BANK.Vendor)), "40s 0c |cff9d9d9d(-58%)|r") Eq(fancy.item.worth.afterCut, plain.item.worth.afterCut)
  assert(fancy.item.likely > plain.item.likely and fancy.item.likely < 9500) Eq(RowOf("Old Shield").item.likely, 9000)
  Eq(InCell(RowOf("Broken Fang"), BANK.Auction), "-", "junk, so it doesn't matter what somebody lists it for")
  Eq(RowOf("Broken Fang").item.worth.now, nil) Eq(RowOf("Broken Fang").item.advice, "Vendor it!")
  local total = 0
  for _, f in ipairs(W.frames) do if f.cells and f.item and Visible(f) then total = total + math.max(f.item.total or 0, f.item.vendor) end end
  assert(Says("Worth " .. Plain(ns.Coins(total)) .. " after the cut"), "what belongs at a vendor counts for that")
  -- Vendor goes by what you lose at one. junk goes there anyway
  Eq(Plain(InCell(RowOf("Old Shield"), BANK.Vendor)), "90s 0c |cffffcc66(+18%)|r")
  Eq(TipOf(Title("Vendor")), "What a vendor pays for all of it\nNext to it: how much less than at the auction house, "
    .. "after the cut.\nUp to 20% less: Vendor...?\nThe same or more: Vendor it!\n"
    .. "Shift-click to sort by more than one column.")
  Title("Vendor"):Click() Eq(List(), "Broken Fang, Old Shield, Fancy Belt, Copper Ore, Plain Belt, Rare Recipe")
  Title("Vendor"):Click() Eq(List():match("^[^,]+"), "Plain Belt", "99% less, like the recipe")
  ns.Refresh() Eq(List():match("^[^,]+"), "Plain Belt") Title("Vendor"):Click()
  Eq(List(), "Old Shield, Broken Fang, Fancy Belt, Plain Belt, Rare Recipe, Copper Ore", "best first again")
  BankTab("Tab 1"):Click() Under("All 8"):Click()
  Eq(List():match("^[^,]+"), "Epic Helmet") Eq(Columns(), columns)
  -- the chance only shows once there are sales to tell. selling well puts it higher
  assert(not TipOf(RowOf("Plain Belt")):find("Chance to sell"))
  Feed({ [tostring(BELT)] = "10000,3,500,6000" }, {}, W.now)
  local before = RowOf("Plain Belt").item.likely ns.Refresh() plain = RowOf("Plain Belt")
  assert(plain.item.likely > before)
  assert(TipOf(plain):find("Chance to sell=%d+%%"), TipOf(plain))
  -- a price that's low right now moves it down, and quest stuff isn't in there
  local days = {} for day = 1, 5 do days[math.floor(W.now / 86400) - day] = 30000 end
  ns.MyMarket().prices[tostring(FANCY)] = { link = W.Link(FANCY), days = days } ns.Refresh()
  Under("Best to sell 6"):Click() Eq(RowOf("Fancy Belt").item.advice, "Wait")
  Eq(List(), "Old Shield, Broken Fang, Plain Belt, Fancy Belt, Rare Recipe, Copper Ore")
  ns.ToggleSpecial(W.Link(BELT)) ns.Refresh() Eq(RowOf("Plain Belt"), nil) Eq(RowOf("Rare Recipe").item.rank, 4)
  Auctionator = W.auctionator for id in pairs(Things()) do W.items[id] = nil end
end)

Test("crates and writs that are cheap to fill rank higher, by the WaylaidCost addon", function()
  local CHEAP, USUAL, DEAR, WRIT, HARD = 248711, 248693, 248692, 264029, 264078
  local names = { [CHEAP] = "Artisan Fabrics", [USUAL] = "Expert Textiles", [DEAR] = "Expert Ore",
    [WRIT] = "Ornate Spyglass", [HARD] = "Golden Scale Gauntlets" }
  for id, name in pairs(names) do W.items[id] = { name, 2, 0, 1, 0, 0, 8 } end
  Auctionator = { API = { v1 = { GetAuctionAgeByItemLink = function() return 0 end,
    GetAuctionPriceByItemLink = function() return 10000 end } } }
  local prices = { Hide = 1000, Runecloth = 500, Leather = 300, Ore = 900, Spyglass = 5000 }
  local function Order(id, pays, ...) return { itemID = id, name = names[id], quality = 2, pays = pays, bundles = { ... } } end
  local function Pays(order) return order.pays end
  WaylaidCostCrates = { Order(CHEAP, 40, { 40, "Runecloth" }, { 2, "Hide" }), Order(USUAL, 15, { 20, "Leather" }),
    Order(DEAR, 15, { 20, "Ore" }) }
  WaylaidCostWrits = { Order(WRIT, 175, { 1, "Spyglass" }), Order(HARD, 225, { 1, "Gauntlets" }) }
  WaylaidCostEngine = {
    db = {}, GetSnapshot = function() end, FavorReward = Pays, Reputation = Pays,
    ResolveAuctionatorPrices = function() return { books = prices, scannedAt = 0 } end,
    Quote = function(price, qty) return { cost = price and price * qty } end,
  }
  local ns = Reset() W.frames, W.texts = {}, {} ns.RedrawWindow()
  W.bank = {} for id in pairs(names) do W.bank[#W.bank + 1] = { id = id, qty = 1 } end
  OpenBank() ns.ShowTab("bank") Under("Best to sell 5"):Click()
  -- all of them sell for the same. the ore isn't the most expensive to fill in gold, but it is for what you get
  local function Ranks()
    local list = {} for id, name in pairs(names) do list[RowOf(name).item.rank] = name end
    return table.concat(list, ", ")
  end
  Eq(Ranks(), "Artisan Fabrics, Expert Textiles, Ornate Spyglass, Expert Ore, Golden Scale Gauntlets")
  local function Why(id) return Plain(RowOf(names[id]).item.why) end
  Eq(Why(CHEAP), "Cheap to fill, so it sells for more: 2 Hide, 20s 0c.")
  Eq(Why(USUAL), "Costs about the usual to fill: 20 Leather, 60s 0c.")
  Eq(Why(DEAR), "Expensive to fill, so it brings less: 20 Ore, 1g 80s 0c.")
  Eq(Why(HARD), "Hard to fill, nobody sells what goes in it.")
  -- a new scan
  prices.Ore = 1 W.Advance(61) ns.Refresh() Eq(RowOf("Expert Ore").item.rank, 1)
  -- without it, or when it has changed too much, they're like everything else
  for _, engine in ipairs({ { db = {} }, false }) do
    WaylaidCostEngine = engine or nil W.Advance(61) ns.Refresh()
    Eq(Why(DEAR), "Not for raids.") Eq(Ranks():match("^[^,]+"), "Expert Ore", "by item number")
  end
  Auctionator, WaylaidCostCrates, WaylaidCostWrits = W.auctionator, nil, nil
  for id in pairs(names) do W.items[id] = nil end
end)

Test("two text sizes and one button height on every page", function()
  local function EveryPage()
    W.frames, W.texts = {}, {}
    local ns = Tagged({ ORE, 20 })
    W.bank, W.reserve, W.market = { { id = SWORD, qty = 1 } }, {}, { [ORE] = { { 100 } } }
    OpenBank() OpenAH() ns.StartSale("10") W.Advance(1)
    for _, id in ipairs({ "bank", "sell", "ledger", "report", "sort", "mybank" }) do ns.ShowTab(id) end
    W.OpenPage("Blizzard auction data") W.OpenPage("Data") W.OpenPage("Debug")
  end
  local function Keys(t) local k = {} for name in pairs(t) do k[#k + 1] = name end table.sort(k)
  return table.concat(k, " ") end
  EveryPage() local fonts, heights = {}, {}
  for _, t in ipairs(W.texts) do fonts[t.font] = true end
  for _, f in ipairs(W.frames) do if f.template == "UIPanelButtonTemplate" then heights[f.h] = true end end
  -- 16, then 12 in white, gold and gray. the last one is the game's own for how many there are in a stack
  Eq(Keys(fonts), "GameFontDisable GameFontHighlight GameFontHighlightLarge GameFontNormal NumberFontNormal")
  Eq(Keys(heights), "24")
  local made = FakeDaylight() EveryPage() Eq(Keys(made.sizes), "body title") heights = {}
  for _, f in ipairs(W.frames) do
    if (f.kind == "Button" or f.kind == "Chip") and f.parent ~= SweatyGuildAccountantFrame then heights[f.h] = true end
  end
  Eq(Keys(heights), "24") DaylightUI, W.reserve = nil, nil
end)

Test("the ledger says who owes whom next to the pay button, and the filters find each kind of row", function()
  local ns = Tagged({ ORE, 20 }, { SWORD, 1 }) W.frames, W.texts = {}, {} ns.RedrawWindow() ns.ShowTab("ledger")
  local lines, add = {}, GameTooltip.AddLine
  GameTooltip.AddLine = function(_, text) lines[#lines + 1] = text end
  for _, f in ipairs(W.frames) do if f.label and f.label.text == "Troll Toll" then f.scripts.OnEnter(f) end end
  GameTooltip.AddLine = add assert(table.concat(lines, " "):find("its cut and lost deposits"))
  assert(Says("All paid up")) Eq(Under("Pay the homies").enabled, false) Eq(Under("Paid in"), nil, "nothing in it")
  PostOre(20, 100) C_AuctionHouse.PostItem({ slot = 2 }, 2, 1, nil, 10000) W.Advance(1) ns.Refresh()
  assert(Under("Listed 2")) W.SaleMail("Copper Ore", 20, 2000, 100, 200) Mail() W.Advance(1) ns.Refresh()
  assert(Says("You owe the guild 19s 0c")) assert(Says("Guild profit 19s 0c")) assert(Says("1s 0c Troll Toll")) assert(Under("Sold 1"))
  Under("Sold 1"):Click() Eq(RowOf("Sword of Testing"), nil) assert(RowOf("Copper Ore"))
  W.Advance(90000) W.BackMail("expired", "Sword of Testing", 1) Mail() W.Advance(1) ns.Refresh()
  Under("Lost deposits 1"):Click() assert(RowOf("Sword of Testing")) assert(Says("You owe the guild 18s 50c"))
  OpenBank() ns.ShowTab("ledger") Eq(Under("Pay the homies").enabled, true) Under("Pay the homies"):Click()
  Under("Click to confirm"):Click() W.Advance(6) ns.Refresh() assert(Says("All paid up"))
  assert(Says("Guild profit 18s 50c")) assert(Says("1s 50c Troll Toll   ·   18s 50c paid in"))
  Under("Paid in 1"):Click() Eq(RowOf("Copper Ore"), nil) Eq(RowOf("Sword of Testing"), nil)
  -- crossed out after paying: the guild has too much
  for _, r in ipairs(ns.db.journal) do if r.type == "Sale" then ns.Strike(r) end end W.Advance(1) ns.Refresh()
  assert(Says("The guild owes you 19s 0c")) assert(Under("Gimmie ma money"))
  Under("My own"):Click() assert(Says("Your own profit 0c"))
  Eq(Says("The guild owes you 19s 0c"), false)
  local totals = ns.Totals ns.Totals = function() return { net = 5000, cut = 300, fees = 50, paid = 0 } end ns.Refresh()
  assert(Says("Your own profit 50s 0c")) assert(Says("3s 50c Troll Toll")) ns.Totals = totals
  Eq(Under("Gimmie ma money"), nil) Under("The guild's"):Click() assert(RowOf("Copper Ore"))
  -- a long history: the newest 200
  local r = ns.db.journal[1] for i = 1, 300 do ns.db.journal[#ns.db.journal + 1] = CopyTable(r) end
  ns.Refresh() local n = 0 for _, f in ipairs(W.frames) do if f.cells and f.item and Visible(f) then n = n + 1 end end
  Eq(n, 200)
end)

Test("the bank tabs hang on the outside of the window, only where you see the bank", function()
  local count, info, wide = GetNumGuildBankTabs, GetGuildBankTabInfo, UIParent.GetWidth
  for _, daylight in ipairs({ false, true }) do
    if daylight then FakeDaylight() end
    local ns = Reset() W.frames, W.texts = {}, {} ns.RedrawWindow() ns.ShowTab("ledger")
    local f = SweatyGuildAccountantFrame function f:SetClampRectInsets(_, right) self.beside = right end
    for i = 1, 60 do W.items[1000 + i] = { "Pattern: A Thing With a Name " .. i, 1, 0, 1, 5, 7, 7 }
      W.bank[i] = { id = 1000 + i, qty = 1 } end
    GetNumGuildBankTabs = function() return 8 end
    GetGuildBankTabInfo = function(tab) return tab == 7 and "A really long name" or "Tab " .. tab, 1, true, true, 10, -1 end
    OpenBank()
    for _, screen in ipairs({ 1366, 1024 }) do
      function UIParent:GetWidth() return screen end
      for _, page in ipairs({ "bank", "sort" }) do
        ns.ShowTab(page) local first, last = BankTab(page == "bank" and "All" or "Tab 1"), BankTab("Tab 8")
        local side = last.parent Eq(side.parent, f) Eq(side.point[2], f) Eq(side.point[3], "TOPRIGHT")
        Eq(first.w, last.w) Eq(BankTab("A really long name").w, last.w) assert(last.w <= 120 and last.w + 16 <= side.w)
        assert(24 - last.point[3] + 8 <= side.h, side.h) assert(side.h - side.point[5] <= f.h)
        -- all of it stays on the screen
        assert(f.beside >= side.w) assert(f.w + f.beside <= screen - 20, f.w)
      end
      for _, page in ipairs({ "sell", "ledger", "report" }) do
        ns.ShowTab(page) Eq(BankTab("Tab 1"), nil, page) Eq(f.beside, 0, page)
      end
    end
    GetNumGuildBankTabs, GetGuildBankTabInfo, UIParent.GetWidth, DaylightUI = count, info, wide, nil
    CloseBank() for i = 1, 60 do W.items[1000 + i] = nil end
  end
  Reset().ShowTab("bank") Eq(BankTab("All"), nil, "never seen the bank")
end)

Test("the bank tab you pick counts for Guild bank and Sort bank", function()
  local ns = Reset() W.frames, W.texts = {}, {} ns.RedrawWindow()
  W.bank, W.reserve = { { id = ORE, qty = 20 } }, { { id = FLASK, qty = 5 } } OpenBank()
  local function Picked()
    local names = {} for _, f in ipairs(W.frames) do
      if f.tab and Visible(f) and f.enabled == false then names[#names + 1] = f.tab.name end
    end
    return table.concat(names, " ")
  end
  ns.ShowTab("bank") BankTab("All"):Click() assert(RowOf("Copper Ore")) assert(RowOf("Flask of Tests"))
  -- sorting goes one tab at a time: the one the bank shows, until you pick one
  ns.ShowTab("sort") Eq(BankTab("All"), nil) Eq(Picked(), "Tab 1") ns.ShowTab("bank") Eq(Picked(), "All")
  BankTab("Reserve"):Click() Eq(RowOf("Copper Ore"), nil) ns.ShowTab("sell") ns.ShowTab("sort") Eq(Picked(), "Reserve")
  BankTab("Tab 1"):Click() ns.ShowTab("bank") Eq(Picked(), "Tab 1") Eq(RowOf("Flask of Tests"), nil)
  assert(RowOf("Copper Ore")) ns.RedrawWindow() Eq(Picked(), "Tab 1", "with another look")
  BankTab("All"):Click() assert(RowOf("Flask of Tests"))
end)

Test("the window opens on the first bank tab you can sell from, and what you pick stays until you close it", function()
  for _, daylight in ipairs({ false, true }) do
    if daylight then FakeDaylight() end
    local info, count, ns = GetGuildBankTabInfo, GetNumGuildBankTabs, Reset() W.frames, W.texts = {}, {}
    local function Picked()
      for _, f in ipairs(W.frames) do
        if f.tab and Visible(f) and (f.picked or f.enabled == false) then return f.tab.name end
      end
    end
    local function Close() SweatyGuildAccountantFrame:Hide() end
    GetNumGuildBankTabs = function() return 4 end
    GetGuildBankTabInfo = function(tab)
      return ({ "reserve", "Officers", "Loot", "More loot" })[tab], 1, true, true, tab == 2 and 0 or 10, -1
    end
    W.bank = { { id = ORE, qty = 20 } } OpenBank() Eq(Picked(), "Loot", "not protected, not locked")
    BankTab("reserve"):Click() Eq(Picked(), "reserve") W.Advance(5) ns.Refresh() Eq(Picked(), "reserve")
    -- still yours on another page, with the settings open in between, in the other look, or back at the bank
    ns.ShowTab("ledger") ns.ShowTab("bank") Eq(Picked(), "reserve")
    ns.OpenSettings() SettingsPanel:Hide() SettingsPanel.scripts.OnHide(SettingsPanel) W.Advance(0)
    Eq(Picked(), "reserve")
    ns.RedrawWindow() Eq(Picked(), "reserve") CloseBank() OpenBank() Eq(Picked(), "reserve")
    -- every way to open it starts over
    Close() ns.ToggleWindow() Eq(Picked(), "Loot") BankTab("All"):Click() Eq(Picked(), "All")
    Close() CloseBank() OpenBank() Eq(Picked(), "Loot") BankTab("All"):Click()
    Close() ns.ShowReport("receipt", "all") ns.ShowTab("bank") Eq(Picked(), "Loot")
    BankTab("More loot"):Click() Close() ns.db.settings.openOn.byHand = "bank:All" ns.ToggleWindow()
    Eq(Picked(), "Loot")
    -- away from the bank too
    Close() CloseBank() ns.ToggleWindow() Eq(Picked(), "Loot")
    -- nothing to sell from
    for tab = 3, 4 do ns.ProtectTab(tab, true) end W.Advance(1) Eq(Picked(), "All")
    GetGuildBankTabInfo, GetNumGuildBankTabs, DaylightUI = info, count, nil
  end
end)

-- where a column starts, and where what's in it ends. the game draws a coin wider than it counts it
local function Ends(row, i)
  local last = 0
  for _, text in ipairs(row.cells[i]) do
    if text.text ~= "" then
      local _, coins = tostring(text.text):gsub("|A", "")
      local width = text:GetUnboundedStringWidth()
      local from = text.point[2] + (text.justify == "RIGHT" and text.w - width or 0)
      assert(from >= last, "runs into the one before it: " .. text.text) last = from + width + 2.9 * coins
    end
  end
  return last
end

Test("coins line up, and nothing runs into the next column", function()
  local prices = { 145900, 4550, 60, 21300, 1701 }
  for i, price in ipairs(prices) do W.items[50 + i] = { "Thing " .. i, 2, 20, 1, math.floor(price / 3), 2, 7 } end
  Auctionator = { API = { v1 = { GetAuctionAgeByItemLink = function() return 0 end,
    GetAuctionPriceByItemLink = function(_, link) return prices[tonumber(link:match("item:(%d+)")) - 50] end } } }
  for _, daylight in ipairs({ false, true }) do
    if daylight then FakeDaylight() end
    local ns = Reset() W.frames, W.texts = {}, {} ns.RedrawWindow() W.bank = {}
    for i in ipairs(prices) do W.bank[i], W.bags[i] = { id = 50 + i, qty = i }, { id = 50 + i, qty = 1 } end
    OpenBank() W.Advance(1)
    local function Check(auction)
      local edge = {}
      for i in ipairs(prices) do
        local row, last = RowOf("Thing " .. i), 0
        for c, texts in ipairs(row.cells) do
          if texts[1].shown then
            assert(texts[1].point[2] + 3 > last, c .. " starts before the last one ends")
            last = math.max(last, Ends(row, c))
            for t = 1, #texts - 1 do -- gold, silver, copper
              local right = texts[t].point[2] + texts[t].w
              if texts[t].text ~= "" then Eq(right, edge[c .. "." .. t] or right, c) edge[c .. "." .. t] = right end
            end
          end
        end
        assert(row.tail.point[2] >= last, "the buttons")
      end
      for t = 1, 3 do assert(edge[auction .. "." .. t], t) end
    end
    ns.ShowTab("bank") Check(BANK.Auction) CloseBank() ns.ShowTab("sell", "My bag") Check(SELL.Auction)
    DaylightUI = nil
  end
  for i in ipairs(prices) do W.items[50 + i] = nil end Auctionator = nil
end)

-- where the columns start and how wide they are, by title
local function Columns()
  local at = {}
  for _, f in ipairs(W.frames) do
    if f.label and f.label.text and f.point and f.w and f.h == 18 and Visible(f) then
      at[f.label.text] = f.point[2] .. " " .. f.w
    end
  end
  return at
end

-- a guild with things to sell at every stage, long names and three coins in every price
local LONG = "Schematic: Something Long To Read"
local function Everywhere(daylight)
  if daylight then FakeDaylight() end
  for i = 1, 12 do W.items[60 + i] = { LONG .. " " .. 10 + i, 2, 20, 1, 13579 * i, 2, 7 } end
  Auctionator = { API = { v1 = { RegisterForDBUpdate = function() end, GetAuctionAgeByItemLink = function() return 0 end,
    GetAuctionPriceByItemLink = function(_, link)
      local id = tonumber(link:match("item:(%d+)")) - 60 return id > 0 and 14321 * id * (id % 4 + 1) or 281919 end } } }
  local ns = Tagged({ 61, 1 }, { 62, 1 }, { 63, 1 }, { 64, 1 }) W.frames, W.texts = {}, {} ns.RedrawWindow() W.money = 1e8
  for i = 61, 72 do W.market[i] = { { 987654 } } end OpenAH()
  for _, id in ipairs({ "61", "62", "63" }) do ns.StartSale(id) W.Advance(2) ns.PostSale(true) W.Advance(1) end
  W.SaleMail(W.items[61][1], 1, 987654, 49382, 700) Mail() W.Advance(2)
  local unit = ns.db.auctions[2].unit W.market[62] = { { unit, true } }
  for i = 1, 40 do table.insert(W.market[62], { unit - 123456 + i }) end
  CloseAH() W.Advance(60) OpenAH() W.Advance(9) ns.CheckUndercuts() W.Advance(20) CloseAH()
  for i = 65, 68 do table.insert(W.bags, { id = i, qty = 1 }) end W.Fire("BAG_UPDATE_DELAYED")
  W.log = {} for i = 65, 72 do W.bank[i - 64] = { id = i, qty = 1 } end
  -- your own bank, and something from there on the auction house
  W.ownTabs = { [6] = { { id = 69, qty = 1 }, { id = 70, qty = 1 }, { id = 71, qty = 1 } } } W.OpenOwnBank()
  ns.TakeFromOwnBank("70") W.Advance(1) W.CloseOwnBank() OpenAH()
  ns.StartSale("mine:70") W.Advance(2) ns.PostSale(true) W.Advance(1) CloseAH() OpenBank() W.Advance(1)
  return ns
end
local function Anywhere() Auctionator, DaylightUI = W.auctionator, nil for i = 61, 72 do W.items[i] = nil end end

Test("the columns stay where they are when you pick another filter", function()
  for _, daylight in ipairs({ false, true }) do
    local ns = Everywhere(daylight) local checked = 0
    local function Check(filters, shared)
      local before
      for _, filter in ipairs(filters) do
        Pick(filter) local now = Columns() before = before or now
        for _, title in ipairs(shared) do
          assert(now[title], filter .. " has no " .. title) Eq(now[title], before[title], filter .. ": " .. title)
          checked = checked + 1
        end
      end
    end
    ns.ShowTab("bank") Check({ "All", "Best to sell", "Auction it", "Vendor", "All" },
      { "Item", "Qty", "Use", "Auction house", "Vendor", "Advice", "In bank", "Donor" })
    local shared = { "Item", "Qty", "Auction house", "Vendor", "Advice", "Status" }
    ns.ShowTab("sell") Check({ "To sell", "My bag", "To sell" }, shared) Check({ "Listed", "Undercut" }, shared)
    ns.ShowTab("mybank") Check({ "All", "Best to sell", "Auction it", "All" },
      { "Item", "Qty", "Auction house", "Vendor", "Advice" })
    Eq(checked, 90) Anywhere()
  end
end)

-- the titles you can click, and the arrow and number next to each
local function Titles()
  local found = {}
  for _, f in ipairs(W.frames) do
    if f.label and f.h == 18 and f.point and f.scripts.OnClick and Visible(f) then
      local title = { button = f, name = f.label.text, left = f.point[2], right = f.point[2] + f.w }
      for _, t in ipairs(W.textures) do if t.parent == f then title.arrow = t end end
      for _, all in ipairs({ W.texts, W.frames }) do -- DaylightUI's are frames here
        for _, t in ipairs(all) do if t.parent == f and t ~= f.label then title.number = t end end
      end
      found[#found + 1], found[f.label.text] = title, title
    end
  end
  return found
end
local function ShiftClick(title) W.shift = true title.button:Click() W.shift = false end
-- "Advice v1, Qty ^2": what it's sorted by, as the titles say it
local function SortedBy()
  local by = {}
  for _, t in ipairs(Titles()) do
    if t.arrow.shown then by[#by + 1] = t.name .. " " .. (t.arrow.coords[3] == 0 and "v" or "^") .. t.number.text end
  end
  table.sort(by, function(a, b) return (a:match("%d$") or "") < (b:match("%d$") or "") end)
  return table.concat(by, ", ")
end
local function Names(field)
  local names = {}
  for _, f in ipairs(W.frames) do
    if f.cells and f.item and Visible(f) then names[#names + 1] = tostring(field and f.item[field] or f.item.name) end
  end
  return table.concat(names, " ")
end

Test("click a title to sort, shift-click to sort by more", function()
  for i, item in ipairs({ { "A", 5 }, { "B", 5 }, { "C", 9 }, { "D", 9 }, { "E", 1 } }) do
    W.items[60 + i] = { item[1], 1, 0, 20, item[2], 7, 0 }
  end
  for _, daylight in ipairs({ false, true }) do
    if daylight then FakeDaylight() end
    local ns = Reset() W.frames, W.texts, W.textures = {}, {}, {} ns.RedrawWindow()
    for i, qty in ipairs({ 2, 7, 2, 7, 2 }) do W.bank[i] = { id = 60 + i, qty = qty } end
    OpenBank() ns.ShowTab("bank") Eq(SortedBy(), "Auction house v", "the page's own")
    Titles().Qty.button:Click() Eq(SortedBy(), "Qty v") Eq(Names(), "B D A C E", "the same goes by name")
    ShiftClick(Titles().Item) Eq(SortedBy(), "Qty v1, Item ^2") Eq(Names(), "B D A C E", "names start at A")
    ShiftClick(Titles().Item) Eq(SortedBy(), "Qty v1, Item v2") Eq(Names(), "D B E C A")
    ShiftClick(Titles().Qty) Eq(SortedBy(), "Qty ^1, Item v2") Eq(Names(), "E C A D B")
    ns.Refresh() Eq(Names(), "E C A D B") Eq(SortedBy(), "Qty ^1, Item v2")
    -- the third one takes it out
    ShiftClick(Titles().Qty) Eq(SortedBy(), "Item v") Eq(Names(), "E D C B A")
    ShiftClick(Titles().Item) Eq(SortedBy(), "Auction house v", "back to how it started")
    -- the same without shift, and then it's just that one
    for _, by in ipairs({ "Item ^", "Item v", "Auction house v", "Item ^" }) do
      Titles().Item.button:Click() Eq(SortedBy(), by)
    end
    ShiftClick(Titles().Qty) Eq(SortedBy(), "Item ^1, Qty v2") Titles().Qty.button:Click() Eq(SortedBy(), "Qty ^")
    Eq(Names(), "A C E B D") Titles().Qty.button:Click() Eq(SortedBy(), "Auction house v")
    for _, by in ipairs({ "^", "v", "^" }) do
      Titles()["Auction house"].button:Click() Eq(SortedBy(), "Auction house " .. by, "it only turns around")
    end
    ShiftClick(Titles().Item) Titles().Donor.button:Click() Eq(SortedBy(), "Donor ^", "none of the ones before")
    Eq(TipOf(Titles().Qty.button), "Qty\nShift-click to sort by more than one column.")
    -- the filters all do the same. best to sell only starts with the best
    Pick("Best to sell") Eq(SortedBy(), "Donor ^") for _ = 1, 2 do Titles().Donor.button:Click() end
    Eq(SortedBy(), "") local best = Names()
    for _, by in ipairs({ "Item ^", "Item v", "" }) do Titles().Item.button:Click() Eq(SortedBy(), by) end
    Eq(Names(), best)
    ShiftClick(Titles().Qty) Eq(SortedBy(), "Qty v") Eq(Names(), "D B C A E", "the same goes by what's best")
    ShiftClick(Titles().Qty) ShiftClick(Titles().Qty) Eq(SortedBy(), "") Eq(Names(), best)
    DaylightUI = nil
  end
  for i = 1, 5 do W.items[60 + i] = nil end
end)

Test("advice and donor group the list, whatever you clicked first", function()
  for i, name in ipairs({ "A", "B", "C", "D", "E" }) do W.items[60 + i] = { name, 1, 0, 20, 1, 7, 0 } end
  local prices = { [61] = 90000, [62] = 1000, [63] = 5000, [64] = 1000, [65] = 1000 }
  Auctionator = { API = { v1 = { GetAuctionAgeByItemLink = function() return 0 end, RegisterForDBUpdate = function() end,
    GetAuctionPriceByItemLink = function(_, link) return prices[tonumber(link:match("item:(%d+)"))] end } } }
  local ns = Reset() W.frames, W.texts, W.textures = {}, {}, {} ns.RedrawWindow()
  for i = 1, 5 do W.bank[i] = { id = 60 + i, qty = i } end
  W.log = { Dep("Mirelle", 61, 1, 3, 1), Dep("Brunda", 62, 2, 3, 1), Dep("Brunda", 63, 3, 3, 1), Dep("Mirelle", 64, 4, 3, 1) }
  OpenBank() W.Fire("GUILDBANKLOG_UPDATE") ns.ShowTab("bank")
  -- the page starts with the price, and that sorts what's in a group
  ShiftClick(Titles().Donor) Eq(SortedBy(), "Donor ^") Eq(Names(), "C B A D E", "unknown is last")
  ShiftClick(Titles()["Auction house"]) Eq(SortedBy(), "Donor ^1, Auction house v2") Eq(Names(), "C B A D E")
  ShiftClick(Titles()["Auction house"]) Eq(SortedBy(), "Donor ^1, Auction house ^2") Eq(Names(), "B C D A E")
  Titles().Qty.button:Click() ShiftClick(Titles().Donor) Eq(SortedBy(), "Donor ^1, Qty v2") Eq(Names(), "C B D A E")
  -- two of them go by what you clicked first, and names don't group anything
  ShiftClick(Titles().Advice) Eq(SortedBy(), "Donor ^1, Advice ^2, Qty v3")
  ShiftClick(Titles().Item) Eq(SortedBy(), "Donor ^1, Advice ^2, Qty v3, Item ^4")
  ShiftClick(Titles().Donor) ShiftClick(Titles().Donor) Eq(SortedBy(), "Advice ^1, Qty v2, Item ^3")
  Auctionator = W.auctionator for id in pairs(prices) do W.items[id] = nil end
end)

Test("your own items have your name in blue, and stay apart from what you gave the guild", function()
  for i, name in ipairs({ "A", "B", "C", "D" }) do W.items[60 + i] = { name, 1, 0, 20, 1, 7, 0 } end
  local ns = Reset() W.frames, W.texts, W.textures = {}, {}, {} ns.RedrawWindow()
  for i = 1, 4 do W.bags[i] = { id = 60 + i, qty = i } end
  ns.ShowTab("sell") Pick("My bag 4")
  Eq(InCell(RowOf("A"), SELL.Donor), "|cff33ccffTester|r", "not ticked yet")
  for _, name in ipairs({ "A", "C" }) do RowOf(name).donate:Click() W.Accept() W.Advance(1) end
  for _, name in ipairs({ "B", "D" }) do RowOf(name).queued:Click() W.Advance(1) end
  Pick("To sell 4") Eq(InCell(RowOf("A"), SELL.Donor), "Tester") Eq(InCell(RowOf("B"), SELL.Donor), "|cff33ccffTester|r")
  Titles().Donor.button:Click() ShiftClick(Titles().Qty) Eq(Names(), "C A D B", "the guild's, then yours")
  for i = 1, 4 do W.items[60 + i] = nil end
end)

Test("what reads the same counts as the same, so the next column can sort it", function()
  local ns = Reset() W.frames, W.texts, W.textures = {}, {}, {} ns.RedrawWindow()
  W.bank = { { id = ORE, qty = 5 }, { id = SWORD, qty = 1 }, { id = FLASK, qty = 2 } }
  W.log = { Dep("Mirelle", ORE, 5, 3, 1), Dep("Mirelle", SWORD, 1, 3, 9), Dep("Mirelle", FLASK, 2, 3, 5) }
  OpenBank() W.Fire("GUILDBANKLOG_UPDATE") ns.ShowTab("bank")
  Titles()["In bank"].button:Click() ShiftClick(Titles().Qty)
  Eq(InBank(ns), InBank(ns, "Sword of Testing")) Eq(Names("qty"), "5 2 1")
  ShiftClick(Titles().Qty) Eq(Names("qty"), "1 2 5")
end)

Test("In bank: 3+ days is more than 3 days, and less than 4", function()
  for i, name in ipairs({ "A", "B", "C", "D", "E" }) do W.items[60 + i] = { name, 1, 0, 20, 1, 7, 0 } end
  local ns = Reset() W.frames, W.texts, W.textures = {}, {}, {} ns.RedrawWindow() W.bank = {}
  for i = 1, 5 do W.bank[i] = { id = 60 + i, qty = 1 } end W.reserve = { { id = ORE, qty = 1 } }
  -- the log starts 3 days ago, and B and D were there before that. E is in another tab with an older log
  W.log = { Dep("Mirelle", 61, 1, 3, 2), Dep("Mirelle", 63, 1, 3, 1), Dep("Mirelle", 65, 1, 0, 5) }
  W.log2 = { Dep("Mirelle", ORE, 1, 4) }
  OpenBank() W.Fire("GUILDBANKLOG_UPDATE") ns.ShowTab("bank") BankTab("All"):Click()
  Titles()["In bank"].button:Click() Eq(SortedBy(), "In bank v") Eq(Names(), "Copper Ore B D A C E")
  Eq(InBank(ns, "B"), "3+ days") Eq(InBank(ns, "A"), "3 days") Eq(InBank(ns, "E"), "5 hours")
  Titles()["In bank"].button:Click() Eq(Names(), "E A C B D Copper Ore")
  for i = 1, 5 do W.items[60 + i] = nil end
end)

Test("the page's own order only sorts what's the same in the titles you clicked", function()
  for i, name in ipairs({ "A", "B", "C", "D" }) do W.items[60 + i] = { name, 1, 0, 20, i, 7, 0 } end
  Auctionator = { API = { v1 = { GetAuctionAgeByItemLink = function() return 0 end,
    GetAuctionPriceByItemLink = function(_, link) return 1000 * tonumber(link:match("item:(%d+)")) end } } }
  local ns = Reset() W.frames, W.texts, W.textures = {}, {}, {} ns.RedrawWindow() W.bank = {}
  for i = 1, 4 do W.bank[i] = { id = 60 + i, qty = 1 } end
  W.log = { Dep("Mirelle", 61, 1, 9), Dep("Mirelle", 62, 1, 5, 2), Dep("Mirelle", 63, 1, 5, 1), Dep("Mirelle", 64, 1, 2) }
  OpenBank() W.Fire("GUILDBANKLOG_UPDATE") ns.ShowTab("bank")
  Eq(SortedBy(), "Auction house v") Eq(Names(), "D C B A")
  -- nobody clicked Auction house, so it doesn't count before what you do click
  ShiftClick(Titles()["In bank"]) Eq(SortedBy(), "In bank v") Eq(Names(), "A C B D")
  ShiftClick(Titles()["In bank"]) Eq(SortedBy(), "In bank ^") Eq(Names(), "D C B A")
  ShiftClick(Titles()["In bank"]) Eq(SortedBy(), "Auction house v")
  -- sorted like that again by hand is no different
  Titles().Qty.button:Click() Titles()["Auction house"].button:Click() Eq(SortedBy(), "Auction house v")
  ShiftClick(Titles()["In bank"]) Eq(SortedBy(), "In bank v") Titles()["Auction house"].button:Click()
  Titles()["Auction house"].button:Click() ShiftClick(Titles()["In bank"])
  Eq(SortedBy(), "Auction house ^1, In bank v2") Eq(Names(), "A B C D")
  Auctionator = W.auctionator for i = 1, 4 do W.items[60 + i] = nil end
end)

Test("titles do the same on every page and every filter", function()
  for _, daylight in ipairs({ false, true }) do
    local ns = Everywhere(daylight) W.textures = {} W.frames, W.texts = {}, {} ns.RedrawWindow() local checked = 0
    local starts = { bank = "Auction house v", mybank = "Auction house v", sell = "Auction house v", ledger = "When v",
      ["Best to sell"] = "", Sold = "Status ^" }
    for page, filters in pairs({ bank = { "All", "Best to sell", "Auction it" }, mybank = { "All", "Best to sell" },
      sell = { "To sell", "My bag", "Listed", "Undercut", "Sold" }, ledger = { "All" } }) do
      ns.ShowTab(page)
      for _, filter in ipairs(filters) do
        Pick(filter) local start, order = starts[filter] or starts[page], Names("key")
        Eq(SortedBy(), start, page .. " " .. filter) assert(order ~= "", filter)
        for _, title in ipairs(Titles()) do
          local name = title.name
          for _, Click in ipairs({ function(t) t.button:Click() end, ShiftClick }) do
            local first, orders = nil, {}
            local starting = start:match("^(.*) ") == name
            for click = 1, starting and 2 or 3 do
              Click(Titles()[name]) local by = SortedBy() orders[click] = Names("key")
              if starting then click = click + 1 end
              if click == 1 then first = by assert(by == name .. " v" or by == name .. " ^", by) end
              if click == 2 then Eq(by, name .. ((first or start):find("v$") and " ^" or " v")) end
              if click == 3 then Eq(by, start) Eq(Names("key"), order, page .. " " .. filter .. " " .. name) end
            end
            checked = checked + 1
          end
        end
      end
      -- what you clicked stays when you pick another filter
      Titles().Qty.button:Click()
      for _, filter in ipairs(filters) do Pick(filter) Eq(SortedBy(), "Qty v", page .. " " .. filter) end
    end
    assert(checked > 100, checked) Anywhere()
  end
end)

Test("the ledger sorts by any column, all of it and not just the newest 200", function()
  for _, daylight in ipairs({ false, true }) do
    local ns = Everywhere(daylight) W.textures = {} W.frames, W.texts = {}, {} ns.RedrawWindow() ns.ShowTab("ledger")
    Eq(SortedBy(), "When v")
    for _, title in ipairs(Titles()) do title.button:Click() title.button:Click() ShiftClick(Titles().When) end
    -- the best sale is an old one
    local first = ns.db.journal[1]
    for i = 1, 230 do
      ns.db.journal[#ns.db.journal + 1] = { type = "Sale", side = "guild", guild = first.guild, key = "10", qty = i % 3 + 1,
        name = "Sale " .. i, t = W.now - 1e6 + i, gross = 1e7 - i, cut = i, net = 1e7 - 2 * i, donor = i % 2 == 0 and "Mirelle" or nil }
    end
    Titles().When.button:Click() if SortedBy() ~= "When v" then Titles().When.button:Click() end
    local function Row(n) for _, f in ipairs(W.frames) do if f.cells and f.item and Visible(f) then
      n = n - 1 if n == 0 then return f.item.row end end end end
    assert(not Names():find("Sale 1 ", 1, true), "too old") Eq(Row(201), nil) assert(Row(200))
    Titles().Net.button:Click() Eq(SortedBy(), "Net v") Eq(Row(1).name, "Sale 1") Eq(Row(201), nil)
    Titles().Donor.button:Click() ShiftClick(Titles().Qty) ShiftClick(Titles()["Sale price"])
    Eq(SortedBy(), "Donor ^1, Qty v2, Sale price v3")
    Eq(Row(1).name, "Sale 2") Eq(Row(2).name, "Sale 8") Eq(Row(1).donor, "Mirelle") Eq(Row(200).donor, nil, "goes last")
    Anywhere()
  end
end)

Test("arrows and numbers never run into the next title, and nothing moves for just an arrow", function()
  for _, daylight in ipairs({ false, true }) do
    local ns = Everywhere(daylight) W.textures = {} W.frames, W.texts = {}, {} ns.RedrawWindow() local checked = 0
    for page, filters in pairs({ bank = { "All" }, mybank = { "All" }, ledger = { "All" },
      sell = { "To sell", "Listed", "Undercut", "Sold", "My bag" } }) do
      ns.ShowTab(page)
      for _, filter in ipairs(filters) do
        Pick(filter) Titles().Item.button:Click() local before = Columns()
        for _, title in ipairs(Titles()) do
          title.button:Click() for name, at in pairs(Columns()) do Eq(at, before[name], name) end
        end
        for _, title in ipairs(Titles()) do if not title.arrow.shown then ShiftClick(title) end end
        local last = 0
        for i, t in ipairs(Titles()) do
          local label, mark = t.button.label, 3 + 9 + 1 + t.number:GetUnboundedStringWidth()
          local wide, side = label:GetUnboundedStringWidth(), label.justify
          local from = side == "RIGHT" and t.right - wide or side == "CENTER" and (t.left + t.right - wide) / 2 or t.left
          local to = from + wide
          if side == "LEFT" then to = to + mark else from = from - mark end
          assert(tonumber(t.number.text), t.name)
          assert(from > last, ("%s %s: %s starts at %d, the last one ends at %d"):format(page, filter, t.name, from, last))
          last, checked = to, checked + 1
        end
      end
    end
    assert(checked > 40, checked) Anywhere()
  end
end)

Test("names stay readable, whatever else has to go", function()
  local wide = UIParent.GetWidth
  for _, daylight in ipairs({ false, true }) do
    local ns = Everywhere(daylight) local seen, cut = 0, 0
    for _, screen in ipairs({ 2560, 1366, 1228, 1024 }) do
      function UIParent:GetWidth() return screen end
      for page, filters in pairs({ bank = { "All", "Best to sell", "Auction it", "Reserve it", "Reserved", "Vendor" },
        sell = { "To sell", "Listed", "Undercut", "Sold", "My bag" }, mybank = { "All", "Best to sell" }, ledger = { "All", "Sold", "Listed" } }) do
        for _, filter in ipairs(filters) do
          ns.ShowTab("report") ns.ShowTab(page) local b = Under(filter) if b then Pick(filter) end
          local width, item = SweatyGuildAccountantFrame.w, page == "bank" and BANK.Item or page == "mybank" and 1 or page == "sell" and SELL.Item or 3
          assert(width <= screen - 20, width)
          for _, row in ipairs(W.frames) do
            if row.cells and row.item and Visible(row) then
              local name, where = row.cells[item][1], table.concat({ screen, page, filter }, " ") seen = seen + 1
              local full = name:GetUnboundedStringWidth()
              assert(name.w >= math.min(150, full), where .. ": " .. name.w)
              if name.w < full then cut = cut + 1 end
              if page == "bank" then assert(row.cells[BANK.Donor][1].shown, where .. ": no donor") end
              if screen > 1300 and page ~= "ledger" then
                local undercut = filter == "Listed" or filter == "Undercut" -- the most to say
                assert(name.w >= (undercut and 200 or full), where .. ", cut off: " .. name.w)
              end
              assert(row.w + 26 + 32 <= width, where .. ": the row is wider than the window")
              for c = 1, #row.cells do if row.cells[c][1].shown then
                assert(Ends(row, c) <= row.tail.point[2], where .. ": the buttons sit on column " .. c) end end
            end
          end
        end
      end
    end
    assert(seen > 150, seen) assert(cut > 0, "nothing to see at 1024") UIParent.GetWidth = wide Anywhere()
  end
end)

for _, with in ipairs({ "only Auctionator", "no other addon at all" }) do
Test("works with " .. with .. ", no helper and no keys", function()
  W.alone, W.frames = true, {}
  if with ~= "only Auctionator" then Auctionator = nil end
  local ok, err = pcall(function()
    local ns = Tagged({ ORE, 20 }) W.Fire("PLAYER_LOGIN") Deposits(1) W.market = { [ORE] = { { 100 } } }
    Eq(SweatyGuildAccountantKeys, nil) Eq(ns.Worth(W.Link(ORE)).now, nil)
    for _, id in ipairs({ "bank", "ledger", "report", "sell" }) do ns.ShowTab(id) end
    W.OpenPage("Blizzard auction data")
    for _, f in ipairs(W.frames) do
      if type(f.text) == "string" and (f.text:find("^Get new") or f.text:find("^Reload for")) then
        Eq(f.shown, false, "no button for data")
      end
    end
    OpenAH() ns.StartSale("10") W.Advance(2) Eq(ns.sale.unit, 95) ns.PostSale() W.Advance(2) Eq(W.posts[1].unit, 95)
    -- from now on that's a price like any other
    Eq(ns.Worth(W.Link(ORE)).now, 100) Eq(ns.Worth(W.Link(ORE)).from, "your last search") W.Advance(2 * 86400)
    Eq(ns.Worth(W.Link(ORE)).from, "your last search, 2 days ago") W.Advance(14 * 86400)
    Eq(ns.Worth(W.Link(ORE)).now, nil, "too old") ns.ShowTab("bank")
    W.SaleMail("Copper Ore", 20, 1900, 95, ns.db.auctions[1].deposit) Mail() Eq(ns.OwedToGuild(), 1805)
    Eq(ns.db.auctions[1] and ns.db.auctions[1].tsm, nil)
  end)
  W.alone, Auctionator = nil, W.auctionator
  if not ok then error(err, 0) end
end)
end

local function Scan(price, age)
  Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function() return price end,
    GetAuctionAgeByItemLink = function() return age end, RegisterForDBUpdate = function() end } } }
end

Test("prices: the newest one counts, or the addon you put first", function()
  local ns = Tagged({ ORE, 20 }) local link = W.Link(ORE)
  local function Now(first)
    W.Control("Prices from other addons").setting.SetValue(first or "newest")
    local worth = ns.Worth(link) return (worth.now or "none") .. " " .. (worth.from or "")
  end
  GiveTSM({ [ORE] = { DBMinBuyout = 70 } }) Scan(90, 0) Feed({ ["10"] = "80,5,1,60" })
  Eq(Now(), "90 Auctionator, today") Eq(Now("tsm"), "70 TSM") Eq(Now("none"), "80 Blizzard's hourly data")
  Scan(90, 2) Eq(Now(), "80 Blizzard's hourly data") Eq(Now("auctionator"), "90 Auctionator, 2 days ago")
  SweatyGuildAccountantFeed = nil Eq(Now(), "70 TSM") Eq(Now("auctionator"), "90 Auctionator, 2 days ago")
  Eq(ns.PriceNow(link, true), nil, "neither knows the neutral one")
  -- the one you put first doesn't have it, or isn't there: the others do
  TSM_API = nil Eq(Now("tsm"), "90 Auctionator, 2 days ago") Eq(Now(), "90 Auctionator, 2 days ago") Eq(Now("none"), "none ")
  Auctionator = nil GiveTSM({ [ORE] = { DBMinBuyout = 70 } }) Eq(Now("auctionator"), "70 TSM") Eq(Now(), "70 TSM")
  -- your own search goes first for an hour, and beats an older scan after that
  ns.SawPrice("10", false, 60) Eq(Now("tsm"), "60 your last search") W.Advance(3700) Eq(Now(), "70 TSM")
  TSM_API = nil Scan(90, 2) W.Advance(86400) Eq(Now(), "60 your last search, yesterday")
  Scan(90, 0) Eq(Now(), "90 Auctionator, today") Auctionator = nil
  -- the dropdown says what's missing
  local function Choice(n) return W.Control("Prices from other addons").options()[n].label end
  Eq(Choice(2), "Auctionator first (not installed)") Eq(Choice(3), "TSM first (not installed)") GiveTSM({}) Eq(Choice(3), "TSM first")
  W.Control("Reset to defaults").click() Eq(ns.db.settings.prices, "newest") Auctionator = W.auctionator
end)

Test("prices: one realistic price, whatever it's listed for", function()
  local ns = Tagged({ ORE, 20 }) local link = W.Link(ORE)
  local function Real(now, usual, sales)
    Scan(now, 0) GiveTSM({ [ORE] = { DBMarket = usual, DBRegionSaleAvg = sales } })
    local worth = ns.Worth(link) if worth.real then Eq(worth.afterCut, math.floor(worth.real * 0.95)) end
    return worth.real, Plain(worth.why)
  end
  local function Is(price, why, now, usual, sales)
    local real, says = Real(now, usual, sales) Eq(real, price) Eq(says, why)
  end
  local up = "The cheapest one that's up (Auctionator, today)."
  Is(100, up, 100, 120) Is(100, up, 100, 120, 90) Is(100, up, 100) Is(100, up, 100, 60, 130)
  Is(120, "The cheapest one is up for 9s 0c, but it usually goes for this.", 900, 120)
  Is(120, "The cheapest one is up for 9s 0c, but it usually goes for this.", 900, 120, 90)
  Is(130, "The cheapest one is up for 9s 0c, but it sells for this on average (TSM).", 900, 120, 130)
  Is(130, "The cheapest one is up for 9s 0c, but it sells for this on average (TSM).", 900, nil, 130)
  Is(120, "What it usually goes for.", nil, 120, 130) Is(130, "What it usually goes for.", nil, nil, 130)
  Eq(Real(), nil) Eq(ns.Advice({ key = "10", worth = ns.Worth(link) }), "No price")
  -- the same everywhere: the list, its tooltip, the page and the report
  Real(900, 120, 130) W.bank[1] = { id = ORE, qty = 20 } OpenBank() ns.ShowTab("bank")
  Eq(Plain(InCell(RowOf("Copper Ore"), BANK.Auction)), "24s 60c") assert(Says("Worth 24s 60c after the cut"))
  assert(Hover():find("Realistic price, each=1s 30c", 1, true), Hover())
  -- something of the Bear isn't worth what the plain one sells for
  local bear = "|Hitem:10:0:0:0:0:0:584:123:38|h[Copper Ore of the Bear]|h" Eq(ns.ItemKey(bear), "10:584")
  Real(100, 120, 130) Eq(ns.Worth(bear).real, 100) Real(900, nil, 130) Eq(ns.Worth(bear).real, 900)
  Auctionator, TSM_API = W.auctionator, nil
end)

Test("the price you post at is the realistic one from the list", function()
  local ns = Tagged({ ORE, 20 }) ns.db.settings.undercut = 0 Deposits(1) OpenAH() ns.ShowTab("sell")
  local function Opens(now, usual, sales)
    ns.CancelSale() Scan(now, 0) GiveTSM({ [ORE] = { DBMarket = usual, DBRegionSaleAvg = sales } })
    ns.MyMarket().houses, ns.MyMarket().prices = {}, {} ns.StartSale("10") return ns.sale.unit
  end
  local function SameAsList()
    ns.Refresh() Eq(ns.sale.unit, ns.Worth(W.Link(ORE)).real)
    Eq(Plain(InCell(RowOf("Copper Ore"), SELL.Auction)), Plain(ns.Coins(math.floor(ns.sale.unit * 0.95) * 20)))
  end
  -- the cheapest one is way up: from the first look on, and after the live check
  W.market[ORE] = { { 900, qty = 40 } }
  Eq(Opens(900, 120), 120) SameAsList()
  assert(Says("Last price 9s 0c each (Auctionator, today), but it usually goes for less. Checking..."))
  W.Advance(2) Eq(ns.sale.lowest, 900) Eq(ns.sale.unit, 120) SameAsList() Eq(ns.sale.before, nil, "nothing changed")
  assert(Says("Lowest now 9s 0c each, but it usually goes for less"))
  local s = ns.SaleSummary() Eq(s.low, nil, "that's no mistake") Eq(s.warning, nil) Eq(s.canPost, true)
  Eq(Opens(900, 120, 130), 130) W.Advance(2) Eq(ns.sale.unit, 130, "TSM's sales are higher") SameAsList()
  ns.EditSale("unit", 50) Eq(ns.SaleSummary().low, 130, "that is")
  -- somebody is cheaper than that: still matched, and the list goes along
  W.market[ORE] = { { 100, qty = 40 } }
  Eq(Opens(900, 120), 120) W.Advance(2) Eq(ns.sale.unit, 100) Eq(ns.sale.before, 120) SameAsList()
  assert(Says("Lowest now 1s 0c each|cffffd100  Your price: 1s 20c, now 1s 0c.|r"))
  -- going below somebody only counts when they're the one to beat
  ns.db.settings.undercut = 5 Eq(Opens(900, 120), 120) W.Advance(2) Eq(ns.sale.unit, 95)
  W.market[ORE] = { { 900, qty = 40 } } Eq(Opens(900, 120), 120) W.Advance(2) Eq(ns.sale.unit, 120)
  ns.db.settings.undercut = 0
  -- nobody has it up
  W.market[ORE] = {} Opens(nil, 120) W.Advance(12) Eq(ns.sale.unit, 120) SameAsList()
  Opens(nil, nil, 130) W.Advance(12) Eq(ns.sale.unit, 130, "only TSM's sales") SameAsList()
  -- the neutral house has its own prices
  Eq(ns.PostPrice(W.Link(ORE), 900, true), 900) Eq(ns.PostPrice(W.Link(ORE), 900, false), 130)
  -- posting it, and what the advice to relist says
  W.market[ORE] = { { 900, qty = 40 } } Opens(900, 120) W.Advance(2) ns.PostSale() Eq(W.popup, nil) W.Advance(1)
  Eq(W.posts[1].unit, 120) local a = ns.db.auctions[1] a.unit = 1000
  Eq(ns.RelistAdvice(a, 20, { price = 900, level = "real" }).price, 120)
  Auctionator, TSM_API = W.auctionator, nil
end)

Test("prices: TSM knows the usual one until we do", function()
  local ns = Tagged({ ORE, 20 }) local link = W.Link(ORE)
  Eq(ns.Worth(link).usual, nil) GiveTSM({ [ORE] = { DBMinBuyout = 60, DBMarket = 120, DBHistorical = 100 } })
  local worth = ns.Worth(link) Eq(worth.usual, 100, "the lower one") Eq(ns.NormalPrice(link), 100)
  Eq(ns.Advice({ key = "10", worth = worth }), "Wait") Eq(ns.Worth("").usual, nil, "a line in the log without an item")
  Eq(next(ns.MyMarket().prices["10"] or {}), nil, "no date on it, so it's not in our history")
  GiveTSM({ [ORE] = { DBMarket = 120 } }) Eq(ns.Worth(link).usual, 120) GiveTSM({}) Eq(ns.Worth(link).usual, nil)
  GiveTSM({ [ORE] = { DBMarket = 120 } }) History(ns, ORE, 90) Eq(ns.Worth(link).usual, 90)
  ns.db.settings.prices = "tsm" Eq(ns.Worth(link).usual, 120) ns.db.settings.prices = "none" Eq(ns.Worth(link).usual, 90)
  -- bait is skipped from the first day on
  ns = Tagged({ ORE, 20 }) ns.db.settings.undercut = 0 GiveTSM({ [ORE] = { DBMarket = 100 } })
  W.market[ORE] = { { 10, qty = 2 }, { 95, qty = 4 } } OpenAH() ns.StartSale("10") W.Advance(2)
  Eq(ns.sale.unit, 95) Eq(ns.sale.bait.unit, 10)
end)

Test("sales per day: Blizzard's count for your auction house, or else TSM's for your region", function()
  local ns = Tagged({ ORE, 20 }) local numbers = { DBMinBuyout = 100, DBRegionSoldPerDay = 240, DBNumAuctions = 480 }
  local a = { key = "10", link = W.Link(ORE), ends = W.now + 86400, parts = {}, qty = 20, sold = 0, back = 0 }
  Eq(ns.SellChance(a, 0), nil) GiveTSM({ [ORE] = numbers })
  local odds = ns.SellChance(a, 0) Eq(odds.perDay, "240") Eq(odds.from, "TSM's average for your region") Eq(odds.chance, 0.99)
  assert(ns.SellChance(a, 480).chance < 0.5) Eq(ns.MarketLines("10")[1][2], "240 sold per day")
  local _, why = ns.BestTime("10", true, false, { 1000, 4000, 12000 }, 2000, 20) Eq(why, "About 240 sell per day.")
  a.neutral = true Eq(ns.SellChance(a, 0), nil, "the neutral one isn't in there") a.neutral = nil
  a.key = "10+1234" Eq(ns.SellChance(a, 0), nil, "not for each random bonus") a.key = "10"
  Feed({ ["10"] = "100,50,100,1440" }) Eq(ns.SellChance(a, 0).perDay, "100") Eq(#ns.MarketLines("10"), 1)
end)

Test("undercuts: TSM's new prices after a login count too", function()
  local ns = Tagged({ ORE, 20 }) Deposits(1) local numbers = { DBMinBuyout = 100 } GiveTSM({ [ORE] = numbers })
  W.market[ORE] = { { 100 } } OpenAH() ns.StartSale("10") W.Advance(2) ns.PostSale() W.Advance(2) CloseAH()
  local a = ns.db.auctions[1] Eq(a.unit, 95) Eq(a.tsm, 100)
  local function Login() ns = Load(ns.db) W.Fire("PLAYER_LOGIN") W.prints = {} W.Advance(11) a = ns.db.auctions[1] return ns.SellList()[1] end
  W.Advance(7200) Eq(Login().cheaper, nil) Eq(a.tsmAt, nil, "nothing new")
  numbers.DBMinBuyout = 95 Eq(Login().cheaper, nil, "that's yours")
  numbers.DBMinBuyout = 50 local row = Login() Eq(row.cheaper.price, 50) Eq(row.cheaper.from, "TSM") Eq(#W.prints, 1)
  assert(W.prints[1]:find("Undercut on 1 item", 1, true)) Login() Eq(#W.prints, 0, "said it already")
  -- a search since then knows better, and without other addons it doesn't count
  ns.SawPrice("10", false, 95) Eq(ns.SellList()[1].cheaper, nil)
  ns.MyMarket().houses = {} assert(ns.SellList()[1].cheaper) ns.db.settings.prices = "none" Eq(ns.SellList()[1].cheaper, nil)
  -- it could be from just before you listed it
  ns.db.settings.prices = "newest" a.t, a.tsmAt, a.tsm = W.now - 600, nil, 100 numbers.DBMinBuyout = 60 Eq(Login().cheaper, nil)
end)

Test("clicking another item always opens it, also while one is being posted", function()
  local ns = Tagged({ ORE, 20 }, { SWORD, 1 }, { FLASK, 5 })
  W.market = { [ORE] = { { 100 } }, [SWORD] = { { 9000 } }, [FLASK] = { { 500 } } } OpenAH() ns.ShowTab("sell")
  W.frames = {} ns.RedrawWindow() ns.Refresh()
  local function Click(key)
    for _, f in ipairs(W.frames) do
      if f.item and f.item.key == key and f.scripts.OnClick then
        if ns.sale then f.scripts.OnClick(f) else f.auction:Click() end
        return
      end
    end
    error("no row " .. key)
  end
  Click("20") Eq(ns.sale.key, "20") Click("10") Eq(ns.sale.key, "10") ns.CancelSale()
  ns.SellAll() W.Advance(2) local first = ns.sale.key W.silent = true ns.PostSale() Eq(ns.sale.state, "posting")
  local other = first == "20" and "10" or "20"
  Click(other) Eq(ns.sale.key, other) ns.EditSale("unit", 77) Eq(ns.sale.unit, 77)
  Eq(ns.SaleSummary().canPost, false, "one at a time")
  W.Fire("AUCTION_HOUSE_AUCTION_CREATED", 9001) Eq(ns.sale.key, other, "stays on the one you opened")
  Eq(ns.run.listed, 1)
  W.silent = nil W.Advance(2) Eq(ns.SaleSummary().canPost, true) ns.PostSale() W.Accept() W.Advance(2)
  Eq(#ns.db.auctions, 2) Eq(ns.RunStep(), 3)
  -- one that is never confirmed frees the panel, and stays in the queue
  W.silent = true ns.PostSale() ns.SkipSale() Eq(ns.sale, nil) W.Advance(11) W.silent = nil
  Click("30") W.Advance(2) ns.PostSale() W.Advance(2) Eq(#ns.db.auctions, 3)
end)

Test("what a vendor sells and common scrolls always go to a vendor, whatever others ask", function()
  local things = { -- name, rarity, level, stack, vendor, class, sub class, item level. then what it should say
    [21] = { { "Scroll of Stamina IV", 1, 40, 20, 100, 0, 4 }, "Vendor it!", 1, "Common, for a vendor." },
    [22] = { { "Scroll of Imbue Testing", 1, 40, 20, 100, 0, 4 }, "Auction it", 2, "Not for raids." },
    [23] = { { "Homemade Cherry Pie", 1, 45, 20, 200, 0, 5 }, "Vendor it!", 1, "Vendors sell it too.", true },
    [24] = { { "Spring Water of Tests", 1, 55, 20, 200, 0, 5 }, "Vendor it!", 1, "Vendors sell it too.", true },
    [25] = { { "Cooked Test Boar", 1, 35, 20, 100, 0, 5 }, "Auction it", 2, "Not for raids." },
    [26] = { { "Cooked Test Whale", 1, 55, 20, 100, 0, 5 }, "Reserve it", 4, "Raid consumable." },
    [27] = { { "Strange Dye", 1, 0, 20, 30, 7, 0 }, "Vendor it!", 1, "Vendors sell it too.", true },
    [28] = { { "Pattern: Test Dress", 1, 0, 1, 2500, 9, 2, 50 }, "Vendor it!", 1, "Vendors sell it too.", true },
    -- raid stuff stays, and so does what no vendor would take
    [29] = { { "Recipe: Free Action Potion", 1, 0, 1, 450, 9, 6, 30 }, "Reserve it", 5, "Raiders use what it makes.", true },
    [31] = { { "Formula: Enchant Test - Stamina", 1, 0, 1, 3000, 9, 8, 53 }, "Reserve it", 4, "Recipe for raid gear.", true },
    [32] = { { "Test Greaves", 3, 55, 1, 9000, 4, 4, 60 }, "Reserve it", 4, "Rare gear at raid level.", true },
    [33] = { { "Mild Tests", 1, 0, 20, 0, 7, 0 }, "No price", 2, "Crafting material, not for raids.", true },
  }
  Auctionator = { API = { v1 = { GetAuctionAgeByItemLink = function() return 0 end,
    GetAuctionPriceByItemLink = function() return 90000 end, RegisterForDBUpdate = function() end,
    GetVendorPriceByItemID = function(_, id) return things[id] and things[id][5] and 500 or nil end } } }
  local ns = Reset() W.frames, W.texts = {}, {} ns.RedrawWindow()
  W.bank = {}
  for id, thing in pairs(things) do W.items[id] = thing[1] table.insert(W.bank, { id = id, qty = 1 }) end
  OpenBank() ns.ShowTab("bank")
  for _, thing in pairs(things) do
    local name, item = thing[1][1], RowOf(thing[1][1]).item
    Eq(item.advice, thing[2], name) Eq(item.score, thing[3], name) Eq(item.why, thing[4], name)
    if item.advice == "Vendor it!" then Eq(item.likely, thing[1][5], name) end
  end
  -- Selling says the same, and Sell all goes past it
  ns.Guild().autoTag = true Take(ns, 21) Take(ns, 27) Take(ns, 25) ns.ShowTab("sell")
  for _, id in ipairs({ 21, 27, 25 }) do
    local name, item = things[id][1][1], RowOf(things[id][1][1]).item
    Eq(item.advice, things[id][2], name) Eq(item.why, things[id][4], name) Eq(item.text, "In your bags", name)
  end
  OpenAH() Eq(#ns.Queue(), 1) Eq(ns.Queue()[1], "25")
  Auctionator = W.auctionator
end)

-- vendors always have the ore for this much. it's 1.35c for an arrow
local function Sells(asks)
  Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function() end, GetAuctionAgeByItemLink = function() end,
    RegisterForDBUpdate = function() end, GetVendorPriceByItemID = function(_, id) return id == ORE and asks or nil end } } }
end

Test("a huge markup on what vendors always have is bait, whether they buy it back or not", function()
  local ore = W.items[ORE]
  W.items[ORE] = { "Razor Arrow", 1, 25, 200, 0, 6, 2 } Sells(1.35)
  local ns = Tagged({ ORE, 200 }) ns.db.settings.undercut = 0 W.frames, W.texts = {}, {} ns.RedrawWindow()
  local link = W.Link(ORE) local function Priced(price) Feed({ ["10"] = price .. ",4079,7802,2340" }) return ns.Worth(link) end
  -- up to 3 times the 2c is a price like any other
  Eq(Priced(6).now, 6) Eq(ns.Worth(link).bait, nil) Eq(Priced(7).now, nil) Eq(ns.Worth(link).bait, 7)
  ns.SetLimit("high", 50) Eq(Priced(90).now, 90) ns.SetLimit("high", 3) Eq(Priced(90).now, nil)
  ns.db.settings.ignoreBait = false Eq(ns.Worth(link).now, 90) ns.db.settings.ignoreBait = true
  -- and it doesn't become the usual one either
  History(ns, ORE, 80) Eq(ns.PriceUsual(link), nil) Eq(ns.NormalPrice(link), 2) History(ns, ORE, 4) Eq(ns.NormalPrice(link), 4)
  Eq(ns.BetterAtNeutral("10", 200, 0), nil)
  Feed({ ["10"] = "90,4079,7802,2340" }, { ["10"] = "20000,50,500,2340" }) Eq(ns.BetterAtNeutral("10", 200, 0), nil)
  ns.ShowTab("sell") local row = RowOf("Razor Arrow")
  Eq(row.item.advice, "No price") Eq(row.item.total, nil) Eq(InCell(row, SELL.Auction), "|cffffe066Bait AH Pricing|r")
  Eq(row.cells[SELL.Auction][3].text, "", "across the coins, or theirs would drift apart")
  assert(Hover():find("Cheapest, each (Blizzard's hourly data)=|cffffe06690", 1, true), Hover())
  assert(Hover():find("Bait AH Pricing: vendors always have it for 2c.", 1, true) and not Hover():find("No price", 1, true), Hover())
  -- post it anyway? then for what it normally goes for
  W.market[ORE] = { { 90, qty = 2079 }, { 95, qty = 2000 } } OpenAH() ns.StartSale("10") W.Advance(2)
  Eq(ns.sale.unit, 4) Eq(ns.sale.bait.unit, 90) Eq(ns.sale.bait.qty, 4079)
  assert(Says("Going by 4c each. Possible bait skipped: 4079 at 90c."))
  ns.CancelSale() Eq(ns.Worth(link).bait, 90, "that's still what others ask")
  ns.StartSale("10") W.Advance(2) ns.EditSale("unit", 90)
  assert(Plain(ns.SaleSummary().warning):find("22 times the normal price of 4c", 1, true), ns.SaleSummary().warning)
  -- the few honest ones aren't the bait
  W.market[ORE] = { { 3, qty = 5 }, { 90, qty = 4000 } } ns.CancelSale() ns.StartSale("10") W.Advance(2) Eq(ns.sale.unit, 3)
  ns.CancelSale()
  -- yours is up for that? then the sales of the cheap ones say nothing, and others that high are no reason to go lower
  W.market[ORE] = { { 95, qty = 2000 } } ns.StartSale("10") W.Advance(2) ns.EditSale("unit", 95) ns.PostSale()
  W.Advance(2) Eq(ns.db.auctions[1].unit, 95) W.market[ORE] = { { 90, qty = 500 }, { 95, true, qty = 200 } }
  CloseAH() W.Advance(60) OpenAH() W.Advance(5) local item = ns.SellList()[1]
  Eq(Plain(item.text), "Bait? by 5c (500 cheaper)") Eq(item.advice, "Wait") Eq(ns.SellChance(ns.db.auctions[1], 0), nil)

  -- a vendor takes this one, so that's where it goes
  W.items[ORE] = ore Sells(10) ns = Tagged({ ORE, 20 }) W.frames, W.texts = {}, {} ns.RedrawWindow() Priced(90)
  ns.ShowTab("sell") row = RowOf("Copper Ore") Eq(row.item.advice, "Vendor it!") Eq(InCell(row, SELL.Auction), "|cffffe066Bait AH Pricing|r")
  Feed({ ["10"] = "25,4079,7802,2340" }) ns.Refresh() Eq(InCell(RowOf("Copper Ore"), SELL.Auction), "-", "a normal markup")
  -- limited stock isn't in Auctionator's list, so that can be worth anything
  Sells(nil) Eq(ns.Worth(link).bait, nil) Eq(Priced(9000).now, 9000)
  Auctionator = W.auctionator
end)

Test("the queue goes past what a vendor pays more for", function()
  local ns = Tagged({ ORE, 20 }, { SWORD, 1 }, { FLASK, 5 })
  W.market = { [ORE] = { { 100 } }, [SWORD] = { { 900 } }, [FLASK] = { { 150 } } } OpenAH()
  ns.SellAll() W.Advance(6) Eq(ns.sale.key, "10", "past both, without a click")
  ns.PostSale() W.Advance(2) Eq(ns.run, nil) Eq(ns.sale, nil) Eq(#ns.db.auctions, 1)
  assert(W.prints[#W.prints]:find("Left 2 for a vendor", 1, true), W.prints[#W.prints])
  ns.ShowTab("sell") Eq(#ns.Queue(), 0)
  Eq(RowOf("Sword of Testing").item.advice, "Vendor it!")
  Eq(RowOf("Flask of Tests").item.advice, "Reserve it", "raiders use it")
  ns.StartSale("20") W.Advance(2) Eq(ns.sale.key, "20", "opened on purpose")
  Eq(ns.SaleSummary().canPost, true) ns.CancelSale()
  W.market[SWORD] = { { 9000 } } ns.StartSale("20") W.Advance(2) ns.CancelSale()
  Eq(#ns.Queue(), 1, "worth listing again")
end)

Test("striking an item crosses out its history, and restoring brings it back", function()
  local ns = Reset() ns.Guild().autoTag = false
  W.bank = { { id = SWORD, qty = 1 } }
  OpenBank() AutoStoreGuildBankItem(1, 1) W.Advance(3) CloseBank() Eq(ns.db.journal[1].type, "Withdrawn")
  ns.TagFromBags(W.Link(SWORD), 1) Eq(ns.db.journal[1].lot, Lot(ns, 1).id, "linked")
  local function List(price) C_AuctionHouse.PostItem({ slot = 1 }, 2, 1, nil, price) W.Advance(60) end
  List(10000) W.BackMail("cancelled", "Sword of Testing", 1) Mail() Eq(ns.OwedToGuild(), -50) List(9000)
  local function Check(struck, what)
    local guild = ns.Totals("guild", ns.GuildKey()) local own = ns.Totals("personal")
    Eq(guild.net, struck and 0 or what, "guild") Eq(own.net, struck and what or 0, "own")
    for _, r in ipairs(ns.db.journal) do if r.side == "guild" then Eq(r.struck or false, struck, r.type) end end
  end
  -- listed right now: strike it from Selling
  ns.ShowTab("sell") Pick("Listed") W.Advance(1)
  Clicks(RowOf("Sword of Testing")) Under("Not a guild item"):Click()
  assert(W.popup.text:find("Cross 1 x") and W.popup.text:find("auction stays up"), W.popup.text)
  Eq(#ns.Guild().lots, 1, "asks first") W.Accept()
  Eq(#ns.Guild().lots, 0) Eq(#ns.db.auctions, 1) Eq(ns.OwedToGuild(), 0) Eq(#ns.SellList(), 0)
  local listed = 0
  for _, r in ipairs(ns.db.journal) do if r.type == "Listed" and r.side == "personal" then listed = listed + 1 end end
  Eq(listed, 1)
  assert(not ns.DiscordReport("week"):find("Sword")) 
  -- it comes back, is listed again and sells: all of it yours
  W.BackMail("expired", "Sword of Testing", 1) W.Advance(25 * 3600) Mail() Eq(#ns.db.auctions, 0) List(8000)
  Eq(#ns.SellList(), 0) Eq(ns.db.auctions[1].guild, nil)
  W.SaleMail("Sword of Testing", 1, 8000, 400, 50) Mail()
  Eq(ns.OwedToGuild(), 0) Eq(ns.Totals("personal").net, 7600 - 50)
  local out = table.concat(ns.BuildExport(), "\n") Eq(ns.db.journal[1].struck, true)
  local guilds, own = out:match("(#book|.+)(#book|Everything.+)") assert(own:find("|Sale|Sword of Testing|1|", 1, true))
  assert(not guilds:find("Sword"), "yours, so not in the guild's spreadsheet")
  ns.ShowTab("ledger") W.Advance(1)
  for _, f in ipairs(W.frames) do
    if f.item and f.strike and f.item.row and f.item.row.struck then f.strike:Click() break end
  end
  Check(false, 7600 - 100) Eq(ns.OwedToGuild(), 7500) Eq(Lot(ns, 1).sold, 1) Eq(Lot(ns, 1).fees, 100)
  Eq(#ns.Guild().struck, 0)
  local n = 0 for _, r in ipairs(ns.db.journal) do if r.type == "Listed" then n = n + 1 end end Eq(n, 3, "no doubles")
  -- already paid: the dialog says so
  W.money = 1e6 OpenBank() ns.SettleUp() W.Advance(6) CloseBank() Eq(ns.OwedToGuild(), 0) ns.ShowTab("ledger")
  W.Advance(1)
  for _, f in ipairs(W.frames) do
    if f.item and f.strike and f.item.row and f.item.row.type == "Sale" and f.item.row.side == "guild" then
      f.strike:Click() break
    end
  end
  assert(W.popup.text:find("already paid the guild") and Plain(W.popup.text):find("75s")) W.Accept()
  Eq(ns.OwedToGuild(), -7500)
end)

Test("striking one batch leaves the guild's others alone", function()
  local ns = Reset()
  W.bank = { { id = ORE, qty = 20 }, { id = ORE, qty = 10 } }
  OpenBank() Take(ns, ORE) Take(ns, ORE) CloseBank() PostOre(30, 100)
  local first = ns.db.journal[1] local n = first.qty ns.Strike(first)
  local a = ns.db.auctions[1] Eq(a.guildQty, 30 - n) Eq(a.own[1].left, n) Eq(#ns.Guild().lots, 1)
  W.SaleMail("Copper Ore", 30, 3000, 150, a.deposit) Mail()
  Eq(ns.OwedToGuild(), 2850 * (30 - n) / 30) Eq(ns.Totals("personal").net, 2850 * n / 30) Eq(#ns.db.auctions, 0)
  ns.Restore(first) Eq(ns.OwedToGuild(), 2850) Eq(ns.Totals("personal").net, 0)
end)

Test("a withdrawal that was never tagged can be struck and restored", function()
  local ns = Reset() ns.Guild().autoTag = false
  W.bank = { { id = ORE, qty = 20 } }
  OpenBank() AutoStoreGuildBankItem(1, 1) W.Advance(3) CloseBank()
  local r = ns.db.journal[1] ns.Strike(r) Eq(r.struck, true) Eq(next(ns.Guild().withdrawn), nil)
  ns.Restore(r) Eq(r.struck, nil) Eq(ns.Guild().withdrawn.Tester["10"].qty, 20)
end)

Test("new auction data comes in without a reload", function()
  local ns = Reset() Feed({ ["20"] = "6000,3,1,600" }) ns.ShowTab("sell")
  W.spares = {} for i = 1, 3 do W.spares["SweatyGuildAccountant_Data" .. i] = true end
  local function Left() local n = 0 for _, fresh in pairs(W.spares) do if fresh then n = n + 1 end end return n end
  local function Said(text) assert(W.prints[#W.prints]:find(text), W.prints[#W.prints]) end
  local reloads = 0 ReloadUI = function() reloads = reloads + 1 end
  SweatyGuildAccountantFeedStatus = { t = W.now - 60, text = "" }
  W.fetched = function() Feed({ ["20"] = "7000,3,1,600" }, {}, W.now - 600) end
  W.Advance(2 * 3600) OpenAH() Eq(ns.Market("20").price, 7000) Eq(Left(), 2, "by itself")
  OpenAH() Eq(Left(), 2, "still fresh")
  W.fetched = nil for i = 1, 5 do W.Advance(3 * 3600) OpenAH() end Eq(Left(), 1, "the last one is for the button")
  SweatyGuildAccountantFeedStatus.t = W.now - 60 ns.GetNewData() Said("No newer") Eq(Left(), 0) Eq(reloads, 0)
  ns.GetNewData() Eq(reloads, 1)
  local function Fill() W.spares = { SweatyGuildAccountant_Data1 = true, SweatyGuildAccountant_Data2 = true } end
  Fill() SweatyGuildAccountantFeedStatus.t = W.now - 3600 ns.GetNewData() Said("hasn't run lately")
  Fill() W.fetched = function() Feed({ ["20"] = "8000,3,1,600" }, {}, W.now - 600) end
  ns.GetNewData() Said("10 minutes old") Eq(ns.Market("20").price, 8000) Eq(Left(), 1) Eq(reloads, 1) W.fetched = nil
  W.spares, SweatyGuildAccountantFeed, SweatyGuildAccountantFeedStatus = nil, nil, nil
end)

Test("switching DaylightUI's look redraws the open window", function()
  local made = FakeDaylight() local ns = Reset() ns.ShowTab("ledger")
  local n = made.Tab SlashCmdList.SWEATYGUILDACCOUNTANT("daylight off") Eq(made.Tab, n) ns.ShowTab("sell")
  SlashCmdList.SWEATYGUILDACCOUNTANT("daylight on") Eq(made.Tab, 2 * n) DaylightUI = nil
end)

-- the "Original" or "DaylightUI" button next to the cog in the open window
local function LookButton(name)
  for i = #W.frames, 1, -1 do
    local f = W.frames[i]
    if f.parent == SweatyGuildAccountantFrame and (type(f.text) == "table" and f.text.text or f.text) == name then
      return f
    end
  end
end

Test("switch looks next to the cog: right away, remembered, and the settings follow", function()
  W.frames = {} local made = FakeDaylight() local ns = Reset() ns.ShowTab("ledger")
  Eq(LookButton("DaylightUI").on, true) Eq(LookButton("Original").on, false)
  local old, tabs = SweatyGuildAccountantFrame, made.Tab LookButton("DaylightUI"):Click()
  Eq(SweatyGuildAccountantFrame, old, "already on")
  LookButton("Original"):Click() Eq(old.shown, false) Eq(SweatyGuildAccountantFrame.shown, true) Eq(made.Tab, tabs)
  Eq(ns.db.settings.daylight, false)
  Eq(W.Control("Match DaylightUI").setting.shown, false) Eq(LookButton("Original").enabled, false, "picked")
  Eq(LookButton("DaylightUI").enabled, true)
  ns = Load(ns.db) ns.ShowTab("sell") Eq(made.Tab, tabs, "after a reload") LookButton("DaylightUI"):Click()
  Eq(made.Tab, 2 * tabs) Eq(ns.db.settings.daylight, true) Eq(W.Control("Match DaylightUI").setting.shown, true)
  made.On = nil for _ = 1, 3 do LookButton("Original"):Click() LookButton("DaylightUI"):Click() end
  Eq(made.On, nil, "listens once")
  W.Control("Match DaylightUI").setting.SetValue(false) Eq(LookButton("Original").enabled, false, "from the settings")
  UISpecialFrames = {} ns = Load(ns.db) ns.ShowTab("sell") LookButton("DaylightUI"):Click()
  Eq(#UISpecialFrames, 1, "escape")
  DaylightUI = nil
end)

Test("switching looks halfway through a sale keeps your price", function()
  W.frames = {} local made = FakeDaylight() local ns = Tagged({ ORE, 20 }) W.market = { [ORE] = { { 100 } } }
  OpenAH() ns.ShowTab("sell") ns.StartSale("10") W.Advance(1) ns.Refresh() ns.EditSale("qty", 7) made.money.c = 80
  made.money.scripts.OnUpdate() Eq(ns.sale.unit, 80)
  LookButton("Original"):Click()
  local price for _, f in ipairs(W.frames) do if f.copper then price = f end end Eq(price.copper, 80)
  Eq(ns.sale.unit, 80) Eq(ns.sale.qty, 7)
  LookButton("DaylightUI"):Click() Eq(made.money.c, 80) Eq(ns.sale.unit, 80) Eq(ns.sale.qty, 7)
  made.money.scripts.OnUpdate() Eq(ns.sale.unit, 80)
  ns.PostSale() W.Advance(2) Eq(W.posts[#W.posts].unit, 80) Eq(W.posts[#W.posts].qty, 7)
  DaylightUI = nil
end)

Test("no switch without DaylightUI, or with one too old to use", function()
  W.frames = {} Reset().ShowTab("sell") Eq(LookButton("Original"), nil)
  W.frames = {} FakeDaylight() DaylightUI.API.minor = 5
  Reset().ShowTab("sell") Eq(LookButton("Original"), nil) Eq(pcall(W.Control, "Match DaylightUI"), false)
  DaylightUI = nil
end)

Test("a broken DaylightUI: Original is picked, and the switch tries again", function()
  W.frames = {} FakeDaylight("Scroll") local ns = Reset() ns.ShowTab("sell") Eq(LookButton("Original").enabled, false)
  local n = #W.prints LookButton("DaylightUI"):Click() Eq(#W.prints, n + 1)
  assert(W.prints[n + 1]:find("Couldn't use DaylightUI")) Eq(SweatyGuildAccountantFrame.shown, true)
  FakeDaylight() LookButton("DaylightUI"):Click() Eq(LookButton("DaylightUI").on, true) DaylightUI = nil
end)

Test("a changed or old DaylightUI falls back to the game's look", function()
  FakeDaylight("Scroll")
  local ns = Tagged({ ORE, 20 })
  ns.ShowTab("sell") assert(W.prints[#W.prints]:find("Couldn't use DaylightUI"))
  FakeDaylight().minor = nil DaylightUI.API.minor = 5
  Reset().ShowTab("sell")
  DaylightUI = nil
end)

-- sorting. a tab as text, one line per row: a letter per kind of item, "." for a free slot
local HEAL, HEAL2, MANA, PLAN, HERB, HELM = 101, 102, 103, 104, 105, 106
W.items[HEAL] = { "Healing Potion", 1, 12, 5, 10, 0, 1, 22 }
W.items[HEAL2] = { "Greater Healing Potion", 1, 21, 5, 10, 0, 1, 31 }
W.items[MANA] = { "Mana Potion", 1, 22, 5, 10, 0, 1, 32 }
W.items[PLAN] = { "Plans: Copper Helm", 2, 0, 1, 10, 9, 4, 10 }
W.items[HERB] = { "Peacebloom", 1, 0, 20, 10, 7, 9, 5 }
W.items[HELM] = { "Copper Helm", 1, 5, 1, 10, 4, 4, 10, "INVTYPE_HEAD" }
local LETTER = { [HEAL] = "h", [HEAL2] = "H", [MANA] = "m", [PLAN] = "p", [HERB] = "f", [HELM] = "a", [ORE] = "o" }
local function Picture(items)
  local lines = {}
  for row = 1, 7 do
    local line = ""
    for column = 0, 13 do local s = items[column * 7 + row] line = line .. (s and LETTER[s.id] or ".") end
    lines[row] = line
  end
  return table.concat(lines, "\n")
end
local function Counts(items)
  local n = {}
  for _, s in pairs(items) do n[s.id] = (n[s.id] or 0) + s.qty end
  return n
end
local function SameCounts(before, items)
  local after = Counts(items)
  for id, n in pairs(before) do Eq(after[id], n, W.items[id][1]) end
  for id in pairs(after) do assert(before[id], "made something up") end
end
local function SortIt(ns, tab) ns.SortTab(ns.BankTabs()[tab or 1]) end
local function MessyTab()
  return { [1] = { id = HERB, qty = 20 }, [2] = { id = MANA, qty = 5 }, [3] = { id = PLAN, qty = 1 },
    [9] = { id = HEAL, qty = 2 }, [20] = { id = HEAL2, qty = 5 },
    [33] = { id = HEAL, qty = 4 }, [50] = { id = HELM, qty = 1 }, [92] = { id = HERB, qty = 3 },
      [98] = { id = ORE, qty = 7 } }
end

-- how it was up to 1.0.7
local function OnTheRight(ns) ns.SetAlign("Right") ns.SetSortBy("Value") return ns end

Test("sorting gives each kind its own column on the right, and leaves the books alone", function()
  local ns = OnTheRight(Reset()) W.bank = MessyTab() local before = Counts(W.bank) OpenBank()
  local preview = ns.SortPreview(1)
  SortIt(ns) W.Advance(60)
  Eq(Picture(W.bank), table.concat({ "..........hpfa", "..........h.f.", "..........H.o.", "..........m...",
    "..............", "..............", ".............." }, "\n"))
  Eq(W.bank[71].qty, 5) Eq(W.bank[72].qty, 1, "half stacks are joined") SameCounts(before, W.bank)
  Eq(W.moves, preview.moves)
  for slot = 1, 98 do
    Eq(preview.plan[slot] and preview.plan[slot].key, W.bank[slot] and tostring(W.bank[slot].id),
      "as the preview said, slot " .. slot)
  end
  Eq(ns.Sorting(), nil) assert(W.prints[#W.prints]:find("Tab 1 is sorted")) Eq(ns.SortPreview(1).moves, 0)
  Eq(#ns.Guild().lots, 0) Eq(#ns.db.journal, 0) Eq(W.cursor, nil)
  W.bags = { { id = HEAL, qty = 1 } } W.Deposit(1) W.Advance(5) Eq(W.bank[1].id, HEAL, "new things land on the left")
  Eq(#ns.db.journal, 0)
end)

for id = 200, 260 do
  W.items[id] = { "Thing " .. id % 9 .. " of " .. id, 1, 0, ({ 1, 5, 20 })[id % 3 + 1], 1,
    ({ 0, 2, 4, 7, 7, 9, 15, 3, 1 })[id % 9 + 1], id % 13, id % 60 }
end

Test("any tab can be sorted, however full and mixed up", function()
  local ns = OnTheRight(Reset()) OpenBank()
  math.randomseed(7)
  for round = 1, 16 do
    W.bank, W.moves = {}, 0
    local kinds, full = math.random(1, 61), round % 4 == 0 and 1 or math.random()
    for slot = 1, 98 do
      local id = 199 + math.random(1, kinds)
      if math.random() <= full then
        W.bank[slot] = { id = id, qty = math.random() < 0.5 and W.items[id][4] or math.random(1, W.items[id][4]) }
      end
    end
    local before, stacks = Counts(W.bank), 0
    for _ in pairs(W.bank) do stacks = stacks + 1 end
    local moves = ns.SortPreview(1).moves
    SortIt(ns) W.Advance(200)
    Eq(ns.Sorting(), nil) SameCounts(before, W.bank) Eq(ns.SortPreview(1).moves, 0, "round " .. round)
    assert(W.moves <= moves + 3, W.moves .. " moves instead of " .. moves) assert(moves <= 2 * stacks)
    local left, seen, last = 0, {}, nil
    for slot = 1, 98 do
      local s = W.bank[slot]
      if s and s.qty < W.items[s.id][4] then Eq(seen[s.id], nil, "one half stack each") seen[s.id] = true end
      left = left + (s and 1 or 0)
      if slot == 14 and left > 0 then last = true end
    end
    if last then assert(left > 84, "two free columns on the left if they fit") end
  end
  Eq(#ns.db.journal, 0)
end)

Test("too many kinds for the columns: related ones share", function()
  local ns = OnTheRight(Reset()) OpenBank() W.bank = {}
  -- all 12 kinds, one of each, and a column more for some
  for i, kind in ipairs({ { 0, 1 }, { 0, 5 }, { 0, 0 }, { 9, 1 }, { 7, 9 }, { 2, 1 }, { 4, 1 }, { 1, 0 }, { 15, 2 },
    { 15, 0 }, { 12, 0 }, { 0, 8, 264029 } }) do
    local id = kind[3] or 300 + i W.items[id] = { "Kind " .. i, 1, 0, 1, 1, kind[1], kind[2] }
    for _ = 1, i == 5 and 21 or 1 do W.bank[#W.bank + 1] = { id = id, qty = 1 } end
  end
  local p = ns.SortPreview(1) Eq(#p.legend, 12) Eq(p.legend[1].name, "Potions and elixirs") W.items[264029] = nil
  Eq(p.legend[4].name, "Recipes") Eq(p.legend[11].name, "Writs and waylaid")
  Eq(p.legend[12].name, "Quest, raid and keys")
  local columns, recipe = {}, nil
  for slot, item in pairs(p.plan) do
    local c = math.ceil(slot / 7) columns[c] = (columns[c] or 0) + 1 if item.group == "Recipes" then recipe = c end
  end
  Eq(columns[1], nil) Eq(columns[2], nil) assert(columns[3] and columns[14])
  Eq(columns[recipe], 1, "recipes keep their own")
end)

Test("every item in the game has a kind", function()
  local ns = Reset() OpenBank()
  local kinds = {
    ["Potions and elixirs"] = { { 0, 1 }, { 0, 2 }, { 0, 3 }, { 0, 4 } }, -- potion, elixir, flask, scroll
    ["Food and bandages"] = { { 0, 5 }, { 0, 7 } },
    -- bomb, armor kit, sharpening stone, scope, oil
    ["Other consumables"] = { { 0, 0 }, { 0, 6 }, { 0, 8 }, { 0, 14 }, { 0, 15 }, { 8, 0 } },
    -- the last one is a holy candle
    Recipes = { { 9, 0 }, { 9, 6 } }, ["Trade goods"] = { { 7, 5 }, { 7, 11 }, { 5, 0 }, { 3, 1 }, { 15, 1 } },
    Weapons = { { 2, 7 }, { 6, 2 } }, Armor = { { 4, 1 } }, Bags = { { 1, 0 }, { 11, 2 } },
    ["Pets and mounts"] = { { 15, 2 }, { 15, 5 } }, ["Quest, raid and keys"] = { { 12, 0 }, { 13, 0 } },
    ["Everything else"] = { { 15, 0 }, { 15, 3 }, { 15, 4 }, { 16, 1 }, { 20, 0 } },
      -- junk, holiday, crates, and ones that aren't in the game yet
    ["Writs and waylaid"] = { { 0, 8, 264029 }, { 12, 0, 22600 }, { 0, 8, 262890 }, { 0, 8, 248711 }, { 0, 8, 248549 } },
  }
  local n, id = 0, 300
  for name, list in pairs(kinds) do
    n = n + 1
    for _, kind in ipairs(list) do
      id = id + 1 local this = kind[3] or id
      W.items[this] = { "Thing", 1, 0, 1, 1, kind[1], kind[2] } W.bank = { { id = this, qty = 1 } }
      W.Fire("GUILDBANKBAGSLOTS_CHANGED") W.Advance(1)
      Eq(ns.SortPreview(1).legend[1].name, name, kind[1] .. "/" .. kind[2]) if kind[3] then W.items[this] = nil end
    end
  end
  Eq(n + 1, #ns.Brushes())
end)

Test("an older save: merged kinds keep their paint and place, and type comes first", function()
  local ns = Reset() W.bank = MessyTab() OpenBank() local db = ns.db Eq(ns.Guild().sortBy, "Type") CloseBank()
  db.version, db.settings.sortBy, db.settings.sortOrder = 5, "Rarity",
    { "Recipes", "Scrolls", "Armor", "Potions", "Oils and stones" }
  ns.Guild().align, ns.Guild().paint = nil, { { [1] = "Potions", [2] = "Bandages", [3] = "Oils and stones", [4] = "Reserved",
    [5] = "Recipes" } }
  ns = Load(db) OpenBank() Eq(db.version, 7) Eq(ns.Guild().sortBy, "Type") local paint = ns.Paint(1)
  Eq(paint[1], "Potions and elixirs") Eq(paint[2], "Food and bandages") Eq(paint[3], "Other consumables")
  Eq(paint[4], "Reserved") Eq(paint[5], "Recipes")
  local names = {} for i, b in ipairs(ns.Brushes()) do names[i] = b.name end
  Eq(table.concat(names, ", ", 1, 5), "Reserved, Recipes, Potions and elixirs, Armor, Other consumables") Eq(#names, 13)
  -- once only: what you pick after that stays
  ns.SetSortBy("Rarity") CloseBank() ns = Load(db) Eq(ns.Guild().sortBy, "Rarity")
end)

Test("protected tabs, and ones your rank can't use, are not sorted", function()
  local ns = Reset() W.bank, W.reserve = {}, MessyTab() OpenBank()
  SortIt(ns, 2) W.Advance(20) Eq(W.moves, 0) assert(W.prints[#W.prints]:find("Protected"))
  W.reserve, W.bank, W.noDeposit = nil, MessyTab(), true SortIt(ns) Eq(ns.Sorting(), nil)
  assert(W.prints[#W.prints]:find("rank"))
  W.noDeposit, W.remaining = nil, 0 SortIt(ns) Eq(ns.Sorting(), nil) W.remaining = nil
  CloseBank() SortIt(ns) Eq(ns.Sorting(), nil) Eq(W.moves, 0)
end)

Test("sorting one tab leaves the others alone", function()
  local ns = Reset() W.bank, W.reserve = MessyTab(), MessyTab() OpenBank() ns.ProtectTab(2, false)
  local before = Picture(W.reserve) SortIt(ns) W.Advance(60) Eq(Picture(W.reserve), before)
  before = Picture(W.bank) SortIt(ns, 2) W.Advance(60) Eq(Picture(W.reserve), before) Eq(Picture(W.bank), before)
end)

Test("what you take out while it sorts still goes to Selling", function()
  local ns = OnTheRight(Reset()) W.bank = MessyTab() OpenBank() SortIt(ns) W.Advance(1)
  ns.TakeToSell({ key = tostring(HELM), link = W.Link(HELM) }) Eq(W.bags[1], nil, "Sell waits its turn")
  local slot for s, item in pairs(W.bank) do if item.id == HELM and not item.locked then slot = s end end
  AutoStoreGuildBankItem(1, slot) W.Advance(60)
  Eq(ns.Sorting(), nil) Eq(#ns.Guild().lots, 1) Eq(ns.InHand(tostring(HELM)), 1) Eq(ns.SortPreview(1).moves, 0)
  Eq(#ns.db.journal, 1)
end)

Test("somebody else can use the tab while it sorts", function()
  local ns = OnTheRight(Reset()) W.bank = MessyTab() OpenBank() SortIt(ns) W.Advance(0.5)
  for slot = 1, 98 do if not W.bank[slot] then W.bank[slot] = { id = MANA, qty = 3 } break end end
  W.Advance(0.5) assert(ns.Sorting())
  for slot = 1, 98 do
    local s = W.bank[slot] if s and s.id == HERB and not s.locked then W.bank[slot] = nil break end
  end
  W.Advance(60) Eq(ns.Sorting(), nil) Eq(ns.SortPreview(1).moves, 0) Eq(#ns.db.journal, 0) Eq(#ns.Guild().lots, 0)
end)

Test("sorting stops when the bank closes, or when you say so", function()
  local ns = Reset() W.bank = MessyTab() local before = Counts(W.bank) OpenBank() SortIt(ns) W.Advance(1) CloseBank()
  Eq(ns.Sorting(), nil) local moves = W.moves W.Advance(20) Eq(W.moves, moves) SameCounts(before, W.bank)
  OpenBank() SortIt(ns) W.Advance(1) ns.StopSort("x") moves = W.moves W.Advance(20) Eq(W.moves, moves)
  Eq(#ns.db.journal, 0)
  SortIt(ns) W.Advance(1) ns.ProtectTab(1, true) Eq(ns.Sorting(), nil) ns.ProtectTab(1, false)
  SortIt(ns) W.Advance(60) Eq(ns.SortPreview(1).moves, 0)
end)

Test("a slow bank gets time, a stuck one doesn't get asked forever", function()
  local ns = Reset() W.bank = MessyTab() OpenBank() W.lag = 2.5 SortIt(ns) W.Advance(120) Eq(ns.SortPreview(1).moves, 0)
  W.bank, W.lag, W.bankRefuses = MessyTab(), nil, true SortIt(ns) W.Advance(120)
  Eq(ns.Sorting(), nil) assert(W.prints[#W.prints]:find("isn't answering"))
end)

Test("stacks that refuse to join don't hold up the rest", function()
  local ns = OnTheRight(Reset()) W.bank = MessyTab() W.bank[9].sticky, W.bank[33].sticky = true, true OpenBank() SortIt(ns)
  W.Advance(120)
  Eq(ns.Sorting(), nil) assert(W.prints[#W.prints]:find("is sorted")) Eq(W.bank[71].id, HEAL) Eq(W.bank[72].id, HEAL)
  Eq(W.bank[73].id, HEAL2)
end)

Test("the bank limits how fast you can move things: it offers the item again until the bank takes it", function()
  for _, limit in ipairs({ { burst = 4, seconds = 1 }, { burst = 1, seconds = 1.25 }, { burst = 3, seconds = 0.4 },
    { burst = 3, seconds = 1, swallow = true },
    { burst = 9, seconds = 0.4, late = true }, { burst = 3, seconds = 1, unlock = 0.4 } }) do
    local ns = Reset() W.bank = {}
    for i = 1, 40 do W.bank[i] = { id = ({ HEAL, PLAN, HERB, HELM, ORE, MANA })[i % 6 + 1], qty = 1 } end
    for _, id in ipairs({ 701, 702, 703 }) do
      W.items[id] = { "Plans: " .. id, 2, 0, 1, 10, 9, 4, id } W.bank[id - 640] = { id = id, qty = 1 }
    end
    local before = Counts(W.bank) OpenBank() local moves = ns.SortPreview(1).moves W.limit = limit
    local start = W.now SortIt(ns) while ns.Sorting() and W.now - start < 300 do W.Advance(0.1) end
    Eq(ns.SortPreview(1).moves, 0, "sorted") SameCounts(before, W.bank) Eq(W.cursor, nil)
    assert(W.prints[#W.prints]:find("is sorted"))
    local best = math.max(0, W.moves - limit.burst) * limit.seconds
    assert(W.moves <= moves + 3)
    assert(W.now - start < (limit.late and W.moves or best) * 1.25 + 2,
      ("%.0fs, the bank allows %.0fs"):format(W.now - start, best))
  end
end)

Test("nothing ever gets deleted: we never ask for it, and sorting never leaves an item on the cursor", function()
  local toc = io.open(ADDON_DIR .. "/SweatyGuildAccountant.toc"):read("*a") local files = 0
  for name in toc:gmatch("[%w_\\]+%.lua") do
    files = files + 1 local code = io.open(ADDON_DIR .. "/" .. name:gsub("\\", "/")):read("*a")
    for _, bad in ipairs({ "DeleteCursorItem", "DELETE_ITEM", "DELETE_GOOD", "DeleteItem", "DestroyItem" }) do
      assert(not code:find(bad), name .. " has " .. bad)
    end
  end
  assert(files > 5)
  -- every way it can end: refused, too fast, closed, combat, stopped by hand
  local function Ends(set, stop)
    local ns = Reset() W.bank = MessyTab() local before = Counts(W.bank) OpenBank() set() SortIt(ns)
    for i = 1, 400 do W.Advance(0.1) Eq(W.cursor, nil) if i == 15 and stop then stop(ns) end end
    W.combat = nil Eq(ns.Sorting(), nil) SameCounts(before, W.bank)
  end
  Ends(function() W.bankRefuses = true end) W.bankRefuses = nil
  Ends(function() W.limit = { burst = 2, seconds = 1 } end)
  Ends(function() W.limit = { burst = 2, seconds = 1 } end, CloseBank)
  Ends(function() W.limit = { burst = 2, seconds = 1 } end, function() W.combat = true end)
  Ends(function() end, function(ns) ns.StopSort("x") end)
end)

Test("sorting shows the tab in the bank's own window, stops in combat and tells you on the page", function()
  local ns = OnTheRight(Reset()) W.bank, W.reserve = MessyTab(), MessyTab() OpenBank() ns.ProtectTab(2, false)
  SortIt(ns, 2) Eq(W.currentTab, 2) W.Advance(1) W.combat = true W.Advance(1) W.combat = nil Eq(ns.Sorting(), nil)
  Eq(W.cursor, nil)
  Eq(ns.SortNote(2, false), "Can't sort in combat.") Eq(ns.SortNote(1, false), nil) Eq(ns.SortNote(2, true), nil)
  W.texts, W.frames = {}, {} ns.RedrawWindow() ns.ShowTab("sort") local seen
  for _, t in ipairs(W.texts) do
    if type(t.text) == "string" and t.text:find("move.*%. Can't sort in combat") then seen = true end
  end
  assert(seen, "the page says why")
  SortIt(ns, 2) Eq(ns.SortNote(2, false), nil) W.Advance(60) Eq(ns.SortPreview(2).moves, 0)
end)

Test("groups go where you drag them, and stay there", function()
  local ns = OnTheRight(Reset()) W.bank = MessyTab() OpenBank() W.frames = {} ns.RedrawWindow() ns.ShowTab("sort")
  local function Legend()
    local names = {} for i, g in ipairs(ns.SortPreview(1).legend) do names[i] = g.name end
    return table.concat(names, ", ")
  end
  local function Drag(from, to)
    local function Find(name)
      for _, f in ipairs(W.frames) do
        if f.scripts.OnDragStart and f.brush and f.brush.name == name and f.shown then return f end
      end
    end
    local a, b = Find(from), to and Find(to)
    if b then b.IsMouseOver = function() return true end end
    a.scripts.OnDragStart(a) a.scripts.OnDragStop(a) if b then b.IsMouseOver = nil end W.Advance(1)
  end
  local default = "Potions and elixirs, Recipes, Trade goods, Armor" Eq(Legend(), default)
  Drag("Armor", "Potions and elixirs") Eq(Legend(), "Armor, Potions and elixirs, Recipes, Trade goods")
  Drag("Potions and elixirs", "Trade goods") Eq(Legend(), "Armor, Recipes, Trade goods, Potions and elixirs")
  Drag("Recipes") Eq(Legend(), "Armor, Recipes, Trade goods, Potions and elixirs", "dropped on nothing")
  Eq(ns.SortPreview(1).plan[71].group, "Armor", "the preview follows")
  SortIt(ns) W.Advance(1) Drag("Recipes", "Armor") W.Advance(60)
  Eq(Picture(W.bank):sub(1, 14), "..........apfh", "not while it sorts")
  local saved = ns.db CloseBank() ns.Guild().sortOrder[1] = "Gone" ns = Load(saved) OpenBank()
  Eq(Legend(), "Recipes, Trade goods, Potions and elixirs, Armor", "one it lost goes last") ns.ResetGroups()
  Eq(Legend(), default) Eq(ns.Guild().sortOrder, nil)
end)

Test("trade goods stay together, quest and raid stuff gets its own spot", function()
  local ns = OnTheRight(Reset()) W.bank = {} local CORE, KEY, COIN, JUNK = 17011, 602, 603, 604
  W.items[600] = { "Heavy Leather", 1, 0, 20, 10, 7, 6 } W.items[601] = { "Silk Cloth", 1, 0, 20, 10, 7, 5 }
  W.items[605] = { "Citrine", 2, 0, 20, 10, 3, 0 }
  W.items[CORE] = { "Lava Core", 3, 0, 10, 1, 7, 0 } W.items[KEY] = { "Dull Iron Key", 1, 0, 1, 0, 13, 0 }
  W.items[COIN] = { "Zulian Coin", 2, 0, 20, 0, 12, 0 }
  W.items[JUNK] = { "Odd Feather", 1, 0, 20, 0, 15, 0, 1, "", 4 }
  for i, id in ipairs({ 600, CORE, 601, KEY, HERB, COIN, ORE, JUNK, 605 }) do W.bank[i * 5] = { id = id, qty = 1 } end
  OpenBank() W.frames = {} ns.RedrawWindow() ns.ShowTab("sort")
  local function Groups()
    local n = {} for i, g in ipairs(ns.SortPreview(1).legend) do n[i] = g.name .. " " .. g.stacks end
    return table.concat(n, ", ")
  end
  local function Click(id, button)
    for _, f in ipairs(W.frames) do
      if f.item and f.item.key == tostring(id) then f.scripts.OnClick(f, button) return end
    end
    error("not on the page")
  end
  Eq(Groups(), "Trade goods 5, Quest, raid and keys 4") Eq(ns.SortPreview(1).plan[92].key, tostring(CORE))
  Click(600, "RightButton") Eq(Groups(), "Trade goods 4, Quest, raid and keys 5") ns.Refresh()
  Click(CORE, "RightButton") Eq(Groups(), "Trade goods 5, Quest, raid and keys 4") ns.Refresh()
  Click(COIN, "RightButton")
  Eq(Groups(), "Trade goods 5, Everything else 1, Quest, raid and keys 3") Eq(ns.Guild().special[CORE], false)
  ns.Refresh()
  Click(600, "RightButton") Eq(ns.Guild().special[600], nil, "back to normal")
  Eq(Groups(), "Trade goods 6, Everything else 1, Quest, raid and keys 2")
  local saved = ns.db ns = Load(saved) OpenBank()
  Eq(Groups(), "Trade goods 6, Everything else 1, Quest, raid and keys 2", "it remembers")
  SortIt(ns) W.Advance(1) ns.ToggleSpecial(W.Link(CORE)) Eq(ns.Guild().special[CORE], false, "not while it sorts")
  W.Advance(60) Eq(ns.SortPreview(1).moves, 0)
end)

Test("writs and waylaid crates have their own spot, and your paint stays as it was", function()
  local ns = OnTheRight(Reset()) local WRIT, CRATE, OIL = 264029, 248711, 610
  W.items[WRIT] = { "Ornate Spyglass", 3, 0, 1, 1, 0, 8 } W.items[CRATE] = { "Artisan Fabrics", 2, 0, 5, 0, 0, 8 }
  W.items[OIL] = { "Wizard Oil", 1, 0, 5, 10, 0, 8 }
  W.bank = { [29] = { id = WRIT, qty = 1 }, [30] = { id = CRATE, qty = 2 }, [31] = { id = OIL, qty = 1 } }
  OpenBank() local paint = {} for slot = 29, 35 do paint[slot] = "Other consumables" end ns.SetPaint(1, paint)
  local function Where()
    local p, list = ns.SortPreview(1), {}
    for slot = 1, 98 do local item = p.plan[slot] if item then list[#list + 1] = slot .. " " .. item.group end end
    return table.concat(list, ", ")
  end
  Eq(Where(), "29 Other consumables, 92 Writs and waylaid, 93 Writs and waylaid")
  local after = CopyTable(ns.Paint(1)) for slot, name in pairs(paint) do Eq(after[slot], name) end
  -- painted over with the new one
  for slot = 29, 35 do ns.PaintSlot(1, slot, "Writs and waylaid") end
  Eq(Where(), "29 Writs and waylaid, 30 Writs and waylaid, 92 Other consumables")
  SortIt(ns) W.Advance(20) Eq(ns.SortPreview(1).moves, 0) Eq(W.bank[92].id, OIL)
  -- not something the guild has to keep, unless you say so
  Eq(ns.IsSpecial(W.Link(WRIT)), false) ns.ToggleSpecial(W.Link(WRIT)) Eq(ns.IsSpecial(W.Link(WRIT)), true)
  Eq(Where(), "29 Writs and waylaid, 85 Other consumables, 92 Quest, raid and keys")
  ns.ToggleSpecial(W.Link(WRIT)) Eq(next(ns.Guild().special), nil)
  for _, id in ipairs({ WRIT, CRATE, OIL }) do W.items[id] = nil end
end)

Test("inside a group it goes by rarity, value or type", function()
  local ns = OnTheRight(Reset()) W.bank = {}
  for i, t in ipairs({ { "Greater Healing Potion", 1, 40, 31 }, { "Healing Potion", 1, 10, 22 },
    { "Mana Potion", 3, 20, 32 }, { "Rage Potion", 2, 90, 12 } }) do
    W.items[400 + i] = { t[1], t[2], 0, 5, t[3], 0, 1, t[4] } W.bank[i * 9] = { id = 400 + i, qty = 5 }
  end
  OpenBank() ns.ShowTab("sort")
  local function Ids()
    local p, ids = ns.SortPreview(1), {} for i = 1, 4 do ids[i] = p.plan[91 + i].key:sub(3) end return table.concat(ids)
  end
  ns.SetSortBy("Rarity") Eq(Ids(), "3421", "rarest first, then what it does, then its level")
  ns.SetSortBy("Value") Eq(Ids(), "4132") ns.SetSortBy("Type") Eq(Ids(), "2134")
  Auctionator.API.v1.GetAuctionPriceByItemLink = function(_, link) return link:find("item:402") and 500 or nil end
  ns.SetSortBy("Value")
  Eq(Ids():sub(1, 1), "2", "the auction house pays more") Auctionator.API.v1.GetAuctionPriceByItemLink = function() end
  SortIt(ns) ns.SetSortBy("Type") Eq(ns.Guild().sortBy, "Value", "not while it sorts") W.Advance(60)
  Eq(ns.SortPreview(1).moves, 0)
end)

Test("the Sort bank page shows the tab before and after", function()
  local function Words(f) return type(f.text) == "table" and f.text.text
    or f.text end -- DaylightUI's buttons keep theirs a level deeper
  local function Shows(text)
    for _, list in ipairs({ W.texts, W.frames }) do
      for _, t in ipairs(list) do if type(Words(t)) == "string" and Words(t):find(text, 1, true) then return end end
    end
    error("nothing says " .. text, 2)
  end
  for _, daylight in ipairs({ false, true }) do
    if daylight then FakeDaylight() end
    local ns = Reset() W.bank, W.reserve = MessyTab(), { { id = FLASK, qty = 5 } } W.texts, W.frames = {}, {}
    ns.ShowTab("sort") Shows("Open the guild bank")
    OpenBank() ns.ShowTab("sort") local moves = ns.SortPreview(1).moves Shows(moves .. " moves.") Shows("Recipes (1)")
    local go, reserve for _, f in ipairs(W.frames) do
      if Words(f) == "Sort this tab" then go = f elseif Words(f) == "Reserve" and f.scripts.OnClick then reserve = f end
      if f.scripts.OnEnter then f.scripts.OnEnter(f) end
    end
    reserve:Click() Shows("never touched") Eq(go.enabled, false)
    for _, f in ipairs(W.frames) do
      if Words(f) == "Tab 1" and f.shown and f.scripts.OnClick then f.enabled = nil f:Click() end
    end
    go:Click() W.Advance(1) Shows("Sorting,") W.Advance(60) Shows("Tab 1 is sorted. " .. moves .. " moves in ")
    Eq(go.enabled, false)
    CloseBank() ns = Load(ns.db) W.texts, W.frames = {}, {} OpenBank() ns.ShowTab("sort") Shows("Already sorted.")
    W.items[HERB].loading = true ns.Refresh() Shows("Loading") W.items[HERB].loading = nil
    CloseBank() DaylightUI = nil
  end
end)

-- what's in the list, and what you could sell
local function BankRows()
  local t = {}
  for _, f in ipairs(W.frames) do
    if f.cells and f.item and Visible(f) then
      f.scripts.OnEnter(f)
      t[#t + 1] = f.item.name .. " " .. f.item.qty .. (Visible(f.grab) and f.grab.enabled and " sell" or "")
    end
  end
  table.sort(t) return table.concat(t, ", ")
end

Test("one tab for each bank tab. All has everything, in gray what's only to look at", function()
  for _, daylight in ipairs({ false, true }) do
    if daylight then FakeDaylight() end
    W.frames, W.texts = {}, {} -- forget the windows of earlier tests
    local ns = Reset()
    Auctionator = { API = { v1 = { GetAuctionAgeByItemLink = function() return 0 end,
      GetAuctionPriceByItemLink = function(_, link) return link:find("item:10:") and 1000 or 50000 end } } }
    W.bank, W.reserve = { { id = ORE, qty = 20 } }, { { id = FLASK, qty = 5 }, { id = ORE, qty = 7 } }
    W.log = { Dep("Mirelle", ORE, 20, 0, 5) }
    W.locked = { [2] = true } -- a reserve tab that's locked too
    OpenBank() W.Fire("GUILDBANKLOG_UPDATE") W.Advance(1)
    local function Picked(name) local b = BankTab(name) return b.picked or b.enabled == false end
    local function Worth()
      for _, t in ipairs(daylight and W.frames or W.texts) do
        if type(t.text) == "string" and t.text:find("^Worth") and Visible(t) then return Plain(t.text) end
      end
    end
    local function Gray()
      local t = {}
      for _, f in ipairs(W.frames) do
        if f.cells and f.item and Visible(f) and f.icon.alpha < 1 then
          assert(InCell(f, BANK.Item):find("^|cff9d9d9d")) t[#t + 1] = f.item.name .. " " .. f.item.qty
        end
      end
      table.sort(t) return table.concat(t, ", ")
    end
    BankTab("All"):Click() W.Advance(1) Eq(Picked("All"), true) Eq(Picked("Tab 1"), false)
    Eq(BankRows(), "Copper Ore 20 sell, Copper Ore 7, Flask of Tests 5") Eq(Gray(), "Copper Ore 7, Flask of Tests 5")
    Eq(Worth(), "Worth 1g 90s 0c after the cut", "gray doesn't count")
    assert(TipOf(BankTab("All")):find("^All\nEvery tab"))
    BankTab("Reserve"):Click() W.Advance(1) Eq(Picked("Reserve"), true) Eq(Picked("All"), false)
    Eq(BankRows(), "Copper Ore 7, Flask of Tests 5") Eq(Gray(), "", "normal on its own tab")
    Eq(Worth(), "Worth 24g 41s 50c after the cut", "what that tab is worth")
    Eq(TipOf(BankTab("Reserve")), "Reserve\nProtected, never sold.")
    BankTab("Tab 1"):Click() W.Advance(1) Eq(BankRows(), "Copper Ore 20 sell") Eq(Worth(), "Worth 1g 90s 0c after the cut")
    Eq(TipOf(BankTab("Tab 1")), "")
    -- a locked one that isn't protected
    ns.ProtectTab(2, false) BankTab("Reserve"):Click() W.Advance(1) Eq(BankRows(), "Copper Ore 7, Flask of Tests 5")
    Eq(TipOf(BankTab("Reserve")), "Reserve\nLocked, your rank can't take from it.")
    for _, item in pairs(ns.ScanBank(true, 2)) do item.view = 2 ns.TakeToSell(item, true) W.Advance(5) end
    Eq(#ns.Guild().lots, 0) Eq(#ns.db.journal, 0)
    BankTab("All"):Click() W.Advance(1) Eq(Gray(), "Copper Ore 7, Flask of Tests 5")
    -- one you can take from: All sells from both, a tab only what's in it
    W.locked = nil W.Fire("GUILD_ROSTER_UPDATE") W.Advance(1) Eq(BankRows(), "Copper Ore 27 sell, Flask of Tests 5 sell")
    Eq(Gray(), "") BankTab("Reserve"):Click() W.Advance(1) Eq(BankRows(), "Copper Ore 7 sell, Flask of Tests 5 sell")
    RowOf("Copper Ore").grab:Click() W.Advance(8)
    Eq(Lot(ns, 1).hand, 7) Eq(W.bank[1].qty, 20) Eq(BankRows(), "Flask of Tests 5 sell")
    -- away from the bank it stays, for the last known inventory
    CloseBank() W.Advance(1) Eq(Picked("Reserve"), true) Eq(BankRows(), "Flask of Tests 5")
    BankTab("All"):Click() W.Advance(1) local grab = RowOf("Copper Ore").grab
    Eq(Visible(grab), true, "gray until you're back") Eq(grab.enabled, false)
    DaylightUI, Auctionator = nil, W.auctionator
  end
end)

Test("every item for sale in the bank has its own button, and quick clicks all count", function()
  for _, daylight in ipairs({ false, true }) do
    if daylight then FakeDaylight() end
    W.frames, W.texts = {}, {}
    local ns = Reset()
    W.bank = { { id = ORE, qty = 20 }, { id = ORE, qty = 12 }, { id = ORE, qty = 7 }, { id = SWORD, qty = 1 },
      { id = FLASK, qty = 5 } }
    W.reserve = { { id = JUNK, qty = 5 } }
    OpenBank() ns.ShowTab("bank") BankTab("All"):Click()
    local function Bags() local n = {} for _, i in pairs(W.bags) do n[i.id] = (n[i.id] or 0) + i.qty end return n end
    Eq(TipOf(RowOf("Copper Ore").grab), "Take a stack to sell\nShift-click takes all. Put it back to undo.")
    Eq(Visible(RowOf("Broken Tooth").grab), false, "protected") Eq(Under("Sell Copper"), nil)
    Clicks(RowOf("Copper Ore")) Eq(RowOf("Copper Ore").tint.shown, false, "nothing to pick a row for")
    -- one after the other, faster than the bank
    for _, name in ipairs({ "Copper Ore", "Sword of Testing" }) do RowOf(name).grab:Click() end
    Eq(ns.Taking(), true) W.Advance(12) Eq(ns.Taking(), false)
    local bags = Bags() Eq(bags[ORE], 20, "the biggest stack") Eq(bags[SWORD], 1)
    Eq(#ns.Guild().lots, 2) Eq(BankRows(), "Broken Tooth 5, Copper Ore 19 sell, Flask of Tests 5 sell")
    -- the same one twice is two stacks, and a third click has nothing left to take
    for _ = 1, 3 do RowOf("Copper Ore").grab:Click() end W.Advance(12) Eq(Bags()[ORE], 39) Eq(ns.InHand("10"), 39)
    Eq(BankRows(), "Broken Tooth 5, Flask of Tests 5 sell") Eq(#W.prints, 0, W.prints[1])
    -- all of it
    W.bank = { { id = ORE, qty = 20 }, { id = ORE, qty = 12 } } W.Fire("GUILDBANKBAGSLOTS_CHANGED") W.Advance(2)
    W.shift = true RowOf("Copper Ore").grab:Click() W.shift = false W.Advance(12) Eq(Bags()[ORE], 71)
    -- walking away stops the rest
    W.bank = { { id = ORE, qty = 20 }, { id = SWORD, qty = 1 } } W.Fire("GUILDBANKBAGSLOTS_CHANGED") W.Advance(2)
    RowOf("Copper Ore").grab:Click() RowOf("Sword of Testing").grab:Click() CloseBank() W.Advance(5)
    Eq(ns.Taking(), false) Eq(Bags()[SWORD], 1) Eq(W.bank[2].id, SWORD)
    DaylightUI = nil
  end
end)

Test("reserved items are red and without a button, what we'd reserve is only advice", function()
  local red, blue = "|cffff6666Reserved|r", "|cff33ccffReserve it|r"
  for _, daylight in ipairs({ false, true }) do
    if daylight then FakeDaylight() end
    W.frames, W.texts = {}, {}
    local ns = Reset() OpenBank() ns.PaintSlot(1, 98, ns.RESERVED)
    -- one that raiders use, some ore for sale and some on a reserved square, and a protected tab
    W.bank = { { id = ORE, qty = 20 }, { id = FLASK, qty = 5 }, [98] = { id = ORE, qty = 7 } }
    W.reserve = { { id = SWORD, qty = 1 } } W.Fire("GUILDBANKBAGSLOTS_CHANGED") W.Advance(6) ns.ShowTab("bank")
    BankTab("All"):Click()
    local function Rows()
      local t = {}
      for _, f in ipairs(W.frames) do
        if f.cells and f.item and Visible(f) then
          local advice = f.cells[BANK.Advice][1]
          Eq(advice.text == red, not Visible(f.grab), f.item.name)
          Eq(f.item.advice == "Reserved", advice.text == red, f.item.name) assert((advice.alpha or 1) == 1, "easy to read")
          t[#t + 1] = f.item.name .. " " .. f.item.qty .. (advice.text == red and " kept" or advice.text == blue and " advice" or "")
            .. (f.icon.alpha < 1 and " gray" or "")
        end
      end
      table.sort(t) return table.concat(t, ", ")
    end
    Eq(Rows(), "Copper Ore 20, Copper Ore 7 kept gray, Flask of Tests 5 advice, Sword of Testing 1 kept gray")
    assert(TipOf(RowOf("Flask of Tests")):find("Reserve it: The guild needs it, so better not sell it.", 1, true))
    assert(TipOf(RowOf("Sword of Testing")):find("Reserved: On a reserved square, or in a protected or locked tab.", 1, true))
    Under("Best to sell 1"):Click() Eq(Rows(), "Copper Ore 20")
    Under("Reserve it 1"):Click() Eq(Rows(), "Flask of Tests 5 advice")
    Under("Reserved 2"):Click() Eq(Rows(), "Copper Ore 7 kept gray, Sword of Testing 1 kept gray")
    BankTab("Reserve"):Click() W.Advance(1) Eq(Rows(), "Sword of Testing 1 kept") Eq(Under("Keep"), nil)
    BankTab("Tab 1"):Click() W.Advance(1) Under("All 3"):Click()
    Eq(Rows(), "Copper Ore 20, Copper Ore 7 kept, Flask of Tests 5 advice", "a reserved square never has a button")
    -- it's up to you, and then it's for sale like the rest
    RowOf("Flask of Tests").grab:Click() W.Advance(8) Eq(ns.InHand(tostring(FLASK)), 5) Eq(W.bank[2], nil)
    -- the window opened on one of the old names
    for old, now in pairs({ ["bank:Reserve"] = "bank:Reserve it", ["bank:Keep"] = "bank:Reserved" }) do
      ns.db.settings.openOn.guildBank = old ns = Load(ns.db) Eq(ns.db.settings.openOn.guildBank, now)
    end
    CloseBank() DaylightUI = nil
  end
end)

Test("a vendor compared to the auction house: only where there's a price", function()
  local prices = { [ORE] = 10, [SWORD] = 1, [JUNK] = 500 }
  Auctionator = { API = { v1 = { GetAuctionAgeByItemLink = function() return 0 end,
    GetAuctionPriceByItemLink = function(_, link) return prices[tonumber(link:match("item:(%d+)"))] end } } }
  local ns = Reset() W.frames, W.texts = {}, {} ns.RedrawWindow()
  W.bank = { { id = ORE, qty = 20 }, { id = SWORD, qty = 1 }, { id = FLASK, qty = 5 }, { id = JUNK, qty = 5 } }
  OpenBank() ns.ShowTab("bank")
  local function Vendor(name) return Plain(InCell(RowOf(name), BANK.Vendor)) end
  Eq(Vendor("Copper Ore"), "1s 0c |cff9d9d9d(-44%)|r", "9c after the cut")
  Eq(Vendor("Sword of Testing"), "10s 0c", "nothing left after the cut")
  Eq(Vendor("Flask of Tests"), "10s 0c", "no price")
  Eq(Vendor("Broken Tooth"), "15c", "goes to a vendor anyway")
  W.items[ORE][5] = 0 ns.Refresh() Eq(Vendor("Copper Ore"), "-", "no vendor wants it") W.items[ORE][5] = 5
  Auctionator = W.auctionator
end)

Test("no tab breaks on an item that's still loading, or one we know nothing about", function()
  for _, daylight in ipairs({ false, true }) do
    if daylight then FakeDaylight() end
    W.frames, W.texts = {}, {}
    local ns = Reset() W.bank, W.reserve = { { id = ORE, qty = 20 }, { id = SWORD, qty = 1 } }, {}
    W.reserve[1], W.log = { id = FLASK, qty = 5 }, { Dep("Mirelle", ORE, 20, 0, 5) }
    OpenBank() W.Fire("GUILDBANKLOG_UPDATE") W.Advance(1) Take(ns, ORE)
    W.SaleMail("Mystery Meat", 1, 1000, 50, 0) Mail() Eq(ns.db.journal[#ns.db.journal].link, nil)
    local function Open(tab)
      if tab.enabled ~= false then tab:Click() end W.Advance(1)
      for _, f in ipairs(W.frames) do if f.scripts.OnEnter and Visible(f) then f.scripts.OnEnter(f) end end
    end
    for _, loading in ipairs({ true, false }) do
      for _, item in pairs(W.items) do item.loading = loading or nil end
      ns.ShowTab("sort") Open(BankTab("Tab 1")) Open(BankTab("Reserve"))
      ns.ShowTab("bank") Open(BankTab("Tab 1")) Open(BankTab("Reserve")) Open(BankTab("All")) local gray = 0
      for _, f in ipairs(W.frames) do
        if f.cells and f.item and f.item.gray and Visible(f) then
          gray = gray + 1 Eq(InCell(f, BANK.Item), "|cff9d9d9d" .. (loading and "loading..." or "Flask of Tests") .. "|r")
        end
      end
      Eq(gray, 1) Open(Under("Selling"))
      Open(Under("Ledger")) Open(Under("My own")) assert(RowOf("Mystery Meat")) Open(Under("The guild's"))
      Open(Under("Report")) Open(Under("All time")) Open(Under("My own"))
    end
    CloseBank() DaylightUI = nil
  end
end)

Test("nothing gets taken from or moved in a tab that's locked for your rank", function()
  W.frames, W.texts = {}, {}
  local ns = OnTheRight(Reset()) W.bank, W.reserve = { { id = SWORD, qty = 1 } }, MessyTab() OpenBank() ns.ProtectTab(2, false)
  W.Advance(1)
  local item = ns.ScanBank(false, "All")["20"]
  W.locked = { [1] = true } W.Fire("GUILD_ROSTER_UPDATE") W.Advance(1)
  assert(BankTab("Tab 1").text:find("LOCK")) Eq(ns.ScanBank(false, "All")["20"], nil)
  ns.TakeToSell(item, true) W.Advance(5) Eq(W.bank[1].id, SWORD) Eq(#ns.Guild().lots, 0) Eq(#ns.db.journal, 0)
  -- sorting skips it
  ns.ShowTab("sort") SortIt(ns, 1) Eq(ns.Sorting(), nil) assert(W.prints[#W.prints]:find("rank"))
  local go
  for _, f in ipairs(W.frames) do if f.text == "Sort this tab" then go = f end end
  assert(BankTab("Tab 1").text:find("ff808080Tab 1", 1, true)) BankTab("Tab 1"):Click()
  Eq(TipOf(BankTab("Tab 1")), "Tab 1\nPreview only. Your rank can't move items in this tab.")
  -- but you can look at it. nothing in there can be painted or changed
  local function Says(text) for _, t in ipairs(W.texts) do if t.text == text then return true end end end
  local slots, buttons = {}, {}
  for _, f in ipairs(W.frames) do
    if f.count and f.rarity then slots[#slots + 1] = f elseif type(f.text) == "string" then buttons[f.text] = f end
  end
  W.Advance(1) Eq(go.enabled, false) Eq(Says("Preview only. Your rank can't move items in this tab."), true)
  Eq(slots[92].item.group, "Weapons") Eq(buttons["Auto-assign"].enabled, false)
  slots[92].scripts.OnMouseDown(slots[92], "LeftButton") slots[92].scripts.OnClick(slots[92], "RightButton")
  W.Advance(1) Eq(next(ns.Paint(1)), nil) Eq(next(ns.Guild().special), nil)
  BankTab("Reserve"):Click() go:Click() Eq(ns.Sorting().tab, 2) W.Advance(60) Eq(ns.SortPreview(2).moves, 0) Eq(W.bank[1].id, SWORD)
  W.locked[2] = true ns.Refresh() Eq(go.enabled, false)
  Eq(Says("Preview only. Your rank can't move items in this tab."), true)
  W.locked = nil ns.ShowTab("bank") W.Fire("GUILD_ROSTER_UPDATE") W.Advance(1)
  Take(ns, SWORD) Eq(Lot(ns, 1).hand, 1)
end)

-- the orange banner on the page that's open: what it says, or nil when there's none
local function Banner()
  for _, f in ipairs(W.frames) do
    if f.says and f.shown and f.parent.shown then Eq(f.h, 30, "only at the top") return f.says.text end
  end
end
Test("away from the bank you see how it looked last time, with a banner that says so", function()
  for _, daylight in ipairs({ false, true }) do
    if daylight then FakeDaylight() end
    W.frames, W.texts = {}, {}
    local ns = Reset()
    W.bank, W.reserve = { { id = ORE, qty = 20 }, [50] = { id = SWORD, qty = 1 } }, { { id = FLASK, qty = 5 } }
    ns.ShowTab("bank") Eq(Banner(), nil, "never been there") Eq(BankRows(), "") Eq(ns.LastLook(), nil)
    OpenBank() BankTab("All"):Click() Eq(Banner(), nil, "the real thing")
    Eq(BankRows(), "Copper Ore 20 sell, Flask of Tests 5, Sword of Testing 1 sell")
    Take(ns, SWORD) CloseBank() Eq(BankRows(), "Copper Ore 20, Flask of Tests 5")
    Eq(Banner(), "Last known inventory (just now). Open the guild bank to update it.")
    -- a day later, after a restart, somebody else was there
    local link = GetGuildBankItemLink GetGuildBankItemLink = function() error("not there") end
    W.frames, W.texts = {}, {} ns = Load(ns.db) W.Advance(26 * 3600) ns.ShowTab("bank")
    BankTab("All"):Click()
    Eq(BankRows(), "Copper Ore 20, Flask of Tests 5")
    Eq(Banner(), "Last known inventory (26 hours ago). Open the guild bank to update it.")
    local lots = #ns.Guild().lots Take(ns, ORE) Eq(#ns.Guild().lots, lots, "can't sell from a picture")
    assert(W.prints[#W.prints]:find("Open the guild bank first"))
    GetGuildBankItemLink = link W.bank = { { id = ORE, qty = 7 } }
    W.Fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 10) W.Advance(0.5) Eq(Banner(), "Loading the guild bank...")
    Eq(BankRows(), "Copper Ore 20, Flask of Tests 5")
    W.Advance(1.5) Eq(Banner(), nil, "live again, no reload") Eq(BankRows(), "Copper Ore 7 sell, Flask of Tests 5")
    -- the other pages have no banner
    CloseBank() assert(Banner()) DaylightUI = nil
  end
end)

Test("the last look has the item's own icon, the bank can say question mark", function()
  W.frames, W.texts = {}, {}
  local ns = Reset() W.bank = { { id = ORE, qty = 20 } } W.items[ORE][11] = 4321 OpenBank()
  Eq((ns.BankSlot(1, 1)), 134400) CloseBank() ns.ShowTab("bank")
  Eq(ns.ScanBank()["10"].icon, 4321) Eq(RowOf("Copper Ore").icon.texture, 4321)
  Eq(ns.SortPreview(1).now[1].icon, 4321)
  W.items[ORE].loading = true Eq((ns.BankSlot(1, 1)), 4321, "before it has loaded")
  W.items[ORE].loading, W.items[ORE][11] = nil, nil
end)

Test("the last look only believes a tab is empty once it had time to load", function()
  W.frames, W.texts = {}, {}
  local ns = Reset() W.bank, W.reserve = { { id = ORE, qty = 20 } }, { { id = FLASK, qty = 5 } } OpenBank() CloseBank()
  ns.ShowTab("bank") BankTab("All"):Click()
  local function Seen(tab) local bank = ns.Guild().bank return bank[tab] and bank[tab].items end
  Eq(Seen(1)[1][2], 20) Eq(Seen(2)[1][2], 5)
  local full = W.bank W.bank = {} OpenBank() Eq(Seen(1)[1][2], 20, "still loading") CloseBank()
  Eq(BankRows(), "Copper Ore 20, Flask of Tests 5")
  OpenBank() W.bank = full W.Fire("GUILDBANKBAGSLOTS_CHANGED") W.Advance(1) Eq(Seen(1)[1][2], 20) W.bank = {}
  W.Advance(6) Eq(next(Seen(1)), nil, "it's really empty") Eq(Seen(2)[1][2], 5)
  W.bank = full W.Fire("GUILDBANKBAGSLOTS_CHANGED") W.Advance(1) Eq(Seen(1)[1][2], 20)
  W.bank, W.reserve = {}, {} CloseBank() Eq(Seen(1)[1][2], 20, "the game forgets the bank as it closes")
  Eq(Seen(2)[1][2], 5)
  -- an item without a link yet, and a tab that's gone
  W.bank, W.reserve = { { id = ORE, qty = 3 } }, nil local link = GetGuildBankItemLink
  GetGuildBankItemLink = function() end OpenBank() Eq(Seen(1)[1][2], 20) Eq(Seen(2), nil)
  GetGuildBankItemLink = link W.Fire("GUILDBANKBAGSLOTS_CHANGED") W.Advance(1) Eq(Seen(1)[1][2], 3) CloseBank()
end)

Test("the Sort bank page shows the last look too, but doesn't sort", function()
  W.frames, W.texts = {}, {}
  local ns = Reset() W.bank, W.reserve = MessyTab(), MessyTab() OpenBank() W.locked = { [2] = true } ns.ShowTab("sort")
  Eq(Banner(), nil)
  local moves = ns.SortPreview(1).moves CloseBank() W.locked = nil local before = Picture(W.bank)
  assert(Banner():find("Last known inventory", 1, true)) Eq(ns.SortPreview(1).moves, moves)
  Eq(ns.BankTabs()[2].locked, true, "as it was")
  local go for _, f in ipairs(W.frames) do if f.text == "Sort this tab" then go = f end end Eq(go.enabled, false)
  ns.SortTab(ns.BankTabs()[1]) Eq(ns.Sorting(), nil) W.Advance(5) Eq(Picture(W.bank), before)
  ns.MoveGroup("Armor", "Potions and elixirs") Eq(ns.SortPreview(1).legend[1].name, "Armor", "you can still plan")
  OpenBank() Eq(Banner(), nil) ns.ShowTab("sort") Eq(go.enabled, true) SortIt(ns) W.Advance(60) CloseBank()
  ns.ShowTab("sort") Eq(ns.SortPreview(1).moves, 0, "it remembers the sorted tab")
end)

-- painting. squares are slots, first to last
local function Brush(ns, first, last, name, tab) for slot = first, last do ns.PaintSlot(tab or 1, slot, name) end end
local function Reserve(ns, first, last, tab) Brush(ns, first, last, ns.RESERVED, tab) end
local function IsReserved(ns, slot, tab) return ns.Paint(tab or 1)[slot] == ns.RESERVED end
-- the right two columns, with what's in there put in afterwards, so it stays
local function ReservedRight(items)
  local ns = OnTheRight(Reset()) OpenBank() Reserve(ns, 85, 98) W.bank = items W.Fire("GUILDBANKBAGSLOTS_CHANGED") W.Advance(6)
  return ns
end
local function Lines(...) return table.concat({ ... }, "\n") end

Test("nothing is painted until you do it, and it's per tab", function()
  local ns = Reset() W.bank, W.reserve = MessyTab(), MessyTab() OpenBank() ns.ProtectTab(2, false)
  Eq(next(ns.Paint(1)), nil) Eq(next(ns.Paint(2)), nil)
  Reserve(ns, 90, 98) Brush(ns, 1, 2, "Recipes") Eq(next(ns.Paint(2)), nil)
  ns = Load(ns.db) Eq(IsReserved(ns, 98), true, "it remembers") Eq(IsReserved(ns, 89), false)
  Eq(ns.Paint(1)[2], "Recipes")
  ns.PaintSlot(1, 98, nil) Eq(IsReserved(ns, 98), false) Eq(IsReserved(ns, 97), true)
  OpenBank() Reserve(ns, 7, 7, 2) ns.ProtectTab(2, true) Eq(next(ns.Paint(2)), nil, "protected already")
  Reserve(ns, 9, 9, 2)
  ns.ProtectTab(2, false) Eq(IsReserved(ns, 7, 2), true, "but it keeps what you painted")
  Eq(IsReserved(ns, 9, 2), false)
  ns.SetPaint(1, {}) Eq(next(ns.Paint(1)), nil) Eq(IsReserved(ns, 7, 2), true, "only that tab")
end)

Test("sorting packs up against reserved squares and never touches them", function()
  local items = MessyTab() items[90] = { id = HEAL, qty = 1 } local before = Counts(items)
  local ns = ReservedRight(items)
  local preview = ns.SortPreview(1) Eq(preview.now[92], nil) Eq(preview.reserved[92].key, tostring(HERB))
  Eq(preview.plan[92], nil)
  SortIt(ns) W.Advance(1) Reserve(ns, 15, 15) Eq(IsReserved(ns, 15), false, "not while it sorts") W.Advance(60)
  Eq(Picture(W.bank), Lines("........hpfa.f", "........h.....", "........H.....", "........m.....", "..............",
    "............h.", ".............o"))
  Eq(W.bank[90].qty, 1, "a half stack in there stays half") Eq(W.bank[92].qty, 3) SameCounts(before, W.bank)
  Eq(ns.SortPreview(1).moves, 0)
  -- only a few squares, in the middle of a column
  ns.SetPaint(1, {}) local helm = W.bank[78] W.bank[78] = nil Reserve(ns, 93, 94) W.bank[94] = helm SortIt(ns)
  W.Advance(60)
  Eq(Picture(W.bank), Lines("...........hpf", "...........h..", "...........H.a", "...........m.f", ".............o",
    "..............", ".............."))
end)

Test("a kind you painted squares for fills those first, in order", function()
  local ns = OnTheRight(Reset()) W.bank = MessyTab() local before = Counts(W.bank) OpenBank()
  Brush(ns, 1, 2, "Recipes") Brush(ns, 10, 12, "Potions and elixirs") Brush(ns, 40, 40, "Bags")
  local plan = ns.SortPreview(1).plan Eq(plan[1].group, "Recipes") Eq(plan[2], nil) SortIt(ns) W.Advance(60)
  Eq(Picture(W.bank), Lines("p..........mfa", "............f.", ".h..........o.", ".h............", ".H............",
    "..............", ".............."), "the fourth potion goes where there's room")
  SameCounts(before, W.bank) Eq(ns.SortPreview(1).moves, 0) Eq(ns.ScanBank()[tostring(PLAN)].qty, 1, "still for sale")
  -- all painted for something that isn't there: everything still has a place
  Brush(ns, 1, 98, "Bags") SortIt(ns) W.Advance(60) Eq(ns.SortPreview(1).moves, 0) SameCounts(before, W.bank)
  ns.SetPaint(1, {}) SortIt(ns) W.Advance(60) ns.PaintSlot(1, 5, "Gone")
  Eq(ns.SortPreview(1).moves, 0, "a kind that doesn't exist any more is no paint")
end)

Test("align left, right, top or bottom is for inside a group, the groups stay put", function()
  local ns = Reset() W.bank = MessyTab() W.bank[60] = { id = HELM, qty = 1 }
  for slot = 61, 69 do W.bank[slot] = { id = PLAN, qty = 1 } end local before = Counts(W.bank) OpenBank()
  local function Sorted(side)
    if side then ns.SetAlign(side) end
    local plan = ns.SortPreview(1).plan SortIt(ns) W.Advance(60) SameCounts(before, W.bank)
    for slot = 1, 98 do Eq(plan[slot] and plan[slot].key, W.bank[slot] and tostring(W.bank[slot].id)) end
    Eq(ns.SortPreview(1).moves, 0) return Picture(W.bank)
  end
  local empty = ".............."
  Eq(Sorted(), Lines(".........hppoa", ".........hppfa", ".........Hppf.", ".........mp...", "..........p...",
    "..........p...", "..........p..."), "left if you never picked one")
  Eq(Sorted("Right"), Lines(".........hppoa", ".........hppfa", ".........Hppf.", ".........m.p..", "...........p..",
    "...........p..", "...........p.."))
  Eq(Sorted("Top"), Lines(".........hppoa", ".........hppfa", ".........Hppf.", ".........mpp..", "..........pp..",
    empty, empty))
  Eq(Sorted("Bottom"), Lines(empty, empty, "..........pp..", ".........mpp..", ".........Hppf.", ".........hppfa",
    ".........hppoa"))
  -- not while it sorts, and it's still there after a reload
  W.bank[1] = { id = ORE, qty = 1 } before[ORE] = before[ORE] + 1 SortIt(ns) ns.SetAlign("Left")
  Eq(ns.Guild().align, "Bottom") W.Advance(60) CloseBank() ns = Load(ns.db) OpenBank() Eq(ns.Guild().align, "Bottom")
  -- the same in squares you painted, and Auto-assign paints the same ones for every side
  ns.SetPaint(1, {}) for slot = 29, 42 do ns.PaintSlot(1, slot, "Potions and elixirs") end
  local paint = CopyTable(ns.Paint(1))
  local function Potions(side)
    ns.SetAlign(side) local slots = {}
    for slot = 1, 98 do
      local item = ns.SortPreview(1).plan[slot]
      if item and item.group == "Potions and elixirs" then slots[#slots + 1] = slot end
    end
    return table.concat(slots, " ")
  end
  Eq(Potions("Left"), "29 30 31 32") Eq(Potions("Right"), "36 37 38 39") Eq(Potions("Top"), "29 30 36 37")
  Eq(Potions("Bottom"), "34 35 41 42") for slot = 1, 98 do Eq(ns.Paint(1)[slot], paint[slot]) end
  ns.AutoPaint(1) paint = CopyTable(ns.Paint(1)) ns.SetAlign("Right") ns.AutoPaint(1)
  for slot = 1, 98 do Eq(ns.Paint(1)[slot], paint[slot]) end
end)

Test("any tab can be aligned to any side, painted or not", function()
  local ns = Reset() OpenBank() math.randomseed(23) local names = ns.Brushes()
  for round = 1, 24 do
    local kinds, sorted = math.random(1, 61), nil
    W.bank, ns.Guild().paint, ns.Guild().strays = {}, {}, {}
    local full = round > 20 and 1 or math.random() * 0.9
    for slot = 1, 98 do
      local id = 199 + math.random(1, kinds)
      if math.random() <= full then W.bank[slot] = { id = id, qty = math.random(1, W.items[id][4]) } end
    end
    local before = Counts(W.bank)
    if round % 2 == 0 then
      for slot = 1, 98 do
        if math.random() < 0.3 then Brush(ns, slot, slot, names[math.random(2, #names)].name) end
      end
    end
    for _, side in ipairs(ns.ALIGN) do
      ns.SetAlign(side) SortIt(ns) W.Advance(200) SameCounts(before, W.bank)
      Eq(ns.SortPreview(1).moves, 0, side .. ", round " .. round)
      if round % 2 == 1 then
        -- every group has the same squares on every side, and with Auto-assign's paint nothing moves
        ns.AutoPaint(1) Eq(ns.SortPreview(1).moves, 0, "painted, " .. side .. ", round " .. round)
        local paint = "" for slot = 1, 98 do paint = paint .. (ns.Paint(1)[slot] or "") .. "," end
        Eq(paint, sorted or paint) sorted = paint ns.SetPaint(1, {})
      end
    end
  end
end)

Test("click the order inside a group again to turn it around", function()
  for _, daylight in ipairs({ false, true }) do
    if daylight then FakeDaylight() end
    W.frames = {} local ns = Reset() W.bank = {}
    for i, t in ipairs({ { "Greater Healing Potion", 1, 40, 31 }, { "Healing Potion", 1, 10, 22 },
      { "Mana Potion", 3, 20, 32 }, { "Rage Potion", 2, 90, 12 } }) do
      W.items[400 + i] = { t[1], t[2], 0, 5, t[3], 0, 1, t[4] } W.bank[i * 9] = { id = 400 + i, qty = 5 }
    end
    W.bank[50] = { id = PLAN, qty = 1 } OpenBank() ns.ShowTab("sort") local buttons = {}
    for _, f in ipairs(W.frames) do
      local text = type(f.text) == "table" and f.text.text or f.text
      if type(text) == "string" and f.scripts.OnClick then buttons[text] = f end
    end
    -- the potions, and which button has an arrow
    local function Now()
      local p, ids = ns.SortPreview(1), "" for slot = 85, 88 do ids = ids .. p.plan[slot].key:sub(3) end
      Eq(p.plan[92].group, "Recipes", "the groups stay in order")
      for _, by in ipairs(ns.SORT_BY) do
        local arrow = buttons[by].arrow
        if arrow.shown then ids = ids .. " " .. by .. (arrow.coords[3] == 1 and " up" or " down") end
      end
      return ids
    end
    local function Click(by) buttons[by]:Click() W.Advance(1) return Now() end
    Eq(Now(), "2134 Type up") Eq(Click("Type"), "4312 Type down") Eq(Click("Type"), "2134 Type up")
    Eq(Click("Value"), "4132 Value down") Eq(Click("Value"), "2314 Value up")
    Eq(Click("Rarity"), "3421 Rarity down", "a new one starts the normal way")
    Eq(Click("Rarity"), "2143 Rarity up", "same rarity: still by type")
    SortIt(ns) buttons.Rarity:Click() Eq(ns.Guild().sortBack, true, "not while it sorts") W.Advance(60)
    Eq(ns.SortPreview(1).moves, 0) CloseBank() ns = Load(ns.db) Eq(ns.SortsUp(), true) Eq(ns.Guild().sortBy, "Rarity")
    -- and the side
    W.frames = {} OpenBank() ns.ShowTab("sort") for _, f in ipairs(W.frames) do
      local text = type(f.text) == "table" and f.text.text or f.text
      if type(text) == "string" and f.scripts.OnClick then buttons[text] = f end
    end
    for _, side in ipairs({ "Top", "Right", "Bottom", "Left" }) do
      buttons[side]:Click() W.Advance(1) Eq(ns.Guild().align, side)
      for _, other in ipairs(ns.ALIGN) do
        local b = buttons[other] Eq(daylight and b.on or not daylight and not b.enabled, side == other)
        assert(TipOf(b):find("^Align " .. other:lower()))
      end
    end
    ns.PaintSlot(1, 60, "Recipes") buttons.Top:Click() Eq(W.popup, nil) Eq(ns.Paint(1)[60], "Recipes", "paint stays")
    CloseBank() DaylightUI = nil
  end
end)

Test("Auto-assign paints it the way it gets sorted, reserved squares stay", function()
  local ns = OnTheRight(Reset()) W.bank = MessyTab() OpenBank() Reserve(ns, 97, 98) Brush(ns, 1, 20, "Bags")
  ns.AutoPaint(1) local auto = ns.SortPreview(1).plan local n = {}
  for _, name in pairs(ns.Paint(1)) do n[name] = (n[name] or 0) + 1 end
  Eq(n.Bags, nil) Eq(n.Reserved, 2) Eq(n["Potions and elixirs"], 7) Eq(n.Recipes, 7) Eq(n["Trade goods"], 7)
  Eq(n.Armor, 5)
  local painted = ns.Paint(1) ns.SetPaint(1, { [97] = ns.RESERVED, [98] = ns.RESERVED })
  local plain = ns.SortPreview(1).plan
  for slot = 1, 98 do Eq(auto[slot] and auto[slot].id, plain[slot] and plain[slot].id, "slot " .. slot) end
  -- more of a kind later: it stays in its own columns
  ns.SetPaint(1, painted) SortIt(ns) W.Advance(60) W.bank[1] = { id = PLAN, qty = 1 } W.bank[2] = { id = PLAN, qty = 1 }
  SortIt(ns) W.Advance(60)
  Eq(Picture(W.bank), Lines("..........hpfa", "..........hpf.", "..........Hpo.", "..........m...", "..............",
    "..............", ".............."))
  -- full of all kinds, where they share columns
  math.randomseed(5) W.bank = {} for slot = 1, 98 do W.bank[slot] = { id = 199 + math.random(1, 61), qty = 1 } end
  ns.SetPaint(1, {}) SortIt(ns) W.Advance(200) local sorted = Picture(W.bank) ns.AutoPaint(1)
  Eq(ns.SortPreview(1).moves, 0) Eq(Picture(W.bank), sorted)
end)

Test("any squares can be painted, however full the tab is", function()
  local ns = Reset() OpenBank() math.randomseed(11)
  local pick, crowds, names = PickupGuildBankItem, 0, ns.Brushes()
  PickupGuildBankItem = function(tab, slot, n) if W.cursor then assert(not IsReserved(ns, slot),
    "nothing goes in there") end return pick(tab, slot, n) end
  for round = 1, 24 do
    W.bank, ns.Guild().paint, ns.Guild().strays = {}, {}, {}
    ns.SetAlign(ns.ALIGN[math.ceil(round / 6)])
    local kinds, full, mine = math.random(1, 61), round % 4 == 0 and 1 or math.random(), {}
    local function Fill(slot, chance)
      local id = 199 + math.random(1, kinds)
      if not W.bank[slot] and math.random() <= chance then
        W.bank[slot] = { id = id, qty = math.random(1, W.items[id][4]) } return true
      end
    end
    for slot = 1, 98 do Fill(slot, full) end
    for slot = 1, 98 do
      if math.random() < round / 60 then Reserve(ns, slot, slot) elseif math.random() < 0.3 then Brush(ns, slot, slot,
        names[math.random(2, #names)].name) end
    end
    for slot = 1, 98 do
      if IsReserved(ns, slot) and Fill(slot, 0.5) then mine[slot] = { W.bank[slot], W.bank[slot].qty } end
    end
    local before, preview = Counts(W.bank), ns.SortPreview(1) SortIt(ns) W.Advance(200)
    Eq(ns.Sorting(), nil) SameCounts(before, W.bank) Eq(ns.SortPreview(1).moves, 0, "round " .. round)
    for slot = 1, 98 do
      local s = preview.plan[slot] or preview.reserved[slot]
      Eq(s and s.key, W.bank[slot] and tostring(W.bank[slot].id), "as the preview said")
    end
    for slot, item in pairs(mine) do Eq(W.bank[slot], item[1]) Eq(W.bank[slot].qty, item[2]) end
    if preview.extra then crowds = crowds + 1 end
    for slot = 1, 98 do
      if IsReserved(ns, slot) and not mine[slot] and not preview.extra then
        Eq(W.bank[slot], nil, "cleared, round " .. round)
      end
    end
  end
  PickupGuildBankItem = pick assert(crowds > 0 and crowds < 12, crowds .. " rounds without room") Eq(#ns.db.journal, 0)
end)

Test("what was in a square before you reserved it gets sorted out, what comes later stays", function()
  local ns = OnTheRight(Reset()) W.bank = MessyTab() local before = Counts(W.bank) OpenBank() Reserve(ns, 85, 98)
  Eq(ns.ScanBank()[tostring(ORE)].qty, 7, "still for sale")
  -- somebody else is quick
  W.bank[93] = { id = HERB, qty = 4 } W.Fire("GUILDBANKBAGSLOTS_CHANGED") W.Advance(1) before[HERB] = before[HERB] + 4
  local preview = ns.SortPreview(1) Eq(preview.now[92].group, "Trade goods") Eq(preview.reserved[92], nil)
  Eq(preview.reserved[93].qty, 4) Eq(preview.extra, nil)
  ns = Load(ns.db) OpenBank() SortIt(ns) W.Advance(60) -- it remembers, too
  Eq(Picture(W.bank), Lines("........hpfa..", "........h.f..f", "........H.o...", "........m.....", "..............",
    "..............", ".............."))
  Eq(W.bank[93].qty, 4) SameCounts(before, W.bank) Eq(ns.SortPreview(1).moves, 0) Eq(#ns.db.journal, 0)
  -- from now on it's all reserved, the same item in the same spot too
  W.bank[98] = { id = ORE, qty = 7 } W.Fire("GUILDBANKBAGSLOTS_CHANGED") W.Advance(1) Eq(ns.SortPreview(1).moves, 0)
  Eq(ns.SortPreview(1).reserved[98].qty, 7)
  -- off and on again: now it was there before
  Brush(ns, 93, 98, nil) Reserve(ns, 93, 98) Eq(ns.SortPreview(1).reserved[98], nil) SortIt(ns) W.Advance(60)
  Eq(W.bank[98], nil) Eq(W.bank[93], nil)
end)

Test("adding to something that was there before means it stays, taking some doesn't", function()
  local ns = Reset() W.bank = { [92] = { id = ORE, qty = 7 }, [93] = { id = HERB, qty = 7 } } OpenBank()
  Reserve(ns, 85, 98)
  W.bank[92].qty, W.bank[93].qty = 9, 5 W.Fire("GUILDBANKBAGSLOTS_CHANGED") W.Advance(6)
  Eq(ns.ScanBank()[tostring(ORE)], nil) Eq(ns.ScanBank()[tostring(HERB)].qty, 5)
  W.bank[93].qty = 7 W.Fire("GUILDBANKBAGSLOTS_CHANGED") W.Advance(6) Eq(ns.ScanBank()[tostring(HERB)], nil)
end)

Test("no room for what has to leave a reserved square: it all stays, and the page says so", function()
  W.frames, W.texts = {}, {}
  local ns = Reset() W.bank = {} for slot = 1, 98 do W.bank[slot] = { id = slot % 2 == 0 and HELM or PLAN, qty = 1 } end
  W.bank[1], W.bank[2] = nil, nil
  OpenBank() Reserve(ns, 92, 98) ns.ShowTab("sort") local right = {} for slot = 92, 98 do right[slot] = W.bank[slot] end
  local function Says(text)
    for _, t in ipairs(W.texts) do if type(t.text) == "string" and t.text:find(text, 1, true) then return true end end
    return false
  end
  Eq(ns.SortPreview(1).extra, 5) Eq(Says("No room to clear the reserved squares: 5 stacks too many."), true)
  SortIt(ns) W.Advance(200) Eq(ns.Sorting(), nil) Eq(ns.SortPreview(1).moves, 0)
  for slot = 92, 98 do Eq(W.bank[slot], right[slot]) end Eq(Says("5 stacks too many"), true)
  for slot = 81, 91 do W.bank[slot] = nil end W.Fire("GUILDBANKBAGSLOTS_CHANGED") W.Advance(6)
  Eq(ns.SortPreview(1).extra, nil)
  SortIt(ns) W.Advance(200) for slot = 92, 98 do Eq(W.bank[slot], nil) end Eq(ns.SortPreview(1).moves, 0)
  Eq(Says("too many"), false)
end)

Test("what's in a reserved square is not for sale", function()
  local ns = ReservedRight({ { id = ORE, qty = 20 }, [92] = { id = ORE, qty = 7 }, [93] = { id = SWORD, qty = 1 } })
  for _, view in ipairs({ false, "All", 1 }) do
    local items = ns.ScanBank(false, view or nil) Eq(items["10"].qty, 20) Eq(#items["10"].stacks, 1) Eq(items["20"], nil)
    items = ns.ScanBank(true, view or nil) Eq(items["10"].qty, 7) Eq(items["20"].qty, 1)
  end
  Take(ns, SWORD, true) Eq(W.bank[93].id, SWORD) Take(ns, ORE, true) Eq(ns.InHand("10"), 20) Eq(W.bank[92].qty, 7)
  -- taken by hand it's logged, but not to sell
  AutoStoreGuildBankItem(1, 92) W.Advance(5) Eq(ns.InHand("10"), 20) Eq(#ns.Guild().lots, 1)
  local r = ns.db.journal[#ns.db.journal] Eq(r.type, "Withdrawn") Eq(r.qty, 7) Eq(r.note, "Reserved or protected")
end)

Test("moving something out of a reserved square puts it up for sale, and in takes it off", function()
  local ns = ReservedRight({ [92] = { id = ORE, qty = 20 }, [1] = { id = SWORD, qty = 1 } })
  Eq(ns.ScanBank()["10"], nil)
  local function Drag(from, to)
    W.bank[to], W.bank[from] = W.bank[from], nil W.Fire("GUILDBANKBAGSLOTS_CHANGED") W.Advance(1)
  end
  Drag(92, 5) Drag(1, 98) Eq(#ns.db.journal, 0) Eq(ns.ScanBank()["10"].qty, 20) Eq(ns.ScanBank()["20"], nil)
  AutoStoreGuildBankItem(1, 5) W.Advance(5) Eq(ns.InHand("10"), 20)
  AutoStoreGuildBankItem(1, 98) W.Advance(5) Eq(ns.InHand("20"), 0) Eq(#ns.Guild().lots, 1)
  W.Deposit(2) W.Advance(5) Reserve(ns, 1, 1) Brush(ns, 1, 1, nil) AutoStoreGuildBankItem(1, 1) W.Advance(5)
  Eq(ns.InHand("20"), 1)
end)

Test("undo takes back the last thing you painted, reserved squares and what's in them too", function()
  local ns = Reset() W.bank = MessyTab() OpenBank() Eq(ns.CanUndo(1), false) ns.UndoPaint(1)
  local function Painted()
    local list = {}
    for slot = 1, 98 do local name = ns.Paint(1)[slot] if name then list[#list + 1] = slot .. name:sub(1, 1) end end
    return table.concat(list, " ")
  end
  -- put there on purpose
  Reserve(ns, 97, 97) W.bank[97] = { id = PLAN, qty = 1 } W.Fire("GUILDBANKBAGSLOTS_CHANGED") W.Advance(1)
  ns.PaintSlot(1, 98, "Reserved") ns.PaintSlot(1, 92, "Reserved", true) Eq(Painted(), "92R 97R 98R")
  Eq(ns.IsKept(1, 97, tostring(PLAN), 1), true) Eq(ns.IsKept(1, 98, tostring(ORE), 7), false, "it was there before")
  ns.SetPaint(1, {}) Eq(Painted(), "") Eq(ns.ScanBank()[tostring(PLAN)].qty, 2)
  ns.UndoPaint(1) Eq(Painted(), "92R 97R 98R") Eq(ns.IsKept(1, 97, tostring(PLAN), 1), true, "still kept")
  Eq(ns.IsKept(1, 98, tostring(ORE), 7), false, "still not") Eq(ns.ScanBank()[tostring(PLAN)].qty, 1)
  ns.UndoPaint(1) Eq(Painted(), "97R", "both squares of a stroke") ns.AutoPaint(1) assert(Painted() ~= "97R")
  ns.UndoPaint(1) Eq(Painted(), "97R") Eq(ns.CanUndo(2), false)
  -- a square that's still loading can't be reserved, and that's no step
  local Link = GetGuildBankItemLink GetGuildBankItemLink = function() end Eq(ns.PaintSlot(1, 98, "Reserved"), nil)
  GetGuildBankItemLink = Link Eq(Painted(), "97R") ns.UndoPaint(1) Eq(Painted(), "") Eq(ns.CanUndo(1), false)
  -- not past a sort, not in a protected tab
  ns.PaintSlot(1, 1, "Recipes") SortIt(ns) ns.UndoPaint(1) W.Advance(60) Eq(ns.CanUndo(1), false) ns.UndoPaint(1)
  Eq(Painted(), "1R")
  ns.PaintSlot(1, 2, "Recipes") ns.ProtectTab(1, true) ns.UndoPaint(1) ns.ProtectTab(1, false) Eq(Painted(), "1R 2R")
end)

Test("moving a color never loses paint", function()
  local ns = Reset() OpenBank()
  local function Text(paint) -- the top row
    local s = "" for column = 0, 13 do s = s .. (paint[column * 7 + 1] or "."):sub(1, 1) end return s
  end
  local function Full(row) -- whole columns, by first letter
    local names, paint = { P = "Potions and elixirs", R = "Recipes", T = "Trade goods", X = ns.RESERVED }, {}
    for column = 1, 14 do for slot = column * 7 - 6, column * 7 do paint[slot] = names[row:sub(column, column)] end end
    return paint
  end
  local function Move(row, name, columns, rows)
    local paint, squares = Full(row), {}
    for slot, painted in pairs(paint) do if painted == name then squares[slot] = true end end
    local new, by = ns.MovePaint(paint, name, squares, columns, rows or 0) Eq(Text(paint), (row:gsub("X", "R")))
    return Text(new), by
  end
  Eq(Move("..........P.TT", "Potions and elixirs", 1), "...........PTT", "into the gap")
  Eq(Move(".........PP.TT", "Potions and elixirs", 1, 3), "..........PPTT", "a full column can't go down")
  Eq(Move("..........P.TT", "Potions and elixirs", -20), "P...........TT", "up to the edge")
  Eq(Move("..........PTT.", "Potions and elixirs", 1), "..........TPT.", "they trade places")
  Eq(Move(".........PPT..", "Potions and elixirs", 1), ".........TPP..", "around it")
  Eq(Move("P..P..T.......", "Potions and elixirs", 3), "T..P..P.......")
  Eq(Move("....P....TT...", "Trade goods", -5), "....TT...P....")
  Eq(Move("....P.......XX", "Potions and elixirs", 9), "...........PRR", "reserved ones are a wall")
  Eq(Move("...........PXX", "Potions and elixirs", 2), "...........PRR")
  Eq(Move("....P.......XX", ns.RESERVED, -8), "....RR......P.", "unless you move those")
  -- any squares, any way: everything is still there, and back again is back where it was
  math.randomseed(3) local names = ns.Brushes()
  for round = 1, 300 do
    local paint, squares, count = {}, {}, {}
    for slot = 1, 98 do if math.random() < 0.5 then paint[slot] = names[math.random(1, 4)].name end end
    local name = names[math.random(1, 4)].name
    for slot, painted in pairs(paint) do
      count[painted] = (count[painted] or 0) + 1
      if painted == name and math.random() < 0.3 then squares[slot] = true end
    end
    for slot, painted in pairs(paint) do
      if painted == name and not squares[slot] then paint[slot] = nil count[name] = count[name] - 1 end
    end
    if next(squares) then
      local new, by = ns.MovePaint(paint, name, squares, math.random(-13, 13), math.random(-6, 6)) local after = {}
      for slot, painted in pairs(new) do
        assert(slot >= 1 and slot <= 98) after[painted] = (after[painted] or 0) + 1
        if painted == ns.RESERVED and name ~= painted then Eq(paint[slot], painted) end
      end
      for painted, n in pairs(count) do Eq(after[painted] or 0, n, painted) end
      for slot in pairs(squares) do Eq(new[slot + by], name) end
    end
  end
end)

Test("paint squares on the Sort bank page", function()
  for _, daylight in ipairs({ false, true }) do
    if daylight then FakeDaylight() end
    W.frames, W.texts = {}, {}
    local ns = OnTheRight(Reset()) W.bank, W.reserve = MessyTab(), {} OpenBank() ns.ProtectTab(2, false) ns.ShowTab("sort")
    local slots, painter, chips, buttons = {}, nil, {}, {}
    local function Look()
      for _, f in ipairs(W.frames) do
        if f.count and f.rarity and #slots < 98 then slots[#slots + 1] = f end
        if f.brush then chips[f.brush.name] = f end
        local text = type(f.text) == "table" and f.text.text or f.text
        if type(text) == "string" and f.scripts.OnClick then buttons[text] = f end
        if f.scripts.OnUpdate and not f.brush and f.shown and W.mouse then painter = f end
      end
    end
    Look() Eq(#slots, 98) local n = 0 for _ in pairs(chips) do n = n + 1 end Eq(n, 13, "all kinds, and Reserved")
    local function Mouse(slot) W.mouse = { math.floor((slot - 1) / 7) * 44 + 20, -((slot - 1) % 7 * 44 + 20) } end
    -- press on the first, move over the others, let go
    local function Drag(first, ...)
      Mouse(first) slots[first].scripts.OnEnter(slots[first])
      slots[first].scripts.OnMouseDown(slots[first], "LeftButton") Look()
      for _, slot in ipairs({ ... }) do Mouse(slot) if painter.shown then painter.scripts.OnUpdate(painter) end end
      W.mouse = nil
      if (select(-1, first, ...)) == first then slots[first].scripts.OnClick(slots[first], "LeftButton") end
      painter.scripts.OnUpdate(painter) Eq(painter.shown, false)
      slots[first].scripts.OnLeave(slots[first]) W.Advance(1)
    end
    local function Painted(tab)
      local list = {}
      for slot = 1, 98 do
        local name = ns.Paint(tab or 1)[slot] if name then list[#list + 1] = slot .. name:sub(1, 1) end
      end
      return table.concat(list, " ")
    end
    slots[98].scripts.OnMouseDown(slots[98], "LeftButton") Eq(Painted(), "", "nothing is picked at the start")
    chips.Reserved:Click() W.Advance(1) Drag(98) Eq(Painted(), "98R") Eq(slots[98].tint.shown, true)
    Eq(slots[91].tint.shown, false) Drag(92, 97) Eq(Painted(), "92R 93R 94R 95R 96R 97R 98R", "a fast mouse skips none")
    Drag(93, 94) Eq(Painted(), "92R 95R 96R 97R 98R", "again takes it off") Drag(94, 98)
    Eq(Painted(), "92R 94R 95R 96R 97R 98R", "started on an empty one, so it paints")
    chips.Recipes:Click() W.Advance(1) Drag(1, 15) Eq(Painted(), "1R 8R 15R 92R 94R 95R 96R 97R 98R")
    Eq(ns.Paint(1)[8], "Recipes") Eq(slots[15].item.group, "Recipes")
    assert(TipOf(slots[15]):find("Right%-click to let go of Recipes%.$"), TipOf(slots[15]))
    Drag(98) Eq(ns.Paint(1)[98], "Recipes", "over other paint")
    for _, f in ipairs(slots) do f.scripts.OnEnter(f) f.scripts.OnLeave(f) end
    for _, f in pairs(chips) do f.scripts.OnEnter(f) end
    for slot = 1, 98 do
      Eq(slots[slot].rarity.shown, slots[slot].item ~= nil) Eq(slots[slot].ring.shown, slots[slot].item ~= nil)
    end
    -- a picked label: its squares stand out and the rest fades, till you click it again
    for _, f in ipairs(slots) do f.SetAlpha = function(self, a) self.alpha = a end end
    local function Faded(slot) return slots[slot].alpha < 1 end
    ns.Refresh() assert(not Faded(1) and Faded(94) and Faded(50))
    assert(slots[1].tint.color[4] == 0.55 and slots[8].tint.color[4] == 0.55 and slots[94].tint.color[4] == 0.35)
    Eq(chips.Recipes.text.text:match("%((%d)%)"), "1")
    chips.Reserved:Click() W.Advance(1) assert(Faded(1) and not Faded(94)) Eq(slots[94].tint.color[4], 0.55)
    chips.Reserved:Click() W.Advance(1) for slot = 1, 98 do assert(not Faded(slot)) end
    -- the mouse over an item: its group stands out, and its label. with a label picked only the label does
    local function Lit(name) return chips[name].back.color[4] > 0.15 end
    local function Over(slot, on) slots[slot].scripts[on and "OnEnter" or "OnLeave"](slots[slot]) end
    Eq(slots[94].kind, "Reserved") Over(94, true)
    assert(Lit("Reserved") and not Lit("Recipes") and Faded(1) and not Faded(94) and not Faded(95)) Over(94)
    Over(1, true) assert(Lit("Recipes") and not Lit("Reserved") and not Faded(1) and not Faded(8) and Faded(94)) Over(1)
    assert(not Lit("Recipes") and not Faded(94))
    for slot, item in pairs(ns.SortPreview(1).plan) do
      if item.group == "Trade goods" then
        Over(slot, true) assert(Lit("Trade goods") and not Faded(slot) and Faded(1)) Over(slot)
      end
    end
    Over(50, true) for slot = 1, 98 do assert(not Faded(slot), "an empty square has no group") end Over(50)
    chips.Recipes:Click() W.Advance(1) Over(94, true)
    assert(Lit("Reserved") and Lit("Recipes") and Faded(94) and not Faded(1)) Over(94) chips.Recipes:Click()
    W.Advance(1)
    -- no label: drag a color, all of it goes along. let go where you started, and nothing happened
    -- recipes on 1, 8, 15
    local paint = Painted() Eq(paint, "1R 8R 15R 92R 94R 95R 96R 97R 98R") ns.PaintSlot(1, 98, nil) paint = Painted()
    Drag(8, 22, 30) Eq(Painted(), "23R 30R 37R 92R 94R 95R 96R 97R", "up to where the mouse is")
    Eq(ns.Paint(1)[23], "Recipes") Eq(slots[37].item.group, "Recipes", "the picture follows")
    Look() Eq(buttons.Undo.enabled, true) buttons.Undo:Click() W.Advance(1)
    Eq(Painted(), paint, "one undo for all of it")
    Drag(8, 22, 8) Eq(Painted(), paint) buttons.Undo:Click() W.Advance(1)
    Eq(ns.Paint(1)[98], "Recipes", "that was no step")
    -- trade goods have no paint: where they go gets painted
    for slot, item in pairs(ns.SortPreview(1).plan) do if item.group == "Trade goods" then ore = slot end end
    assert(not ns.Paint(1)[ore])
    Drag(ore, ore - 14) local goods = 0
    for slot, name in pairs(ns.Paint(1)) do
      if name == "Trade goods" then goods = goods + 1 Eq(slots[slot].item.group, name) end
    end
    Eq(goods, 3) buttons.Undo:Click() W.Advance(1)
    -- a click picks the group, a drag doesn't, also not one that comes back or has nowhere to go
    local before = Painted() for slot = 1, 98 do assert(not Faded(slot), "nothing picked by all that dragging") end
    Drag(94, 98, 94) Eq(Painted(), before) assert(not Lit("Reserved"))
    assert(TipOf(slots[ore]):find("Click to pick Trade goods, drag to move all of it.", 1, true), TipOf(slots[ore]))
    Drag(ore) Eq(Painted(), before, "a click paints nothing") assert(Lit("Trade goods") and Faded(1) and not Faded(ore))
    Eq(buttons.Undo.enabled, true) assert(not TipOf(slots[ore]):find("Click to pick"))
    Drag(ore) Eq(ns.Paint(1)[ore], "Trade goods", "picked, so now it paints") Drag(ore) Eq(Painted(), before)
    Drag(1) Eq(ns.Paint(1)[1], "Trade goods", "it stays picked") buttons.Undo:Click() W.Advance(1) Eq(Painted(), before)
    -- a right click lets go of it, on any square, and does nothing else. a stroke ends there
    local function Right(slot) slots[slot].scripts.OnClick(slots[slot], "RightButton") W.Advance(1) end
    Mouse(50) slots[50].scripts.OnMouseDown(slots[50], "LeftButton") Right(50) assert(not Lit("Trade goods"))
    Mouse(1) painter.scripts.OnUpdate(painter) Eq(painter.shown, false) W.mouse = nil
    Eq(ns.Paint(1)[50], "Trade goods") buttons.Undo:Click() W.Advance(1) Eq(Painted(), before)
    chips["Trade goods"].scripts.OnClick(chips["Trade goods"], "RightButton") W.Advance(1) assert(Lit("Trade goods"))
    chips["Trade goods"].scripts.OnClick(chips["Trade goods"], "RightButton") W.Advance(1) assert(not Lit("Trade goods"))
    chips["Trade goods"]:Click() W.Advance(1)
    for _, slot in ipairs({ ore, 1, 50 }) do
      Right(slot) assert(not Lit("Trade goods") and not Faded(1)) Eq(next(ns.Guild().special), nil) Eq(Painted(), before)
      chips["Trade goods"]:Click() W.Advance(1) assert(Lit("Trade goods"))
    end
    Right(ore) assert(TipOf(slots[ore]):find("Right%-click to move it in or out")) slots[ore].scripts.OnLeave(slots[ore])
    local link = slots[ore].item.link Right(ore)
    assert(next(ns.Guild().special), "nothing picked, so it goes to the quest group") ns.ToggleSpecial(link)
    W.Advance(1) Eq(next(ns.Guild().special), nil) chips["Trade goods"]:Click() W.Advance(1)
    chips["Trade goods"]:Click() W.Advance(1) assert(not Lit("Trade goods") and not Faded(1))
    Drag(94) assert(Lit("Reserved") and Faded(1)) chips.Reserved:Click() W.Advance(1) -- an empty square with paint
    W.shift = true slots[ore].scripts.OnClick(slots[ore], "LeftButton") W.shift = false assert(not Lit("Trade goods"))
    slots[50].scripts.OnClick(slots[50], "LeftButton") for slot = 1, 98 do assert(not Faded(slot)) end
    slots[50].scripts.OnMouseDown(slots[50], "LeftButton")
    Eq(painter.shown, false, "an empty square is nothing to drag")
    for _, f in ipairs(slots) do f.scripts.OnEnter(f) f.scripts.OnLeave(f) end
    chips["Trade goods"]:Click() W.Advance(1) local ore
    for slot, item in pairs(ns.SortPreview(1).plan) do if item.group == "Trade goods" then ore = slot end end
    assert(not Faded(ore) and Faded(1), "without paint too")
    ns.ShowTab("ledger") ns.ShowTab("sort") assert(not Faded(1)) chips.Recipes:Click() W.Advance(1) assert(Faded(ore))
    -- a link isn't paint, and neither is a right click
    W.shift = true slots[20].scripts.OnMouseDown(slots[20], "LeftButton") W.shift = false
    slots[20].scripts.OnMouseDown(slots[20], "RightButton") Eq(ns.Paint(1)[20], nil)
    -- the buttons ask before anything you painted is gone
    buttons["Auto-assign"]:Click() assert(W.popup) Eq(ns.Paint(1)[8], "Recipes") W.Accept() W.Advance(1)
    Eq(ns.Paint(1)[8], nil) Eq(ns.Paint(1)[94], "Reserved")
    buttons.Reset:Click() assert(ns.Paint(1)[94]) W.Accept() W.Advance(1) Eq(Painted(), "")
    Eq(buttons.Reset.enabled, false)
    buttons["Auto-assign"]:Click() Eq(W.popup, nil, "nothing to lose") assert(Painted() ~= "") ns.SetPaint(1, {})
    -- away from the bank too. not while it sorts, not in a protected tab
    CloseBank() Drag(40) Eq(ns.Paint(1)[40], "Recipes") ns.SetPaint(1, {}) OpenBank() ns.ShowTab("sort") Look()
    ns.SortTab(ns.BankTabs()[1])
    W.mouse = { 20, -20 } slots[1].scripts.OnMouseDown(slots[1], "LeftButton") Eq(painter.shown, false) W.mouse = nil
    for _, f in ipairs(slots) do f.scripts.OnClick(f, "LeftButton") end
    W.Advance(60) Eq(Painted(), "") for slot = 1, 98 do assert(not Faded(slot), "no picking while it sorts") end
    ns.ProtectTab(1, true) ns.Refresh() slots[1].scripts.OnMouseDown(slots[1], "LeftButton") Eq(painter.shown, false)
    assert(not TipOf(slots[1]):find("Right%-click"), "nothing to do here")
    ns.ShowTab("ledger") ns.ShowTab("sort") local slot = next(ns.SortPreview(1).plan) local kind = slots[slot].kind
    assert(not Lit(kind)) slots[slot].scripts.OnClick(slots[slot], "LeftButton") assert(Lit(kind), "to look at")
    Right(slot) assert(not Lit(kind)) slots[slot].scripts.OnClick(slots[slot], "LeftButton") assert(Lit(kind))
    slots[slot].scripts.OnMouseDown(slots[slot], "LeftButton") Eq(painter.shown, false) Eq(Painted(), "")
    Eq(buttons["Auto-assign"].enabled, false)
    CloseBank() DaylightUI = nil
  end
end)

-- the names and amounts of a list on the leaderboard
local function Places(text, title)
  local list = {}
  for line in ((text:match(title .. "[^\n]*\n(.-)\n[=-]+\n") or "") .. "\n"):gmatch("([^\n]+)\n") do
    if line:find("^[ %d]%d ") then list[#list + 1] = line:gsub("^ +", ""):gsub("  +", " ") end
  end
  return table.concat(list, ", ")
end

Test("leaderboard: what sold counts for what it made, the rest at today's price, gold too", function()
  local ns = Reset() W.reserve, W.bank = { { id = FLASK, qty = 5 } }, { { id = ORE, qty = 30 }, { id = SWORD, qty = 1 } }
  local function Gold(kind, name, amount, days) return { kind, name, amount, 0, 0, days, 0 } end
  W.log = { Dep("Mirelle Dawn", ORE, 30, 3), Dep("Hrothgar", SWORD, 1, 3) }
  W.moneyLog = { Gold("withdraw", "Hrothgar", 500, 9), Gold("deposit", "Hrothgar", 2000, 8), Gold("deposit", "Brunda", 900, 5),
    Gold("withdraw", "Brunda", 1000, 4), Gold("repair", "Mirelle Dawn", 5000, 4), Gold("depositSummary", nil, 9999, 4) }
  OpenBank() W.Fire("GUILDBANKLOG_UPDATE")
  local function Board() return ns.DiscordLeaderboard("all") end
  local text = Board()
  assert(text:find("LEADERBOARD\n +since " .. date("%b %d, %Y", W.now - 9 * 86400) .. "\n=+\n +THE SWEATIEST\n # GOLD %+ SOLD %+ ITEMS NOT SOLD +TOTAL\n"), text)
  Eq(Places(text, "THE SWEATIEST"), "1 Hrothgar 25s, 2 Mirelle Dawn 1s 50c", "the vendor pays 5c and 10s")
  Eq(Places(text, "COLD HARD CASH"), "1 Hrothgar 15s") Eq(Places(text, "KEEPS US STOCKED"), "1 Hrothgar 10s, 2 Mirelle Dawn 1s 50c")
  assert(text:find("\n +23s 51c and Mirelle passes Hrothgar\n%-+\n") and text:find("\n=+\nALL OF US +26s 50c\n"), text)
  assert(not text:find("MONEY MAKERS") and not text:find("JACKPOT") and not text:find("HOT THIS WEEK"), text)

  -- for sale is still worth the same. sold, it's what it made
  Take(ns, SWORD) W.log[3] = Dep("Tester Ashford", SWORD, 1, 0, 0, "withdraw") W.Fire("GUILDBANKLOG_UPDATE")
  Eq(Places(Board(), "THE SWEATIEST"), "1 Hrothgar 25s, 2 Mirelle Dawn 1s 50c")
  C_AuctionHouse.PostItem({ slot = 1 }, 2, 1, nil, 10000) W.Advance(1)
  Eq(Places(Board(), "KEEPS US STOCKED"), "1 Hrothgar 10s, 2 Mirelle Dawn 1s 50c") W.SaleMail(W.items[SWORD][1], 1, 10000, 500, 50) Mail()
  text = Board()
  Eq(Places(text, "MONEY MAKERS"), "1 Hrothgar 95s") Eq(Places(text, "THE SWEATIEST"), "1 Hrothgar 1g 10s, 2 Mirelle Dawn 1s 50c")
  Eq(Places(text, "KEEPS US STOCKED"), "1 Mirelle Dawn 1s 50c")
  assert(text:find("\n +JACKPOT\n +Sword of Testing\n +95s from Hrothgar\n=+\nALL OF US +1g 11s 50c\n"), text)
  -- paying the guild back isn't a gift, more than that is
  ns.RecordPayment(9500) W.moneyLog[7] = Gold("deposit", "Tester Ashford", 9500, 0) W.Fire("GUILDBANKLOG_UPDATE")
  assert(not Board():find("Tester"), Board())
  W.moneyLog[8] = Gold("deposit", "Tester Ashford", 300, 0) W.Fire("GUILDBANKLOG_UPDATE")
  Eq(Places(Board(), "THE SWEATIEST"), "1 Hrothgar 1g 10s, 2 Tester Ashford 3s, 3 Mirelle Dawn 1s 50c")
  -- taking out what the guild owes you isn't taking a gift back
  ns.RecordPayment(-400) W.moneyLog[9] = Gold("withdraw", "Tester Ashford", 400, 0) W.Fire("GUILDBANKLOG_UPDATE")
  Eq(Places(Board(), "THE SWEATIEST"), "1 Hrothgar 1g 10s, 2 Tester Ashford 3s, 3 Mirelle Dawn 1s 50c")
end)

Test("leaderboard: used by somebody else counts, taking your own back doesn't", function()
  local ns = Reset() OpenBank()
  local function Givers(...)
    ns.Guild().log[1] = {}
    for i, r in ipairs({ ... }) do ns.Guild().log[1][i] = { t = W.now - 100 + i, kind = r[1], name = r[2], key = r[3], qty = r[4],
      link = W.Link(tonumber(r[3])) } end
    ns.ForgetDonors() return Places(ns.DiscordLeaderboard("all"), "THE SWEATIEST")
  end
  local gave = { "deposit", "Mirelle", "10", 20 }
  Eq(Givers(gave, { "withdraw", "Hrothgar", "10", 20 }), "1 Mirelle 1s")
  Eq(Givers(gave, { "withdraw", "Mirelle", "10", 20 }), "")
  Eq(Givers(gave, { "withdraw", "Mirelle", "10", 15 }, { "withdraw", "Hrothgar", "10", 5 }), "1 Mirelle 25c")
  Eq(Givers({ "withdraw", "Hrothgar", "10", 20 }), "", "from before the log, so nobody's")
  -- you took it for yourself, for sale, or it was never the guild's
  local took = { "withdraw", "Tester Ashford", "10", 20 }
  W.bags = { { id = ORE, qty = 20 } } ns.RecordPayment(1)
  Eq(Givers(gave, took), "1 Mirelle 1s")
  ns.TagFromBags(W.Link(ORE), 15) Givers(gave, took) ns.ResolveDonors()
  Eq(Givers(gave, took), "1 Mirelle 1s") ns.Guild().lots[1].hand = 0
  Eq(Givers(gave, took), "1 Mirelle 25c", "15 are sold") ns.Guild().lots[1].hand = 15
  ns.Untag("10", 15) Eq(Givers(gave, took), "1 Mirelle 1s")
  -- what a guild member made is theirs
  W.roster, W.bank = { { "Aldrun Ash", 60, "MAGE", "Player-1-00AB" } }, { { id = SWORD, qty = 1, by = "Player-1-00AB" } }
  Eq(Givers({ "deposit", "Mirelle", "20", 1 }), "1 Aldrun Ash 10s")
end)

Test("a repair that the game calls a withdrawal later on doesn't put the gold in the log again", function()
  local ns = Reset() local you, log = "Tester Ashford"
  local function Gold(kind, name, amount, hours) return { kind, name, amount, 0, 0, 0, hours } end
  local function Visit(...)
    W.moneyLog = { ... } OpenBank() W.Fire("GUILDBANKLOG_UPDATE") CloseBank() log = ns.Guild().moneyLog
    return Places(ns.DiscordLeaderboard("all"), "THE SWEATIEST")
  end
  ns.RecordPayment(5000)
  Eq(Visit(Gold("deposit", "Mirelle", 900, 5), Gold("repair", "Mirelle", 70, 3), Gold("deposit", you, 5000, 0)), "1 Mirelle 9s")
  W.Advance(7200)
  Eq(Visit(Gold("deposit", "Mirelle", 900, 7), Gold("withdraw", "Mirelle", 70, 5), Gold("deposit", you, 5000, 2),
    Gold("deposit", "Brunda", 100, 0)), "1 Mirelle 9s, 2 Brunda 1s")
  Eq(#log, 4) Eq(log[2].kind, "repair", "the first answer was the right one")
end)

Test("the bank's log: two lines that turn around or a new one in between don't put the rest in again", function()
  local ns = Reset() W.bank = { { id = ORE, qty = 20 } } local log
  local function Visit(...) W.log = { ... } OpenBank() W.Fire("GUILDBANKLOG_UPDATE") CloseBank() log = ns.Guild().log[1] return #log end
  local a, b, c, d = Dep("Mirelle", ORE, 5, 1), Dep("Hrothgar", SWORD, 1, 1), Dep("Mirelle", FLASK, 2, 1), Dep("Brunda", ORE, 7, 0, 3)
  local move = { "move", "Hrothgar", W.Link(SWORD), 1, 1, 1, 0, 0, 1, 0 }
  Eq(Visit(a, b, c, d), 4) Eq(Visit(a, c, move, b, d, Dep("Brunda", ORE, 1, 0)), 5) Eq(log[5].qty, 1) Eq(log[2].name, "Hrothgar")
  Eq(Visit(c, b, d, Dep("Brunda", ORE, 1, 0), Dep("Brunda", ORE, 1, 0)), 6)
  Eq(Visit(Dep("Mirelle", ORE, 9, 0), Dep("Mirelle", FLASK, 9, 0), Dep("Mirelle", SWORD, 9, 0), Dep("Brunda", ORE, 1, 0)), 10,
    "too much went on, so these are all new")
  -- the item's link comes in later
  W.log = { Dep("Mirelle", FLASK, 1, 0) } W.log[1][3] = "" Visit(unpack(W.log)) Eq(log[11].link, "")
  Visit(Dep("Mirelle", FLASK, 1, 0)) Eq(#log, 11) Eq(log[11].key, "30") Eq(log[11].link, W.Link(FLASK))
end)

-- what 1.0.2 saved when the game had changed a line: all of the answer again. lines = { kind, name, amount, hours ago }
local function Again(log, ...)
  for _, r in ipairs({ ... }) do log[#log + 1] = { kind = r[1], name = r[2], amount = r[3], t = W.now - r[4] * 3600 } end
  for i = #log - 1, 1, -1 do log[i].t = math.min(log[i].t, log[i + 1].t) end
end

Test("gold that 1.0.2 has in the log twice counts once, and the saved log stays as it is", function()
  local ns = Reset() local guild, you = ns.Guild(), "Tester Ashford"
  local function Givers() return Places(ns.DiscordLeaderboard("all"), "THE SWEATIEST") end
  ns.RecordPayment(5000) ns.RecordPayment(3000)
  guild.log[1] = { { kind = "deposit", name = "Mirelle", key = "20", link = W.Link(SWORD), qty = 1, t = W.now } }
  local mirelle, paid, brunda = { "deposit", "Mirelle", 900, 50 }, { "deposit", you, 5000, 40 }, { "deposit", "Brunda", 4500, 30 }
  local took, more = { "withdraw", "Brunda", 100, 25 }, { "deposit", you, 3000, 20 }
  Again(guild.moneyLog, mirelle, paid, { "repair", "Hrothgar", 70, 35 }, brunda, took, more)
  Again(guild.moneyLog, paid, { "withdraw", "Hrothgar", 70, 35 }, brunda, took, more, { "repair", "Mirelle", 50, 9 })
  Eq(Givers(), "1 Brunda 44s, 2 Mirelle 9s") Eq(#guild.moneyLog, 12)
  local lines = ns.Lines(guild.moneyLog) Eq(#lines, 7) Eq(lines[#lines - 1].t, W.now - 20 * 3600)
  local text = table.concat(ns.BuildExport(), "\n")
  Eq(select(2, text:gsub("|Brunda|Deposited|0.4500", "")), 1) Eq(select(2, text:gsub("|Hrothgar|Repairs|0.0070", "")), 1)
  -- and a third time
  guild.moneyLog = { unpack(guild.moneyLog) }
  Again(guild.moneyLog, { "withdraw", "Hrothgar", 70, 35 }, brunda, took, more, { "withdraw", "Mirelle", 50, 9 },
    { "deposit", "Brunda", 600, 1 })
  Eq(Givers(), "1 Brunda 50s, 2 Mirelle 9s") Eq(#guild.moneyLog, 18) Eq(#ns.Lines(guild.moneyLog), 8)
  -- twice the same without all that is just somebody doing it twice
  guild.moneyLog = {} for _ = 1, 2 do Again(guild.moneyLog, { "deposit", "Brunda", 300, 9 }, { "deposit", "Mirelle", 100, 9 }) end
  Eq(Givers(), "1 Brunda 6s, 2 Mirelle 2s")
end)

Test("leaderboard: gold that's out and back in within the hour was only moved", function()
  local ns = Reset() local guild = ns.Guild()
  local function Givers(...)
    guild.moneyLog = {} Again(guild.moneyLog, ...) return Places(ns.DiscordLeaderboard("all"), "THE SWEATIEST")
  end
  local gift = { "deposit", "Hrothgar", 200, 90 }
  local function Out(amount, hours) return { "withdraw", "Hrothgar", amount, hours } end
  local function In(amount, hours) return { "deposit", "Mirelle", amount, hours } end
  Eq(Givers(gift, Out(5000, 9), In(5000, 8.2)), "1 Hrothgar 2s", "no gift, and nothing off Hrothgar's")
  Eq(Givers(gift, Out(5000, 9), In(5000, 7.5)), "1 Hrothgar 2s", "the log's times can be an hour off")
  Eq(Givers(gift, Out(5000, 9), In(5000, 6.9)), "1 Mirelle 50s", "too long after")
  Eq(Givers(gift, Out(5000, 9), In(4999, 8.9)), "1 Mirelle 49s 99c", "another amount")
  Eq(Givers(gift, In(5000, 9), Out(5000, 8.9)), "1 Mirelle 50s", "first in, then out: that was given")
  Eq(Givers(gift, Out(5000, 9), In(5000, 8.9), In(5000, 8.8)), "1 Mirelle 50s, 2 Hrothgar 2s", "only once")
end)

Test("leaderboard: a repair is on the guild, also when the game calls it a withdrawal", function()
  local ns = Reset() local guild = ns.Guild() local text
  Again(guild.moneyLog, { "deposit", "Mirelle", 90000, 50 }, { "withdraw", "Mirelle", 4326, 40 }, { "withdraw", "Mirelle", 20000, 30 },
    { "withdraw", "Hrothgar", 76417, 20 }, { "withdrawForTab", "Mirelle", 50000, 10 }, { "buyTab", "Mirelle", 50000, 10 })
  text = ns.DiscordLeaderboard("all") Eq(Places(text, "THE SWEATIEST"), "1 Mirelle 7g") Eq(Places(text, "COLD HARD CASH"), "1 Mirelle 7g")
  -- what the guild pays you can have copper in it too
  ns.RecordPayment(-4326) W.Advance(60) Again(guild.moneyLog, { "withdraw", "Tester Ashford", 4326, 0 })
  Eq(Places(ns.DiscordLeaderboard("all"), "THE SWEATIEST"), "1 Mirelle 7g")
end)

Test("leaderboard: hot this week is what came in, or sold, in the last 7 days", function()
  local ns = Reset() local guild = ns.Guild() W.bank = { { id = ORE, qty = 30 }, { id = SWORD, qty = 1 } }
  local function Sold(donor, net, days) table.insert(ns.db.journal, { type = "Sale", side = "guild", guild = ns.GuildKey(),
    name = "Copper Ore", donor = donor, qty = 1, gross = net, net = net, t = W.now - days * 86400, char = "Tester" }) end
  local function In(name, key, qty, days) table.insert(guild.log[1], { kind = "deposit", name = name, key = key, qty = qty,
    link = W.Link(tonumber(key)), t = W.now - days * 86400 }) end
  Again(guild.moneyLog, { "deposit", "Brunda", 9000, 13 * 24 }, { "deposit", "Mirelle", 700, 5 * 24 }, { "deposit", "Brunda", 100, 24 })
  guild.log[1] = {} In("Mirelle", "10", 10, 9) In("Mirelle", "10", 20, 2) In("Hrothgar", "20", 1, 8)
  OpenBank() ns.ForgetDonors() assert(not ns.DiscordLeaderboard("all"):find("HOT"), "the log isn't two weeks old yet")
  W.Advance(86400 * 1.5) Sold("Hrothgar", 500, 1) Sold("Hrothgar", 300, 9)
  local text = ns.DiscordLeaderboard("all")
  Eq(Places(text, "THE SWEATIEST"), "1 Brunda 91s, 2 Hrothgar 18s, 3 Mirelle 8s 50c")
  Eq(Places(text, "HOT THIS WEEK"), "1 Mirelle 8s, 2 Hrothgar 5s, 3 Brunda 1s")
  -- the leaderboard of a few days only has what came in, or sold, since then
  text = ns.DiscordLeaderboard("week") Eq(Places(text, "THE SWEATIEST"), "1 Mirelle 8s, 2 Hrothgar 5s, 3 Brunda 1s")
  Eq(Places(text, "COLD HARD CASH"), "1 Mirelle 7s, 2 Brunda 1s") Eq(Places(text, "MONEY MAKERS"), "1 Hrothgar 5s")
  Eq(Places(text, "KEEPS US STOCKED"), "1 Mirelle 1s") assert(text:find("ALL OF US +14s\n")) assert(not text:find("HOT"))
  assert(text:find("LEADERBOARD\n +%a+ %d+, %d+ to %a+ %d+, %d+\n"), text)
  text = ns.DiscordLeaderboard("72h") Eq(Places(text, "THE SWEATIEST"), "1 Hrothgar 5s, 2 Brunda 1s")
  assert(text:find("LEADERBOARD\n +last 72 hours, ")) Eq(Places(ns.DiscordLeaderboard("48h"), "THE SWEATIEST"), "1 Hrothgar 5s")
  text = ns.DiscordLeaderboard("today") assert(text:find("nobody gave anything") and not text:find("JACKPOT"), text)
  -- what you paid in for sales isn't a gift this week either, even if the log's times are a bit off
  ns.RecordPayment(5000) ns.db.journal[#ns.db.journal].t = W.now - 7 * 86400 - 60
  Again(guild.moneyLog, { "deposit", "Tester Ashford", 5000, 7 * 24 - 0.5 }) assert(not ns.DiscordLeaderboard("all"):find("Tester"))
end)

Test("a line that only the second copy of the log has still counts", function()
  local ns = Reset() local guild = ns.Guild()
  local mirelle, brunda, took = { "deposit", "Mirelle", 900, 50 }, { "deposit", "Brunda", 4500, 40 }, { "withdraw", "Brunda", 100, 35 }
  local hrothgar, more = { "deposit", "Hrothgar", 300, 30 }, { "deposit", "Mirelle", 200, 25 }
  Again(guild.moneyLog, mirelle, brunda, took, hrothgar, more)
  Again(guild.moneyLog, mirelle, brunda, { "deposit", "Aldrun", 700, 38 }, took, hrothgar, more)
  Eq(Places(ns.DiscordLeaderboard("all"), "THE SWEATIEST"), "1 Brunda 44s, 2 Mirelle 11s, 3 Aldrun 7s, 4 Hrothgar 3s")
  Eq(#guild.moneyLog, 11) Eq(#ns.Lines(guild.moneyLog), 6)
end)

Test("leaderboard: gold the guild paid you isn't a gift while the log doesn't have it yet", function()
  local ns = Reset() ns.RecordPayment(5000) W.Advance(60)
  ns.Guild().moneyLog = { { kind = "deposit", name = "Tester Ashford", amount = 5000, t = W.now } } W.Advance(3600)
  ns.RecordPayment(-400) Eq(Places(ns.DiscordLeaderboard("all"), "THE SWEATIEST"), "")
  table.insert(ns.Guild().moneyLog, { kind = "withdraw", name = "Tester Ashford", amount = 400, t = W.now })
  Eq(Places(ns.DiscordLeaderboard("all"), "THE SWEATIEST"), "")
end)

Test("one person is one row, with or without the surname", function()
  Reset() W.surname = "Ashford" local ns = Load({}) local guild = ns.Guild()
  local function Sold(donor, net) table.insert(ns.db.journal, { type = "Sale", side = "guild", guild = ns.GuildKey(),
    name = "Copper Ore", donor = donor, qty = 1, gross = net, net = net, t = W.now, char = "Tester" }) end
  local function Gave(name, amount) table.insert(guild.moneyLog, { kind = "deposit", name = name, amount = amount, t = W.now }) end
  for name, net in pairs({ Tester = 100, ["Tester Ashford"] = 200, Mirelle = 30, ["mirelle dawn"] = 40, Brunda = 5 }) do Sold(name, net) end
  Gave("Mirelle Dawn", 1000) Gave("Brunda Fell", 500) Gave("Brunda Moss", 400)
  local text = ns.DiscordLeaderboard("all")
  Eq(Places(text, "MONEY MAKERS"), "1 Tester Ashford 3s, 2 Mirelle Dawn 70c, 3 Brunda 5c")
  Eq(Places(text, "THE SWEATIEST"), "1 Mirelle Dawn 10s 70c, 2 Brunda Fell 5s, 3 Brunda Moss 4s, 4 Tester Ashford 3s, 5 Brunda 5c",
    "which Brunda?")
  Eq(ns.DiscordReport("all"):match("BIG UPS TO\n(.-)\n%-"):gsub("  +", " "),
    "* Tester Ashford 3s\n* Mirelle Dawn 70c\n* Brunda 5c")
  table.insert(guild.lots, { id = 1, key = "10", link = W.Link(ORE), name = "Copper Ore", t = W.now, donor = "Tester", taken = 1,
    hand = 0, listed = 0, sold = 1, returned = 0, vendored = 0, gross = 100, cut = 0, fees = 0, tries = 1, vendor = 5 })
  text = table.concat(ns.BuildExport(), "\n") Eq(select(2, text:gsub("|Tester Ashford\n", "")), 1) assert(not text:find("|Tester\n"))
  Eq(select(2, ns.SheetText("receipt", "all", "guild"):gsub("\tTester Ashford\t", "")), 2) assert(not text:find("|Tester||Tester|", 1, true))
  -- somebody else with your first name doesn't change who you are. new donations have all of it
  Gave("Tester Moss", 900) Eq(Places(ns.DiscordLeaderboard("all"), "MONEY MAKERS"), "1 Tester Ashford 3s, 2 Mirelle Dawn 70c, 3 Brunda 5c")
  W.bags = { { id = SWORD, qty = 1 } } ns.Donate(ns.BagList()[1]) Eq(ns.db.journal[#ns.db.journal].donor, "Tester Ashford")
end)

Test("the last 24, 48 and 72 hours count back from now, not from midnight", function()
  local ns = Reset() ns.Guild()
  for i, hours in ipairs({ 23, 25, 47, 49, 71, 73 }) do table.insert(ns.db.journal, { type = "Sale", side = "guild",
    guild = ns.GuildKey(), name = "Item " .. i, qty = 1, gross = 100, net = 100, t = W.now - hours * 3600 }) end
  ns.ShowTab("report")
  for range, sold in pairs({ ["24h"] = 1, ["48h"] = 3, ["72h"] = 5, ["7 days"] = 6 }) do
    Under(range):Click() assert(W.editbox:GetText():find("# ITEMS SOLD " .. sold .. "\n"), W.editbox:GetText())
  end
  SlashCmdList.SWEATYGUILDACCOUNTANT("report 24H") local text = W.editbox:GetText()
  assert(text:find("\n +last 24 hours, %a+ %d+, %d+\n") and text:find("# ITEMS SOLD 1\n"), text)
  Under("My own"):Click() assert(W.editbox:GetText():find("my own stuff\n +last 24 hours"), W.editbox:GetText())
end)

Test("leaderboard: everybody's on it while it fits in one message, nobody knows who isn't a place", function()
  local ns = Reset() ns.Guild()
  local function Sell(first, last)
    for i = first, last do table.insert(ns.db.journal, { type = "Sale", side = "guild", guild = ns.GuildKey(), name = "Copper Ore",
      donor = i > 0 and "Extremely Generous Person Number " .. i or nil, qty = 1, gross = 98765432 + i, net = 98765432 + i,
      t = W.now }) end
  end
  Sell(0, 14) local text = ns.DiscordLeaderboard("all") assert(Letters(text) <= 2000)
  assert(text:find("\n14 Extremely [^\n]+\n +2c and Extremely passes Extremely\n%-+\n +MONEY MAKERS"), text)
  Sell(15, 60) text = ns.DiscordLeaderboard("all")
  assert(Letters(text) <= 2000 and Letters(text) > 1960, "as many as fit") -- a line is 39
  for line in text:gmatch("[^\n]+") do assert(Letters(line) <= 38, line) end
  assert(text:find("\n 1 Extremely Generous Per%.%.%. 9876g 54s\n") and text:find("\n    %+ %d+ more +%d+g %d+s\n +2c and Extremely"), text)
  assert(select(2, text:gsub("\n[ %d]%d Extremely", "")) > 25, text)
  assert(text:find("\n    %+ %d+ more [^\n]+\n %- no idea who +9876g 54s\n%-+\n +JACKPOT\n"), text)
  -- on the page
  ns.ShowTab("report") Under("My own"):Click() assert(W.editbox:GetText():find("my own stuff"))
  Under("Leaderboard"):Click() Eq(W.editbox:GetText(), text)
  Under("My own"):Click() assert(W.editbox:GetText():find("my own stuff\n +from the start"), W.editbox:GetText())
  SlashCmdList.SWEATYGUILDACCOUNTANT("report leaderboard") Eq(W.editbox:GetText(), text)
end)

Test("the report's formats: what you picked at the top, for Discord, Sheets or as CSV", function()
  for _, daylight in ipairs({ false, true }) do
    if daylight then FakeDaylight() end
    local ns = Reset() W.frames, W.texts = {}, {} ns.RedrawWindow() local guild = ns.Guild()
    for name, hours in pairs({ ["Copper Ore"] = 1, ['Bob, the "Axe"'] = 30, ["Old Boots"] = 200 }) do
      table.insert(ns.db.journal, { type = "Sale", side = "guild", guild = ns.GuildKey(), name = name, donor = "Brunda",
        char = "Tester", qty = 2, gross = 10000, cut = 500, net = 9500, t = W.now - hours * 3600 })
    end
    ns.ShowTab("report") local box = W.editbox
    if daylight then for _, f in ipairs(W.frames) do if f.scripts.OnEscapePressed and Visible(f) then box = f end end end
    local function Lines() local n = 0 for _ in box:GetText():gmatch("[^\n]+") do n = n + 1 end return n end
    local function On() local on = {}
      for _, f in ipairs({ "Format for Sheets", "Format for Discord", "Format CSV" }) do local b = Under(f)
        if daylight and b.on or not daylight and b.enabled == false then on[#on + 1] = f end end return table.concat(on, ", ") end
    Eq(On(), "Format for Discord") Eq(box:GetText(), ns.DiscordReport("all"), "how it starts") Under("7 days"):Click()
    -- the range and whose it is count for every format, and stay when you pick another
    Under("Format for Sheets"):Click() Eq(On(), "Format for Sheets") Eq(Lines(), 3)
    assert(box:GetText():find("^Date\tWhat\tItem\tQty\tSale price %(gold%)\t")) assert(box:GetText():find('\tBob, the "Axe"\t2\t1.0000\t', 1, true))
    Under("24h"):Click() Eq(On(), "Format for Sheets") Eq(Lines(), 2) Under("All time"):Click() Eq(Lines(), 4)
    Under("Format CSV"):Click() Eq(On(), "Format CSV") Eq(Lines(), 4)
    assert(box:GetText():find("^Date,What,Item,Qty,Sale price %(gold%),"))
    assert(box:GetText():find(',Sale,"Bob, the ""Axe""",2,1.0000,0.0500,,0.9500,', 1, true), box:GetText())
    -- a column for each way to give
    table.insert(guild.moneyLog, { kind = "deposit", name = "Mirelle", amount = 70000, t = W.now })
    ns.ForgetDonors() Under("Leaderboard"):Click() Under("7 days"):Click()
    Eq(box:GetText(), "Name,Gold given (gold),Items sold (gold),Items not sold (gold),Total (gold)\n"
      .. "Mirelle,7.0000,,,7.0000\nBrunda,,1.9000,,1.9000") Under("All time"):Click()
    Eq(box:GetText(), "Name,Gold given (gold),Items sold (gold),Items not sold (gold),Total (gold)\n"
      .. "Mirelle,7.0000,,,7.0000\nBrunda,,2.8500,,2.8500")
    -- there's none for just you
    Under("My own"):Click() Eq(Lines(), 1, "just the titles") Under("The guild's"):Click() Eq(Lines(), 4)
    Under("My own"):Click() Under("Leaderboard"):Click() Eq(Lines(), 3)
    -- /sweaty report is always the one for Discord
    SlashCmdList.SWEATYGUILDACCOUNTANT("report 24h") Eq(On(), "Format for Discord") Eq(box:GetText(), ns.DiscordReport("24h"))
    SlashCmdList.SWEATYGUILDACCOUNTANT("report leaderboard 48h") Eq(box:GetText(), ns.DiscordLeaderboard("48h"))
    SlashCmdList.SWEATYGUILDACCOUNTANT("report") Eq(box:GetText(), ns.DiscordReport("all"))
    Under("Format CSV"):Click() W.guild = false W.Fire("PLAYER_GUILD_UPDATE") Under("Today"):Click()
    Eq(box:GetText(), ns.DiscordReport("today")) DaylightUI = nil
  end
end)

Test("a report has a preview next to it: the text without the backticks, or a sheet's columns lined up", function()
  for _, daylight in ipairs({ false, true }) do
    if daylight then FakeDaylight() end
    local ns = Reset() W.frames, W.texts = {}, {} ns.RedrawWindow() ns.Guild()
    for i, n in ipairs({ "Black Pearl", "Cl\195\182ak, \"Old\"" }) do
      table.insert(ns.db.journal, { type = "Sale", side = "guild", guild = ns.GuildKey(), name = n, qty = 9 * i,
        gross = 1e5, cut = 5000, net = 95000, t = W.now - i }) end
    local boxes, make = {}, ns.Look.TextBox
    ns.Look.TextBox = function(p, ...) boxes[#boxes + 1] = make(p, ...) boxes[#boxes].on = p return boxes[#boxes] end
    ns.ShowTab("report") local preview, edit = unpack(boxes)
    assert(daylight or Says("Copy this (Ctrl+C)") and Says("Preview"))
    -- the boxes and the window stay the same size, whatever you pick
    local window, bar = SweatyGuildAccountantFrame for _, f in ipairs(W.frames) do bar = f.thumb and f or bar end
    local function At() for _, f in ipairs(W.frames) do if f.sideways then return f.sideways end end end
    local function Size() ns.Refresh() return window.w .. " " .. window.h end
    local size = Size()
    for _, b in ipairs({ "Format CSV", "Leaderboard", "Format for Sheets", "Today", "Format for Discord", "Receipt", "All time" }) do
      Under(b):Click() Eq(Size(), size, b) end
    local function Same(text) Eq(edit:GetText(), text) Eq("```\n" .. preview:GetText() .. "\n```", text) end
    Same(ns.DiscordReport("all")) Eq(preview.enabled, false, "just to look at")
    assert(preview.w > 38 * 8 and preview.w < 818 / 2) Eq(bar.shown, false, "it fits")
    local half = preview.w
    Under("Leaderboard"):Click() Same(ns.DiscordLeaderboard("all")) Under("Receipt"):Click()
    -- both sheets look the same, whatever is between the cells. a letter of two bytes counts as one
    local function Rows() local rows = {} for l in preview:GetText():gmatch("[^\n]+") do rows[#rows + 1] = l end return rows end
    Under("Format CSV"):Click() local csv = Rows() Eq(#csv, 3) assert(edit:GetText():find('"Cl\195\182ak, ""Old"""', 1, true))
    Under("Format for Sheets"):Click() Eq(table.concat(Rows()), table.concat(csv)) assert(edit:GetText():find("\t", 1, true))
    local at = csv[1]:find("Qty", 1, true) Eq(csv[2]:sub(at, at + 1), "9 ") Eq(csv[3]:sub(at + 1, at + 2), "18")
    -- a sheet's rows don't wrap, a bar takes you to the end of them. the next one starts at the left again
    assert(preview.w > #csv[1] * 6 and bar.shown) Eq(edit.w, half) Eq(bar.high, preview.w - half)
    bar:SetValue(1e6) Eq(At(), bar.high) Under("Format CSV"):Click() Eq(At(), 0)
    Under("Format for Discord"):Click() Eq(bar.shown, false) Eq(preview.w, half) Under("Format CSV"):Click()
    W.guild = false Under("Today"):Click() Eq(preview:GetText(), "") Eq(edit:GetText(), "You're not in a guild.") DaylightUI = nil
  end
end)

Test("donate from your bags: in the guild's books, with you as the donor", function()
  local ns = Tagged({ ORE, 20 }) W.frames, W.texts = {}, {} ns.RedrawWindow() ns.ShowTab("sell")
  W.bags[2] = { id = SWORD, qty = 1 } W.bags[3] = { id = FLASK, qty = 5 }
  ns.Guild().withdrawn.Tester = { ["30"] = { qty = 5, link = W.Link(FLASK), name = "Flask of Tests", vendor = 1 } }
  Eq(Visible(RowOf("Copper Ore").donate), false, "it's the guild's already") Pick("My bag")
  Eq(Visible(RowOf("Flask of Tests").donate), false, "came from the guild bank")
  local sword = RowOf("Sword of Testing") Eq(Visible(sword.donate), true) Eq(Visible(sword.vendor), true)
  Eq(TipOf(sword.donate), "Give it to the guild\nGoes in the guild ledger and on To sell, with you as the donor.")
  sword.donate:Click() Eq(ns.InHand("20"), 0, "asks first") Eq(W.popup.text, "Donate 1 x " .. ns.Label(W.Link(SWORD))
    .. " to the guild?") W.Accept() W.Advance(1)
  Eq(RowOf("Sword of Testing"), nil) Eq(ns.InHand("20"), 1) Pick("To sell 2")
  Eq(InCell(RowOf("Sword of Testing"), SELL.Donor), ns.Me())
  local row = ns.db.journal[#ns.db.journal]
  Eq(row.type, "Donated") Eq(row.side, "guild") Eq(row.qty, 1) Eq(row.donor, ns.Me()) Eq(row.net, 0)
  -- the bank log has nothing to do with it, also when you took out the same item before
  W.log = { { "deposit", "Mirelle", W.Link(SWORD), 1, nil, nil, 0, 0, 0, 3 },
    { "withdraw", ns.Me(), W.Link(SWORD), 1, nil, nil, 0, 0, 0, 2 } }
  OpenBank() W.Fire("GUILDBANKLOG_UPDATE") W.Advance(2) ns.ResolveDonors() Eq(ns.Guild().lots[2].donor, ns.Me())
  local others = "" for _, i in ipairs(ns.ItemGifts(0)) do if i.link == W.Link(SWORD) then others = others .. i.name .. i.qty .. " " end end
  Eq(others, "Tester1 Mirelle1 ", "that was another one") CloseBank()
  -- the guild gets the gold, and you're on the leaderboard with it
  W.Fire("MERCHANT_SHOW") W.Advance(1) ns.VendorThis(ns.SellList()[2]) W.Accept() W.Advance(6)
  Eq(ns.OwedToGuild(), W.items[SWORD][5]) assert(ns.DiscordLeaderboard("all"):find("1 " .. ns.Me(), 1, true))
  -- by mistake: cross it out and it's yours again
  BuybackItem(1) W.Advance(1) ns.Strike(row) W.Advance(1) Eq(ns.InHand("20"), 0) Eq(ns.OwedToGuild(), 0)
  ns.ShowTab("sell", "My bag") Eq(Visible(RowOf("Sword of Testing").donate), true)
end)

-- a table as text, to see if anything in it changed
local function Dump(value)
  if type(value) ~= "table" then return tostring(value) end
  local keys, t = {}, {}
  for k in pairs(value) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  for i, k in ipairs(keys) do t[i] = tostring(k) .. "=" .. Dump(value[k]) end
  return "{" .. table.concat(t, ",") .. "}"
end

Test("donating, or undoing it, changes nothing that was in the books already", function()
  -- the same item everywhere: listed, sold, paid, crossed out, out by hand, in the bank's log
  local ns = Reset() W.frames, W.texts = {}, {}
  W.bank = { { id = ORE, qty = 20 }, { id = ORE, qty = 10 }, { id = ORE, qty = 5 }, { id = SWORD, qty = 1 } }
  W.log = { { "deposit", "Mirelle", W.Link(ORE), 35, nil, nil, 0, 0, 0, 5 },
    { "withdraw", ns.Me(), W.Link(ORE), 20, nil, nil, 0, 0, 0, 1 } }
  OpenBank() W.Fire("GUILDBANKLOG_UPDATE") for _ = 1, 3 do Take(ns, ORE) end CloseBank()
  PostOre(20, 100) W.SaleMail("Copper Ore", 20, 2000, 100, ns.db.auctions[1].deposit) Mail()
  OpenBank() ns.SettleUp() W.Advance(6) Take(ns, SWORD) CloseBank() ns.Strike(ns.db.journal[2]) ns.Untag("20", 1)
  PostOre(5, 200) W.Advance(5)
  W.bags[8] = { id = ORE, qty = 7 } W.Fire("BAG_UPDATE_DELAYED") W.Advance(5)
  local function Books() return Dump(ns.db.guilds) .. Dump(ns.db.journal) .. Dump(ns.db.auctions) end
  local guild, journal = ns.Guild(), ns.db.journal
  local before, rows, lots, struck = Books(), #journal, #guild.lots, #guild.struck
  assert(rows > 6 and lots > 0 and struck == 1, "something to break")
  ns.ShowTab("sell", "My bag") local row = RowOf("Copper Ore") Eq(row.item.qty, ns.BagList()[1].qty)
  local qty, owed = row.item.qty, ns.OwedToGuild()
  row.donate:Click() W.popup = nil W.Advance(5) Eq(Books(), before, "said no")
  row.donate:Click() local yes = W.popup W.Accept() W.Advance(5) ns.ResolveDonors()
  W.popup = yes W.Accept() W.Advance(5) Eq(#journal, rows + 1, "nothing left to give")
  -- one new row and one new lot. without those it's what it was
  local new, lot = table.remove(journal), table.remove(guild.lots) guild.nextLot = guild.nextLot - 1
  Eq(new.type .. " " .. new.qty, "Donated " .. qty) Eq(new.lot, lot.id) Eq(lot.donor, ns.Me()) Eq(Books(), before)
  journal[#journal + 1], guild.lots[#guild.lots + 1], guild.nextLot = new, lot, guild.nextLot + 1
  ns.Strike(new) W.Advance(5) ns.ResolveDonors() Eq(new.struck, true) Eq(ns.OwedToGuild(), owed)
  Eq(table.remove(guild.struck), lot) table.remove(journal) guild.nextLot = guild.nextLot - 1
  Eq(Books(), before, "undone")
  -- a login with this version keeps it all too
  local saved = Books() ns = Load(ns.db) Eq(Books(), saved)
end)

Test("donate only what's still in your bags", function()
  local ns = Tagged({ ORE, 20 }) W.frames, W.texts = {}, {} W.bags[2] = { id = SWORD, qty = 3 }
  ns.ShowTab("sell", "My bag") RowOf("Sword of Testing").donate:Click() local yes = W.popup
  W.bags[2].qty = 1 W.Accept() Eq(ns.InHand("20"), 1) Eq(ns.db.journal[2].qty, 1)
  W.popup = yes W.Accept() Eq(ns.InHand("20"), 1) Eq(#ns.db.journal, 2)
  W.bags[2].qty = 9 W.popup = yes W.Accept() Eq(ns.InHand("20"), 4, "never more than you said")
end)

Test("your own item: picked from your bags, priced and sold like the rest, but never in the guild's books", function()
  for _, daylight in ipairs({ false, true }) do
    if daylight then FakeDaylight() end
    W.frames, W.texts = {}, {}
    local ns = Tagged({ ORE, 20 })
    W.bags[2] = { id = SWORD, qty = 1 } W.market = { [SWORD] = { { 20000 } }, [ORE] = { { 100 } } }
    ns.ShowTab("sell") Eq(RowOf(W.items[SWORD][1]), nil, "not on To sell")
    Under("My bag 1"):Click() local bag = RowOf(W.items[SWORD][1]) Eq(bag.queued.checked, false)
    bag.queued:Click() W.Advance(1) Eq(#ns.SellList(), 2) Eq(bag.queued.checked, true, "ticked, and still there")
    Under("To sell 2"):Click() local row = RowOf(W.items[SWORD][1])
    Eq(InCell(row, SELL.Status), "|cffffffffIn your bags|r") Eq(InCell(row, SELL.Donor), "|cff33ccffTester|r")
    row.scripts.OnEnter(row)
    Clicks(row) assert(Under("Untrack")) Eq(Under("Not a guild item"), nil, "it never was one")
    OpenAH() Eq(#ns.Queue(), 2) RowOf(W.items[SWORD][1]).auction:Click() W.Advance(2)
    local title = "Listing 1 x |T134400:20|t " .. W.Link(SWORD):gsub("|h%[(.-)%]|h", "|h%1|h") .. " (mine)"
    Eq(ns.sale.unit, 19000, "undercuts like any other") assert(daylight or Says(title))
    ns.PostSale() W.Advance(1)
    Eq(Stages(ns), "20 Copper Ore: In your bags; 1 Sword of Testing: Listed") Eq(ns.SellList()[2].mine, true)
    Eq(ns.db.auctions[1].guild, nil) Eq(#ns.OpenAuctions("guild", ns.GuildKey()), 0)
    -- undercut: marked and told, cancel puts it back in line
    W.market[SWORD] = { { 15000 } } CloseAH() W.Advance(60) OpenAH() W.Advance(5)
    assert(Stages(ns):find("Sword of Testing: Undercut by"), Stages(ns)) Eq(ns.SellList()[2].cheaper.level, "real")
    assert(table.concat(W.prints, "\n"):find("Undercut on 1 item"))
    ns.CancelAuction(ns.SellList()[2]) W.Accept() W.Advance(1)
    Eq(ns.SellList()[2].text, "2 of 3, Get from mail")
    W.BackMail("cancelled", W.items[SWORD][1], 1) Mail() W.Advance(1)
    Eq(ns.SellList()[2].text, "3 of 3, Ready to post") Eq(ns.Queue()[1], "mine:20", "first in line")
    ns.StartSale("mine:20") W.Advance(2) ns.PostSale() W.Advance(1) Eq(ns.db.auctions[1].relisted, true)
    local unit = ns.db.auctions[1].unit
    W.SaleMail(W.items[SWORD][1], 1, unit, unit * 0.05, 50) Mail()
    Eq(Stages(ns), "20 Copper Ore: In your bags", "sold, so it's off the list") Eq(#ns.Character().mine, 0)
    -- only in your own books: the sale, and the deposit of the one you cancelled
    Eq(ns.OwedToGuild(), 0) Eq(ns.Totals("guild", ns.GuildKey()).fees, 0)
    local me = ns.Totals("personal") Eq(me.gross, unit) Eq(me.fees, 50)
    for _, r in ipairs(ns.db.journal) do assert(r.key ~= "20" or r.side == "personal", r.type) end
    for _, range in ipairs({ "all", "leaderboard" }) do
      assert(not ns.DiscordReport(range, "guild"):find("Sword"), range)
    end
    CloseAH() DaylightUI = nil
  end
end)

Test("your own and the guild's of the same item: two rows, each with its own tick and its own auction", function()
  local ns = Tagged({ ORE, 20 }) W.bags[2] = { id = ORE, qty = 5 } W.market[ORE] = { { 100 } }
  local function Mine() for _, r in ipairs(ns.SellList()) do if r.mine then return r end end end
  Eq(#ns.OtherItems(), 1) Eq(ns.OtherItems()[1].qty, 5) ns.AddMine(ns.OtherItems()[1])
  Eq(#ns.OtherItems(), 0) Eq(ns.InHand("10"), 20) Eq(ns.InHand("mine:10"), 5)
  ns.SetHold("10", true) Eq(table.concat(ns.Queue(), " "), "mine:10") ns.SetHold("10", false)
  ns.SetHold("mine:10", true) Eq(table.concat(ns.Queue(), " "), "10") ns.SetHold("mine:10", false)
  OpenAH() ns.StartSale("mine:10") W.Advance(1) Eq(ns.sale.qty, 5) Eq(ns.sale.max, 5, "none of the guild's")
  W.takeFromBags = nil ns.PostSale() W.bags[2] = nil W.Advance(1)
  Eq(ns.db.auctions[1].guildQty, 0) Eq(ns.InHand("10"), 20) Eq(ns.InHand("mine:10"), 0) Eq(Mine().stage, "listed")
  -- expired: back to sell once it's out of the mail
  W.Advance(25 * 3600) W.BackMail("expired", "Copper Ore", 5) Mail() Eq(Mine(), nil)
  W.bags[2] = { id = ORE, qty = 5 } Eq(Mine().stage, "hand") Eq(ns.OwedToGuild(), 0) Eq(ns.InHand("10"), 20)
  -- one of each goes to the vendor
  W.Fire("MERCHANT_SHOW") ns.VendorThis(Mine()) W.Accept() W.Advance(1)
  Eq(ns.BagCounts()["10"], 20) Eq(Mine(), nil) Eq(ns.InHand("10"), 20) Eq(ns.OwedToGuild(), 0)
  BuybackItem(1) W.Advance(1) Eq(Mine().qty, 5) Eq(ns.InHand("10"), 20)
  ns.VendorThis(ns.SellList()[1]) W.Accept() W.Advance(1) Eq(ns.OwedToGuild(), 100) Eq(Mine().qty, 5)
  -- and it's still there after a reload, until you take it off
  ns = Load(ns.db) Eq(Mine().qty, 5) ns.Untrack(Mine()) Eq(Mine(), nil) Eq(#ns.OtherItems(), 1) Eq(#ns.Character().mine, 0)
end)

Test("My bag works like To sell: same columns, tick box and buttons, and it says whose it is", function()
  for _, daylight in ipairs({ false, true }) do
    if daylight then FakeDaylight() end
    local ns = Tagged({ ORE, 20 }) W.frames, W.texts = {}, {} Deposits(1)
    W.bags[2] = { id = SWORD, qty = 1 } W.bags[3] = { id = FLASK, qty = 5 }
    ns.Guild().withdrawn.Tester = { ["30"] = { qty = 5, link = W.Link(FLASK), name = "Flask of Tests", vendor = 1 } }
    W.market = { [SWORD] = { { 20000 } }, [FLASK] = { { 5000, qty = 9 } }, [ORE] = { { 100 } } }
    local function Books()
      local rows = 0 for _, r in ipairs(ns.db.journal) do if r.side == "guild" then rows = rows + 1 end end
      return Dump(ns.Guild().lots) .. Dump(ns.Guild().withdrawn) .. rows
    end
    local function Report() return (ns.DiscordReport("all"):gsub("CASHIER[^\n]+", "")) end
    local before, report = Books(), Report()
    local function On(name) local t, row = {}, RowOf(name)
      for _, b in ipairs({ "queued", "auction", "vendor", "donate", "cancel" }) do
        if Visible(row[b]) then t[#t + 1] = b .. (row[b].enabled == false and " (gray)" or "") end
      end
      return table.concat(t, ", ")
    end
    ns.ShowTab("sell") Eq(On("Copper Ore"), "queued, auction (gray), vendor (gray)")
    local sold, stuff, listed = Under("Sold 0"), Under("My bag 2"), Under("Listed 0")
    local function Gap(a, b) return b.point[2] - a.point[2] - a:GetWidth() end
    Eq(Gap(listed, Under("Undercut 0")), 6) Eq(Gap(sold, stuff), 24, "last, and a bit apart")
    local lines = {}
    for _, t in ipairs(W.textures) do if t.point and t.point[2] == stuff then table.insert(lines, t) end end
    Eq(#lines, 1, "a line in the gap") Eq(lines[1].point[1], "CENTER") Eq(lines[1].point[3], "LEFT")
    Eq(lines[1].point[4], -12, "in the middle of it") Eq(lines[1].w, 1) assert(lines[1].h > 10)
    Eq(RowOf("Sword of Testing"), nil, "yours isn't with the guild's until you tick it") Pick("My bag 2")
    Eq(On("Sword of Testing"), "queued, auction (gray), vendor (gray), donate")
    Eq(On("Flask of Tests"), "queued, auction (gray), vendor (gray)", "came from the guild bank") Eq(RowOf("Copper Ore"), nil)
    Eq(InCell(RowOf("Sword of Testing"), SELL.Donor), "|cff33ccffTester|r") Eq(InCell(RowOf("Flask of Tests"), SELL.Donor), "")
    -- the vendor: same question, nothing in the guild's books
    W.Fire("MERCHANT_SHOW") W.Advance(1) Eq(On("Sword of Testing"), "queued, auction (gray), vendor, donate")
    RowOf("Flask of Tests").vendor:Click() assert(W.popup.text:find("out of the guild bank. Only say yes if")) W.popup = nil
    RowOf("Sword of Testing").vendor:Click() assert(W.popup.text:find("^Sell 1 x ")) W.Accept() W.Advance(6)
    Eq(RowOf("Sword of Testing"), nil) Eq(W.bags[2], nil) Eq(Books(), before) Eq(ns.OwedToGuild(), 0)
    W.Fire("MERCHANT_CLOSED") W.bags[2] = { id = SWORD, qty = 1 } W.Fire("BAG_UPDATE_DELAYED") W.Advance(1)
    -- the auction house: straight to the price
    OpenAH() ns.ShowTab("sell", "My bag") Eq(On("Sword of Testing"), "queued, auction, vendor (gray), donate")
    RowOf("Sword of Testing").auction:Click() W.Advance(2) Eq(ns.sale.id, "mine:20") Eq(ns.sale.own, true)
    Eq(ns.sale.lowest, 20000) Eq(#W.owned, 0, "you see the price first")
    Eq(RowOf("Sword of Testing").tint.shown, true) Eq(On("Sword of Testing"), "queued, auction, vendor (gray)")
    -- with that open, a click on the next one goes on with it. it came out of the guild bank, so it asks
    Clicks(RowOf("Flask of Tests")) Eq(ns.sale.id, "mine:20") assert(W.popup.text:find("out of the guild bank"))
    ns.PostSale() W.Advance(3) W.Accept() W.Advance(2) Eq(ns.sale.id, "mine:30") Eq(ns.sale.qty, 5)
    ns.PostSale() W.Advance(3) Eq(#ns.db.auctions, 2) Eq(#ns.OpenAuctions("guild", ns.GuildKey()), 0)
    Eq(ns.OwedToGuild(), 0) Eq(Report(), report) Eq(Books(), before, "the guild's stays as it was")
    -- more of what you put on hold: you want to sell it after all
    ns.db.auctions = {} ns.AddMine({ key = "40", link = W.Link(JUNK), name = "Broken Tooth", qty = 1 })
    W.bags[4] = { id = JUNK, qty = 1 } ns.SetHold("mine:40", true) W.bags[4].qty = 3 ns.AuctionMine(ns.OtherItems()[1])
    Eq(ns.InHand("mine:40"), 3) Eq(ns.OnHold("mine:40"), false) Eq(ns.sale.id, "mine:40") ns.CancelSale() ns.DropMine("mine:40")
    -- the auction house doesn't take it: it stays where it is
    W.bags[4] = { id = JUNK, qty = 2 } local valid = C_AuctionHouse.IsSellItemValid
    C_AuctionHouse.IsSellItemValid = function() return false end ns.Refresh() RowOf("Broken Tooth").auction:Click()
    assert(W.prints[#W.prints]:find("can't list that")) Eq(ns.InHand("mine:40"), 0) C_AuctionHouse.IsSellItemValid = valid
    DaylightUI = nil
  end
end)

Test("Sold starts by status: on the way, owed, paid, and the newest first in each", function()
  for i, name in ipairs({ "A", "B", "C", "D", "E", "F", "G" }) do W.items[60 + i] = { name, 1, 0, 20, 10, 7, 0 } end
  local ns = Tagged({ 61, 1 }, { 62, 1 }, { 63, 1 }, { 64, 1 }, { 65, 1 }, { 66, 1 }, { 67, 1 })
  W.frames, W.texts, W.textures = {}, {}, {} ns.RedrawWindow()
  for i = 1, 6 do W.market[60 + i] = { { 1000 * i } } end OpenAH()
  for i = 1, 6 do ns.StartSale(tostring(60 + i)) W.Advance(2) ns.PostSale(true) W.Advance(1) end CloseAH()
  local function Sell(name, gross) W.SaleMail(name, 1, gross, 0, 0) Mail() W.Advance(3600) end
  Sell("A", 950) local first = date("%b %d %H:%M", ns.db.journal[#ns.db.journal].t)
  Sell("C", 2850) ns.RecordPayment(3800) Sell("B", 1900) Sell("D", 3800)
  W.PendingMail("F", 5700, 0, 0) W.PendingMail("E", 4750, 0, 0) Mail()
  ns.ShowTab("sell") Pick("Sold 6") Eq(SortedBy(), "Status ^") Eq(Names(), "E F D B C A")
  Eq(InCell(RowOf("A"), SELL.When), first, "the same as on the ledger")
  Eq(InCell(RowOf("E"), SELL.When), "|cffffd100Pending|r")
  Titles().When.button:Click() Eq(SortedBy(), "When v") Eq(Names(), "E F D B C A")
  Titles().When.button:Click() Eq(SortedBy(), "When ^") Eq(Names(), "A C B D E F")
  Titles().When.button:Click() Eq(SortedBy(), "Status ^", "back to how it started")
  Titles().Status.button:Click() Eq(SortedBy(), "Status v") Eq(Names(), "C A D B E F")
  -- what you clicked wins, also when you come from another filter
  Pick("To sell") Titles().Item.button:Click() Pick("Sold 6") Eq(SortedBy(), "Item ^") Eq(Names(), "A B C D E F")
  ns.ShowTab("ledger") Pick("Sold") Eq(SortedBy(), "When v") Eq(InCell(RowOf("A"), 1), first)
  for i = 1, 7 do W.items[60 + i] = nil end
end)

Test("what came out of the guild bank isn't yours without asking", function()
  W.frames, W.texts = {}, {}
  local ns = Reset() ns.Guild().autoTag = false
  W.bank = { { id = ORE, qty = 20 } } OpenBank() AutoStoreGuildBankItem(1, 1) W.Advance(5)
  ns.ShowTab("sell") Under("My bag 1"):Click() RowOf("Copper Ore").queued:Click()
  Eq(RowOf("Copper Ore").queued.checked, false, "not until you say yes")
  Eq(#ns.SellList(), 0) assert(W.popup.text:find("out of the guild bank")) W.Accept() Eq(ns.SellList()[1].mine, true)
  ns.Untrack(ns.SellList()[1])
  -- with some of your own too, only those
  W.bags[6] = { id = ORE, qty = 3 } Eq(ns.OtherItems()[1].qty, 3) Eq(ns.OtherItems()[1].guilds, nil)
  -- untracked is still the guild's as well
  ns = Tagged({ SWORD, 1 }) ns.Untrack(ns.SellList()[1]) Eq(ns.OtherItems()[1].guilds, true)
end)

Test("My bag has soulbound things too: a gray name, and only a vendor or an enchanter for them", function()
  for _, daylight in ipairs({ false, true }) do
    if daylight then FakeDaylight() end
    local ns = Tagged({ ORE, 20 }) W.frames, W.texts = {}, {} ns.RedrawWindow() local books = Dump(ns.db.journal)
    W.market = { [SWORD] = { { 20000 } }, [FLASK] = { { 5000, qty = 9 } } } W.items[53] = { "Old Key", 1, 1, 1, 0, 12, 0 }
    -- a sword you can sell, one you wore, a soulbound flask and a key no vendor takes
    W.bags[2] = { id = SWORD, qty = 1, bound = true } W.bags[3] = { id = SWORD, qty = 1 }
    W.bags[4] = { id = FLASK, qty = 5, bound = true } W.bags[5] = { id = 53, qty = 1, bound = true }
    local function Row(name, bound)
      for _, f in ipairs(W.frames) do
        if f.cells and f.item and Visible(f) and f.item.name == name and (f.item.bound or false) == bound then return f end
      end
    end
    local function On(row)
      local t = {}
      for _, b in ipairs({ "queued", "auction", "vendor", "donate" }) do if Visible(row[b]) then t[#t + 1] = b end end
      return table.concat(t, ", ")
    end
    ns.ShowTab("sell", "My bag") assert(Under("My bag 4"))
    local loose, worn, flask, key = Row("Sword of Testing", false), Row("Sword of Testing", true),
      Row("Flask of Tests", true), Row("Old Key", true)
    Eq(On(loose), "queued, auction, vendor, donate") Eq(On(worn), "vendor") Eq(On(flask), "vendor") Eq(On(key), "")
    Eq(InCell(worn, SELL.Item), "|cff9d9d9dSword of Testing|r") assert(not InCell(loose, SELL.Item):find("9d9d9d"))
    Eq(InCell(worn, SELL.Auction), "-") Eq(InCell(worn, SELL.Status), "|cffffffffSoulbound|r")
    Eq(InCell(worn, SELL.Advice), "", "you may still wear it") Eq(InCell(key, SELL.Advice), "")
    assert(not InCell(worn, SELL.Vendor):find("9d9d9d"), "only the name is gray")
    -- hovering says why, and nothing about prices or the guild
    local lines, add, double = {}, GameTooltip.AddLine, GameTooltip.AddDoubleLine
    GameTooltip.AddLine = function(_, text) lines[#lines + 1] = text end GameTooltip.AddDoubleLine = GameTooltip.AddLine
    for _, row in ipairs({ worn, flask, key }) do row.scripts.OnEnter(row) end
    GameTooltip.AddLine, GameTooltip.AddDoubleLine = add, double lines = table.concat(lines, "\n")
    assert(lines:find("Soulbound, can't be auctioned.")) assert(not lines:find("Realistic"), lines)
    assert(not lines:find("for the guild"), lines) assert(not lines:find("scan"), lines)
    -- a click with a sale open does nothing, the one you can sell is still the one that sells
    OpenAH() ns.ShowTab("sell", "My bag") Row("Sword of Testing", false).auction:Click() W.Advance(2)
    Eq(ns.sale.id, "mine:20") Eq(ns.sale.qty, 1) Clicks(Row("Flask of Tests", true)) W.Advance(2)
    Eq(ns.sale.id, "mine:20") ns.CancelSale() ns.DropMine("mine:20") CloseAH()
    -- the vendor gets the one you picked
    W.Fire("MERCHANT_SHOW") W.Advance(1) Row("Sword of Testing", false).vendor:Click() W.Accept() W.Advance(6)
    Eq(W.bags[3], nil) Eq(W.bags[2].id, SWORD) W.bags[3] = { id = SWORD, qty = 1 } W.Fire("BAG_UPDATE_DELAYED") W.Advance(1)
    Row("Sword of Testing", true).vendor:Click() W.Accept() W.Advance(6) Eq(W.bags[2], nil) Eq(W.bags[3].id, SWORD)
    W.Fire("MERCHANT_CLOSED") Eq(Dump(ns.db.journal), books) Eq(ns.OwedToGuild(), 0)
    -- a gift is only what you can give
    W.bags[2] = { id = SWORD, qty = 1, bound = true } W.Fire("BAG_UPDATE_DELAYED") W.Advance(1)
    Row("Sword of Testing", false).donate:Click() W.Accept() W.Advance(1) Eq(ns.InHand("20"), 1)
    Eq(Row("Sword of Testing", false), nil) assert(Row("Sword of Testing", true))
    W.items[53], DaylightUI = nil, nil
  end
end)

Test("one of the guild's that got soulbound is still the guild's", function()
  local ns = Tagged({ SWORD, 1 }) W.bags = { { id = SWORD, qty = 1, bound = true } } Eq(#ns.OtherItems(), 0)
  W.bags[2] = { id = SWORD, qty = 1 } Eq(#ns.OtherItems(), 1) Eq(ns.OtherItems()[1].bound, true)
  W.bags[2] = nil W.Fire("MERCHANT_SHOW") ns.VendorThis(ns.SellList()[1]) W.Accept() W.Advance(6) Eq(W.bags[1], nil)
  Eq(ns.OwedToGuild(), 1000) Eq(ns.InHand("20"), 0)
  -- the same for what you took out by hand
  W.bags[1] = { id = SWORD, qty = 1, bound = true }
  ns.Guild().withdrawn.Tester = { ["20"] = { qty = 1, link = W.Link(SWORD), name = "Sword of Testing", vendor = 9 } }
  Eq(ns.OtherItems()[1].guilds, true) W.bags[2] = { id = SWORD, qty = 1 }
  local loose, worn = unpack(ns.OtherItems()) Eq(loose.guilds, true) Eq(worn.guilds, nil) Eq(worn.text, "Soulbound")
end)

-- your own bank with these in its first tab. returns a function that counts what's in there
local function OwnBank(items)
  W.ownTabs = { [6] = items, [7] = {} }
  return function()
    local n = 0 for _, tab in pairs(W.ownTabs) do for _, s in pairs(tab) do n = n + s.qty end end return n
  end
end
-- "20 Copper Ore; ..." for what's on the page, from the top
local function OnPage()
  local rows = {}
  for _, f in ipairs(W.frames) do
    if f.cells and f.item and Visible(f) then
      rows[#rows + 1] = { f.point[3], f.item.qty .. " " .. f.item.name }
    end
  end
  table.sort(rows, function(a, b) return a[1] > b[1] end)
  for i, row in ipairs(rows) do rows[i] = row[2] end
  return table.concat(rows, "; ")
end

Test("My bank: only what's in your bank, on a page of its own", function()
  for _, daylight in ipairs({ false, true }) do
    if daylight then FakeDaylight() end
    local ns = Tagged({ ORE, 20 }) W.frames, W.texts = {}, {} ns.RedrawWindow()
    W.market = { [SWORD] = { { 20000 } }, [FLASK] = { { 5000, qty = 9 } }, [ORE] = { { 100 } } }
    W.bank, W.reserve = { { id = FLASK, qty = 3 } }, { { id = SWORD, qty = 1 } }
    OwnBank({ { id = SWORD, qty = 1 }, { id = JUNK, qty = 2 }, [4] = { id = FLASK, qty = 1, bound = true } })
    W.bags[2] = { id = FLASK, qty = 5 }
    ns.ShowTab("mybank") Eq(OnPage(), "") assert(daylight or Says("Open your bank to see what's in it."))
    W.OpenOwnBank() Eq(OnPage(), "2 Broken Tooth; 1 Flask of Tests; 1 Sword of Testing", "nothing from your bags")
    assert(Under("All 3")) assert(Under("Vendor it! 1"), "junk") Eq(Under("Listed"), nil)
    local columns = Columns() for _, title in ipairs({ "Item", "Qty", "Auction house", "Vendor", "Advice" }) do
      assert(columns[title], title) columns[title] = nil
    end
    Eq(next(columns), nil, "no Use, Donor or Status")
    -- two buttons, for who gets the money. it says nothing about what the guild could use
    local sword = RowOf("Sword of Testing") Eq(sword.forGuild.enabled, true) Eq(sword.forMe.enabled, true)
    local flask = RowOf("Flask of Tests") Eq(Visible(flask.forGuild), false) Eq(Visible(flask.forMe), false)
    Eq(InCell(flask, 1), "|cff9d9d9dFlask of Tests|r", "soulbound")
    if not daylight then Eq(sword.forGuild.text, "Sell for guild") Eq(sword.forMe.text, "Sell for myself") end
    local lines, add = {}, GameTooltip.AddLine
    GameTooltip.AddLine = function(_, text) lines[#lines + 1] = text end
    sword.scripts.OnEnter(sword) GameTooltip.AddLine = add
    lines = table.concat(lines, "\n") assert(not lines:lower():find("guild") and not lines:find("raid"), lines)
    -- never a pick on another page: no bank tab, no filter
    for _, f in ipairs(W.frames) do assert(not (f.tab and Visible(f)), "a guild bank tab on My bank") end
    W.CloseOwnBank() Eq(sword.forGuild.enabled, false) Eq(sword.forMe.enabled, false) OpenBank()
    for _, t in ipairs(ns.BankTabs()) do assert(t.name == "Tab 1" or t.name == "Reserve", t.name) end
    for _, page in ipairs({ "bank", "sort", "sell", "ledger", "report" }) do
      ns.ShowTab(page) W.Advance(1) Eq(RowOf("Broken Tooth"), nil, page)
      local n = 0
      for _, f in ipairs(W.frames) do
        local text = f.label and type(f.label) == "table" and f.label.text or f.text
        if type(text) == "string" and text:lower():find("^my bank") and Visible(f) then n = n + 1 end
      end
      assert(daylight or n == 1, page .. ": only the page's own button")
    end
    -- the guild bank tab you're on stays yours to pick, whatever you do in between
    ns.ShowTab("bank") BankTab("Reserve"):Click() ns.ShowTab("mybank") ns.ShowTab("bank")
    Eq(RowOf("Sword of Testing").item.view, 2) BankTab("All"):Click() CloseBank()
    DaylightUI, W.reserve = nil, nil
  end
end)

Test("My bank: sell for myself takes a stack out, and it's on To sell as yours", function()
  local ns = Tagged({ ORE, 20 }) W.frames, W.texts = {}, {} ns.RedrawWindow() W.market = { [JUNK] = { { 500 } } }
  W.items[JUNK][2] = 1 W.items[JUNK][6] = 7
  local InBank = OwnBank({ { id = JUNK, qty = 2 }, { id = JUNK, qty = 5 }, { id = JUNK, qty = 4 },
    { id = SWORD, qty = 1 } })
  W.ownTabs[7][3] = { id = JUNK, qty = 1, locked = true }
  local books = Dump(ns.Guild().lots) .. #ns.db.journal
  ns.ShowTab("mybank") W.OpenOwnBank() Eq(OnPage(), "12 Broken Tooth; 1 Sword of Testing")
  RowOf("Broken Tooth").forMe:Click() W.Advance(1)
  Eq(InBank(), 8, "the biggest stack") Eq(ns.InHand("mine:40"), 5) Eq(W.cursor, nil)
  Eq(OnPage(), "7 Broken Tooth; 1 Sword of Testing", "what's in your bags isn't here")
  ns.ShowTab("sell") Pick("To sell 2") Eq(InCell(RowOf("Broken Tooth"), SELL.Donor), "|cff33ccffTester|r")
  Pick("My bag 1") Eq(RowOf("Broken Tooth").queued.checked, true) Eq(ns.Queue()[2], "mine:40")
  -- the next clicks before the first one arrived take other stacks, to other slots. for the guild has to wait
  ns.ShowTab("mybank") local row = RowOf("Broken Tooth") row.forMe:Click() row.forGuild:Click() row.forMe:Click()
  W.Advance(1) Eq(InBank(), 2) Eq(ns.InHand("mine:40"), 11)
  -- put back by hand: nothing to sell any more, and it's there to take again
  for slot, s in pairs(W.bags) do if s.id == JUNK then W.ownTabs[7][slot + 3] = s W.bags[slot] = nil end end
  W.ownTabs[7][3].locked = nil W.Fire("BAG_UPDATE_DELAYED") W.Advance(1) Eq(#ns.Queue(), 1) Eq(InBank(), 13)
  -- all of it, with what you were holding put away first
  W.shift, W.cursor = true, { item = {} } RowOf("Broken Tooth").forMe:Click() W.Advance(1) W.shift = false
  Eq(InBank(), 1) Eq(ns.InHand("mine:40"), 12) Eq(W.cursor, nil)
  -- full bags, and a bank that's closed
  for slot = 1, 30 do W.bags[slot] = W.bags[slot] or { id = ORE, qty = 1, bound = true } end
  for _, button in ipairs({ "forMe", "forGuild" }) do
    RowOf("Sword of Testing")[button]:Click() assert(W.prints[#W.prints]:find("Your bags are full"))
    Eq(InBank(), 1) Eq(W.cursor, nil)
  end
  W.CloseOwnBank() ns.TakeFromOwnBank("20", nil, true) assert(W.prints[#W.prints]:find("Open your bank first"))
  Eq(Dump(ns.Guild().lots) .. #ns.db.journal, books, "nothing of it in the guild's books")
  W.items[JUNK][2], W.items[JUNK][6] = 0, 15
end)

Test("My bank: sell for guild is a gift, so the guild gets the gold and you're the donor", function()
  for _, daylight in ipairs({ false, true }) do
    if daylight then FakeDaylight() end
    local ns = Tagged({ ORE, 20 }) W.frames, W.texts = {}, {} ns.RedrawWindow() Deposits(1)
    W.market = { [SWORD] = { { 20000 } }, [FLASK] = { { 5000, qty = 9 } }, [ORE] = { { 100 } } }
    -- 15 of the guild's are in there too, next to 8 of your own
    for slot, s in pairs(W.bags) do if s.id == ORE then W.bags[slot] = { id = ORE, qty = 5 } end end
    OwnBank({ { id = SWORD, qty = 1 }, { id = FLASK, qty = 5 }, { id = FLASK, qty = 3 }, { id = ORE, qty = 20 },
      { id = ORE, qty = 3 } }) ns.ShowTab("mybank") W.OpenOwnBank()
    local owed, journal = ns.OwedToGuild(), #ns.db.journal
    RowOf("Flask of Tests").forGuild:Click() W.Advance(1)
    Eq(#ns.Guild().lots, 2) local lot = Lot(ns, 2) Eq(lot.key, "30") Eq(lot.hand, 5) Eq(lot.donated, true)
    Eq(lot.donor, ns.Character().full) Eq(#ns.db.journal, journal + 1) Eq(ns.db.journal[#ns.db.journal].type, "Donated")
    Eq(ns.db.journal[#ns.db.journal].qty, 5) Eq(ns.InHand("30"), 5) Eq(ns.Mine("mine:30"), nil)
    assert(W.prints[#W.prints]:find("Donated 5 x")) Eq(RowOf("Flask of Tests").item.qty, 3)
    -- a double click on a stack that's partly the guild's already only gives what's yours
    local row = RowOf("Copper Ore") Eq(row.item.qty, 8) row.forGuild:Click() row.forGuild:Click() W.Advance(1)
    Eq(ns.InHand("10"), 28) Eq(#ns.Guild().lots, 3) Eq(RowOf("Copper Ore"), nil)
    -- the same item for you: both on To sell, each its own row
    RowOf("Flask of Tests").forMe:Click() W.Advance(1) W.CloseOwnBank()
    Eq(ns.InHand("30"), 5) Eq(ns.InHand("mine:30"), 3) ns.ShowTab("sell") assert(Under("To sell 3"))
    -- sold: the guild's gold is owed, yours isn't
    W.takeFromBags = true OpenAH() W.Advance(1) ns.StartSale("30") W.Advance(2) Eq(ns.sale.qty, 5)
    ns.PostSale() W.Advance(2) local a = ns.db.auctions[1] Eq(a.guild, ns.GuildKey()) CloseAH()
    W.SaleMail("Flask of Tests", 5, a.unit * 5, a.unit / 4, a.deposit) Mail() W.Advance(1)
    Eq(ns.OwedToGuild(), owed + a.unit * 5 - a.unit / 4) Eq(ns.Totals("personal").gross, 0)
    -- a mistake: take it out of the books, and it's yours again
    ns.Strike(ns.db.journal[journal + 2]) W.Advance(1) Eq(ns.InHand("10"), 20) DaylightUI = nil
  end
end)

Test("My bank: away from it you see how it looked last time, each character its own", function()
  W.frames, W.texts = {}, {}
  local ns = Reset() OwnBank({ { id = SWORD, qty = 1 }, { id = ORE, qty = 15 }, { id = ORE, qty = 20 },
    { id = FLASK, qty = 1, bound = true } })
  ns.ShowTab("mybank") W.OpenOwnBank() local open = "35 Copper Ore; 1 Flask of Tests; 1 Sword of Testing"
  Eq(OnPage(), open)
  Eq(Banner(), nil) W.CloseOwnBank() W.Advance(7200) ns.Refresh() Eq(OnPage(), open)
  Eq(Banner(), "Last known bank (2 hours ago). Open your bank to update it.") Eq(#ns.Character().bank.items, 3)
  Eq(InCell(RowOf("Flask of Tests"), 1), "|cff9d9d9dFlask of Tests|r", "still soulbound")
  -- kept after a reload. another character starts with nothing
  ns = Load(ns.db) W.frames, W.texts = {}, {} ns.ShowTab("mybank") Eq(OnPage(), open)
  W.me = "Ash" ns = Load(ns.db) W.frames, W.texts = {}, {} ns.ShowTab("mybank") Eq(OnPage(), "")
  Eq(Banner(), nil) W.me = nil
end)

Test("My bank: what's the guild's in there isn't yours, and it asks when it can't tell", function()
  for _, button in ipairs({ "forMe", "forGuild" }) do
    W.frames, W.texts = {}, {}
    local ns = Tagged({ ORE, 20 })
    -- 20 of the guild's went in your bank, next to 5 of your own
    W.bags = {} OwnBank({ { id = ORE, qty = 20 }, { id = ORE, qty = 5 } }) ns.ShowTab("mybank") W.OpenOwnBank()
    Eq(OnPage(), "5 Copper Ore") Eq(ns.SellList()[1].text, "Not in bags (in your bank)")
    W.ownTabs[6][2] = nil W.Fire("BAG_UPDATE_DELAYED") W.Advance(1) Eq(OnPage(), "", "it's all the guild's")
    -- taken out by hand once: could be those
    W.ownTabs[6][1] = { id = SWORD, qty = 1 } local lots = #ns.Guild().lots
    ns.Guild().withdrawn.Tester = { ["20"] = { qty = 1, link = W.Link(SWORD), name = "Sword of Testing", vendor = 9 } }
    ns.Changed() W.Advance(1) Eq(OnPage(), "1 Sword of Testing") RowOf("Sword of Testing")[button]:Click() W.Advance(1)
    if button == "forMe" then
      Eq(W.bags[1], nil, "not until you say yes") assert(W.popup.text:find("Is what's in your bank your own?"))
      W.Accept() W.Advance(1) Eq(ns.InHand("mine:20"), 1) Eq(#ns.Guild().lots, lots)
    else
      -- it was the guild's all along, so that's no gift
      Eq(ns.InHand("20"), 1) Eq(Lot(ns, lots + 1).donated, nil) Eq(next(ns.Guild().withdrawn), nil)
      Eq(ns.db.journal[#ns.db.journal].type, "Taken")
    end
    Eq(W.bags[1].id, SWORD)
  end
end)

Test("My bank works without a guild, and so does selling from it", function()
  W.frames, W.texts = {}, {} W.guild = false
  local ns = Reset() W.guild = false W.market = { [SWORD] = { { 20000 } } } Eq(ns.Guild(), nil)
  OwnBank({ { id = SWORD, qty = 1 } }) W.OpenOwnBank() ns.ShowTab("mybank")
  Eq(RowOf("Sword of Testing").forGuild.enabled, false) RowOf("Sword of Testing").forMe:Click() W.Advance(1)
  W.CloseOwnBank() OpenAH() W.Advance(1) ns.ShowTab("sell") Pick("To sell 1")
  local tick = RowOf("Sword of Testing").queued tick.checked = false tick:Click() W.Advance(1)
  Eq(#ns.Queue(), 0, "on hold") tick.checked = true tick:Click()
  W.Advance(1) Under("Sell all queued (1)"):Click() W.Advance(2) ns.PostSale() W.Advance(2) Pick("Listed 1")
  Eq(OnPage(), "1 Sword of Testing") Eq(ns.db.auctions[1].guild, nil) Eq(next(ns.db.guilds), nil)
  W.market[SWORD] = { { 15000 } } CloseAH() W.Advance(60) OpenAH() W.Advance(5)
  assert(table.concat(W.prints, "\n"):find("Undercut on 1 item"))
  W.SaleMail("Sword of Testing", 1, 19000, 950, 50) Mail() W.Advance(1) Eq(ns.Totals("personal").gross, 19000)
  CloseAH() W.guild = nil
end)

Test("My bank: best to sell goes by the money, not by what the guild could use", function()
  W.frames, W.texts = {}, {}
  local ns = Reset() Deposits(1) W.items[50] = { "Flask of the Titans", 1, 50, 5, 100, 0, 3 }
  W.items[51] = { "Wolf Meat", 1, 0, 20, 90, 7, 8 }
  GiveTSM({ [50] = { DBMinBuyout = 100000 }, [20] = { DBMinBuyout = 30000 }, [51] = { DBMinBuyout = 60 } })
  OwnBank({ { id = 51, qty = 10 }, { id = SWORD, qty = 1 }, { id = 50, qty = 1 },
    { id = SWORD, qty = 1, bound = true } }) W.OpenOwnBank() -- what's soulbound isn't for sale
  ns.ShowTab("mybank", "Best to sell") Eq(Under("Reserve it"), nil)
  Eq(OnPage(), "10 Wolf Meat; 1 Flask of the Titans; 1 Sword of Testing")
  Pick("All 4") Eq(OnPage():match("^1 Flask of the Titans"), "1 Flask of the Titans", "by price again")
  W.items[50], W.items[51] = nil, nil
end)

-- log in as somebody: { me, surname, guild, rules }. each one has its own bags, mail, auctions and gold
local function Play(who, db)
  W.me, W.surname, W.guild, W.rules = who.me, who.surname, who.guild, who.rules
  who.bags, who.inbox, who.owned = who.bags or {}, who.inbox or {}, who.owned or {}
  W.bags, W.inbox, W.owned, W.ownBank, W.buyback = who.bags, who.inbox, who.owned, who.ownBank, {}
  who.bank, who.log = who.bank or {}, who.log or {}
  W.bank, W.log, W.moneyLog, W.reserve = who.bank, who.log, {}, who.reserve
  W.frames, W.texts = {}, {}
  local ns = Load(db or SweatyGuildAccountantDB)
  W.Fire("PLAYER_LOGIN") W.Fire("BAG_UPDATE_DELAYED") W.Advance(2)
  return ns
end
local NORMAL = {} -- no rules on. RP PvP if you don't say
local function Dawn() return { me = "Ash", surname = "Thornton", guild = "Dawn Patrol" } end
local function Night() return { me = "Rowan", surname = "Rowan", guild = "Night Shift", rules = NORMAL } end

Test("two characters in two guilds: nothing of the one shows up at the other", function()
  Reset() local ash, rowan = Dawn(), Night()
  ash.bank = { { id = ORE, qty = 20 }, { id = SWORD, qty = 1 } } rowan.bank = { { id = FLASK, qty = 5 } }
  local ns = Play(ash, {}) OpenBank() Take(ns, ORE) Take(ns, SWORD) CloseBank()
  W.Fire("MERCHANT_SHOW") ns.VendorThis(ns.SellList()[1]) W.Accept() W.Advance(1) W.Fire("MERCHANT_CLOSED")
  W.SaleMail("Linen Cloth", 10, 900, 45, 20) Mail() W.bags[9] = { id = JUNK, qty = 3 } ns.AddMine(ns.OtherItems()[1])
  ns.SetHold("20", true) ns.RecordPayment(30)
  local function Mine() return Dump({ ns.db.guilds["Dawn Patrol"], ns.db.chars.Ash }) end
  local before, rows, report = Mine(), Dump(ns.db.journal), ns.DiscordReport("all")
  report = report:gsub("CASHIER[^\n]+", "") -- that line has the time
  local owed, list = ns.OwedToGuild(), Stages(ns) Eq(owed, 70) Eq(ns.Totals("personal").gross, 900)

  ns = Play(rowan)
  Eq(ns.OwedToGuild(), 0) Eq(#ns.SellList(), 0) Eq(ns.Totals("guild").gross, 0) Eq(ns.Totals("personal").gross, 0)
  Eq(ns.OnHold("20"), false) Eq(next((ns.GoldGifts(0))), nil) Eq(#ns.ItemGifts(0), 0)
  for _, side in ipairs({ "guild", "personal" }) do
    local text = ns.DiscordReport("all", side) .. ns.SheetText("receipt", "all", side)
    for _, word in ipairs({ "Copper", "Sword", "Linen", "Dawn", "Ash" }) do assert(not text:find(word), side .. word) end
  end
  ns.ShowTab("ledger") Eq(RowOf("Copper Ore"), nil) Under("My own"):Click() Eq(RowOf("Linen Cloth"), nil)
  ns.ShowTab("sell") Eq(RowOf("Sword of Testing"), nil)
  OpenBank() Take(ns, FLASK) CloseBank() W.SaleMail("Linen Cloth", 1, 100, 5, 2) Mail()
  Eq(ns.InHand("30"), 5) Eq(ns.InHand("20"), 0) Eq(ns.Totals("personal").gross, 100)

  ns = Play(ash) Eq(Mine(), before, "as it was") Eq(ns.OwedToGuild(), owed) Eq(Stages(ns), list)
  Eq((ns.DiscordReport("all"):gsub("CASHIER[^\n]+", "")), report) Eq(ns.Totals("personal").gross, 900) Eq(ns.InHand("30"), 0)
  for i = #ns.db.journal, 1, -1 do if ns.db.journal[i].char == "Rowan" then table.remove(ns.db.journal, i) end end
  Eq(Dump(ns.db.journal), rows)
end)

local function Sell(ns, id) OpenAH() ns.StartSale(id) W.Advance(2) ns.PostSale() W.Advance(1) CloseAH() end

Test("a main and an alt in the same guild: one ledger, and nothing in it twice", function()
  Reset() local main, alt = Dawn(), { me = "Bea", surname = "Thornton", guild = "Dawn Patrol" }
  main.bank = { { id = ORE, qty = 20 }, { id = FLASK, qty = 5 } } alt.bank = main.bank
  local ns = Play(main, {}) OpenBank() Take(ns, ORE) Take(ns, FLASK) CloseBank()
  ns.SetHold("30", true) W.SaleMail("Linen Cloth", 10, 900, 45, 20) Mail()

  -- the alt sees the same books, but what the main has isn't its to sell
  ns = Play(alt) Eq(#ns.db.journal, 3) Eq(#ns.Guild().lots, 2) Eq(ns.OnHold("30"), true)
  Eq(#ns.SellList(), 0) Eq(ns.InHand("10"), 0) Eq(ns.Totals("personal").gross, 900)
  W.bags[1] = { id = ORE, qty = 20 } W.Fire("BAG_UPDATE_DELAYED") W.Advance(1)
  Eq(#ns.SellList(), 0, "its own ore is its own") Eq(ns.OtherItems()[1].qty, 20)
  W.market[ORE] = { { 100, true } } ns.AddMine(ns.OtherItems()[1]) Sell(ns, "mine:10")
  Eq(ns.db.auctions[1].guild, nil) Eq(Lot(ns, 1).hand, 20) Eq(ns.db.auctions[1].unit, 100)
  W.SaleMail("Copper Ore", 20, 2000, 100, ns.db.auctions[1].deposit) Mail() Eq(ns.OwedToGuild(), 0)
  Eq(ns.Totals("personal").gross, 2900) W.owned[1] = nil

  -- mailed from the main to the alt: now it's the alt's to sell
  ns = Play(main) Eq(ns.InHand("10"), 20) Eq(Stages(ns), "20 Copper Ore: In your bags; 5 Flask of Tests: On hold (tick to sell)")
  main.bags[1] = nil W.Fire("BAG_UPDATE_DELAYED") W.Advance(1)
  ns = Play(alt) alt.bags[1] = { id = ORE, qty = 20 } W.Fire("BAG_UPDATE_DELAYED") W.Advance(1)
  Eq(Stages(ns), "20 Copper Ore: In your bags") Sell(ns, "10")
  Eq(ns.db.auctions[1].guildQty, 20) Eq(Lot(ns, 1).listed, 20)

  -- the main sees it's listed, and doesn't think it's gone because it's not one of its own
  ns = Play(main) Eq(Stages(ns), "5 Flask of Tests: On hold (tick to sell); 20 Copper Ore: Listed")
  W.Advance(120) OpenAH() W.Fire("OWNED_AUCTIONS_UPDATED") W.Advance(10) CloseAH()
  Eq(ns.db.auctions[1].ended, nil) Eq(#ns.db.auctions, 1) Eq(#ns.OpenAuctions("guild"), 0)
  local rows = #ns.db.journal

  -- sold: the mail books it once, and both see what the guild gets
  ns = Play(alt) W.SaleMail("Copper Ore", 20, 2000, 100, ns.db.auctions[1].deposit) Mail() Mail()
  Eq(ns.OwedToGuild(), 1900) Eq(ns.Totals("guild").units, 20) Eq(#ns.db.auctions, 0) Eq(#ns.db.journal, rows + 1)
  ns = Play(main) Mail() Eq(ns.OwedToGuild(), 1900) Eq(ns.Totals("guild").units, 20)
  ns.RecordPayment(1900) ns = Play(alt) Eq(ns.OwedToGuild(), 0) Eq(ns.InHand("30"), 0)
  -- one put it back, or sold it to a vendor: the other one's stay
  alt.bags[3] = { id = FLASK, qty = 5 } W.Fire("BAG_UPDATE_DELAYED") OpenBank() W.Deposit(3) W.Advance(2) CloseBank()
  Eq(Lot(ns, 2).hand, 5) ns = Play(main) Eq(ns.InHand("30"), 5)
end)

Test("the same guild name on two rulesets is two guilds", function()
  Reset() local one, two = Dawn(), Night() two.guild = one.guild one.bank = { { id = ORE, qty = 20 } }
  local ns = Play(one, {}) OpenBank() Take(ns, ORE) CloseBank() Eq(ns.GuildKey(), "Dawn Patrol")
  ns = Play(two) Eq(ns.GuildKey(), "Dawn Patrol (Normal)") Eq(#ns.Guild().lots, 0) Eq(#ns.SellList(), 0)
  ns.RecordPayment(100) assert(ns.DiscordReport("all"):find("Dawn Patrol", 1, true))
  ns = Play(one) Eq(ns.GuildKey(), "Dawn Patrol") Eq(#ns.Guild().lots, 1) Eq(ns.OwedToGuild(), 0)
  Eq(ns.Totals("guild").paid, 0)
  -- the game is late with the guild's name, or won't say the ruleset: never somebody else's books
  W.loading = true Eq(ns.GuildKey(), nil) Eq(ns.Guild(), nil) W.loading = nil Eq(ns.GuildKey(), "Dawn Patrol")
end)

Test("two characters with the same first name", function()
  Reset() local one, two = Dawn(), Night() two.me = one.me one.bank = { { id = ORE, qty = 20 } }
  local ns = Play(one, {}) OpenBank() Take(ns, ORE) CloseBank() Eq(ns.Me(), "Ash")
  ns = Play(two) Eq(ns.Me(), "Ash Rowan") Eq(ns.InHand("10"), 0) Eq(ns.db.chars["Ash Rowan"].guild, "Night Shift")
  ns = Play(one) Eq(ns.Me(), "Ash") Eq(ns.InHand("10"), 20) Eq(ns.db.chars.Ash.guild, "Dawn Patrol")
end)

Test("without a guild a character has its own books, and they come along to a new guild", function()
  Reset() local ash, rowan = Dawn(), Night() rowan.guild = false
  local ns = Play(ash, {}) W.SaleMail("Linen Cloth", 10, 900, 45, 20) Mail()
  ns = Play(rowan) Eq(ns.Guild(), nil) Eq(ns.Totals("personal").gross, 0) Eq(ns.Totals("guild").gross, 0)
  for _, page in ipairs({ "bank", "sell", "ledger", "report", "sort", "mybank" }) do ns.ShowTab(page) W.Advance(1) end
  W.OpenPage("Data") assert(Says("Ash"), "the one your other character is in")
  ns.SetSortBy("Rarity") ns.MoveGroup("Armor", "Recipes") ns.ResetGroups() ns.ToggleSpecial(W.Link(ORE))
  W.SaleMail("Linen Cloth", 1, 100, 5, 2) Mail() Eq(ns.Totals("personal").gross, 100)
  assert(table.concat(ns.BuildExport(), "\n"):find("#book|Everything (private)/My personal ledger, Rowan", 1, true))
  rowan.guild = "Night Shift" ns = Play(rowan) Eq(ns.Totals("personal").gross, 100) Eq(ns.Guild().sortBy, "Type")
  -- a guild you leave keeps its books
  local before = Dump(ns.db.guilds["Night Shift"]) rowan.guild = "Next Shift" ns = Play(rowan)
  Eq(ns.OwedToGuild(), 0) Eq(Dump(ns.db.guilds["Night Shift"]), before) Eq(ns.Totals("personal").gross, 100)
end)

Test("the line after a sale only says what you owe if something of the guild's sold", function()
  local ns = Reset()
  local function Sells(...)
    for _, sale in ipairs({ ... }) do W.SaleMail(sale[1], 1, sale[2], sale[2] * 0.05, 50) end
    Mail()
    return Plain(W.prints[#W.prints]):match("|r (.+)")
  end
  local function Post(id, price)
    W.bags = { { id = id, qty = 1 } } C_AuctionHouse.PostItem({ slot = 1 }, 2, 1, nil, price) W.Advance(1)
  end
  ns.db.journal[1] = { type = "Vendored", side = "guild", guild = ns.GuildKey(), name = "Old Bread", qty = 1, gross = 1,
    net = 1, t = W.now, char = ns.Me() }
  Eq(ns.OwedToGuild(), 1)
  Post(SWORD, 95000) Eq(Sells({ "Sword of Testing", 95000 }), "Booked 1 sale of your own, 9g 2s 50c after the cut.")
  Eq(ns.db.journal[#ns.db.journal].side, "personal") Eq(ns.OwedToGuild(), 1, "still owed")
  Post(SWORD, 20000) Post(FLASK, 10000)
  Eq(Sells({ "Sword of Testing", 20000 }, { W.items[FLASK][1], 10000 }),
    "Booked 2 sales of your own, 2g 85s 0c after the cut.")
  -- the guild's, alone and with one of yours
  W.bags = { { id = SWORD, qty = 1 } } ns.TagFromBags(W.Link(SWORD), 1) Post(SWORD, 10000)
  Eq(Sells({ "Sword of Testing", 10000 }), "Booked 1 sale, 95s 0c after the cut. You owe the guild 95s 1c.")
  W.bags = { { id = SWORD, qty = 1 } } ns.TagFromBags(W.Link(SWORD), 1) Post(SWORD, 30000) Post(FLASK, 10000)
  Eq(Sells({ "Sword of Testing", 30000 }, { W.items[FLASK][1], 10000 }),
    "Booked 2 sales, 3g 80s 0c after the cut. You owe the guild 3g 80s 1c.")
  -- nobody knows whose it was yet
  W.bags = { { id = SWORD, qty = 1 } } ns.TagFromBags(W.Link(SWORD), 1) W.Advance(5000) W.bags = {}
  Eq(Sells({ "Sword of Testing", 40000 }), "Booked 1 sale, 3g 80s 0c after the cut.")
  Eq(ns.db.journal[#ns.db.journal].unsure, true)
end)

Test("leave a guild with gold owed and auctions up, have none, join another, and come back", function()
  Reset() local ash, OLD = Dawn(), "Dawn Patrol"
  ash.bank = { { id = ORE, qty = 20 }, { id = SWORD, qty = 1 }, { id = FLASK, qty = 5 }, { id = JUNK, qty = 4 } }
  local ns = Play(ash, {}) OpenBank() Take(ns, ORE) Take(ns, SWORD) Take(ns, FLASK) CloseBank()
  ns.LogWithdrawal(W.Link(JUNK), 4) W.bags[9] = { id = JUNK, qty = 4 }
  W.market[ORE], W.market[SWORD] = { { 100, true } }, { { 5000 } } Sell(ns, "10") Sell(ns, "20")
  local ore, sword = ns.db.auctions[1], ns.db.auctions[2] Eq(ore.guild, OLD) Eq(sword.guild, OLD)
  W.SaleMail("Linen Cloth", 10, 900, 45, 20) Mail()

  -- on your own: a sale of theirs still goes in their books
  W.guild = false W.Fire("PLAYER_GUILD_UPDATE", "player") W.Advance(1) Eq(ns.db.chars.Ash.left, true) Eq(ns.OwedToGuild(), 0)
  W.owned = { W.owned[2] } W.SaleMail("Copper Ore", 20, 2000, 100, ore.deposit) Mail()
  Eq(ns.OwedToGuild(OLD), 1900) assert(W.prints[#W.prints]:find("You owe Dawn Patrol", 1, true))
  Eq(ns.Totals("personal").gross, 900) ns.ShowTab("sell") W.Advance(1)

  -- another guild starts with nothing, isn't mistaken for the same one, and doesn't get their items
  W.guild, W.popup = "Moon Crew", nil W.Fire("PLAYER_GUILD_UPDATE", "player") W.Advance(1) Eq(ns.GuildKey(), "Moon Crew")
  Eq(#ns.SellList(), 0) Eq(W.popup, nil) Eq(ns.OwedToGuild(), 0) Eq(ns.db.chars.Ash.left, nil)
  for _, row in ipairs(ns.BagList()) do
    if row.key == "30" or row.key == tostring(JUNK) then Eq(row.guilds, true, "from the old guild's bank?") end
  end
  ash.bank[1] = { id = ORE, qty = 7 } W.bank = ash.bank OpenBank() Take(ns, ORE) CloseBank() Eq(ns.InHand("10"), 7)
  Eq(#ns.Guild().lots, 1) Eq(#ns.db.guilds[OLD].lots, 3) Eq(ns.Guild().lots[1].id, 1, "the same number as an old one")
  Sell(ns, "10") W.owned = { W.owned[1] }
  W.SaleMail("Copper Ore", 7, 700, 35, ns.FindAuction(ns.db.auctions[#ns.db.auctions].id).deposit) Mail()
  Eq(ns.OwedToGuild(), 665) Eq(ns.OwedToGuild(OLD), 1900)
  W.owned = {} W.BackMail("expired", "Sword of Testing", 1) W.now = W.now + 3 * 86400 Mail()
  Eq(#ns.db.auctions, 0) Eq(ns.OwedToGuild(), 665) Eq(ns.OwedToGuild(OLD), 1900 - sword.deposit)
  Eq(ns.Find(ns.db.guilds[OLD].lots, 2).hand, 1)

  -- the page has both, and there you can say that you paid the old one
  W.frames, W.texts = {}, {} W.OpenPage("Data") assert(Says("Ash"))
  Under("Dawn Patrol"):Click() assert(Says("Ash (left)")) assert(Says("6 to sell, 0 listed"))
  Under("Paid"):Click() assert(W.popup.text:find("Did you give Dawn Patrol the", 1, true)) W.Accept()
  Eq(ns.OwedToGuild(OLD), 0) Eq(ns.OwedToGuild(), 665) Eq(Under("Paid"), nil)

  -- back again: all of it is still there
  local moon = Dump(ns.db.guilds["Moon Crew"])
  W.guild = false W.Fire("PLAYER_GUILD_UPDATE", "player") ash.guild = OLD ns = Play(ash) Eq(W.popup, nil)
  Eq(ns.OwedToGuild(), 0) Eq(ns.InHand("30"), 5) Eq(ns.InHand("20"), 1) Eq(#ns.Guild().lots, 3)
  Eq(Dump(ns.db.guilds["Moon Crew"]), moon) Eq(ns.Totals("personal").gross, 900)
  assert(table.concat(ns.BuildExport(), "\n"):find("#book|Moon Crew/Moon Crew guild ledger", 1, true))
end)

Test("somebody who left can mail the guild's items to your alt", function()
  Reset() local main, alt = Dawn(), { me = "Bea", surname = "Thornton", guild = "Dawn Patrol" }
  main.bank = { { id = ORE, qty = 20 } } alt.bank = main.bank
  local ns = Play(main, {}) OpenBank() Take(ns, ORE) CloseBank()
  main.guild = "Moon Crew" ns = Play(main) ns = Play(alt) Eq(ns.InHand("10"), 0, "the main still has them")
  main.bags = {} ns = Play(main) alt.bags = { { id = ORE, qty = 20 } } ns = Play(alt) Eq(ns.InHand("10"), 20)
  OpenBank() W.Deposit(1) W.Advance(2) CloseBank() Eq(Lot(ns, 1).returned, 20)
end)

Test("a guild with a new name takes its books along, if you say so", function()
  Reset() local ash, alt, OLD = Dawn(), { me = "Bea", surname = "Thornton", guild = "Dawn Patrol" }, "Dawn Patrol"
  ash.bank, ash.reserve = { { id = ORE, qty = 20 }, { id = FLASK, qty = 5 } }, {} alt.bank = ash.bank
  local ns = Play(alt, {}) ns = Play(ash) OpenBank() Take(ns, ORE) Take(ns, FLASK) CloseBank()
  W.market[ORE] = { { 100, true } } Sell(ns, "10") ns.Strike(ns.db.journal[1]) ns.RecordPayment(5)
  local before = Dump(ns.db)
  ash.guild, alt.guild = "Bright Ladies", "Bright Ladies" ns = Play(ash)
  assert(W.popup.text:find("Is Bright Ladies the new name of Dawn Patrol?", 1, true)) Eq(#ns.Guild().lots, 0)
  StaticPopup_Hide("SWEATYGUILDACCOUNTANT") -- not now, but later on the page
  W.frames, W.texts = {}, {} W.OpenPage("Data") Eq(Under("It has a new name"), nil)
  Under("Dawn Patrol"):Click() Under("It has a new name"):Click() W.Accept()
  Eq(ns.db.guilds[OLD], nil) Eq(#ns.Guild().lots, 1) Eq(ns.OwedToGuild(), -5) Eq(ns.InHand("30"), 5)
  Eq((Dump(ns.db):gsub("Bright Ladies", OLD)), before, "nothing else changed")
  ns = Play(alt) Eq(W.popup and W.popup.text, nil) Eq(#ns.Guild().lots, 1)

  -- too late once the new name has books of its own
  ash.guild = "Third Ladies" ns = Play(ash) Eq(ns.CanRename("Bright Ladies"), true) OpenBank() W.bank[4] = { id = SWORD, qty = 1 }
  Take(ns, SWORD) Eq(ns.CanRename("Bright Ladies"), false) W.Accept() assert(ns.db.guilds["Bright Ladies"])
end)

Test("a save from 1.0.7: left and by type from now on, once, and nothing else changes", function()
  local ns = Reset() W.bank = MessyTab() OpenBank() ns.PaintSlot(1, 50, "Recipes") ns.MoveGroup("Armor", "Recipes")
  local db, guild = ns.db, ns.Guild() CloseBank() guild.align, guild.sortBy, guild.sortBack = nil, "Value", nil
  local other = CopyTable(guild) other.sortBy = "Rarity" db.guilds.Other = other local before = Dump(db)
  ns = Load(db) Eq(db.guilds.Other.sortBy, "Rarity", "you picked that")
  Eq(db.guilds.Other.align, "Left") Eq(guild.align, "Left") Eq(guild.sortBy, "Type")
  guild.sortBy, guild.align, other.align = "Value", nil, nil Eq(Dump(db), before)
  guild.sortBy, guild.align = "Value", "Left" Load(db) Eq(guild.sortBy, "Value", "picked it again")
end)

Test("settings of a guild stay with that guild", function()
  Reset() local ash, rowan = Dawn(), Night() ash.reserve, rowan.reserve = {}, {}
  local ns = Play(ash, {}) OpenBank() ns.ProtectTab(1, true) ns.ProtectTab(2, false) ns.PaintSlot(1, 5, ns.RESERVED)
  ns.Guild().autoTag = false ns.SetSortBy("Rarity") ns.MoveGroup("Recipes", "Armor") ns.ToggleSpecial(W.Link(SWORD))
  ns.db.settings.undercut = 7 CloseBank()
  local first = ns.Brushes()[2].name
  local function Page() W.frames, W.texts = {}, {} W.OpenPage("Data") end
  local before = Dump(ns.db.guilds["Dawn Patrol"]) Page() assert(Says("RP PvP"))

  ns = Play(rowan) OpenBank() local guild = ns.Guild() Eq(guild.autoTag, true) Eq(guild.sortBy, "Type")
  Eq(guild.sortOrder, nil) Eq(next(guild.special), nil) Eq(ns.Paint(1)[5], nil)
  local tabs = ns.KnownTabs() Eq(tabs[1].protected or false, false) Eq(tabs[2].protected, true, "Reserve, from the start")
  Eq(ns.db.settings.undercut, 7, "how you sell is yours, not the guild's")
  Page() assert(Says("Normal")) assert(Says("Rowan"))
  ns.SetSortBy("Value") ns.ProtectTab(2, false) ns.MoveGroup("Armor", "Recipes") CloseBank()

  ns = Play(ash) Eq(Dump(ns.Guild()), before) Eq(ns.Brushes()[2].name, first) Eq(ns.Guild().sortBy, "Rarity")
end)

Test("an update from version 6 moves your settings and prices along, and leaves the ledger alone", function()
  Reset() local ash, rowan = Dawn(), Night() ash.bank = { { id = ORE, qty = 20 }, { id = FLASK, qty = 5 } }
  ash.log = { { "deposit", "Mirelle", W.Link(ORE), 20, nil, nil, 0, 0, 0, 5 } }
  local ns = Play(ash, {}) OpenBank() W.Fire("GUILDBANKLOG_UPDATE") Take(ns, ORE) Take(ns, FLASK) CloseBank()
  W.market[ORE] = { { 100, true } } Sell(ns, "10") W.SaleMail("Linen Cloth", 10, 900, 45, 20) Mail() ns.RecordPayment(5)
  ash.bags[8] = { id = SWORD, qty = 1 } ns.AddMine(ns.OtherItems()[1]) History(ns, ORE, 120)
  ns.LogWithdrawal(W.Link(JUNK), 2)
  -- the way it used to be saved
  local db = CopyTable(ns.db) local guild, market = db.guilds["Dawn Patrol"], db.markets[124]
  db.version, db.prices, db.outcomes, db.chances, db.houses = 6, market.prices, { { key = "10", t = 1 } },
    { { t = 1, chance = 50, sold = true } }, { ["10"] = { faction = { t = W.now, unit = 99 } } }
  guild.mine, guild.withdrawn, guild.rules = db.chars.Ash.mine, guild.withdrawn.Ash, nil
  db.guilds["Night Shift"] = CopyTable(guild) local empty = db.guilds["Night Shift"]
  for k, v in pairs(empty) do if type(v) == "table" then empty[k] = {} end end empty.name, empty.nextLot = "Night Shift", 1
  db.markets, db.chars = nil, nil
  for _, g in pairs(db.guilds) do g.autoTag, g.sortBy, g.special = nil, nil, nil end
  db.settings.autoTag, db.settings.sortBy, db.settings.special = false, "Type", { [SWORD] = true }
  db.settings.sortOrder = { "Recipes", "Armor" }
  for _, r in ipairs(db.auctions) do r.char = nil end -- the oldest ones didn't say whose
  local old, journal, lots, auctions = CopyTable(db), Dump(db.journal), Dump(guild.lots), db.auctions[1].id

  -- the other character is the first to log in
  ns = Play(rowan, db) Eq(ns.db.version, 7) Eq(Dump(ns.db.journal), journal) Eq(ns.OwedToGuild(), 0)
  Eq(#ns.SellList(), 0) Eq(ns.Guild().autoTag, false) Eq(ns.Guild().sortBy, "Type") Eq(ns.PriceUsual(W.Link(ORE)), nil)
  Eq(Dump(ns.db.backup.db), Dump(old)) Eq(ns.db.settings.autoTag, nil) Eq(ns.db.settings.sortBy, nil)

  ns = Play(ash) guild = ns.Guild() Eq(Dump(ns.db.journal), journal) Eq(Dump(guild.lots), lots)
  Eq(#ns.db.auctions, 1) Eq(ns.FindAuction(auctions).qty, 20) Eq(guild.withdrawn.Ash["40"].qty, 2) Eq(guild.mine, nil)
  Eq(ns.Character().mine[1].key, "20") Eq(ns.InHand("mine:20"), 1) Eq(ns.InHand("30"), 5)
  Eq(ns.PriceUsual(W.Link(ORE)), 120) Eq(#ns.MyMarket().outcomes, 1) Eq(#ns.MyMarket().chances, 1)
  Eq(ns.MyMarket().houses["10"].faction.unit, 99) Eq(ns.db.markets[124], ns.MyMarket()) Eq(ns.Character().market, nil)
  Eq(guild.autoTag, false) Eq(guild.sortBy, "Type") Eq(guild.special[SWORD], true) Eq(guild.sortOrder[1], "Recipes")
  assert(guild.special ~= ns.db.guilds["Night Shift"].special, "each has its own")
  for _, name in ipairs({ "prices", "outcomes", "chances", "houses" }) do Eq(ns.db[name], nil, name) end
  -- the copy from before stays for two weeks
  W.now = W.now + 13 * 86400 ns = Play(ash) Eq(Dump(ns.db.backup.db), Dump(old))
  W.now = W.now + 2 * 86400 ns = Play(ash) Eq(ns.db.backup, nil) Eq(Dump(ns.Guild().lots), lots)
  Eq(Reset().db.backup, nil, "nothing to back up on a new install")
end)

Test("every auction house has its own prices, and the helper gets them all", function()
  Reset() local ash, rowan = Dawn(), Night()
  local t = W.now - 1800
  SweatyGuildAccountantFeed = { version = 2, houses = {
    [124] = { t = t, ["10"] = "100,50,200,6000" }, [125] = { t = t, ["10"] = "300,5,2,6000" },
    [114] = { t = t - 3600, ["10"] = "700,9,20,6000" } } }
  local ns = Play(ash, {}) Eq(SweatyGuildAccountantKeys.houses, "124 125") History(ns, ORE, 100)
  Eq(ns.Market("10").price, 100) Eq(ns.Market("10", true).price, 300) Eq(ns.MarketTime(), t)
  W.market[ORE] = { { 100, true } } ash.bank = { { id = ORE, qty = 20 } } W.bank = ash.bank
  OpenBank() Take(ns, ORE) CloseBank() Sell(ns, "10") ns.SawPrice("10", false, 90, nil, nil, { { 90, 1 } })
  W.SaleMail("Copper Ore", 20, 2000, 100, ns.db.auctions[1].deposit) Mail() Eq(ns.SoldWithin("10", 24, true), 1)
  Eq(ns.PriceUsual(W.Link(ORE)), 100) local market = Dump(ns.MyMarket())

  ns = Play(rowan) Eq(SweatyGuildAccountantKeys.houses, "114 117 124 125") Eq(ns.Market("10").price, 700)
  Eq(ns.Market("10", true), nil, "not fetched yet") Eq(ns.MarketTime(), t - 3600) Eq(ns.PriceUsual(W.Link(ORE)), 700)
  Eq(ns.SoldWithin("10", 24, true), 0) Eq(next(ns.MyMarket().houses), nil) History(ns, ORE, 650)
  -- picked by hand: only for this character, and it stays
  ns.FindHouses("PvP") Eq(ns.HouseNumber("faction"), 113) Eq(ns.Market("10"), nil)
  ns = Play(rowan) Eq(ns.HouseNumber("faction"), 113) Eq(SweatyGuildAccountantKeys.houses, "113 116 124 125")
  ns.FindHouses() Eq(ns.HouseNumber("faction"), 114) Eq(ns.PriceUsual(W.Link(ORE)), 650)

  ns = Play(ash) Eq(ns.HouseNumber("faction"), 124) Eq(ns.PriceUsual(W.Link(ORE)), 100) Eq(Dump(ns.MyMarket()), market)
  -- an alt at the same auction house sees the same
  ns = Play({ me = "Bea", guild = "Third Guild" }) Eq(ns.PriceUsual(W.Link(ORE)), 100) Eq(ns.SoldWithin("10", 24, true), 1)
end)

Test("an older helper's data only counts for the auction house it's from", function()
  Reset() local ash, rowan = Dawn(), Night()
  SweatyGuildAccountantKeys = { clientId = "id", secret = "hush", faction = 124, neutral = 125 }
  SweatyGuildAccountantFeed = { version = 1, t = W.now - 1800, faction = { ["10"] = "100,50,200,6000" },
    neutral = { ["10"] = "300,5,2,6000" } }
  local ns = Play(ash, {}) Eq(ns.Market("10").price, 100) Eq(ns.Market("10", true).price, 300)
  Eq(ns.MarketTime(), W.now - 1802) ns = Play(rowan) Eq(ns.Market("10"), nil) Eq(ns.MarketTime(), nil)
  local keys = SweatyGuildAccountantKeys Eq(keys.houses, "114 117 124 125") Eq(keys.clientId, "id") Eq(keys.secret, "hush")
  Eq(keys.faction, 124, "the older helper still needs it")
end)

Test("each guild's spreadsheets and reports go in a folder of its own", function()
  Reset() local ash, rowan = Dawn(), Night() ash.bank = { { id = ORE, qty = 20 } } rowan.bank = { { id = SWORD, qty = 1 } }
  local ns = Play(ash, {}) OpenBank() Take(ns, ORE) CloseBank() W.SaleMail("Linen Cloth", 10, 900, 45, 20) Mail()
  ns = Play({ me = "Bea", guild = "Empty Guild" })
  ns = Play(rowan) OpenBank() Take(ns, SWORD) CloseBank()
  local book, books, text = nil, {}, {}
  for _, line in ipairs(ns.BuildExport()) do
    local file = line:match("^#%a+|(.+/.+)$")
    if file then book, books[#books + 1], text[file] = file, file, "" else text[book] = text[book] .. line .. "\n" end
  end
  local today = date("%Y-%m-%d")
  local function Backup(guild, t) return ("%s/Backups/%s, 1 rows|%d"):format(guild, today, t or time()) end
  local first = ns.ReadBackup(text[books[1]]) Eq(first.guild, "Dawn Patrol") Eq(first.t, time())
  table.remove(books, 1) Eq(table.remove(books, 3), Backup("Night Shift"))
  local all = table.remove(books, 4) Eq(all, (Backup("Everything (private)"):gsub("1 rows", "3 rows")))
  Eq(#ns.ReadBackup(text[all]).all.journal, 3)
  Eq(Lines(unpack(books)), Lines("Dawn Patrol/Dawn Patrol guild ledger",
    "Everything (private)/My personal ledger, Dawn Patrol", "Night Shift/Night Shift guild ledger",
    "Night Shift/" .. today .. " Discord report, today",
    "Night Shift/" .. today .. " Discord report, last 7 days", "Night Shift/" .. today .. " Discord leaderboard"))
  assert(text[books[1]]:find("Copper Ore")) assert(text[books[2]]:find("Linen Cloth")) assert(text[books[3]]:find("Sword"))
  assert(not text[books[1]]:find("Sword")) assert(not text[books[3]]:find("Copper Ore"))
  -- one of each guild and one of everything, and pointless without the helper
  local function Backups() local n = 0
    for _, line in ipairs(ns.BuildExport()) do if line:find("^#backup") then n = n + 1 end end return n end
  Eq(Backups(), 3) ns.db.guilds["Dawn Patrol"].backup = false Eq(Backups(), 2)
  ns = Play(rowan) Eq(Backups(), 2) ns.db.settings.backup = false Eq(Backups(), 1) ns.HasHelper = function() return false end Eq(Backups(), 0)
end)

-- the guild's rows, its books and its auctions
local function Guilds(ns, key)
  local backup = ns.ReadBackup(ns.BackupText(key)) backup.t = nil
  return Dump(backup)
end
local function Mine(ns) -- and all the rest
  local rows = {}
  for _, r in ipairs(ns.db.journal) do if r.guild ~= "Dawn Patrol" then rows[#rows + 1] = r end end
  local chars = CopyTable(ns.db.chars) for _, who in pairs(chars) do who.has = nil end
  return Dump({ rows, chars, ns.db.guilds["Night Shift"], ns.db.settings, ns.db.markets, ns.OnHold("mine:50") })
end

local function Busy() -- two guilds with something of everything
  Reset() local ash, rowan = Dawn(), Night()
  SweatyGuildAccountantKeys = { clientId = "myclientid", secret = "mysecretkey" }
  rowan.bank = { { id = SWORD, qty = 1 } }
  ash.bank = { { id = ORE, qty = 20 }, { id = FLASK, qty = 5 }, { id = SWORD, qty = 1 }, { id = JUNK, qty = 4 } }
  ash.reserve = {}
  local ns = Play(rowan, {}) OpenBank() Take(ns, SWORD) CloseBank()
  W.SaleMail("Rowan's Hat", 1, 700, 35, 2) Mail()
  ns = Play(ash) OpenBank() Take(ns, ORE) Take(ns, FLASK) Take(ns, SWORD) CloseBank() ns.LogWithdrawal(W.Link(JUNK), 1)
  W.SaleMail("Linen Cloth", 10, 900, 45, 20) Mail() W.bags[9] = { id = JUNK, qty = 3 } ns.AddMine(ns.OtherItems()[1])
  ns.SetHold(ns.MineID("50"), true) ns.SetHold("30", true) ns.PaintSlot(1, 5, ns.RESERVED)
  W.market[ORE], W.market[SWORD] = { { 100, true } }, { { 5000 } } Sell(ns, "10") Sell(ns, "20")
  return ns, ash, rowan
end

Test("a backup has all that's the guild's, and nothing of yours or another guild", function()
  local ns, ash = Busy() local text = ns.BackupText("Dawn Patrol")
  local all = Dump(ns.ReadBackup(text .. "\n")) assert(all:find("Copper Ore")) assert(all:find("Reserved"))
  for _, word in ipairs({ "Linen", "mine:", "Rowan", "Hat", "Night", "myclient", "mysecret" }) do
    assert(not all:find(word), word)
  end
  assert(not all:find("|sale|", 1, true), "a mail of your own sale")
  for _, bad in ipairs({ "", "hello", text:sub(1, 200), text:gsub("^.", "x"), "SweatyGuildAccountant:abcd" }) do
    Eq(ns.ReadBackup(bad), nil)
  end
  local newer = C_EncodingUtil.SerializeCBOR({ version = 99, books = {}, guild = "x" })
  Eq(ns.ReadBackup("SweatyGuildAccountant:" .. C_EncodingUtil.EncodeBase64(C_EncodingUtil.CompressString(newer))), nil)

  -- nothing changed? then putting it back changes nothing
  local guild, mine, rows = Guilds(ns, "Dawn Patrol"), Mine(ns), Dump(ns.db.journal)
  Eq(ns.NotInBackup(ns.ReadBackup(text)), 0) ns.PutBack(ns.ReadBackup(text))
  Eq(Guilds(ns, "Dawn Patrol"), guild) Eq(Mine(ns), mine) Eq(Dump(ns.db.journal), rows)
end)

Test("what you struck isn't in the guild's backup either, and stays when you put one back", function()
  local ns, ash = Busy() local OLD = "Dawn Patrol" local early = ns.BackupText(OLD)
  -- the flasks were never the guild's, and neither was the tooth you took by hand
  for _, r in ipairs(ns.db.journal) do if r.key == "30" or r.key == "40" then ns.Strike(r) end end
  Eq(#ns.Guild().struck, 1) local text, last = ns.BackupText(OLD), ns.Guild().nextLot
  local all = Dump(ns.ReadBackup(text)) assert(not all:find("Flask")) assert(not all:find("Withdrawn"))
  assert(ns.BackupText():len() > text:len()) assert(Dump(ns.ReadBackup(ns.BackupText())):find("Flask"))
  local function Put(t) ns.PutBack(ns.ReadBackup(t)) end
  local function Now() local db = CopyTable(ns.db) db.undo = nil return Dump(db) end
  local before = Now() Eq(ns.NotInBackup(ns.ReadBackup(text)), 0) Put(text) Eq(Now(), before)
  -- a flask of yours sells, and that stays too
  local flasks for slot, item in pairs(W.bags) do if item.id == FLASK then flasks = slot end end
  W.bags[flasks].qty = 6 C_AuctionHouse.PostCommodity({ slot = flasks }, 1, 5, 500) W.Advance(60)
  Eq(ns.db.auctions[3].ownGuild, OLD) W.SaleMail("Flask of Tests", 5, 2500, 125, ns.db.auctions[3].deposit) Mail()
  Eq(ns.Guild().struck[1].sold, 5) before = Now() Put(text) Eq(Now(), before) Eq(ns.Totals("personal").gross, 3400)
  -- from before you struck it, it's the guild's again and that sale isn't in there. undo makes it yours again
  Eq(ns.NotInBackup(ns.ReadBackup(early)), 1) Put(early) Eq(#ns.Guild().struck, 0) Eq(ns.InHand("30"), 5)
  Eq(ns.Guild().nextLot, last) for _, r in ipairs(ns.db.journal) do assert(not r.struck and not r.own) end
  Put(ns.db.undo[OLD].text) Eq(Now(), before)
end)

Test("an auction with yours and the guild's in it: a guild's backup leaves your part alone", function()
  Reset() local ash = Dawn() ash.bank = { { id = ORE, qty = 12 } } W.market[ORE] = { { 100, true } }
  local ns = Play(ash, {}) OpenBank() Take(ns, ORE) CloseBank() W.bags[1].qty = 20 PostOre(20, 100)
  local function Rows() local list = {}
    for _, r in ipairs(ns.db.journal) do list[#list + 1] = r.type .. r.side .. r.qty end return table.concat(list, " ") end
  local rows = "Takenguild12 Listedguild12 Listedpersonal8" Eq(Rows(), rows)
  local text = ns.BackupText("Dawn Patrol") ns.PutBack(ns.ReadBackup(text)) Eq(Rows(), rows)
  W.SaleMail("Copper Ore", 20, 2000, 100, ns.db.auctions[1].deposit) Mail()
  local sold = rows .. " Saleguild12 Salepersonal8" Eq(Rows(), sold)
  ns.PutBack(ns.ReadBackup(text)) Eq(Rows(), rows .. " Salepersonal8") Eq(Lot(ns, 1).hand, 12) Eq(#ns.db.auctions, 0)
  ns.PutBack(ns.ReadBackup(ns.db.undo["Dawn Patrol"].text)) Eq(Rows(), sold) Eq(Lot(ns, 1).sold, 12)
  -- all of it was the guild's back then, and 8 of them are yours by now
  ns = Play(ash, {}) W.bank = { { id = ORE, qty = 20 } } W.bags, W.owned = {}, {} OpenBank() Take(ns, ORE) CloseBank()
  PostOre(20, 100) Eq(Rows(), "Takenguild20 Listedguild20") text = ns.BackupText("Dawn Patrol")
  local a = ns.db.auctions[1] a.parts[1].qty, a.parts[1].left, a.guildQty = 12, 12, 12
  local listed = CopyTable(ns.db.journal[2]) listed.side, listed.guild, listed.lot, listed.qty = "personal", nil, nil, 8
  ns.db.journal[2].qty = 12 table.insert(ns.db.journal, 3, listed)
  ns.PutBack(ns.ReadBackup(text)) Eq(Rows(), "Takenguild20 Listedguild20")
end)

Test("undo a restore while auctions are up that the backup doesn't know", function()
  Reset() local ash = Dawn() ash.bank = { { id = ORE, qty = 12 } } W.market[ORE] = { { 100, true } }
  local ns = Play(ash, {}) OpenBank() Take(ns, ORE) CloseBank() local OLD, text = "Dawn Patrol", ns.BackupText("Dawn Patrol")
  local function Now() local db = CopyTable(ns.db) db.undo = nil return Dump(db) end
  W.bags[1].qty = 40 PostOre(10, 100) PostOre(6, 110) PostOre(5, 120) ns.Strike(ns.LotRow(OLD, Lot(ns, 1))) W.Advance(2)
  local before = Now() ns.PutBack(ns.ReadBackup(text)) Eq(Lot(ns, 1).hand, 12) Eq(#ns.Guild().struck, 0)
  Eq(#ns.db.auctions, 1, "that one is all yours") ns.PutBack(ns.ReadBackup(ns.db.undo[OLD].text)) Eq(Now(), before)
  -- or the auction house has told us about them by then
  ns.PutBack(ns.ReadBackup(text)) W.Advance(120) OpenAH() W.Fire("OWNED_AUCTIONS_UPDATED") W.Advance(10) CloseAH()
  Eq(#ns.db.auctions, 3) Eq(ns.InHand("10") + Lot(ns, 1).listed, 12)
  ns.PutBack(ns.ReadBackup(ns.db.undo[OLD].text)) Eq(#ns.db.auctions, 3) Eq(#ns.Guild().struck, 1)
  Eq(ns.Guild().struck[1].hand + ns.Guild().struck[1].listed, 12) Eq(#ns.Guild().lots, 0)
end)

Test("a backup of everything: every guild, your own things and the settings, and it all goes back", function()
  local ns, ash, rowan = Busy()
  local text = ns.BackupText() local all = Dump(ns.ReadBackup(text))
  for _, word in ipairs({ "Copper Ore", "Linen", "mine:", "Rowan", "Hat", "Night", "openOn" }) do
    assert(all:find(word), word)
  end
  for _, word in ipairs({ "myclient", "mysecret" }) do assert(not all:find(word), word) end
  local function Now() local db = CopyTable(ns.db) db.undoAll, db.undo, db.login = nil, nil, nil return Dump(db) end
  local before, login = Now(), ns.db.login

  -- a day later: sales, own ones too, a payment, another setting, one of the guilds gone
  W.owned = { W.owned[2] } W.SaleMail("Copper Ore", 20, 2000, 100, ns.db.auctions[1].deposit)
  W.SaleMail("Linen Cloth", 3, 300, 15, 5) W.Advance(60) Mail() ns.RecordPayment(100) ns.db.guilds["Night Shift"] = nil
  ns.DropMine("mine:40") ns.db.settings.undercut, ns.db.settings.minimap.minimapPos = 12, 90
  local after, settings, minimap = Now(), ns.db.settings, ns.db.settings.minimap assert(after ~= before)

  W.frames, W.texts = {}, {} W.OpenPage("Data") Under("Everything"):Click() Eq(Under("Undo restore"), nil)
  assert(Says("Ash, Rowan")) assert(Says("Dawn Patrol")) Eq(Under("It has a new name"), nil)
  Under("Restore everything"):Click() W.Paste(text)
  assert(W.popup.text:find("Everything goes back to how it was on .+: all guilds, your own items and sales"))
  assert(W.popup.text:find("Newer ledger rows that go away: 3", 1, true), W.popup.text)
  Eq(Now(), after, "not until you say so") W.Accept() Eq(Now(), before) Eq(ns.db.login, login)
  Eq(ns.db.settings, settings, "the settings menu has this one") Eq(ns.db.settings.minimap, minimap)
  Eq(settings.undercut, 0) assert(Says("Dawn Patrol, Night Shift")) assert(Under("Night Shift"))

  -- the mail is still there, so what sold since then gets booked again
  Mail() Eq(ns.OwedToGuild(), 1900) Eq(ns.Totals("personal").gross, 1200)
  Under("Undo restore"):Click() W.Accept() Eq(Now(), after)
  ns = Play(ash) assert(ns.db.undoAll) W.now = W.now + 15 * 86400 ns = Play(ash) Eq(ns.db.undoAll, nil)
  -- lost everything, or a new PC
  ns = Play(ash, {}) W.OpenPage("Data") Under("Restore / add guild data"):Click() W.Paste(text)
  assert(not W.popup.text:find("It's from")) W.Accept() Eq(Now(), before)
  ns = Play({ me = "Cleo", surname = "Reed", guild = "Dawn Patrol" }, {}) W.OpenPage("Data")
  Under("Restore / add guild data"):Click() W.Paste(text) assert(W.popup.text:find("It's from Ash Thornton, Rowan", 1, true))
end)

Test("debug data: everything but the keys, copying or reading it changes nothing, and it's no backup", function()
  local ns = Busy() SweatyGuildAccountantFeedStatus = { t = W.now, text = "Fetched a newer copy." }
  ns.db.settings.undercut = 7 Feed({ ["10"] = "90,30,5,60" }) W.Advance(5) local before = Dump(ns.db)
  SlashCmdList.SWEATYGUILDACCOUNTANT("debug") local text = W.popup.data Eq(Dump(ns.db), before) W.popup = nil
  local debug = ns.ReadDebug("here you go:\n" .. text .. "\n") local all = Dump(debug) Eq(Dump(debug.failed), "{}")
  for _, word in ipairs({ "Copper Ore", "Linen", "mine:", "Rowan", "Hat", "Night", "openOn", "1.60.1", "enUS",
    "Auctionator=312", "Fetched", "price=90" }) do assert(all:find(word), word) end
  for _, word in ipairs({ "myclient", "mysecret" }) do assert(not all:find(word) and not text:find(word), word) end
  for _, name in ipairs({ "guilds", "chars", "journal", "auctions", "settings" }) do
    Eq(Dump(debug.all[name]), Dump(ns.db[name]), name)
  end
  Eq(#debug.says, #ns.SellList()) assert(#debug.bags > 0) assert(debug.prices["10"].blizzard)
  Eq(text:find("Sweaty Guild Accountant 1.2.3, ", 1, true), 1) assert(text:find("Auctionator 312", 1, true))
  Eq(ns.ReadBackup(text), nil) Eq(ns.ReadDebug(ns.BackupText()), nil)
  for _, bad in ipairs({ "", "hello", text:sub(1, -200) }) do Eq(ns.ReadDebug(bad), nil) end

  -- somebody else opens it
  ns = Reset() W.frames, W.texts = {}, {} W.OpenPage("Debug") assert(Says("No errors lately.")) before = Dump(ns.db)
  Under("Read debug data"):Click() W.Paste("what I had for lunch")
  assert(W.prints[#W.prints]:find("not whole debug data"))
  Under("Read debug data"):Click() W.Paste(text) local shown = W.editbox.text Eq(Dump(ns.db), before) Eq(W.popup, nil)
  for _, words in ipairs({ "Character: Ash Thornton", "Dawn Patrol", "Night Shift", "undercut = 7\n", "Selling says:\n",
    "20 x Copper Ore for ", "Listed: 20 x Copper Ore", "own, Sale: 10 x Linen Cloth" }) do
    assert(shown:find(words, 1, true), words .. "\n" .. shown)
  end
  assert(not shown:find("Couldn't", 1, true) and not shown:find("add up", 1, true), shown)
  debug.all.guilds["Dawn Patrol"].lots[1].hand = 3 debug.all.auctions = "?" shown = ns.DebugReport(debug)
  assert(shown:find("Batch 1 doesn't add up: 20 x Copper Ore, 3 in hand, 20 listed", 1, true), shown)
  assert(shown:find("Open auctions:\nCouldn't read this", 1, true)) assert(shown:find("Last 100 ledger rows:\n.+Copper"))
  SweatyGuildAccountantFeed, SweatyGuildAccountantFeedStatus = nil, nil
end)

Test("debug data has our own errors, also from before a reload, and one broken part doesn't stop it", function()
  local ns = Reset() local function Ours(line) return "Interface/AddOns/SweatyGuildAccountant/" .. line end
  local function Listed()
    local list = {}
    for i, e in ipairs(ns.ReadDebug(ns.DebugText()).errors) do list[i] = e.message .. " " .. e.count end
    return table.concat(list, ", ")
  end
  W.Fire("PLAYER_LOGOUT") Eq(ns.db.errors, nil)
  local secret = setmetatable({}, { __concat = function() error("a secret value") end })
  ScriptErrorsFrame = { errorData = {
    { message = Ours("UI.lua:1: oh no"), stack = "[C]: ?", time = "12/30/26 10:00:00", count = 2 },
    { message = secret, stack = "", count = 1 },
    { message = "Interface/AddOns/Other/Other.lua:3: not ours", stack = "in Other.lua", count = 9 },
    { message = "bad argument", stack = "in " .. Ours("Bank.lua:5") .. (" "):rep(9000), locals = "mysecret", count = 1 },
  } }
  local errors = Ours("UI.lua:1: oh no") .. " 2, bad argument 1" Eq(Listed(), errors)
  W.frames, W.texts = {}, {} W.OpenPage("Debug") assert(Says("2 errors lately, they're in there."))
  local text = ns.DebugText() local debug = ns.ReadDebug(text) assert(not Dump(debug):find("mysecret"))
  local words = "2x, last 12/30/26 10:00:00, version 1.2.3%s" .. Ours("UI.lua:1: oh no%s")
  assert(text:find(words:format(" / ", " / 1x"), 1, true), text) assert(not text:find("\n"))
  assert(ns.DebugReport(debug):find(words:format("\n", "\n[C]: ?"), 1, true)) assert(#debug.errors[2].stack < 4000)
  -- the game forgets them, we don't. for two weeks, and not in a backup
  W.Fire("PLAYER_LOGOUT") ScriptErrorsFrame = { errorData = {} } ns = Load(ns.db) Eq(Listed(), errors)
  assert(not Dump(ns.ReadBackup(ns.BackupText())):find("oh no"))
  ScriptErrorsFrame.errorData = { { message = Ours("UI.lua:1: oh no"), stack = "", time = "later", count = 1 } }
  Eq(Listed(), "bad argument 1, " .. Ours("UI.lua:1: oh no") .. " 1")
  for i = 1, 20 do ScriptErrorsFrame.errorData[i] = { message = Ours("A.lua:" .. i), stack = "", count = 1 } end
  Eq(#ns.ReadDebug(ns.DebugText()).errors, 10) W.now = W.now + 15 * 86400 ScriptErrorsFrame = nil Eq(Listed(), "")
  -- BugGrabber has its own list
  BugGrabber = { GetSessionId = function() return 7 end, GetDB = function() return {
    { message = Ours("Old.lua:1"), stack = "", time = W.now - 20 * 86400, counter = 1, session = 5 },
    { message = Ours("Bank.lua:1"), stack = "", time = W.now - 86400, counter = 4, session = 6 },
    { message = Ours("Bank.lua:2"), stack = "", time = W.now - 60, counter = 1, session = 7 } } end }
  Eq(Listed(), Ours("Bank.lua:1") .. " 4, " .. Ours("Bank.lua:2") .. " 1") W.Fire("PLAYER_LOGOUT") Eq(ns.db.errors, nil)
  errors = ns.ReadDebug(ns.DebugText()).errors Eq(errors[1].version, nil) Eq(errors[2].version, "1.2.3") BugGrabber = nil

  ns.SellList = function() error("broken Selling") end W.bags[1] = { id = ORE, qty = 5 }
  debug = ns.ReadDebug(ns.DebugText()) assert(debug.failed.says:find("broken Selling")) Eq(debug.bags[1][2], 5)
  assert(ns.DebugReport(debug):find("Couldn't get says: ", 1, true)) assert(debug.all.settings)
end)

Test("restore a guild on the Data page, and undo that", function()
  local ns, ash = Busy() local text, OLD = ns.BackupText("Dawn Patrol"), "Dawn Patrol"
  local before = Guilds(ns, OLD) local ore, sword = ns.db.auctions[1], ns.db.auctions[2] W.Advance(600)
  -- a day later: one sold, one still up, a new one, one struck, some of your own, and a tab protected
  W.owned = { W.owned[2] } W.SaleMail("Copper Ore", 20, 2000, 100, ore.deposit) W.Advance(60) Mail()
  W.SaleMail("Linen Cloth", 3, 300, 15, 5) Mail() ns.ProtectTab(1, true) ns.RecordPayment(100) ns.SetHold("30", false)
  for _, r in ipairs(ns.db.journal) do if r.key == "30" then ns.Strike(r) end end Eq(ns.OwedToGuild(), 1800)
  local after, mine, sales = Guilds(ns, OLD), Mine(ns), ns.Totals("personal").gross

  W.frames, W.texts = {}, {} W.OpenPage("Data") Eq(Under("Undo restore"), nil)
  Under("Restore / add guild data"):Click() W.Paste("what I had for lunch") Eq(W.popup, nil)
  assert(W.prints[#W.prints]:find("not a whole backup")) Eq(Guilds(ns, OLD), after)
  Under("Restore / add guild data"):Click() W.Paste(text)
  assert(W.popup.text:find("Dawn Patrol goes back to how it was on", 1, true))
  assert(W.popup.text:find("Newer ledger rows that go away: 2", 1, true), W.popup.text)
  Eq(Guilds(ns, OLD), after, "not until you say so") W.Accept()
  Eq(ns.OwedToGuild(), 0) Eq(ns.KnownTabs()[1].protected, false) Eq(ns.OnHold("30"), true) Eq(#ns.Guild().struck, 0)
  -- the ore sold, but that's gone from the books, so it's something to sell again
  Eq(Lot(ns, 1).hand, 20) Eq(Lot(ns, 1).listed, 0) Eq(Lot(ns, 3).listed, 1) Eq(#ns.db.auctions, 1)
  Eq(ns.db.auctions[1].id, sword.id) Eq(Mine(ns), mine) Mail() Eq(ns.OwedToGuild(), 0)
  local last = 0 for _, r in ipairs(ns.db.journal) do assert(r.t > last - 1, "oldest first") last = r.t end

  Under("Undo restore"):Click() W.Accept() Eq(ns.OwedToGuild(), 1800) Eq(Guilds(ns, OLD), after) Eq(Mine(ns), mine)
  Under("Undo restore"):Click() W.Accept() Eq(ns.OwedToGuild(), 0) -- and back again
  ns = Play(ash) assert(ns.db.undo[OLD]) W.now = W.now + 15 * 86400 ns = Play(ash) Eq(ns.db.undo[OLD], nil)
end)

Test("lost everything? then a backup brings the guild back, and mail that's booked stays booked once", function()
  local ns, ash = Busy() W.owned = { W.owned[2] }
  W.SaleMail("Copper Ore", 20, 2000, 100, ns.db.auctions[1].deposit) Mail() Eq(ns.OwedToGuild(), 1900)
  local text, before = ns.BackupText("Dawn Patrol"), Guilds(ns, "Dawn Patrol")
  ns = Play(ash, {}) Eq(ns.OwedToGuild(), 0) local backup = ns.ReadBackup(text) Eq(ns.BackupFrom(backup), nil)
  ns.PutBack(backup) Eq(Guilds(ns, "Dawn Patrol"), before) Mail() Eq(ns.OwedToGuild(), 1900)
  ns = Play(ash) Eq(Guilds(ns, "Dawn Patrol"), before) Eq(ns.InHand("30"), 5) Eq(#ns.Guild().lots, 3)
end)

Test("a backup knows the mail of every guild sale and what came back, so a new install books none of it again", function()
  local ns = Reset()
  W.bags = { { id = ORE, qty = 20 }, { id = SWORD, qty = 1 }, { id = SWORD, qty = 1 } }
  ns.TagFromBags(W.Link(ORE), 10) ns.TagFromBags(W.Link(ORE), 10) ns.TagFromBags(W.Link(SWORD))
  PostOre(20, 100)
  C_AuctionHouse.PostItem({ slot = 2 }, 1, 1, nil, 9000) W.Advance(60)
  C_AuctionHouse.PostItem({ slot = 3 }, 1, 1, nil, 9500) W.Advance(1)
  -- one mail for two batches of ore, and the first sword ran out, with its deposit
  W.SaleMail("Copper Ore", 20, 2000, 100, ns.db.auctions[1].deposit) Mail() Eq(#ns.db.journal, 8)
  W.Advance(2 * 3600) W.BackMail("expired", "Sword of Testing", 1) Mail()
  Eq(ns.OwedToGuild(), 1850) Eq(#ns.db.auctions, 1) Eq(ns.InHand("20"), 1)
  local backup = ns.ReadBackup(ns.BackupText(ns.GuildKey())) Eq(#backup.seenMail, 2)
  ns = Load({}) W.Fire("PLAYER_LOGIN") W.Fire("BAG_UPDATE_DELAYED") W.Advance(2)
  ns.PutBack(backup) Mail() Mail()
  Eq(ns.OwedToGuild(), 1850) Eq(#ns.db.auctions, 1) Eq(ns.InHand("20"), 1) Eq(ns.Totals("personal").gross, 0)
end)

Test("somebody else takes over the books", function()
  local ns = Busy() ns.RecordPayment(-50) local text = ns.BackupText("Dawn Patrol")
  local cleo = { me = "Cleo", surname = "Reed", guild = "Dawn Patrol", bank = { { id = SWORD, qty = 1 } } }
  ns = Play(cleo, {}) W.SaleMail("Silk Cloth", 4, 400, 20, 5) Mail() ns.ProtectTab(1, true)
  local mine = Dump(ns.db.chars)
  W.frames, W.texts = {}, {} W.OpenPage("Data") Under("Restore / add guild data"):Click() W.Paste(text)
  assert(W.popup.text:find("Take over the books of Dawn Patrol, as of", 1, true))
  assert(W.popup.text:find("from Ash Thornton?", 1, true)) W.Accept()
  Eq(ns.OwedToGuild(), 50) Eq(#ns.Guild().lots, 3) Eq(ns.Totals("personal").gross, 400) Eq(ns.KnownTabs()[1].protected, false)
  Eq(#ns.db.auctions, 0, "the other one gets that mail") Eq(Lot(ns, 1).hand, 20) Eq(Lot(ns, 3).hand, 1)
  Eq(ns.db.chars.Ash, nil) assert(Says("Cleo")) assert(Says("26 to sell, 0 listed"))
  for _, page in ipairs({ "bank", "sell", "ledger", "report", "sort", "mybank" }) do ns.ShowTab(page) W.Advance(1) end
  -- the items came by mail, and now they're Cleo's to sell
  W.bags[1] = { id = ORE, qty = 20 } W.Fire("BAG_UPDATE_DELAYED") W.market[ORE] = { { 100, true } } Sell(ns, "10")
  W.SaleMail("Copper Ore", 20, 2000, 100, ns.db.auctions[1].deposit) Mail() Eq(ns.OwedToGuild(), 1950)
  Eq(ns.db.journal[#ns.db.journal].char, "Cleo") Eq(ns.db.journal[#ns.db.journal].donor, Lot(ns, 1).donor)
  assert(ns.DiscordReport("all"):find("Dawn Patrol")) assert(#ns.BuildExport() > 10)

  -- somebody without a guild can have a look too
  ns = Play({ me = "Dot", surname = "Hill", guild = false }, {}) W.frames, W.texts = {}, {} W.OpenPage("Data")
  assert(Says("None yet")) Under("Restore / add guild data"):Click() W.Paste(text) W.Accept()
  Eq(ns.OwedToGuild("Dawn Patrol"), 50) assert(Says("RP PvP"))
end)

Test("the settings are in the game's look, also with DaylightUI's window open", function()
  for _, first in ipairs({ "window", "settings" }) do
    local made = FakeDaylight() local ns = Busy() local text = ns.BackupText("Dawn Patrol")
    ns.db.guilds["Moon Crew"] = CopyTable(ns.db.guilds["Dawn Patrol"]) ns.db.guilds["Moon Crew"].lots = {}
    W.frames, W.texts = {}, {}
    ns = Load(ns.db) local tabs = made.Tab
    if first == "settings" then W.OpenPage("Data") W.OpenPage("Blizzard auction data") end
    Eq(made.Tab, tabs, "no window yet") ns.ShowTab("ledger") assert(made.Tab > tabs)
    local n = { made.Button, made.Chip, made.Switch, made.Text, made.Input }
    W.OpenPage("Data") W.OpenPage("Blizzard auction data") W.OpenPage("Data") W.OpenPage("Debug")
    local boxes = {}
    for _, f in ipairs(W.frames) do if f.template == "UICheckButtonTemplate" then boxes[#boxes + 1] = f end end
    table.remove(boxes, 1) Eq(#boxes, 9, "8 tabs and the backup, after the one for lost deposits")
    Eq(boxes[1].checked, false) Eq(boxes[9].checked, true)
    boxes[1].checked = true boxes[1]:Click() Eq(ns.KnownTabs("Dawn Patrol")[1].protected, true)
    Eq(ns.KnownTabs("Moon Crew")[1].protected, false)
    Under("Moon Crew"):Click() Eq(boxes[1].checked, false) assert(Says("0 to sell, 0 listed"))
    Eq(Under("Moon Crew").enabled, false, "picked") Eq(Under("Dawn Patrol").enabled, true)
    Under("Dawn Patrol"):Click() Eq(boxes[1].checked, true)
    Under("Restore / add guild data"):Click() W.Paste(text) W.Accept() Eq(boxes[1].checked, false, "put back")
    Under("Undo restore"):Click() W.Accept() Eq(boxes[1].checked, true)
    for i, kind in ipairs({ "Button", "Chip", "Switch", "Text", "Input" }) do Eq(made[kind], n[i], kind) end
    DaylightUI = nil
  end
end)

Test("an auction that comes back is with the character that listed it", function()
  Reset() local main, alt = Dawn(), { me = "Bea", surname = "Thornton", guild = "Dawn Patrol" }
  main.bank = { { id = ORE, qty = 20 } } W.market[ORE] = { { 100, true } }
  local ns = Play(main, {}) OpenBank() Take(ns, ORE) CloseBank() Sell(ns, "10") main.bags[1] = nil
  W.now = W.now + 2 * 86400 W.owned[1] = nil
  -- the alt can't know, and doesn't book anything
  ns = Play(alt) OpenAH() W.Advance(120) W.Fire("OWNED_AUCTIONS_UPDATED") W.Advance(10) CloseAH() Mail()
  Eq(#ns.db.auctions, 1) Eq(Lot(ns, 1).hand, 0)
  ns = Play(main) W.BackMail("expired", "Copper Ore", 20) Mail() Eq(#ns.db.auctions, 0) Eq(Lot(ns, 1).hand, 20)
  Eq(ns.InHand("10"), 20) Eq(ns.Totals("guild").fees, 200)
  ns = Play(alt) Eq(ns.InHand("10"), 0, "still in the main's mail") Eq(ns.OwedToGuild(), -200)
  ns = Play(main) main.inbox[1] = nil main.bags[4] = { id = ORE, qty = 20 } W.Fire("BAG_UPDATE_DELAYED") Mail()
  Eq(ns.InHand("10"), 20) ns = Play(alt) Eq(ns.InHand("10"), 0)
  -- one the alt put up without us seeing it is the alt's own, not the main's
  W.owned[1] = { auctionID = 900, itemKey = { itemID = ORE }, itemLink = W.Link(ORE), status = 0, quantity = 7,
    buyoutAmount = 100, timeLeftSeconds = 80000 }
  OpenAH() W.Advance(20) CloseAH() Eq(ns.db.auctions[1].qty, 7) Eq(ns.db.auctions[1].guild, nil) Eq(Lot(ns, 1).hand, 20)
end)

Test("profit: after the cut and the deposits an item lost, once something lost one", function()
  for _, daylight in ipairs({ false, true }) do
    if daylight then FakeDaylight() end
    W.frames, W.texts = {}, {}
    Auctionator = { API = { v1 = { GetAuctionAgeByItemLink = function() return 0 end,
      GetAuctionPriceByItemLink = function(_, link) return link:find("item:10:") and 100 or 3000 end } } }
    local ns = Tagged({ ORE, 20 }, { SWORD, 1 }) W.market = { [ORE] = { { 100 } }, [SWORD] = { { 3000 } } }
    local function Cell(name) return Plain(InCell(RowOf(name), SELL.Profit)) end
    local function Title()
      for _, f in ipairs(W.frames) do
        if f.label and f.label:GetText() == "Profit" and Visible(f) and Visible(f.label) then return f end
      end
    end
    OpenAH() ns.StartSale("10") W.Advance(1) ns.PostSale() W.Advance(1) ns.StartSale("20") W.Advance(1) ns.PostSale()
    W.Advance(1) ns.ShowTab("sell") Pick("Listed") Eq(Title(), nil, "nothing lost") Eq(Cell("Copper Ore"), "")
    local ore, sword = ns.db.auctions[1], ns.db.auctions[2] local unit = ore.unit
    -- half of the ore sells, the rest expires with half of the deposit. the sword gets cancelled
    W.SaleMail("Copper Ore", 10, unit * 10, unit / 2, 100) Mail() W.Advance(25 * 3600)
    W.owned = {} W.BackMail("expired", "Copper Ore", 10) Mail()
    W.BackMail("cancelled", W.items[SWORD][1], 1) Mail() Eq(Lot(ns, 1).fees, 100) Eq(Lot(ns, 2).fees, 50)
    W.bags = { { id = ORE, qty = 10 }, { id = SWORD, qty = 1 } } W.Fire("BAG_UPDATE_DELAYED")
    W.Advance(1) Pick("To sell") assert(Title())
    local rows = ns.SellList() Eq(rows[1].fees, 100) Eq(rows[2].fees, 50)
    for _, r in ipairs(rows) do if r.stage == "booked" then Eq(r.fees, 0, "sold before that was lost") end end
    local item = RowOf("Copper Ore").item Eq(item.profit, item.total - 100)
    Eq(Cell("Copper Ore"), Plain(ns.Coins(item.profit)))
    Eq(item.advice, "Auction it", "what's lost doesn't count for what to do next")
    Pick("Sold") Eq(Title(), nil) Pick("To sell")
    local tip = TipOf(RowOf("Copper Ore")) assert(tip:find("Deposits lost so far=1s", 1, true))
    assert(Plain(tip):find("Profit after those=" .. Cell("Copper Ore"), 1, true), tip)
    Title().scripts.OnEnter(Title()) Title():Click() assert(RowOf("Copper Ore"))

    -- a part of it goes up again: the loss goes along with the units, and it's never there twice
    CloseAH() OpenAH() ns.StartSale("10") W.Advance(1) ns.EditSale("qty", 4) ns.PostSale() W.Advance(1)
    local function Fees() local n = 0 for _, r in ipairs(ns.SellList()) do n = n + r.fees end return n end
    Eq(ns.SellList()[1].fees, 60) Eq(ns.SellList()[3].fees, 40) Eq(Fees(), 150)
    W.SaleMail("Copper Ore", 4, ns.db.auctions[1].unit * 4, 0, ns.db.auctions[1].deposit) Mail() Eq(Fees(), 150)
    local sold = ns.SellList()[3] Eq(sold.stage, "booked") Eq(sold.fees, 40)
    Pick("Sold") Eq(RowOf("Copper Ore").item.profit, RowOf("Copper Ore").item.total - RowOf("Copper Ore").item.fees)
    local net = 0 for _, r in ipairs(ns.SellList()) do if r.stage == "booked" then net = net + r.total - r.fees end end
    Eq(net, ns.OwedToGuild() + 60 + 50, "the rest is on what's still to sell")

    -- the sword costs more in deposits than it's worth: in red, below zero
    W.takeFromBags = nil C_AuctionHouse.PostItem({ slot = 2 }, 2, 1, nil, 40) W.Advance(1) Pick("Listed")
    local cell = InCell(RowOf(W.items[SWORD][1]), SELL.Profit)
    Eq(RowOf(W.items[SWORD][1]).item.profit, 38 - 50)
    assert(cell:find("^|cffff6666%-12|A:coin%-copper"), cell) CloseAH() DaylightUI = nil
  end
  Auctionator = W.auctionator
end)

Test("profit: your own items lose deposits too, and that's never the guild's", function()
  local ns = Tagged({ ORE, 20 }) W.bags[2] = { id = ORE, qty = 10 } W.market[ORE] = { { 100 } }
  local function Mine() for _, r in ipairs(ns.SellList()) do if r.mine then return r end end end
  ns.AddMine(ns.OtherItems()[1]) Eq(Mine().fees, 0) OpenAH() ns.StartSale("mine:10") W.Advance(1)
  W.takeFromBags = nil ns.PostSale() W.bags[2] = nil W.Advance(25 * 3600) W.owned = {}
  local deposit = ns.db.auctions[1].deposit
  W.BackMail("expired", "Copper Ore", 10) Mail() W.bags[2] = { id = ORE, qty = 10 }
  Eq(Mine().fees, deposit) Eq(ns.SellList()[1].fees, 0) Eq(ns.OwedToGuild(), 0)
  ns.StartSale("mine:10") W.Advance(1) ns.EditSale("qty", 4) ns.PostSale() W.bags[2].qty = 6 W.Advance(1)
  local a = ns.db.auctions[1] W.SaleMail("Copper Ore", 4, a.unit * 4, 0, a.deposit) Mail()
  Eq(Mine().qty, 6) Eq(Mine().fees, deposit * 0.6) Eq(ns.OwedToGuild(), 0) Eq(ns.Totals("personal").fees, deposit)
end)

Test("lost deposits: the guild pays, unless you say you do", function()
  local ns = Tagged({ SWORD, 1 })
  local function Lose(why)
    C_AuctionHouse.PostItem({ slot = 1 }, 2, 1, nil, 10000)
    W.Advance(why == "expired" and 25 * 3600 or 60) W.BackMail(why, W.items[SWORD][1], 1) Mail()
  end
  Lose("cancelled") Eq(ns.OwedToGuild(), -50) Eq(ns.SellList()[1].fees, 50) Eq(ns.Guild().coverDeposits, nil, "off")
  W.frames, W.texts = {}, {} W.OpenPage("Data") assert(Says("I pay them myself")) local box
  for _, f in ipairs(W.frames) do if f.template == "UICheckButtonTemplate" then box = f break end end
  Eq(box.checked, false) local before = Dump(ns.db.journal)
  box.checked = true box:Click() Eq(ns.Guild().coverDeposits, true)
  Eq(Dump(ns.db.journal), before, "only counts from now on") Eq(ns.OwedToGuild(), -50)

  Lose("expired") Lose("cancelled") Eq(ns.OwedToGuild(), -50) Eq(Lot(ns, 1).fees, 50) Eq(ns.SellList()[1].fees, 50)
  Eq(Lot(ns, 1).hand, 1) Eq(Lot(ns, 1).tries, 3) local me = ns.Totals("personal") Eq(me.fees, 100) Eq(me.net, -100)
  local r = ns.db.journal[#ns.db.journal] Eq(r.side, "personal") Eq(r.covered, true) Eq(r.donor, nil) Eq(r.lot, nil)
  W.frames, W.texts = {}, {} ns.RedrawWindow() ns.ShowTab("ledger") Pick("My own") Pick("Lost deposits 2")
  assert(TipOf(RowOf(W.items[SWORD][1])):find("The guild's item. You pay for its lost deposits.", 1, true))
  Pick("The guild's") Pick("Lost deposits 1") ns.ShowTab("ledger")

  -- not a guild item after all, and then it is: what you paid stays yours
  local first = ns.db.journal[1] ns.Strike(first) Lose("expired") ns.Restore(first)
  Eq(ns.OwedToGuild(), -50) Eq(ns.Totals("personal").fees, 150) Eq(Lot(ns, 1).fees, 50)
  -- it sells: the guild gets all of it, minus the cut and the one from before
  C_AuctionHouse.PostItem({ slot = 1 }, 2, 1, nil, 10000) W.Advance(60)
  W.SaleMail(W.items[SWORD][1], 1, 10000, 500, 50) Mail() Eq(ns.OwedToGuild(), 9500 - 50)

  -- off again. and your choice stays yours when you take over somebody else's books, but comes back with your own
  local text = ns.BackupText(ns.GuildKey()) W.OpenPage("Data") Eq(box.checked, true) box.checked = false box:Click()
  Eq(ns.Guild().coverDeposits, nil) ns.PutBack(ns.ReadBackup(text)) Eq(ns.Guild().coverDeposits, true)
  local guild = ns.GuildKey() ns = Play({ me = "Cleo", surname = "Reed", guild = guild }, {})
  ns.PutBack(ns.ReadBackup(text)) Eq(ns.OwedToGuild(), 9450) Eq(ns.Guild().coverDeposits, nil)
end)

Test("sell everything you take out: switch it whenever you like, the books follow what was on when you took it", function()
  for flip = 0, 4 do
    for _, on in ipairs({ true, false }) do
      W.frames, W.texts = {}, {}
      local ns = Reset() ns.Guild().autoTag = on
      W.bank = { { id = SWORD, qty = 1 }, { id = FLASK, qty = 1 } }
      W.log = { { "deposit", "Hrothgar", W.Link(SWORD), 1, nil, nil, 0, 0, 1, 0 } }
      local function Flip(stage)
        if stage ~= flip then return end
        ns.ShowTab("bank")
        for _, f in ipairs(W.frames) do
          if f.checked ~= nil and f.scripts.OnClick and Visible(f) then f.checked = not on f.scripts.OnClick(f) end
        end
        Eq(ns.Guild().autoTag, not on) ns = Load(ns.db) W.Advance(1)
      end
      OpenBank() W.Fire("GUILDBANKLOG_UPDATE") AutoStoreGuildBankItem(1, 1) W.Advance(5) CloseBank() Flip(1)
      C_AuctionHouse.PostItem({ slot = 1 }, 2, 1, nil, 10000) W.Advance(1) Flip(2)
      W.Advance(25 * 3600) W.BackMail("expired", "Sword of Testing", 1) Flip(3) Mail()
      C_AuctionHouse.PostItem({ slot = 1 }, 2, 1, nil, 9000) W.Advance(3600) Flip(4)
      W.SaleMail("Sword of Testing", 1, 9000, 450, 50) Mail()
      local yours = ns.Totals("personal")
      Eq(ns.OwedToGuild(), on and 8500 or 0) Eq(yours.net, on and 0 or 8500) Eq(yours.fees, on and 0 or 50)
      if on then Eq(Lot(ns, 1).sold, 1) Eq(ns.db.journal[#ns.db.journal].donor, "Hrothgar")
      else Eq(#ns.Guild().lots, 0) Eq(ns.db.journal[1].type, "Withdrawn") end
    end
  end
end)

local function Move(ns, tab, slot) AutoStoreGuildBankItem(tab, slot) W.Advance(5) return ns.InHand("10") end
local function ByHand(ns) local w = (ns.Guild().withdrawn[ns.Me()] or {})["10"] return w and w.qty or 0 end

Test("some to sell and some not: what you took last goes back first", function()
  local ns = Reset() W.bank = { { id = ORE, qty = 5 }, { id = ORE, qty = 6 }, { id = FLASK, qty = 1 } } OpenBank()
  Eq(Move(ns, 1, 1), 5) ns.Guild().autoTag = false Eq(Move(ns, 1, 2), 5) Eq(ByHand(ns), 6)
  W.Deposit(2) W.Advance(5) Eq(ns.InHand("10"), 5) Eq(ByHand(ns), 0)
  ns = Reset() W.bank = { { id = ORE, qty = 6 }, { id = ORE, qty = 5 }, { id = FLASK, qty = 1 } } OpenBank()
  ns.Guild().autoTag = false Move(ns, 1, 1) ns.Guild().autoTag = true Eq(Move(ns, 1, 2), 5)
  W.Deposit(2) W.Advance(5) Eq(ns.InHand("10"), 0) Eq(ByHand(ns), 6)
  W.Deposit(1) W.Advance(5) Eq(ByHand(ns), 0)
  -- the guild keeps what's in the reserve tab, so what goes in there came from there
  ns = Reset() W.reserve, W.bank = { { id = ORE, qty = 5 } }, { { id = ORE, qty = 7 }, { id = FLASK, qty = 1 } }
  OpenBank() Move(ns, 2, 1) Eq(Move(ns, 1, 1), 7) Eq(ByHand(ns), 5)
  W.reserve[1], W.bags[1] = W.bags[1], nil W.Fire("BAG_UPDATE_DELAYED") W.Fire("GUILDBANKBAGSLOTS_CHANGED") W.Advance(5)
  Eq(ns.InHand("10"), 7) Eq(ByHand(ns), 0)
end)

Test("the reserve tab isn't for sale, also when your bags are slow or you grab something else too", function()
  local ns = Reset() W.reserve, W.bank = { { id = ORE, qty = 5 }, { id = ORE, qty = 5 } }, {} OpenBank()
  local one, two = W.reserve[1], W.reserve[2]
  W.reserve[1], W.reserve[2], W.bags[1] = nil, nil, one W.Fire("GUILDBANKBAGSLOTS_CHANGED") W.Advance(0.5)
  W.bags[2] = two W.Fire("BAG_UPDATE_DELAYED") W.Advance(5)
  Eq(#ns.Guild().lots, 0) Eq(ByHand(ns), 10)
  ns = Reset() W.reserve, W.bank = { { id = ORE, qty = 5 } }, { { id = ORE, qty = 7 } } OpenBank()
  ns.TakeToSell({ key = "10", link = W.Link(ORE) }) AutoStoreGuildBankItem(2, 1) W.Advance(8)
  Eq(ns.InHand("10"), 7) Eq(ByHand(ns), 5)
end)

Test("quick hands: moved before the tabs have loaded, or right before you close the bank", function()
  local function Visit() W.Fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 10) W.Advance(0.6) end
  for _, stay in ipairs({ true, false }) do
    local ns = Reset() W.bags = { { id = ORE, qty = 3 } }
    W.reserve = { { id = ORE, qty = 4 }, { id = FLASK, qty = 1 } }
    W.bank = { { id = ORE, qty = 7 }, { id = FLASK, qty = 1 } }
    Visit() AutoStoreGuildBankItem(1, 1) if stay then W.Advance(9) end CloseBank() W.Advance(9)
    Eq(ns.InHand("10"), 7) Eq(ns.BagList()[1].qty, 3, "your own") Eq(#ns.db.journal, 1)
    Visit() C_Container.UseContainerItem(0, 2) W.Deposit(2) if stay then W.Advance(9) end CloseBank() W.Advance(9)
    Eq(ns.InHand("10"), 0) Eq(ns.db.journal[2].type, "Returned") Eq(#ns.db.journal, 2)
    Visit() AutoStoreGuildBankItem(2, 1) if stay then W.Advance(9) end CloseBank() W.Advance(9)
    Eq(ns.InHand("10"), 0, "from the reserve") Eq(ByHand(ns), 4) Eq(#ns.db.journal, 3)
  end
  -- something of your own that happens to come in then isn't the guild's
  local ns = Reset() W.bank = { { id = ORE, qty = 7 } } Visit()
  W.bags[1] = { id = ORE, qty = 2 } W.Fire("BAG_UPDATE_DELAYED") W.Advance(9) Eq(#ns.db.journal, 0)
  CloseBank() W.bags[1].qty = 4 W.Fire("BAG_UPDATE_DELAYED") W.Advance(9) Eq(#ns.db.journal, 0)
  -- the bank closes before your bags know
  ns = Reset() W.bank = { { id = ORE, qty = 7 }, { id = FLASK, qty = 1 } } OpenBank()
  local ore = W.bank[1] W.bank[1] = nil W.Fire("GUILDBANKBAGSLOTS_CHANGED") W.Fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 10)
  W.Advance(0.5) W.bags[1] = ore W.Fire("BAG_UPDATE_DELAYED") W.Advance(9) Eq(ns.InHand("10"), 7)
end)

Test("untracked and back in the bank: the next one you find is your own", function()
  local ns = Reset() W.bank = { { id = ORE, qty = 7 }, { id = FLASK, qty = 1 } } OpenBank() Move(ns, 1, 1)
  ns.Untag("10", 7) Eq(ns.BagList()[1].guilds, true) W.Deposit(1) W.Advance(5) Eq(ns.db.journal[3].type, "Put back")
  W.bags[1] = { id = ORE, qty = 2 } W.Fire("BAG_UPDATE_DELAYED") W.Advance(9) Eq(ns.BagList()[1].guilds, nil)
  W.Deposit(1) W.Advance(5) Eq(#ns.db.journal, 3, "that one never was the guild's") Eq(ns.OwedToGuild(), 0)
end)

Test("vendored at the right price, also when the item was still loading as you took it", function()
  local ns = Reset() W.bank = { { id = SWORD, qty = 1 } } OpenBank()
  W.items[SWORD][5] = nil AutoStoreGuildBankItem(1, 1) W.Advance(5) CloseBank() W.items[SWORD][5] = 1000
  Eq(Lot(ns, 1).vendor, 0) W.Fire("MERCHANT_SHOW") C_Container.UseContainerItem(0, 1) W.Advance(6)
  Eq(ns.OwedToGuild(), 1000) BuybackItem(1) W.Advance(6) Eq(ns.OwedToGuild(), 0) Eq(ns.InHand("20"), 1)
end)

-- the materials that enchanters use, with their vendor price. they load like any other item
local MATERIALS = {
  [10940] = "Strange Dust", [11083] = "Soul Dust", [11137] = "Vision Dust", [11176] = "Dream Dust",
  [16204] = "Illusion Dust", [10938] = "Lesser Magic Essence", [10939] = "Greater Magic Essence",
  [10998] = "Lesser Astral Essence", [11082] = "Greater Astral Essence", [11134] = "Lesser Mystic Essence",
  [11135] = "Greater Mystic Essence", [11174] = "Lesser Nether Essence", [11175] = "Greater Nether Essence",
  [16202] = "Lesser Eternal Essence", [16203] = "Greater Eternal Essence", [10978] = "Small Glimmering Shard",
  [11084] = "Large Glimmering Shard", [11138] = "Small Glowing Shard", [11139] = "Large Glowing Shard",
  [11177] = "Small Radiant Shard", [11178] = "Large Radiant Shard", [14343] = "Small Brilliant Shard",
  [14344] = "Large Brilliant Shard", [20725] = "Nexus Crystal",
}
local function WithMaterials(fn)
  return function()
    for id, name in pairs(MATERIALS) do W.items[id] = { name, 2, 0, 20, 0, 7, 12 } end
    local ok, err = xpcall(fn, debug.traceback)
    for id in pairs(MATERIALS) do W.items[id] = nil end
    if not ok then error(err, 0) end
  end
end

Test("disenchanting: what an item gives, by level, rarity and kind", WithMaterials(function()
  local ns, WEAPON, ARMOR = Reset(), 2, 4
  local function Get(quality, level, class, slot, id)
    W.items[id or 21] = { "Test Thing", quality, 0, 1, 100, class or ARMOR, 1, level, slot or "INVTYPE_CHEST" }
    local mats, says, sum = ns.Materials(W.Link(id or 21)), {}, 0 W.items[id or 21] = nil
    if not mats then return nil end
    for i, mat in ipairs(mats) do
      sum = sum + mat.chance
      says[i] = ("%d%% %d-%d %s"):format(mat.chance * 100 + 0.5, mat.least, mat.most, ns.ItemName(mat.link))
    end
    assert(math.abs(sum - 1) < 1e-9, sum)
    return table.concat(says, ", ")
  end
  Eq(Get(2, 5), "80% 1-2 Strange Dust, 20% 1-2 Lesser Magic Essence") Eq(Get(2, 15), Get(2, 5))
  Eq(Get(2, 15, WEAPON), "80% 1-2 Lesser Magic Essence, 20% 1-2 Strange Dust")
  Eq(Get(2, 16), "75% 2-3 Strange Dust, 20% 1-2 Greater Magic Essence, 5% 1-1 Small Glimmering Shard")
  Eq(Get(2, 25), "75% 4-6 Strange Dust, 15% 1-2 Lesser Astral Essence, 10% 1-1 Small Glimmering Shard")
  Eq(Get(2, 26), "75% 1-2 Soul Dust, 20% 1-2 Greater Astral Essence, 5% 1-1 Large Glimmering Shard")
  Eq(Get(2, 35), "75% 2-5 Soul Dust, 20% 1-2 Lesser Mystic Essence, 5% 1-1 Small Glowing Shard")
  Eq(Get(2, 40), "75% 1-2 Vision Dust, 20% 1-2 Greater Mystic Essence, 5% 1-1 Large Glowing Shard")
  Eq(Get(2, 45), "75% 2-5 Vision Dust, 20% 1-2 Lesser Nether Essence, 5% 1-1 Small Radiant Shard")
  Eq(Get(2, 50), "75% 1-2 Dream Dust, 20% 1-2 Greater Nether Essence, 5% 1-1 Large Radiant Shard")
  Eq(Get(2, 55), "75% 2-5 Dream Dust, 20% 1-2 Lesser Eternal Essence, 5% 1-1 Small Brilliant Shard")
  Eq(Get(2, 60), "75% 1-2 Illusion Dust, 20% 1-2 Greater Eternal Essence, 5% 1-1 Large Brilliant Shard")
  Eq(Get(2, 61), "75% 2-5 Illusion Dust, 20% 2-3 Greater Eternal Essence, 5% 1-1 Large Brilliant Shard")
  -- Forever's own: no astral essence from weapons
  Eq(Get(2, 21, WEAPON), "75% 1-2 Greater Magic Essence, 15% 4-6 Strange Dust, 10% 1-1 Small Glimmering Shard")
  Eq(Get(2, 30, WEAPON), "75% 1-2 Greater Magic Essence, 20% 1-2 Soul Dust, 5% 1-1 Large Glimmering Shard")
  Eq(Get(2, 31, WEAPON), "75% 1-2 Lesser Mystic Essence, 20% 2-5 Soul Dust, 5% 1-1 Small Glowing Shard")
  Eq(Get(2, 51, WEAPON), "75% 1-2 Lesser Eternal Essence, 22% 2-5 Dream Dust, 3% 1-1 Small Brilliant Shard")
  -- blue and purple: always a shard or a crystal. nobody knows about the low blues
  Eq(Get(3, 20), nil) Eq(Get(3, 21), "100% 1-1 Small Glimmering Shard") Eq(Get(3, 60), "100% 1-1 Large Brilliant Shard")
  Eq(Get(4, 39), nil) Eq(Get(4, 45), "100% 2-4 Small Radiant Shard") Eq(Get(4, 56), "100% 1-1 Nexus Crystal")
  -- what you can't disenchant
  Eq(Get(1, 30), nil) Eq(Get(5, 60), nil) Eq(Get(2, 4), nil) Eq(Get(2, 30, 7), nil, "cloth")
  Eq(Get(2, 30, ARMOR, "INVTYPE_BODY"), nil, "a shirt") Eq(Get(2, 30, ARMOR, "INVTYPE_TABARD"), nil)
  Eq(Get(2, 30, WEAPON, "INVTYPE_RANGEDRIGHT", 11289), nil, "a crafted wand")
  -- not before all of them have loaded, and not when it's off
  W.items[10978].loading = true Eq(Get(2, 16), nil) W.items[10978].loading = nil assert(Get(2, 16))
  ns.db.settings.disenchant = false Eq(Get(2, 16), nil)
end))

-- greens and their level, what's up on the auction house, and what to do with them
local GREENS = {
  [21] = { "Cheap Tunic", 30, 4, 2000, "DE + Sell" },
  [22] = { "Nice Tunic", 30, 4, 90000, "Auction it" },
  [23] = { "Lonely Tunic", 30, 4, nil, "DE + Sell" },
  [24] = { "Dream Tunic", 52, 4, 9000, "DE" },
  [25] = { "Eternal Blade", 52, 2, 2000, "DE + Sell" },
  [26] = { "Heavy Tunic", 30, 4, 2000, "Vendor it!", 9000 },
  [27] = { "Low Tunic", 30, 4, 2100, "Wait" },
}
local function OpenGreens()
  local ns, feed = Reset(), { ["10940"] = "1000,50,90,6000", ["11083"] = "3000,50,90,6000", ["11082"] = "6000,50,90,6000",
    ["11084"] = "10000,50,90,6000", ["11176"] = "8000,50,90,6000", ["16202"] = "9000,50,90,6000" }
  W.frames, W.texts = {}, {} ns.RedrawWindow()
  local slot = 0
  for id, green in pairs(GREENS) do
    W.items[id] = { green[1], 2, 20, 1, green[6] or 100, green[3], 1, green[2], "INVTYPE_CHEST" }
    if green[4] then feed[tostring(id)] = green[4] .. ",3,2,6000" end
    slot = slot + 1 W.bank[slot] = { id = id, qty = 1 }
  end
  W.items[28] = { "Raid Tunic", 3, 60, 1, 100, 4, 1, 63, "INVTYPE_CHEST" } W.bank[slot + 1] = { id = 28, qty = 1 }
  Feed(feed)
  local days = {} for day = 1, 5 do days[math.floor(W.now / 86400) - day] = 8000 end
  ns.MyMarket().prices["27"] = { link = W.Link(27), days = days }
  return ns
end

Test("disenchant or disenchant and sell: when the materials bring more than a vendor or an auction",
  WithMaterials(function()
  local ns = OpenGreens() OpenBank() ns.ShowTab("bank")
  for _, green in pairs(GREENS) do Eq(RowOf(green[1]).item.advice, green[5], green[1]) end
  Eq(RowOf("Raid Tunic").item.advice, "Reserve it", "raiders wear it")
  -- 0.75 x 1.5 soul dust, 0.2 x 1.5 greater astral and 0.05 of a shard, after the cut
  local cheap = RowOf("Cheap Tunic") Eq(cheap.item.mats.value, 5391)
  Eq(InCell(cheap, BANK.Advice), "|cffcc99ffDE + Sell|r")
  local tip = TipOf(cheap)
  assert(tip:find("Disenchanted, each, after the cut=about 53s 91c\n  75%: 1 to 2 Soul Dust=28s 50c each\n"
    .. "  20%: 1 to 2 Greater Astral Essence=57s 0c each\n  5%: 1 Large Glimmering Shard=95s 0c each\n", 1, true), tip)
  assert(tip:find("DE + Sell: Disenchant it and sell the materials, that brings more.", 1, true), tip)
  -- raiders need the dream dust, so that one is to keep
  tip = TipOf(RowOf("Dream Tunic"))
  assert(tip:find("DE: Disenchant it, the guild needs the materials.", 1, true), tip)
  -- the others only say what it would bring
  tip = TipOf(RowOf("Nice Tunic")) assert(tip:find("Disenchanted, each, after the cut=about 53s 91c", 1, true) and not tip:find("Soul Dust"), tip)
  -- one filter for both. what you keep isn't in Best to sell
  Under("DE 4"):Click() assert(RowOf("Cheap Tunic") and RowOf("Dream Tunic")) Eq(RowOf("Nice Tunic"), nil)
  Under("Best to sell"):Click() Eq(RowOf("Dream Tunic"), nil) Eq(RowOf("Cheap Tunic").item.likely, 5391)
  -- the worth of the page goes by the best way to sell each
  Under("DE 4"):Click() local sum = 0
  for _, name in ipairs({ "Cheap Tunic", "Lonely Tunic", "Dream Tunic", "Eternal Blade" }) do sum = sum + RowOf(name).item.mats.value end
  assert(Says("Worth " .. Plain(ns.Coins(sum)) .. " after the cut"))
  -- nobody to disenchant it? turn it off
  Pick("All 8") W.Control("Recommend disenchanting").setting.SetValue(false) ns.Refresh()
  Eq(RowOf("Cheap Tunic").item.advice, "Auction it") Eq(RowOf("Lonely Tunic").item.advice, "No price")
  assert(not TipOf(RowOf("Cheap Tunic")):find("Disenchanted")) ns.ResetSelling() ns.Refresh()
  Eq(RowOf("Cheap Tunic").item.advice, "DE + Sell")
  for id in pairs(GREENS) do W.items[id] = nil end W.items[28] = nil
end))

Test("disenchant: your own never says to keep it for the guild", WithMaterials(function()
  local ns = OpenGreens() W.ownTabs = { [6] = { { id = 24, qty = 1 } } } W.bags = { { id = 24, qty = 1 } }
  W.OpenOwnBank() ns.ShowTab("mybank") Eq(RowOf("Dream Tunic").item.advice, "DE + Sell")
  ns.ShowTab("sell") Pick("My bag") Eq(RowOf("Dream Tunic").item.advice, "DE + Sell")
  -- the guild's on the same page does
  ns.TagFromBags(W.Link(24)) Pick("To sell") Eq(RowOf("Dream Tunic").item.advice, "DE")
  -- soulbound: it can't be auctioned, but it still has materials in it
  W.bags[2] = { id = 22, qty = 1, bound = true } W.bags[3] = { id = 26, qty = 1, bound = true }
  ns.Refresh() Pick("My bag") Eq(RowOf("Nice Tunic").item.advice, "DE + Sell") Eq(RowOf("Heavy Tunic").item.advice, nil)
  assert(TipOf(RowOf("Heavy Tunic")):find("Disenchanted, each"))
  W.CloseOwnBank() for id in pairs(GREENS) do W.items[id] = nil end W.items[28] = nil
end))

Test("cancel and disenchant: instead of a vendor when the materials bring more", WithMaterials(function()
  local ns = OpenGreens() W.bags = { { id = 21, qty = 1 } } ns.TagFromBags(W.Link(21)) Deposits(1)
  W.market[21] = { { 6000 } } OpenAH() ns.ShowTab("sell")
  -- it says so before you post it, for as long as that's true
  ns.StartSale("21") W.Advance(2) ns.EditSale("unit", 5600)
  Eq(Plain(ns.SaleSummary().warning), "Worth more disenchanted: about 53s 91c each.")
  ns.EditSale("unit", 6000) Eq(ns.SaleSummary().warning, nil) ns.PostSale() W.Advance(3)
  local a = ns.db.auctions[1] Eq(a.unit, 6000)
  local function Best(price, chance) return ns.RelistAdvice(a, 1, { price = price, level = "huge" }, { chance = chance }) end
  Eq(Best(5000, 0.1).best, "disenchant") Eq(Best(5000, 0.9).best, "wait") Eq(Best(7000, 0.1).best, "relist")
  Eq(Best(5000, 0.1).vendor, 5391) W.items[21][5] = 5500 Eq(Best(5000, 0.1).best, "vendor") W.items[21][5] = 100
  W.market[21] = { { 3000 }, { 6000, true } } CloseAH() W.Advance(60) OpenAH() W.Advance(5) ns.ShowTab("sell") Pick("Listed")
  Eq(RowOf("Cheap Tunic").item.advice, "Cancel and DE")
  assert(TipOf(RowOf("Cheap Tunic")):find("Cancel and DE: Cancel it and disenchant it, a sale likely won't bring more.", 1, true))
  Under("Cancel"):Click() local text = Plain(W.popup.text)
  assert(text:find("Disenchanted it brings about 53s 91c.", 1, true) and text:find("Better to cancel and disenchant it"), text)
  W.Accept() W.Advance(1) W.BackMail("cancelled", "Cheap Tunic", 1) Mail() W.bags[1] = { id = 21, qty = 1 } W.Advance(1)
  CloseAH() ns.ShowTab("sell") Pick("To sell") local item = RowOf("Cheap Tunic").item
  Eq(item.text, "3 of 3, DE it") Eq(item.advice, "DE + Sell") Eq(#ns.Queue(), 0)
  for id in pairs(GREENS) do W.items[id] = nil end W.items[28] = nil
end))

Test("hover the advice: one sentence on what it means, on every page", WithMaterials(function()
  -- what it says, and that nothing else is in there
  local function Means(name, column)
    local hover = RowOf(name).cells[column].hover
    Eq(hover.clickable, false, "clicks go to the row") Eq(Visible(hover), RowOf(name).item.advice ~= nil, name)
    return Visible(hover) and RowOf(name).item.advice .. ": " .. TipOf(hover) or nil
  end
  local ns = OpenGreens() W.reserve = { { id = SWORD, qty = 1 } } OpenBank() W.Advance(6) ns.ShowTab("bank") BankTab("All"):Click()
  for name, says in pairs({
    ["Sword of Testing"] = "Reserved: On a reserved square, or in a protected or locked tab.",
    ["Raid Tunic"] = "Reserve it: The guild needs it, so better not sell it.",
    ["Nice Tunic"] = "Auction it: Brings the most on the auction house.",
    ["Heavy Tunic"] = "Vendor it!: A vendor pays the same or more.",
    ["Low Tunic"] = "Wait: The price is low right now, so sell it later.",
    ["Dream Tunic"] = "DE: Disenchant it, the guild needs the materials.",
    ["Cheap Tunic"] = "DE + Sell: Disenchant it and sell the materials, that brings more.",
  }) do Eq(Means(name, BANK.Advice), says) end
  W.Control("Recommend disenchanting").setting.SetValue(false) ns.Refresh()
  Eq(Means("Lonely Tunic", BANK.Advice), "No price: No auction house price to go by yet.") ns.ResetSelling()
  -- your own bank and bags. nothing to say about what you wear
  W.ownTabs = { [6] = { { id = 21, qty = 1 } } } W.bags = { { id = 22, qty = 1 }, { id = 26, qty = 1, bound = true } }
  W.OpenOwnBank() ns.ShowTab("mybank") assert(Means("Cheap Tunic", 5):find("^DE %+ Sell: Disenchant it"))
  ns.ShowTab("sell") Pick("My bag") assert(Means("Nice Tunic", SELL.Advice):find("^Auction it: Brings"))
  Eq(Means("Heavy Tunic", SELL.Advice), nil) W.CloseOwnBank()
  for id in pairs(GREENS) do W.items[id] = nil end W.items[28] = nil
  -- listed: it's about the auction
  ns = OursAt4749() W.frames = {} ns.RedrawWindow() Cheap(ns) ns.ShowTab("sell") Pick("Listed")
  Eq(Means("Copper Ore", SELL.Advice), "Relist: Cancel it and list it again, or it likely won't sell in time.")
  W.market[ORE] = { { 4740, qty = 10 }, { 4749, true, qty = 17 }, { 5000, qty = 40 } }
  CloseAH() W.Advance(60) OpenAH() W.Advance(5) ns.ShowTab("sell") Pick("Listed")
  Eq(Means("Copper Ore", SELL.Advice), "Wait: Leave it up, it may still sell.")
end))

-- the ledger's rows for what left the guild bank: "Withdrawn Hrothgar 3 Copper Ore"
local function TakenRows()
  local rows = {}
  for _, f in ipairs(W.frames) do
    if f.cells and f.item and f.item.row and Visible(f) then
      rows[#rows + 1] = table.concat({ InCell(f, 2), InCell(f, 3), f.item.qty, f.item.name }, " ")
        :gsub("|c%x%x%x%x%x%x%x%x(.-)|r", "%1")
    end
  end
  table.sort(rows)
  return table.concat(rows, ", ")
end

-- a guild bank with three things in it, and you just left
local function LeftBank()
  local ns = Reset() W.frames, W.texts = {}, {} ns.RedrawWindow()
  W.bank = { { id = ORE, qty = 20 }, { id = SWORD, qty = 1 }, { id = FLASK, qty = 5 } }
  OpenBank() W.Fire("GUILDBANKLOG_UPDATE") W.Advance(6) CloseBank() W.Advance(5 * 3600)
  return ns
end
local function Line(kind, name, id, qty, hours) return { kind, name, W.Link(id), qty, nil, nil, 0, 0, 0, hours } end
local function Gone(ns)
  local gone = {}
  for i, r in ipairs(ns.Guild().gone) do gone[i] = r.qty .. " " .. r.key end
  table.sort(gone)
  return table.concat(gone, ", ")
end

Test("the ledger says who did it, who took something out of the bank, and Unknown if nobody knows", function()
  local ns = LeftBank()
  -- the sword has a line in the log, the flasks don't
  W.bank[2], W.bank[3].qty = nil, 2 W.log = { Line("withdraw", "Hrothgar Vale", SWORD, 1, 2) }
  OpenBank() W.Fire("GUILDBANKLOG_UPDATE") Take(ns, ORE) ns.ShowTab("ledger")
  Eq(TakenRows(), "Taken Tester 20 Copper Ore, Withdrawn Hrothgar Vale 1 Sword of Testing, Withdrawn Unknown 3 Flask of Tests")
  local tip = TipOf(RowOf("Flask of Tests")) assert(tip:find("Gone since you last looked, .-%. The bank's log doesn't say who%."), tip)
  Eq(Visible(RowOf("Flask of Tests").strike), false, "nothing of yours to cross out")
  Eq(#ns.db.journal, 1) Eq(ns.OwedToGuild(), 0) Eq(ns.DiscordReport("all"):find("Hrothgar"), nil)
  Pick("Taken 3") Pick("My own") Eq(TakenRows(), "") Pick("The guild's")
  -- its line comes in late, and some of it comes back
  table.insert(W.log, Line("withdraw", "Mirelle Dawn", FLASK, 3, 1)) W.Fire("GUILDBANKLOG_UPDATE") W.Advance(1)
  table.insert(W.log, Line("deposit", "Mirelle Dawn", FLASK, 1, 0)) W.bank[3].qty = 3 W.Fire("GUILDBANKLOG_UPDATE") W.Advance(8)
  Eq(TakenRows(), "Taken Tester 20 Copper Ore, Withdrawn Hrothgar Vale 1 Sword of Testing, Withdrawn Mirelle Dawn 2 Flask of Tests")
  assert(TipOf(RowOf("Flask of Tests")):find("Took 3 and put 1 back.", 1, true))
  -- sales and gold are yours. all of it back: no row
  table.insert(W.log, Line("deposit", "Hrothgar Vale", SWORD, 1, 0)) W.Fire("GUILDBANKLOG_UPDATE") W.Advance(1) CloseBank()
  PostOre(20, 100) W.SaleMail("Copper Ore", 20, 2000, 100, 200) Mail() ns.RecordPayment(1900) Pick("All")
  Eq(TakenRows(), "Listed (8h) Tester 20 Copper Ore, Paid in Tester 1 Gold, Sold Tester 20 Copper Ore, "
    .. "Taken Tester 20 Copper Ore, Withdrawn Mirelle Dawn 2 Flask of Tests")
  -- it stays, also after a reload and in a backup
  ns.Guild().gone = { { t = W.now, since = W.now - 60, key = "30", link = W.Link(FLASK), qty = 1 } }
  ns = Load(ns.db) Eq(Gone(ns), "1 30") Eq(#ns.ReadBackup(ns.BackupText(ns.GuildKey())).books.gone, 1)
end)

Test("nobody is Unknown when you moved it, when the log knows, or when it can't tell", function()
  -- you: by click, by hand while the tabs still load, back in, and all of it just before the bank closes
  local ns = LeftBank() W.Fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 10) AutoStoreGuildBankItem(1, 3) W.Advance(2)
  Take(ns, ORE) W.Deposit(1) W.Advance(5) AutoStoreGuildBankItem(1, 2) CloseBank() W.Advance(20) Eq(Gone(ns), "")
  W.log = { Line("withdraw", "Tester Ashford", SWORD, 1, 0) } W.Advance(7200)
  W.log[1][10] = 2 OpenBank() W.Fire("GUILDBANKLOG_UPDATE") W.Advance(10) CloseBank() Eq(Gone(ns), "")
  -- somebody else, while you're there
  ns = LeftBank() OpenBank() W.Advance(8) W.bank[1] = nil W.Fire("GUILDBANKBAGSLOTS_CHANGED") W.Advance(4)
  W.log = { Line("withdraw", "Hrothgar", ORE, 20, 0) } W.Fire("GUILDBANKLOG_UPDATE") W.Advance(4) Eq(Gone(ns), "")
  -- and what you take of it now has nothing to do with what's gone
  ns = LeftBank() W.bank[3].qty = 3 OpenBank() W.Fire("GUILDBANKLOG_UPDATE") Eq(Gone(ns), "2 30") Take(ns, FLASK)
  W.log = { Line("withdraw", "Tester Ashford", FLASK, 3, 0) } W.Fire("GUILDBANKLOG_UPDATE") W.Advance(4) Eq(Gone(ns), "2 30")
  CloseBank() W.Advance(9000) OpenBank() W.Fire("GUILDBANKLOG_UPDATE") W.Advance(9) Eq(Gone(ns), "2 30", "only once")
  -- given and taken in between: the log only has that it was given
  ns = LeftBank() W.log = { Line("deposit", "Mirelle", FLASK, 4, 2) } OpenBank() W.Fire("GUILDBANKLOG_UPDATE") Eq(Gone(ns), "4 30")
  -- that was right after you left, so you may have seen it already
  ns = LeftBank() W.log = { Line("deposit", "Mirelle", FLASK, 4, 5) } OpenBank() W.Fire("GUILDBANKLOG_UPDATE") Eq(Gone(ns), "")
  -- a line whose item is still loading could be it
  ns = LeftBank() W.bank[1] = nil W.log = { Line("withdraw", "Mirelle", ORE, 20, 2) } W.log[1][3] = nil
  OpenBank() W.Fire("GUILDBANKLOG_UPDATE") Eq(Gone(ns), "") W.log[1][3] = W.Link(SWORD) W.Fire("GUILDBANKLOG_UPDATE") Eq(Gone(ns), "20 10")
  -- a tab you can't look at, one you couldn't look at last time, and one that hasn't loaded yet
  ns = LeftBank() W.bank[1] = nil W.log = { Line("move", "Mirelle", ORE, 20, 2) } W.log[1][5], W.log[1][6] = 1, 2
  OpenBank() W.Fire("GUILDBANKLOG_UPDATE") Eq(Gone(ns), "")
  ns = LeftBank() W.bank[1], W.reserve = nil, { { id = JUNK, qty = 1 } } OpenBank() W.Fire("GUILDBANKLOG_UPDATE") Eq(Gone(ns), "")
  ns = LeftBank() local slots = W.bank W.bank = {} OpenBank() W.Fire("GUILDBANKLOG_UPDATE") Eq(Gone(ns), "")
  W.bank = slots W.Fire("GUILDBANKBAGSLOTS_CHANGED") W.Advance(9) W.Fire("GUILDBANKLOG_UPDATE") Eq(Gone(ns), "")
end)

Test("the receipt says who did the selling", function()
  Reset() W.surname = "Ashford" local ns = Load({}) ns.Guild()
  ns.db.chars.Brunda = CopyTable(ns.Character()) ns.db.chars.Brunda.full = "Brunda Fell"
  local function Sold(char, qty, gross, more) local r = { type = "Sale", side = "guild", guild = ns.GuildKey(), name = "Copper Ore",
    qty = qty, gross = gross, cut = 5, net = gross - 5, t = W.now, char = char }
    for k, v in pairs(more or {}) do r[k] = v end table.insert(ns.db.journal, r) end
  Sold("Tester", 20, 300) Sold("Tester", 3, 100, { type = "Vendored" }) Sold("Brunda", 5, 900)
  Sold("Brunda", 1, 7000, { struck = true }) Sold("Brunda", 1, 7000, { side = "personal", guild = false })
  Sold("Brunda", 1, 50, { t = W.now - 3 * 86400 })
  assert(ns.DiscordReport("24h"):find("%-\n +WHO DID THE SELLING\n  5 Brunda Fell +9s\n 23 Tester Ashford +4s\n="), ns.DiscordReport("24h"))
  assert(ns.DiscordReport("all"):find("  6 Brunda Fell +9s 50c\n"))
  assert(not ns.DiscordReport("all", "personal"):find("WHO DID")) ns.db.journal = {}
  assert(not ns.DiscordReport("all"):find("WHO DID"))
end)

for _, t in ipairs(tests) do
  local ok, err = xpcall(t[2], debug.traceback)
  if not ok then failed = failed + 1 end
  out((ok and "ok    " or "FAIL  ") .. t[1] .. (ok and "" or "\n" .. err))
end
out(("%d of %d passed"):format(#tests - failed, #tests))

-- a sample ledger for trying the spreadsheet script and the report
if EXPORT_TO then
  local ns = Reset()
  W.items[50] = { 'Tom\'s "Fine" Blade <1>', 3, 30, 1, 5000, 2, 7 }
  W.bank = { { id = ORE, qty = 20 }, { id = SWORD, qty = 1 }, { id = 50, qty = 1 } }
  W.log = { { "deposit", "Hrothgar", W.Link(SWORD), 1, nil, nil, 0, 0, 1, 0 },
    { "deposit", "Mirelle", W.Link(ORE), 20, nil, nil, 0, 0, 2, 0 } }
  OpenBank() W.Fire("GUILDBANKLOG_UPDATE") Take(ns, ORE) Take(ns, SWORD) Take(ns, 50) CloseBank()
  C_AuctionHouse.PostItem({ slot = 2 }, 2, 1, nil, 25000) W.Advance(25 * 3600)
  W.BackMail("expired", "Sword of Testing", 1) Mail()
  C_AuctionHouse.PostItem({ slot = 2 }, 2, 1, nil, 21000) C_Timer.After(1, function() end) W.Advance(2) PostOre(20, 150)
  C_AuctionHouse.PostItem({ slot = 3 }, 2, 1, nil, 180000) W.Advance(3600)
  W.SaleMail("Sword of Testing", 1, 21000, 1050, 50) W.SaleMail("Copper Ore", 20, 3000, 150, 200)
  W.SaleMail("Linen Cloth", 10, 900, 45, 20) Mail()
  out(ns.DiscordReport("week"))
  W.Fire("PLAYER_LOGOUT")
  local f = io.open(EXPORT_TO, "w")
  f:write("\nSweatyGuildAccountantDB = {\n[\"x\"] = {\n\"#book|not this\",\n},\n}\nSweatyGuildAccountantExport = {\n")
  for _, line in ipairs(SweatyGuildAccountantExport) do f:write('"' .. line:gsub('[\\"]', "\\%0") .. '",\n') end
  f:write("}\n") f:close()
end
if REAL_DATA then
  local env = {}
  local chunk = assert(loadfile(REAL_DATA)) setfenv(chunk, env) chunk()
  Reset()
  GetGuildInfo = function() return next(env.SweatyGuildAccountantDB.guilds):gsub("%-$", ""), "", 1 end
  local ns = Load(env.SweatyGuildAccountantDB)
  out(#ns.Guild().lots .. " lots, " .. #ns.db.journal .. " rows, owed " .. ns.OwedToGuild() .. ", "
    .. ns.BuildExport()[1])
end
if failed > 0 then error("tests failed") end
