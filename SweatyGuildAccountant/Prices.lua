-- every price comes through here: Auctionator (only the API they document), Blizzard's own
-- auction data (optional), which the helper drops into the SweatyGuildAccountant_Data addon.
-- want another price source? this is the only file you have to touch
local _, ns = ...
local CALLER = "SweatyGuildAccountant"

-- what the auction house keeps. the sale mail gives the real figure
function ns.Cut(neutral) return neutral and 0.15 or 0.05 end

-- when Blizzard made the copy of its auction data we have, or nil
function ns.MarketTime() return SweatyGuildAccountantFeed and SweatyGuildAccountantFeed.t end

-- ok this one is a hack. the game reads an addon's files when that addon loads, and an
-- addon only loads once. so the helper makes eight extra addons with the same data that load
-- on demand, and every one of them is good for one refresh without a /reload. once they are
-- all used up you do have to reload, and then you get all eight back
local SPARES, KEEP_FOR_CLICKS, HOUR = 8, 3, 3600
local lastLook = 0

local function Spares()
  local names = {}
  for i = 1, SPARES do
    local name = "SweatyGuildAccountant_Data" .. i
    if C_AddOns.DoesAddOnExist(name) and not C_AddOns.IsAddOnLoaded(name) then names[#names + 1] = name end
  end
  return names
end
function ns.CanLoadData() return #Spares() > 0 end

-- bring in what the helper fetched last. returns true if it's newer, or nil and why not
local function LoadData()
  local before = ns.MarketTime() or 0
  lastLook = time()
  for _, name in ipairs(Spares()) do
    if C_AddOns.LoadAddOn(name) then
      ns.Changed()
      if (ns.MarketTime() or 0) > before then return true end
      local ran = SweatyGuildAccountantFeedStatus and SweatyGuildAccountantFeedStatus.t
      if ran and ran > time() - 2400 then
        return nil, "No newer auction data yet. There's a new copy about once an hour."
      end
      return nil, 'The helper hasn\'t run lately. Copy the "run it now" path in the settings.'
    end
  end
  return nil, "This needs a reload now. Click again to do it."
end

-- the button in the window
function ns.GetNewData()
  if not ns.CanLoadData() then ReloadUI() return end
  local newer, why = LoadData()
  ns.Print(newer and "Auction data updated, %d minutes old." or why, (time() - (ns.MarketTime() or 0)) / 60)
end

-- by itself when you open the auction house and a newer copy should be there
ns.On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(kind)
  if kind ~= Enum.PlayerInteractionType.Auctioneer then return end
  if (ns.MarketTime() or time()) < time() - 1.5 * HOUR and lastLook < time() - HOUR and #Spares() > KEEP_FOR_CLICKS then LoadData() end
end)

-- the Blizzard API keys for the helper. they live in the saved file of the
-- SweatyGuildAccountant_Data addon, away from the ledger, so sharing the ledger can't
-- leak them. nothing may print or export them. without that addon there's no helper either
function ns.HasHelper() return C_AddOns.IsAddOnLoaded("SweatyGuildAccountant_Data") end

