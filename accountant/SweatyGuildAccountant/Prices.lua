-- what things are worth. prices come from whatever is there: Auctionator, TSM (only the API they document), Blizzard's
-- own auction data if you run the helper, and your own searches. want another source? this is the only file to touch
local _, ns = ...
local CALLER = "SweatyGuildAccountant"
local HOUR, DAY = 3600, 86400

ns.TIMES = { 2, 8, 24 } -- the hours you can list for

function ns.Cut(neutral) return neutral and 0.15 or 0.05 end

-- Blizzard's data for your faction's auction house or the neutral one, and when Blizzard made it. nil if there's none
local function Feed(neutral)
  local feed, field = SweatyGuildAccountantFeed, neutral and "neutral" or "faction"
  if not feed then return nil end
  if feed.houses then
    local house = feed.houses[ns.HouseNumber(field) or 0]
    return house, house and house.t
  end
  -- an older helper only gets the two houses that are in the keys
  local keys = SweatyGuildAccountantKeys
  if keys and keys[field] and keys[field] == ns.HouseNumber(field) then return feed[field], feed.t end
end
function ns.MarketTime() return (select(2, Feed())) end

-- ok this one is a hack. the game only reads an addon's files when that addon loads, and it only loads
-- once. so the helper makes three extra addons with the same data, each good for one refresh without a /reload
local SPARES, KEEP_FOR_CLICKS = 3, 1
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

-- returns true if there was newer data, or nil and why not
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

function ns.GetNewData()
  if not ns.CanLoadData() then ReloadUI() return end
  local newer, why = LoadData()
  ns.Print(newer and "Auction data updated, %d minutes old." or why, (time() - (ns.MarketTime() or 0)) / 60)
end

ns.On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(kind)
  if kind ~= Enum.PlayerInteractionType.Auctioneer then return end
  local old = (ns.MarketTime() or time()) < time() - 1.5 * HOUR
  if old and lastLook < time() - HOUR and #Spares() > KEEP_FOR_CLICKS then LoadData() end
end)

-- the Blizzard API keys are saved by the SweatyGuildAccountant_Data addon, so sharing your ledger can't
-- leak them. never print or export them
function ns.HasHelper() return C_AddOns.IsAddOnLoaded("SweatyGuildAccountant_Data") end

