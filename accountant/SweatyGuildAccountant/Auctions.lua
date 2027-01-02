-- follows your auctions and vendor sales, no matter which addon or window you used: catches them going up,
-- checks for undercuts, and reads your mail to see how it went
local _, ns = ...

local HOUR, DAY = 3600, 86400
local atAuctionHouse, atMerchant = false, false

function ns.AtAuctionHouse() return atAuctionHouse end
function ns.AtMerchant() return atMerchant end

-- the game only lets addons bug the auction house every so often
local waiting = {}
function ns.WhenReady(fn)
  if C_AuctionHouse.IsThrottledMessageSystemReady() then fn() else waiting[#waiting + 1] = fn end
end
ns.On("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function()
  -- another addon may have used the free moment already. and a search for an item you've clicked away from
  -- sends nothing, so go on to the next
  while atAuctionHouse and waiting[1] and C_AuctionHouse.IsThrottledMessageSystemReady() do
    table.remove(waiting, 1)()
  end
end)

local function AskOwned()
  ns.WhenReady(function() if atAuctionHouse then C_AuctionHouse.QueryOwnedAuctions({}) end end)
end

-- what you're posting now, until the server says it's up
local posting

-- our own Post button calls this too, since the hooks run when the item has already left the bags
function ns.NoticePost(location, duration, qty, unit, isCommodity)
  if not location or not C_Item.DoesItemExist(location) then return end
  local link = C_Item.GetItemLink(location)
  local key = ns.ItemKey(link)
  if not key or not unit or unit <= 0 then return end
  local deposit
  if isCommodity then deposit = C_AuctionHouse.CalculateCommodityDeposit(C_Item.GetItemID(location), duration, qty)
  else deposit = C_AuctionHouse.CalculateItemDeposit(location, duration, qty) end
  local auctions = isCommodity and 1 or qty -- commodities go up as one auction, other items get one each
  posting = {
    left = auctions, key = key, link = link, name = C_Item.GetItemInfo(link) or ns.ItemName(link),
    qty = isCommodity and qty or 1, unit = unit,
    deposit = math.floor((deposit or 0) / auctions + 0.5), duration = (ns.TIMES[duration] or 24) * HOUR,
  }
end

local function PostedItem(location, duration, qty, bid, buyout)
  ns.NoticePost(location, duration, qty, buyout or bid, false)
end
local function PostedCommodity(location, duration, qty, unit)
  ns.NoticePost(location, duration, qty, unit, true)
end
hooksecurefunc(C_AuctionHouse, "PostItem", PostedItem)
hooksecurefunc(C_AuctionHouse, "ConfirmPostItem", PostedItem)
hooksecurefunc(C_AuctionHouse, "PostCommodity", PostedCommodity)
hooksecurefunc(C_AuctionHouse, "ConfirmPostCommodity", PostedCommodity)

ns.On("AUCTION_HOUSE_AUCTION_CREATED", function(id)
  local p = posting
  if not p then AskOwned() return end -- posted in a way we didn't see
  p.left = p.left - 1
  if p.left <= 0 then posting = nil end
  p.id = id
  local sale = ns.sale and ns.sale.key == p.key and ns.sale
  p.lowest = sale and sale.lowest or nil
  p.older = p.older or sale and sale.rows and ns.OthersAt(p.unit, p.key, sale.neutral or false, sale.rows) or nil
  p.mine = ns.PostingMine(p.key)
  ns.AddAuction(p)
end)
ns.On("AUCTION_HOUSE_POST_ERROR", function() posting = nil end)

local pricesAreTotals = false -- does the game's list give a stack's price each, or for all of it?

-- how much of an auction we didn't see going up can be the guild's: tagged items that left your bags are in it. the
-- second result is true when they could just as well be in your mail
local function GuildShare(key, qty, posted)
  local missing = ns.InHand(key) - (ns.BagCounts()[key] or 0)
  if missing <= 0 then return 0 end
  local share = 0
  for _, lot in ipairs(ns.LotsInHand(key)) do
    if posted > lot.t - 60 then
      if lot.tries > 0 then return 0, true end
      share = math.min(missing, qty)
    end
  end
  return share
end

-- an auction in the game's own list that we didn't see going up
local function AddMissed(info)
  local link = info.itemLink or select(2, C_Item.GetItemInfo(info.itemKey.itemID))
  local name = link and ns.ItemName(link)
  if not name then return end -- not loaded yet, the next look will have it
  local key, qty = ns.ItemKey(link), info.quantity or 1
  local price = info.buyoutAmount or info.bidAmount or 0
  local left = info.status ~= Enum.AuctionStatus.Sold and info.timeLeftSeconds
  local hours = not left and 24 or left <= 2 * HOUR and 2 or left <= 8 * HOUR and 8 or 24
  local posted = left and math.min(time(), time() - (hours * HOUR - left)) or time()
  local guildMax, unsure = GuildShare(key, qty, posted)
  ns.AddAuction({ id = info.auctionID, key = key, link = link, name = name, qty = qty,
    unit = pricesAreTotals and price / qty or price, deposit = math.floor(ns.BasePrice(link) * qty * hours * 0.025),
    duration = hours * HOUR, t = posted, guildMax = guildMax, guess = true, unsure = unsure })

  local whose = "Added to your own ledger."
  if unsure then whose = "Is it the guild's? Answer in Selling." end
  if guildMax > 0 then whose = "Added to the guild ledger." end
  ns.Print("Found an auction: %d x %s. " .. whose, qty, ns.Label(link))
end

local firstSeen = {}

-- live = { [auction ID] = OwnedAuctionInfo }. returns true if there are new ones to look at again in a few
-- seconds: they may still be being booked
local function FindMissed(live)
  local known, again = {}, false
  for _, r in ipairs(ns.db.journal) do if r.auction and r.char == ns.Me() then known[r.auction] = true end end
  for _, a in ipairs(ns.db.auctions) do
    known[a.id] = known[a.id] or a.char == ns.Me()
    local info = a.char == ns.Me() and live[a.id]
    local price, qty = info and info.buyoutAmount, info and info.quantity or 1
    if price and qty > 1 and not a.guess and info.status ~= Enum.AuctionStatus.Sold then
      pricesAreTotals = math.abs(price - a.unit * qty) < math.abs(price - a.unit)
    end
  end
  for id, info in pairs(live) do
    if not known[id] then
      firstSeen[id] = firstSeen[id] or GetTime()
      if GetTime() - firstSeen[id] >= 4 then AddMissed(info) else again = true end
    end
  end
  return again
end

-- your open auctions here, to see if somebody went below them: [key] = { itemKey, link, neutral, stacks, asked }
local watched, watching = {}, false
local byHand = false -- you clicked "Check for undercuts", so say how it went

function ns.IsWatched(key) return watched[key] ~= nil end

-- the auction house takes one request at a time, so when you or another addon is searching (like
-- Auctionator's undercut scan), stay out of the way
local QUIET = 5
local SEARCHES = { "SendSearchQuery", "SendSellSearchQuery", "SendBrowseQuery", "RequestMoreBrowseResults",
  "ReplicateItems" }
local ourSearch, busy = false, 0
for _, name in ipairs(SEARCHES) do
  hooksecurefunc(C_AuctionHouse, name, function() if not ourSearch then busy = GetTime() end end)
end

-- what a search found for an item, also when it wasn't us who asked
function ns.NoteListings(key, rows)
  local w = watched[key]
  if not w or #rows == 0 then return end
  w.asked = true
  ns.CountNewer(key, w.neutral, rows)
  local real, bait, after = ns.RealPrice(w.link, rows)
  local cheapest = {} -- the lowest ten prices, and how many there are of each
  for _, r in ipairs(rows) do
    ns.AddTier(cheapest, r.unit, r.qty, r.mine)
    cheapest[11] = nil
  end
  local price = real and real.unit or ns.VendorBait(key, rows[1].unit) or ns.NormalPrice(w.link)
  ns.SawPrice(key, w.neutral, price, bait and rows[1].unit, after and after.unit, cheapest)
  ns.WarnUndercut()
end

-- how many of your items were looked up, of how many
function ns.Checked()
  local done, all = 0, 0
  for _, w in pairs(watched) do
    all = all + 1
    if w.asked then done = done + 1 end
  end
  return done, all
end

local function Risky(cheaper) return cheaper and (cheaper.level == "real" or cheaper.level == "huge") or false end
local function Items(n) return n == 1 and "1 item" or n .. " items" end

local function SayUndercuts()
  local n = 0
  for _, row in ipairs(ns.SellList()) do if Risky(row.cheaper) then n = n + 1 end end
  ns.Print(n == 0 and "Nobody is undercutting you." or "Undercut on %s, see Selling.", Items(n))
  ns.Changed()
end

-- one search a second, and none while you're selling something
local function Watch()
  watching = false
  if not atAuctionHouse then return end
  local todo
  for _, w in pairs(watched) do if not w.asked then todo = w end end
  if not todo then
    if byHand then
      byHand = false
      SayUndercuts()
    end
    return
  end
  if not ns.sale and GetTime() - busy >= QUIET and C_AuctionHouse.IsThrottledMessageSystemReady() then
    local order = todo.stacks and Enum.AuctionHouseSortOrder.Price or Enum.AuctionHouseSortOrder.Buyout
    todo.asked, ourSearch = true, true
    C_AuctionHouse.SendSearchQuery(todo.itemKey, { { sortOrder = order, reverseSort = false } }, false)
    ourSearch = false
  end
  watching = true
  C_Timer.After(1, Watch)
end

function ns.CheckUndercuts()
  for _, w in pairs(watched) do w.asked = nil end
  byHand = true
  if not watching then Watch() end
  ns.Refresh()
end

-- notes on open auctions, only for show. the money is booked from the mail
--   soldSoon = units sold whose gold hasn't arrived
--   ended    = "Cancelled", "Expired" or "Likely sold" (gone before its time was up). the rest is in your mail
--   byYou    = you cancelled it
--   older, newer = units of others at your price, see ns.CountNewer
local function Ended(a) return a.byYou and "Cancelled" or a.ends > time() + 60 and "Likely sold" or "Expired" end

local function MarkEnded(id)
  local a = ns.FindAuction(id)
  if a and (a.soldSoon or 0) < ns.Remaining(a) then
    a.ended = Ended(a)
    ns.Changed()
  end
end

-- compare with the game's own list of your auctions, which has every one, however it was posted
local function Compare()
  if not atAuctionHouse then return end
  local live = {}
  for i = 1, C_AuctionHouse.GetNumOwnedAuctions() or 0 do
    local info = C_AuctionHouse.GetOwnedAuctionInfo(i)
    if info then live[info.auctionID] = info end
  end
  if FindMissed(live) then C_Timer.After(5, Compare) end
  local complete = C_AuctionHouse.HasFullOwnedAuctionResults()
  for _, a in ipairs(ns.db.auctions) do
    local yours, left = a.char == ns.Me(), ns.Remaining(a)
    local info = yours and live[a.id]
    if info and info.status == Enum.AuctionStatus.Sold then
      a.soldSoon, a.ended = left, nil
    elseif info then
      a.soldSoon, a.ended = math.max(0, left - (info.quantity or left)), nil
      if info.timeLeftSeconds then a.ends = time() + info.timeLeftSeconds end
      if info.itemKey and not watched[a.key] then
        watched[a.key] = { itemKey = info.itemKey, link = a.link, neutral = a.neutral or false,
          stacks = ns.Stackable(a.link) }
      end
    elseif complete and yours and time() - a.t > 60 and (a.soldSoon or 0) < left then
      a.ended = a.ended or Ended(a)
    end
  end
  if not watching then Watch() end
  ns.Changed()
end
ns.On("OWNED_AUCTIONS_UPDATED", Compare)

ns.On("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION", function(kind, _, id)
  if kind == Enum.AuctionHouseNotification.AuctionExpired then MarkEnded(id) end
  if kind ~= Enum.AuctionHouseNotification.AuctionSold then return end
  local a = ns.FindAuction(id)
  -- a stack can sell in parts, and only the auction house knows how many went
  if a and a.qty == 1 then a.soldSoon, a.soldAt = 1, time() ns.Changed() end
  if atAuctionHouse then AskOwned() end
end)
ns.On("AUCTION_HOUSE_AUCTIONS_EXPIRED", MarkEnded)

-- AUCTION_CANCELED also comes when the last of a stack sells, so remember what you really cancelled, from
-- here or any other window
local cancelling = {} -- [id] = what to list again: a row's id on Selling
hooksecurefunc(C_AuctionHouse, "CancelAuction", function(id)
  local a = ns.FindAuction(id)
  if a then a.byYou = true end
end)
ns.On("AUCTION_CANCELED", function(id)
  local a = ns.FindAuction(id)
  if a and cancelling[id] then ns.SetRelist(cancelling[id], true) end
  if id then cancelling[id] = nil end
  MarkEnded(id)
end)

local ADVICE = {
  relist = "|cff66ff66Worth it: yours likely won't sell in time.|r",
  wait = "|cffffcc66Better to wait: yours might still sell.|r",
  bait = "|cffffcc66Better to wait: this could be bait.|r",
  vendor = "|cffffcc66Better to cancel and vendor it: a sale likely won't bring more.|r",
  disenchant = "|cffcc99ffBetter to cancel and disenchant it: a sale likely won't bring more.|r",
}

local SHORT_ADVICE = { relist = "Relist", wait = "Wait", bait = "Wait", vendor = "Cancel and vendor it",
  disenchant = "Cancel and DE" }

-- how likely an open auction still sells, what to do about it (nil for nothing), and the numbers behind that
function ns.ListedAdvice(a, cheaper)
  local odds
  if cheaper then odds = cheaper.odds else odds = ns.SellChance(a, a.newer or 0) end
  local advice = ns.RelistAdvice(a, ns.Remaining(a), cheaper, odds)
  return odds, not cancelling[a.id] and SHORT_ADVICE[advice.best] or nil, advice
end

-- what to ask before you cancel, and what's best
local function CancelText(a, id)
  local left, cheaper = ns.Remaining(a), ns.Undercut(a)
  local text = ("Cancel the auction of %d x %s?\nIt goes back on your To sell list, %s.\nYou lose the %s deposit.")
    :format(left, ns.Label(a.link), ns.OnHold(id) and "on hold" or "ready to sell again",
      ns.Coins(a.deposit - a.refund))
  local odds, _, advice = ns.ListedAdvice(a, cheaper)
  if not advice.best then return text end
  local instead = (advice.apart and "Disenchanted it brings about %s." or "A vendor pays %s."):format(
    ns.Coins(advice.vendor))
  if cheaper then
    text = text .. ("\n\nNew price: about %s each, was %s.\nAfter the cut: %s. %s"):format(
      ns.Coins(advice.price), ns.Coins(a.unit), ns.Coins(advice.net), instead)
  elseif advice.best == "relist" then
    text = text .. ("\n\n%d at your price sell before yours. List it again and yours goes first.\n%s"):format(
      a.newer, instead)
  else
    text = text .. ("\n\nIf it sells you get %s, with the deposit back.\n%s"):format(ns.Coins(advice.sale), instead)
  end
  if odds then text = text .. ("\nChance yours still sells in time: about %d%%."):format(odds.chance * 100 + 0.5) end
  if (cheaper or advice.best == "relist") and a.relisted and time() - a.t < HOUR then
    text = text .. "\n|cffff9966You relisted it within the hour. Someone is watching this item.|r"
  end
  return text .. "\n\n" .. ADVICE[advice.best], advice.best
end

-- the item stays tagged, and goes first in line once it's back
function ns.CancelAuction(row)
  local a = ns.FindAuction(row.auction)
  if not a then return end
  if not atAuctionHouse or not C_AuctionHouse.CanCancelAuction(a.id) then
    ns.Print("You can't cancel that one right now.")
    return
  end
  if (C_AuctionHouse.GetCancelCost(a.id) or 0) > 0 then
    ns.Print("Someone bid on it, so cancelling costs extra. Use the Auctions tab.")
    return
  end
  local text, best = CancelText(a, row.id)
  ns.Ask(text, function()
    if not atAuctionHouse then return end
    cancelling[a.id] = row.id
    if best == "vendor" or best == "disenchant" then ns.NoteVendor(a.key, best) end
    C_AuctionHouse.CancelAuction(a.id)
    ns.Refresh()
  end)
end

function ns.TimeLeft(a)
  local seconds = a.ends - time()
  if seconds >= HOUR then return math.floor(seconds / HOUR + 0.5) .. "h" end
  return math.max(1, math.floor(seconds / 60)) .. "m"
end

local function Stage(a)
  local soldSoon = a.soldSoon or 0
  if soldSoon >= ns.Remaining(a) then return "soon", "Sold (gold on the way)" end
  if a.ended or a.ends <= time() then return "ended", (a.ended or "Expired") .. " (check your mail)" end
  if soldSoon > 0 then return "listed", ("Listed (%d sold)"):format(soldSoon) end
  return "listed", "Listed"
end

-- did you cancel it to list it again, yours or the guild's?
local function Relisting(key) return ns.Relisting(key) or ns.Relisting(ns.MineID(key)) end

-- where an auction is at: "listed", "ended" or "soon", the text for it, who's cheaper and the last look
-- (see ns.Undercut)
function ns.AuctionStage(a)
  local stage, text = Stage(a)
  local cheaper, look
  if stage == "listed" then cheaper, look = ns.Undercut(a) end
  if cancelling[a.id] then
    text = "1 of 3, Cancelling"
  elseif stage == "ended" and a.byYou and Relisting(a.key) then
    text = "2 of 3, Get from mail"
  elseif cheaper then
    text = (cheaper.bait and "Bait? by " or "Undercut by ") .. ns.Coins(cheaper.by)
    if cheaper.tiers then text = ("%s (%d cheaper)"):format(text, cheaper.ahead) end
  elseif look and text == "Listed" then
    text = look.newer and ("Matched (%d sell first)"):format(look.newer) or "Listed (cheapest)"
  end
  return stage, text, cheaper, look
end

-- say it in chat too, once for each auction
function ns.WarnUndercut()
  local guildKey, new = ns.GuildKey(), 0
  for _, a in ipairs(ns.db.auctions) do
    local stage, _, cheaper
    if guildKey and a.guild == guildKey or ns.MineLeft(a) > 0 then stage, _, cheaper = ns.AuctionStage(a) end
    if stage == "listed" then
      if Risky(cheaper) and not a.warned then new = new + 1 end
      a.warned = Risky(cheaper) or nil
    end
  end
  if new > 0 then ns.Print("|cffff9966Undercut on %s.|r See Selling.", Items(new)) end
end

local function Pattern(text)
  return "^" .. text:gsub("[%^%$%(%)%.%[%]%*%+%-%?]", "%%%0"):gsub("%%%%?s", "(.+)") .. "$"
end
local EXPIRED = Pattern(AUCTION_EXPIRED_MAIL_SUBJECT or "Auction expired: %s")
local SOLD = Pattern(AUCTION_SOLD_MAIL_SUBJECT or "Auction successful: %s")
local CANCELLED = Pattern(AUCTION_REMOVED_MAIL_SUBJECT or "Auction cancelled: %s")

-- what a mail says about an auction, or nil if it doesn't. kind is
--   "loading"         a sale, but the game doesn't have the details yet
--   "pending"         a sale whose gold is still on the way: name, bid, count, net
--   "sale" or "back"  Book() books it. prints are the same for mails that say the same
local function ReadMail(index)
  local _, _, _, subject, _, _, daysLeft, attachments = GetInboxHeaderInfo(index)
  if not subject or not daysLeft then return nil end
  local expires = time() + daysLeft * DAY
  local arrived = math.min(time(), math.floor(expires - 30 * DAY))

  -- the game knows a sale's details as soon as the mail is listed. nothing is opened
  local invoice, name, _, bid, _, deposit, cut, _, _, _, count = GetInboxInvoiceInfo(index)
  bid, deposit, cut = bid or 0, deposit or 0, cut or 0
  if name == "" then name = nil end -- the item hasn't loaded yet
  if invoice == "seller_temp_invoice" then
    return { kind = "pending", name = name, bid = bid, count = count, net = bid + deposit - cut }
  end
  if invoice == "seller" then name = name or subject:gsub("%s*%(%d+%)$", ""):match(SOLD) end
  if invoice == "seller" and name and bid > 0 then
    local print = table.concat({ ns.Me(), "sale", name, count or 0, bid, deposit, cut }, "|")
    return { kind = "sale", print = print, expires = expires,
      Book = function()
        local qty = count and count > 0 and count or ns.UnitsSold(name, bid)
        ns.BookSale({ name = name, qty = qty, gross = bid, cut = cut, refund = deposit, t = arrived })
        return bid - cut
      end }
  end
  if invoice == "seller" or subject:match(SOLD) then return { kind = "loading" } end

  local cancelled = subject:match(CANCELLED) and true or false
  if not (cancelled or subject:match(EXPIRED)) or (attachments or 0) == 0 then return nil end
  local itemName, qty = nil, 0
  for i = 1, ATTACHMENTS_MAX_RECEIVE or 16 do
    local n, _, _, c = GetInboxItem(index, i)
    if n and n ~= "" then itemName, qty = n, qty + (c or 1) end
  end
  if not itemName then return nil end
  return { kind = "back", print = ns.Me() .. "|back|" .. subject, expires = expires,
    Book = function() ns.BookUnsold({ name = itemName, qty = qty, cancelled = cancelled, t = arrived }) end }
end

-- mail has no ID, and the inbox is re-sent all the time. so we remember how many mails with the same print and
-- expiry were booked, and book only the extra. returns that record, or nil for a mail to skip
local function SeenMail(mail, index)
  for _, seen in ipairs(ns.db.seenMail) do
    if seen.print == mail.print and math.abs(seen.expires - mail.expires) <= 90 then return seen end
  end
  -- taking the gold can shorten how long a mail stays. an empty one we have booked the like of is that same one
  local money = select(5, GetInboxHeaderInfo(index)) or 0
  for _, seen in ipairs(mail.kind == "sale" and money == 0 and ns.db.seenMail or {}) do
    if seen.print == mail.print and seen.n > 0 and seen.expires > mail.expires then return nil end
  end
  local seen = { print = mail.print, expires = math.floor(mail.expires), n = 0 }
  table.insert(ns.db.seenMail, seen)
  return seen
end

-- note which auctions the pending sales in the mail are from
local function MarkOnTheWay(sales)
  local units = {}
  for _, s in ipairs(sales) do
    for _, a in ipairs(ns.db.auctions) do
      local left = ns.Remaining(a) - (units[a] or 0)
      local n = s.count and s.count > 0 and s.count or left
      if a.char == ns.Me() and a.name == s.name and n > 0 and n <= left and math.abs(a.unit * n - s.bid) < n then
        units[a] = (units[a] or 0) + n
        break
      end
    end
  end
  for a, n in pairs(units) do a.soldSoon = math.max(a.soldSoon or 0, n) end
end

-- the mails to book, as { seen, mails }, oldest first so the ledger reads in order. then the sales whose gold is still
-- on the way, and how many mails are still loading
local function ReadInbox()
  local books, bySeen, sales, loading = {}, {}, {}, 0
  for index = 1, GetInboxNumItems() or 0 do
    local mail = ReadMail(index)
    if mail and mail.kind == "loading" then
      loading = loading + 1
    elseif mail and mail.kind == "pending" then
      sales[#sales + 1] = mail
    elseif mail then
      local seen = SeenMail(mail, index)
      if seen and not bySeen[seen] then
        bySeen[seen] = { seen = seen, mails = {} }
        books[#books + 1] = bySeen[seen]
      end
      if seen then table.insert(bySeen[seen].mails, mail) end
    end
  end
  table.sort(books, function(a, b) return a.seen.expires < b.seen.expires end)
  return books, sales, loading
end

local function BookMails(books)
  local sold, income, booked = 0, 0, #ns.db.journal
  for _, book in ipairs(books) do
    local seen, mails = book.seen, book.mails
    for i = 1, #mails - seen.n do
      local got = mails[i].Book()
      if got then sold, income = sold + 1, income + got end
    end
    seen.n = math.max(seen.n, #mails)
  end
  if sold == 0 then return end
  -- what you owe is only worth a word if something of a guild's sold. it can be from before you left that guild
  local own, guilds = true, {}
  for i = booked + 1, #ns.db.journal do
    local row = ns.db.journal[i]
    if row.type == "Sale" and (row.guild or row.unsure) then own = false end
    if row.type == "Sale" and row.guild then guilds[row.guild] = true end
  end
  local text = ("Booked %d %s%s, %s after the cut."):format(sold, sold == 1 and "sale" or "sales",
    own and " of your own" or "", ns.Coins(income))
  local current = ns.GuildKey()
  if current and guilds[current] then
    text, guilds[current] = text .. " You owe the guild " .. ns.Coins(math.max(0, ns.OwedToGuild())) .. ".", nil
  end
  ns.Print(text)
  for guildKey in pairs(guilds) do
    ns.Print("You owe %s %s.", guildKey, ns.Coins(math.max(0, ns.OwedToGuild(guildKey))))
  end
end

-- only shown. it gets booked when the gold arrives
local function ShowOnTheWay(sales)
  MarkOnTheWay(sales)
  local before, money = ns.db.pending[ns.Me()], 0
  for _, sale in ipairs(sales) do money = money + sale.net end
  ns.db.pending[ns.Me()] = { n = #sales, money = money, t = time() }
  if #sales > 0 and (not before or before.n ~= #sales) then
    ns.Print("%d sold, %s on the way by mail.", #sales, ns.Coins(money))
  end
  if #sales > 0 or before and before.n > 0 then ns.Changed() end
end

local looking, looks = false, 0
local unread = 0 -- sale mails that were still loading last time
local function ScanMail()
  local books, sales, loading = ReadInbox()
  -- details can come a moment later
  if loading > 0 and not looking and looks < 20 then
    looking, looks = true, looks + 1
    C_Timer.After(1, function() looking = false ScanMail() end)
  end
  if loading < unread and #books == 0 then ns.Print("Missed the details of a sale mail. Check the ledger.") end
  unread = loading

  BookMails(books)
  ShowOnTheWay(sales)
  for i = #ns.db.seenMail, 1, -1 do
    if ns.db.seenMail[i].expires < time() - DAY then table.remove(ns.db.seenMail, i) end
  end
end

-- what you cancelled to list again. one at a time: taking an item updates the inbox, which runs this again
local taking = false
local function TakeRelists()
  taking = false
  for index = 1, GetInboxNumItems() or 0 do
    local subject = select(4, GetInboxHeaderInfo(index))
    for i = 1, subject and subject:match(CANCELLED) and ATTACHMENTS_MAX_RECEIVE or 0 do
      local link = GetInboxItemLink(index, i)
      if link and Relisting(ns.ItemKey(link)) then
        TakeInboxItem(index, i)
        return
      end
    end
  end
end

-- runs at once: other addons may empty the mail on the very next frame
ns.On("MAIL_INBOX_UPDATE", function()
  looks = 0
  ScanMail()
  if not taking then
    taking = true
    C_Timer.After(0.5, TakeRelists)
  end
end)
-- and once more as gold or items are taken: the mail is still listed at that moment
for _, name in ipairs({ "TakeInboxMoney", "TakeInboxItem", "AutoLootMailItem" }) do
  if _G[name] then hooksecurefunc(name, ScanMail) end
end

ns.On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(kind)
  if kind ~= Enum.PlayerInteractionType.Auctioneer then return end
  atAuctionHouse = true
  wipe(waiting)
  wipe(watched)
  AskOwned()
end)

ns.On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(kind)
  if kind ~= Enum.PlayerInteractionType.Auctioneer then return end
  atAuctionHouse, byHand = false, false
  wipe(waiting)
  wipe(cancelling) -- one that never went through shouldn't say "Cancelling" forever
end)

-- vendoring. nothing counts until the item is actually gone from your bags, and buying it back undoes it.
-- moving[key] = { start = in bags before, own = units of yours that go first, want = units to book, booked,
-- slots = stacks clicked, back = true for a buyback }
local moving = {}

local function BookVendored(key, link, qty)
  ns.Vendored(key, qty)
  ns.Print("Vendored %d x %s for %s.", qty, ns.Label(link), ns.Coins(qty * ns.VendorPrice(link)))
end

-- a sell junk button or another addon can sell without us seeing a click, or before we know a vendor opened. so
-- what's gone from your bags and in the vendor's buyback list was sold too, unless it's already in the books
local function CheckBuyback()
  if not atMerchant then return end
  local sold, bags = {}, ns.BagCounts()
  for i = 1, GetNumBuybackItems() do
    local link = GetBuybackItemLink(i)
    local key = ns.ItemKey(link)
    if key and not moving[key] then
      sold[key] = sold[key] or { link = link, qty = 0 }
      sold[key].qty = sold[key].qty + (select(4, GetBuybackItemInfo(i)) or 1)
    end
  end
  for key, s in pairs(sold) do
    local n = math.min(ns.InHand(key) - (bags[key] or 0), s.qty - ns.VendoredSinceLogin(key))
    if n > 0 then BookVendored(key, s.link, n) end
  end
end

local function Settle()
  local bags = ns.BagCounts()
  for key, m in pairs(moving) do
    local change = (m.start - (bags[key] or 0)) * (m.back and -1 or 1)
    local n = math.min(change - m.own, m.want) - m.booked
    if n > 0 then
      m.booked = m.booked + n
      if m.back then
        n = ns.BoughtBack(key, n)
        if n > 0 then ns.Print("%d bought back, in To sell again.", n) end
      else
        BookVendored(key, m.link, n)
      end
    end
    if m.want > 0 and m.booked >= m.want and not (m.total and change < m.total) then moving[key] = nil end
  end
  CheckBuyback()
end
ns.On("BAG_UPDATE_DELAYED", Settle)
ns.On("MERCHANT_UPDATE", Settle)

local function Expect(key, link, want, own, back)
  local m = moving[key]
  if not m then
    m = { start = ns.BagCounts()[key] or 0, booked = 0, slots = {} }
    moving[key] = m
  end
  m.link, m.want, m.own, m.back, m.clicks = link, want, own, back or false, (m.clicks or 0) + 1
  local click = m.clicks
  C_Timer.After(5, function()
    if moving[key] ~= m or m.clicks ~= click then return end
    Settle()
    if moving[key] ~= m then return end
    moving[key] = nil
    if not back and m.want > m.booked then ns.Print("%d x %s didn't sell.", m.want - m.booked, ns.Label(link)) end
    CheckBuyback()
  end)
  return m
end

-- whole stacks first, then part of one, so exactly qty goes and your own units stay. a soulbound one only goes if you
-- picked those, or if there's nothing else left
local ourVendoring = false
local function SellToMerchant(key, link, qty, mine, bound)
  if not atMerchant or moving[key] then return end
  local stacks = {}
  ns.EachBagItem(function(info, bag, slot, k)
    if k ~= key or info.isLocked or bound and not info.isBound then return end
    stacks[#stacks + 1] = { bag = bag, slot = slot, qty = info.stackCount or 1, bound = info.isBound }
  end)
  table.sort(stacks, function(a, b)
    if a.bound ~= b.bound then return b.bound end
    return a.qty > b.qty
  end)
  if not mine then Expect(key, link, qty, 0) end
  ourVendoring = true
  for _, s in ipairs(stacks) do
    if s.qty <= qty then
      C_Container.UseContainerItem(s.bag, s.slot)
      s.sold, qty = true, qty - s.qty
    end
  end
  for _, s in ipairs(stacks) do
    if qty > 0 and not s.sold then
      ClearCursor()
      C_Container.SplitContainerItem(s.bag, s.slot, qty)
      if CursorHasItem() then SellCursorItem() end
      break
    end
  end
  ourVendoring = false
end

function ns.VendorThis(row)
  if not atMerchant then return end
  local yours = row.mine or row.stage == "bag"
  local qty = row.stage == "bag" and row.qty or math.min(row.inBags, ns.InHand(row.id))
  local each = ns.VendorPrice(row.link)
  if qty < 1 or each <= 0 then return end
  local text = ("Sell %d x %s to this vendor for %s?"):format(qty, ns.Label(row.link), ns.Coins(each * qty))
  local worth = ns.Worth(row.link)
  if worth.afterCut and worth.afterCut > each then
    local more = ns.Coins(worth.afterCut * qty)
    text = text .. "\n\n|cffff9966The auction house pays about " .. more .. " after the cut.|r"
  end
  if row.guilds then
    text = text .. "\n\n|cffff9966You took these out of the guild bank. Only say yes if they're yours.|r"
  end
  ns.Ask(text, function() SellToMerchant(row.key, row.link, qty, yours, row.bound) end)
end

-- right-clicking a tagged item at a merchant counts too. if you also have your own units of it, those go
-- first: only what the guild is then short is booked
hooksecurefunc(C_Container, "UseContainerItem", function(bag, slot)
  if ourVendoring or not atMerchant then return end
  local info = C_Container.GetContainerItemInfo(bag, slot)
  local key = info and ns.ItemKey(info.hyperlink)
  if not key or ns.InHand(key) == 0 or ns.VendorPrice(info.hyperlink) <= 0 then return end
  local m, id = moving[key], bag .. ":" .. slot
  if m and (not m.total or m.slots[id]) then return end -- already counted
  local total = (m and m.total or 0) + (info.stackCount or 1)
  local hand = m and m.hand or ns.InHand(key)
  local own = m and m.own or math.max(0, (ns.BagCounts()[key] or 0) - hand)
  m = Expect(key, info.hyperlink, math.max(0, math.min(hand, total - own)), own)
  m.total, m.hand, m.slots[id] = total, hand, true
end)

hooksecurefunc("BuybackItem", function(index)
  local link = GetBuybackItemLink(index)
  local key = ns.ItemKey(link)
  if key and not moving[key] then Expect(key, link, select(4, GetBuybackItemInfo(index)) or 1, 0, true) end
end)

ns.On("MERCHANT_SHOW", function()
  atMerchant = true
  CheckBuyback()
  ns.Changed()
end)
ns.On("MERCHANT_CLOSED", function()
  atMerchant = false
  ns.StopAsking()
  ns.Changed()
end)
