-- a goal = { id, name, gold = how much it needs, items = { [itemID] = amount, 0 = always needed }, order = its items as
--   you added them, day it started, since = when you made it, draft = there's nothing in it yet, live = how it is in
--   the guild info, seen = it was in there once, have = what it says there is, over = when it ended }
local _, ns = ...
local time = GetServerTime

function ns.GoalName(goal)
  local name = ns.CleanName(goal.name)
  return name ~= "" and name or goal.seen and "Guild goal" or "New goal"
end

-- what isn't in the guild info is only for who can edit that
function ns.Goals()
  local goals, all = {}, ns.CanEdit()
  for _, goal in ipairs(ns.Guild().goals) do
    if all or goal.live or goal.seen then goals[#goals + 1] = goal end
  end
  return goals
end

function ns.FindGoal(id)
  for i, goal in ipairs(ns.Guild().goals) do if goal.id == id then return goal, i end end
end

function ns.OpenGoals()
  local goals = {}
  for _, goal in ipairs(ns.Goals()) do if not goal.over and not goal.draft then goals[#goals + 1] = goal end end
  return goals
end

-- item = nil: gold
function ns.Asks(goal, item)
  if item then return goal.items[item] ~= nil end
  return (goal.gold or 0) > 0
end

-- which of these goals ask for it. r = a gift or a row
local function Asking(goals, r)
  local asking = {}
  for _, goal in ipairs((r.item or r.copper) and goals or {}) do
    if ns.Asks(goal, r.item) then asking[#asking + 1] = goal end
  end
  return asking
end

-- the ones that ask for it, or all of them if none does
function ns.Choices(row)
  local open = ns.OpenGoals()
  local asking = Asking(open, row)
  return #asking > 0 and asking or open
end

-- "gold", then its items, the last one you added first
function ns.Lines(goal)
  local lines, seen, rest = { goal.gold and "gold" }, {}, {}
  for _, id in ipairs(goal.order or {}) do
    if goal.items[id] and not seen[id] then lines[#lines + 1] = id end
    seen[id] = true
  end
  for id in pairs(goal.items) do if not seen[id] then rest[#rest + 1] = id end end
  table.sort(rest)
  for _, id in ipairs(rest) do lines[#lines + 1] = id end
  return lines
end

function ns.AddGoal(guild, goal)
  goal.id = guild.nextID
  guild.nextID = guild.nextID + 1
  table.insert(guild.goals, goal)
  return goal
end

-- or the one you have, if it's still empty
function ns.NewGoal()
  local guild, goal = ns.Guild(), nil
  for _, g in ipairs(guild.goals) do
    if g.draft and not g.over and ns.CleanName(g.name) == "" and #ns.Lines(g) == 0 then goal = g end
  end
  goal = goal or ns.AddGoal(guild, { name = "", day = ns.Today(), items = {}, draft = true })
  ns.Changed()
  return goal
end

function ns.Missing(goal)
  if #ns.Lines(goal) == 0 then return "Add gold or items to it." end
  if goal.gold == 0 then return "How much gold?" end
end

-- nobody saw it, and what it has can wait for another goal. any other one stays in the list
function ns.Deletes(goal)
  if goal.live or goal.seen then return false end
  for _, row in ipairs(ns.GiftsOf(goal)) do if not row.assigned then return false end end
  return true
end
function ns.EndGoal(goal)
  if ns.Deletes(goal) then
    for _, row in ipairs(ns.GiftsOf(goal)) do
      for _, line in ipairs(row.gift and {} or row.lines) do line.goal = nil end
    end
    table.remove(ns.Guild().goals, select(2, ns.FindGoal(goal.id)))
  else
    goal.over = time()
  end
  ns.Changed()
end

function ns.ReopenGoal(goal)
  goal.over = nil
  ns.Changed()
end

function ns.AddItem(goal, id, amount)
  if not goal.items[id] then
    goal.order = goal.order or {}
    table.insert(goal.order, 1, id)
  end
  goal.items[id] = amount or goal.items[id] or 0
  ns.Learn(id)
  ns.Changed()
end

local function HasSomething(goal) return ns.Asks(goal) or next(goal.items) ~= nil end
local function Whole(goal) return ns.GoalName(goal) .. "\n" .. ns.Record(goal) end

-- how it should be in the guild info, nil = not at all
local function Wanted(goal) return not goal.over and HasSomething(goal) and Whole(goal) or nil end

-- a goal is up as soon as there's something in it
local function PutUp(goal)
  if not goal.draft or goal.over or not HasSomething(goal) then return end
  goal.draft, goal.day, goal.since = nil, ns.Today(), time()
  ns.Log("goal %d is up: %s", goal.id, Wanted(goal))
end

-- donations that wait go to the only goal that asks for them. not the ones you took out again
local function AutoAssign(gift, open)
  local goal = gift.goal and ns.FindGoal(gift.goal)
  if gift.goal and not goal or gift.auto and not goal.over and not ns.Asks(goal, gift.item) then
    gift.goal, gift.assigned, gift.auto = nil, nil, nil
  end
  if gift.goal or gift.cancelled or gift.loose then return end
  local asking = Asking(open, gift)
  if #asking == 1 then
    gift.goal, gift.assigned, gift.auto = asking[1].id, true, true
    ns.Log("goal %d gets what waited: %s", gift.goal, tostring(gift.words))
  end
end

ns.OnChange(function()
  local guild = ns.Guild()
  if not guild then return end
  for _, goal in ipairs(guild.goals) do PutUp(goal) end
  local open = ns.OpenGoals()
  for _, gift in ipairs(guild.gifts) do AutoAssign(gift, open) end
end)

function ns.IsWaiting(goal) return Wanted(goal) ~= goal.live end
function ns.Unsent()
  local n = 0
  for _, goal in ipairs(ns.Guild().goals) do if ns.IsWaiting(goal) then n = n + 1 end end
  return n
end

function ns.Records()
  local goals, records = {}, {}
  for _, goal in ipairs(ns.Guild().goals) do
    if Wanted(goal) then goals[#goals + 1], records[#records + 1] = goal, ns.Record(goal) end
  end
  return records, goals
end

-- the guild info has these goals now. your changes that aren't in it yet stay until you log in or reload: first = that
-- just happened
function ns.TakeOver(fresh, first)
  local guild, taken = ns.Guild(), {}
  local function Match(test)
    for _, goal in ipairs(guild.goals) do
      if not taken[goal] and not goal.draft and test(goal) then return goal end
    end
  end
  for _, new in ipairs(fresh) do
    new.seen = true
    local whole = Whole(new)
    local goal = Match(function(g) return g.live == whole end)
      or Match(function(g) return Wanted(g) == whole end)
      or Match(function(g) return new.name and g.day == new.day and ns.CleanName(g.name) == ns.CleanName(new.name) end)
      or Match(function(g) return g.live and ns.Record(g) == ns.Record(new) end)
    if goal and not new.name then -- somebody took its line out. you still know the title
      new.name = goal.name
      whole = Whole(new)
    end
    local back = goal and goal.over and not goal.live
    if not goal then
      goal = ns.AddGoal(guild, new)
    elseif first or back or goal.live and goal.live ~= whole and Wanted(goal) == goal.live then
      goal.name, goal.gold, goal.items, goal.over = new.name, new.gold, new.items, nil
    end
    if ns.CleanName(goal.name) == "" then goal.name = new.name end
    goal.live, goal.seen, goal.have, taken[goal] = whole, true, new.have, true
    for id in pairs(goal.items) do ns.Learn(id) end
  end
  for i = #guild.goals, 1, -1 do
    local goal = guild.goals[i]
    if first and not taken[goal] and not goal.live and not goal.seen and not goal.over then
      ns.Log("dropped %s, it's not in the guild info", ns.GoalName(goal))
      table.remove(guild.goals, i)
    elseif not taken[goal] and (goal.live or first) then
      if first or Wanted(goal) == goal.live then goal.over = goal.over or time() end
      goal.live = nil
    end
  end
end

-- in a goal with gold, items are what each member should give. they get sold, so the bar is only the gold
function ns.IsEach(goal, line) return goal.gold ~= nil and line ~= "gold" and (goal.items[line] or 0) > 0 end

-- what people gave of a line, and what it needs, 0 = always. of what each should give only yours counts
function ns.Progress(goal, line)
  if line == "gold" then return ns.Given(goal, line), goal.gold * 10000 end
  return ns.Given(goal, line, ns.IsEach(goal, line) and ns.Me() or nil), goal.items[line]
end

-- how far a line is from 0 to 1, and in words: "20g 50s of 100g" or "1 of 3". nil = there's no end to it
function ns.LineShare(goal, line)
  local have, need = ns.Progress(goal, line)
  local share = need > 0 and math.min(1, have / need) or 0
  if line == "gold" then return share, ns.Money(have) .. " of " .. goal.gold .. "g" end
  if need == 0 then return nil, "always needed" .. (have > 0 and ", " .. have .. " so far" or "") end
  return share, have .. " of " .. need .. (ns.IsEach(goal, line) and " from you" or "")
end

-- the same for all of it, without the small coins
function ns.Share(goal)
  if goal.gold then
    local have = ns.Progress(goal, "gold")
    local gold = math.floor(have / 10000)
    return ns.LineShare(goal, "gold"), (gold == 0 and ns.Money(have) or gold .. "g") .. " of " .. goal.gold .. "g"
  end
  local have, need, always = 0, 0, nil
  for _, line in ipairs(ns.Lines(goal)) do
    local has, needs = ns.Progress(goal, line)
    if needs == 0 then always = (always or 0) + has end
    have, need = have + math.min(has, needs), need + needs
  end
  if need == 0 then return 0, always and always .. " so far" or "" end
  return have / need, have .. " of " .. need
end

-- "need 1 of 2", and if it still does
function ns.Needs(goal, line)
  local have, need = ns.Progress(goal, line)
  if need == 0 then return "always needed", true end
  local who = ns.IsEach(goal, line) and " from you" or ""
  return ("need %d of %d%s"):format(math.max(0, need - have), need, who), have < need
end
