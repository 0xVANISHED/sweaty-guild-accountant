-- the leaderboard of what everybody gave, for all your goals together: for Discord, or as a table for a sheet
local _, ns = ...

local DISCORD_LIMIT = 2000
local WIDTH = 38 -- a phone wraps it at about 40

local function Length(s) return select(2, s:gsub("[^\128-\191]", "")) end -- characters, not bytes
local function Cut(s, width)
  if Length(s) <= width then return s end
  repeat s = s:gsub("[^\128-\191][\128-\191]*$", "") until Length(s) <= width - 3
  return s:gsub(" +$", "") .. "..."
end

-- each kind is ranked on its own. for the goals: gold, needed = what goals with only items ask for, more = all other
-- items. not for a goal: coins and loot. people = everybody with their numbers, need = all that those goals ask for
local KINDS = { "gold", "needed", "more", "coins", "loot" }
local function Leaders()
  local report = { people = {}, copper = 0, items = 0, need = 0 }
  for _, kind in ipairs(KINDS) do report[kind] = {} end
  local people, had = report.people, {}
  local function Give(kind, who, amount)
    if amount <= 0 then return end
    local p = people[who:lower()]
    if not p then
      p = { name = who }
      for _, k in ipairs(KINDS) do p[k] = 0 end
      people[who:lower()], people[#people + 1] = p, p
    end
    if p[kind] == 0 then table.insert(report[kind], p) end
    p[kind] = p[kind] + amount
  end

  for _, goal in ipairs(ns.Goals(true)) do
    if not goal.gold and (not goal.over or ns.Share(goal) >= 1) then
      for _, n in pairs(goal.items) do report.need = report.need + n end
    end
  end
  for _, row in ipairs(ns.Gifts()) do
    if row.earlier then
      report.copper, report.items = report.copper + (row.copper or 0), report.items + (row.qty or 0)
    elseif not row.cancelled and not row.passed and (row.copper or row.item) then
      local goal = ns.FindGoal(row.goal)
      local need = goal and not goal.gold and goal.items[row.item]
      report.since = row.t -- the newest one is first
      if row.copper then
        report.copper = report.copper + row.copper
        Give(goal and "gold" or "coins", row.who, row.copper)
        if goal and (not report.best or row.copper > report.best.copper) then report.best = row end
      else
        report.items = report.items + row.qty
        if need and need > 0 then
          local key = table.concat({ goal.id, row.item, row.who:lower() }, "|")
          local before = had[key] or 0
          had[key] = before + row.qty
          Give("needed", row.who, math.min(need, had[key]) - math.min(need, before))
        else
          Give(goal and "more" or "loot", row.who, row.qty)
        end
      end
    end
  end

  local function Sort(list, kinds)
    table.sort(list, function(a, b)
      for _, kind in ipairs(kinds) do if a[kind] ~= b[kind] then return a[kind] > b[kind] end end
      return a.name < b.name
    end)
  end
  Sort(people, KINDS)
  for _, kind in ipairs(KINDS) do Sort(report[kind], { kind }) end
  local closest
  for i = 2, math.min(#report.gold, 10) do
    local ahead, behind = report.gold[i - 1], report.gold[i]
    local gap = ahead.gold - behind.gold + 1
    if not closest or gap < closest then
      closest = gap
      report.race = ("%s and %s passes %s"):format(ns.Money(gap), ns.FirstName(behind.name),
        ns.FirstName(ahead.name))
    end
  end
  return report
end

local function Percent(n, need)
  local share = n / need * 100
  return share < 1 and "<1%" or ("%d%%"):format(math.floor(share + 0.5))
end

local function Items(n) return n .. (n == 1 and " item" or " items") end

local out
local function Add(s) out[#out + 1] = s end
local function Rule(c) Add(c:rep(WIDTH)) end

local function Center(s)
  s = Cut(s, WIDTH)
  Add((" "):rep(math.floor((WIDTH - Length(s)) / 2)) .. s)
end

local function Sides(left, right)
  left = Cut(left, WIDTH - #right - 1)
  Add(left .. (" "):rep(WIDTH - Length(left) - #right) .. right)
end

-- most = how many of each kind to show
local function Board(report, most)
  local function Next(c) if out[#out] ~= ("="):rep(WIDTH) then Rule(c) end end
  local function Section(kind, title, Amount)
    local list, rest = report[kind], 0
    if #list == 0 then return end
    Next("-")
    if title then Center(title) end
    for i, p in ipairs(list) do
      if i <= most[kind] then Sides(("%2d %s"):format(i, p.name), Amount(p[kind])) else rest = rest + p[kind] end
    end
    if #list > most[kind] then Sides(("    + %d more"):format(#list - most[kind]), Amount(rest)) end
  end
  out = { "```" }
  Center("SWEATY GUILD GOALS")
  Center(report.guild)
  Center("LEADERBOARD")
  if report.since then Center("since " .. date("%b %d, %Y", report.since)) end
  Rule("=")
  if #report.people == 0 then Center("nobody gave anything. sweating.") end
  -- a part is only there if somebody gave something for it
  Section("gold", "COLD HARD CASH", ns.Money)
  if report.race then Center(report.race) end
  Section("needed", "KEEPS US STOCKED (share of the goals)", function(n) return Percent(n, report.need) end)
  Section("more", "GOODIES (more for the goals)", Items)
  -- not if it's all that whoever is on top gave, that's the same line again
  if report.best and report.best.copper < report.gold[1].gold then
    Next("-")
    Center("JACKPOT")
    Center(ns.Money(report.best.copper) .. " from " .. report.best.who)
  end
  Next("=")
  local pile = "LOOT PILE (not for a goal)"
  Section("coins", pile, ns.Money)
  Section("loot", #report.coins == 0 and pile, Items)
  Next("=")
  local all = {}
  if report.copper > 0 or report.items == 0 then all[1] = ns.Money(report.copper) end
  if report.items > 0 then all[#all + 1] = Items(report.items) end
  Sides("ALL OF US", table.concat(all, " + "))
  Center("keep juicein' the bank")
  Add("```")
  return table.concat(out, "\n")
end

-- always one message. too long? take lines off the longest list
function ns.Leaderboard()
  local report, most = Leaders(), {}
  report.guild = GetGuildInfo("player") or ""
  for _, kind in ipairs(KINDS) do most[kind] = math.min(#report[kind], 50) end -- more than 50 never fit
  while true do
    local text, longest = Board(report, most), "gold"
    for _, kind in ipairs(KINDS) do if most[kind] > most[longest] then longest = kind end end
    if Length(text) <= DISCORD_LIMIT or most[longest] == 0 then return text end
    most[longest] = most[longest] - 1
  end
end

local function Join(rows, separator, lineUp)
  local lines, wide = {}, {}
  for _, row in ipairs(lineUp and rows or {}) do
    for c = 1, #row do wide[c] = math.max(wide[c] or 0, Length(tostring(row[c]))) end
  end
  for i, row in ipairs(rows) do
    local cells = {}
    for c = 1, #row do
      local cell = tostring(row[c]):gsub("[|\t\r\n]", " ")
      if separator == "," and cell:find('[",]') then cell = '"' .. cell:gsub('"', '""') .. '"' end
      cells[c] = lineUp and cell .. (" "):rep(wide[c] - Length(cell)) or cell
    end
    lines[i] = table.concat(cells, separator)
  end
  return table.concat(lines, "\n")
end

-- tabs paste into Google Sheets or Excel. also returns it lined up, for the preview
function ns.LeaderSheet(csv)
  local report = Leaders()
  local rows = {
    { "Name", "Gold", "Needed items", "Share of goals", "More items", "Gold (no goal)", "Items (no goal)" },
  }
  local function Gold(n) return n > 0 and ("%.4f"):format(n / 10000) or "" end
  local function Number(n) return n > 0 and n or "" end
  for _, p in ipairs(report.people) do
    rows[#rows + 1] = { p.name, Gold(p.gold), Number(p.needed),
      p.needed > 0 and ("%.1f%%"):format(p.needed / report.need * 100) or "", Number(p.more), Gold(p.coins),
      Number(p.loot) }
  end
  return Join(rows, csv and "," or "\t"), Join(rows, "  ", true)
end
