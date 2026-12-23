-- the discord report, the copy/paste sheets, and the export that the desktop script picks up
local _, ns = ...

local DISCORD_LIMIT = 2000
local MAX_ITEMS = 12
local WIDTH = 34 -- wider than this and a phone wraps it

local function Today() local d = date("*t") return time({ year = d.year, month = d.month, day = d.day, hour = 0 }) end
local function Day(t) return date("%b %d, %Y", t) end
local RANGES = {
  today = { since = Today, title = function() return Day(time()) end },
  week = { since = function() return time() - 7 * 86400 end, title = function(since) return Day(since) .. " to " .. Day(time()) end },
  all = { since = function() return 0 end, title = function() return "from the start to " .. Day(time()) end },
}

local function Length(s) return strlenutf8 and strlenutf8(s) or #s end
local function Cut(s)
  if Length(s) <= WIDTH then return s end
  return s:sub(1, WIDTH - 2):gsub("[\192-\255][\128-\191]*$", "") .. ".." -- don't leave half an é
end

-- add rows up per item, highest amount first. returns the list and the total.
-- field says which amount: "gross" is what the buyer paid, "net" is after the cut
local function PerItem(rows, field)
  local byName, list, total = {}, {}, 0
  for _, r in ipairs(rows) do
    local item = byName[r.name]
    if not item then
      item = { name = r.name, qty = 0, amount = 0 }
      byName[r.name] = item
      list[#list + 1] = item
    end
    item.qty, item.amount, total = item.qty + r.qty, item.amount + r[field], total + r[field]
  end
  table.sort(list, function(a, b) if a.amount ~= b.amount then return a.amount > b.amount end return a.name < b.name end)
  return list, total
end

local function ItemsSold(side, guildKey, since)
  local rows = {}
  for _, r in ipairs(ns.db.journal) do
    if r.side == side and not r.struck and (side ~= "guild" or r.guild == guildKey) and r.t >= since and (r.type == "Sale" or r.type == "Vendored") then
      rows[#rows + 1] = r
    end
  end
  return (PerItem(rows, "gross"))
end

-- what each donor's items made for the guild, after cuts and lost deposits, in the
-- period and in all. adds up to the guild's profit: UNKNOWN takes the rest.
-- { { name, now, all, items = what sold in the period } }, best of the period first
local UNKNOWN = "Unknown"
local function DonorTotals(guildKey, since)
  local byName, list = {}, {}
  for _, r in ipairs(ns.db.journal) do
    if r.side == "guild" and not r.struck and r.guild == guildKey and (r.type == "Sale" or r.type == "Vendored" or (r.fee or 0) > 0) then
      local name = ns.ShortName(r.donor) or UNKNOWN
      local d = byName[name]
      if not d then
        d = { name = name, now = 0, all = 0, sold = {} }
        byName[name] = d
        list[#list + 1] = d
      end
      d.all = d.all + (r.net or 0)
      if r.t >= since then
        d.now = d.now + (r.net or 0)
        if r.type ~= "Lost deposit" and r.qty > 0 then d.sold[#d.sold + 1] = r end
      end
    end
  end
  for _, d in ipairs(list) do d.items = PerItem(d.sold, "net") end
  table.sort(list, function(a, b)
    if (a.name == UNKNOWN) ~= (b.name == UNKNOWN) then return b.name == UNKNOWN end
    if a.now ~= b.now then return a.now > b.now end
    if a.all ~= b.all then return a.all > b.all end
    return a.name < b.name
  end)
  return list
end

-- a receipt for Discord, in a code block so it lines up. always fits in one message
function ns.DiscordReport(rangeName, side)
  side = side or "guild"
  local range = RANGES[rangeName] or RANGES.week
  local since = range.since()
  local guildKey = ns.GuildKey()
  if side == "guild" and not guildKey then return "You're not in a guild." end
  local t = ns.Totals(side, guildKey, since)
  local items = ItemsSold(side, guildKey, since)
  local pending, open = ns.OpenAuctions(side, guildKey)
  local _, inTheMail = PerItem(pending, "net")
  local listed, listedTotal = PerItem(open, "net")
  local donors = side == "guild" and DonorTotals(guildKey, since) or {}
  local everyDonor = ns.db.settings.reportDonors

  local out
  local function Add(s) out[#out + 1] = s end
  local function Rule(c) Add(c:rep(WIDTH)) end
  local function Center(s) s = Cut(s) Add((" "):rep(math.floor((WIDTH - Length(s)) / 2)) .. s) end
  -- label on the left, gold on the right. a long label gets its own line, like on a real one
  local function Line(label, copper)
    local gold = ns.Money(copper)
    local gap = WIDTH - Length(label) - #gold
    if gap < 1 then
      Add(Cut(label))
      label, gap = "", WIDTH - #gold
    end
    Add(label .. (" "):rep(gap) .. gold)
  end
  local function Items(list, most)
    for i = 1, math.min(most, #list) do Line(("%dx %s"):format(list[i].qty, list[i].name), list[i].amount) end
    local rest = 0
    for i = most + 1, #list do rest = rest + list[i].amount end
    if #list > most then Line(("+ %d more"):format(#list - most), rest) end
  end

  -- sorted by name and not by amount. this is a thank you, not a leaderboard
  local function BigUps(most, withItems)
    local shown, more, unsold = {}, { n = 0, now = 0 }, { n = 0, now = 0 }
    for _, d in ipairs(donors) do
      local into = d.name ~= UNKNOWN and d.all <= 0 and unsold or #shown >= most and more
      if into then into.n, into.now = into.n + 1, into.now + d.now else shown[#shown + 1] = d end
    end
    table.sort(shown, function(a, b)
      if (a.name == UNKNOWN) ~= (b.name == UNKNOWN) then return b.name == UNKNOWN end
      return a.name < b.name
    end)
    Rule("-")
    Center("BIG UPS TO")
    for _, d in ipairs(shown) do
      Line(d.name == UNKNOWN and "no idea who" or d.name, d.now)
      if withItems then
        for i = 1, math.min(3, #d.items) do Add(Cut(("  %dx %s"):format(d.items[i].qty, d.items[i].name))) end
        if #d.items > 3 then Add(("  + %d more"):format(#d.items - 3)) end
      end
      if d.all ~= d.now then Add("  " .. ns.Money(d.all) .. " all time") end
    end
    if more.n > 0 then Line(("+ %d more"):format(more.n), more.now) end
    if unsold.now ~= 0 then Line("not sold yet", unsold.now) end
    if since > 0 then Line("all of us, all time", ns.Totals(side, guildKey).net) end
  end

  local function Names()
    local names = {}
    for _, d in ipairs(donors) do if #d.items > 0 and d.name ~= UNKNOWN then names[#names + 1] = d.name end end
    table.sort(names)
    if #names == 0 or #names > 15 then return end
    Rule("-")
    Center("BIG UPS TO")
    for _, name in ipairs(names) do Center(name) end
  end

  local function Build(maxItems, maxDonors, withItems, maxListed)
    out = { "```" }
    Center("SWEATY GUILD ACCOUNTANT")
    Center(side == "guild" and guildKey or "my own stuff")
    Center(range.title(since))
    Rule("=")
    if #items == 0 then Center("nothing sold. sweating.") end
    Items(items, maxItems)
    Rule("-")
    if t.gross > 0 then Line("auction house", t.gross) end
    if t.vendored > 0 then Line("vendor", t.vendored) end
    if t.cut > 0 then Line("auction house cut", -t.cut) end
    if t.fees > 0 then Line("lost deposits", -t.fees) end
    Rule("-")
    Line(side == "guild" and "GUILD MADE" or "I MADE", t.net)
    if side == "guild" then
      local owed = ns.OwedToGuild()
      if t.paid > 0 then Line("paid to the bank", t.paid) end
      if owed > 0 then Line("still owe the bank", owed) end
      if owed < 0 then Line("the bank owes me", -owed) end
    end
    if inTheMail > 0 or #listed > 0 then
      Rule("-")
      Center("NOT COUNTED YET")
      if inTheMail > 0 then Line("sold, gold's in the mail", inTheMail) end
      if #listed > 0 then
        Add("still up for sale:")
        if maxListed > 0 then Items(listed, maxListed) end
        Line("if it all sells", listedTotal)
      end
    end
    if everyDonor and #donors > 0 then BigUps(maxDonors, withItems) else Names() end
    Rule("=")
    Center("no refunds. keep adding garbage.")
    Add("```")
    return table.concat(out, "\n")
  end

  -- too long for one message? shorten the item lists, then drop what each donor
  -- gave, then the smaller donors
  local n, people, withItems, up = MAX_ITEMS, #donors, true, MAX_ITEMS
  local text = Build(n, people, withItems, up)
  while Length(text) > DISCORD_LIMIT do
    if up > 3 and up >= n then up = up - 1
    elseif n > (everyDonor and 5 or 0) then n = n - 1
    elseif everyDonor and withItems then withItems = false
    elseif everyDonor and people > 1 then people = people - 1
    elseif up > 0 then up = up - 1
    else break end
    text = Build(n, people, withItems, up)
  end
  return text
end

-- sheets
-- a sheet is a list of rows. the header row marks column types for the desktop
-- script: "~g" gold, "~i" whole number, nothing for text

local function Gold(copper)
  if not copper then return "" end
  if copper == 0 then copper = 0 end -- turns -0 into 0
  return ("%.4f"):format(copper / 10000)
end
local function Stamp(t) return date("%Y-%m-%d %H:%M", t) end

local function JournalSheet(side, guildKey)
  local rows = { { "Date", "What", "Item", "Qty~i", "Sale price~g", "AH cut~g", "Lost deposit~g", "Net~g", "Paid to guild~g",
    "Vendor price each~g", "Donated by", "Note", "Character", "Listed at each~g", "Deposit held~g", "Listed for" } }
  for _, r in ipairs(ns.db.journal) do
    if r.side == side and (side ~= "guild" or r.guild == guildKey) then
      -- struck rows keep their place without amounts, so the columns still add up
      local g = r.struck and {} or r
      rows[#rows + 1] = { Stamp(r.t), (r.struck and "Struck: " or "") .. r.type, r.name, r.qty, Gold(g.gross), Gold(g.cut), Gold(g.fee), Gold(g.net), Gold(g.paid),
        Gold(g.vendor), ns.ShortName(r.donor) or "", r.note or "", ns.ShortName(r.char) or "",
        Gold(g.unit), Gold(g.deposit), r.hours and ("%dh"):format(r.hours) or "" }
    end
  end
  return rows
end

local function LotStatus(lot)
  if lot.listed > 0 then return "On auction house" end
  if lot.hand > 0 then return "To sell" end
  if lot.sold + lot.vendored > 0 then return "Sold" end
  return "Returned"
end

local function ItemsSheet(guild)
  local rows = { { "Taken", "Item", "Status", "Qty taken~i", "Qty sold~i", "Listings~i", "Sales~g", "AH cut~g", "Lost deposits~g", "Profit~g",
    "Vendor would pay~g", "Better than vendor~g", "Donated by" } }
  for _, lot in ipairs(guild.lots) do
    local profit = lot.gross - lot.cut - lot.fees
    local done = lot.sold + lot.vendored
    local vendor = lot.vendor * done
    rows[#rows + 1] = { Stamp(lot.t), lot.name, LotStatus(lot), lot.taken, done, lot.tries, Gold(lot.gross), Gold(lot.cut), Gold(lot.fees),
      Gold(profit), Gold(vendor), done > 0 and Gold(profit - vendor) or "", ns.ShortName(lot.donor) or "" }
  end
  return rows
end

local function DonorsSheet(guildKey)
  local rows = { { "Donor", "Last 7 days~g", "All time~g" } }
  for _, d in ipairs(DonorTotals(guildKey, RANGES.week.since())) do rows[#rows + 1] = { d.name, Gold(d.now), Gold(d.all) } end
  return rows
end

local WHAT = { deposit = "Deposited", withdraw = "Withdrew", move = "Moved", repair = "Repairs", withdrawForTab = "Withdrew to buy a tab",
  buyTab = "Bought a tab", depositSummary = "Guild reward", buyRename = "Guild rename", refundRename = "Guild rename refund" }

-- everything the guild bank's own log told us, newest first
local function BankSheet(guild)
  local rows, list = { { "Date (to the hour)", "Who", "What", "Item", "Qty~i", "Tab", "Moved from", "Moved to" } }, {}
  local function Tab(i) return i and (guild.tabs[i] or "Tab " .. i) or "" end
  for tab, log in pairs(guild.log or {}) do
    for i, r in ipairs(log) do list[#list + 1] = { r = r, tab = tab, i = i } end
  end
  table.sort(list, function(a, b)
    if a.r.t ~= b.r.t then return a.r.t > b.r.t end
    if a.tab ~= b.tab then return a.tab < b.tab end
    return a.i > b.i
  end)
  for _, e in ipairs(list) do
    local r = e.r
    local moved = r.kind == "move"
    rows[#rows + 1] = { Stamp(r.t), ns.ShortName(r.name) or "Unknown", WHAT[r.kind] or r.kind, ns.ItemName(r.link) or r.key and "Item " .. r.key or "Unknown",
      r.qty or "", Tab(e.tab), moved and Tab(r.from) or "", moved and Tab(r.to) or "" }
  end
  return rows
end

local function BankMoneySheet(guild)
  local rows = { { "Date (to the hour)", "Who", "What", "Amount~g" } }
  for i = #(guild.moneyLog or {}), 1, -1 do
    local r = guild.moneyLog[i]
    rows[#rows + 1] = { Stamp(r.t), ns.ShortName(r.name) or "Unknown", WHAT[r.kind] or r.kind, Gold(r.amount) }
  end
  return rows
end

local function SummarySheet(side, guildKey, title)
  local all, week = ns.Totals(side, guildKey), ns.Totals(side, guildKey, RANGES.week.since())
  local rows = { { title, "Last 7 days~g", "All time~g" } }
  local function Add(label, f) rows[#rows + 1] = { label, Gold(f(week)), Gold(f(all)) } end
  Add("Sold on the auction house", function(t) return t.gross end)
  Add("Sold to a vendor", function(t) return t.vendored end)
  Add("Auction house cut", function(t) return -t.cut end)
  Add("Deposits lost on unsold listings", function(t) return -t.fees end)
  Add("Profit", function(t) return t.net end)
  if side == "guild" then
    Add("Paid into the guild bank", function(t) return t.paid end)
    rows[#rows + 1] = { "Still to be paid in", "", Gold(all.net - all.paid) }
  end
  return rows
end

local function Join(rows, separator)
  local lines = {}
  for i, row in ipairs(rows) do
    local cells = {}
    for c = 1, #row do cells[c] = tostring(row[c]):gsub("[|\t\r\n]", " ") end
    lines[i] = table.concat(cells, separator)
  end
  return lines
end

-- tab separated, so it pastes straight into Google Sheets or Excel
function ns.SheetText(side)
  local rows = JournalSheet(side, ns.GuildKey())
  for i, name in ipairs(rows[1]) do rows[1][i] = name:gsub("~g", " (gold)"):gsub("~i", "") end
  return table.concat(Join(rows, "\t"), "\n")
end

-- addons can't write files, but the game saves this table on logout or /reload.
-- SweatyGuildAccountant_Data/Tools/Export ledger.cmd turns it into spreadsheets.
-- it's one flat list of lines: "#book|file", "#sheet|name", then its rows, and
-- "#text|file" followed by the lines of a Discord report
function ns.BuildExport()
  local out = {}
  local function Book(file, sheets)
    out[#out + 1] = "#book|" .. file
    for _, s in ipairs(sheets) do
      out[#out + 1] = "#sheet|" .. s[1]
      for _, line in ipairs(Join(s[2], "|")) do out[#out + 1] = line end
    end
  end
  local names = {}
  for guildKey in pairs(ns.db.guilds) do names[#names + 1] = guildKey end
  table.sort(names)
  for _, guildKey in ipairs(names) do
    local guild = ns.db.guilds[guildKey]
    if #guild.lots > 0 or #(guild.struck or {}) > 0 or next(guild.log or {}) then
      Book(guildKey .. " guild ledger", {
        { "Summary", SummarySheet("guild", guildKey, guild.name) },
        { "Items", ItemsSheet(guild) },
        { "Ledger", JournalSheet("guild", guildKey) },
        { "Donors", DonorsSheet(guildKey) },
        { "Bank items", BankSheet(guild) },
        { "Bank gold", BankMoneySheet(guild) },
      })
    end
  end
  Book("My personal ledger", {
    { "Summary", SummarySheet("personal", nil, "My own auctions") },
    { "Ledger", JournalSheet("personal") },
  })
  local function Text(file, text)
    out[#out + 1] = "#text|" .. file
    for line in (text .. "\n"):gmatch("(.-)\n") do out[#out + 1] = line end
  end
  if ns.GuildKey() and ns.db.guilds[ns.GuildKey()] then
    local today = date("%Y-%m-%d")
    Text(today .. " Discord report, today", ns.DiscordReport("today"))
    Text(today .. " Discord report, last 7 days", ns.DiscordReport("week"))
  end
  return out
end

ns.On("PLAYER_LOGOUT", function() SweatyGuildAccountantExport = ns.BuildExport() end)
