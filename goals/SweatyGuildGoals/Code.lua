-- the goals as a code for the guild info. letters, digits, + and -, and a dot after a list, so no text box changes it
--   SGG1, a letter for the version, two to check the rest, then for each goal
--   G gold day items, or I day items
--   T minute, then how much there is of each line of those goals, in the same order
-- days count from 2026-01-01
local _, ns = ...
local time = GetServerTime

local LETTERS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+-"
local PREFIX = "SGG1"
local EPOCH = 20454 -- 2026-01-01 in days since 1970
local START = EPOCH * 86400

-- these amounts take one letter, any other one is EXACT and then the number
local STEPS = {}
for n = 1, 20 do STEPS[n] = n end
for _, n in ipairs({ 25, 30, 35, 40, 45, 50, 60, 70, 80, 90, 100, 120, 140, 160, 180, 200, 250, 300, 350, 400, 450, 500,
  600, 700, 800, 900, 1000, 1200, 1500, 2000, 2500, 3000, 4000, 5000 }) do STEPS[#STEPS + 1] = n end
local EXACT = "-"

local function Letter(n) return LETTERS:sub(n + 1, n + 1) end
local function Value(letter)
  local at = letter ~= "" and LETTERS:find(letter, 1, true)
  return at and at - 1 or error("not a code")
end

-- five bits a letter, low ones first. the sixth says there's another letter
local function Number(n)
  local out = ""
  repeat
    local low = n % 32
    n = (n - low) / 32
    out = out .. Letter(n > 0 and low + 32 or low)
  until n == 0
  return out
end

local function Amount(n)
  if n == 0 then return "" end
  for i, step in ipairs(STEPS) do if step == n then return Letter(i - 1) end end
  return EXACT .. Number(n)
end

-- copper, as the biggest coin it's a whole number of
local COINS = { 10000, 100, 1 }
local function Money(copper)
  for i, coin in ipairs(COINS) do
    if copper % coin == 0 then return Number(copper / coin * 3 + i - 1) end
  end
end

local function IDs(items)
  local ids = {}
  for id in pairs(items) do ids[#ids + 1] = id end
  table.sort(ids)
  return ids
end
local function Items(items)
  local out, last = "", nil
  for _, id in ipairs(IDs(items)) do
    local gap, amount = last and id - last - 1 or id, items[id]
    out = out .. Number(gap * 2 + (amount > 0 and 1 or 0)) .. Amount(amount)
    last = id
  end
  return out .. "."
end

-- "gold", then its items, lowest ID first
local function CodeLines(goal)
  local lines = IDs(goal.items)
  if (goal.gold or 0) > 0 then table.insert(lines, 1, "gold") end
  return lines
end

-- without what our lines in the guild info use themselves. 40 letters, and never half of one
function ns.CleanName(name)
  name = ns.Trim((name or ""):gsub("[|%[%]%c]", ""))
  return #name > 40 and ns.Trim(name:sub(1, 40):gsub("[\192-\255][\128-\191]*$", "")) or name
end

function ns.Today() return math.floor(time() / 86400) - EPOCH end
function ns.DayStart(day) return (day + EPOCH) * 86400 end

function ns.Record(goal)
  local gold = goal.gold or 0
  return (gold > 0 and "G" .. Number(gold) or "I") .. Number(goal.day) .. Items(goal.items)
end

-- Given(goal, line) = how much, newest = when that was
function ns.Totals(goals, Given, newest)
  local out, any = "T" .. Number(math.max(0, math.floor((newest - START) / 60))), false
  for _, goal in ipairs(goals) do
    for _, line in ipairs(CodeLines(goal)) do
      local n = Given(goal, line)
      out, any = out .. (line == "gold" and Money(n) or Number(n)), any or n > 0
    end
  end
  return any and out or nil
end

-- 12 bits of the usual CRC-32
local function Check(body)
  local crc = 4294967295
  for i = 1, #body do
    crc = bit.bxor(crc, body:byte(i)) % 4294967296
    for _ = 1, 8 do
      local odd = crc % 2 == 1
      crc = math.floor(crc / 2)
      if odd then crc = bit.bxor(crc, 0xEDB88320) % 4294967296 end
    end
  end
  crc = 4095 - crc % 4096
  return Letter(math.floor(crc / 64)) .. Letter(crc % 64)
end

function ns.Encode(records, version)
  local body = table.concat(records):gsub("%.$", "")
  return PREFIX .. Letter(version % 64) .. Check(body) .. body
end

local function Reader(body)
  local r = { at = 1 }
  function r.Take(n)
    local text = body:sub(r.at, r.at + n - 1)
    if #text < n then error("cut off") end
    r.at = r.at + n
    return text
  end
  function r.More() return r.at <= #body end
  function r.Number()
    local n, times = 0, 1
    while true do
      local v = Value(r.Take(1))
      n = n + v % 32 * times
      times = times * 32
      if v < 32 then return n end
    end
  end
  function r.Items()
    local items, last = {}, nil
    while r.More() do
      if body:sub(r.at, r.at) == "." then
        r.at = r.at + 1
        break
      end
      local n = r.Number()
      local gap = math.floor(n / 2)
      last = last and last + gap + 1 or gap
      items[last] = 0
      if n % 2 == 1 then
        local letter = r.Take(1)
        items[last] = letter == EXACT and r.Number() or STEPS[Value(letter) + 1] or error("no such amount")
      end
    end
    return items
  end
  return r
end

local function Goal(r)
  local letter = r.Take(1)
  if not letter:find("[GI]") then error("newer") end
  return { gold = letter == "G" and r.Number() or nil, day = r.Number(), items = r.Items() }
end

-- goal.have = { t, gold = copper, items = { [ID] = n } }
local function ReadTotals(r, goals)
  local t = START + r.Number() * 60
  for _, goal in ipairs(goals) do
    goal.have = { t = t, items = {} }
    for _, line in ipairs(CodeLines(goal)) do
      local n = r.Number()
      if line == "gold" then goal.have.gold = math.floor(n / 3) * COINS[n % 3 + 1] else goal.have.items[line] = n end
    end
  end
end

-- returns the goals and the version, or nil and "damaged" or "newer"
function ns.Decode(code)
  local version, check, body = code:match("^" .. PREFIX .. "([%w+%-])([%w+%-][%w+%-])(.*)$")
  if not version or Check(body) ~= check then return nil, "damaged" end
  local r, goals = Reader(body), {}
  local ok = pcall(function()
    while r.More() do
      if body:sub(r.at, r.at) == "T" then ReadTotals(r, goals, r.Take(1)) else goals[#goals + 1] = Goal(r) end
    end
  end)
  if not ok then return nil, "newer" end -- the check was right, so someone wrote it like this
  return goals, Value(version)
end

ns.CODE = PREFIX
