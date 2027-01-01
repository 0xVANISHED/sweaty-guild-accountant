-- reads what people type, like "20x[Runecloth] 5g" or "Mirelle Dawn 5g to Dorla"
local _, ns = ...

local COINS = { g = 10000, gold = 10000, s = 100, silver = 100, c = 1, copper = 1 }
local SMALL = {}
for word in ("the for goal of and new gold silver copper item"):gmatch("%a+") do SMALL[word] = true end

function ns.Words(text)
  local words = {}
  for word in text:lower():gmatch("[^%s%p]+") do words[#words + 1] = word end
  return words
end

-- for one we haven't seen yet
local function Lookup(text)
  local link = text ~= "" and select(2, C_Item.GetItemInfo(text))
  return link and ns.ItemID(link)
end

-- the longest run of words that's an item's name, "rune cloth" too: its ID, from, to
local function FindName(words, names)
  for long = #words, 1, -1 do
    for from = 1, #words - long + 1 do
      local name = table.concat(words, "", from, from + long - 1)
      local id = names[name] or names[name:gsub("s$", "")]
        or long > 1 and Lookup(table.concat(words, " ", from, from + long - 1))
      if id then return id, from, from + long - 1 end
    end
  end
end

-- "linen" is enough for Linen Cloth when a goal asks for that
local function FindPart(word)
  word = word:gsub("s$", "")
  for _, goal in ipairs(#word >= 4 and not SMALL[word] and ns.OpenGoals() or {}) do
    for id in pairs(goal.items) do
      for _, part in ipairs(ns.Words(ns.ItemName(id) or "")) do if part:gsub("s$", "") == word then return id end end
    end
  end
end

-- every item we know by name
local function Names()
  local names = CopyTable(ns.db.names)
  for _, goal in ipairs(ns.OpenGoals()) do
    for id in pairs(goal.items) do
      local name = ns.ItemName(id)
      if name then names[ns.Squash(name)] = id end
    end
  end
  return names
end

local function FindItem(text) return FindName(ns.Words(text), Names()) or Lookup(text) end

-- a word of the title says so, or it's the only one that asks for it
local function GoalFor(words, item)
  local said, named, both, asking = {}, {}, {}, {}
  for _, word in ipairs(words) do if #word >= 3 and not SMALL[word] then said[word] = true end end
  for _, goal in ipairs(ns.OpenGoals()) do
    local asks, name = ns.Asks(goal, item), false
    for _, word in ipairs(ns.Words(ns.GoalName(goal))) do name = name or said[word] end
    if name then named[#named + 1] = goal end
    if asks then asking[#asking + 1] = goal end
    if name and asks then both[#both + 1] = goal end
  end
  local found = #both > 0 and both or #named > 0 and named or asking
  return #found == 1 and found[1].id or nil
end

-- 0.29 * 100 is 28.999999999999996
local function Coins(n, coin) return math.floor(n * COINS[coin] + 0.001) end

-- without the colors, and each link as its item's ID
function ns.Clean(text)
  return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn.-:", ""):gsub("|r", "")
    :gsub("|H(%a+):([^|]*)|h(.-)|h", function(kind, data, name)
      local id = kind == "item" and ns.ItemID("item:" .. data)
      if id then ns.Learn(id) end
      return id and " \1" .. id .. " " or name
    end))
end

-- "20x[Runecloth] 5g bank tab" ->
--   { { n = 20 }, { item = ID }, { words = { "bank", "tab" } } }, and 50000 copper, or nil
local function Parts(text)
  text = ns.Clean(text):lower()
    :gsub("(%d),(%d%d%d)", "%1%2"):gsub("%.(%d)", "\2%1"):gsub("(%d%a+)%f[%d\2]", "%1 ")
  local parts, copper, names, run = {}, nil, Names(), {}
  local function Split(words)
    local id, from, to = FindName(words, names)
    if not id then
      if #words > 0 then parts[#parts + 1] = { words = words } end
      return
    end
    Split({ unpack(words, 1, from - 1) })
    parts[#parts + 1] = { item = id }
    Split({ unpack(words, to + 1) })
  end
  local function Part(part)
    Split(run)
    run, parts[#parts + 1] = {}, part
  end
  for word in text:gmatch("[^%s%p]+") do
    local id, n, rest = word:match("^\1(%d+)$"), word:match("^x?([%d\2]+)(.*)$")
    n = n and tonumber((n:gsub("\2", ".")))
    if id then Part({ item = tonumber(id) })
    elseif n and COINS[rest] then
      Part()
      copper = (copper or 0) + Coins(n, rest)
    elseif n and (rest == "" or rest == "x" or #rest > 2) then
      Part({ n = n })
      if #rest > 2 then run[1] = rest:gsub("^x", "") end
    else run[#run + 1] = word end
  end
  Part()
  return parts, copper
end

-- what comes after !donate as { { item, qty } or { copper }, goal }. no number means one
function ns.ReadGift(text)
  local parts, copper = Parts(text)
  local words, things, count = {}, {}, nil
  for i, part in ipairs(parts) do
    count = count or part.n
    local after = part.n and parts[i + 1] and parts[i + 1].words
    if after then
      if COINS[after[1]] then copper, part.n = (copper or 0) + Coins(part.n, after[1]), nil
      else parts[i + 1].item = Lookup(after[1]) or FindPart(after[1]) end
    end
    if part.item then things[#things + 1] = i end
  end
  for i, part in ipairs(#things == 0 and not copper and parts or {}) do
    for _, word in ipairs(part.words or {}) do part.item = part.item or Lookup(word) or FindPart(word) end
    if part.item then
      things[1] = i
      break
    end
  end
  for _, part in ipairs(parts) do for _, word in ipairs(part.words or {}) do words[#words + 1] = word end end

  -- the number is before each item. or after each, when that's how the line starts and ends
  local function Number(i) return parts[i] and parts[i].n end
  local first, last = things[1], things[#things]
  local step = first and not Number(first - 1) and Number(last + 1) and 1 or -1
  local gifts = {}
  for _, i in ipairs(things) do
    local id = parts[i].item
    gifts[#gifts + 1] = { item = id, qty = math.max(1, math.floor(Number(i + step) or 1)), goal = GoalFor(words, id) }
  end
  if copper and copper > 0 then gifts[#gifts + 1] = { copper = copper, goal = GoalFor(words) } end
  -- you can see what was typed
  if #gifts == 0 and not copper then gifts[1] = { qty = math.max(1, math.floor(count or 1)) } end
  return gifts
end

-- "20x runecloth", "runecloth 20", "runecloth" or "50g" for a goal: "gold" or the item, and how much
function ns.ReadNeed(text)
  text = ns.Trim(text:gsub("(%d),(%d%d%d)", "%1%2"))
  local low = text:lower()
  local gold = low:match("^(%d+)%s*g$") or low:match("^(%d+)%s*gold$") or low:match("^gold%s*(%d+)$")
  if gold or low == "gold" then return "gold", tonumber(gold) end
  local n, name = text:match("^(%d+)%s*x?%s+(.+)$")
  if not n then name, n = text:match("^(.-)%s+x?%s*(%d+)%s*x?$") end
  return name and FindItem(name) or FindItem(text), tonumber(n)
end

-- does it start with one?
local function IsItem(words)
  local names = Names()
  for to = #words, 1, -1 do
    local name = table.concat(words, "", 1, to)
    if names[name] or names[name:gsub("s$", "")] or Lookup(table.concat(words, " ", 1, to)) then return true end
  end
  return words[1] and FindPart(words[1]) ~= nil
end

-- "mirelle dawn 5g" -> "Mirelle Dawn", "5g". in your guild the first name is enough, when only one has it
local function Whose(text)
  local head, ends = text:sub(1, (text:find("%.?[%d|%[]") or 0) - 1), {}
  for to in head:gmatch("%S+()") do ends[#ends + 1] = to end
  local function Name(n) return (head:sub(1, ends[n] - 1):gsub("[%p%s]+$", "")) end
  local function Rest(n) return text:sub(ends[n]) end
  local function IsLast(word) return word and not SMALL[word] end
  for n = math.min(3, #ends), 1, -1 do
    local name, known = ns.Member(Name(n))
    local after = ns.Words(head:sub(ends[n]))
    -- Mirelle Stone isn't your guild's Mirelle Dawn
    if known and (n > 1 or #name == #Name(1) or not IsLast(after[1]) or IsItem(after)) then return name, Rest(n) end
  end
  if #ends == 0 or IsItem(ns.Words(head)) then return nil, text end
  local after = ns.Words(head:sub(ends[1]))
  if not IsLast(after[1]) or ns.Trim(Rest(2)) == "" and IsItem(after) then return Name(1), Rest(1) end
  return Name(2), Rest(2)
end

-- "5g to Dorla" -> "5g", "Dorla Fernhollow". only somebody in your guild, because "5g to the bank tab" is a goal
local function Holder(text)
  local what, to = text:match("^(.*%S)%s+[tT][oO]%s+(%S.*)$")
  local ends = {}
  for at in (to or ""):gmatch("%S+()") do ends[#ends + 1] = at end
  for n = math.min(3, #ends), 1, -1 do
    local typed = to:sub(1, ends[n] - 1):gsub("[%p%s]+$", "")
    local name, known = ns.Member(typed)
    if known and (name .. " "):lower():find(typed:lower() .. " ", 1, true) == 1 then
      return what .. to:sub(ends[n]), name
    end
  end
  return text
end

-- "!donated Mirelle Dawn 5g" -> its gifts, and "Mirelle Dawn". nil when it isn't one of our lines
function ns.ReadLine(text)
  local other, rest = text:match("^%s*!%s*[dD][oO][nN][aA][tT][eE]([dD]?)%f[%A](.*)$")
  rest = rest and ns.Trim(rest) or ""
  if rest == "" then return nil end
  local who, has
  if other ~= "" then who, rest = Whose(rest) end
  rest, has = Holder(ns.Trim(rest))
  local gifts = rest ~= "" and ns.ReadGift(rest) or {}
  for _, gift in ipairs(gifts) do gift.words, gift.has = rest, has end
  return gifts, who
end