function ns.MaskedKey(field)
  local key = SweatyGuildAccountantKeys and SweatyGuildAccountantKeys[field]
  if not key then return "" end
  if #key < 8 then return ("*"):rep(#key) end
  return key:sub(1, 1) .. ("*"):rep(#key - 3) .. key:sub(-2)
end

-- fields: clientId, secret and region. ns.TellHelper adds the auction house numbers
function ns.SetKey(field, value)
  if value and not tostring(value):match("^%w+$") then return false end
  SweatyGuildAccountantKeys = SweatyGuildAccountantKeys or {}
  SweatyGuildAccountantKeys[field] = value
  return true
end

-- the auction house numbers, the same in every region: Alliance, Horde, neutral
ns.REALM_TYPES = { "Normal", "PvP", "RP", "RP PvP", "Hardcore" }
local HOUSES = {
  Normal = { 111, 114, 117 }, PvP = { 110, 113, 116 }, RP = { 119, 120, 121 },
  ["RP PvP"] = { 123, 124, 125 }, Hardcore = { 112, 115, 118 },
}

-- the game hides the realm, but not which rules it plays by
function ns.RealmType()
  local rules, Active = Enum.GameRule or {}, C_GameRules and C_GameRules.IsGameRuleActive
  if not Active or not rules.PvPRuleset or not rules.RPRuleset then return nil end
  if rules.HardcoreRuleset and Active(rules.HardcoreRuleset) then return "Hardcore" end
  local pvp, rp = Active(rules.PvPRuleset), Active(rules.RPRuleset)
  if rp then return pvp and "RP PvP" or "RP" end
  return pvp and "PvP" or "Normal"
end

-- the helper can't ask the game, so write down every auction house your characters use
function ns.TellHelper()
  if not ns.HasHelper() then return end
  local list, known = {}, {}
  for _, who in pairs(ns.db.chars) do
    for _, field in ipairs({ "faction", "neutral" }) do
      local number = who.houses and who.houses[field]
      if number and not known[number] then known[number], list[#list + 1] = true, number end
    end
  end
  table.sort(list)
  ns.SetKey("region", ns.Region())
  SweatyGuildAccountantKeys.houses = table.concat(list, " ")
end

-- character.houses = { faction, neutral, byHand = you said so }. goes by the game if you don't say which type. returns
-- it, or nil if the game won't tell
function ns.FindHouses(realmType)
  local numbers = HOUSES[realmType or ns.RealmType()]
  if not numbers then return nil end
  ns.Character().houses = { byHand = realmType and true, neutral = numbers[3],
    faction = numbers[UnitFactionGroup("player") == "Alliance" and 1 or 2] }
  ns.TellHelper()
  return realmType or ns.RealmType()
end

function ns.SetHouse(field, number)
  local who = ns.Character()
  who.houses = who.houses or {}
  who.houses[field], who.houses.byHand = number, true
  ns.TellHelper()
end

-- 124 -> "Horde, RP PvP" and "RP PvP"
function ns.HouseName(number)
  for realmType, numbers in pairs(HOUSES) do
    for i, n in ipairs(numbers) do
      if n == number then return ({ "Alliance", "Horde", "Neutral" })[i] .. ", " .. realmType, realmType end
    end
  end
end

-- your character's auction houses, or another one's. field = "faction" or "neutral"
function ns.HouseNumber(field, char)
  local who = char and ns.db.chars[char] or ns.Character()
  if not char and not who.houses then ns.FindHouses() end
  return who.houses and who.houses[field]
end
local function SameHouse(char) return ns.HouseNumber("faction") == ns.HouseNumber("faction", char) end

-- what you've seen at your auction house. a character with another one has its own
--   prices   = one price per item per day, for the usual price
--   houses   = last price seen at the faction and the neutral auction house
--   outcomes = how long each listing took to sell, or that it didn't
--   chances  = { t, chance, sold } of each finished auction, to see how good our guesses were
function ns.MyMarket()
  local number, who = ns.HouseNumber("faction") or 0, ns.Character()
  if not ns.db.markets[number] then
    -- character.market is from before version 7
    ns.db.markets[number], who.market = who.market or { prices = {}, houses = {}, outcomes = {}, chances = {} }, nil
  end
  return ns.db.markets[number]
end

-- an addon can't look up where it's installed, so this is the default
local ADDONS = "C:\\Program Files (x86)\\World of Warcraft\\_forever_\\Interface\\AddOns"
-- quoted, or Win+R trips over the spaces
function ns.ToolPath(file) return ('"%s\\SweatyGuildAccountant_Data\\Tools\\%s"'):format(ADDONS, file) end

ns.REGIONS = { "us", "kr", "eu", "tw" } -- in the order GetCurrentRegion() counts them
function ns.Region()
  return SweatyGuildAccountantKeys and SweatyGuildAccountantKeys.region or ns.REGIONS[GetCurrentRegion()] or "us"
end

ns.On("PLAYER_LOGIN", function()
  local houses = ns.Character().houses
  if not (houses and houses.byHand) then ns.FindHouses() end
  ns.TellHelper()
end)

local MIN_WATCHED = 6 -- hours, before the sales mean anything

-- Blizzard's data on an item: { t, price (nil if none is listed), listed, sold, hours, perHour, perDay }
function ns.Market(key, neutral)
  local feed, t = Feed(neutral)
  if not feed or not key or t < time() - DAY then return nil end
  -- the data has an item's bonuses in order, links may not
  local id, bonuses = key:match("^([^%+]+)%+(.+)$")
  if id then
    local list = {}
    for bonus in bonuses:gmatch("%d+") do list[#list + 1] = tonumber(bonus) end
    table.sort(list)
    key = id .. "+" .. table.concat(list, "+")
  end
  local row = feed[key]
  if not row then return nil end
  local price, listed, sold, minutes = row:match("^(%d+),(%d+),(%d+),(%d+)$")
  price, sold, minutes = tonumber(price), tonumber(sold), tonumber(minutes)
  local market = { t = t, price = price > 0 and price or nil, listed = tonumber(listed), sold = sold,
    hours = minutes / 60 }
  if market.hours >= MIN_WATCHED then
    market.perHour = math.max(sold, 0.5) / market.hours -- nothing sold yet doesn't mean never
    market.perDay = sold / market.hours * 24
  end
  return market
end

local function SellsDaily(market) return market.hours >= 24 and market.perDay >= 1 end

function ns.Age(days)
  if not days then return "last scan" end
  return days <= 0 and "today" or days == 1 and "yesterday" or days .. " days ago"
end

-- which addon's prices go first, see settings.prices in Core.lua
local function AddonsOff() return ns.db.settings.prices == "none" end

function ns.HasAuctionator() return Auctionator ~= nil and Auctionator.API ~= nil and Auctionator.API.v1 ~= nil end
function ns.HasTSM() return TSM_API ~= nil end

-- the lowest price in Auctionator's last scan, and how many days old that is
local function ScanPrice(link)
  if AddonsOff() or not ns.HasAuctionator() then return nil end
  local price = Auctionator.API.v1.GetAuctionPriceByItemLink(CALLER, link)
  if price and price > 0 then return price, Auctionator.API.v1.GetAuctionAgeByItemLink(CALLER, link) end
end
function ns.LastScan(link) return ScanPrice(link) or 0 end

-- one of TSM's numbers for your faction's auction house or your region. it reads them when you log in, and doesn't say
-- how old they are
local function TSM(source, key)
  -- no key: the bank's log can have a line without an item
  if AddonsOff() or not ns.HasTSM() or not key then return nil end
  return (TSM_API.GetCustomPriceValue(source, "i:" .. key:match("^%d+")))
end
function ns.LastTSM(key) return ns.HasTSM() and (TSM("DBMinBuyout", key) or 0) or nil end

local function LastSeen(key, neutral)
  local seen = ns.MyMarket().houses[key]
  return seen and seen[neutral and "neutral" or "faction"]
end

local MAX_DAYS, MIN_DAYS = 14, 3
local function Today() return math.floor(time() / DAY) end

-- how fast it sells: { perHour, perDay, sold, from }. Blizzard's data counts the sales at your auction house. TSM has
-- the average of all of them in your region, without telling random bonuses apart
local function Speed(key, neutral)
  local market = ns.Market(key, neutral)
  if market and market.perHour then
    return { perHour = market.perHour, perDay = market.perDay, sold = market.sold,
      from = ("%d hours of sales data"):format(market.hours) }
  end
  local perDay = not neutral and key:find("^%d+$") and TSM("DBRegionSoldPerDay", key)
  if perDay then return { perHour = perDay / 24, perDay = perDay, from = "TSM's average for your region" } end
end

-- how many units are listed, at any price. 0 if we don't know
local function Listed(key, neutral)
  local market = ns.Market(key, neutral)
  return market and market.listed or not neutral and TSM("DBNumAuctions", key) or 0
end

-- what a vendor asks for one, if vendors never run out of it. Auctionator remembers that from the ones you've been to
function ns.VendorAsks(key)
  local Asks = key and ns.HasAuctionator() and Auctionator.API.v1.GetVendorPriceByItemID
  local price = Asks and Asks(CALLER, tonumber(key:match("^%d+")))
  return price and math.ceil(price) -- arrows are less than a copper
end

-- nobody has to pay a huge markup on what vendors always have, so that's bait too. returns the price if it is
function ns.VendorBait(key, price)
  local asks = price and ns.db.settings.ignoreBait and ns.VendorAsks(key)
  return asks and price > asks * ns.db.settings.limits.high and price or nil
end

local function NewestLook(link, neutral)
  local key, first = ns.ItemKey(link), ns.db.settings.prices
  local seen, market = LastSeen(key, neutral), ns.Market(key, neutral or false)
  if seen and not seen.price then seen = nil end
  if seen and seen.t > time() - HOUR then return seen.price, 0, "your last search" end
  local scan, age, tsm
  if not neutral then -- addons only know your faction's
    scan, age = ScanPrice(link)
    tsm = TSM("DBMinBuyout", key)
  end
  if tsm and first == "tsm" then return tsm, nil, "TSM" end
  if scan and (age == 0 or first == "auctionator") then return scan, age, "Auctionator" end
  if market and market.price then return market.price, 0, "Blizzard's hourly data" end
  if tsm then return tsm, nil, "TSM" end
  local days = seen and Today() - math.floor(seen.t / DAY)
  if days and days < (scan and (age or MAX_DAYS) or MAX_DAYS) then return seen.price, days, "your last search" end
  return scan, age, scan and "Auctionator"
end

-- the best price we have without asking the auction house: the newest one, unless you want an addon to go first.
-- returns the price, how many days old it is (nil if we can't know), where it's from, and the bait if it was that
function ns.PriceNow(link, neutral)
  local price, age, from = NewestLook(link, neutral)
  local bait = ns.VendorBait(ns.ItemKey(link), price)
  return not bait and price or nil, age, from, bait
end

-- "Auctionator, yesterday"
function ns.PriceFrom(from, age)
  if from == "Auctionator" or age and age > 0 then return from .. ", " .. ns.Age(age) end
  return from
end

-- the usual price is the median of the last 14 days. Auctionator doesn't share its history, so we keep our
-- own, and it starts out empty. each day counts with its lowest price, or one evening of somebody buying
-- out the cheap ones would look normal
local function Record(link)
  local price, age = ns.PriceNow(link)
  if not price or age ~= 0 then return end
  local key, today, prices = ns.ItemKey(link), Today(), ns.MyMarket().prices
  local entry = prices[key] or { link = link, days = {} }
  prices[key] = entry
  entry.days[today] = math.min(price, entry.days[today] or price)
  for day in pairs(entry.days) do if day <= today - MAX_DAYS then entry.days[day] = nil end end
end

-- TSM has the average of two weeks and of two months. those count more than just the cheapest ones, so they're higher
-- than ours. the lower of the two comes closest
local function UsualTSM(key)
  local weeks, months = TSM("DBMarket", key), TSM("DBHistorical", key)
  return weeks and months and math.min(weeks, months) or weeks or months
end

-- returns the price and how many days it's based on. until we have enough days it's TSM's
function ns.PriceUsual(link)
  Record(link)
  local key = ns.ItemKey(link)
  local entry = ns.MyMarket().prices[key]
  local prices, today = {}, Today()
  for day, price in pairs(entry and entry.days or {}) do
    if day > today - MAX_DAYS and not ns.VendorBait(key, price) then prices[#prices + 1] = price end
  end
  local tsm = (#prices < MIN_DAYS or ns.db.settings.prices == "tsm") and UsualTSM(key)
  if tsm and not ns.VendorBait(key, tsm) then return tsm, MAX_DAYS end
  if #prices == 0 then return nil, 0 end
  table.sort(prices)
  local mid = math.floor((#prices + 1) / 2)
  if #prices % 2 == 0 then return math.floor((prices[mid] + prices[mid + 1]) / 2), #prices end
  return prices[mid], #prices
end

function ns.NormalPrice(link)
  local normal, days = ns.PriceUsual(link)
  if days >= MIN_DAYS then return normal end
  local key = ns.ItemKey(link)
  local market = ns.Market(key, false)
  return normal and market and market.price and math.min(normal, market.price) or ns.VendorAsks(key)
end

-- what one realistically brings, why, and the most it goes for. nobody pays more than the cheapest one that's up, and
-- not much more than it usually goes for either. the usual price can be from a cheap week, so TSM's average of real
-- sales counts too
local function Realistic(key, now, from, usual)
  local sales = key and key:find("^%d+$") and TSM("DBRegionSaleAvg", key)
  if not sales or ns.VendorBait(key, sales) then sales = nil end
  local goes, says = usual, "usually goes for this"
  if (sales or 0) > (usual or 0) then goes, says = sales, "sells for this on average (TSM)" end
  if not now then return usual or sales, "What it usually goes for.", goes end
  if not goes or now <= goes then return now, ("The cheapest one that's up (%s)."):format(from), goes end
  return goes, ("The cheapest one is up for %s, but it %s."):format(ns.Coins(now), says), goes
end

-- all of it per unit. real is what counts everywhere, and goes is the most it can be. usual needs a few days of
-- history, normal is only good for a warning. bait = see ns.VendorBait
function ns.Worth(link)
  local key = ns.ItemKey(link)
  local now, age, from, bait = ns.PriceNow(link)
  local asks = ns.VendorAsks(key)
  from = from and ns.PriceFrom(from, age)
  if ns.VendorOnly(link) then
    return { vendorOnly = true, bait = bait, from = from, normal = asks, days = 0, vendor = ns.VendorPrice(link) }
  end
  local normal, days = ns.PriceUsual(link)
  local usual, real, why, goes = days >= MIN_DAYS and normal or nil, nil, nil, nil
  if not bait then real, why, goes = Realistic(key, now, from, usual) end
  return {
    now = now, bait = bait, from = from, usual = usual, normal = normal or asks, days = days,
    real = real, why = why, goes = goes, afterCut = real and math.floor(real * (1 - ns.Cut())),
    vendor = ns.VendorPrice(link),
  }
end

-- what it costs to fill waylaid crates and writs, from the WaylaidCost addon if you have it. an empty one that's cheap
-- to fill is worth more. this uses its insides, it has no API, so when they change we do without
local LIFT = 4 -- the most it moves one up or down in the stack rank, as much as a point of use
local fills, filledAt

local function CheapestFill(cost, source, order)
  local fill = {}
  for _, goods in ipairs(order.bundles) do
    local qty, name = goods[1], goods[2]
    local price = cost.Quote(source.books[name], qty, source.scannedAt, source.incomplete).cost
    if price and price < (fill.cost or math.huge) then fill.cost, fill.qty, fill.name = price, qty, name end
  end
  return fill
end

local function ReadFills()
  local cost, found = WaylaidCostEngine, {}
  for kind, orders in pairs({ waylaid = WaylaidCostCrates, writs = WaylaidCostWrits }) do
    local scan, rates = cost.GetSnapshot(kind), {}
    local source = cost.ResolveAuctionatorPrices(scan, orders) or scan or { books = {} }
    for _, order in ipairs(orders) do
      local fill = CheapestFill(cost, source, order)
      -- a big one costs more but also pays more, in favor or reputation
      local pays = kind == "writs" and cost.Reputation(order) or cost.FavorReward(order, order.quality, cost.db)
      if fill.cost and pays then
        fill.rate = fill.cost / pays
        rates[#rates + 1] = fill.rate
      end
      found[order.itemID] = fill
    end
    table.sort(rates)
    local middle = rates[math.ceil(#rates / 2)]
    for _, order in ipairs(orders) do
      local fill = found[order.itemID]
      if not middle or fill.cost and not fill.rate then
        found[order.itemID] = nil
      else
        local lift = fill.rate and middle / fill.rate or 0
        fill.lift = math.max(1 / LIFT, math.min(LIFT, lift))
      end
    end
  end
  return found
end

-- the cheapest way to fill it: { cost, qty, name, lift = over 1 when it's cheap for what it pays }. no cost when
-- nobody sells what goes in it
function ns.Fill(link)
  if not fills or time() >= filledAt + 60 then
    local ok, found = pcall(ReadFills)
    fills, filledAt = ok and found or {}, time()
  end
  return fills[ns.ItemID(link)]
end

-- Auctionator only says how many days old a price is, and TSM not even that. so we keep the one from when you listed
-- something, and note the time when they have another one later
local function Note(a, field, price, t)
  if a[field] and price > 0 and price ~= a[field] then a[field .. "At"] = t end
  if price > 0 or not a[field] then a[field] = price end
end
function ns.NoteScans()
  for _, a in ipairs(ns.db.auctions) do
    local here = SameHouse(a.char)
    Note(a, "scan", here and ns.LastScan(a.link) or 0, time())
    -- it gets a new copy about once an hour, so what's new to us can be that old
    if here and ns.HasTSM() then Note(a, "tsm", ns.LastTSM(a.key), time() - HOUR) end
  end
end

-- TSM has new prices right after you log in
ns.On("PLAYER_LOGIN", function()
  if not ns.HasTSM() then return end
  C_Timer.After(10, function()
    ns.NoteScans()
    ns.WarnUndercut()
    ns.Changed()
  end)
end)

-- a scan also updates the history of everything we've shown before, even if you never visit the bank
ns.On("PLAYER_LOGIN", function()
  if not ns.HasAuctionator() then return end
  local waiting
  Auctionator.API.v1.RegisterForDBUpdate(CALLER, function()
    if waiting then return end
    waiting = true
    C_Timer.After(2, function()
      waiting, fills = false, nil
      for _, entry in pairs(ns.MyMarket().prices) do Record(entry.link) end
      ns.NoteScans()
      ns.WarnUndercut()
      ns.Changed()
    end)
  end)
end)

-- how much would the guild miss an item? 1 is not at all, 5 is keep it. dumb rules, on purpose
local C, ENCHANTING = Enum.ItemClass, 8 -- the kind of recipe
-- the heaviest armor each class ends up wearing: 1 cloth, 2 leather, 3 mail, 4 plate
local ARMOR = {
  MAGE = 1, PRIEST = 1, WARLOCK = 1, ROGUE = 2, DRUID = 2,
  HUNTER = 3, SHAMAN = 3, WARRIOR = 4, PALADIN = 4,
}

local function BestArmor(class, level)
  local best = ARMOR[class] or 4
  if level < 40 and best >= 3 then best = best - 1 end -- mail and plate come at 40
  return best
end

local roster
ns.On("GUILD_ROSTER_UPDATE", function() roster = nil end)

local function Roster()
  if roster then return roster end
  roster = {}
  for i = 1, GetNumGuildMembers() or 0 do
    local _, _, _, level, _, _, _, _, _, _, class = GetGuildRosterInfo(i)
    if level and class then roster[#roster + 1] = { level = level, class = class } end
  end
  return roster
end

local function CountUsers(minLevel, armorType)
  local topGear = minLevel >= (GetMaxLevelForPlayerExpansion() or 60) - 5
  local n = 0
  for _, m in ipairs(Roster()) do
    local outgrown = m.level > minLevel + 5 and not topGear
    local canWear = not armorType or BestArmor(m.class, math.max(m.level, minLevel)) == armorType
    if m.level >= minLevel - 5 and not outgrown and canWear then n = n + 1 end
  end
  return n
end

-- what raiders use, and what goes into it. leaves out what's easy to get: vials, spices, cloth, leather, bars, stone.
-- only knows english, others go by level and rarity
local USEFUL = [[
Flask of the Titans: Black Lotus, Gromsblood, Stonescale Oil, Stonescale Eel
Flask of Supreme Power: Black Lotus, Dreamfoil, Mountain Silversage
Flask of Distilled Wisdom: Black Lotus, Dreamfoil, Icecap
Flask of Chromatic Resistance: Black Lotus, Icecap, Mountain Silversage
Flask of Natural Aggression: Death Lotus, Demonsage, Mountain Silversage
Flask of Natural Accuracy: Death Lotus, Demonsage, Golden Sansam
Flask of Natural Precision: Death Lotus, Marefoil, Dreamfoil
Flask of Natural Swiftness: Death Lotus, Marefoil, Icecap
Free Action Potion: Blackmouth Oil, Oily Blackmouth, Stranglekelp
Limited Invulnerability Potion: Ghost Mushroom, Blindweed
Greater Stoneshield Potion: Stonescale Oil, Stonescale Eel
Living Action Potion: Heart of the Wild, Icecap, Mountain Silversage
Major Rejuvenation Potion: Heart of the Wild, Golden Sansam, Dreamfoil
Major Mana Potion: Dreamfoil, Icecap
Major Healing Potion
Mighty Rage Potion: Gromsblood
Purification Potion: Icecap, Plaguebloom
Greater Fire Protection Potion: Elemental Fire, Dreamfoil
Greater Frost Protection Potion: Elemental Water, Dreamfoil
Greater Nature Protection Potion: Elemental Earth, Dreamfoil
Greater Holy Protection Potion: Elemental Air, Dreamfoil
Greater Arcane Protection Potion: Dream Dust, Dreamfoil
Greater Shadow Protection Potion: Shadow Oil, Fadeleaf, Grave Moss, Dreamfoil
Major Frenzy Potion: Plaguebloom, Blindweed
Major Spellblasting Potion: Dreamfoil, Mountain Silversage
Major Mender's Potion: Dreamfoil, Sungrass
Elixir of the Mongoose: Mountain Silversage, Plaguebloom
Elixir of the Grizzly: Gromsblood, Blindweed
Elixir of the Phalanx: Golden Sansam, Sungrass
Elixir of the Owl: Dreamfoil, Mountain Silversage
Elixir of the Whale: Dreamfoil, Gromsblood
Elixir of Sages: Dreamfoil, Golden Sansam
Elixir of Ferocity: Gromsblood, Ghost Mushroom
Elixir of Cunning: Dreamfoil, Gromsblood
Elixir of Brute Force: Gromsblood, Plaguebloom
Elixir of Greater Strength: Sungrass, Gromsblood
Elixir of Greater Agility: Sungrass, Goldthorn
Elixir of Greater Defense: Stonescale Oil, Stonescale Eel, Sungrass
Elixir of Greater Fortitude: Sungrass
Elixir of Shadow Power: Ghost Mushroom
Elixir of Nature Power: Golden Sansam, Sungrass
Elixir of Holy Power: Fire Oil, Firefin Snapper, Firebloom
Elixir of Frost Power: Wintersbite, Khadgar's Whisker
Greater Arcane Elixir: Dreamfoil, Mountain Silversage
Greater Mageblood Elixir: Blindweed, Arthas' Tears
Greater Cleric's Elixir: Arthas' Tears, Purple Lotus
Major Troll's Blood Elixir: Gromsblood, Plaguebloom
Gift of Arthas: Arthas' Tears, Blindweed
Distilled Firewater: Wintersbite, Gromsblood
Winterfall Firewater
Dark Rune
Demonic Rune
Juju Power: Winterfall E'ko
Juju Might: Frostmaul E'ko
R.O.I.D.S.: Snickerfang Jowl, Blasted Boar Lung, Scorpok Pincer
Ground Scorpok Assay: Scorpok Pincer, Vulture Gizzard, Blasted Boar Lung
Cerebral Cortex Compound: Basilisk Brain, Vulture Gizzard
Brilliant Wizard Oil: Large Brilliant Shard, Firebloom
Brilliant Mana Oil: Large Brilliant Shard, Purple Lotus
Wizard Oil: Illusion Dust, Firebloom
Lesser Mana Oil: Dream Dust, Purple Lotus
Elemental Sharpening Stone: Elemental Earth
Consecrated Sharpening Stone
Goblin Sapper Charge
Dirge's Kickin' Chimaerok Chops: Chimaerok Tenderloin
Smoked Desert Dumplings: Sandworm Meat
Grilled Squid: Raw Winter Squid
Mightfish Steak: Large Raw Mightfish
Baked Salmon: Raw Whitescale Salmon
Lobster Stew: Darkclaw Lobster
Nightfin Soup: Raw Nightfin Snapper
Sage's Tea: Mountain Silversage
Savory Turtle Stew
Steaming Stag Steak
Swiftstrike Steak
Bear Bruscitti
Bat Hachee
Soaring Pamplona
Dragonbreath Chili
Mithril Spurs
Sniper Scope
Mooncloth Bag
Prayer of Fortitude
raid enchants: Nexus Crystal, Greater Eternal Essence, Illusion Dust, Large Brilliant Shard, Righteous Orb
raid gear: Arcanite Bar, Arcane Crystal, Delicate Arcanite Converter, Devilsaur Leather, Mooncloth, Felcloth
raid gear: Malleable Essence of Nature, Living Essence, Essence of Fire, Essence of Water, Essence of Earth
raid gear: Essence of Air, Essence of Undeath
camp stations: Golem Heart, Maker's Spark, Essence of Anarchy, Bottled Screams, Undeath Engine, Lich's Index Finger
]]
local usedFor = {} -- [name] = what it's for, the most important first. empty for what raiders use as it is
for line in USEFUL:gmatch("[^\n]+") do
  local use, parts = line:match("^([^:]+):? ?(.*)$")
  usedFor[use] = usedFor[use] or {}
  for part in parts:gmatch("[^,]+") do
    part = part:match("^ ?(.+)$")
    usedFor[part] = usedFor[part] or {}
    table.insert(usedFor[part], use)
  end
end

-- why raiders want it, by name. a recipe is as useful as what it makes
local function Useful(name, class)
  if class == C.Recipe then return usedFor[name:match("^%a+: (.+)$")] and "Raiders use what it makes." end
  local uses = usedFor[name]
  if not uses then return nil end
  if #uses == 0 then return "Raiders use it." end
  if #uses == 1 then return ("For %s."):format(uses[1]) end
  return ("For %s and %d more."):format(uses[1], #uses - 1)
end

local function RaidLevel() return (GetMaxLevelForPlayerExpansion() or 60) - 10 end

local function IsRaidRecipe(quality, level, class, sub)
  return class == C.Recipe and (level or 0) >= RaidLevel() and (quality >= 3 or sub == ENCHANTING)
end

-- the scrolls that drop everywhere
local COMMON = { Agility = true, Intellect = true, Protection = true, Spirit = true, Stamina = true, Strength = true }

-- why it goes to a vendor whatever others ask for it, or nil
function ns.VendorOnly(link)
  local name, _, quality, level, _, _, _, _, _, _, _, class, sub = C_Item.GetItemInfo(link)
  if not quality or ns.VendorPrice(link) == 0 then return nil end
  if Useful(name, class) or ns.IsSpecial(link) or ns.Fill(link) then return nil end
  -- a lockbox counts as junk for the game, but it has something in it
  local junk = class == C.Miscellaneous and sub == 0 and quality < 3 and not name:find("ockbox")
  if junk or quality == 0 then return "Junk, for a vendor" end
  if quality > 2 or IsRaidRecipe(quality, level, class, sub) then return nil end
  if ns.VendorAsks(ns.ItemKey(link)) then return "Vendors sell it too" end
  if class == C.Consumable and COMMON[name:match("^Scroll of (%a+)")] then return "Common, for a vendor" end
end

local function FillText(fill)
  if not fill.cost then return "Hard to fill, nobody sells what goes in it." end
  local how = "Costs about the usual to fill"
  if fill.lift > 1.2 then how = "Cheap to fill, so it sells for more" end
  if fill.lift < 0.8 then how = "Expensive to fill, so it brings less" end
  return ("%s: %d %s, %s."):format(how, fill.qty, fill.name, ns.Coins(fill.cost))
end

local function IsMaterial(class, reagent)
  return class == C.Tradegoods or class == C.Reagent or class == C.Gem or reagent
end

-- 4 or 5 and why for what the guild needs, nil for the rest
local function Needed(link)
  local name, _, quality, level, minLevel, _, _, _, _, _, _, class, sub, _, _, _, reagent = C_Item.GetItemInfo(link)
  local forRaiders = (minLevel or 0) >= RaidLevel()
  local useful = Useful(name, class)
  if useful then return 5, useful end
  if ns.IsSpecial(link) then return 4, "Quest item, raid drop or key." end
  if ns.VendorOnly(link) or ns.Fill(link) then return nil end
  if class == C.Weapon or class == C.Armor then
    if forRaiders and quality >= 4 then return 5, "Epic gear for raiders." end
    if forRaiders and quality == 3 then return 4, "Rare gear at raid level." end
  elseif class == C.Consumable then
    if forRaiders then return 4, "Raid consumable." end
  elseif class == C.ItemEnhancement then
    if forRaiders or quality >= 3 then return 4, "Improves raid gear." end
  elseif class == C.Recipe then
    if IsRaidRecipe(quality, level, class, sub) then return 4, "Recipe for raid gear." end
  elseif IsMaterial(class, reagent) then
    if quality >= 3 and (level or 0) >= RaidLevel() then return 4, "Rare material for raid gear." end
  end
end

-- 1 to 3 and why, for the rest
local function Spare(link)
  local _, _, quality, _, minLevel, _, _, _, _, _, _, class, sub, _, _, _, reagent = C_Item.GetItemInfo(link)
  local fill = ns.Fill(link)
  if fill then return 2, FillText(fill) end
  if class == C.Weapon or class == C.Armor then
    local users = CountUsers(minLevel or 0, class == C.Armor and sub >= 1 and sub <= 4 and sub)
    local who = users == 0 and "Nobody" or users == 1 and "1 member" or users .. " members"
    return users == 0 and 1 or users <= 3 and 2 or 3,
      ("Not raid gear. %s near level %d could use it."):format(who, minLevel or 0)
  end
  if class == C.Consumable then return 2, "Not for raids." end
  if class == C.ItemEnhancement then return 2, "Low-level gear upgrade." end
  if class == C.Recipe then return quality >= 3 and 3 or 2, "Recipe, not for raids." end
  if IsMaterial(class, reagent) then return 2, "Crafting material, not for raids." end
  if class == C.Container then return 2, "Bag." end
  return 1, "No raid use."
end

-- returns the score, why, and true for what the guild needs
function ns.Rate(link, bankQty)
  local _, _, quality, _, _, _, _, stack, _, _, _, class = C_Item.GetItemInfo(link)
  if not quality then return nil, "Item is still loading." end
  local score, why = Needed(link)
  if score then return score, why, true end
  local vendorOnly = ns.VendorOnly(link)
  if vendorOnly then return 1, vendorOnly .. "." end
  if quality == 1 and (class == C.Weapon or class == C.Armor) then return 1, "Plain white gear." end
  score, why = Spare(link)
  if (stack or 1) > 1 and bankQty >= stack * 3 then
    score, why = math.max(1, score - 1), why .. (" The bank already has %d."):format(bankQty)
  end
  return score, why
end

-- what disenchanting gives by item level, up to the first number: a dust, an essence (both with the least and the most
-- of it) and a shard. the original game's table, players checked it in Forever
local GIVES = {
  { 15, 10940, 1, 2, 10938, 1, 2 },         -- strange dust, lesser magic
  { 20, 10940, 2, 3, 10939, 1, 2, 10978 },  -- strange dust, greater magic, small glimmering
  { 25, 10940, 4, 6, 10998, 1, 2, 10978 },  -- strange dust, lesser astral, small glimmering
  { 30, 11083, 1, 2, 11082, 1, 2, 11084 },  -- soul dust, greater astral, large glimmering
  { 35, 11083, 2, 5, 11134, 1, 2, 11138 },  -- soul dust, lesser mystic, small glowing
  { 40, 11137, 1, 2, 11135, 1, 2, 11139 },  -- vision dust, greater mystic, large glowing
  { 45, 11137, 2, 5, 11174, 1, 2, 11177 },  -- vision dust, lesser nether, small radiant
  { 50, 11176, 1, 2, 11175, 1, 2, 11178 },  -- dream dust, greater nether, large radiant
  { 55, 11176, 2, 5, 16202, 1, 2, 14343 },  -- dream dust, lesser eternal, small brilliant
  { 60, 16204, 1, 2, 16203, 1, 2, 14344 },  -- illusion dust, greater eternal, large brilliant
  { 99, 16204, 2, 5, 16203, 2, 3, 14344 },
}
local GREATER_MAGIC, NEXUS = 10939, 20725
-- crafted wands and such that the game won't disenchant. an addon can't ask it
local WHOLE = { [11287] = true, [11288] = true, [11289] = true, [11290] = true, [217287] = true, [247789] = true,
  [249144] = true, [249232] = true, [249234] = true, [249237] = true, [249385] = true }

-- { { item ID, chance, least, most }, ... }, or nil if you can't disenchant it or nobody knows what it gives
local function Gives(link)
  local _, _, quality, level, _, _, _, _, slot, _, _, class = C_Item.GetItemInfo(link)
  if class ~= C.Weapon and class ~= C.Armor or slot == "INVTYPE_BODY" or slot == "INVTYPE_TABARD" then return nil end
  if quality < 2 or quality > 4 or level < 5 or level > 99 or WHOLE[ns.ItemID(link)] then return nil end
  local row = 1
  while level > GIVES[row][1] do row = row + 1 end
  local _, dust, dustLeast, dustMost, essence, least, most, shard = unpack(GIVES[row])
  if quality == 4 then
    if level < 40 then return nil end
    if level > 55 then return { { NEXUS, 1, 1, 1 } } end
    return { { shard, 1, 2, 4 } }
  elseif quality == 3 then
    -- the low ones give something else in Forever
    return level > 20 and { { shard, 1, 1, 1 } } or nil
  end
  local weapon = class == C.Weapon
  if weapon and level > 20 and level <= 30 then essence = GREATER_MAGIC end -- not astral, that's new in Forever
  local rare = not shard and 0 or level > 20 and level <= 25 and 0.1 or weapon and level > 50 and 0.03 or 0.05
  local mostly = shard and 0.75 or 0.8 -- dust from armor, essence from weapons
  local other = 1 - mostly - rare
  local gives = { { dust, weapon and other or mostly, dustLeast, dustMost },
    { essence, weapon and mostly or other, least, most } }
  if shard then gives[3] = { shard, rare, 1, 1 } end
  return gives
end

-- what one brings as materials: { value = on average, after the cut, keep = the guild needs most of them }, and a list
-- of { link, chance, least, most, each }, the likely one first. nil when you can't, or when they're still loading
function ns.Materials(link)
  local gives = ns.db.settings.disenchant and Gives(link)
  if not gives then return nil end
  local mats, needed = { value = 0 }, 0
  for i, give in ipairs(gives) do
    local id, chance, least, most = unpack(give)
    local mat = select(2, C_Item.GetItemInfo(id))
    if not mat then return nil end
    local worth = ns.Worth(mat)
    local each = math.max(worth.afterCut or 0, worth.vendor)
    mats[i] = { link = mat, chance = chance, least = least, most = most, each = each }
    mats.value = mats.value + chance * (least + most) / 2 * each
    if Needed(mat) then needed = needed + chance end
  end
  table.sort(mats, function(a, b) return a.chance > b.chance end)
  mats.value, mats.keep = math.floor(mats.value), needed >= 0.5
  return mats
end

-- does it bring more as materials than whole? not when the auction house is only low right now
local function ForMaterials(item)
  local worth, mats = item.worth, item.mats
  if not mats or mats.value <= worth.vendor then return false end
  local price = not ns.VendorPaysMore(item.key) and math.max(worth.real or 0, worth.usual or 0) or 0
  return mats.value > price * (1 - ns.Cut())
end

-- does a vendor pay more? by the last look at the auction house, or by the price we have
local function ForVendor(key, worth)
  return worth.vendor > 0 and (worth.vendorOnly or ns.VendorPaysMore(key)
    or worth.afterCut and worth.vendor >= worth.afterCut)
end

-- what to do with an item: { key, worth, mats = see ns.Materials, raid = the guild needs it, less = see Judge in
-- UI.lua }
function ns.Advice(item)
  local worth = item.worth
  if item.raid then return "Reserve it" end
  if ForMaterials(item) then return item.mats.keep and "DE" or "DE + Sell" end
  if item.bound then return nil end -- could be a key or what you wear, so that's up to you
  if ForVendor(item.key, worth) then return "Vendor it!" end
  if not worth.real then return "No price" end
  if worth.now and worth.usual and worth.now < worth.usual * 0.7 then return "Wait" end
  if worth.vendor > 0 and (item.less or -100) >= -ns.db.settings.limits.vendor then return "Vendor...?" end
  return "Auction it"
end

-- bait is a few units listed cheap, so you match them and the seller buys yours. the market goes by the
-- first price with real quantity behind it, so skip what's below that. how much is in the settings
local ENOUGH = 10 -- units on sale to judge by without any history

-- below this, a few units can be bait. alone = there's no next price to compare with, or we don't know how many units
-- it is. then it takes at least half off
local function FarBelow(normal, alone)
  local off = ns.db.settings.limits.baitNormal
  return normal * (1 - (alone and math.max(50, off) or off) / 100)
end

-- rows = { { unit, qty, mine, own = how many of those are yours, nil if we can't tell } }. returns the listing to go by
-- (nil if it's all bait), the bait we skipped as { unit, qty } or "unsure" when there's too little to tell, and the
-- listing after it
function ns.RealPrice(link, rows)
  table.sort(rows, function(a, b) return a.unit < b.unit end)
  local cheapest, limits = rows[1], ns.db.settings.limits
  if not ns.db.settings.ignoreBait or not cheapest or cheapest.mine then return cheapest end
  local key, normal, fair, others, markups = ns.ItemKey(link), ns.NormalPrice(link), {}, 0, 0
  for _, r in ipairs(rows) do
    local theirs = r.qty - (r.own or r.mine and r.qty or 0)
    if ns.VendorBait(key, r.unit) then markups = markups + theirs
    else fair[#fair + 1], others = r, others + theirs end
  end
  if #fair == 0 then return nil, { unit = cheapest.unit, qty = markups } end
  rows = fair

  -- go up until there are more units than bait would have
  local far = normal and FarBelow(normal)
  local skipped, real = 0, nil
  for _, r in ipairs(rows) do
    local most = math.max(1, others * limits.baitShare / 100)
    if normal and r.unit < far then most = math.max(most, math.min(limits.baitUnits, others / 3)) end
    if r.mine or skipped + r.qty > most then real = r break end
    skipped = skipped + r.qty
  end
  if skipped == 0 or not normal and not real then return cheapest end

  local gap = 1 - limits.baitNext / 100
  local nearNormal = normal and cheapest.unit >= (real and normal * gap or FarBelow(normal, true))
  local nearNext = real and cheapest.unit > real.unit * gap
  if nearNormal or nearNext then return cheapest end
  if not normal and others < ENOUGH then return cheapest, "unsure", real end
  return real, { unit = cheapest.unit, qty = skipped }, real
end

-- what a search at the auction house showed. bait = the price of the bait, next = the one after it
function ns.SawPrice(key, neutral, price, bait, next, rows)
  if neutral == nil then return end
  local houses, house = ns.MyMarket().houses, neutral and "neutral" or "faction"
  houses[key] = houses[key] or {}
  houses[key][house] = { price = price, t = time(), bait = bait, next = next, rows = rows }
end

local function Units(n) return n < 10 and ("%.1f"):format(n) or ("%d"):format(n + 0.5) end

-- the lowest price by the newest look since you listed it, as { price, from, t, bait }
local function NewestPrice(auction, neutral, mine)
  local newest
  local function Saw(from, price, t, bait)
    if price and price > 0 and t and t > (newest and newest.t or auction.t) then
      bait = bait or ns.VendorBait(auction.key, price) and true
      newest = { price = price, from = from, t = t, bait = bait }
    end
  end
  -- these are a price without a quantity, so anything that low could be bait
  local low = ns.db.settings.ignoreBait and FarBelow(ns.NormalPrice(auction.link) or 0, true) or 0
  local market = ns.Market(auction.key, neutral)
  if market and market.price then Saw("Blizzard", market.price, market.t, market.price < low) end
  -- Auctionator and TSM don't tell random bonuses apart
  if not neutral and not AddonsOff() and not auction.key:find("+", 1, true) then
    if auction.scan then Saw("Auctionator", auction.scan, auction.scanAt, auction.scan < low) end
    if auction.tsm then Saw("TSM", auction.tsm, auction.tsmAt, auction.tsm < low) end
  end
  local seen = LastSeen(auction.key, neutral)
  if seen then
    -- a real listing below yours counts, whatever sits under it
    local onlyBait = seen.bait and seen.next and seen.next >= mine
    Saw("auction house", onlyBait and seen.bait or seen.price, seen.t, onlyBait or nil)
  end
  return newest
end

-- add units to a list of prices, cheapest first
function ns.AddTier(tiers, unit, qty, mine)
  local last = tiers[#tiers]
  if last and last.unit == unit and last.mine == mine then last.qty = last.qty + qty
  else tiers[#tiers + 1] = { unit = unit, qty = qty, mine = mine } end
end

local function OpenHere(key, neutral)
  local open = {}
  for _, a in ipairs(ns.db.auctions) do
    local up = not a.ended and a.ends > time()
    if up and a.key == key and (a.neutral or false) == neutral and SameHouse(a.char) then open[#open + 1] = a end
  end
  return open
end

-- how many units others have up for this price
function ns.OthersAt(unit, key, neutral, rows)
  local yours, alts, others = 0, 0, 0
  for _, a in ipairs(OpenHere(key, neutral)) do
    local left = a.unit == unit and ns.Remaining(a) - (a.soldSoon or 0) or 0
    if a.char == ns.Me() then yours = yours + left else alts = alts + left end
  end
  for _, r in ipairs(rows) do
    if r.unit == unit then others = others + r.qty - (r.own or r.mine and math.min(r.qty, yours) or 0) end
  end
  return math.max(0, others - alts)
end

-- at the same price the newest sells first. the game puts those in one row and doesn't say which came when, so we keep
-- count: what's there when you list is older than yours, what comes on top of that is newer
function ns.CountNewer(key, neutral, rows)
  for _, a in ipairs(OpenHere(key, neutral)) do
    local others = ns.OthersAt(a.unit, key, neutral, rows)
    a.older = math.min(a.older or others, others)
    a.newer = others > a.older and others - a.older or nil
  end
end

local function UndercutLevel(cheaper, percent)
  local limits = ns.db.settings.limits
  if cheaper.bait then return "bait" end
  if percent > limits.red then return "huge" end
  if percent <= limits.green and (cheaper.chance or 1) >= limits.likely / 100 then return "small" end
  return "real"
end

-- is somebody cheaper than this auction of yours? returns nil or { price, from, t, by = how far below yours,
-- ahead = units that are cheaper, tiers = how many of those at each price, odds, chance, level }.
-- level = "bait", "small" (you'll probably be fine), "real" or "huge".
-- the second result is the newest look at the price, cheaper or not. newer = units at your price that sell first
function ns.Undercut(auction)
  local neutral, mine = auction.neutral or false, auction.unit
  for _, a in ipairs(OpenHere(auction.key, neutral)) do mine = math.min(mine, a.unit) end
  local cheaper = NewestPrice(auction, neutral, mine)
  if not cheaper then return nil end
  cheaper.newer = auction.newer
  if cheaper.price >= mine then return nil, cheaper end
  cheaper.by, cheaper.ahead = mine - cheaper.price, 0
  if cheaper.from == "auction house" then
    cheaper.tiers = {}
    for _, row in ipairs(LastSeen(auction.key, neutral).rows or {}) do
      if row.unit < mine and not row.mine then
        ns.AddTier(cheaper.tiers, row.unit, row.qty)
        cheaper.ahead = cheaper.ahead + row.qty
      end
    end
  else
    cheaper.ahead = Listed(auction.key, neutral)
  end
  cheaper.odds = ns.SellChance(auction, cheaper.ahead + (cheaper.tiers and auction.newer or 0))
  cheaper.chance = cheaper.odds and cheaper.odds.chance
  cheaper.level = UndercutLevel(cheaper, cheaper.by / mine * 100)
  return cheaper, cheaper
end

-- median hours your listings of this item took to sell, and how many did
local function HoursToSell(key, neutral)
  local took = {}
  for _, o in ipairs(ns.MyMarket().outcomes) do
    if o.key == key and o.result == "Sold" and (o.neutral or false) == neutral then took[#took + 1] = o.took / HOUR end
  end
  table.sort(took)
  return took[math.floor((#took + 1) / 2)], #took
end

local MIN_SOLD = 3 -- of your own, when there's no sales data

-- will an auction sell in the time it has left, with this many units going first? returns nil when there's too
-- little to tell, or { chance (that all of it sells), some (that at least one does), ahead, perDay, from }
function ns.SellChance(a, ahead)
  local neutral, qty = a.neutral or false, ns.Remaining(a)
  if ns.VendorBait(a.key, a.unit) then return nil end -- the ones that sell are cheaper
  local left = math.max(0, a.ends - time()) / HOUR
  local speed = Speed(a.key, neutral)
  local odds = { ahead = ahead }
  if speed then
    odds.chance = 1 - math.exp(-left * speed.perHour / math.max(1, ahead + qty))
    odds.some = 1 - math.exp(-left * speed.perHour / (ahead + 1))
    odds.perDay, odds.from = Units(speed.perDay), speed.from
  else
    -- your own sales went at the lowest price, so they say nothing once you're undercut
    local hours, n = HoursToSell(a.key, neutral)
    if ahead > 0 or n < MIN_SOLD then return nil end
    odds.chance = 1 - math.exp(-left / math.max(0.1, hours))
    odds.from = ("your last %d sales"):format(n)
  end
  -- how it ends is compared with the first guess, before the correction below
  a.chance = a.chance or odds.chance
  -- did more or less sell than we thought? starts out as if 5 went as expected
  local sold, expected, chances = 5, 5, ns.MyMarket().chances
  for _, c in ipairs(chances) do sold, expected = sold + (c.sold and 1 or 0), expected + c.chance end
  local fix = sold / expected
  odds.chance = math.min(0.99, odds.chance * fix)
  odds.some = odds.some and math.max(odds.chance, math.min(0.99, odds.some * fix))
  if #chances > 0 then odds.from = ("%s and your last %d auctions"):format(odds.from, #chances) end
  return odds
end

-- what to ask when this is the price to beat
function ns.Beat(price)
  local settings = ns.db.settings
  local unit = price * (1 - settings.undercut / 100)
  if settings.undercutMost > 0 then unit = math.max(unit, price - settings.undercutMost) end
  return math.max(1, math.floor(unit))
end

-- the same, but not more than it goes for: the realistic price. that's for your faction's auction house, so at the
-- neutral one it's only the price to beat
function ns.PostPrice(link, price, neutral)
  local unit, goes = ns.Beat(price), not neutral and ns.Worth(link).goes
  return goes and goes < unit and goes or unit
end

-- the next one above yours, or your own price if we don't know
local function NextPrice(a)
  local seen = LastSeen(a.key, a.neutral)
  for _, row in ipairs(seen and seen.rows or {}) do
    if not row.mine and row.unit > a.unit then return row.unit end
  end
  return a.unit
end

-- should you cancel an auction, to list it again, vendor it or disenchant it? the deposit is gone when you cancel and
-- when it runs out, only a sale brings it back, so what counts is the chance that it still sells. best is nil when it's
-- fine. vendor = what a vendor pays, or the materials if they bring more: then apart is true
function ns.RelistAdvice(a, qty, cheaper, odds)
  local function Net(unit) return math.floor(unit * qty * (1 - ns.Cut(a.neutral))) end
  local price = cheaper and ns.PostPrice(a.link, cheaper.price, a.neutral) or a.newer and ns.Beat(a.unit)
    or NextPrice(a)
  local net, own, vendor, mats = Net(price), Net(a.unit), ns.VendorPrice(a.link) * qty, ns.Materials(a.link)
  local apart = mats and mats.value * qty > vendor
  if apart then vendor = mats.value * qty end
  local sale = own + a.deposit - a.refund
  local chance = odds and odds.chance or cheaper and 0 or 1
  local maySell = chance >= ns.db.settings.limits.maybe / 100 or a.ends - time() < 2 * HOUR
  local forVendor = vendor > 0 and vendor >= net - a.deposit
  local best
  if forVendor and vendor > sale then
    best = "vendor"
  elseif cheaper and cheaper.level == "bait" then
    best = "bait"
  elseif maySell or cheaper and cheaper.level == "small" then
    best = cheaper and "wait"
  elseif forVendor and (cheaper or vendor >= own) then
    best = "vendor"
  elseif cheaper or a.newer and (ns.SellChance(a, 0).chance - chance) * sale > a.deposit - a.refund then
    best = "relist" -- only matched? then going first again has to be worth the deposit
  end
  if best == "vendor" and apart then best = "disenchant" end
  return { price = price, net = net, sale = sale, vendor = vendor, apart = apart, best = best }
end

-- a sale refunds the deposit, so you only lose money on listings that don't sell. with a chance p to sell
-- that's (1 - p) / p deposits on the way to a sale, and the listing time where that's cheapest wins
local GUESS_SHARE = 0.7                -- how many listings sell at all, until we know
local GUESS_STACK, GUESS_OTHER = 4, 24 -- hours to sell, until we know

-- faction houses ask 2.5% of the vendor price per hour as a deposit, neutral ones five times that.
-- nil when it's too little to tell
function ns.IsNeutralDeposit(deposit, base, qty, hours)
  local faction = base * qty * hours * 0.025
  if faction < 2 or deposit <= 0 then return nil end
  return deposit > faction * 2.5
end

-- the share of your listings that sold: of this item, or of everything if that's too few
local function Share(key, neutral)
  local function Count(match)
    local sold, all = 0, 0
    for _, o in ipairs(ns.MyMarket().outcomes) do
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

-- deposits = one for each listing time, net = what the sale brings after the cut, units = how many have to sell
-- before yours are gone. returns the best time (1 to 3), why, and { chance, lost } for each
function ns.BestTime(key, commodity, neutral, deposits, net, units)
  neutral = neutral or false
  local known, sales = HoursToSell(key, neutral), Speed(key, neutral)
  local speed = sales and units / sales.perHour
  local hours = math.max(0.1, speed or known or (commodity and GUESS_STACK or GUESS_OTHER))
  local share, times, best = Share(key, neutral), {}, 1
  for i, h in ipairs(ns.TIMES) do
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
  local why = "A guess, none sold yet."
  if best ~= cheapest then
    why = "Small deposit, saves relisting."
  elseif speed and sales.sold == 0 then
    why = "None sold lately."
  elseif speed then
    why = ("About %s sell per day."):format(Units(sales.perDay))
    if speed > 24 and units > 1 then why = why .. " Consider listing fewer." end
  elseif known then
    why = known < 1.5 and "Yours sell in about an hour." or ("Yours sell in about %d hours."):format(known + 0.5)
  end
  return best, why, times
end

-- listing qty of it for the best time: what a sale brings, the deposit, and { chance, lost } like above. base = see
-- ns.BasePrice
local function Listing(key, commodity, neutral, price, qty, base)
  local deposits = {}
  for i, h in ipairs(ns.TIMES) do deposits[i] = math.max(1, base * qty * h * 0.025 * (neutral and 5 or 1)) end
  local net = price * qty * (1 - ns.Cut(neutral))
  local best, _, times = ns.BestTime(key, commodity, neutral, deposits, net, qty)
  return net, deposits[best], times[best]
end

-- what qty of it should bring at one kind of house by Blizzard's data, minus the likely lost deposits
local function Expected(key, neutral, qty, base)
  local market = ns.Market(key, neutral)
  if not market or not market.price or ns.VendorBait(key, market.price) then return nil end
  local net, _, odds = Listing(key, false, neutral, market.price, qty, base)
  return net - odds.lost, market
end

-- what all of it likely brings: you list it once, and a vendor gets it if it doesn't sell. so of two things with the
-- same price, the one a vendor pays more for wins. nil when it's not for sale. the second result is the chance that
-- it sells, if there are sales to tell
local function Likely(item)
  local worth, qty = item.worth, item.qty
  if item.protected or not item.score or item.raid or not item.advice or item.advice == "DE" then return nil end
  if item.advice == "DE + Sell" then return item.mats.value * qty end
  local vendor = worth.vendor * qty
  if item.advice ~= "Vendor it!" and (worth.afterCut or 0) > worth.vendor then
    local net, deposit, odds = Listing(item.key, ns.Stackable(item.link), false, worth.real, qty,
      ns.BasePrice(item.link))
    local likely = odds.chance * net + (1 - odds.chance) * (vendor - deposit)
    local known = Speed(item.key, false) or HoursToSell(item.key, false)
    if likely > vendor then return likely, known and odds.chance end
  end
  return vendor > 0 and vendor or nil
end

-- the stack rank of what to sell. what belongs at a vendor comes first, that's quick and sure money. then what the
-- guild won't miss and what likely brings the most: each point of use counts four times as much, and a price that's low
-- right now moves it down as much as it's low. crates and writs go up when they're cheap to fill. fills in item.likely,
-- item.chance and item.rank
local USE = 4
function ns.Rank(items)
  local ranked, points = {}, {}
  for _, item in ipairs(items) do
    item.likely, item.chance = Likely(item)
    if item.likely then
      local low = item.advice == "Wait" and item.worth.now / item.worth.usual or 1
      local fill = ns.Fill(item.link)
      points[item] = item.advice == "Vendor it!" and item.likely
        or item.likely / USE ^ item.score * low * (fill and fill.lift or 1)
      ranked[#ranked + 1] = item
    end
  end
  table.sort(ranked, function(a, b)
    if (a.advice == "Vendor it!") ~= (b.advice == "Vendor it!") then return a.advice == "Vendor it!" end
    if points[a] ~= points[b] then return points[a] > points[b] end
    return a.key < b.key
  end)
  for i, item in ipairs(ranked) do item.rank = i end
end

-- the neutral house is far away, so it has to pay at least 10% and a gold more
local function WorthTheTrip(there, here) return there >= here * 1.1 and there - here >= 10000 end

-- for the tooltips, wherever you are
function ns.BetterAtNeutral(key, qty, base)
  local here = Expected(key, false, qty, base)
  local there, market = Expected(key, true, qty, base)
  if here and there and SellsDaily(market) and WorthTheTrip(there, here) then
    return ("Neutral auction house: about %s more, %s sell per day."):format(
      ns.Coins(there - here), Units(market.perDay))
  end
end

-- at an auction house: would the other kind pay more? here = what it brings here, without lost, the
-- likely lost deposit
function ns.OtherHouse(key, qty, neutral, here, lost, base)
  if neutral == nil then return nil end
  local there, market = Expected(key, not neutral, qty, base)
  local proven = there and SellsDaily(market)
  if not there then
    local seen = LastSeen(key, not neutral)
    if not seen or seen.t < time() - 3 * DAY or ns.VendorBait(key, seen.price) then return nil end
    there = seen.price * qty * (1 - ns.Cut(not neutral)) - (neutral and lost / 5 or lost * 5)
    proven = HoursToSell(key, true)
  end
  local gain = ns.Coins(there - here)
  if neutral then
    if there >= here then return ("About %s more at your faction's auction house."):format(gain) end
  elseif proven and WorthTheTrip(there, here) then
    return ("About %s more at the neutral auction house, but slower."):format(gain)
  end
end

-- tooltip lines: { { "Faction auction house", "5s each, 40 sold per day" }, ... }
function ns.MarketLines(key)
  local lines = {}
  for i, name in ipairs({ "Faction auction house", "Neutral auction house" }) do
    local m = ns.Market(key, i == 2)
    if m then
      local price = m.price and ns.Coins(m.price) .. " each" or "none listed"
      local sales = m.perDay and Units(m.perDay) .. " sold per day" or "still counting sales"
      lines[#lines + 1] = { name, price .. ", " .. sales }
    end
  end
  local perDay = #lines == 0 and TSM("DBRegionSoldPerDay", key)
  if perDay then lines[1] = { "Your region's average (TSM)", Units(perDay) .. " sold per day" } end
  return lines
end
