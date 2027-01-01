-- what people gave for each goal: the gifts in Gifts.lua, and what went into the guild bank. worked out after every
-- change, and one that's in both counts once
local _, ns = ...
local time = GetServerTime

local HOUR, DAY = 3600, 86400
local BACK = 2 * DAY   -- what the same person took out this long ago, and puts back, isn't a gift
local SOON = DAY + HOUR -- between !donate and the bank, either way around
local LATER = 7 * DAY  -- until somebody else puts it in for them

local function Thing(r) return r.item or r.copper and "gold" end
local function Much(r) return r.qty or r.copper end
local function Key(who, r) return who:lower() .. "|" .. Thing(r) end
local function Put(lists, key, r)
  lists[key] = lists[key] or {}
  table.insert(lists[key], r)
end

-- what went into the bank, oldest first, left = { [line] = how much of it is a gift }, and the tab it's in
function ns.Deposits(guild)
  local lines, taken, left, tabs = {}, {}, {}, {}
  for tab = 0, 8 do
    for _, line in ipairs(guild.log[tab] or {}) do
      if line.who and Thing(line) and line.kind == "deposit" then lines[#lines + 1] = line
      elseif line.who and Thing(line) and line.kind == "withdraw" then Put(taken, Key(line.who, line), line) end
      left[line], tabs[line] = Much(line), tab
    end
  end
  for _, line in ipairs(guild.told) do lines[#lines + 1], left[line], tabs[line] = line, line.net, line.tab end
  local order = {}
  for i, line in ipairs(lines) do order[line] = i end
  table.sort(lines, function(a, b)
    if a.t ~= b.t then return a.t < b.t end
    return order[a] < order[b]
  end)
  for _, line in ipairs(lines) do
    for _, out in ipairs(not line.net and taken[Key(line.who, line)] or {}) do
      local since = line.t - out.t
      -- moved to another tab: the two lines can be a few seconds apart, and gold has to be the same amount
      if since >= -60 and since <= BACK and (line.item or since <= 2 * HOUR and line.copper == out.copper) then
        local back = math.min(left[line], left[out])
        left[line], left[out] = left[line] - back, left[out] - back
      end
    end
  end
  return lines, left, tabs
end

local function WasFor(goal, line)
  return not goal.draft and line.t >= ns.DayStart(goal.day) and (not goal.over or line.t <= goal.over)
    and ns.Asks(goal, line.item)
end
function ns.IsFor(goals, line)
  for _, goal in ipairs(goals) do if line.goal == goal.id or WasFor(goal, line) then return true end end
  return false
end

-- does a goal ask for it, and which one: what you picked, or the only one that was up then
local function GoalFor(line)
  if line.goal and ns.FindGoal(line.goal) then return true, line.goal end
  local that, sure = {}, {}
  for _, goal in ipairs(ns.Goals(true)) do
    if WasFor(goal, line) then
      that[#that + 1] = goal.id
      if line.t >= (goal.since or 0) then sure[#sure + 1] = goal.id end
    end
  end
  if #that > 1 and #sure > 0 then that = sure end -- a new goal doesn't take anything from the others
  return #that > 0, #that == 1 and that[1] or nil
end

-- books = the gifts and bank lines while they're compared: left = how much of a line is no gift's yet, banked = how
-- much of a gift is in the bank, used = the lines that was
local function Room(books, gift) return Much(gift) - books.banked[gift] end
local function Fill(books, line, gift)
  local left = books.left
  if left[line] == 0 or not line.cancelled ~= not gift.cancelled then return 0 end
  local n = math.min(left[line], Room(books, gift))
  if n > 0 then
    left[line], books.banked[gift] = left[line] - n, books.banked[gift] + n
    table.insert(books.used[gift], line)
  end
  return n
end

-- the lines you said were from somebody else
local function AddPassed(books, rows)
  for _, line in ipairs(books.lines) do
    for i in pairs(line.from or {}) do
      local gift = books.gifts[i]
      local n = Fill(books, line, gift)
      if n > 0 then
        rows[#rows + 1] = { t = line.t, who = line.who, item = line.item, qty = line.qty and n,
          copper = line.copper and n, goal = gift.goal, passed = gift.who, lines = { line } }
      end
    end
  end
end

-- which lines are the gifts we know from chat. what's exactly as much goes first, then what went in closest to it
local function FindInBank(books)
  local mine, handed, into = {}, {}, {}
  for _, line in ipairs(books.lines) do Put(into, Key(line.who, line), line) end
  for _, gift in ipairs(books.gifts) do
    if Thing(gift) then
      Put(mine, Key(gift.who, gift), gift)
      local by = gift.has or gift.by
      if by and by ~= gift.who then Put(handed, Key(by, gift), gift) end
    end
  end
  local function Each(lists, early, Late)
    for _, exact in ipairs({ true, false }) do
      for key, gifts in pairs(lists) do
        for _, gift in ipairs(gifts) do
          local close = {}
          for _, line in ipairs(into[key] or {}) do
            local since = line.t - gift.t
            if since >= early and since <= Late(gift) then close[#close + 1] = line end
          end
          table.sort(close, function(a, b) return math.abs(a.t - gift.t) < math.abs(b.t - gift.t) end)
          for _, line in ipairs(close) do
            if not exact or books.left[line] == Room(books, gift) then Fill(books, line, gift) end
          end
        end
      end
    end
  end
  -- without a bank it can go in whenever there is one
  Each(mine, -SOON, function(gift)
    return gift.nobank and (not gift.has or gift.has == gift.who) and math.huge or SOON
  end)
  -- you have it or wrote it down for them, so you put it in
  Each(handed, -HOUR, function(gift) return gift.nobank and math.huge or LATER end)
end

local function AddGifts(books, rows)
  for _, gift in ipairs(books.gifts) do
    local much, part = Much(gift), books.banked[gift]
    local isIn = part >= (much or 1)
    local out = gift.nobank and not isIn
    -- without a bank it's enough when whoever has it says so
    local got = out and gift.has
      and (gift.both or gift.sure or gift.has == gift.who or gift.by and gift.by ~= gift.who)
    rows[#rows + 1] = { t = gift.t, who = gift.who, item = gift.item, copper = gift.copper, goal = gift.goal,
      qty = gift.qty, cancelled = gift.cancelled, assigned = gift.assigned, gift = gift, lines = books.used[gift],
      much = { [gift] = much }, out = out, has = out and gift.has or nil, banked = got and true or isIn, part = part }
  end
end

-- what nobody said anything about: a row per day, however many stacks it was
local function AddDeposits(books, rows)
  local days = {}
  for _, line in ipairs(books.lines) do
    local left = books.left[line]
    local asked, goal = GoalFor(line)
    if asked and left > 0 then
      local off = (line.cancelled and "off" or "") .. (line.goal and "assigned" or "")
      local key = table.concat({ Key(line.who, line), goal or "", date("%Y%m%d", line.t), off }, "|")
      local row = days[key]
      if not row then
        row = { who = line.who, item = line.item, qty = line.qty and 0, copper = line.copper and 0, goal = goal,
          cancelled = line.cancelled, assigned = line.goal ~= nil, lines = {}, much = {}, banked = true }
        days[key], rows[#rows + 1] = row, row
      end
      row.t = line.t
      if row.qty then row.qty = row.qty + left else row.copper = row.copper + left end
      table.insert(row.lines, line)
      row.much[line] = left
    end
  end
  return days
end

-- whose a deposit could be: they gave it to you or somebody else, who put it in here
local function Offer(books, days)
  local me, left, waiting = ns.Me(), books.left, {}
  for i, gift in ipairs(books.gifts) do
    if Thing(gift) and not gift.cancelled and Room(books, gift) > 0 then waiting[#waiting + 1] = i end
  end
  for _, row in pairs(days) do
    for _, i in ipairs(row.cancelled and {} or waiting) do
      local gift = books.gifts[i]
      local room, since = Room(books, gift), row.t - gift.t
      if Thing(gift) == Thing(row) and gift.who ~= row.who and since >= -HOUR and since <= LATER then
        local line = row.who == me and room <= Much(row) and row.lines[1] or nil
        for _, l in ipairs(row.lines) do if left[l] == room then line = l end end
        if line and (not row.offer or gift.t > row.offer.t) then
          row.offer = { t = gift.t, who = gift.who, gift = gift, number = i,
            lines = left[line] >= room and { line } or row.lines }
        end
      end
    end
  end
end

-- a row = { t, who, item, qty or copper, goal, cancelled, gift = the one in Gifts.lua, lines = in the bank's log,
--   banked = is all of it in the bank, or did somebody get it, out = there was no bank and it's not in there,
--   has = who has it then, part = how much is, passed = whose gift this really is, offer = whose it could be,
--   assigned = its goal was picked by hand, was = the deleted goal it's from, much = { [the gift or a line] = how much
--   of it }, earlier = only the guild info knows about it }. a gift or a line that was moved by hand has was = the goal
--   before that, and moved = when
local function Work(guild)
  local lines, left = ns.Deposits(guild)
  local books = { gifts = guild.gifts, lines = lines, left = left, banked = {}, used = {} }
  for _, gift in ipairs(guild.gifts) do books.banked[gift], books.used[gift] = 0, {} end
  local rows = {}
  AddPassed(books, rows)
  FindInBank(books)
  AddGifts(books, rows)
  Offer(books, AddDeposits(books, rows))

  for i, row in ipairs(rows) do row.order = i end
  table.sort(rows, function(a, b)
    if a.t ~= b.t then return a.t > b.t end
    return a.order > b.order
  end)
  return rows
end

-- how much of it was in the goal at that time. the bank's log is up to an hour late
local function Then(row, goal, t)
  local n = 0
  for r, much in pairs((row.passed or row.cancelled and row.cancelled <= t) and {} or row.much) do
    local late = row.gift and 60 or HOUR
    if r.t - late <= t and (row.goal == goal.id or r.was == goal.id and r.moved > t) then n = n + much end
  end
  return n
end

-- the guild info says how much there was at one time. what your addon doesn't have of that is a row too
local function Earlier(rows)
  local more = {}
  for _, goal in ipairs(ns.Goals(true)) do
    local have = goal.have
    for _, line in ipairs(have and ns.Lines(goal) or {}) do
      local gold = line == "gold"
      local n = (gold and have.gold or have.items[line]) or 0
      for _, row in ipairs(n > 0 and rows or {}) do
        if Thing(row) == line then n = n - Then(row, goal, have.t) end
      end
      if n > 0 then
        more[#more + 1] = { t = have.t, who = "Earlier", item = not gold and line or nil, qty = not gold and n or nil,
          copper = gold and n or nil, goal = goal.id, lines = {}, earlier = true }
      end
    end
  end
  for _, row in ipairs(more) do rows[#rows + 1] = row end
  return rows
end

-- what a deleted goal got waits for another one. if it had everything it's used up
local function Free(rows)
  for _, row in ipairs(rows) do
    local goal = ns.FindGoal(row.goal)
    local over = goal and goal.over
    if over and not row.earlier and not row.passed and (row.cancelled or over) >= over and ns.Share(goal) < 1 then
      row.goal, row.was, row.assigned = nil, goal.id, nil
    end
  end
end

local ledger, sums, whose
ns.OnChange(function() ledger = nil end)
local function Ledger()
  local guild = ns.Guild()
  if ledger and whose == guild then return ledger end
  ledger, sums, whose = Earlier(Work(guild)), {}, guild
  for _, row in ipairs(ledger) do
    if row.goal and Thing(row) and not row.cancelled and not row.passed then
      for _, who in ipairs({ "", not row.earlier and row.who:lower() or nil }) do
        local key = table.concat({ row.goal, Thing(row), who }, "|")
        sums[key] = (sums[key] or 0) + Much(row)
      end
    end
  end
  Free(ledger)
  return ledger
end

function ns.Gifts() return Ledger() end

-- "5g", "20 x Runecloth", or what they typed when that isn't clear. r = a row or a gift
function ns.What(r)
  if r.copper then return ns.Money(r.copper) end
  if r.item then return r.qty .. " x " .. ns.LineName(r.item) end
  return "\"" .. (r.gift or r).words .. "\""
end

-- goal = nil: unassigned
function ns.GiftsOf(goal)
  local rows = {}
  for _, row in ipairs(Ledger()) do if row.goal == (goal and goal.id) then rows[#rows + 1] = row end end
  return rows
end

-- thing = an item or "gold", who = nil: everybody
function ns.Given(goal, thing, who)
  Ledger()
  return sums[table.concat({ goal.id, thing, (who or ""):lower() }, "|")] or 0
end

-- since when the guild info's totals are old, and for which goals. nil = they aren't
function ns.News(goals)
  local since
  for _, goal in ipairs(goals) do
    local have, differs = goal.have or { t = 0, items = {} }, false
    for _, line in ipairs(ns.Lines(goal)) do
      local was = line == "gold" and have.gold or have.items[line] or 0
      differs = differs or ns.Given(goal, line) ~= was
    end
    local first = time()
    for _, row in ipairs(differs and Ledger() or {}) do
      for r in pairs(row.much or {}) do
        local mine = row.goal == goal.id or r.was == goal.id
        for _, t in ipairs(mine and { r.t, row.cancelled or 0, r.moved or 0 } or {}) do
          if t > have.t then first = math.min(first, t) end
        end
      end
    end
    if differs then since = math.min(since or first, first) end
  end
  return since
end

function ns.Newest()
  local t = 0
  for _, row in ipairs(Ledger()) do
    t = math.max(t, row.t, row.cancelled or 0)
    for r in pairs(row.much or {}) do t = math.max(t, r.moved or 0) end
  end
  return t
end

-- or brings it back
function ns.CancelGift(row)
  local cancelled = not row.cancelled and time() or nil
  if row.gift then
    row.gift.cancelled = cancelled
    ns.Tell(row.gift, true)
  end
  for _, line in ipairs(row.lines) do
    if row.passed then line.from = nil else line.cancelled = cancelled end
    ns.Tell(line, true)
  end
  ns.Changed()
end

-- it's the one that was offered
function ns.PassOn(row)
  for _, line in ipairs(row.offer.lines) do
    line.from = line.from or {}
    line.from[row.offer.number] = true
    ns.Tell(line, true)
  end
  ns.Changed()
end

-- goal = nil: unassigned
function ns.Assign(row, goal)
  local id, gift = goal and goal.id, row.gift
  for _, r in ipairs(gift and { gift } or row.lines) do r.was, r.moved = row.goal or row.was, time() end
  ns.Log("assign: %s, item %s, %s, goal %s", row.who, tostring(row.item), tostring(Much(row)), tostring(id))
  if gift then gift.goal, gift.assigned, gift.loose, gift.auto = id, goal and true or nil, not goal or nil, nil
  else for _, line in ipairs(row.lines) do line.goal = id end end
  for _, r in ipairs(gift and { gift } or row.lines) do ns.Tell(r, true) end
  ns.Changed()
end
