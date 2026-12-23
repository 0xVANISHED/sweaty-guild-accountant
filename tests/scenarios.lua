local out = print
local W = dofile(TEST_DIR .. "/mock_wow.lua")

local function Load(saved)
  W.events, W.timers = {}, {}
  SweatyGuildAccountantDB = saved
  local ns = {}
  for line in io.lines(ADDON_DIR .. "/SweatyGuildAccountant.toc") do
    local file = line:match("^(%S+%.lua)%s*$")
    if file and not (W.alone and file:find("^Media")) then assert(loadfile(ADDON_DIR .. "/" .. file:gsub("\\", "/")))("SweatyGuildAccountant", ns) end
  end
  W.Fire("ADDON_LOADED", "SweatyGuildAccountant")
  return ns
end

local function Reset()
  W.bags, W.bank, W.inbox, W.prints, W.log, W.roster, W.money = {}, {}, {}, {}, {}, {}, 1000000
  W.moneyLog = {}
  SweatyGuildAccountantFeed, SweatyGuildAccountantKeys = nil, nil
  W.bankRefuses, W.shift, W.reserve = false, false, nil
  W.market, W.owned, W.posts, W.buyback, W.popup = {}, {}, {}, {}, nil
  W.moves, W.lag, W.limit, W.remaining, W.noDeposit, W.cursor, W.currentTab, W.combat, W.locked = 0, nil, nil, nil, nil, nil, nil, nil, nil
  W.takeFromBags, W.warn, W.silent, W.throttled, W.merchantRefuses, W.bidCost, W.rate = nil, nil, nil, nil, nil, nil, nil
  local ns = Load(nil)
  ns.db.settings.undercut = 5
  return ns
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
local function CloseBank() W.Fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 10) W.Advance(1) end
local function Take(ns, id, all) ns.TakeToSell({ key = tostring(id), link = W.Link(id) }, all) W.Advance(8) end
local function Mail() W.Fire("MAIL_INBOX_UPDATE") end
-- "|cffc7c7cf30|r|A:coin-silver:12:12|a" -> "30s"
local function Plain(text) return (text:gsub("|cff%x%x%x%x%x%x(%d+)|r|A:coin%-(%a)%a+:12:12|a", "%1%2")) end
local function Lot(ns, i) return ns.Guild().lots[i] end
-- real deposits: 5, 20 and 60% of the vendor price, five times that at a neutral house
local function Deposits(times)
  W.rate = function(id, d, qty) return math.floor(W.items[id][5] * qty * ({ 0.05, 0.2, 0.6 })[d] * times) end
end
local function PostOre(qty, unit) C_AuctionHouse.PostCommodity({ slot = 1 }, 2, qty, unit) W.Advance(1) end

Test("item keys tell random bonuses apart", function()
  local ns = Reset()
  Eq(ns.ItemKey("|cnIQ2:|Hitem:1705::::::::38:1485:::::::::|h[Lesser Moonstone]|h|r"), "1705")
  Eq(ns.ItemKey("|Hitem:12040::::::::38:1485::1:1:12724:1:28:5247:::::|h[Forest Pendant of the Falcon]|h"), "12040+12724")
  Eq(ns.ItemKey("|Hitem:7975::::::::38:1485::1::1:28:5253:::::|h[x]|h"), "7975")
  Eq(ns.ItemKey("|Hitem:15210:0:0:0:0:0:584:123:38|h[x of the Bear]|h"), "15210:584")
end)

Test("links without a name get one", function()
  local ns = Reset()
  Eq(ns.Label("|Hitem:10::::|h[]|h"), "|Hitem:10::::|h[Copper Ore]|h") Eq(ns.Label("|Hitem:10::::|h[x]|h"), "|Hitem:10::::|h[x]|h")
end)

Test("putting back an item with no known donor doesn't credit you", function()
  local ns = Reset()
  W.bank = { { id = ORE, qty = 20 } }
  OpenBank() Take(ns, ORE) W.Deposit(1) W.Advance(2)
  W.log = { { "withdraw", "Tester Ashford", W.Link(ORE), 20, nil, nil, 0, 0, 0, 0 }, { "deposit", "Tester Ashford", W.Link(ORE), 20, nil, nil, 0, 0, 0, 0 } }
  W.Fire("GUILDBANKLOG_UPDATE") Eq(ns.MainDonor("10", 20), nil)
end)

Test("money text", function()
  local ns = Reset()
  Eq(ns.Money(123456), "12g 34s 56c") Eq(ns.Money(0), "0c") Eq(ns.Money(-10050), "-1g 50c") Eq(ns.Money(1000005), "100g")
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
    ns.db.settings.autoTag = on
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
  OpenBank() ns.PayGuild() W.Advance(6)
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
  Eq(w.usual, 120) Eq(w.now, 120) Eq(ns.Advice(false, w), "Sell") Eq(ns.Advice(true, w), "Reserve")
  Auctionator = W.auctionator
end)

Test("ratings: only raid items go over 3", function()
  local ns = Reset()
  W.roster = { { "A", 20, "WARRIOR" }, { "B", 22, "ROGUE" }, { "C", 60, "MAGE" } }
  Eq((ns.Rate(W.Link(JUNK), 1)), 1)
  local score, why, raid = ns.Rate(W.Link(FLASK), 1)
  Eq(score, 5) Eq(raid, true)
  score, why, raid = ns.Rate(W.Link(SWORD), 1)
  Eq(score, 2) Eq(why, "Not raid gear. 2 members near level 20 could use it.") Eq(raid, nil)
  Eq((ns.Rate(W.Link(ORE), 20)), 2) Eq((ns.Rate(W.Link(ORE), 60)), 1)
end)