-- first character, asterisks, last two characters
function ns.MaskedKey(field)
  local key = SweatyGuildAccountantKeys and SweatyGuildAccountantKeys[field]
  if not key then return "" end
  if #key < 8 then return ("*"):rep(#key) end
  return key:sub(1, 1) .. ("*"):rep(#key - 3) .. key:sub(-2)
end

-- field = clientId or secret (nil value forgets it), faction or neutral (the
-- auction house numbers) or region. returns false if it can't be a key
function ns.SetKey(field, value)
  if value and not tostring(value):match("^%w+$") then return false end
  SweatyGuildAccountantKeys = SweatyGuildAccountantKeys or {}
  SweatyGuildAccountantKeys[field] = value
  return true
end

-- the auction house numbers are the same in every region: Alliance, Horde, neutral
ns.REALM_TYPES = { "Normal", "PvP", "RP", "RP PvP", "Hardcore" }
local HOUSES = { Normal = { 111, 114, 117 }, PvP = { 110, 113, 116 }, RP = { 119, 120, 121 }, ["RP PvP"] = { 123, 124, 125 },
  Hardcore = { 112, 115, 118 } }

-- the game hides the realm, but not which rules it plays by. nil if it won't say
function ns.RealmType()
  local rules, Active = Enum.GameRule or {}, C_GameRules and C_GameRules.IsGameRuleActive
  if not Active or not rules.PvPRuleset or not rules.RPRuleset then return nil end
  if rules.HardcoreRuleset and Active(rules.HardcoreRuleset) then return "Hardcore" end
  local pvp, rp = Active(rules.PvPRuleset), Active(rules.RPRuleset)
  return rp and pvp and "RP PvP" or rp and "RP" or pvp and "PvP" or "Normal"
end

local function House(realmType, field)
  local numbers = HOUSES[realmType]
  return numbers and numbers[field == "neutral" and 3 or UnitFactionGroup("player") == "Alliance" and 1 or 2]
end

-- fill in both numbers, for the type you picked or else the one the game says.
-- returns the type, or nil if we can't tell
function ns.FindHouses(realmType)
  realmType = realmType or ns.RealmType()
  if not realmType then return nil end
  for _, field in ipairs({ "faction", "neutral" }) do ns.SetKey(field, House(realmType, field)) end
  return realmType
end

-- 124 -> "Horde, RP PvP" and "RP PvP"
function ns.HouseName(number)
  for realmType, numbers in pairs(HOUSES) do
    for i, n in ipairs(numbers) do
      if n == number then return ({ "Alliance", "Horde", "Neutral" })[i] .. ", " .. realmType, realmType end
    end
  end
end

function ns.HouseNumber(field)
  return SweatyGuildAccountantKeys and SweatyGuildAccountantKeys[field] or House(ns.RealmType(), field)
end

-- where the helper lives. an addon can't look that up, so this is the default install
local TOOLS = "C:\\Program Files (x86)\\World of Warcraft\\_forever_\\Interface\\AddOns\\SweatyGuildAccountant_Data\\Tools"
-- quoted, so it works in Win+R with the spaces
function ns.ToolPath(file) return ('"%s\\%s"'):format(TOOLS, file) end

ns.REGIONS = { "us", "kr", "eu", "tw" } -- in the order GetCurrentRegion() counts them
function ns.Region() return SweatyGuildAccountantKeys and SweatyGuildAccountantKeys.region or ns.REGIONS[GetCurrentRegion()] or "us" end

-- the helper can't ask the game, so write down what we use
ns.On("PLAYER_LOGIN", function()
  if not ns.HasHelper() then return end
  ns.SetKey("region", ns.Region())
  for _, field in ipairs({ "faction", "neutral" }) do ns.SetKey(field, ns.HouseNumber(field)) end
end)

-- what Blizzard's data says about an item at one kind of auction house:
-- { price (lowest, nil if none is listed), listed, perHour, perDay }. the last two
-- are units sold, nil until the helper has watched for six hours
local MIN_WATCHED, FRESH = 6, 86400
function ns.Market(key, neutral)
  local feed = SweatyGuildAccountantFeed
  if not feed or not key or feed.t < time() - FRESH then return nil end
  -- the data lists an item's bonuses in order; links may not
  local id, bonuses = key:match("^([^%+]+)%+(.+)$")
  if id then
    local list = {}
    for bonus in bonuses:gmatch("%d+") do list[#list + 1] = tonumber(bonus) end
    table.sort(list)
    key = id .. "+" .. table.concat(list, "+")
  end
  local row = feed[neutral and "neutral" or "faction"][key]
  if not row then return nil end
  local price, listed, sold, minutes = row:match("^(%d+),(%d+),(%d+),(%d+)$")
  price, sold, minutes = tonumber(price), tonumber(sold), tonumber(minutes)
  local market = { price = price > 0 and price or nil, listed = tonumber(listed), sold = sold, hours = minutes / 60 }
  if market.hours >= MIN_WATCHED then
    -- nothing sold yet doesn't mean never: count it as half a sale
    market.perHour = math.max(sold, 0.5) / market.hours
    market.perDay = sold / market.hours * 24
  end
  return market
end

function ns.Age(days)
  if not days then return "last scan" end
  return days <= 0 and "today" or days == 1 and "yesterday" or days .. " days ago"
end

-- latest lowest price each, and how many days old it is
local function ScanPrice(link)
  local price = Auctionator.API.v1.GetAuctionPriceByItemLink(CALLER, link)
  if price and price > 0 then return price, Auctionator.API.v1.GetAuctionAgeByItemLink(CALLER, link) end
end

-- bait: a few units listed cheap, so you match them and the seller buys yours. the market
-- goes by the first price with real quantity behind it, so skip what's below that:
-- up to baitShare of what others list, if it's baitNext below the next one. way below
-- normal even a bit more is bait, as long as it's few. the limits are in the settings
local ENOUGH = 10 -- units on sale to judge by without any history
local MIN_DAYS = 3 -- fewer days is too little history

-- what an item normally goes for, or nil with too little history to say
function ns.NormalPrice(link)
  local normal, days = ns.PriceUsual(link)
  if days >= MIN_DAYS then return normal end
  local market = ns.Market(ns.ItemKey(link), false)
  return normal and market and market.price and math.min(normal, market.price) or nil
end

-- rows = { { unit, qty, mine } }, everything on sale. returns the listing to go by and
-- the bait we skipped as { unit, qty }. the listing is nil when it's all bait. bait is
-- "unsure" when it looks like it, but there's too little to go by. next is the listing
-- after it
function ns.RealPrice(link, rows)
  table.sort(rows, function(a, b) return a.unit < b.unit end)
  if not ns.db.settings.ignoreBait or not rows[1] or rows[1].mine then return rows[1] end
  local normal, others, skipped, real = ns.NormalPrice(link), 0, 0, nil
  local limits = ns.db.settings.limits
  local gap, far = 1 - limits.baitNext / 100, 1 - limits.baitNormal / 100
  for _, r in ipairs(rows) do if not r.mine then others = others + r.qty end end
  for _, r in ipairs(rows) do
    local limit = math.max(1, others * limits.baitShare / 100)
    if normal and r.unit < normal * far then limit = math.max(limit, math.min(limits.baitUnits, others / 3)) end
    if r.mine or skipped + r.qty > limit then real = r break end
    skipped = skipped + r.qty
  end
  local low = rows[1].unit
  local just = normal and low >= normal * (real and gap or far) or real and low > real.unit * gap -- just cheaper
  if skipped == 0 or just or not normal and not real then return rows[1] end
  if not normal and others < ENOUGH then return rows[1], "unsure", real end
  return real, { unit = low, qty = skipped }, real
end

-- Auctionator only says how many days old a price is. so we keep the one from when you
-- listed something, and note the time when a later scan has another
function ns.NoteScans()
  for _, a in ipairs(ns.db.auctions) do
    local price = ScanPrice(a.link) or 0
    if a.scan and price > 0 and price ~= a.scan then a.scanAt = time() end
    if price > 0 or not a.scan then a.scan = price end
  end
end
function ns.LastScan(link) return ScanPrice(link) or 0 end

local function Units(n) return n < 10 and ("%.1f"):format(n) or ("%d"):format(n + 0.5) end

-- is somebody cheaper than this auction of yours? goes by the newest look since you
-- listed it: the auction house itself, Auctionator or Blizzard's data. your own listings
-- don't count. returns nil or { price, by, from, t, tiers, ahead, odds, chance, level }.
-- by = how far below yours, ahead = units that sell before yours, chance = that yours
-- still sells in time (nil if we can't tell), level = "bait" if that's all it seems to be,
-- "small" if you'll probably be fine, "huge" or "real"
function ns.Undercut(auction)
  local neutral, mine = auction.neutral or false, auction.unit
  for _, a in ipairs(ns.db.auctions) do
    if a.key == auction.key and (a.neutral or false) == neutral and not a.ended and a.ends > time() then mine = math.min(mine, a.unit) end
  end
  local best, t = nil, auction.t
  local function Newer(price, from, seen, bait)
    if price and price > 0 and seen and seen > t then best, t = { price = price, from = from, t = seen, bait = bait }, seen end
  end
  -- these two are a price without a quantity, so anything that low could be bait
  local limits = ns.db.settings.limits
  local limit = ns.db.settings.ignoreBait and (ns.NormalPrice(auction.link) or 0) * (1 - limits.baitNormal / 100) or 0
  local market = ns.Market(auction.key, neutral)
  if market and market.price then Newer(market.price, "Blizzard", SweatyGuildAccountantFeed.t, market.price < limit) end
  -- Auctionator doesn't tell random bonuses apart
  if not neutral and auction.scan and not auction.key:find("+", 1, true) then
    Newer(auction.scan, "Auctionator", auction.scanAt, auction.scan < limit)
  end
  local seen = ns.db.houses[auction.key]
  seen = seen and seen[neutral and "neutral" or "faction"]
  if seen then
    -- a real listing below yours counts, whatever sits under it
    local bait = seen.bait and seen.next and seen.next >= mine
    Newer(bait and seen.bait or seen.price, "auction house", seen.t, bait or nil)
  end
  if not best or best.price >= mine then return nil end
  best.by, best.ahead = mine - best.price, 0
  -- how many there are at each price below yours
  if best.from == "auction house" then
    best.tiers = {}
    for _, row in ipairs(seen.rows or {}) do
      local last = best.tiers[#best.tiers]
      if row.unit < mine and not row.mine then
        if last and last.unit == row.unit then last.qty = last.qty + row.qty else table.insert(best.tiers, { unit = row.unit, qty = row.qty }) end
      end
    end
    for _, tier in ipairs(best.tiers) do best.ahead = best.ahead + tier.qty end
  elseif market then
    best.ahead = market.listed or 0
  end
  best.odds = ns.SellChance(auction, best.ahead)
  best.chance = best.odds and best.odds.chance
  local percent = best.by / mine * 100
  best.level = best.bait and "bait" or percent > limits.red and "huge" or percent <= limits.green and (best.chance or 1) >= limits.likely / 100 and "small" or "real"
  return best
end

-- the chance that an auction sells in the time it has left, with this many units going
-- before it. returns nil when there's too little to tell, or { chance (that all of it
-- sells), some (that at least one does), ahead, perDay, from }
local MIN_SOLD = 3 -- of your own, when there's no sales data
function ns.SellChance(a, ahead)
  local neutral, qty = a.neutral or false, a.qty - a.sold - a.back
  local left = math.max(0, a.ends - time()) / 3600
  local market = ns.Market(a.key, neutral)
  local odds = { ahead = ahead }
  if market and market.perHour then
    odds.chance = 1 - math.exp(-left * market.perHour / math.max(1, ahead + qty))
    odds.some = 1 - math.exp(-left * market.perHour / (ahead + 1))
    odds.perDay = Units(market.perDay)
    odds.from = ("%d hours of sales data"):format(market.hours)
  else
    -- your own sales went at the lowest price, so they say nothing once you're undercut
    local hours, n = ns.HoursToSell(a.key, neutral)
    if ahead > 0 or n < MIN_SOLD then return nil end
    odds.chance = 1 - math.exp(-left / math.max(0.1, hours))
    odds.from = ("your last %d sales"):format(n)
  end
  -- how it went is compared with the first guess, before the correction below
  a.chance = a.chance or odds.chance
  -- did more or less sell than we thought? starts out as if 5 went as expected
  local sold, expected = 5, 5
  for _, c in ipairs(ns.db.chances) do sold, expected = sold + (c.sold and 1 or 0), expected + c.chance end
  local fix = sold / expected
  odds.chance = math.min(0.99, odds.chance * fix)
  odds.some = odds.some and math.max(odds.chance, math.min(0.99, odds.some * fix))
  if #ns.db.chances > 0 then odds.from = ("%s, adjusted by %d of your auctions"):format(odds.from, #ns.db.chances) end
  return odds
end

-- should you cancel an undercut auction and list it again? the deposit is gone when you
-- cancel and when it runs out, so what counts is the chance that it still sells.
-- returns { price, net, vendor, best = "relist", "wait", "bait" or "vendor" }
function ns.RelistAdvice(a, qty, cheaper)
  local price = math.max(1, math.floor(cheaper.price * (1 - ns.db.settings.undercut / 100)))
  local net = math.floor(price * qty * (1 - ns.Cut(a.neutral)))
  local vendor = ns.VendorPrice(a.link) * qty
  local best = "relist"
  if cheaper.level == "bait" then best = "bait"
  elseif cheaper.level == "small" or (cheaper.chance or 0) >= ns.db.settings.limits.maybe / 100 or a.ends - time() < 7200 then best = "wait"
  elseif net - a.deposit <= vendor then best = "vendor" end
  return { price = price, net = net, vendor = vendor, best = best }
end

-- a price from today, or else Blizzard's data
function ns.PriceNow(link)
  local price, age = ScanPrice(link)
  if price and age == 0 then return price, age end
  local market = ns.Market(ns.ItemKey(link), false)
  if market and market.price then return market.price, 0 end
  return price, age
end

-- the best price we have without asking the auction house, and where it's from.
-- Auctionator's comes first, unless it's older than Blizzard's hourly data
function ns.StoredPrice(link, neutral)
  local market = ns.Market(ns.ItemKey(link), neutral or false)
  local price, age
  if not neutral then price, age = ScanPrice(link) end
  if market and market.price and age ~= 0 then return market.price, "Blizzard's hourly data" end
  if not price then return nil end
  return price, "Auctionator, " .. ns.Age(age)
end

-- usual price each: the median of the daily prices we wrote down ourselves, over
-- the last 14 days. Auctionator doesn't offer its history to other addons, so
-- this starts empty and gets better each day you scan. each day keeps its lowest price,
-- or one evening of somebody buying out the cheap ones would look normal
local MAX_DAYS = 14
local function Today() return math.floor(time() / 86400) end

local function Record(link)
  local price, age = ns.PriceNow(link)
  if not price or age ~= 0 then return end -- only prices seen today
  local key = ns.ItemKey(link)
  local entry = ns.db.prices[key]
  if not entry then
    entry = { link = link, days = {} }
    ns.db.prices[key] = entry
  end
  local today = Today()
  entry.days[today] = math.min(price, entry.days[today] or price)
  for day in pairs(entry.days) do if day <= today - MAX_DAYS then entry.days[day] = nil end end
end

-- returns the price (nil without any) and how many days it's based on
function ns.PriceUsual(link)
  Record(link)
  local entry = ns.db.prices[ns.ItemKey(link)]
  local prices, today = {}, Today()
  for day, price in pairs(entry and entry.days or {}) do
    if day > today - MAX_DAYS then prices[#prices + 1] = price end
  end
  if #prices == 0 then return nil, 0 end
  table.sort(prices)
  local mid = math.floor((#prices + 1) / 2)
  if #prices % 2 == 0 then return math.floor((prices[mid] + prices[mid + 1]) / 2), #prices end
  return prices[mid], #prices
end

-- after every Auctionator scan, write down today's price of each item we have
-- shown before, so the history grows even when you don't visit the bank
ns.On("PLAYER_LOGIN", function()
  local waiting
  Auctionator.API.v1.RegisterForDBUpdate(CALLER, function()
    if waiting then return end
    waiting = true
    C_Timer.After(2, function()
      waiting = false
      for _, entry in pairs(ns.db.prices) do Record(entry.link) end
      ns.NoteScans()
      ns.WarnUndercut()
      ns.Changed()
    end)
  end)
end)

-- everything the window needs to know about what an item is worth, per unit
function ns.Worth(link)
  local now, age = ns.PriceNow(link)
  local normal, days = ns.PriceUsual(link)
  local usual = days >= MIN_DAYS and normal or nil -- fewer days is only good for a warning
  local vendor = ns.VendorPrice(link)
  local afterCut = now and math.floor(now * (1 - ns.Cut())) or nil
  return { now = now, age = age, usual = usual, normal = normal, days = days, vendor = vendor, afterCut = afterCut }
end

-- listing time
-- the game refunds the deposit on a sale, so money is only lost on listings that
-- don't sell. for each time we estimate the chance p of selling and expect to
-- lose (1 - p) / p deposits on the way to a sale. the cheapest time wins
local TIMES = { 2, 8, 24 }
local GUESS_SHARE = 0.7                    -- how many listings sell at all, until we know
local GUESS_STACK, GUESS_OTHER = 4, 24     -- hours to sell, until we know

-- faction houses ask 2.5% of the vendor price per hour as a deposit, and the
-- neutral ones five times that. returns nil when it's too little to tell
function ns.IsNeutralDeposit(deposit, vendor, qty, hours)
  local faction = vendor * qty * hours * 0.025
  if faction < 2 or deposit <= 0 then return nil end
  return deposit > faction * 2.5
end

local function Share(key, neutral)
  local function Count(match)
    local sold, all = 0, 0
    for _, o in ipairs(ns.db.outcomes) do
      if o.result ~= "Cancelled" and (o.neutral or false) == neutral and (not match or o.key == match) then
        sold, all = sold + (o.result == "Sold" and 1 or 0), all + 1
      end
    end
    return sold, all
  end
  local sold, all = Count(key)
  if all < 5 then
    sold, all = Count()
    if all < 10 then return GUESS_SHARE end
  end
  return math.max(0.2, math.min(0.95, sold / all))
end

-- median hours your listings of this item took to sell, or nil, and how many did
function ns.HoursToSell(key, neutral)
  local took = {}
  for _, o in ipairs(ns.db.outcomes) do
    if o.key == key and o.result == "Sold" and (o.neutral or false) == neutral then took[#took + 1] = o.took / 3600 end
  end
  table.sort(took)
  return took[math.floor((#took + 1) / 2)], #took
end


-- deposits = { for 2h, 8h, 24h }, net = what the sale brings after the cut,
-- units = how many have to sell before all of yours are gone (the cheaper ones first).
-- returns the best choice (1 to 3), why, and { chance, lost } for each time
function ns.BestTime(key, commodity, neutral, deposits, net, units)
  neutral = neutral or false
  local known, market = ns.HoursToSell(key, neutral), ns.Market(key, neutral)
  local speed = market and market.perHour and units / market.perHour
  local hours = math.max(0.1, speed or known or (commodity and GUESS_STACK or GUESS_OTHER))
  local share, times, best = Share(key, neutral), {}, 1
  for i, h in ipairs(TIMES) do
    local p = share * (1 - math.exp(-h / hours))
    local sold, all = ns.SoldWithin(key, h, neutral)
    if all >= 4 then p = (sold + 2 * p) / (all + 2) end
    times[i] = { chance = p, lost = deposits[i] * (1 - p) / p }
    if times[i].lost < times[best].lost then best = i end
  end
  -- relisting takes your time too: go longer when it costs next to nothing
  local cheapest = best
  for i = best + 1, 3 do
    if times[i].lost - times[cheapest].lost <= net * 0.01 then best = i end
  end
  local why
  if best ~= cheapest then why = "Small deposit, saves relisting."
  elseif known and not speed then why = known < 1.5 and "Yours sell in about an hour."
    or ("Yours sell in about %d hours."):format(math.floor(known + 0.5))
  elseif speed and market.sold == 0 then why = "None sold lately."
  elseif speed then
    why = ("About %s sell per day."):format(Units(market.perDay))
    if speed > 24 and units > 1 then why = why .. " Consider listing fewer." end
  else why = "A guess, none sold yet." end
  return best, why, times
end

-- prices seen at each kind of auction house, from the searches when you sell
-- bait = the price of what we took for bait, next = the listing after it
function ns.SawPrice(key, neutral, price, bait, next, rows)
  if neutral == nil then return end
  local seen = ns.db.houses[key] or {}
  ns.db.houses[key] = seen
  seen[neutral and "neutral" or "faction"] = { price = price, t = time(), bait = bait, next = next, rows = rows }
end

-- what qty of an item should bring at one kind of house by Blizzard's data: the
-- sale after the cut, minus the likely lost deposits. nil without a price there
local function Expected(key, neutral, qty, vendor)
  local market = ns.Market(key, neutral)
  if not market or not market.price then return nil end
  local deposits = {}
  for i, h in ipairs(TIMES) do deposits[i] = math.max(1, vendor * qty * h * 0.025 * (neutral and 5 or 1)) end
  local net = market.price * qty * (1 - ns.Cut(neutral))
  local best, _, times = ns.BestTime(key, false, neutral, deposits, net, qty)
  return net - times[best].lost, market
end

-- going all the way to the neutral house has to be worth it: only stuff that really
-- sells there, for at least 10% and a gold more
local function WorthTheTrip(there, here) return there >= here * 1.1 and there - here >= 10000 end

-- for the tooltips, wherever you are. returns a sentence, or nil
function ns.BetterAtNeutral(key, qty, vendor)
  local here = Expected(key, false, qty, vendor)
  local there, market = Expected(key, true, qty, vendor)
  if here and there and market.hours >= 24 and market.perDay >= 1 and WorthTheTrip(there, here) then
    return ("Neutral auction house: about %s more, %s sell per day."):format(ns.Coins(there - here), Units(market.perDay))
  end
end

-- at an auction house: would the other kind pay more? score = net minus the likely
-- lost deposit here; lost is that deposit alone. returns a sentence, or nil
function ns.OtherHouse(key, qty, neutral, score, lost, vendor)
  if neutral == nil then return nil end
  local there, market = Expected(key, not neutral, qty, vendor)
  local proven = there and market.hours >= 24 and market.perDay >= 1
  if not there then
    -- no data: use the last price we saw there ourselves
    local seen = ns.db.houses[key]
    seen = seen and seen[neutral and "faction" or "neutral"]
    if not seen or seen.t < time() - 3 * 86400 then return nil end
    there = seen.price * qty * (1 - ns.Cut(not neutral)) - (neutral and lost / 5 or lost * 5)
    proven = ns.HoursToSell(key, true)
  end
  local gain = ns.Coins(there - score)
  if neutral then
    if there >= score then return ("About %s more at your faction's auction house."):format(gain) end
  elseif proven and WorthTheTrip(there, score) then
    return ("About %s more at the neutral auction house, but slower."):format(gain)
  end
end

-- tooltip lines about both houses: { { "Your faction's house", "5s each, 40 sold per day" }, ... }
function ns.MarketLines(key)
  local lines = {}
  for _, neutral in ipairs({ false, true }) do
    local m = ns.Market(key, neutral)
    if m then
      lines[#lines + 1] = { neutral and "Neutral auction house" or "Faction auction house",
        (m.price and ns.Coins(m.price) .. " each" or "none listed") .. ", " .. (m.perDay and Units(m.perDay) .. " sold per day" or "still counting sales") }
    end
  end
  return lines
end
