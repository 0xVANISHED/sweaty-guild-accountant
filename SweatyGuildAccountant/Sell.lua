-- everything behind the to sell tab: find the price to beat, post it, and figure out where
-- every item is at. Auctions.lua is what notices the auction and books it, same as if you
-- had posted it from some other addon
local _, ns = ...

local AUCTIONEER = Enum.PlayerInteractionType.Auctioneer
local DAY = 86400
local isOpen = false
local waiting = {} -- searches waiting for the auction house to be ready

function ns.AtAuctionHouse() return isOpen end

-- the game only lets addons bug the auction house every so often
local function WhenReady(fn)
  if C_AuctionHouse.IsThrottledMessageSystemReady() then fn() else waiting[#waiting + 1] = fn end
end
ns.On("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function()
  -- another addon may have used the free moment already.
  -- a search for an item you've clicked away from sends nothing, so go on to the next
  while isOpen and waiting[1] and C_AuctionHouse.IsThrottledMessageSystemReady() do table.remove(waiting, 1)() end
end)

-- posting

-- the item being sold, or nil. Fields: key, link, commodity, hand, max, qty,
-- unit, duration, plus:
--   state  = "searching", "ready", "confirm" (needs a second click) or "posting"
--   lowest = lowest price each on the auction house now; mine = it's your own
--   other  = lowest is for the same item with a different random bonus
--   from   = where the suggested price comes from when nobody is selling it
--   best, why, times = the suggested listing time (see ns.BestTime); picked = you
--            chose another one yourself
--   neutral = this is a neutral auction house
--   opened = Post waits a second from here, so a click can't catch a new item or price
--   stored, source = the price we had before asking, and where it's from
--   checking = still asking the auction house; before = the price before its answer
ns.sale = nil

-- "Sell all queued" walks through a list: { keys, done = { [key] = true }, listed,
-- vendor = how many it left for a vendor }. the game wants a real click for every single
-- auction, so each item sits there until you hit Post. go ahead and open something else
-- halfway, the rest picks up again after it
ns.run = nil

-- the sale whose auction is going up right now. the panel may show another one by then
local inFlight = nil

-- where the item is in your bags, as the game wants it
local function Locate(key)
  local found
  ns.EachBagItem(function(info, bag, slot, k)
    if found or k ~= key or info.isLocked then return end
    local location = ItemLocation:CreateFromBagAndSlot(bag, slot)
    if C_AuctionHouse.IsSellItemValid(location, false) then found = location end
  end)
  return found
end

local function Suggest(sale)
  -- a price that's being posted or confirmed must stay what you clicked on
  if sale.edited or sale.state == "posting" or sale.state == "confirm" then return end
  local worth = ns.Worth(sale.link)
  sale.from = nil
  if sale.lowest or sale.checking and sale.stored then
    sale.unit = sale.mine and sale.lowest
      or math.max(1, math.floor((sale.lowest or sale.stored) * (1 - ns.db.settings.undercut / 100)))
  elseif worth.usual or worth.now then
    sale.unit, sale.from = worth.usual or worth.now, worth.usual and "usual price" or "last scan"
  end
end

-- the deposit gives away which kind of auction house this is
local function FindHouse(sale, deposit)
  local neutral = ns.IsNeutralDeposit(deposit or ns.SaleDeposit(3), ns.VendorPrice(sale.link), sale.qty, 24)
  if neutral ~= nil then sale.neutral = neutral end
end

-- pick the listing time that should cost the least in lost deposits
local function SuggestTime(sale)
  if sale.qty < 1 or sale.qty > sale.max then return end
  local deposits = {}
  for i = 1, 3 do deposits[i] = ns.SaleDeposit(i) end
  FindHouse(sale, deposits[3])
  local ahead = 0 -- units on sale for less than yours
  for _, row in ipairs(sale.rows or {}) do if row.unit < sale.unit then ahead = ahead + row.qty end end
  sale.best, sale.why, sale.times = ns.BestTime(sale.key, sale.commodity, sale.neutral, deposits,
    sale.unit * sale.qty * (1 - ns.Cut(sale.neutral)), ahead + sale.qty)
  if not sale.picked then sale.duration = sale.best end
end

-- does a vendor pay at least what an auction should bring, after the cut and the
-- deposits it will likely lose first?
local function VendorPaysMore(sale)
  local total = math.floor(sale.unit * sale.qty * (1 - ns.Cut(sale.neutral)))
  local lost = sale.times and sale.times[sale.duration].lost or 0
  return sale.unit > 0 and ns.VendorPrice(sale.link) * sale.qty >= total - lost
end

-- what the last look at the auction house said about it: true, false, or nil when that
-- was over half an hour ago. "Sell all queued" leaves out the ones that are true
local vendorPaysMore = {} -- [key] = { yes, t }
function ns.VendorPaysMore(key)
  local v = vendorPaysMore[key]
  if v and v.t > GetTime() - 1800 then return v.yes end
end

local Next

-- the price is as good as it gets. in the queue, go past what belongs at a vendor,
-- unless you opened it yourself or are setting your own price
local function Judge(sale)
  if sale.edited or sale.state ~= "ready" or sale.unit <= 0 then return end
  local yes = VendorPaysMore(sale)
  vendorPaysMore[sale.key] = { yes = yes, t = GetTime() }
  local run = ns.run
  if yes and run and sale.queued then
    run.done[sale.key] = true
    run.vendor = run.vendor + 1
    Next()
  end
end

-- your open auctions here, to see if somebody went below them:
-- [key] = { itemKey, link, neutral, stacks, asked }
local watched = {}

local function Found(sale, lowest, mine, other, rows)
  sale.rows, sale.bait = rows, nil
  if rows and rows[1] then
    local real, bait = ns.RealPrice(sale.link, rows)
    sale.bait = bait
    -- nothing but bait: go by the normal price
    lowest, mine = real and real.unit or ns.NormalPrice(sale.link), real and real.mine
  end
  sale.fair = not other and lowest or nil
  sale.lowest, sale.mine, sale.other = lowest, mine, other
  sale.checking, sale.noAnswer = nil, nil
  if sale.state == "searching" then sale.state = "ready" end
  local before = sale.unit
  Suggest(sale)
  if before > 0 and sale.unit ~= before then
    sale.before, sale.opened = before, GetTime()
    C_Timer.After(1.1, ns.Changed)
  end
  if sale.state == "ready" then SuggestTime(sale) end
  if lowest and not other and not watched[sale.key] then ns.SawPrice(sale.key, sale.neutral, lowest) end
  Judge(sale)
  ns.Changed()
end

local function Search(sale, location)
  local id = C_Item.GetItemID(location)
  local class = select(12, C_Item.GetItemInfo(sale.link))
  WhenReady(function()
    if ns.sale ~= sale then return end
    local gear = class == Enum.ItemClass.Weapon or class == Enum.ItemClass.Armor
    if gear then
      -- without a level or bonus in the key, the answer has every version of it
      C_AuctionHouse.SendSellSearchQuery(C_AuctionHouse.MakeItemKey(id),
        { { sortOrder = Enum.AuctionHouseSortOrder.Buyout, reverseSort = false } }, false)
    else
      local order = sale.commodity and Enum.AuctionHouseSortOrder.Price or Enum.AuctionHouseSortOrder.Buyout
      C_AuctionHouse.SendSearchQuery(C_AuctionHouse.GetItemKeyFromItem(location),
        { { sortOrder = order, reverseSort = false } }, false)
    end
  end)
  C_Timer.After(10, function()
    if ns.sale ~= sale or not sale.checking then return end
    if not sale.stored then Found(sale) end
    sale.checking, sale.noAnswer = nil, true
    Judge(sale)
    ns.Changed()
  end)
end

local watching = false

-- the auction house takes one request at a time, so when you or another addon is
-- searching (like Auctionator's undercut scan), stay out of the way
local QUIET = 5
local ours, busy = false, 0
for _, name in ipairs({ "SendSearchQuery", "SendSellSearchQuery", "SendBrowseQuery", "RequestMoreBrowseResults", "ReplicateItems" }) do
  hooksecurefunc(C_AuctionHouse, name, function() if not ours then busy = GetTime() end end)
end
local function Quiet() return GetTime() - busy >= QUIET end

local function Seen(key, rows)
  if not watched[key] or #rows == 0 then return end
  watched[key].asked = true -- also when it wasn't us who asked
  local real, bait, after = ns.RealPrice(watched[key].link, rows)
  -- the lowest ten prices, and how many there are of each
  local cheapest = {}
  for _, r in ipairs(rows) do
    local last = cheapest[#cheapest]
    if last and last.unit == r.unit and last.mine == r.mine then last.qty = last.qty + r.qty
    elseif #cheapest < 10 then table.insert(cheapest, { unit = r.unit, qty = r.qty, mine = r.mine }) end
  end
  ns.SawPrice(key, watched[key].neutral, real and real.unit or ns.NormalPrice(watched[key].link),
    bait and rows[1].unit, after and after.unit, cheapest)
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

function ns.Risky(cheaper) return cheaper.level == "real" or cheaper.level == "huge" end

local byHand = false -- you clicked "Check for undercuts", so say how it went

-- one search a second, and none while you're selling something
local function Watch()
  watching = false
  if not isOpen then return end
  local todo
  for _, w in pairs(watched) do if not w.asked then todo = w end end
  if not todo then
    if byHand then
      byHand = false
      local n = 0
      for _, row in ipairs(ns.SellList()) do if row.cheaper and ns.Risky(row.cheaper) then n = n + 1 end end
      ns.Print(n == 0 and "Nobody is undercutting you." or "Undercut on %d %s, see To sell.", n, n == 1 and "item" or "items")
      ns.Changed()
    end
    return
  end
  if not ns.sale and Quiet() and C_AuctionHouse.IsThrottledMessageSystemReady() then
    todo.asked, ours = true, true
    C_AuctionHouse.SendSearchQuery(todo.itemKey, { { reverseSort = false,
      sortOrder = todo.stacks and Enum.AuctionHouseSortOrder.Price or Enum.AuctionHouseSortOrder.Buyout } }, false)
    ours = false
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

ns.On("COMMODITY_SEARCH_RESULTS_UPDATED", function(itemID)
  local rows = {}
  for i = 1, C_AuctionHouse.GetNumCommoditySearchResults(itemID) or 0 do
    local r = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, i)
    if r then rows[#rows + 1] = { unit = r.unitPrice, qty = r.quantity, mine = r.containsOwnerItem } end
  end
  Seen(tostring(itemID), rows)
  local sale = ns.sale
  if sale and sale.commodity and sale.itemID == itemID then Found(sale, nil, nil, nil, rows) else ns.Changed() end
end)

ns.On("ITEM_SEARCH_RESULTS_UPDATED", function(itemKey)
  local byKey, any = {}, nil
  for i = 1, C_AuctionHouse.GetNumItemSearchResults(itemKey) or 0 do
    local r = C_AuctionHouse.GetItemSearchResultInfo(itemKey, i)
    local key = r and (r.buyoutAmount or 0) > 0 and ns.ItemKey(r.itemLink)
    if key then
      byKey[key] = byKey[key] or {}
      table.insert(byKey[key], { unit = r.buyoutAmount, qty = r.quantity or 1, mine = r.containsOwnerItem })
      if not any or r.buyoutAmount < any.buyoutAmount then any = r end
    end
  end
  for key, rows in pairs(byKey) do Seen(key, rows) end
  local sale = ns.sale
  if not sale or sale.commodity or sale.itemID ~= itemKey.itemID then ns.Changed() return end
  local rows = byKey[sale.key]
  -- only the same item with another bonus: better than nothing
  if rows then Found(sale, nil, nil, false, rows) else Found(sale, any and any.buyoutAmount, any and any.containsOwnerItem, any ~= nil, {}) end
end)

local function OpenSale(key, location)
  local link = C_Item.GetItemLink(location)
  local max = C_AuctionHouse.GetAvailablePostCount(location) or 1
  local hand = ns.InHand(key)
  ns.sale = {
    icon = select(10, C_Item.GetItemInfo(link)), key = key, link = link, itemID = C_Item.GetItemID(location), hand = hand, max = max,
    commodity = C_AuctionHouse.GetItemCommodityStatus(location) == Enum.ItemCommodityStatus.Commodity,
    qty = math.max(1, math.min(hand, max)), unit = 0, duration = 3, state = "searching", checking = true,
  }
  local sale = ns.sale
  -- start from the price we already have, and check it in the background
  FindHouse(sale)
  sale.stored, sale.source = ns.StoredPrice(link, sale.neutral)
  if sale.stored then
    sale.state = "ready"
    Suggest(sale)
    SuggestTime(sale)
  end
  Search(sale, location)
  ns.Changed()
end

-- open the sale panel for one tagged item, whatever it shows now
function ns.StartSale(key)
  if not isOpen then ns.Print("Open the auction house to list it.") return end
  if ns.OnHold(key) then ns.Print("That item is on hold. Tick it first.") return end
  local location = Locate(key)
  if not location then ns.Print("You can't list that right now.") return end
  local run = ns.run
  if run then
    local known = false
    for _, k in ipairs(run.keys) do known = known or k == key end
    if not known then run.keys[#run.keys + 1] = key end
    run.done[key] = nil
  end
  OpenSale(key, location)
end

-- tagged items in your bags that aren't on hold
function ns.Queue()
  local keys = {}
  for _, row in ipairs(ns.SellList()) do
    if row.stage == "hand" and row.inBags > 0 and not row.hold and not ns.VendorPaysMore(row.key) then
      table.insert(keys, ns.Relisting(row.key) and 1 or #keys + 1, row.key)
    end
  end
  return keys
end

-- move on to the next queued item, or finish
function Next()
  local run = ns.run
  ns.sale = nil
  for _, key in ipairs(run and run.keys or {}) do
    local location = not run.done[key] and ns.InHand(key) > 0 and not ns.OnHold(key) and Locate(key)
    if not location then
      run.done[key] = true
    else
      OpenSale(key, location)
      -- a short pause, so a double click can't post an item you haven't seen
      ns.sale.opened, ns.sale.queued = GetTime(), true
      C_Timer.After(1.1, ns.Changed)
      return
    end
  end
  if run then
    ns.Print("Done: %d of %d items listed.", run.listed, #run.keys)
    if run.vendor > 0 then ns.Print("A vendor pays more for %d, marked in To sell.", run.vendor) end
  end
  ns.run = nil
  ns.Changed()
end

function ns.SellAll()
  if not isOpen then return end
  local keys = ns.Queue()
  if #keys == 0 then return end
  ns.run = { keys = keys, done = {}, listed = 0, vendor = 0 }
  Next()
end

-- stop listing this item, if it's the one in the panel
function ns.DropSale(key)
  if not ns.sale or ns.sale.key ~= key then return end
  if ns.run then ns.SkipSale() else ns.CancelSale() end
end

function ns.SkipSale()
  if ns.run and ns.sale then ns.run.done[ns.sale.key] = true end
  Next()
end

-- which item of the queue the panel shows: 2 of 5, say
function ns.RunStep()
  local n = 1
  for _, key in ipairs(ns.run.keys) do if ns.run.done[key] and key ~= ns.sale.key then n = n + 1 end end
  return n, #ns.run.keys
end

function ns.CancelSale()
  ns.sale, ns.run = nil, nil
  ns.Changed()
end

-- what the seller typed or picked
function ns.EditSale(field, value)
  local sale = ns.sale
  if not sale or sale.state == "posting" or sale[field] == value then return end
  sale[field] = value
  if field == "unit" then sale.edited, sale.before = true, nil end
  if field == "duration" then sale.picked = true end
  if sale.state == "confirm" then sale.state, sale.confirm = "ready", nil end
  if sale.state == "ready" then SuggestTime(sale) end
  ns.Changed()
end

-- the deposit for the quantity being sold, for one of the three listing times
function ns.SaleDeposit(duration)
  local sale = ns.sale
  local location = sale and Locate(sale.key)
  if not location or sale.qty < 1 or sale.qty > sale.max then return 0 end
  if sale.commodity then return C_AuctionHouse.CalculateCommodityDeposit(sale.itemID, duration, sale.qty) or 0 end
  return C_AuctionHouse.CalculateItemDeposit(location, duration, sale.qty) or 0
end

-- way above what it normally goes for? then somebody probably bought out the cheap ones, and
-- it won't sell once those are back. returns the normal price
local function Spike(sale, worth)
  local normal = math.min(worth.normal or math.huge, sale.stored or math.huge)
  if sale.unit > normal * ns.db.settings.limits.high then return normal end
end

-- what the panel shows: deposit, what's left after the cut, whether Post works
-- and a warning, if there's anything to warn about
function ns.SaleSummary()
  local sale = ns.sale
  local location = Locate(sale.key)
  local s = { deposit = 0, total = math.floor(sale.unit * sale.qty * (1 - ns.Cut(sale.neutral))),
    lost = sale.times and sale.times[sale.duration].lost or 0 }
  local valid = location and sale.qty >= 1 and sale.qty <= sale.max
  if valid then s.deposit = ns.SaleDeposit(sale.duration) end
  local worth = ns.Worth(sale.link)
  local normal = Spike(sale, worth)
  s.spike = normal ~= nil
  -- far below what it's worth: ask before posting
  local fair = sale.fair or ns.NormalPrice(sale.link)
  s.low = ns.db.settings.ignoreBait and fair and sale.unit > 0 and sale.unit < fair * 0.5 and fair or nil
  s.unsure = sale.bait == "unsure" and not sale.edited
  if inFlight then
    s.warning = inFlight == sale and "Posting..." or "Posting the last item..."
  elseif sale.state == "confirm" then
    s.warning = "A big update is coming: unsold items come back early and you lose the deposit."
  elseif not location then
    s.warning = "It's not in your bags any more."
  elseif not valid then
    s.warning = ("You can list 1 to %d."):format(sale.max)
  elseif GetMoney() < s.deposit then
    s.warning = "You don't have enough gold for the deposit."
  elseif sale.failed then
    s.warning = "The last post wasn't confirmed. Check your auctions first."
  elseif normal then
    s.warning = ("%d times the normal price of %s! If it doesn't sell, you lose the %s deposit."):format(
      sale.unit / normal, ns.Coins(normal), ns.Coins(s.deposit))
  elseif s.low then
    s.warning = ("Far below the real price of %s each."):format(ns.Coins(s.low))
  elseif s.unsure then
    s.warning = "Far below the next listing. Could be bait, too little to go by."
  elseif VendorPaysMore(sale) then
    s.warning = ("A vendor pays more: %s each."):format(ns.Coins(worth.vendor))
  elseif sale.unit > 0 and worth.usual and sale.unit < worth.usual * 0.7 then
    s.warning = ("Well below the usual price of %s each."):format(ns.Coins(worth.usual))
  elseif sale.qty > sale.hand then
    s.warning = ("%d of these are your own."):format(sale.qty - sale.hand)
  elseif sale.unit > 0 then
    s.warning = ns.OtherHouse(sale.key, sale.qty, sale.neutral, s.total - s.lost, s.lost, worth.vendor)
  end
  if not s.warning and sale.unit > 0 and not C_AuctionHouse.IsThrottledMessageSystemReady() then
    s.warning = "The auction house is busy, one moment..."
  end
  s.canPost = valid and sale.unit > 0 and GetMoney() >= s.deposit
    and not (sale.opened and GetTime() < sale.opened + 1)
    and not inFlight and (sale.state == "ready" or sale.state == "confirm") and C_AuctionHouse.IsThrottledMessageSystemReady()
  return s
end

local function Failed(sale)
  if not sale or inFlight ~= sale then return end
  inFlight = nil
  sale.state, sale.failed = "ready", true
  if ns.run then ns.run.done[sale.key] = nil end
  if ns.sale ~= sale then ns.Print("%s wasn't confirmed. Check your auctions first.", ns.Label(sale.link)) end
  ns.Changed()
end

local function Posting(sale)
  sale.state, sale.confirm, sale.failed = "posting", nil, nil
  inFlight = sale
  if ns.run then ns.run.done[sale.key] = true end
  sale.left = sale.commodity and 1 or sale.qty
  sale.try = (sale.try or 0) + 1
  local try = sale.try
  -- several of one item go up one by one, so only give up when nothing moves
  local function Check(before)
    if inFlight ~= sale or sale.try ~= try then return end
    if sale.left < before then
      local now = sale.left
      C_Timer.After(10, function() Check(now) end)
    else
      Failed(sale)
    end
  end
  local start = sale.left
  C_Timer.After(10, function() Check(start) end)
end

-- has to come from a real click, addons can't post on their own (probably for the best)
function ns.PostSale(sure)
  local sale = ns.sale
  local s = sale and ns.SaleSummary()
  if not s or not s.canPost then return end
  if s.low and not sure and sale.state ~= "confirm" then
    local unit, qty = sale.unit, sale.qty
    ns.Ask(("Post %d x %s at %s each?\nThe real price is about %s."):format(qty, ns.Label(sale.link), ns.Coins(unit), ns.Coins(s.low)), function()
      if ns.sale == sale and sale.unit == unit and sale.qty == qty then ns.PostSale(true) end
    end)
    return
  end
  local confirming = sale.state == "confirm"
  local post = sale.commodity and "PostCommodity" or "PostItem"
  local location = confirming and sale.confirm or Locate(sale.key)
  ns.NoticePost(location, sale.duration, sale.qty, sale.unit, sale.commodity)
  Posting(sale)
  -- items take a bid and a buyout, commodities only a price
  local bid, buyout = sale.unit, nil
  if not sale.commodity then bid, buyout = nil, sale.unit end
  local ask = C_AuctionHouse[confirming and "Confirm" .. post or post](location, sale.duration, sale.qty, bid, buyout)
  if ask and not confirming then
    sale.state, sale.confirm, inFlight = "confirm", location, nil
    if ns.run then ns.run.done[sale.key] = nil end
  end
  ns.Changed()
end

-- the game's own "are you sure" window can't answer for us, so the panel does
ns.On("AUCTION_HOUSE_POST_WARNING", function()
  if not ns.sale or (ns.sale.state ~= "confirm" and ns.sale.state ~= "posting") then return end
  C_Timer.After(0, function() StaticPopup_Hide("AUCTION_HOUSE_POST_WARNING") end)
end)

ns.On("AUCTION_HOUSE_AUCTION_CREATED", function()
  local sale = inFlight
  if not sale then return end
  sale.left = sale.left - 1
  if sale.left > 0 then return end
  inFlight = nil
  ns.Print("Listed %d x %s at %s each.", sale.qty, ns.Label(sale.link), ns.Coins(sale.unit))
  if ns.run then ns.run.listed = ns.run.listed + 1 end
  if ns.sale == sale then Next() else ns.Changed() end
end)

ns.On("AUCTION_HOUSE_POST_ERROR", function() Failed(inFlight) end)
ns.On("AUCTION_MULTISELL_FAILURE", function() Failed(inFlight) end)

-- stages
-- these notes on open auctions are only for show. money is booked from mail.
--   soldSoon = units sold whose gold hasn't arrived
--   ended    = it's off the auction house, and your mail has the rest: "Cancelled" (only
--              if you did), "Expired" or "Likely sold" (gone before its time was up)
--   byYou    = you cancelled it

local function Remaining(a) return a.qty - a.sold - a.back end

local function FindAuction(id) return ns.Find(ns.db.auctions, id) end

local function Ended(a) return a.byYou and "Cancelled" or a.ends > time() + 60 and "Likely sold" or "Expired" end

local function MarkEnded(id)
  local a = FindAuction(id)
  if a and (a.soldSoon or 0) < Remaining(a) then
    a.ended = Ended(a)
    ns.Changed()
  end
end

local function AskOwned()
  WhenReady(function() if isOpen then C_AuctionHouse.QueryOwnedAuctions({}) end end)
end
ns.AskOwned = AskOwned

-- compare with the game's own list of your auctions
local function Compare()
  if not isOpen then return end
  local live = {}
  for i = 1, C_AuctionHouse.GetNumOwnedAuctions() or 0 do
    local info = C_AuctionHouse.GetOwnedAuctionInfo(i)
    if info then live[info.auctionID] = info end
  end
  if ns.CompareOwned(live) then C_Timer.After(5, Compare) end
  local full = C_AuctionHouse.HasFullOwnedAuctionResults()
  for _, a in ipairs(ns.db.auctions) do
    local info = live[a.id]
    if info and info.status == Enum.AuctionStatus.Sold then
      a.soldSoon, a.ended = Remaining(a), nil
    elseif info then
      a.soldSoon, a.ended = math.max(0, Remaining(a) - (info.quantity or Remaining(a))), nil
      if info.timeLeftSeconds then a.ends = time() + info.timeLeftSeconds end
      if info.itemKey and not watched[a.key] then
        watched[a.key] = { itemKey = info.itemKey, link = a.link, neutral = a.neutral or false, stacks = (select(8, C_Item.GetItemInfo(a.link)) or 1) > 1 }
      end
    elseif full and a.char == ns.Me() and time() - a.t > 60 and (a.soldSoon or 0) < Remaining(a) then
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
  local a = FindAuction(id)
  -- a stack can sell in parts, and only the auction house knows how many went
  if a and a.qty == 1 then a.soldSoon, a.soldAt = 1, time() ns.Changed() end
  if isOpen then AskOwned() end
end)
ns.On("AUCTION_HOUSE_AUCTIONS_EXPIRED", MarkEnded)

-- unsell: cancel an auction and keep the item off the queue when it comes back.
-- AUCTION_CANCELED also comes when the last of a stack sells, so remember what you
-- really cancelled, from here or any other window
local cancelling = {} -- [id] = "unsell" or "relist"
hooksecurefunc(C_AuctionHouse, "CancelAuction", function(id)
  local a = FindAuction(id)
  if a then a.byYou = true end
end)
ns.On("AUCTION_CANCELED", function(id)
  local a = FindAuction(id)
  if a and cancelling[id] then
    ns.SetRelist(a.key, cancelling[id] == "relist")
    ns.SetHold(a.key, cancelling[id] == "unsell")
  end
  if id then cancelling[id] = nil end
  MarkEnded(id)
end)

local function AskCancel(a, why, text)
  if not isOpen or not C_AuctionHouse.CanCancelAuction(a.id) then
    ns.Print("You can't cancel that one right now.")
    return
  end
  if (C_AuctionHouse.GetCancelCost(a.id) or 0) > 0 then
    ns.Print("Someone bid on it, so cancelling costs extra. Use the Auctions tab.")
    return
  end
  ns.Ask(text, function()
    if not isOpen then return end
    cancelling[a.id] = why
    C_AuctionHouse.CancelAuction(a.id)
    ns.Refresh()
  end)
end

function ns.Unsell(row)
  local a = FindAuction(row.auction)
  if not a then
    -- still in your bags: just stop tracking it
    if ns.sale and ns.sale.key == row.key then ns.CancelSale() end
    if ns.Untag(row.key, row.qty) > 0 then
      ns.Print("%d x %s untracked. It's still the guild's.", row.qty, ns.Label(row.link))
    end
    return
  end
  AskCancel(a, "unsell", ("Cancel the auction of %d x %s?\nYou lose the %s deposit."):format(
    Remaining(a), ns.Label(a.link), ns.Coins(a.deposit - a.refund)))
end

local ADVICE = {
  relist = "|cff66ff66Relist: yours likely won't sell in time.|r",
  wait = "|cffffcc66Better to wait: yours could still sell.|r",
  bait = "|cffffcc66Better to wait: this could be bait.|r",
  vendor = "|cffffcc66Better to cancel and vendor it: that pays more.|r",
}

-- cancel it, and put it first in line at the new price once it's back from the mail
function ns.Relist(row)
  local a = FindAuction(row.auction)
  local cheaper = a and ns.Undercut(a)
  if not cheaper then return end
  local advice = ns.RelistAdvice(a, Remaining(a), cheaper)
  local text = ("Cancel %d x %s and list it again?\nYou lose the %s deposit.\n\nNew price: about %s each, was %s.\nAfter the cut: %s. A vendor pays %s."):format(
    Remaining(a), ns.Label(a.link), ns.Coins(a.deposit - a.refund), ns.Coins(advice.price), ns.Coins(a.unit), ns.Coins(advice.net), ns.Coins(advice.vendor))
  if cheaper.chance then text = text .. ("\nChance yours still sells: about %d%%."):format(cheaper.chance * 100) end
  if a.relisted and time() - a.t < 3600 then text = text .. "\n|cffff9966You relisted it within the hour. Someone is watching this item.|r" end
  text = text .. "\n\n" .. ADVICE[advice.best]
  AskCancel(a, "relist", text)
end

-- sales in the mail whose gold is still on the way: { { name, bid, count } }
function ns.MarkOnTheWay(sales)
  local units = {}
  for _, s in ipairs(sales) do
    for _, a in ipairs(ns.db.auctions) do
      local left = Remaining(a) - (units[a] or 0)
      local n = s.count and s.count > 0 and s.count or left
      if a.char == ns.Me() and a.name == s.name and n > 0 and n <= left and math.abs(a.unit * n - s.bid) < n then
        units[a] = (units[a] or 0) + n
        break
      end
    end
  end
  for a, n in pairs(units) do a.soldSoon = math.max(a.soldSoon or 0, n) end
end

local function TimeLeft(seconds)
  if seconds >= 3600 then return math.floor(seconds / 3600 + 0.5) .. "h left" end
  return math.max(1, math.floor(seconds / 60)) .. "m left"
end

local function AuctionStage(a)
  local soldSoon = a.soldSoon or 0
  if soldSoon >= Remaining(a) then return "soon", "Sold (gold on the way)" end
  if a.ended then return "ended", a.ended .. " (check your mail)" end
  if a.ends <= time() then return "ended", "Expired (check your mail)" end
  if soldSoon > 0 then return "listed", ("Listed (%d sold)"):format(soldSoon) end
  return "listed", "Listed (" .. TimeLeft(a.ends - time()) .. ")"
end

-- say it in chat too, once for each auction
function ns.WarnUndercut()
  local guild, guildKey = ns.Guild()
  local new = 0
  for _, a in ipairs(guild and ns.db.auctions or {}) do
    if a.guild == guildKey and AuctionStage(a) == "listed" then
      local cheaper = ns.Undercut(a)
      local real = cheaper and ns.Risky(cheaper) or false
      if real and not a.warned then new = new + 1 end
      a.warned = real or nil
    end
  end
  if new > 0 then ns.Print("|cffff9966Undercut on %d %s.|r See To sell.", new, new == 1 and "item" or "items") end
end

-- every guild item on its way from the bank to gold, in the order it needs you:
-- { stage, text, key, link, name, qty, unit, total, fees, givers }, plus inBags and
-- hold for items in hand, and auction (its ID) and canCancel for auctions.
-- givers = { { name (nil if unknown), qty } }, biggest first.
-- strike = journal rows for ns.Strike, one for each batch in the row
local function Give(row, lot, qty)
  local name = lot and lot.donor
  row.maker = row.maker or not name and lot and lot.maker or nil
  for _, g in ipairs(row.givers) do if g.name == name then g.qty = g.qty + qty return row end end
  table.insert(row.givers, { name = name, qty = qty })
  table.sort(row.givers, function(a, b) if (a.name == nil) ~= (b.name == nil) then return b.name == nil end return a.qty > b.qty end)
  return row
end

function ns.SellList()
  local guild, guildKey = ns.Guild()
  if not guild then return {} end
  local groups = { unsure = {}, hand = {}, ended = {}, listed = {}, soon = {}, booked = {}, paid = {} }
  local lots, byKey, bags = {}, {}, ns.BagCounts()

  for _, lot in ipairs(guild.lots) do
    lots[lot.id] = lot
    if lot.hand > 0 then
      local row = byKey[lot.key]
      if not row then
        row = { stage = "hand", key = lot.key, link = lot.link, name = lot.name, qty = 0, fees = 0, givers = {}, strike = {} }
        byKey[lot.key] = row
        table.insert(groups.hand, row)
      end
      row.qty, row.fees = row.qty + lot.hand, row.fees + lot.fees
      Give(row, lot, lot.hand)
      table.insert(row.strike, ns.LotRow(guildKey, lot))
    end
  end
  for _, row in ipairs(groups.hand) do
    row.inBags = math.min(row.qty, bags[row.key] or 0)
    row.text = row.inBags == row.qty and "In your bags"
      or row.inBags == 0 and "Not in bags (check mail)" or ("%d of %d in your bags"):format(row.inBags, row.qty)
    row.hold = ns.OnHold(row.key)
    row.vendorPaysMore = ns.VendorPaysMore(row.key)
    if row.vendorPaysMore == nil then
      local worth = ns.Worth(row.link)
      row.vendorPaysMore = worth.afterCut and worth.vendor > 0 and worth.vendor >= worth.afterCut or false
    end
    if row.vendorPaysMore and row.inBags > 0 then row.text = "Vendor pays more" end
    if ns.Relisting(row.key) then row.text = row.inBags > 0 and "3 of 3, Ready to post" or "2 of 3, Get from mail" end
    if row.hold then row.text = row.inBags == 0 and "On hold (check mail)" or "On hold" end
  end

  for _, a in ipairs(ns.db.auctions) do
    if a.unsure then
      table.insert(groups.unsure, { stage = "unsure", text = "Listed (whose is it?)", key = a.key, link = a.link, name = a.name,
        qty = Remaining(a), auction = a.id, unit = a.unit, total = math.floor(a.unit * Remaining(a) * (1 - ns.Cut(a.neutral))) })
    end
    local qty = 0
    for _, part in ipairs(a.parts) do qty = qty + part.left end
    if a.guild == guildKey and qty > 0 then
      local stage, text = AuctionStage(a)
      local lot = lots[a.parts[1].lot]
      local cheaper = stage == "listed" and ns.Undercut(a) or nil
      if cheaper then
        text = (cheaper.bait and "Bait? by " or "Undercut by ") .. ns.Coins(cheaper.by)
        if cheaper.tiers then text = ("%s (%d cheaper)"):format(text, cheaper.ahead) end
      end
      if stage == "ended" and a.byYou and ns.Relisting(a.key) then text = "2 of 3, Get from mail" end
      if cancelling[a.id] == "relist" then text = "1 of 3, Cancelling" end
      local odds
      if cheaper then odds = cheaper.odds elseif stage == "listed" then odds = ns.SellChance(a, 0) end
      local row = { cheaper = cheaper, odds = odds, left = TimeLeft(a.ends - time()), stage = stage, text = text, key = a.key, link = a.link, name = a.name, qty = qty,
        auction = a.id, canCancel = stage == "listed" and a.char == ns.Me(), unit = a.unit, total = math.floor(a.unit * qty * (1 - ns.Cut(a.neutral))), fees = lot and lot.fees, givers = {}, strike = {} }
      for _, part in ipairs(a.parts) do
        if part.left > 0 then
          Give(row, lots[part.lot], part.left)
          table.insert(row.strike, ns.LotRow(guildKey, lots[part.lot]))
        end
      end
      -- the ones that need you go first
      local at = #groups[stage] + 1
      local function Rank(r) return not r.cheaper and 3 or ({ huge = 0, real = 1, bait = 2, small = 3 })[r.cheaper.level] end
      while at > 1 and Rank(groups[stage][at - 1]) > Rank(row) do at = at - 1 end
      table.insert(groups[stage], at, row)
    end
  end

  -- what you paid in covers the oldest sales first. paid sales stay for a week
  local paid, sum = ns.Totals("guild", guildKey).paid, 0
  for _, r in ipairs(ns.db.journal) do
    if r.unsure then
      table.insert(groups.unsure, { stage = "unsure", text = "Sold (whose was it?)", key = r.key, link = ns.RowLink(r), name = r.name,
        qty = r.qty, sale = r, unit = r.gross / r.qty, total = r.net })
    end
    if r.side == "guild" and r.guild == guildKey and not r.struck then
      sum = sum + (r.net or 0)
      local covered = sum <= paid
      if (r.type == "Sale" or r.type == "Vendored") and (not covered or r.t > time() - 7 * DAY) then
        local lot = lots[r.lot]
        table.insert(groups[covered and "paid" or "booked"], 1, { stage = covered and "paid" or "booked",
          text = (r.type == "Sale" and "Sold" or "Vendored") .. (covered and " (guild paid)" or " (owed to guild)"),
          key = r.key, link = ns.RowLink(r), name = r.name, qty = r.qty, unit = r.gross / r.qty, total = r.net,
          fees = lot and lot.fees, maker = not r.donor and lot and lot.maker or nil, givers = { { name = r.donor, qty = r.qty } }, strike = { r } })
      end
    end
  end

  local rows = {}
  for _, stage in ipairs({ "unsure", "hand", "ended", "listed", "soon", "booked", "paid" }) do
    for _, row in ipairs(groups[stage]) do rows[#rows + 1] = row end
  end
  return rows
end

ns.On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(kind)
  if kind ~= AUCTIONEER then return end
  isOpen = true
  wipe(waiting)
  wipe(watched)
  AskOwned()
  for _, row in ipairs(ns.SellList()) do
    if row.stage ~= "paid" and row.stage ~= "booked" then ns.ShowTab("sell") return end
  end
  ns.Changed()
end)

ns.On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(kind)
  if kind ~= AUCTIONEER then return end
  isOpen, ns.sale, ns.run, inFlight = false, nil, nil, nil
  ns.StopAsking()
  wipe(waiting)
  byHand = false
  wipe(cancelling) -- one that never went through shouldn't say "Cancelling" forever
  ns.Changed()
end)