Test("the reserve tab is never listed, taken or tagged", function()
  local ns = Reset()
  ns.db.settings.autoTag = true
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

Test("Discord report fits in one message", function()
  local ns = Reset()
  for i = 1, 40 do
    W.items[1000 + i] = { "A Very Long Item Name Number " .. i, 1, 0, 20, 5, 7, 7 }
    W.bags = { { id = 1000 + i, qty = 20 } }
    ns.TagFromBags(W.Link(1000 + i), 20) PostOre(20, 1000 * i)
    W.SaleMail(W.items[1000 + i][1], 20, 20000 * i, 1000 * i, 200) Mail()
  end
  local text = ns.DiscordReport("all")
  assert(#text <= 2000, #text)
  assert(text:find("+ 28 more", 1, true), text)
  assert(text:find("^```\n") and text:find("\n```$"), text)
  for line in text:gmatch("[^\n]+") do assert(#line <= 34, line) end
end)

Test("the receipt adds up, and long names get their own line", function()
  local ns = Reset() ns.Guild()
  local function Row(kind, name, gross, cut, fee, donor) table.insert(ns.db.journal, { type = kind, side = "guild", guild = ns.GuildKey(), donor = donor, name = name, qty = 1,
    gross = gross, cut = cut, fee = fee, net = gross - cut - fee, t = W.now }) end
  Row("Sale", "Copper Ore", 3000, 150, 0, "Mirelle") Row("Vendored", "Junk", 200, 0, 0) Row("Lost deposit", "Copper Ore", 0, 0, 50)
  Row("Sale", "Extravagant Pantaloons of the Falcon", 10000, 500, 0, "Hrothgar")
  local text = ns.DiscordReport("today")
  assert(text:find("\n1x Extravagant Pantaloons of the%.%.\n +1g\n1x Copper Ore +30s\n1x Junk +2s\n"), text)
  assert(text:find("auction house +1g 30s\nvendor +2s\nauction house cut +%-6s 50c\nlost deposits +%-50c\n%-+\nGUILD MADE +1g 25s\nstill owe the bank +1g 25s\n"), text)
  assert(text:find("BIG UPS TO\n +Hrothgar\n +Mirelle\n"), text)
  Row("Sale", ("\195\169"):rep(40), 100, 5, 0) strlenutf8 = function(s) return select(2, s:gsub("[^\128-\191]", "")) end
  text = ns.DiscordReport("today") strlenutf8 = nil assert(not text:find("\195%.") and text:find("\169%.%.\n"), text)
end)

Test("every tab draws", function()
  local ns = Reset()
  W.bank = { { id = ORE, qty = 20 }, { id = SWORD, qty = 1 } }
  OpenBank() Take(ns, ORE)
  for _, id in ipairs({ "bank", "sell", "ledger", "report" }) do ns.ShowTab(id) end
  SlashCmdList.SWEATYGUILDACCOUNTANT("report today") SlashCmdList.SWEATYGUILDACCOUNTANT("help") SlashCmdList.SWEATYGUILDACCOUNTANT("")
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
  Eq(Stages(ns), "20 Copper Ore: Listed (24h left)")
  Eq(ns.db.auctions[1].deposit, 60) Eq(ns.db.auctions[1].unit, 95)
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
  Eq(W.posts[1].unit, 77) Eq(Stages(ns), "15 Copper Ore: In your bags; 5 Copper Ore: Listed (2h left)")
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
  W.market[SWORD] = { { 1500, false, "|Hitem:20::::::::38:1485::1:1:12724:|h[Sword of Testing of the Falcon]|h" }, { 4000 } }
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

Test("sell all queued: one click each, skips held items", function()
  local ns = Tagged({ ORE, 20 }, { SWORD, 1 }, { FLASK, 5 }, { JUNK, 5 })
  W.market = { [ORE] = { { 100 } }, [SWORD] = { { 9000 } }, [FLASK] = { { 5000 } }, [JUNK] = { { 50 } } }
  ns.SetHold("20", true)
  OpenAH() ns.StartSale("10") ns.CancelSale() Eq(#ns.Queue(), 3)
  ns.SellAll() Eq(ns.sale.key, "10")
  W.Advance(1.2) ns.PostSale() W.Advance(0.15)
  Eq(ns.sale.key, "30") ns.PostSale() W.Advance(0.5) ns.PostSale() Eq(#W.posts, 1, "a fast second click does nothing")
  W.Advance(1) ns.SkipSale() Eq(ns.sale.key, "40")
  W.Advance(1.2) ns.PostSale() W.Advance(1)
  Eq(ns.sale, nil) Eq(ns.run, nil) Eq(#W.posts, 2) Eq(W.posts[2].id, JUNK)
  Eq(ns.InHand("20"), 1) Eq(ns.InHand("30"), 5)
end)

Test("holding the last queued item back mid-run ends the run", function()
  local ns = Tagged({ ORE, 20 })
  OpenAH() ns.SellAll() ns.SetHold("10", true) ns.SkipSale()
  Eq(ns.sale, nil) Eq(ns.run, nil) Eq(Stages(ns), "20 Copper Ore: On hold")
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
  Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function() return 10000 end, GetAuctionAgeByItemLink = function() return age end } } }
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
  ns.StartSale("20") ns.EditSale("unit", 9000) W.Advance(2) Eq(ns.sale.unit, 9000) Eq(ns.sale.lowest, 8000) ns.CancelSale()
  W.warn = true ns.StartSale("20") ns.PostSale() Eq(ns.sale.state, "confirm") W.Advance(2)
  Eq(ns.sale.unit, 9500) ns.PostSale() W.Advance(1) Eq(W.posts[1].unit, 9500)
  -- an old scan loses to Blizzard's newer data, and Post waits while the game is busy
  ns = Tagged({ SWORD, 1 }) age = 5 OpenAH()
  SweatyGuildAccountantFeed = { version = 1, t = W.now - 1800, faction = { ["20"] = "6000,3,1,600" }, neutral = {} }
  W.warn, W.throttled = nil, true ns.StartSale("20") Eq(ns.sale.unit, 5700) assert(not ns.SaleSummary().canPost and ns.SaleSummary().warning)
  W.throttled = nil W.Fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY") assert(ns.SaleSummary().canPost)
  Auctionator, SweatyGuildAccountantFeed = W.auctionator, nil
end)

Test("warns before you post at a price that shot up", function()
  local ns = Tagged({ SWORD, 1 })
  local price = 3000
  Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function() return price end, GetAuctionAgeByItemLink = function() return 0 end } } }
  Eq(ns.Worth(W.Link(SWORD)).normal, 3000)
  OpenAH() W.market[SWORD] = { { 90000 } } price = 90000 -- scanned again since, so the stored price is high too
  ns.ShowTab("sell") ns.StartSale("20") W.Advance(2)
  local s = ns.SaleSummary() assert(s.spike and s.canPost and Plain(s.warning):find("28 times the normal price of 30s"), s.warning)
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
  W.Advance(90000) W.BackMail("expired", "Copper Ore", 20) Mail() Eq(Stages(ns), "20 Copper Ore: Not in bags (check mail)")
  W.bags[1] = { id = ORE, qty = 20 } Eq(Stages(ns), "20 Copper Ore: In your bags")
end)

Test("a pending sale mail marks the auction sold", function()
  local ns = Tagged({ ORE, 20 })
  PostOre(20, 100) W.PendingMail("Copper Ore", 2000, 100, 200) Mail()
  Eq(Stages(ns), "20 Copper Ore: Sold (gold on the way)")
end)

Test("unsell cancels, reclaims on hold and books the lost deposit", function()
  local ns = Tagged({ ORE, 20 })
  W.market[ORE] = { { 100 } }
  OpenAH() ns.StartSale("10") W.Advance(1) ns.PostSale() W.Advance(120)
  ns.Unsell(ns.SellList()[1]) assert(Plain(W.popup.text):find("lose the 2s deposit")) Eq(#W.owned, 1, "asks first")
  W.Accept() W.Advance(1) Eq(#W.owned, 0) Eq(Stages(ns), "20 Copper Ore: Cancelled (check your mail)")
  W.BackMail("cancelled", "Copper Ore", 20) Mail() W.bags[1] = { id = ORE, qty = 20 }
  Eq(Stages(ns), "20 Copper Ore: On hold") Eq(#ns.Queue(), 0) Eq(ns.OwedToGuild(), -200)
  W.popup = nil ns.Unsell(ns.SellList()[1]) Eq(W.popup, nil) Eq(ns.InHand("10"), 0)
end)

Test("selling times are recorded", function()
  local ns = Tagged({ ORE, 20 }) Deposits(1)
  PostOre(20, 100) W.Advance(4 * 3600) W.SaleMail("Copper Ore", 20, 2000, 100, 20) Mail() -- sold after 3 hours
  C_AuctionHouse.PostCommodity({ slot = 1 }, 3, 20, 100) W.Advance(24 * 3600 + 60)
  W.BackMail("expired", "Copper Ore", 20) Mail()
  C_AuctionHouse.PostCommodity({ slot = 1 }, 3, 20, 100) W.Advance(3600) W.BackMail("cancelled", "Copper Ore", 20) Mail()
  Eq(#ns.db.outcomes, 3) Eq(ns.db.outcomes[1].house, "Orgrimmar") Eq(ns.db.outcomes[2].hours, 24)
  assert(math.abs(ns.db.outcomes[1].took - 3 * 3600) < 60)
  local function Within(h) return table.concat({ ns.SoldWithin("10", h) }, "/") end
  Eq(Within(2), "0/2") Eq(Within(8), "1/2") Eq(Within(24), "1/2", "a cancelled one says nothing past an hour")
end)

Test("unsell refuses when someone has bid", function()
  local ns = Tagged({ ORE, 20 })
  W.takeFromBags = true PostOre(20, 100) OpenAH() W.bidCost = 50
  ns.Unsell(ns.SellList()[1]) Eq(W.popup, nil)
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

Test("sold items sit apart, and are pending in the ledger until the gold arrives", function()
  local ns = Tagged({ ORE, 20 }, { SWORD, 1 })
  W.market[SWORD] = { { 9000 } }
  OpenAH() ns.StartSale("20") W.Advance(1) ns.PostSale() W.Advance(1)
  local unit = ns.db.auctions[1].unit
  W.PendingMail(W.items[SWORD][1], unit, math.floor(unit * 0.05), 50) Mail() ns.ShowTab("sell")
  local seen, rows = {}, {}
  for _, f in ipairs(W.frames) do
    if f.shown and f.item and f.item.section then rows[f.item.key] = f end
  end
  for _, t in ipairs(W.texts) do if t.shown then seen[tostring(t:GetText())] = true end end
  assert(seen["Still to sell (1)"] and seen["Sold (1)"], "headings")
  Eq(rows["10"].item.section, 1) Eq(rows["20"].item.section, 4)
  assert(rows["20"].cells[1]:GetText():find("Ready") and not rows["20"].sell:IsShown(), "ticked, nothing to click")
  local function Pending(side) return ns.PendingSales(side, ns.GuildKey()) end
  Eq(#Pending("guild"), 1) Eq(#Pending("personal"), 0) Eq(Pending("guild")[1].gross, unit)
  Eq(ns.OwedToGuild(), 0, "pending gold doesn't count")
  ns.ShowTab("ledger")
  local found
  for _, f in ipairs(W.frames) do if f.shown and f.item and f.item.row and f.item.row.pending then found = f end end
  assert(found.cells[1]:GetText():find("Pending")) found.scripts.OnEnter(found)
  W.SaleMail(W.items[SWORD][1], 1, unit, math.floor(unit * 0.05), 50) Mail()
  Eq(#Pending("guild"), 0) Eq(ns.OwedToGuild(), unit - math.floor(unit * 0.05), "booked once")
end)

Test("listings get a ledger row that costs nothing", function()
  local ns = Tagged({ ORE, 20 })
  local function Listed()
    local t = {}
    for _, r in ipairs(ns.db.journal) do if r.type == "Listed" then t[#t + 1] = r.side .. " " .. r.qty .. " at " .. r.unit .. " dep " .. r.deposit .. " " .. r.hours .. "h" end end
    return table.concat(t, "; ")
  end
  PostOre(30, 100) Eq(Listed(), "guild 20 at 100 dep 200 8h; personal 10 at 100 dep 100 8h")
  Eq(ns.OwedToGuild(), 0) Eq(ns.Totals("personal").net, 0)
  W.Advance(60) PostOre(5, 90) -- cheaper, so it becomes the guild's
  Eq(Listed(), "guild 15 at 100 dep 150 8h; personal 15 at 100 dep 150 8h; guild 5 at 90 dep 50 8h")
  ns.ShowTab("ledger") for _, f in ipairs(W.frames) do if f.shown and f.item and f.item.row then f.scripts.OnEnter(f) end end
  ns.BuildExport()
end)

Test("auctions we didn't see going up are found in the game's own list", function()
  local ns = Tagged({ SWORD, 1 }, { ORE, 20 })
  local id = 900000
  local function Up(item, qty, price, more) -- posted unseen
    id = id + 1
    local info = { auctionID = id, itemKey = { itemID = item }, itemLink = W.Link(item), status = 0, quantity = qty, buyoutAmount = price, timeLeftSeconds = 86000 }
    for k, v in pairs(more or {}) do info[k] = v end
    table.insert(W.owned, info)
    return id
  end
  local function Rows()
    local t = {}
    for _, r in ipairs(ns.db.journal) do if r.type == "Listed" then t[#t + 1] = r.side .. " " .. r.qty .. " " .. r.name .. " " .. r.hours .. "h" end end
    table.sort(t) return table.concat(t, "; ")
  end
  local sword = W.items[SWORD][1]
  W.Advance(500) W.bags = { [2] = W.bags[2] } Up(SWORD, 1, 9000) Up(FLASK, 5, 200)
  OpenAH() Eq(Rows(), "", "gives a normal post time to be booked") W.Advance(6)
  Eq(Rows(), "guild 1 " .. sword .. " 24h; personal 5 " .. W.items[FLASK][1] .. " 24h") Eq(ns.InHand("20"), 0) Eq(ns.InHand("10"), 20)
  OpenAH() W.Advance(6) Eq(#ns.db.auctions, 2, "only once") Eq(ns.OwedToGuild(), 0)
  W.SaleMail(sword, 1, 9000, 450, 123) Mail() Eq(ns.OwedToGuild(), 8550, "an estimated deposit is never booked on a sale")
  OpenAH() W.Advance(6) Eq(#ns.db.auctions, 1, "still in the list after the gold came: not added again")
  -- tagged after it went up, or still in your bags: your own
  Up(ORE, 20, 100, { timeLeftSeconds = 3600 }) OpenAH() W.Advance(6) Eq(ns.InHand("10"), 20)

  -- an item that came back before may be in the mail, so ask
  ns = Tagged({ SWORD, 1 }) W.Advance(500) W.bags = {} ns.Guild().lots[1].tries = 1
  local a = Up(SWORD, 1, 9000) OpenAH() W.Advance(6)
  Eq(Stages(ns), "1 " .. sword .. ": Listed (whose is it?); 1 " .. sword .. ": Not in bags (check mail)") Eq(Rows(), "personal 1 " .. sword .. " 24h")
  ns.Refresh() ns.SettleOwner(ns.SellList()[1], true) Eq(Rows(), "guild 1 " .. sword .. " 24h") Eq(ns.InHand("20"), 0)
  assert(Stages(ns):find("Listed (24h left)", 1, true), Stages(ns))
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
  assert(text:find("nothing sold. sweating.", 1, true) and text:find("still up for sale") and text:find("15x Copper Ore +14s 25c") and text:find("1x Sword of Testing +95s"), text)
  assert(text:find("if it all sells +1g 9s 25c") and text:find("sold, gold's in the mail +4s 75c") and text:find("GUILD MADE +0c"), text)
  assert(not ns.DiscordReport("week", "personal"):find("still up"), "guild items stay out of your own report")
  W.Advance(9 * 3600) assert(not ns.DiscordReport("week"):find("still up"), "over, so back in the mail")
  for i = 1, 60 do table.insert(ns.db.auctions, { id = i, char = "Tester", key = "x", name = "A very long item name number " .. i, qty = 1, unit = 100, deposit = 0,
    guild = ns.GuildKey(), guildQty = 1, sold = 0, back = 0, refund = 0, t = W.now, ends = W.now + 9999, parts = { { lot = 1, left = 1, qty = 1 } } })
    table.insert(ns.db.journal, { type = "Sale", side = "guild", guild = ns.GuildKey(), name = "Another long item name " .. i, qty = 1, gross = 100, cut = 5, net = 95, t = W.now, donor = "Donor Number " .. i }) end
  for _, on in ipairs({ true, false }) do
    ns.db.settings.reportDonors = on text = ns.DiscordReport("week") assert(#text <= 2000, #text) assert(text:find("if it all sells +57s"), text)
  end
end)

Test("the donor comes from the item's own line in the log, and stays with it", function()
  local ns = Reset()
  local function Line(kind, name, id, qty, hours) return { kind, name, W.Link(id), qty, nil, nil, 0, 0, 0, hours } end
  W.bank = { { id = ORE, qty = 15 }, { id = SWORD, qty = 1 } }
  W.log = { Line("deposit", "Mirelle Dawn", ORE, 14, 5) }
  OpenBank() W.Fire("GUILDBANKLOG_UPDATE")
  -- the withdrawal is in the log before the item is noticed in the bags
  table.insert(W.log, Line("withdraw", "Tester Ashford", ORE, 15, 0)) W.Fire("GUILDBANKLOG_UPDATE")
  Take(ns, ORE) Eq(Lot(ns, 1).donor, "Mirelle Dawn")
  Take(ns, SWORD) Eq(Lot(ns, 2).donor, nil)
  -- a wrong donor gets put right by the log
  ns.SetDonor(Lot(ns, 2), "Tester Ashford") Eq(ns.db.journal[2].donor, "Tester Ashford")
  Lot(ns, 2).link = "|Hitem:20:::Player-1-00AB:|h[Sword of Testing]|h|r" W.roster = { { "Aldrun Ash", 60, "MAGE", "Player-1-00AB" } }
  table.insert(W.log, Line("withdraw", "Tester Ashford", SWORD, 1, 0)) W.Fire("GUILDBANKLOG_UPDATE")
  Eq(Lot(ns, 2).donor, nil) Eq(ns.db.journal[2].donor, nil) Eq(Lot(ns, 2).maker, "Aldrun Ash")
  local rows = ns.SellList() Eq(rows[1].givers[1].name, "Mirelle Dawn") Eq(rows[2].givers[1].name, nil) Eq(rows[2].maker, "Aldrun Ash")
  -- it follows the item to the auction house, the sale and the report
  W.bags = { { id = ORE, qty = 15 }, { id = SWORD, qty = 1 } }
  C_AuctionHouse.PostItem({ slot = 2 }, 2, 1, nil, 10000) W.Advance(1) Eq(ns.db.journal[#ns.db.journal].donor, nil)
  SlashCmdList.SWEATYGUILDACCOUNTANT("donor " .. W.Link(SWORD) .. " Aldrun Ash") Eq(ns.db.journal[#ns.db.journal].donor, "Aldrun Ash")
  W.Fire("GUILDBANKLOG_UPDATE") Eq(Lot(ns, 2).donor, "Aldrun Ash", "what you say wins")
  W.SaleMail(W.items[SWORD][1], 1, 10000, 500, 50) Mail() Eq(ns.db.journal[#ns.db.journal].donor, "Aldrun Ash")
  assert(ns.DiscordReport("week"):find("Aldrun Ash"))
  ns.ShowTab("sell") for _, f in ipairs(W.frames) do if f.shown and f.item and f.item.givers then f.scripts.OnEnter(f) end end
end)

Test("a sold out stack isn't cancelled, and its unopened mail is booked once", function()
  local ns = Tagged({ ORE, 20 })
  PostOre(20, 100) OpenAH() local id = ns.db.auctions[1].id
  W.owned = {} W.Fire("AUCTION_CANCELED", id) Eq(Stages(ns), "20 Copper Ore: Likely sold (check your mail)")
  Eq(ns.OwedToGuild(), 0)
  -- two mails, one of them still loading, neither says how many were sold
  W.SaleMail("Copper Ore", 1, 1400, 70, 140) W.SaleMail("Copper Ore", 1, 600, 30, 60) W.inbox[1].loading = true
  Mail() Eq(ns.Totals("guild", ns.GuildKey()).units, 14) Eq(ns.db.auctions[1].sold, 14)
  W.inbox[1].loading = nil W.Advance(1.5) local t = ns.Totals("guild", ns.GuildKey())
  Eq(t.units, 20) Eq(t.gross, 2000) Eq(t.fees, 0) Eq(ns.OwedToGuild(), 1900) Eq(#ns.db.auctions, 0)
  -- gold taken: the mail stays a while, empty, and may run out sooner
  TakeInboxMoney(1) W.inbox[1].expires = W.now + 3 * 86400 Mail() W.Advance(3) Mail() Eq(ns.OwedToGuild(), 1900)
  ns = Load(ns.db) Mail() Eq(ns.OwedToGuild(), 1900)
  -- taken before the list ever told us: caught as the gold is taken
  W.SaleMail("Copper Ore", 5, 500, 25, 10) TakeInboxMoney(1) table.remove(W.inbox, 1) Mail() Eq(ns.Totals("personal").gross, 500)
end)

Test("the ledger shows real items, old rows included", function()
  local ns = Tagged({ ORE, 20 })
  PostOre(20, 100) W.SaleMail("Copper Ore", 20, 2000, 100, 200) Mail() ns.RecordPayment(100)
  for _, r in ipairs(ns.db.journal) do if r.type ~= "Listed" then r.link = nil end end
  ns.ShowTab("ledger")
  local texts = {}
  for _, f in ipairs(W.frames) do
    if f.item and f.item.row and f.shown then
      texts[#texts + 1] = f.cells[3]:GetText()
      f.scripts.OnEnter(f)
    end
  end
  texts = table.concat(texts, "\n")
  assert(texts:find("134400:16|t |cnIQ1:|Hitem:10:", 1, true) and texts:find("Coin_01:16|t Gold", 1, true), texts)
  Eq(ns.RowLink({ key = "20+99" }), 20, "falls back to the base item") -- the fake game echoes the ID as the link
end)

local function Past(ns, key, result, hours, took, n, neutral)
  for _ = 1, n do table.insert(ns.db.outcomes, { t = W.now, key = key, result = result, hours = hours, took = took * 3600, neutral = neutral }) end
end

Test("listing time follows how fast an item sells", function()
  local function Best(unit, setup)
    local ns = Tagged({ SWORD, 1 })
    Deposits(1) if setup then setup(ns) end
    W.market[SWORD] = { { unit } } OpenAH() ns.StartSale("20") W.Advance(1)
    return ns.sale.duration, ns.sale.why, ns
  end
  local d, why = Best(1500) Eq(d, 3) assert(why:find("guess"))
  d, why = Best(1500, function(ns) Past(ns, "20", "Sold", 24, 1, 6) Past(ns, "20", "Expired", 24, 24, 2) end) Eq(d, 1) assert(why:find("about an hour"))
  d, why = Best(1500, function(ns) Past(ns, "20", "Sold", 24, 5, 6) Past(ns, "20", "Expired", 24, 24, 2) end) Eq(d, 2) assert(why:find("about 5 hours"))
  d, why = Best(900000, function(ns) Past(ns, "20", "Sold", 24, 1, 6) end) Eq(d, 3) assert(why:find("Small deposit"))
  local _, _, ns = Best(1500)
  ns.EditSale("duration", 1) ns.EditSale("unit", 1400) Eq(ns.sale.duration, 1, "your own pick stays") Eq(ns.sale.best, 3)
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
  Eq(ns.sale.neutral, true) Eq(ns.SaleSummary().total, 80750) assert(ns.SaleSummary().warning:find("at your faction's auction house"))
  W.market[SWORD] = { { 300000 } } ns.StartSale("20") W.Advance(1) Eq(ns.SaleSummary().warning, nil)
  ns.PostSale() W.Advance(1) Eq(ns.db.auctions[1].neutral, true)
  Past(ns, "20", "Sold", 24, 20, 1, true) Eq(ns.SoldWithin("20", 24), 0)
  Deposits(1) W.bags[1] = { id = SWORD, qty = 1 } ns.TagFromBags(W.Link(SWORD))
  W.market[SWORD] = { { 100000 } } ns.StartSale("20") W.Advance(1)
  assert(ns.SaleSummary().warning:find("at the neutral auction house"))
end)

local function Dep(name, id, qty, days, hours, kind) return { kind or "deposit", name, W.Link(id), qty, nil, nil, 0, 0, days, hours or 0 } end

Test("the bank's log is saved once per line, across visits", function()
  local ns = Reset()
  W.bank = { { id = ORE, qty = 20 } }
  local function Visit() OpenBank() W.Fire("GUILDBANKLOG_UPDATE") W.Fire("GUILDBANKLOG_UPDATE") CloseBank() return ns.Guild().log[1] end
  W.log = { Dep("Mirelle", ORE, 5, 1, 2), Dep("Mirelle", ORE, 5, 1, 2), Dep(nil, SWORD, 1, 0, 3) }
  W.moneyLog = { { "deposit", "Mirelle", 5000, 0, 0, 1, 0 }, { "repair", "Hrothgar", 70, 0, 0, 0, 2 } }
  Eq(#Visit(), 3)
  W.Advance(5 * 3600)
  W.log = { Dep("Mirelle", ORE, 5, 1, 7), Dep("Hrothgar", SWORD, 1, 0, 8), Dep("Hrothgar", SWORD, 1, 0, 1, "withdraw"), Dep("Mirelle", ORE, 5, 0, 0) }
  W.moneyLog = { { "repair", "Hrothgar", 70, 0, 0, 0, 7 }, { "withdraw", "Mirelle", 1, 0, 0, 0, 0 } }
  local log = Visit() Eq(#log, 5) Eq(log[3].name, "Hrothgar", "a late name is filled in") Eq(log[4].kind, "withdraw")
  Eq(#ns.Guild().moneyLog, 3) Eq(ns.Guild().tabs[1], "Tab 1")
  W.log = {} Eq(#Visit(), 5, "an empty answer loses nothing")
  local text = table.concat(ns.BuildExport(), "\n")
  assert(text:find("#sheet|Bank items", 1, true)) assert(text:find("|Hrothgar|Withdrew|Sword of Testing|1|Tab 1", 1, true)) assert(text:find("|Hrothgar|Repairs|0.0070", 1, true))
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

Test("report: donors, this period and all time, adding up to the profit", function()
  local ns = Reset() ns.Guild()
  local key = ns.GuildKey()
  local function Row(kind, donor, net, days, name) table.insert(ns.db.journal, { type = kind, side = "guild", guild = key, donor = donor, net = net,
    gross = net, qty = 2, name = name or "Copper Ore", t = W.now - days * 86400, fee = kind == "Lost deposit" and -net or nil }) end
  Row("Sale", "Mirelle Dawn", 5000, 30) Row("Sale", "Mirelle Dawn", 300, 1) Row("Sale", nil, 700, 1, "Mystery") Row("Lost deposit", "Hrothgar", -20, 1)
  assert(ns.DiscordReport("week"):find("BIG UPS TO\n +Mirelle Dawn\n=")) assert(not ns.DiscordReport("week"):find("Hrothgar"))
  ns.db.settings.reportDonors = true
  local text = ns.DiscordReport("week")
  assert(text:find("Mirelle Dawn +3s\n  2x Copper Ore\n  53s all time\n") and text:find("no idea who +7s\n  2x Mystery\n") and text:find("not sold yet +%-20c") and text:find("all of us, all time +59s 80c"), text)
  assert(text:find("GUILD MADE +9s 80c"))
  assert(not ns.DiscordReport("week", "personal"):find("BIG UPS"))
  for i = 1, 60 do Row("Sale", "Generous Person " .. i, 100 * i, 1, "Item with a fairly long name " .. i) end
  text = ns.DiscordReport("week") assert(#text <= 2000, #text) assert(text:find("%+ %d+ more"))
end)

local function Feed(faction, neutral) SweatyGuildAccountantFeed = { version = 1, t = W.now - 1800, faction = faction or {}, neutral = neutral or {} } end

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
  assert(ns.BetterAtNeutral("20", 1, 1000):find("Neutral")) Eq(Plain(ns.MarketLines("20")[1][2]), "10g each, 48 sold per day")
  W.market[SWORD] = { { 100000 } } OpenAH() ns.StartSale("20") W.Advance(1)
  assert(ns.SaleSummary().warning:find("neutral auction house"))
  Feed({ ["20"] = "100000,3,48,1440" }, { ["20"] = "300000,2,0,1440" })
  Eq(ns.BetterAtNeutral("20", 1, 1000), nil, "a high price nobody pays") Eq(ns.SaleSummary().warning, nil)
  Feed({ ["20+3+7"] = "5,1,0,0" }) Eq(ns.Market("20+7+3").price, 5) Eq(Plain(ns.MarketLines("20+7+3")[1][2]), "5c each, still counting sales")
  SweatyGuildAccountantFeed.t = W.now - 2 * 86400 Eq(ns.Market("20+3+7"), nil, "too old")
end)

Test("settings: keys are masked, saved apart, and never exported", function()
  local ns = Tagged({ ORE, 20 })
  ns.ShowTab("bank") W.OpenPage("Blizzard auction data")
  local boxes = {}
  for i = #W.frames, 1, -1 do if W.frames[i].scripts.OnEditFocusGained and #boxes < 2 then table.insert(boxes, 1, W.frames[i]) end end
  local function Type(box, text) box.scripts.OnEditFocusGained(box) Eq(box.text, "") box.text = text box.scripts.OnEditFocusLost(box) end
  Type(boxes[1], " abcdef123456 ") Type(boxes[2], "Secret999xyZ")
  Eq(SweatyGuildAccountantKeys.clientId, "abcdef123456") Eq(boxes[1].text, "a*********56") Eq(boxes[2].text, "S*********yZ")
  Type(boxes[2], "") Eq(SweatyGuildAccountantKeys.secret, "Secret999xyZ", "leaving it empty keeps the old one")
  Type(boxes[2], 'bad"key') Eq(SweatyGuildAccountantKeys.secret, "Secret999xyZ")
  boxes[2].scripts.OnEditFocusGained(boxes[2]) boxes[2].text = "Other1234567" boxes[2].scripts.OnEscapePressed(boxes[2]) boxes[2].scripts.OnEditFocusLost(boxes[2])
  Eq(boxes[2].text, "S*********yZ", "Escape changes nothing")
  local function Leaks(v) if type(v) == "table" then for _, x in pairs(v) do if Leaks(x) then return true end end return false end return tostring(v):find("Secret999", 1, true) ~= nil end
  Eq(Leaks(ns.db) or Leaks(ns.BuildExport()) or Leaks(W.prints), false)
  Eq(ns.HouseNumber("faction"), 124) ns.SetKey("faction", 123) Eq(ns.HouseNumber("faction"), 123)
end)

Test("settings fit other guilds, regions and factions", function()
  local ns = Reset() W.region, W.faction = 3, "Alliance" W.Fire("PLAYER_LOGIN")
  Eq(SweatyGuildAccountantKeys.region, "eu") Eq(SweatyGuildAccountantKeys.faction, 123) Eq(SweatyGuildAccountantKeys.neutral, 125)
  ns.SetKey("region", "kr") ns.SetKey("faction", 110) W.region, W.faction = nil, nil W.Fire("PLAYER_LOGIN")
  Eq(ns.Region(), "kr", "your pick stays") Eq(ns.HouseNumber("faction"), 110) W.OpenPage("Blizzard auction data")
  W.bank, W.reserve = { { id = ORE, qty = 20 } }, { { id = FLASK, qty = 5 } }
  OpenBank() Eq(ns.ScanBank()["30"], nil)
  ns.ShowTab("ledger") for _, f in ipairs(W.frames) do if f.shown and f.scripts.OnUpdate then for _ = 1, 30 do f.scripts.OnUpdate(f, 0.1) end end end
end)

Test("find my auction house, from the game's rules or your pick", function()
  local ns = Reset() W.Fire("PLAYER_LOGIN") Eq(ns.RealmType(), "RP PvP") Eq(ns.HouseName(ns.HouseNumber("faction")), "Horde, RP PvP") Eq(ns.HouseName(125), "Neutral, RP PvP")
  W.rules = {} Eq(ns.HouseNumber("faction"), 124, "a saved number stays") Eq(ns.FindHouses(), "Normal") Eq(ns.HouseNumber("faction"), 114) Eq(ns.HouseNumber("neutral"), 117)
  W.rules = { [214] = true } W.faction = "Alliance" Eq(ns.FindHouses(), "RP") Eq(ns.HouseNumber("faction"), 119) W.faction = nil
  W.rules = { [10] = true, [213] = true } Eq(ns.FindHouses(), "Hardcore") Eq(ns.HouseNumber("faction"), 115)
  W.rules = nil local rules = Enum.GameRule Enum.GameRule = nil SweatyGuildAccountantKeys = nil
  Eq(ns.FindHouses(), nil) Eq(ns.HouseNumber("faction"), nil, "no guessing") W.OpenPage("Blizzard auction data")
  Eq(ns.FindHouses("PvP"), "PvP") Eq(ns.HouseNumber("faction"), 113) Eq(ns.HouseNumber("neutral"), 116) Enum.GameRule = rules
  Eq(ns.ToolPath("Set up auction data.cmd"),
    [["C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\SweatyGuildAccountant_Data\Tools\Set up auction data.cmd"]])
end)

-- a few days of history at this price
local function History(ns, id, price)
  local days = {}
  for i = 1, 5 do days[math.floor(W.now / 86400) - i] = price end
  ns.db.prices[tostring(id)] = { link = W.Link(id), days = days }
end

Test("bait: skipped with history, a real drop isn't, and no history says so", function()
  local ns = Tagged({ ORE, 20 }) ns.db.settings.undercut = 0
  History(ns, ORE, 100)
  W.market[ORE] = { { 10, qty = 2 }, { 95, qty = 40 }, { 100, qty = 60 } }
  OpenAH() ns.ShowTab("sell") ns.StartSale("10") W.Advance(2)
  Eq(ns.sale.unit, 95) Eq(ns.sale.bait.unit, 10) Eq(ns.sale.bait.qty, 2) Eq(ns.SaleSummary().low, nil)
  ns.EditSale("unit", 10) ns.PostSale() Eq(#W.posts, 0, "asks first") assert(Plain(W.popup.text):find("real price is about 95c"), W.popup.text)
  W.Accept() W.Advance(2) Eq(W.posts[1].unit, 10)
  -- lots of units that low, or a price sliding down: that's the price now
  local function Unit(rows) local at = ns.RealPrice(W.Link(ORE), rows) return at and at.unit end
  Eq(Unit({ { unit = 10, qty = 200 }, { unit = 95, qty = 40 } }), 10) Eq(Unit({ { unit = 40, qty = 2 }, { unit = 60, qty = 5 }, { unit = 95, qty = 40 } }), 60)
  Eq(Unit({ { unit = 10, qty = 2, mine = true }, { unit = 95, qty = 40 } }), 10, "your own is never bait")
  Eq(Unit({ { unit = 10, qty = 1 } }), nil, "nothing but bait")
  ns.db.settings.ignoreBait = false Eq(Unit({ { unit = 10, qty = 2 }, { unit = 95, qty = 40 } }), 10)
  -- a real drop goes up without asking, all the way through the queue
  ns = Tagged({ ORE, 20 }) History(ns, ORE, 100) W.market[ORE] = { { 10, qty = 200 }, { 95, qty = 40 } } W.posts = {}
  OpenAH() ns.StartSale("10") W.Advance(2) Eq(ns.sale.bait, nil) ns.PostSale() W.Advance(2) Eq(#W.posts, 1)
  -- no history: say so
  ns = Tagged({ ORE, 20 }) W.market[ORE] = { { 10, qty = 1 }, { 95, qty = 4 } }
  OpenAH() ns.StartSale("10") W.Advance(2) local s = ns.SaleSummary() Eq(ns.sale.bait, "unsure") assert(s.warning:find("too little"), s.warning)
end)

Test("undercut: shows who's cheaper, but not your own listings or bait", function()
  local ns = Tagged({ ORE, 20 }) Deposits(1) W.market[ORE] = { { 100, qty = 50 } }
  OpenAH() ns.StartSale("10") W.Advance(1) ns.PostSale() W.Advance(3)
  local function Text() return Stages(ns) end
  W.market[ORE] = { { 95, true, qty = 20 }, { 100, qty = 50 } }
  local function Look() CloseAH() W.Advance(60) OpenAH() W.Advance(5) end
  Look() assert(Text():find("Listed"), Text())
  W.market[ORE] = { { 90, qty = 30 }, { 95, true, qty = 20 }, { 100, qty = 50 } }
  Look() assert(Text():find("Undercut"), Text()) Eq(ns.SellList()[1].cheaper.price, 90) assert(Plain(Text()):find("Undercut by 5c (30 cheaper)", 1, true), Plain(Text())) ns.ShowTab("sell")
  History(ns, ORE, 100) W.market[ORE] = { { 5, qty = 1 }, { 95, true, qty = 20 }, { 100, qty = 50 } }
  Look() assert(Plain(Text()):find("Bait? by 90c (1 cheaper)", 1, true), Plain(Text())) Eq(ns.SellList()[1].cheaper.bait, true)
  -- a real one above the bait still counts
  W.market[ORE] = { { 5, qty = 1 }, { 80, qty = 10 }, { 95, true, qty = 20 }, { 100, qty = 50 } }
  Look() Eq(ns.SellList()[1].cheaper.price, 80) Eq(ns.SellList()[1].cheaper.bait, nil)
  -- away from the auction house, Blizzard's data and Auctionator's next scan count too
  W.Advance(600) SweatyGuildAccountantFeed = { version = 1, t = W.now, faction = { ["10"] = "80,30,0,60" }, neutral = {} }
  Eq(ns.SellList()[1].cheaper.from, "Blizzard") SweatyGuildAccountantFeed.faction["10"] = "5,1,0,60" Eq(ns.SellList()[1].cheaper.bait, true)
  SweatyGuildAccountantFeed = nil W.Advance(60)
  Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function() return 85 end, GetAuctionAgeByItemLink = function() return 0 end } } }
  ns.NoteScans() W.Advance(1) Eq(Plain(ns.SellList()[1].text), "Undercut by 10c") Eq(ns.SellList()[1].cheaper.price, 85) Eq(ns.SellList()[1].cheaper.from, "Auctionator") Auctionator = W.auctionator
end)

Test("bait: the edges", function()
  local ns = Reset() History(ns, ORE, 100)
  local function Judge(rows) local real, bait = ns.RealPrice(W.Link(ORE), rows) return real and real.unit, type(bait) == "table" and bait.qty or bait end
  local function Check(what, rows, unit, bait) local u, b = Judge(rows) Eq(u, unit, what) Eq(b, bait, what .. ", bait") end
  Check("nothing listed", {}, nil, nil)
  Check("a few well below the next", { { unit = 70, qty = 2 }, { unit = 100, qty = 40 } }, 100, 2)
  Check("a few just below the next", { { unit = 85, qty = 2 }, { unit = 100, qty = 40 } }, 85, nil)
  Check("more than 5 percent", { { unit = 70, qty = 3 }, { unit = 100, qty = 40 } }, 70, nil)
  Check("cheap, but what it normally goes for", { { unit = 85, qty = 1 }, { unit = 300, qty = 40 } }, 85, nil)
  Check("only one, a bit low", { { unit = 60, qty = 1 } }, 60, nil)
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
  ns.db.prices["10"] = nil
  Check("no history, few listed", { { unit = 5, qty = 1 }, { unit = 100, qty = 8 } }, 5, "unsure")
  Check("no history, enough listed", { { unit = 5, qty = 1 }, { unit = 100, qty = 9 } }, 100, 1)
  Check("no history, no gap", { { unit = 85, qty = 1 }, { unit = 100, qty = 40 } }, 85, nil)
  Check("dreamfoil", { { unit = 2350, qty = 1 }, { unit = 3731, qty = 747 } }, 3731, 1)
  Check("no history, one listing", { { unit = 5, qty = 1 } }, 5, nil)
  -- one day of our own prices is enough once Blizzard's data agrees
  ns.db.prices["10"] = { link = W.Link(ORE), days = { [math.floor(W.now / 86400) - 1] = 100 } } Eq(ns.NormalPrice(W.Link(ORE)), nil)
  SweatyGuildAccountantFeed = { version = 1, t = W.now, faction = { ["10"] = "90,30,0,60" }, neutral = {} }
  Eq(ns.NormalPrice(W.Link(ORE)), 90) Check("two sources", { { unit = 5, qty = 1 }, { unit = 100, qty = 40 } }, 100, 1)
end)

Test("bait: gear, the queue, and a stored price that is bait", function()
  local ns = Tagged({ SWORD, 1 }, { ORE, 20 }) ns.db.settings.undercut = 0 Deposits(1)
  History(ns, SWORD, 9000) History(ns, ORE, 100)
  W.market = { [SWORD] = { { 1200 }, { 9000 }, { 9500 } }, [ORE] = { { 10, qty = 1 }, { 100, qty = 30 } } }
  OpenAH() ns.ShowTab("sell") ns.SellAll() W.Advance(2)
  local seen = {}
  for _ = 1, 2 do seen[ns.sale.key] = ns.sale.unit ns.PostSale() Eq(W.popup, nil, "a real price doesn't ask") W.Advance(3) end
  Eq(seen["20"], 9000) Eq(seen["10"], 100) Eq(ns.run, nil) Eq(#W.posts, 2)
  -- the last scan caught the bait and the auction house doesn't answer
  ns = Tagged({ ORE, 20 }) ns.db.settings.undercut = 0 Deposits(1) History(ns, ORE, 100) W.market = {}
  Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function() return 10 end, GetAuctionAgeByItemLink = function() return 1 end } } }
  local search = C_AuctionHouse.SendSearchQuery C_AuctionHouse.SendSearchQuery = function() end
  OpenAH() ns.StartSale("10") W.Advance(12) Eq(ns.sale.unit, 10) ns.PostSale() Eq(#W.posts, 0) assert(W.popup.text:find("real price"))
  -- changed your mind while it asked: the answer is for the old price
  ns.EditSale("unit", 12) W.Accept() Eq(#W.posts, 0)
  -- switched off, nothing asks
  ns.db.settings.ignoreBait = false ns.PostSale() Eq(#W.posts, 1)
  C_AuctionHouse.SendSearchQuery, Auctionator = search, W.auctionator
end)

Test("undercut: gear and the neutral house", function()
  local ns = Tagged({ SWORD, 1 }) Deposits(5) W.market[SWORD] = { { 9000 } }
  OpenAH() ns.StartSale("20") W.Advance(1) ns.PostSale() W.Advance(3) Eq(ns.db.auctions[1].neutral, true)
  ns.db.houses = {} W.Advance(60)
  SweatyGuildAccountantFeed = { version = 1, t = W.now, faction = { ["20"] = "2000,3,0,60" }, neutral = { ["20"] = "8800,3,0,60" } }
  Eq(ns.SellList()[1].cheaper, nil, "the faction house doesn't matter") SweatyGuildAccountantFeed.neutral["20"] = "8000,3,0,60" Eq(ns.SellList()[1].cheaper.price, 8000)
  SweatyGuildAccountantFeed = nil
  local other = "|Hitem:20::::::::38:1485::1:1:12724:|h[Sword of Testing of the Falcon]|h"
  W.market[SWORD] = { { 3000, false, other }, { 8550, true } } CloseAH() W.Advance(60) OpenAH() W.Advance(4) Eq(ns.SellList()[1].cheaper, nil, "another bonus is another item")
  W.market[SWORD] = { { 7000 }, { 8550, true } } CloseAH() W.Advance(60) OpenAH() W.Advance(4) Eq(ns.SellList()[1].cheaper.price, 7000)
  -- the tooltip says who
  W.frames = {} ns.RedrawWindow() ns.ShowTab("sell") local said = {} local add = GameTooltip.AddLine
  GameTooltip.AddLine = function(_, l) said[#said + 1] = l end
  for _, f in ipairs(W.frames) do if f.item and f.item.cheaper and f.scripts.OnEnter then f.scripts.OnEnter(f) end end GameTooltip.AddLine = add
  assert(Plain(table.concat(said, " ")):find("1 cheaper. Lowest is 70s"), table.concat(said, " "))
end)

-- the newest frame with this text, or its label next to it
local function Named(text)
  for i = #W.frames, 1, -1 do if W.frames[i].text == text and W.frames[i].scripts.OnClick then return W.frames[i] end end
  error("no button " .. text)
end

-- 17 at 10s, 7 at 29s and 8 at 35s under ours at 47s 49c
local function Cheap(ns)
  W.market[ORE] = { { 1000, qty = 17 }, { 2900, qty = 7 }, { 3500, qty = 8 }, { 4749, true, qty = 17 }, { 5000, qty = 40 } }
  CloseAH() W.Advance(60) OpenAH() W.Advance(5) ns.ShowTab("sell")
end
local function OursAt4749(vendor)
  local ns = Tagged({ ORE, 17 }) ns.db.settings.undercut = 0 Deposits(1) History(ns, ORE, 5000)
  W.market[ORE] = { { 4749, qty = 1 }, { 5000, qty = 40 } }
  OpenAH() ns.StartSale("10") W.Advance(2) ns.PostSale() W.Advance(3) Eq(ns.db.auctions[1].unit, 4749)
  return ns
end
local function RowFrame() for i = #W.frames, 1, -1 do local f = W.frames[i] if f.item and f.tint and f.shown then return f end end end

local function Hover()
  local said, one, two = {}, GameTooltip.AddLine, GameTooltip.AddDoubleLine
  GameTooltip.AddLine = function(_, l) said[#said + 1] = l end
  GameTooltip.AddDoubleLine = function(_, l, r) said[#said + 1] = l .. "=" .. r end
  local row = RowFrame() row.scripts.OnEnter(row) GameTooltip.AddLine, GameTooltip.AddDoubleLine = one, two
  local text = table.concat(said, "\n"):gsub("^|cff%x%x%x%x%x%x", "")
  return Plain(text)
end

Test("undercut: a pile at 10s is real, not bait, and lights up the row", function()
  local ns = OursAt4749() W.frames = {} ns.RedrawWindow() Cheap(ns)
  local item = ns.SellList()[1] Eq(Plain(item.text), "Undercut by 37s 49c (32 cheaper)") Eq(item.cheaper.bait, nil)
  Eq(#item.cheaper.tiers, 3) Eq(item.cheaper.tiers[2].qty, 7) Eq(item.cheaper.tiers[3].unit, 3500)
  local row = RowFrame() Eq(row.tint.shown, true) Eq(row.relist.shown, true) Eq(row.tint.color[2], 0.45, "orange")
  Eq(item.cheaper.level, "huge") assert(Hover():find("Red: 32 cheaper. Lowest is 10s each. Yours won't likely sell at 47s 49c.", 1, true), Hover())
  assert(Hover():find("17 listed at=10s", 1, true), Hover()) assert(row.cells[4].text:find("^|cffff4040") and not row.cells[4].text:find("cffc7c7cf"), "all red")
  -- one at 10s is probably bait: yellow
  W.market[ORE] = { { 1000, qty = 1 }, { 4749, true, qty = 17 }, { 5000, qty = 40 } }
  CloseAH() W.Advance(60) OpenAH() W.Advance(5) ns.Refresh()
  Eq(Plain(ns.SellList()[1].text), "Bait? by 37s 49c (1 cheaper)") Eq(RowFrame().tint.color[2], 0.85, "yellow") assert(Hover():find("Yellow: 1 cheaper. Lowest is 10s each. Could be bait"), Hover())
  -- a few copper is a normal market: quiet, as long as it should sell
  W.market[ORE] = { { 4740, qty = 10 }, { 4749, true, qty = 17 }, { 5000, qty = 40 } }
  CloseAH() W.Advance(60) OpenAH() W.Advance(5) ns.Refresh()
  Eq(ns.SellList()[1].cheaper.level, "small") Eq(Plain(ns.SellList()[1].text), "Undercut by 9c (10 cheaper)") Eq(RowFrame().tint.shown, false) Eq(RowFrame().relist.shown, true)
  assert(RowFrame().cells[4].text:find("^|cff66ff66")) assert(Hover():find("Green: 10 cheaper. Lowest is 47s 40c each. Only a little below yours."), Hover())
  SweatyGuildAccountantFeed = { version = 1, t = W.now - 3600, faction = { ["10"] = "4740,67,500,1440" }, neutral = {} }
  ns.Refresh() assert(Hover():find("Green: 10 cheaper, about 500 sell per day. Lowest is 47s 40c each. Yours will likely still sell.", 1, true), Hover())
  SweatyGuildAccountantFeed.faction["10"] = "4740,67,2,1440" Eq(ns.SellList()[1].cheaper.level, "real", "a few copper, but it won't sell in time")
  SweatyGuildAccountantFeed = nil
  W.market[ORE] = { { 4200, qty = 10 }, { 4749, true, qty = 17 }, { 5000, qty = 40 } }
  CloseAH() W.Advance(60) OpenAH() W.Advance(5) ns.Refresh() Eq(ns.SellList()[1].cheaper.level, "real") Eq(RowFrame().tint.color[2], 0.45)
  -- chat says it once, and only for a real one
  local n = 0 for _, p in ipairs(W.prints) do if p:find("Undercut on 1 item") then n = n + 1 end end Eq(n, 2, "once, and again after it was fine")
  W.market[ORE] = { { 4749, true, qty = 17 }, { 5000, qty = 40 } }
  CloseAH() W.Advance(60) OpenAH() W.Advance(5) ns.Refresh() Eq(ns.SellList()[1].cheaper, nil) Eq(RowFrame().tint.shown, false)
end)

Test("cancel and relist: three steps, first in line, at the new price", function()
  local ns = OursAt4749() Cheap(ns)
  W.bags[2] = { id = SWORD, qty = 1 } ns.TagFromBags(W.Link(SWORD)) W.market[SWORD] = { { 9000 } }
  local deposit = ns.db.auctions[1].deposit
  local function Row() for _, i in ipairs(ns.SellList()) do if i.key == "10" then return i end end end
  W.popup = nil ns.Relist(Row())
  local text = Plain(W.popup.text) assert(text:find("lose the " .. ns.Money(deposit) .. " deposit", 1, true), text)
  assert(text:find("New price: about 10s each, was 47s 49c", 1, true), text) Eq(#W.owned, 1, "asks first")
  W.popup.accept = nil W.Accept() Eq(Row().text, "1 of 3, Cancelling") W.Advance(1)
  Eq(#W.owned, 0) Eq(Row().text, "2 of 3, Get from mail") Eq(ns.OnHold("10"), false)
  -- opening the mailbox takes it out
  W.BackMail("cancelled", "Copper Ore", 17) Mail() W.Advance(1) Eq(#W.inbox, 0)
  Eq(Row().text, "3 of 3, Ready to post") Eq(ns.Queue()[1], "10") Eq(#ns.Queue(), 2)
  W.market[ORE] = { { 1000, qty = 17 }, { 2900, qty = 7 } }
  ns.SellAll() W.Advance(2) Eq(ns.sale.key, "10") Eq(ns.sale.unit, 1000) ns.PostSale() W.Advance(3)
  Eq(Row().stage, "listed") Eq(ns.Relisting("10"), false) Eq(-ns.OwedToGuild(), deposit, "the lost deposit is booked once")
end)

Test("relist: only takes what you relist, and forgets a cancel that never happened", function()
  local ns = OursAt4749() W.BackMail("cancelled", "Sword of Testing", 1) W.BackMail("expired", "Copper Ore", 3)
  Mail() W.Advance(1) Eq(#W.inbox, 2)
  Cheap(ns) local cancel = C_AuctionHouse.CancelAuction C_AuctionHouse.CancelAuction = function() end
  ns.Relist(ns.SellList()[1]) W.Accept() C_AuctionHouse.CancelAuction = cancel
  Eq(ns.SellList()[1].text, "1 of 3, Cancelling") CloseAH() assert(Plain(ns.SellList()[1].text):find("Undercut"))
  -- undercut no more: nothing to relist
  W.popup = nil ns.Relist({ auction = 12345 }) Eq(W.popup, nil)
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
  ns.Refresh() Named("Check for undercuts"):Click() W.Advance(5) assert(W.prints[#W.prints]:find("Undercut on 2 items"), W.prints[#W.prints])
  local texts = {} for _, r in ipairs(ns.SellList()) do texts[#texts + 1] = Plain(r.text) end
  assert(table.concat(texts, "|"):find("Undercut by 10s (1 cheaper)", 1, true), table.concat(texts, "|"))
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
  CloseAH() W.Advance(60) W.throttled = true OpenAH() W.Advance(10) Eq(sent, 1) W.throttled = nil W.Fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY") W.Advance(4) Eq(sent, 2)
  -- somebody else already looked it up: no need to ask again
  CloseAH() W.Advance(60) C_AuctionHouse.SendBrowseQuery() OpenAH() W.Advance(0.5)
  W.Fire("COMMODITY_SEARCH_RESULTS_UPDATED", ORE) W.Advance(15) Eq(sent, 2)
  C_AuctionHouse.SendSearchQuery = search
end)

Test("relist: tells you when waiting or a vendor is better", function()
  local ns = OursAt4749() Cheap(ns) local a = ns.db.auctions[1]
  local function Best(price, level, chance) return ns.RelistAdvice(a, 17, { price = price, level = level or "huge", chance = chance }).best end
  Eq(Best(1000), "relist") Eq(Best(1000, "bait"), "bait") Eq(Best(4700, "small"), "wait") Eq(Best(5), "vendor")
  Eq(Best(1000, "huge", 0.31), "wait") Eq(Best(1000, "huge", 0.2), "relist") Eq(ns.RelistAdvice(a, 17, { price = 1000 }).net, 16150)
  -- 32 cheaper and our 17: 500 a day goes through that, 5 a day doesn't
  SweatyGuildAccountantFeed = { version = 1, t = a.t - 60, faction = { ["10"] = "1000,32,500,1440" }, neutral = {} }
  local c = ns.Undercut(a) Eq(c.ahead, 32) assert(c.chance > 0.9)
  SweatyGuildAccountantFeed.faction["10"] = "1000,32,5,1440" c = ns.Undercut(a) assert(c.chance > 0 and c.chance < 0.25, c.chance)
  ns.Relist(ns.SellList()[1]) assert(W.popup.text:find("Chance yours still sells") and W.popup.text:find("Relist: yours likely")) SweatyGuildAccountantFeed = nil
  assert(not W.popup.text:find("within the hour")) a.relisted = true ns.Relist(ns.SellList()[1]) assert(W.popup.text:find("within the hour"))
  a.ends = W.now + 3600 Eq(Best(1000), "wait", "nearly over anyway")
end)

Test("limits: yours count right away, pairs stay in order, and reset brings back ours", function()
  local ns = OursAt4749() Cheap(ns) W.market = {} local limits = ns.db.settings.limits
  local function Level() return ns.SellList()[1].cheaper.level end
  Eq(Level(), "huge") ns.SetLimit("red", 80) Eq(Level(), "real") ns.SetLimit("green", 79) Eq(Level(), "small")
  ns.SetLimit("red", 60) Eq(limits.green, 59, "red takes green along") ns.SetLimit("green", 90) Eq(limits.red, 91)
  ns.SetLimit("maybe", 80) Eq(limits.likely, 81) ns.SetLimit("likely", 10) Eq(limits.maybe, 9) Eq(limits.baitUnits, 5)
  -- each bait limit
  local function Real(rows) return ns.RealPrice(W.Link(ORE), rows).unit end
  local few, near, share = { { unit = 1000, qty = 6 }, { unit = 5000, qty = 60 } }, { { unit = 4400, qty = 1 }, { unit = 5000, qty = 60 } }, { { unit = 3000, qty = 6 }, { unit = 5000, qty = 60 } }
  Eq(Real(few), 1000) ns.SetLimit("baitUnits", 6) Eq(Real(few), 5000)
  Eq(Real(near), 4400) ns.SetLimit("baitNext", 10) Eq(Real(near), 5000)
  Eq(Real(share), 3000) ns.SetLimit("baitNormal", 30) Eq(Real(share), 5000) ns.SetLimit("baitNormal", 50) ns.SetLimit("baitShare", 10) Eq(Real(share), 5000)
  -- the sliders move along too, and stay in range
  for _, l in ipairs(ns.LIMITS) do
    local c = W.Control(l[4]) for _, n in ipairs({ c.options.low, c.options.high }) do c.setting.SetValue(n) Eq(ns.db.settings.limits[l[1]], n) end
    for id, n in pairs(ns.db.settings.limits) do for _, o in ipairs(ns.LIMITS) do if o[1] == id then assert(n >= o[2] and n <= o[3], id .. " " .. n) end end end
    Eq(c.options.format(5.0001), l[5]:format(5))
  end
  W.Control("Green up to").setting.SetValue(40.0001) W.Control("Red over").setting.SetValue(20) Eq(ns.db.settings.limits.green, 19) Eq(W.Control("Green up to").setting.shown, 19)
  W.Control("Reset to defaults").click() limits = ns.db.settings.limits Eq(W.Control("Red over").setting.shown, 25)
  Eq(limits.green, 5) Eq(limits.red, 25) Eq(limits.baitNext, 20) Eq(limits.baitNormal, 50) Eq(limits.baitUnits, 5) Eq(limits.baitShare, 5) Eq(limits.high, 3) Eq(limits.likely, 70) Eq(limits.maybe, 30) Eq(Level(), "huge")
  ns.SetLimit("high", 9) ns = Load(ns.db) Eq(ns.db.settings.limits.high, 9, "kept") Eq(ns.db.settings.limits.red, 25)
  ns.ResetLimits() Eq(ns.db.settings.limits.high, 3) ns.SetLimit("high", 9) ns.ResetLimits() Eq(ns.db.settings.limits.high, 3, "defaults stay ours")
end)

Test("settings: in the game's own menu, and the window comes back after", function()
  local ns = Tagged({ ORE, 20 }) W.Fire("PLAYER_LOGIN") ns.db.settings.undercut = 5 local saved = ns.db.settings
  Eq(W.settings.listed, true) Eq(W.settings.name, "Sweaty Guild Accountant")
  W.Control("Undercut by").setting.SetValue(12.0001) Eq(saved.undercut, 12) SlashCmdList.SWEATYGUILDACCOUNTANT("undercut 7") Eq(W.Control("Undercut by").setting.shown, 7)
  W.Control("Ignore bait prices").setting.SetValue(false) Eq(saved.ignoreBait, false)
  W.Control("Minimap button").setting.SetValue(false) Eq(SweatyGuildAccountantMinimapButton.shown, false) SlashCmdList.SWEATYGUILDACCOUNTANT("minimap") Eq(W.Control("Minimap button").setting.shown, true)
  Eq(pcall(W.Control, "Match DaylightUI"), false, "not installed")
  -- the cog, a right-click on the coin and /sweaty settings all open it
  ns.ShowTab("ledger") SettingsPanel:Hide() SlashCmdList.SWEATYGUILDACCOUNTANT("settings") Eq(SettingsPanel.shown, true) Eq(SweatyGuildAccountantFrame.shown, false)
  -- the game closes one window when its settings close, or opens its menu when there's none
  SettingsPanel:Hide() SettingsPanel.scripts.OnHide(SettingsPanel) Eq(SweatyGuildAccountantFrame.shown, true, "something to close") SweatyGuildAccountantFrame:Hide()
  W.Advance(0) Eq(SweatyGuildAccountantFrame.shown, true) SweatyGuildAccountantFrame:Hide()
  SweatyGuildAccountantMinimapButton.scripts.OnClick(nil, "RightButton") Eq(SettingsPanel.shown, true)
  SettingsPanel:Hide() SettingsPanel.scripts.OnHide(SettingsPanel) W.Advance(0) Eq(SweatyGuildAccountantFrame.shown, false, "it was closed")
  W.combat = true ns.OpenSettings() W.combat = nil Eq(SettingsPanel.shown, false) assert(W.prints[#W.prints]:find("combat"))
end)

Test("the game's Defaults button never unprotects a bank tab", function()
  local ns = Reset() ns.db.settings.undercut = 5
  W.frames = {} W.OpenPage("Protected bank tabs") local boxes = {}
  for _, f in ipairs(W.frames) do if f.scripts.OnClick then boxes[#boxes + 1] = f end end
  Eq(#boxes, 8) for _, box in ipairs(boxes) do Eq(box.shown, false) end
  W.bank, W.reserve = { { id = ORE, qty = 20 } }, { { id = FLASK, qty = 5 } } OpenBank() W.OpenPage("Protected bank tabs")
  Eq(boxes[1].checked, false) Eq(boxes[2].checked, true) Eq(boxes[2].name.text, "Reserve") Eq(boxes[3].shown, false)
  local function Tick(box, on) box.checked = on box.scripts.OnClick(box) end
  Tick(boxes[1], true) Eq(ns.KnownTabs()[1].protected, true)
  for _, s in pairs(W.settings.all) do s.Default() end
  Eq(ns.KnownTabs()[1].protected, true) Eq(ns.KnownTabs()[2].protected, true) Eq(ns.db.settings.undercut, 3) Eq(ns.db.settings.limits.red, 25)
  Tick(boxes[1], false) Eq(ns.KnownTabs()[1].protected, false)
end)

Test("chance to sell: color, reason, and a question mark without data", function()
  local ns = OursAt4749() W.frames = {} ns.RedrawWindow() ns.ShowTab("sell") W.Advance(1)
  local a, key = ns.db.auctions[1], ns.db.auctions[1].key
  local function Cell() ns.Refresh() return RowFrame().cells[5].text end
  Eq(Cell(), "|cff9d9d9d?|r") assert(Hover():find("too few sales to tell")) Eq(a.chance, nil)
  -- 24 hours left and 17 units: 48, 12 and 2 sold per day
  local function Sold(perDay) SweatyGuildAccountantFeed = { version = 1, t = a.t - 60, faction = { [key] = "4749,17," .. perDay .. ",1440" }, neutral = {} } a.ends = W.now + 86400 end
  Sold(48) Eq(Cell(), "|cff66ff6694%|r") Sold(12) Eq(Cell(), "|cffff993351%|r") Sold(2) Eq(Cell(), "|cffff404011%|r")
  assert(Hover():find("Chance some of it sells=86%", 1, true) and Hover():find("Sold per day=2.0", 1, true) and Hover():find("Going by=24 hours of sales data", 1, true), Hover())
  -- less time left, or cheaper ones first: less of a chance
  Sold(48) a.ends = W.now + 6 * 3600 Eq(Cell(), "|cffff993351%|r") a.ends = W.now + 86400
  Eq(math.floor(ns.SellChance(a, 31).chance * 100), 63) a.sold = 16 assert(ns.SellChance(a, 0).chance >= 0.99) a.sold = 0
  ns.SetLimit("likely", 95) Eq(Cell(), "|cffff993394%|r") ns.ResetLimits()
  -- no data: your own sales, three or more, and only while nobody is cheaper
  SweatyGuildAccountantFeed = nil
  Past(ns, key, "Sold", 24, 24, 2) Eq(Cell(), "|cff9d9d9d?|r")
  Past(ns, key, "Sold", 24, 24, 1) Eq(Cell(), "|cffff993363%|r") assert(Hover():find("your last 3 sales")) Eq(ns.SellChance(a, 1), nil)
end)

Test("chance to sell: learns from what really sold", function()
  local ns = OursAt4749() local a = ns.db.auctions[1]
  SweatyGuildAccountantFeed = { version = 1, t = a.t - 60, faction = { ["10"] = "4749,17,12,1440" }, neutral = {} }
  local first = ns.SellChance(a, 0).chance Eq(a.chance, first)
  for i = 1, 10 do ns.db.chances[i] = { t = W.now, chance = 0.5, sold = false } end
  local lower = ns.SellChance(a, 0) Eq(lower.chance, first * 0.5) assert(lower.from:find("adjusted by 10 of your auctions")) Eq(a.chance, first, "the first guess stays")
  for i = 1, 10 do ns.db.chances[i].sold = true end assert(math.abs(ns.SellChance(a, 0).chance - math.min(0.99, first * 1.5)) < 1e-9)
  -- written down when an auction ends: sold, ran out, but not when you cancel
  ns.db.chances = {} W.SaleMail("Copper Ore", 17, 17 * 4749, 4036, a.deposit) Mail() Eq(#ns.db.auctions, 0) Eq(#ns.db.chances, 1) Eq(ns.db.chances[1].sold, true) Eq(ns.db.chances[1].chance, first)
  ns = OursAt4749() ns.db.auctions[1].chance = 0.4 W.Advance(90000) W.BackMail("expired", "Copper Ore", 17) Mail() Eq(#ns.db.chances, 1) Eq(ns.db.chances[1].sold, false)
  ns = OursAt4749() ns.db.auctions[1].chance = 0.4 ns.Unsell(ns.SellList()[1]) W.Accept() W.Advance(1) W.BackMail("cancelled", "Copper Ore", 17) Mail() Eq(#ns.db.auctions, 0) Eq(#ns.db.chances, 0)
  SweatyGuildAccountantFeed = nil
end)

Test("the icon is there, in a size the game can read", function()
  local toc = io.open(ADDON_DIR .. "/SweatyGuildAccountant.toc") local path = toc:read("*a"):match("IconTexture: Interface\\AddOns\\SweatyGuildAccountant\\(%S+)") toc:close()
  local file = assert(io.open(ADDON_DIR .. "/" .. path .. ".tga", "rb")) local head = file:read(18) local size = file:seek("end") file:close()
  Eq(head:byte(3), 2, "not compressed") Eq(head:byte(13) + head:byte(14) * 256, 64) Eq(head:byte(15) + head:byte(16) * 256, 64) Eq(head:byte(17), 32) assert(size >= 18 + 64 * 64 * 4)
end)

Test("coins in the game, plain text in the report", function()
  local ns = Reset() Eq(Plain(ns.Coins(123456)), "12g 34s 56c") Eq(ns.Money(123456), "12g 34s 56c") Eq(Plain(ns.Coins(-50)), "-50c") Eq(Plain(ns.Coins(0)), "0c")
  ns = OursAt4749() assert(not ns.DiscordReport("week"):find("coin%-")) assert(not table.concat(ns.BuildExport(), "\n"):find("coin%-"))
  -- one money column: after the cut, with the cut next to it
  W.frames = {} ns.RedrawWindow() ns.ShowTab("sell") W.Advance(1)
  local cell = (RowFrame().cells[6].text:gsub("|cff9d9d9d", "|cffeda55f")) assert(Plain(cell):find("7g 66s 96c.* %(%-.-40s 37c"), Plain(cell))
end)

Test("settings: every button does what it says", function()
  W.frames = {}
  local ns = Reset() W.Fire("PLAYER_LOGIN") W.bank, W.reserve = { { id = ORE, qty = 20 } }, {} OpenBank() CloseBank() W.OpenPage("Blizzard auction data")
  Named("EU"):Click() Eq(ns.Region(), "eu") Named("Hardcore"):Click() Eq(ns.HouseNumber("faction"), 115) Eq(ns.HouseNumber("neutral"), 118)
  Named("Find my auction house"):Click() Eq(ns.HouseNumber("faction"), 124) Eq(ns.HouseNumber("neutral"), 125)
  ns.SetKey("clientId", "abc") ns.SetKey("secret", "def") Named("Forget keys"):Click() Eq(SweatyGuildAccountantKeys.clientId, nil) Eq(SweatyGuildAccountantKeys.secret, nil) Eq(ns.HouseNumber("faction"), 124)
  -- the copy box opens with everything selected
  local function Copied(button)
    Named(button):Click()
    local box = { SetMaxLetters = function() end, SetText = function(b, t) b.text = t end, SetFocus = function(b) b.focus = true end, HighlightText = function(b) b.all = true end }
    StaticPopupDialogs[W.popup.which].OnShow({ GetEditBox = function() return box end }, W.popup.data)
    Eq(box.focus and box.all, true) return box.text
  end
  for button, file in pairs({ ["Copy setup path"] = "Set up auction data.cmd", ['Copy "run it now" path'] = "Get auction data now.cmd", ["Copy spreadsheet path"] = "Export ledger.cmd" }) do
    local text = Copied(button) Eq(text, ns.ToolPath(file)) assert(text:find('^"C:\\.*"$'), text)
    local f = assert(io.open(ADDON_DIR .. "_Data/Tools/" .. file), file .. " is gone") f:close()
  end
  Eq(Copied("Copy key website"), "https://develop.battle.net/access/clients")
end)

Test("the queue says where prices go", function()
  local ns = Tagged({ ORE, 20 }) OpenAH() ns.ShowTab("sell")
  local function Said(text) for _, t in ipairs(W.texts) do if type(t.text) == "string" and t.text:find(text, 1, true) then return true end end return false end
  W.texts = {} ns.db.settings.undercut = 0 ns.RedrawWindow() ns.Refresh() Eq(Said("Prices match the lowest."), true)
  W.texts = {} ns.db.settings.undercut = 5 ns.RedrawWindow() ns.Refresh() Eq(Said("Prices go 5% below the lowest."), true)
end)

Test("slash commands", function()
  local ns = Tagged() local Slash = SlashCmdList.SWEATYGUILDACCOUNTANT
  W.bags[1] = { id = ORE, qty = 20 } Slash("tag " .. W.Link(ORE) .. " 5") Eq(ns.InHand("10"), 5)
  Slash("tag") assert(W.prints[#W.prints]:find("Usage")) Slash("paid nope") assert(W.prints[#W.prints]:find("Usage"))
  Slash("paid 1.5") Eq(ns.OwedToGuild(), -15000) Slash("nonsense") assert(W.prints[#W.prints]:find("/sweaty"))
end)

Test("unsell: not when it can't be cancelled or somebody bid", function()
  local ns = Tagged({ ORE, 20 }) W.market[ORE] = { { 100 } } OpenAH() ns.StartSale("10") W.Advance(1) ns.PostSale() W.Advance(2)
  local can = C_AuctionHouse.CanCancelAuction C_AuctionHouse.CanCancelAuction = function() return false end
  ns.Unsell(ns.SellList()[1]) Eq(W.popup, nil) assert(W.prints[#W.prints]:find("can't cancel")) C_AuctionHouse.CanCancelAuction = can
  W.bidCost = 500 ns.Unsell(ns.SellList()[1]) Eq(W.popup, nil) assert(W.prints[#W.prints]:find("bid on it")) Eq(#W.owned, 1)
end)

Test("the auction house says something sold or ran out", function()
  local ns = Tagged({ SWORD, 1 }) W.market[SWORD] = { { 9000 } } OpenAH() ns.StartSale("20") W.Advance(1) ns.PostSale() W.Advance(2) CloseAH()
  local id = ns.db.auctions[1].id
  W.Fire("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION", 4, nil, id) assert(Stages(ns):find("Sold (gold on the way)", 1, true), Stages(ns)) Eq(ns.OwedToGuild(), 0)
  ns.db.auctions[1].soldSoon = nil ns.db.auctions[1].ends = W.now
  W.Fire("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION", 5, nil, id) assert(Stages(ns):find("Expired (check your mail)", 1, true), Stages(ns))
end)

Test("paying the guild: two clicks, and nothing is booked if the gold stays", function()
  W.frames = {}
  local ns = Tagged() SlashCmdList.SWEATYGUILDACCOUNTANT("paid 1") ns.db.journal[1].net = 0
  local ledger = ns.OwedToGuild ns.OwedToGuild = function() return 5000 end
  ns.PayGuild() assert(W.prints[#W.prints]:find("Open the guild bank"))
  OpenBank() local rows, deposit = #ns.db.journal, DepositGuildBankMoney DepositGuildBankMoney = function() end
  ns.PayGuild() W.Advance(6) Eq(#ns.db.journal, rows) assert(W.prints[#W.prints]:find("Nothing was recorded")) DepositGuildBankMoney = deposit
  W.money = 10 ns.PayGuild() assert(W.prints[#W.prints]:find("only have")) ns.OwedToGuild = ledger
end)

Test("any number of tabs can be protected", function()
  W.frames = {}
  local ns = Reset() ns.db.settings.autoTag = true Eq(#ns.KnownTabs(), 0)
  W.bank, W.reserve = { { id = ORE, qty = 20 } }, { { id = FLASK, qty = 5 } }
  OpenBank()
  local tabs = ns.KnownTabs() Eq(#tabs, 2) Eq(tabs[1].protected, false) Eq(tabs[2].protected, true, "a tab named reserve")
  ns.ProtectTab(1, true) Eq(next(ns.ScanBank()), nil) Eq(ns.ScanBank(true)["10"].qty, 20)
  AutoStoreGuildBankItem(1, 1) W.Advance(5) Eq(#ns.Guild().lots, 0, "protected while the bank was open")
  W.Deposit(1) W.Advance(5)
  ns.ProtectTab(1, false) ns.ProtectTab(2, false) Eq(ns.ScanBank()["30"].qty, 5) Eq(ns.ScanBank()["10"].qty, 20)
  CloseBank() OpenBank() Eq(ns.KnownTabs()[2].protected, false, "your pick stays")
  AutoStoreGuildBankItem(2, 1) W.Advance(5) Eq(#ns.Guild().lots, 1)
end)

Test("the one reserve tab of older versions stays protected", function()
  local ns = Reset() W.reserve = {}
  local db = ns.db db.version, db.settings.reserve, db.settings.undercut = 4, "raid", 5
  local guild = ns.Guild() guild.tabs, guild.hiddenTabs, guild.showReserve = { "Tab 1", "Raid ", "Misc" }, { [3] = true }, true
  ns = Load(db) guild = ns.Guild()
  Eq(ns.db.version, 5) Eq(guild.protected[2], true) Eq(guild.protected[1], nil) Eq(guild.flipped[3], true) Eq(guild.showReserve, nil)
  Eq(ns.db.settings.reserve, nil) Eq(ns.db.settings.undercut, 5, "a saved undercut stays") Eq(Load(nil).db.settings.undercut, 3)
end)

Test("taking items out by hand is logged, and putting them back too", function()
  local ns = Reset() ns.db.settings.autoTag = false
  local function Rows() local t = {} for _, r in ipairs(ns.db.journal) do t[#t + 1] = r.type .. " " .. r.qty end return table.concat(t, ", ") end
  W.bank, W.reserve = { { id = ORE, qty = 20 } }, { { id = FLASK, qty = 5 } }
  W.log = { Dep("Mirelle", ORE, 20, 1) }
  OpenBank() W.Fire("GUILDBANKLOG_UPDATE")
  AutoStoreGuildBankItem(1, 1) W.Advance(5) Eq(Rows(), "Withdrawn 20") Eq(ns.db.journal[1].donor, "Mirelle") Eq(#ns.Guild().lots, 0)
  W.Deposit(1) W.Advance(5) Eq(Rows(), "Withdrawn 20, Put back 20")
  W.bags[3] = { id = SWORD, qty = 1 } W.Fire("BAG_UPDATE_DELAYED") W.Advance(5) W.Deposit(3) W.Advance(5) Eq(#ns.db.journal, 2, "a new donation isn't a put-back")
  AutoStoreGuildBankItem(2, 1) W.Advance(5) Eq(ns.db.journal[3].note, "From a protected tab") Eq(#ns.Guild().lots, 0)
  AutoStoreGuildBankItem(1, 1) W.Advance(5) ns.TagFromBags(W.Link(ORE)) W.Deposit(2) W.Advance(5)
  Eq(Rows(), "Withdrawn 20, Put back 20, Withdrawn 5, Withdrawn 20, Taken 20, Returned 20")
  Eq(ns.OwedToGuild(), 0) ns.DiscordReport("all") ns.BuildExport() ns.ShowTab("ledger")
end)

Test("a sale whose item hasn't loaded is booked once, under its name", function()
  local ns = Tagged({ ORE, 20 }) PostOre(20, 100)
  W.SaleMail("Copper Ore", 20, 2000, 100, 200) local mail = W.inbox[1]
  mail.invoice[2], mail.subject = "", "Auction successful: " Mail() Eq(#ns.db.seenMail, 0)
  mail.invoice[2] = "Copper Ore" W.Advance(1.5) Eq(ns.OwedToGuild(), 1900)
  mail.invoice[2], mail.subject = "", "Auction successful: Copper Ore (20)" ns = Load(ns.db) Mail() W.Advance(5) Eq(ns.OwedToGuild(), 1900)
  Eq(#ns.db.seenMail, 1) Eq(ns.Totals("personal").sales, 0)
end)

-- a stand-in with the calls DaylightUI's API.md documents, and nothing else
local function FakeDaylight(broken)
  local made = {}
  local function Make(kind) return function(parent, text)
    if broken == kind then error("changed") end
    made[kind] = (made[kind] or 0) + 1
    local w = CreateFrame("Button", nil, parent)
    w.text = w:CreateFontString() w.text:SetText(type(text) == "string" and text or "") w.kind, w.parent = kind, parent
    return w
  end end
  local function With(kind, add) return function(...) local w = Make(kind)(...) add(w, ...) return w end end
  local API = { major = 1, minor = 32, Skin = function() made.Skin = true end, Text = Make("Text"),
    Button = With("Button", function(b) function b.SetOff(off) b:SetEnabled(not off) end end),
    Close = Make("Close"), Rule = Make("Rule"), MainButton = function(b) made.main = made.main or b end,
    Tab = With("Tab", function(b) function b.Pick(on) b.picked = on end end),
    Chip = With("Chip", function(b) function b.SetOn(on) b.on = on end end),
    Switch = With("Switch", function(b) function b.SetOn(on) b.on = on end end),
    Input = With("Input", function(b, _, o) function b.Type(t) b:SetText(t) o.onChange(tostring(t)) end end),
    Money = With("Money", function(b) b.c = 0 function b.Set(c) b.c = c end function b.Copper() return b.c end made.money = b end),
    Scroll = With("Scroll", function(b) function b.Update() end end),
    Colors = function() return { VALUE = { 1, 1, 1 }, LABEL = { 1, 1, 1 }, OFF = { 1, 1, 1 } } end,
    Font = function() return "font" end, On = function() end }
  DaylightUI = { API = API }
  return made
end

Test("the minimap button opens the window, and can be hidden", function()
  local ns = Reset() W.Fire("PLAYER_LOGIN") local own = SweatyGuildAccountantMinimapButton
  Eq(own.shown, true) own.scripts.OnEnter(own) own:Click() Eq(SweatyGuildAccountantFrame.shown, true) own:Click() Eq(SweatyGuildAccountantFrame.shown, false)
  W.cursor = { 0, 50 } own.scripts.OnDragStart() own.scripts.OnUpdate() own.scripts.OnDragStop() Eq(ns.db.settings.minimap.minimapPos, 90)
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
  W.Control("Match DaylightUI").setting.SetValue(false) Eq(ns.db.settings.daylight, false) W.Control("Match DaylightUI").setting.SetValue(true)
  W.market = { [ORE] = { { 100 } }, [SWORD] = { { 9000 } } }
  OpenAH() for _, id in ipairs({ "bank", "ledger", "report", "sell" }) do ns.ShowTab(id) end W.OpenPage("Blizzard auction data")
  ns.StartSale("10") W.Advance(1) ns.Refresh()
  Eq(made.money.c, 95) made.money.scripts.OnUpdate() Eq(ns.sale.edited, nil, "filling isn't typing")
  made.money.c = 80 made.money.scripts.OnUpdate() Eq(ns.sale.unit, 80)
  made.main:Click() W.Advance(1) Eq(W.posts[1].unit, 80)
  for _, f in ipairs(W.frames) do if f.scripts.OnEnter then f.scripts.OnEnter(f) end end
  local switches = {}
  for _, f in ipairs(W.frames) do if f.kind == "Switch" then table.insert(switches, f) end end
  local held for _, f in ipairs(switches) do if f.parent and f.parent.item and f.parent.item.key == "20" then held = f end end
  Eq(held.checked, true) held:Click() Eq(ns.OnHold("20"), true)
  DaylightUI = nil
end)

Test("works with only Auctionator, no helper and no keys", function()
  W.alone, W.frames = true, {}
  local ok, err = pcall(function()
    local ns = Tagged({ ORE, 20 }) W.Fire("PLAYER_LOGIN") Deposits(1) W.market = { [ORE] = { { 100 } } }
    Eq(SweatyGuildAccountantKeys, nil) Eq(ns.Worth(W.Link(ORE)).now, nil)
    for _, id in ipairs({ "bank", "ledger", "report", "sell" }) do ns.ShowTab(id) end W.OpenPage("Blizzard auction data")
    for _, f in ipairs(W.frames) do if type(f.text) == "string" and (f.text:find("^Get new") or f.text:find("^Reload for")) then Eq(f.shown, false, "no button for data") end end
    OpenAH() ns.StartSale("10") W.Advance(2) Eq(ns.sale.unit, 95) ns.PostSale() W.Advance(2) Eq(W.posts[1].unit, 95)
    W.SaleMail("Copper Ore", 20, 1900, 95, ns.db.auctions[1].deposit) Mail() Eq(ns.OwedToGuild(), 1805)
  end)
  W.alone = nil
  if not ok then error(err, 0) end
end)

Test("clicking another item always opens it, also while one is being posted", function()
  local ns = Tagged({ ORE, 20 }, { SWORD, 1 }, { FLASK, 5 })
  W.market = { [ORE] = { { 100 } }, [SWORD] = { { 9000 } }, [FLASK] = { { 500 } } } OpenAH() ns.ShowTab("sell")
  W.frames = {} ns.RedrawWindow() ns.Refresh()
  local function Click(key) for _, f in ipairs(W.frames) do if f.item and f.item.key == key and f.scripts.OnClick then f.scripts.OnClick(f) return end end error("no row " .. key) end
  Click("20") Eq(ns.sale.key, "20") Click("10") Eq(ns.sale.key, "10") ns.CancelSale()
  ns.SellAll() W.Advance(2) local first = ns.sale.key W.silent = true ns.PostSale() Eq(ns.sale.state, "posting")
  local other = first == "20" and "10" or "20"
  Click(other) Eq(ns.sale.key, other) ns.EditSale("unit", 77) Eq(ns.sale.unit, 77) Eq(ns.SaleSummary().canPost, false, "one at a time")
  W.Fire("AUCTION_HOUSE_AUCTION_CREATED", 9001) Eq(ns.sale.key, other, "stays on the one you opened") Eq(ns.run.listed, 1)
  W.silent = nil W.Advance(2) Eq(ns.SaleSummary().canPost, true) ns.PostSale() W.Accept() W.Advance(2) Eq(#ns.db.auctions, 2) Eq(ns.RunStep(), 3)
  -- one that is never confirmed frees the panel, and stays in the queue
  W.silent = true ns.PostSale() ns.SkipSale() Eq(ns.sale, nil) W.Advance(11) W.silent = nil
  Click("30") W.Advance(2) ns.PostSale() W.Advance(2) Eq(#ns.db.auctions, 3)
end)

Test("the queue goes past what a vendor pays more for", function()
  local ns = Tagged({ ORE, 20 }, { SWORD, 1 }, { FLASK, 5 })
  W.market = { [ORE] = { { 100 } }, [SWORD] = { { 900 } }, [FLASK] = { { 150 } } } OpenAH()
  ns.SellAll() W.Advance(6) Eq(ns.sale.key, "10", "past both, without a click")
  ns.PostSale() W.Advance(2) Eq(ns.run, nil) Eq(ns.sale, nil) Eq(#ns.db.auctions, 1)
  assert(W.prints[#W.prints]:find("vendor pays more for 2"))
  assert(Stages(ns):find("1 Sword of Testing: Vendor pays more; 5 Flask of Tests: Vendor pays more")) Eq(#ns.Queue(), 0)
  ns.ShowTab("sell") ns.StartSale("20") W.Advance(2) Eq(ns.sale.key, "20", "opened on purpose") Eq(ns.SaleSummary().canPost, true) ns.CancelSale()
  W.market[SWORD] = { { 9000 } } ns.StartSale("20") W.Advance(2) ns.CancelSale() Eq(#ns.Queue(), 1, "worth listing again")
end)

Test("striking an item crosses out its history, and restoring brings it back", function()
  local ns = Reset() ns.db.settings.autoTag = false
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
  -- listed right now: strike it from To sell
  ns.ShowTab("sell") W.Advance(1)
  for _, f in ipairs(W.frames) do if f.item and f.strike and f.item.stage == "listed" then f.strike:Click() end end
  assert(W.popup.text:find("Cross 1 x") and W.popup.text:find("auction stays up"), W.popup.text)
  Eq(#ns.Guild().lots, 1, "asks first") W.Accept()
  Eq(#ns.Guild().lots, 0) Eq(#ns.db.auctions, 1) Eq(ns.OwedToGuild(), 0) Eq(#ns.SellList(), 0)
  local listed = 0 for _, r in ipairs(ns.db.journal) do if r.type == "Listed" and r.side == "personal" then listed = listed + 1 end end Eq(listed, 1)
  assert(not ns.DiscordReport("week"):find("Sword")) 
  -- it comes back, is listed again and sells: all of it yours
  W.BackMail("expired", "Sword of Testing", 1) W.Advance(25 * 3600) Mail() Eq(#ns.db.auctions, 0) List(8000) Eq(#ns.SellList(), 0) Eq(ns.db.auctions[1].guild, nil)
  W.SaleMail("Sword of Testing", 1, 8000, 400, 50) Mail()
  Eq(ns.OwedToGuild(), 0) Eq(ns.Totals("personal").net, 7600 - 50)
  local out = table.concat(ns.BuildExport(), "\n") assert(out:find("Struck: Listed|Sword of Testing|1||||||", 1, true))
  -- restore it from the ledger
  ns.ShowTab("ledger") W.Advance(1)
  for _, f in ipairs(W.frames) do if f.item and f.strike and f.item.row and f.item.row.struck then f.strike:Click() break end end
  Check(false, 7600 - 100) Eq(ns.OwedToGuild(), 7500) Eq(Lot(ns, 1).sold, 1) Eq(Lot(ns, 1).fees, 100) Eq(#ns.Guild().struck, 0)
  local n = 0 for _, r in ipairs(ns.db.journal) do if r.type == "Listed" then n = n + 1 end end Eq(n, 3, "no doubles")
  -- already paid: the dialog says so
  W.money = 1e6 OpenBank() ns.PayGuild() W.Advance(6) CloseBank() Eq(ns.OwedToGuild(), 0) ns.ShowTab("ledger") W.Advance(1)
  for _, f in ipairs(W.frames) do if f.item and f.strike and f.item.row and f.item.row.type == "Sale" and f.item.row.side == "guild" then f.strike:Click() break end end
  assert(W.popup.text:find("already paid the guild") and Plain(W.popup.text):find("75s")) W.Accept() Eq(ns.OwedToGuild(), -7500)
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
  local ns = Reset() ns.db.settings.autoTag = false
  W.bank = { { id = ORE, qty = 20 } }
  OpenBank() AutoStoreGuildBankItem(1, 1) W.Advance(3) CloseBank()
  local r = ns.db.journal[1] ns.Strike(r) Eq(r.struck, true) Eq(next(ns.Guild().withdrawn), nil)
  ns.Restore(r) Eq(r.struck, nil) Eq(ns.Guild().withdrawn["10"].qty, 20)
end)

Test("new auction data comes in without a reload", function()
  local ns = Reset() Feed({ ["20"] = "6000,3,1,600" }) ns.ShowTab("sell")
  W.spares = {} for i = 1, 8 do W.spares["SweatyGuildAccountant_Data" .. i] = true end
  local function Left() local n = 0 for _, fresh in pairs(W.spares) do if fresh then n = n + 1 end end return n end
  local function Said(text) assert(W.prints[#W.prints]:find(text), W.prints[#W.prints]) end
  local reloads = 0 ReloadUI = function() reloads = reloads + 1 end
  SweatyGuildAccountantFeedStatus = { t = W.now - 60, text = "" }
  ns.GetNewData() Said("No newer") Eq(Left(), 7)
  W.fetched = function() SweatyGuildAccountantFeed = { version = 1, t = W.now - 600, faction = { ["20"] = "7000,3,1,600" }, neutral = {} } end
  ns.GetNewData() Said("10 minutes old") Eq(ns.Market("20").price, 7000) Eq(Left(), 6)
  W.Advance(2 * 3600) OpenAH() Eq(Left(), 5, "by itself")
  OpenAH() Eq(Left(), 5, "still fresh")
  W.fetched = nil for i = 1, 5 do W.Advance(3 * 3600) OpenAH() end Eq(Left(), 3, "the last three are for the button")
  ns.GetNewData() Said("hasn't run lately") ns.GetNewData() ns.GetNewData() Eq(reloads, 0) ns.GetNewData() Eq(reloads, 1)
  W.spares, SweatyGuildAccountantFeed, SweatyGuildAccountantFeedStatus = nil, nil, nil
end)

Test("switching DaylightUI's look redraws the open window", function()
  local made = FakeDaylight() local ns = Reset() ns.ShowTab("ledger")
  local n = made.Tab SlashCmdList.SWEATYGUILDACCOUNTANT("daylight off") Eq(made.Tab, n) ns.ShowTab("sell")
  SlashCmdList.SWEATYGUILDACCOUNTANT("daylight on") Eq(made.Tab, 2 * n) DaylightUI = nil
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
W.items[HEAL] = { "Healing Potion", 1, 12, 5, 10, 0, 1, 22 } W.items[HEAL2] = { "Greater Healing Potion", 1, 21, 5, 10, 0, 1, 31 }
W.items[MANA] = { "Mana Potion", 1, 22, 5, 10, 0, 1, 32 } W.items[PLAN] = { "Plans: Copper Helm", 2, 0, 1, 10, 9, 4, 10 }
W.items[HERB] = { "Peacebloom", 1, 0, 20, 10, 7, 9, 5 } W.items[HELM] = { "Copper Helm", 1, 5, 1, 10, 4, 4, 10, "INVTYPE_HEAD" }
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
  return { [1] = { id = HERB, qty = 20 }, [2] = { id = MANA, qty = 5 }, [3] = { id = PLAN, qty = 1 }, [9] = { id = HEAL, qty = 2 }, [20] = { id = HEAL2, qty = 5 },
    [33] = { id = HEAL, qty = 4 }, [50] = { id = HELM, qty = 1 }, [92] = { id = HERB, qty = 3 }, [98] = { id = ORE, qty = 7 } }
end

Test("sorting gives each kind its own column on the right, and leaves the books alone", function()
  local ns = Reset() W.bank = MessyTab() local before = Counts(W.bank) OpenBank()
  local preview = ns.SortPreview(1)
  SortIt(ns) W.Advance(60)
  Eq(Picture(W.bank), table.concat({ "..........hpoa", "..........h.f.", "..........H.f.", "..........m...", "..............", "..............", ".............." }, "\n"))
  Eq(W.bank[71].qty, 5) Eq(W.bank[72].qty, 1, "half stacks are joined") SameCounts(before, W.bank) Eq(W.moves, preview.moves)
  for slot = 1, 98 do Eq(preview.plan[slot] and preview.plan[slot].key, W.bank[slot] and tostring(W.bank[slot].id), "as the preview said, slot " .. slot) end
  Eq(ns.Sorting(), nil) assert(W.prints[#W.prints]:find("Tab 1 is sorted")) Eq(ns.SortPreview(1).moves, 0)
  Eq(#ns.Guild().lots, 0) Eq(#ns.db.journal, 0) Eq(W.cursor, nil)
  W.bags = { { id = HEAL, qty = 1 } } W.Deposit(1) W.Advance(5) Eq(W.bank[1].id, HEAL, "new things land on the left") Eq(#ns.db.journal, 0)
end)

Test("any tab can be sorted, however full and mixed up", function()
  local ns = Reset() OpenBank()
  math.randomseed(7)
  local ids = {}
  for id = 200, 260 do
    ids[#ids + 1] = id
    W.items[id] = { "Thing " .. id % 9 .. " of " .. id, 1, 0, ({ 1, 5, 20 })[id % 3 + 1], 1, ({ 0, 2, 4, 7, 7, 9, 15, 3, 1 })[id % 9 + 1], id % 13, id % 60 }
  end
  for round = 1, 16 do
    W.bank, W.moves = {}, 0
    local kinds, full = math.random(1, #ids), round % 4 == 0 and 1 or math.random()
    for slot = 1, 98 do
      local id = ids[math.random(1, kinds)]
      if math.random() <= full then W.bank[slot] = { id = id, qty = math.random() < 0.5 and W.items[id][4] or math.random(1, W.items[id][4]) } end
    end
    local before, stacks = Counts(W.bank), 0
    for _ in pairs(W.bank) do stacks = stacks + 1 end
    local moves = ns.SortPreview(1).moves
    SortIt(ns) W.Advance(200)
    Eq(ns.Sorting(), nil) SameCounts(before, W.bank) Eq(ns.SortPreview(1).moves, 0, "round " .. round) assert(W.moves <= moves + 3, W.moves .. " moves instead of " .. moves) assert(moves <= 2 * stacks)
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
  local ns = Reset() OpenBank() W.bank = {}
  -- all 14 kinds, one of each
  for i, kind in ipairs({ { 0, 1 }, { 0, 2 }, { 0, 4 }, { 0, 5 }, { 0, 7 }, { 0, 6 }, { 0, 0 }, { 9, 1 }, { 7, 9 }, { 2, 1 }, { 4, 1 }, { 1, 0 }, { 15, 0 }, { 12, 0 } }) do
    W.items[300 + i] = { "Kind " .. i, 1, 0, 1, 1, kind[1], kind[2] } W.bank[i] = { id = 300 + i, qty = 1 }
  end
  local p = ns.SortPreview(1) Eq(#p.legend, 14) Eq(p.legend[1].name, "Potions") Eq(p.legend[8].name, "Recipes") Eq(p.legend[14].name, "Quest, raid and keys")
  local columns, recipe = {}, nil
  for slot, item in pairs(p.plan) do local c = math.ceil(slot / 7) columns[c] = (columns[c] or 0) + 1 if item.group == "Recipes" then recipe = c end end
  Eq(columns[1], nil) Eq(columns[2], nil) assert(columns[3] and columns[14]) Eq(columns[recipe], 1, "recipes keep their own")
end)

Test("protected tabs, and ones your rank can't use, are not sorted", function()
  local ns = Reset() W.bank, W.reserve = {}, MessyTab() OpenBank()
  SortIt(ns, 2) W.Advance(20) Eq(W.moves, 0) assert(W.prints[#W.prints]:find("Protected"))
  W.reserve, W.bank, W.noDeposit = nil, MessyTab(), true SortIt(ns) Eq(ns.Sorting(), nil) assert(W.prints[#W.prints]:find("rank"))
  W.noDeposit, W.remaining = nil, 0 SortIt(ns) Eq(ns.Sorting(), nil) W.remaining = nil
  CloseBank() SortIt(ns) Eq(ns.Sorting(), nil) Eq(W.moves, 0)
end)

Test("sorting one tab leaves the others alone", function()
  local ns = Reset() W.bank, W.reserve = MessyTab(), MessyTab() OpenBank() ns.ProtectTab(2, false)
  local before = Picture(W.reserve) SortIt(ns) W.Advance(60) Eq(Picture(W.reserve), before)
  before = Picture(W.bank) SortIt(ns, 2) W.Advance(60) Eq(Picture(W.reserve), before) Eq(Picture(W.bank), before)
end)

Test("what you take out while it sorts still goes to To sell", function()
  local ns = Reset() W.bank = MessyTab() OpenBank() SortIt(ns) W.Advance(1)
  ns.TakeToSell({ key = tostring(HELM), link = W.Link(HELM) }) Eq(W.bags[1], nil, "Sell waits its turn")
  local slot for s, item in pairs(W.bank) do if item.id == HELM and not item.locked then slot = s end end
  AutoStoreGuildBankItem(1, slot) W.Advance(60)
  Eq(ns.Sorting(), nil) Eq(#ns.Guild().lots, 1) Eq(ns.InHand(tostring(HELM)), 1) Eq(ns.SortPreview(1).moves, 0)
  Eq(#ns.db.journal, 1)
end)

Test("somebody else can use the tab while it sorts", function()
  local ns = Reset() W.bank = MessyTab() OpenBank() SortIt(ns) W.Advance(1)
  for slot = 1, 98 do if not W.bank[slot] then W.bank[slot] = { id = MANA, qty = 3 } break end end
  W.Advance(1) for slot = 1, 98 do local s = W.bank[slot] if s and s.id == HERB and not s.locked then W.bank[slot] = nil break end end
  W.Advance(60) Eq(ns.Sorting(), nil) Eq(ns.SortPreview(1).moves, 0) Eq(#ns.db.journal, 0) Eq(#ns.Guild().lots, 0)
end)

Test("sorting stops when the bank closes, or when you say so", function()
  local ns = Reset() W.bank = MessyTab() local before = Counts(W.bank) OpenBank() SortIt(ns) W.Advance(1) CloseBank()
  Eq(ns.Sorting(), nil) local moves = W.moves W.Advance(20) Eq(W.moves, moves) SameCounts(before, W.bank)
  OpenBank() SortIt(ns) W.Advance(1) ns.StopSort("x") moves = W.moves W.Advance(20) Eq(W.moves, moves) Eq(#ns.db.journal, 0)
  SortIt(ns) W.Advance(1) ns.ProtectTab(1, true) Eq(ns.Sorting(), nil) ns.ProtectTab(1, false)
  SortIt(ns) W.Advance(60) Eq(ns.SortPreview(1).moves, 0)
end)

Test("a slow bank gets time, a stuck one doesn't get asked forever", function()
  local ns = Reset() W.bank = MessyTab() OpenBank() W.lag = 2.5 SortIt(ns) W.Advance(120) Eq(ns.SortPreview(1).moves, 0)
  W.bank, W.lag, W.bankRefuses = MessyTab(), nil, true SortIt(ns) W.Advance(120)
  Eq(ns.Sorting(), nil) assert(W.prints[#W.prints]:find("isn't answering"))
end)

Test("stacks that refuse to join don't hold up the rest", function()
  local ns = Reset() W.bank = MessyTab() W.bank[9].sticky, W.bank[33].sticky = true, true OpenBank() SortIt(ns) W.Advance(120)
  Eq(ns.Sorting(), nil) assert(W.prints[#W.prints]:find("is sorted")) Eq(W.bank[71].id, HEAL) Eq(W.bank[72].id, HEAL) Eq(W.bank[73].id, HEAL2)
end)

Test("the bank limits how fast you can move things: it offers the item again until the bank takes it", function()
  for _, limit in ipairs({ { burst = 4, seconds = 1 }, { burst = 1, seconds = 1.25 }, { burst = 3, seconds = 0.4 }, { burst = 3, seconds = 1, swallow = true },
    { burst = 9, seconds = 0.4, late = true }, { burst = 3, seconds = 1, unlock = 0.4 } }) do
    local ns = Reset() W.bank = {} for i = 1, 40 do W.bank[i] = { id = ({ HEAL, PLAN, HERB, HELM, ORE, MANA })[i % 6 + 1], qty = 1 } end
    for _, id in ipairs({ 701, 702, 703 }) do W.items[id] = { "Plans: " .. id, 2, 0, 1, 10, 9, 4, id } W.bank[id - 640] = { id = id, qty = 1 } end
    local before = Counts(W.bank) OpenBank() local moves = ns.SortPreview(1).moves W.limit = limit
    local start = W.now SortIt(ns) while ns.Sorting() and W.now - start < 300 do W.Advance(0.1) end
    Eq(ns.SortPreview(1).moves, 0, "sorted") SameCounts(before, W.bank) Eq(W.cursor, nil) assert(W.prints[#W.prints]:find("is sorted"))
    local best = math.max(0, W.moves - limit.burst) * limit.seconds
    assert(W.moves <= moves + 3) assert(W.now - start < (limit.late and W.moves or best) * 1.25 + 2, ("%.0fs, the bank allows %.0fs"):format(W.now - start, best))
  end
end)

Test("nothing ever gets deleted: we never ask for it, and sorting never leaves an item on the cursor", function()
  local toc = io.open(ADDON_DIR .. "/SweatyGuildAccountant.toc"):read("*a") local files = 0
  for name in toc:gmatch("[%w_\\]+%.lua") do
    files = files + 1 local code = io.open(ADDON_DIR .. "/" .. name:gsub("\\", "/")):read("*a")
    for _, bad in ipairs({ "DeleteCursorItem", "DELETE_ITEM", "DELETE_GOOD", "DeleteItem", "DestroyItem" }) do assert(not code:find(bad), name .. " has " .. bad) end
  end
  assert(files > 5)
  -- every way it can end: refused, too fast, closed, combat, stopped by hand
  local function Ends(set, stop)
    local ns = Reset() W.bank = MessyTab() local before = Counts(W.bank) OpenBank() set() SortIt(ns)
    for i = 1, 400 do W.Advance(0.1) Eq(W.cursor, nil) if i == 15 and stop then stop(ns) end end
    W.combat = nil Eq(ns.Sorting(), nil) SameCounts(before, W.bank)
  end
  Ends(function() W.bankRefuses = true end) W.bankRefuses = nil
  Ends(function() W.limit = { burst = 2, seconds = 1 } end) Ends(function() W.limit = { burst = 2, seconds = 1 } end, CloseBank)
  Ends(function() W.limit = { burst = 2, seconds = 1 } end, function() W.combat = true end) Ends(function() end, function(ns) ns.StopSort("x") end)
end)

Test("sorting shows the tab in the bank's own window, stops in combat and tells you on the page", function()
  local ns = Reset() W.bank, W.reserve = MessyTab(), MessyTab() OpenBank() ns.ProtectTab(2, false)
  SortIt(ns, 2) Eq(W.currentTab, 2) W.Advance(1) W.combat = true W.Advance(1) W.combat = nil Eq(ns.Sorting(), nil) Eq(W.cursor, nil)
  Eq(ns.SortNote(2, false), "Can't sort in combat.") Eq(ns.SortNote(1, false), nil) Eq(ns.SortNote(2, true), nil)
  W.texts, W.frames = {}, {} ns.RedrawWindow() ns.ShowTab("sort") local seen for _, t in ipairs(W.texts) do if type(t.text) == "string" and t.text:find("move.*%. Can't sort in combat") then seen = true end end assert(seen, "the page says why")
  SortIt(ns, 2) Eq(ns.SortNote(2, false), nil) W.Advance(60) Eq(ns.SortPreview(2).moves, 0)
end)

Test("groups go where you drag them, and stay there", function()
  local ns = Reset() W.bank = MessyTab() OpenBank() W.frames = {} ns.RedrawWindow() ns.ShowTab("sort")
  local function Legend() local names = {} for i, g in ipairs(ns.SortPreview(1).legend) do names[i] = g.name end return table.concat(names, ", ") end
  local function Drag(from, to)
    local function Find(name) for _, f in ipairs(W.frames) do if f.scripts.OnDragStart and f.item and f.item.group == name and f.shown then return f end end end
    local a, b = Find(from), to and Find(to)
    if b then b.IsMouseOver = function() return true end end
    a.scripts.OnDragStart(a) a.scripts.OnDragStop(a) if b then b.IsMouseOver = nil end W.Advance(1)
  end
  local default = "Potions, Recipes, Trade goods, Armor" Eq(Legend(), default)
  Drag("Armor", "Potions") Eq(Legend(), "Armor, Potions, Recipes, Trade goods") Drag("Potions", "Trade goods") Eq(Legend(), "Armor, Recipes, Trade goods, Potions")
  Drag("Recipes") Eq(Legend(), "Armor, Recipes, Trade goods, Potions", "dropped on nothing")
  Eq(ns.SortPreview(1).plan[71].group, "Armor", "the preview follows")
  SortIt(ns) W.Advance(1) Drag("Recipes", "Armor") W.Advance(60) Eq(Picture(W.bank):sub(1, 14), "..........apoh", "not while it sorts")
  local saved = ns.db CloseBank() saved.settings.sortOrder[1] = "Gone" ns = Load(saved) OpenBank()
  Eq(Legend(), "Recipes, Trade goods, Potions, Armor", "one it lost goes last") ns.ResetGroups() Eq(Legend(), default) Eq(saved.settings.sortOrder, nil)
end)

Test("trade goods stay together, quest and raid stuff gets its own spot", function()
  local ns = Reset() W.bank = {} local CORE, KEY, COIN, JUNK = 17011, 602, 603, 604
  W.items[600] = { "Heavy Leather", 1, 0, 20, 10, 7, 6 } W.items[601] = { "Silk Cloth", 1, 0, 20, 10, 7, 5 } W.items[605] = { "Citrine", 2, 0, 20, 10, 3, 0 }
  W.items[CORE] = { "Lava Core", 3, 0, 10, 1, 7, 0 } W.items[KEY] = { "Dull Iron Key", 1, 0, 1, 0, 13, 0 } W.items[COIN] = { "Zulian Coin", 2, 0, 20, 0, 12, 0 }
  W.items[JUNK] = { "Odd Feather", 1, 0, 20, 0, 15, 0, 1, "", 4 }
  for i, id in ipairs({ 600, CORE, 601, KEY, HERB, COIN, ORE, JUNK, 605 }) do W.bank[i * 5] = { id = id, qty = 1 } end
  OpenBank() W.frames = {} ns.RedrawWindow() ns.ShowTab("sort")
  local function Groups() local n = {} for i, g in ipairs(ns.SortPreview(1).legend) do n[i] = g.name .. " " .. g.stacks end return table.concat(n, ", ") end
  local function Click(id, button) for _, f in ipairs(W.frames) do if f.item and f.item.key == tostring(id) then f.scripts.OnClick(f, button) return end end error("not on the page") end
  Eq(Groups(), "Trade goods 5, Quest, raid and keys 4") Eq(ns.SortPreview(1).plan[92].key, tostring(CORE))
  Click(600, "RightButton") Eq(Groups(), "Trade goods 4, Quest, raid and keys 5") ns.Refresh()
  Click(CORE, "RightButton") Eq(Groups(), "Trade goods 5, Quest, raid and keys 4") ns.Refresh() Click(COIN, "RightButton")
  Eq(Groups(), "Trade goods 5, Everything else 1, Quest, raid and keys 3") Eq(ns.db.settings.special[CORE], false) ns.Refresh()
  Click(600, "RightButton") Eq(ns.db.settings.special[600], nil, "back to normal") Eq(Groups(), "Trade goods 6, Everything else 1, Quest, raid and keys 2")
  local saved = ns.db ns = Load(saved) OpenBank() Eq(Groups(), "Trade goods 6, Everything else 1, Quest, raid and keys 2", "it remembers")
  SortIt(ns) W.Advance(1) ns.ToggleSpecial(W.Link(CORE)) Eq(ns.db.settings.special[CORE], false, "not while it sorts") W.Advance(60) Eq(ns.SortPreview(1).moves, 0)
end)

Test("inside a group it goes by rarity, value or type", function()
  local ns = Reset() W.bank = {}
  for i, t in ipairs({ { "Greater Healing Potion", 1, 40, 31 }, { "Healing Potion", 1, 10, 22 }, { "Mana Potion", 3, 20, 32 }, { "Rage Potion", 2, 90, 12 } }) do
    W.items[400 + i] = { t[1], t[2], 0, 5, t[3], 0, 1, t[4] } W.bank[i * 9] = { id = 400 + i, qty = 5 }
  end
  OpenBank() ns.ShowTab("sort")
  local function Ids() local p, ids = ns.SortPreview(1), {} for i = 1, 4 do ids[i] = p.plan[91 + i].key:sub(3) end return table.concat(ids) end
  Eq(ns.db.settings.sortBy, "Rarity") Eq(Ids(), "3421", "rarest first, then what it does, then its level")
  ns.SetSortBy("Value") Eq(Ids(), "4132") ns.SetSortBy("Type") Eq(Ids(), "2134")
  Auctionator.API.v1.GetAuctionPriceByItemLink = function(_, link) return link:find("item:402") and 500 or nil end ns.SetSortBy("Value")
  Eq(Ids():sub(1, 1), "2", "the auction house pays more") Auctionator.API.v1.GetAuctionPriceByItemLink = function() end
  SortIt(ns) ns.SetSortBy("Type") Eq(ns.db.settings.sortBy, "Value", "not while it sorts") W.Advance(60) Eq(ns.SortPreview(1).moves, 0)
end)

Test("the Sort bank page shows the tab before and after", function()
  local function Words(f) return type(f.text) == "table" and f.text.text or f.text end -- DaylightUI's buttons keep theirs a level deeper
  local function Shows(text)
    for _, list in ipairs({ W.texts, W.frames }) do
      for _, t in ipairs(list) do if type(Words(t)) == "string" and Words(t):find(text, 1, true) then return end end
    end
    error("nothing says " .. text, 2)
  end
  for _, daylight in ipairs({ false, true }) do
    if daylight then FakeDaylight() end
    local ns = Reset() W.bank, W.reserve = MessyTab(), { { id = FLASK, qty = 5 } } W.texts, W.frames = {}, {} ns.ShowTab("sort") Shows("Open the guild bank")
    OpenBank() ns.ShowTab("sort") local moves = ns.SortPreview(1).moves Shows(moves .. " moves.") Shows("Recipes 1")
    local go, reserve for _, f in ipairs(W.frames) do
      if Words(f) == "Sort this tab" then go = f elseif Words(f) == "Reserve" and f.scripts.OnClick then reserve = f end
      if f.scripts.OnEnter then f.scripts.OnEnter(f) end
    end
    reserve:Click() Shows("never touched") Eq(go.enabled, false)
    for _, f in ipairs(W.frames) do if Words(f) == "Tab 1" and f.shown and f.scripts.OnClick then f.enabled = nil f:Click() end end
    go:Click() W.Advance(1) Shows("Sorting,") W.Advance(60) Shows("Tab 1 is sorted. " .. moves .. " moves in ") Eq(go.enabled, false)
    CloseBank() ns = Load(ns.db) W.texts, W.frames = {}, {} OpenBank() ns.ShowTab("sort") Shows("Already sorted.")
    W.items[HERB].loading = true ns.Refresh() Shows("Loading") W.items[HERB].loading = nil
    CloseBank() DaylightUI = nil
  end
end)

Test("tab switches: hide a tab, and Sell leaves it alone", function()
  for _, daylight in ipairs({ false, true }) do
    if daylight then FakeDaylight() end
    W.frames = {} -- forget the windows of earlier tests
    local ns = Reset()
    W.bank, W.reserve = { { id = ORE, qty = 20 } }, { { id = FLASK, qty = 5 } }
    OpenBank()
    local function Box(name) for _, f in ipairs(W.frames) do if f.shown and f.tab and f.tab.name == name then f.scripts.OnEnter(f) return f end end error("no switch for " .. name) end
    local function On(name) local b = Box(name) if daylight then return b.on end return b.checked end
    local function Rows()
      local t = {}
      for _, f in ipairs(W.frames) do if f.shown and f.item and f.take then t[#t + 1] = f.item.name .. (f.take.shown and " sell" or " look") f.scripts.OnEnter(f) end end
      table.sort(t) return table.concat(t, ", ")
    end
    Eq(On("Reserve"), false) assert(Box("Reserve").name.text) Eq(next(ns.ScanBank(true, true)), nil, "off at first")
    table.insert(W.reserve, { id = ORE, qty = 7 }) -- the same item in both tabs stays two rows
    Box("Reserve"):Click() W.Advance(1) Eq(On("Reserve"), true)
    Eq(Rows(), "Copper Ore look, Copper Ore sell, Flask of Tests look")
    for _, item in pairs(ns.ScanBank(true)) do item.protected = true ns.TakeToSell(item, true) end W.Advance(5) Eq(#ns.Guild().lots, 0)
    Box("Reserve"):Click() W.Advance(1) Eq(On("Reserve"), false) Eq(Rows(), "Copper Ore sell")
    Eq(On("Tab 1"), true) Box("Tab 1"):Click() W.Advance(1)
    Eq(On("Tab 1"), false) Eq(ns.ScanBank(false, true)["10"], nil) Eq(ns.ScanBank()["10"].qty, 20)
    Take(ns, ORE) Eq(#ns.Guild().lots, 0)
    Box("Tab 1"):Click() W.Advance(1) Take(ns, ORE) Eq(Lot(ns, 1).hand, 20)
    -- the row says what it's for. away from the bank it stays, for the last known inventory
    local says = {} GameTooltip.AddLine = function(_, t) says[#says + 1] = t end
    for _, f in ipairs(W.frames) do if f.shown and f.scripts.OnEnter and not f.tab and not f.item then f.scripts.OnEnter(f) end end GameTooltip.AddLine = nil
    assert(table.concat(says, " "):find("Bank tabs On: its items are in the list.", 1, true)) CloseBank() W.Advance(1)
    Eq(On("Reserve"), false) Eq(On("Tab 1"), true) Box("Reserve"):Click() W.Advance(1) Eq(Rows(), "Copper Ore look, Flask of Tests look")
    DaylightUI = nil
  end
end)

Test("a tab that's locked for your rank is off by itself, and back on once it isn't", function()
  W.frames, W.texts = {}, {}
  local ns = Reset() W.bank, W.reserve = { { id = SWORD, qty = 1 } }, MessyTab() OpenBank() ns.ProtectTab(2, false) W.Advance(1)
  local function Box(tab) for _, f in ipairs(W.frames) do if f.shown and f.tab and f.tab.tab == tab then f.scripts.OnEnter(f) return f end end end
  local item = ns.ScanBank(false, true)["20"] Eq(Box(1).checked, true)
  W.locked = { [1] = true } W.Fire("GUILD_ROSTER_UPDATE") W.Advance(1)
  Eq(Box(1).checked, false) Eq(Box(1).enabled, false) assert(Box(1).name.text:find("^|cff9d9d9d|T.*LOCK.*Tab 1")) Eq(Box(2).checked, true) Eq(Box(2).enabled, true)
  ns.ToggleTab(1) Eq(ns.BankTabs()[1].shown, false, "stays off") Eq(ns.ScanBank(false, true)["20"], nil)
  ns.TakeToSell(item, true) W.Advance(5) Eq(W.bank[1].id, SWORD) Eq(#ns.Guild().lots, 0) Eq(#ns.db.journal, 0)
  -- sorting skips it
  ns.ShowTab("sort") SortIt(ns, 1) Eq(ns.Sorting(), nil) assert(W.prints[#W.prints]:find("rank"))
  local go for _, f in ipairs(W.frames) do if f.text == "Sort this tab" then go = f end if type(f.text) == "string" and f.text:find("ff808080Tab 1", 1, true) and f.shown then f:Click() f.scripts.OnEnter(f) end end
  go:Click() Eq(ns.Sorting().tab, 2, "the first one you can sort") W.Advance(60) Eq(ns.SortPreview(2).moves, 0) Eq(W.bank[1].id, SWORD)
  W.locked[2] = true ns.Refresh() Eq(go.enabled, false) local says for _, t in ipairs(W.texts) do says = says or t.text == "Every tab is locked for your rank." end Eq(says, true)
  -- and back
  W.locked = nil ns.ShowTab("bank") W.Fire("GUILD_ROSTER_UPDATE") W.Advance(1) Eq(Box(1).checked, true) Eq(Box(1).enabled, true)
  Take(ns, SWORD) Eq(Lot(ns, 1).hand, 1)
end)

-- the orange border on the page that's open: what it says, or nil when there's none
local function Border() for _, f in ipairs(W.frames) do if f.says and f.shown and f.parent.shown then return f.says.text end end end
local function BankRows()
  local t = {}
  for _, f in ipairs(W.frames) do if f.shown and f.item and f.take then t[#t + 1] = f.item.name .. " " .. f.item.qty .. (f.take.shown and " sell" or "") f.scripts.OnEnter(f) end end
  table.sort(t) return table.concat(t, ", ")
end

Test("away from the bank you see how it looked last time, with a border that says so", function()
  for _, daylight in ipairs({ false, true }) do
    if daylight then FakeDaylight() end
    W.frames, W.texts = {}, {}
    local ns = Reset() W.bank, W.reserve = { { id = ORE, qty = 20 }, [50] = { id = SWORD, qty = 1 } }, { { id = FLASK, qty = 5 } }
    ns.ShowTab("bank") Eq(Border(), nil, "never been there") Eq(BankRows(), "") Eq(ns.LastLook(), nil)
    OpenBank() Eq(Border(), nil, "the real thing") Eq(BankRows(), "Copper Ore 20 sell, Sword of Testing 1 sell")
    Take(ns, SWORD) CloseBank() Eq(BankRows(), "Copper Ore 20") Eq(Border(), "Last known inventory (just now). Open the guild bank to update it.")
    -- a day later, after a restart, somebody else was there
    local link = GetGuildBankItemLink GetGuildBankItemLink = function() error("not there") end
    W.frames, W.texts = {}, {} ns = Load(ns.db) W.Advance(26 * 3600) ns.ShowTab("bank")
    Eq(BankRows(), "Copper Ore 20") Eq(Border(), "Last known inventory (26 hours ago). Open the guild bank to update it.")
    local lots = #ns.Guild().lots Take(ns, ORE) Eq(#ns.Guild().lots, lots, "can't sell from a picture") assert(W.prints[#W.prints]:find("Open the guild bank first"))
    GetGuildBankItemLink = link W.bank = { { id = ORE, qty = 7 } }
    W.Fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 10) W.Advance(0.5) Eq(Border(), "Loading the guild bank...") Eq(BankRows(), "Copper Ore 20")
    W.Advance(1.5) Eq(Border(), nil, "live again, no reload") Eq(BankRows(), "Copper Ore 7 sell")
    -- the other pages have no border
    CloseBank() assert(Border()) DaylightUI = nil
  end
end)

Test("the last look has the item's own icon, the bank can say question mark", function()
  W.frames, W.texts = {}, {}
  local ns = Reset() W.bank = { { id = ORE, qty = 20 } } W.items[ORE][11] = 4321 OpenBank() Eq((ns.BankSlot(1, 1)), 134400) CloseBank() ns.ShowTab("bank")
  local function Shows(icon) for _, t in ipairs(W.texts) do if type(t.text) == "string" and t.text:find("|T" .. icon .. ":16|t", 1, true) then return true end end return false end
  Eq(ns.ScanBank()["10"].icon, 4321) Eq(Shows(4321), true) Eq(Shows(134400), false) Eq(ns.SortPreview(1).now[1].icon, 4321)
  W.items[ORE].loading = true Eq((ns.BankSlot(1, 1)), 4321, "before it has loaded") W.items[ORE].loading, W.items[ORE][11] = nil, nil
end)

Test("the last look only believes a tab is empty once it had time to load", function()
  W.frames, W.texts = {}, {}
  local ns = Reset() W.bank, W.reserve = { { id = ORE, qty = 20 } }, { { id = FLASK, qty = 5 } } OpenBank() CloseBank() ns.ShowTab("bank")
  local function Seen(tab) local bank = ns.Guild().bank return bank[tab] and bank[tab].items end
  Eq(Seen(1)[1][2], 20) Eq(Seen(2)[1][2], 5)
  local full = W.bank W.bank = {} OpenBank() Eq(Seen(1)[1][2], 20, "still loading") CloseBank() Eq(BankRows(), "Copper Ore 20")
  OpenBank() W.bank = full W.Fire("GUILDBANKBAGSLOTS_CHANGED") W.Advance(1) Eq(Seen(1)[1][2], 20) W.bank = {} W.Advance(6) Eq(next(Seen(1)), nil, "it's really empty") Eq(Seen(2)[1][2], 5)
  W.bank = full W.Fire("GUILDBANKBAGSLOTS_CHANGED") W.Advance(1) Eq(Seen(1)[1][2], 20)
  W.bank, W.reserve = {}, {} CloseBank() Eq(Seen(1)[1][2], 20, "the game forgets the bank as it closes") Eq(Seen(2)[1][2], 5)
  -- an item without a link yet, and a tab that's gone
  W.bank, W.reserve = { { id = ORE, qty = 3 } }, nil local link = GetGuildBankItemLink GetGuildBankItemLink = function() end OpenBank() Eq(Seen(1)[1][2], 20) Eq(Seen(2), nil)
  GetGuildBankItemLink = link W.Fire("GUILDBANKBAGSLOTS_CHANGED") W.Advance(1) Eq(Seen(1)[1][2], 3) CloseBank()
end)

Test("the Sort bank page shows the last look too, but doesn't sort", function()
  W.frames, W.texts = {}, {}
  local ns = Reset() W.bank, W.reserve = MessyTab(), MessyTab() OpenBank() W.locked = { [2] = true } ns.ShowTab("sort") Eq(Border(), nil)
  local moves = ns.SortPreview(1).moves CloseBank() W.locked = nil local before = Picture(W.bank)
  assert(Border():find("Last known inventory", 1, true)) Eq(ns.SortPreview(1).moves, moves) Eq(ns.BankTabs()[2].locked, true, "as it was")
  local go for _, f in ipairs(W.frames) do if f.text == "Sort this tab" then go = f end end Eq(go.enabled, false)
  local label for _, t in ipairs(W.texts) do label = label or t.text == "Last known" end Eq(label, true)
  ns.SortTab(ns.BankTabs()[1]) Eq(ns.Sorting(), nil) W.Advance(5) Eq(Picture(W.bank), before)
  ns.MoveGroup("Armor", "Potions") Eq(ns.SortPreview(1).legend[1].name, "Armor", "you can still plan")
  OpenBank() Eq(Border(), nil) ns.ShowTab("sort") Eq(go.enabled, true) SortIt(ns) W.Advance(60) CloseBank() ns.ShowTab("sort") Eq(ns.SortPreview(1).moves, 0, "it remembers the sorted tab")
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
  W.log = { { "deposit", "Hrothgar", W.Link(SWORD), 1, nil, nil, 0, 0, 1, 0 }, { "deposit", "Mirelle", W.Link(ORE), 20, nil, nil, 0, 0, 2, 0 } }
  OpenBank() W.Fire("GUILDBANKLOG_UPDATE") Take(ns, ORE) Take(ns, SWORD) Take(ns, 50) CloseBank()
  C_AuctionHouse.PostItem({ slot = 2 }, 2, 1, nil, 25000) W.Advance(25 * 3600) W.BackMail("expired", "Sword of Testing", 1) Mail()
  C_AuctionHouse.PostItem({ slot = 2 }, 2, 1, nil, 21000) C_Timer.After(1, function() end) W.Advance(2) PostOre(20, 150)
  C_AuctionHouse.PostItem({ slot = 3 }, 2, 1, nil, 180000) W.Advance(3600)
  W.SaleMail("Sword of Testing", 1, 21000, 1050, 50) W.SaleMail("Copper Ore", 20, 3000, 150, 200) W.SaleMail("Linen Cloth", 10, 900, 45, 20) Mail()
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
  out(#ns.Guild().lots .. " lots, " .. #ns.db.journal .. " rows, owed " .. ns.OwedToGuild() .. ", " .. ns.BuildExport()[1])
end
if failed > 0 then error("tests failed") end
