-- the Discord report, the sheets to copy, and the export the desktop script picks up
local _, ns = ...

local WEEK = 7 * 86400
local DISCORD_LIMIT = 2000
local WIDTH = 38 -- a phone wraps it at about 40

local function Day(t) return date("%b %d, %Y", t) end

-- Windows says "Pacific Standard Time", a Mac says PST. anywhere else it's hours from UTC
local US_ZONES = { Pacific = "P", Mountain = "M", Central = "C", Eastern = "E" }
local function Zone()
  local name, now = date("%Z"), time()
  local zone, kind = name:match("^(%a+) ([SD])%a+ Time$")
  if US_ZONES[zone] then return US_ZONES[zone] .. kind .. "T" end
  if name:find("^%u%u%u%u?$") then return name end
  local utc = date("!*t", now)
  utc.isdst = date("*t", now).isdst
  local minutes = (now - time(utc)) / 60
  if minutes == 0 then return "UTC" end
  local h, m = math.floor(math.abs(minutes) / 60), math.abs(minutes) % 60
  return "UTC" .. (minutes < 0 and "-" or "+") .. h .. (m > 0 and ":" .. m or "")
end

-- when it starts, and what it's called
local function Range(name)
  if name == "today" then
    local d = date("*t")
    return time({ year = d.year, month = d.month, day = d.day, hour = 0 }), Day(time())
  end
  if name == "all" then return 0, "from the start to " .. Day(time()) end
  local hours = name:match("^(%d+)h$")
  if hours then return time() - hours * 3600, ("last %d hours, %s"):format(hours, Day(time())) end
  local since = time() - WEEK
  return since, Day(since) .. " to " .. Day(time())
end

local function Length(s) return select(2, s:gsub("[^\128-\191]", "")) end -- characters, not bytes
local function Cut(s, width)
  if Length(s) <= width then return s end
  repeat s = s:gsub("[^\128-\191][\128-\191]*$", "") until Length(s) <= width - 3
  return s:gsub(" +$", "") .. "..."
end

-- the total's big digits, 0 to 9. a code block has one font size, so they're drawn
local BIG = {
  { "▄▄▄", "▄▄ ", "▄▄▄", "▄▄▄", "▄ ▄", "▄▄▄", "▄▄▄", "▄▄▄", "▄▄▄", "▄▄▄" },
  { "█ █", " █ ", "▄▄█", "▄▄█", "█▄█", "█▄▄", "█▄▄", "  █", "█▄█", "█▄█" },
  { "█▄█", "▄█▄", "█▄▄", "▄▄█", "  █", "▄▄█", "█▄█", "  █", "█▄█", "▄▄█" },
}
local function BigMoney(copper)
  local lines = {}
  for i, row in ipairs(BIG) do
    lines[i] = ns.Money(copper):gsub(".", function(c)
      if tonumber(c) then return row[c + 1] .. " " end
      if c == "-" then return i == 2 and "▄▄ " or "   " end
      if c == " " then return "  " end
      return i == 3 and c or " "
    end)
  end
  local width = Length(lines[3])
  if width > WIDTH then return BigMoney(copper - math.fmod(copper, 10000)) end -- that much gold, no room for silver
  for i, line in ipairs(lines) do lines[i] = (" "):rep(math.floor((WIDTH - width) / 2)) .. line:gsub(" +$", "") end
  return lines
end

-- add rows up per item, highest amount first. returns the list and the total
-- field = which amount: "gross" is what the buyer paid, "net" is after the cut. Name(row) = add up by that instead
local function PerItem(rows, field, Name)
  local byName, list, total = {}, {}, 0
  for _, r in ipairs(rows) do
    local name = Name and Name(r) or r.name
    local item = byName[name]
    if not item then
      item = { name = name, qty = 0, amount = 0 }
      byName[name] = item
      list[#list + 1] = item
    end
    item.qty, item.amount, total = item.qty + r.qty, item.amount + r[field], total + r[field]
  end
  table.sort(list, function(a, b)
    if a.amount ~= b.amount then return a.amount > b.amount end
    return a.name < b.name
  end)
  return list, total
end

local function IsSale(r) return r.type == "Sale" or r.type == "Vendored" end

local function Sales(side, books, since)
  local rows = {}
  for _, r in ipairs(ns.db.journal) do
    if ns.InBooks(r, side, books) and IsSale(r) and not r.struck and r.t >= since then rows[#rows + 1] = r end
  end
  return rows
end

-- what each donor's items made for the guild, after cuts and lost deposits. adds up to the guild's profit:
-- UNKNOWN takes the rest. { { name, now = since then, all, sold = anything since then } }, best first
local UNKNOWN = "Unknown"
local function DonorTotals(guildKey, since)
  local byName, list, WholeName = {}, {}, ns.WholeNames(guildKey)
  for _, r in ipairs(ns.db.journal) do
    if ns.InBooks(r, "guild", guildKey) and not r.struck and (IsSale(r) or (r.fee or 0) > 0) then
      local name = WholeName(r.donor) or UNKNOWN
      local d = byName[name]
      if not d then
        d = { name = name, now = 0, all = 0 }
        byName[name] = d
        list[#list + 1] = d
      end
      d.all = d.all + (r.net or 0)
      if r.t >= since then
        d.now = d.now + (r.net or 0)
        d.sold = d.sold or IsSale(r)
      end
    end
  end
  table.sort(list, function(a, b)
    if a.now ~= b.now then return a.now > b.now end
    if a.all ~= b.all then return a.all > b.all end
    return a.name < b.name
  end)
  return list
end

-- on the auction house, or at a vendor if that's more
local function Worth(link)
  local worth = ns.Worth(link)
  return math.max(worth.real or 0, worth.vendor)
end

-- what every tab you can see is worth. { { name, value } }, total
local function BankWorth()
  local tabs, total = {}, 0
  for i, t in ipairs(ns.BankTabs()) do
    local value = 0
    for slot = 1, ns.SLOTS do
      local _, qty, _, link = ns.BankSlot(t.tab, slot)
      if link then value = value + (qty or 1) * Worth(link) end
    end
    tabs[i], total = { name = t.name, value = value }, total + value
  end
  return tabs, total
end

-- there's no price until the game has loaded the item, so ask for them early
ns.On("PLAYER_LOGIN", function()
  for _, guild in pairs(ns.db.guilds) do
    for _, tab in pairs(guild.bank) do
      for _, item in pairs(tab.items) do ns.VendorPrice(item[1]) end
    end
    for _, log in pairs(guild.log) do
      for _, r in ipairs(log) do if r.link then ns.VendorPrice(r.link) end end
    end
  end
end)

local out -- the receipt's lines so far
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

local function Line(label, copper) Sides(label, ns.Money(copper)) end

-- best first, so what doesn't fit is the small stuff
local function List(rows, most, Label)
  local rest = 0
  for i, row in ipairs(rows) do
    local amount = row.amount or row.now
    if i <= most then Line(Label(row, i), amount) else rest = rest + amount end
  end
  if #rows > most then Line(("    + %d more"):format(#rows - most), rest) end
end
local function Item(item) return ("%3d %s"):format(item.qty, item.name) end
local function Donor(d) return "* " .. (d.name == UNKNOWN and "no idea who" or d.name) end

local function InTransit(report, most)
  Rule("-")
  Center("IN TRANSIT (AH)")
  if #report.listed > 0 then
    Sides("QTY ITEM", "AMOUNT")
    List(report.listed, most.listed, Item)
    Line("if it all sells", report.listedTotal)
  end
  if report.inTheMail > 0 then Line("sold, in the mail", report.inTheMail) end
end

local function InTheBank(report)
  local seen = ns.LastLook()
  Rule("-")
  Center("IN THE GUILD BANK")
  if seen and Day(seen) ~= Day(time()) then Center("last seen " .. Day(seen)) end
  Sides("TAB", "WORTH")
  for _, t in ipairs(report.bank) do Line(t.name, t.value) end
  Line("all of it", report.bankTotal)
end

local function Total(report)
  local t, sold = report.totals, #report.items > 0
  local toll = t.cut + t.fees
  Rule("=")
  if t.gross > 0 and t.vendored > 0 then
    Line("Auction House", t.gross)
    Line("Vendor", t.vendored)
  end
  if sold then Line("SUBTOTAL", t.gross + t.vendored) end
  if toll > 0 then Line("Troll Toll (AH fees)", -toll) end
  if sold or toll > 0 then Rule("=") end
  Center("TOTAL")
  for _, line in ipairs(BigMoney(t.net)) do Add(line) end
  Add("")
  Rule("=")
  Line(report.guildKey and "GUILD MADE" or "I MADE", t.net)
  if report.guildKey then
    local owed = ns.OwedToGuild()
    if t.paid > 0 then Line("paid the homies", t.paid) end
    if t.paid < 0 then Line("the homies paid me", -t.paid) end
    if owed > 0 then Line("still owe the homies", owed) end
    if owed < 0 then Line("the homies owe me", -owed) end
  end
end

-- most = how many { items, listed, donors, sellers } to show
local function Receipt(report, most)
  out = { "```" }
  Center("SWEATY GUILD ACCOUNTANT")
  Center(report.guildKey or "my own stuff")
  Center(report.title)
  Add("")
  Sides("CASHIER: " .. (ns.ShortName(UnitName("player")) or "?"), date("%I:%M %p ") .. Zone())
  Rule("=")
  if #report.items == 0 then
    Center("nothing sold. sweating.")
  else
    Sides("QTY ITEM", "AMOUNT")
    List(report.items, most.items, Item)
  end
  if report.inTheMail > 0 or #report.listed > 0 then InTransit(report, most) end
  if #report.bank > 0 then InTheBank(report) end
  if report.thanks then
    Rule("-")
    Center("BIG UPS TO")
    List(report.donors, most.donors, Donor)
  end
  if #report.sellers > 0 then
    Rule("-")
    Center("WHO DID THE SELLING")
    List(report.sellers, most.sellers, Item)
  end
  Total(report)
  Rule("=")
  local sold = 0
  for _, item in ipairs(report.items) do sold = sold + item.qty end
  Center("# ITEMS SOLD " .. sold)
  Center("no refunds. keep juicein' the bank")
  Add("```")
  return table.concat(out, "\n")
end

-- leaders first, then a list for every way to help
local function Board(report, most)
  local function Place(row, i) return ("%2d %s"):format(i, row.name) end
  local function Section(list, title)
    if #report[list] == 0 then return end
    Rule("-")
    Center(title)
    List(report[list], most[list], Place)
  end
  out = { "```" }
  Center("SWEATY GUILD ACCOUNTANT")
  Center(report.guildKey)
  Center("LEADERBOARD")
  Center(report.title or "since " .. Day(report.since))
  Rule("=")
  if #report.all == 0 then
    Center("nobody gave anything. sweating.")
  else
    Center("THE SWEATIEST")
    Sides(" # GOLD + SOLD + ITEMS NOT SOLD", "TOTAL")
    List(report.all, most.all, Place)
  end
  if report.race then Center(report.race) end
  Section("week", "HOT THIS WEEK (last 7 days)")
  Section("gold", "COLD HARD CASH (in - out, no repairs)")
  Section("made", "MONEY MAKERS (sold, after AH fees)")
  if report.unknown > 0 then Line(" - no idea who", report.unknown) end
  Section("stock", "KEEPS US STOCKED (not sold, AH price)")
  if report.best then
    Rule("-")
    Center("JACKPOT")
    Center(report.best.name)
    Center(ns.Money(report.best.net) .. " from " .. ns.ShortName(report.best.donor))
  end
  Rule("=")
  Line("ALL OF US", report.total)
  Center("keep juicein' the bank")
  Add("```")
  return table.concat(out, "\n")
end

-- always one message. too long? take lines off the longest of these lists. the first one can have that many more
local function Fit(Draw, report, lists, extra)
  local most = {}
  for _, list in ipairs(lists) do most[list] = math.min(#report[list], 50) end -- more than 50 never fit
  local function Size(list) return most[list] - (list == lists[1] and extra or 0) end
  while true do
    local text = Draw(report, most)
    local longest = lists[1]
    for _, list in ipairs(lists) do if Size(list) > Size(longest) then longest = list end end
    if Length(text) <= DISCORD_LIMIT or most[longest] == 0 then return text end
    most[longest] = most[longest] - 1
  end
end

-- for everybody: gold, what their stuff sold for, and what the rest is worth
local function Leaders(guildKey, rangeName)
  local since, title = Range(rangeName)
  local always, week = since == 0, time() - WEEK
  local from = always and week or since -- what counts as lately
  local report = { guildKey = guildKey, title = not always and title or nil,
    all = {}, week = {}, gold = {}, made = {}, stock = {}, unknown = 0 }
  local function Give(list, name, amount)
    if amount <= 0 then return end
    list = report[list]
    if not list[name] then
      list[name] = { name = name, amount = 0 }
      list[#list + 1] = list[name]
    end
    list[name].amount = list[name].amount + amount
  end
  local function Count(list, name, amount, lately)
    lately = math.min(amount, lately)
    if not always then amount = lately end
    Give(list, name, amount)
    Give("all", name, amount)
    Give("week", name, lately)
  end

  local gold, goldSince = ns.GoldGifts(0)
  local lately = ns.GoldGifts(from)
  for name, amount in pairs(gold) do Count("gold", name, amount, lately[name] or 0) end
  for _, d in ipairs(DonorTotals(guildKey, from)) do
    if d.name ~= UNKNOWN then Count("made", d.name, d.all, d.now) else report.unknown = always and d.all or d.now end
  end
  local items, itemsSince = ns.ItemGifts(from)
  for _, i in ipairs(items) do
    local worth = i.qty * Worth(i.link)
    Count("stock", i.name, worth, i.new and worth or 0)
  end
  report.since = math.min(goldSince, itemsSince)
  if not always or report.since > week - WEEK then report.week = {} end -- too much like the first list

  for _, list in ipairs({ "all", "week", "gold", "made", "stock" }) do
    table.sort(report[list], function(a, b)
      if a.amount ~= b.amount then return a.amount > b.amount end
      return a.name < b.name
    end)
  end
  report.total = math.max(0, report.unknown)
  for _, d in ipairs(report.all) do report.total = report.total + d.amount end
  local closest
  for i = 2, math.min(#report.all, 10) do
    local ahead, behind = report.all[i - 1], report.all[i]
    local gap = ahead.amount - behind.amount + 1
    if not closest or gap < closest then
      closest = gap
      report.race = ("%s and %s passes %s"):format(ns.Money(gap), behind.name:match("^%S+"), ahead.name:match("^%S+"))
    end
  end
  for _, r in ipairs(ns.db.journal) do
    if ns.InBooks(r, "guild", guildKey) and IsSale(r) and r.donor and not r.struck and r.t >= since
      and r.net > (report.best and report.best.net or 0) then
      report.best = r
    end
  end
  return report
end

-- a receipt in a code block, so it lines up
function ns.DiscordReport(rangeName, side)
  side = side or "guild"
  local books = ns.Books(side)
  local guildKey = side == "guild" and books or nil
  if side == "guild" and not guildKey then return "You're not in a guild." end
  local since, title = Range(rangeName)
  local pending, open = ns.OpenAuctions(side, books)
  local sales = Sales(side, books, since)
  local report = { guildKey = guildKey, title = title, totals = ns.Totals(side, books, since),
    items = PerItem(sales, "gross"), donors = {}, sellers = {}, bank = {} }
  if guildKey then
    local WholeName = ns.WholeNames(guildKey)
    report.bank, report.bankTotal = BankWorth()
    report.sellers = PerItem(sales, "gross", function(r) return WholeName(r.char) or UNKNOWN end)
  end
  report.listed, report.listedTotal = PerItem(open, "net")
  report.inTheMail = select(2, PerItem(pending, "net"))
  for _, d in ipairs(guildKey and DonorTotals(guildKey, since) or {}) do
    if d.sold then
      table.insert(report.donors, d)
      report.thanks = report.thanks or d.name ~= UNKNOWN
    end
  end
  return Fit(Receipt, report, { "listed", "items", "donors", "sellers" })
end

function ns.DiscordLeaderboard(rangeName)
  local guildKey = ns.Books("guild")
  if not guildKey then return "You're not in a guild." end
  return Fit(Board, Leaders(guildKey, rangeName), { "all", "stock", "made", "gold", "week" }, 15)
end

-- a sheet is a list of rows. the header row marks column types for the desktop script:
-- "~g" gold, "~i" whole number, nothing for text

local function Gold(copper)
  if not copper then return "" end
  if copper == 0 then copper = 0 end -- turns -0 into 0
  return ("%.4f"):format(copper / 10000)
end
local function Stamp(t) return date("%Y-%m-%d %H:%M", t) end

local function JournalSheet(side, books, since)
  local rows = { { "Date", "What", "Item", "Qty~i",
    "Sale price~g", "AH cut~g", "Lost deposit~g", "Net~g", "Paid to guild~g", "Vendor price each~g",
    "Donated by", "Note", "Character", "Listed at each~g", "Deposit held~g", "Listed for" } }
  local WholeName = ns.WholeNames(books)
  for _, r in ipairs(ns.db.journal) do
    if ns.InBooks(r, side, books) and r.t >= (since or 0) and not r.struck then
      rows[#rows + 1] = { Stamp(r.t), r.type, r.name, r.qty,
        Gold(r.gross), Gold(r.cut), Gold(r.fee), Gold(r.net), Gold(r.paid), Gold(r.vendor),
        WholeName(r.donor) or "", r.note or "", ns.ShortName(r.char) or "",
        Gold(r.unit), Gold(r.deposit), r.hours and ("%dh"):format(r.hours) or "" }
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

local function ItemsSheet(guild, guildKey)
  local rows = { { "Taken", "Item", "Status", "Qty taken~i", "Qty sold~i", "Listings~i",
    "Sales~g", "AH cut~g", "Lost deposits~g", "Profit~g",
    "Vendor would pay~g", "Better than vendor~g", "Donated by" } }
  local WholeName = ns.WholeNames(guildKey)
  for _, lot in ipairs(guild.lots) do
    local profit = lot.gross - lot.cut - lot.fees
    local done = lot.sold + lot.vendored
    local vendor = lot.vendor * done
    rows[#rows + 1] = { Stamp(lot.t), lot.name, LotStatus(lot), lot.taken, done, lot.tries,
      Gold(lot.gross), Gold(lot.cut), Gold(lot.fees), Gold(profit),
      Gold(vendor), done > 0 and Gold(profit - vendor) or "", WholeName(lot.donor) or "" }
  end
  return rows
end

local function DonorsSheet(guildKey)
  local rows = { { "Donor", "Last 7 days~g", "All time~g" } }
  for _, d in ipairs(DonorTotals(guildKey, time() - WEEK)) do rows[#rows + 1] = { d.name, Gold(d.now), Gold(d.all) } end
  return rows
end

local function LeaderSheet(guildKey, rangeName)
  local rows = { { "Name", "Gold given~g", "Items sold~g", "Items not sold~g", "Total~g" } }
  local report = Leaders(guildKey, rangeName)
  for _, d in ipairs(report.all) do
    local row = { d.name }
    for i, list in ipairs({ "gold", "made", "stock", "all" }) do
      local gave = report[list][d.name]
      row[i + 1] = Gold(gave and gave.amount)
    end
    rows[#rows + 1] = row
  end
  if report.unknown > 0 then rows[#rows + 1] = { UNKNOWN, "", Gold(report.unknown), "", Gold(report.unknown) } end
  return rows
end

-- the names the guild bank's own log uses
local WHAT = {
  deposit = "Deposited", withdraw = "Withdrew", move = "Moved", repair = "Repairs",
  withdrawForTab = "Withdrew to buy a tab", buyTab = "Bought a tab", depositSummary = "Guild reward",
  buyRename = "Guild rename", refundRename = "Guild rename refund",
}

local function BankSheet(guild)
  local rows = { { "Date (to the hour)", "Who", "What", "Item", "Qty~i", "Tab", "Moved from", "Moved to" } }
  local function Tab(i) return i and (guild.tabs[i] or "Tab " .. i) or "" end
  local lines = {}
  for tab, log in pairs(guild.log) do
    for i, r in ipairs(ns.Lines(log)) do lines[#lines + 1] = { r = r, tab = tab, i = i } end
  end
  table.sort(lines, function(a, b)
    if a.r.t ~= b.r.t then return a.r.t > b.r.t end
    if a.tab ~= b.tab then return a.tab < b.tab end
    return a.i > b.i
  end)
  for _, line in ipairs(lines) do
    local r = line.r
    local moved = r.kind == "move"
    rows[#rows + 1] = { Stamp(r.t), ns.ShortName(r.name) or UNKNOWN, WHAT[r.kind] or r.kind,
      ns.ItemName(r.link) or r.key and "Item " .. r.key or UNKNOWN, r.qty or "",
      Tab(line.tab), moved and Tab(r.from) or "", moved and Tab(r.to) or "" }
  end
  return rows
end

local function BankMoneySheet(guild)
  local rows = { { "Date (to the hour)", "Who", "What", "Amount~g" } }
  local lines = ns.Lines(guild.moneyLog)
  for i = #lines, 1, -1 do
    local r = lines[i]
    rows[#rows + 1] = { Stamp(r.t), ns.ShortName(r.name) or UNKNOWN, WHAT[r.kind] or r.kind, Gold(r.amount) }
  end
  return rows
end

local function SummarySheet(side, books, title)
  local all, week = ns.Totals(side, books), ns.Totals(side, books, time() - WEEK)
  local rows = { { title, "Last 7 days~g", "All time~g" } }
  local function Row(label, field, sign)
    rows[#rows + 1] = { label, Gold(week[field] * (sign or 1)), Gold(all[field] * (sign or 1)) }
  end
  Row("Sold on the auction house", "gross")
  Row("Sold to a vendor", "vendored")
  Row("Auction house cut", "cut", -1)
  Row("Deposits lost on unsold listings", "fees", -1)
  Row("Profit", "net")
  if side == "guild" then
    Row("Paid into the guild bank", "paid")
    rows[#rows + 1] = { "Still to be paid in", "", Gold(all.net - all.paid) }
  end
  return rows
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
  return lines
end

-- the ledger rows behind a receipt, or the leaderboard. with tabs it pastes straight into Google Sheets or Excel.
-- also returns them lined up in columns, for the preview
function ns.SheetText(kind, rangeName, side, csv)
  local books = ns.Books(side)
  if not books then return "You're not in a guild." end
  local rows = kind == "leaderboard" and LeaderSheet(books, rangeName)
    or JournalSheet(side, books, (Range(rangeName)))
  for i, name in ipairs(rows[1]) do rows[1][i] = name:gsub("~g", " (gold)"):gsub("~i", "") end
  return table.concat(Join(rows, csv and "," or "\t"), "\n"), table.concat(Join(rows, "  ", true), "\n")
end

-- { [your character] = true if it's in that guild, false if it was }
function ns.MembersOf(guildKey)
  local members = {}
  for _, r in ipairs(ns.db.journal) do
    if r.guild == guildKey and ns.db.chars[r.char] then members[r.char] = false end
  end
  for char, who in pairs(ns.db.chars) do if who.guild == guildKey then members[char] = not who.left end end
  return members
end

-- how many rows a guild has, or all of it without one, and when the first and last one were
function ns.RowsOf(guildKey)
  local n, first, last = 0, nil, nil
  for _, r in ipairs(ns.db.journal) do
    if not guildKey or r.guild == guildKey then
      n, first, last = n + 1, math.min(first or r.t, r.t), math.max(last or r.t, r.t)
    end
  end
  return n, first, last
end

-- a backup is packed into text. a guild's has nothing of yours or another guild's in it, so you can give it to whoever
-- does the books next. the other kind has everything, and is only for you. the helper puts both in files
local BACKUP = "SweatyGuildAccountant:"

local function Pack(name, all)
  local C = C_EncodingUtil
  all.version, all.t = ns.db.version, time()
  return name .. C.EncodeBase64(C.CompressString(C.SerializeCBOR(all)))
end
local function Unpack(name, text)
  local ok, all = pcall(function()
    local C, code = C_EncodingUtil, text:gsub("%s", ""):match(name .. "([%w+/=]+)")
    return C.DeserializeCBOR(C.DecompressString(C.DecodeBase64(code)))
  end)
  return ok and type(all) == "table" and all or nil
end

-- what you struck is yours, so it isn't in there. to undo a restore there's Goes(row or auction): what the restore
-- changes that isn't the guild's now
local function PackGuild(guildKey, Goes)
  local backup = { guild = guildKey, books = CopyTable(ns.db.guilds[guildKey]), journal = {}, auctions = {},
    seenMail = {}, chars = {}, undo = Goes and true or nil }
  local books = backup.books
  if not Goes then books.struck = {} end
  for _, list in ipairs({ books.hold, books.relist }) do
    for id in pairs(list) do if id:find("^mine:") then list[id] = nil end end
  end
  for char in pairs(ns.MembersOf(guildKey)) do backup.chars[char] = ns.db.chars[char].full end
  -- the mail that's booked goes along, so it isn't booked again: sales by item and gold, and what came back of an
  -- item the guild sold. up to 1.0.4 the rows of one mail didn't say what it sold for, but they have the same time
  local sales, mails, names = {}, {}, {}
  for _, r in ipairs(ns.db.journal) do
    local isGuilds = r.guild == guildKey and (Goes or not r.struck)
    if isGuilds or Goes and Goes(r) then table.insert(backup.journal, r) end
    if r.type == "Sale" then
      local id = table.concat({ r.char, r.name, r.t }, "|")
      mails[id] = mails[id] or { r.char, "sale", r.name, 0 }
      mails[id][4], mails[id].guilds = mails[id][4] + r.gross, mails[id].guilds or isGuilds
      if isGuilds then sales[table.concat({ r.char, "sale", r.name, r.mail or r.gross }, "|")] = true end
    end
  end
  for _, mail in pairs(mails) do if mail.guilds then sales[table.concat(mail, "|")] = true end end
  for _, list in ipairs({ books.lots, books.struck }) do
    for _, lot in ipairs(list) do names[lot.name] = true end
  end
  for _, a in ipairs(ns.db.auctions) do
    if a.guild == guildKey or Goes and Goes(a) then table.insert(backup.auctions, a) end
  end
  for _, seen in ipairs(ns.db.seenMail) do
    local char, name, gross = seen.print:match("^([^|]*)|sale|(.*)|[^|]*|([^|]*)|[^|]*|[^|]*$")
    local back = seen.print:match("^[^|]*|back|.-: (.+)$")
    back = back and back:gsub("%s*%(%d+%)$", "") -- a stack's has how many
    if char and sales[table.concat({ char, "sale", name, gross }, "|")] or names[back] then
      table.insert(backup.seenMail, seen)
    end
  end
  return Pack(BACKUP, backup)
end

-- when you logged in, and copies from before something. those stay what they are when everything is put back
local LEFT_OUT = { login = true, undo = true, undoAll = true, backup = true, trace = true, errors = true }

-- of a guild, or everything without one
function ns.BackupText(guildKey)
  if guildKey then return PackGuild(guildKey) end
  local backup = { all = {}, chars = {} }
  for name, value in pairs(ns.db) do if not LEFT_OUT[name] then backup.all[name] = value end end
  for char, who in pairs(ns.db.chars) do backup.chars[char] = who.full end
  return Pack(BACKUP, backup)
end

-- nil if it isn't a whole one, or from a newer version
function ns.ReadBackup(text)
  local backup = Unpack(BACKUP, text)
  return backup and (backup.books or backup.all) and backup.version <= ns.db.version and backup or nil
end

-- who made it, if that wasn't you
function ns.BackupFrom(backup)
  local names = {}
  for char, full in pairs(backup.chars) do
    if ns.db.chars[char] and ns.db.chars[char].full == full then return nil end
    names[#names + 1] = full
  end
  table.sort(names)
  return table.concat(names, ", ")
end

-- the same for the same row, also when it changed hands since
local function RowID(r) return table.concat({ r.type, r.char, r.t, r.name, r.auction or r.qty }, "|") end
local function CountRows(rows)
  local count = {}
  for _, r in ipairs(rows) do count[RowID(r)] = (count[RowID(r)] or 0) + 1 end
  return count
end

-- a guild's backup leaves alone what's from other guilds, your own, and what you struck. unless it was the guild's when
-- the backup was made, then it goes back to it. returns Stays(row), and the open auctions that aren't in there. those go
-- out of the books with their rows, and the auction house tells us about them again: [character and id] = true
local function LeavesAlone(backup)
  local guildKey, books, theirs = backup.guild, backup.books, ns.BackupFrom(backup)
  local lots, struck, own, count, whole = {}, {}, {}, CountRows(backup.journal), {}
  for _, lot in ipairs(books.lots) do lots[lot.id] = true end
  for _, lot in ipairs(books.struck) do struck[lot.id] = true end
  for _, r in ipairs(backup.journal) do
    if r.own then own[RowID(r) .. r.own] = true end
    if r.type == "Listed" and backup.undo then whole[r.char .. r.auction] = true end
  end
  local again, new = {}, {}
  for _, a in ipairs(backup.auctions) do again[a.char .. a.id] = true end
  for _, a in ipairs(ns.db.auctions) do
    local goes = a.guild == guildKey
    for _, part in ipairs(a.ownGuild == guildKey and not theirs and a.own or {}) do goes = goes or lots[part.lot] end
    if goes and not again[a.char .. a.id] then new[a.char .. a.id] = true end
  end
  local function Stays(r)
    local id = r.type == "Listed" and r.char .. r.auction
    if new[id] or whole[id] then return false end
    if r.guild == guildKey then
      if not r.struck or theirs then return false end
      if r.lot then return not lots[r.lot] and not struck[r.lot] end
      return not count[RowID(r)]
    end
    return theirs or r.ownGuild ~= guildKey or not lots[r.own] and not own[RowID(r) .. r.own]
  end
  return Stays, new
end

-- how many of your rows go away with it, because they aren't in there
function ns.NotInBackup(backup)
  local Stays, count, n = not backup.all and LeavesAlone(backup), CountRows((backup.all or backup).journal), 0
  for _, r in ipairs(ns.db.journal) do
    local yours = r.type == "Listed" and (r.copy or r.side == "personal") -- what's up is still up
    if not Stays or not yours and not Stays(r) then
      local id = RowID(r)
      if (count[id] or 0) > 0 then count[id] = count[id] - 1 else n = n + 1 end
    end
  end
  return n
end

-- the rows with a guild's backup put back, oldest first. what's in both stays where it is
local function MergeRows(backup, Stays)
  local rows, going, at = {}, {}, 1
  for _, r in ipairs(ns.db.journal) do if not Stays(r) then going[#going + 1] = r end end
  local now, count, todo = CountRows(going), CountRows(backup.journal), CountRows(backup.journal)
  local function Next() -- row of the backup
    local r = backup.journal[at]
    local id = RowID(r)
    rows[#rows + 1], at, todo[id] = r, at + 1, todo[id] - 1
    return id
  end
  local function IsOnlyThere(r) return (now[RowID(r)] or 0) == 0 end
  for _, r in ipairs(ns.db.journal) do
    local id = RowID(r)
    if Stays(r) then
      while backup.journal[at] and backup.journal[at].t <= r.t and IsOnlyThere(backup.journal[at]) do Next() end
      rows[#rows + 1] = r
    else
      now[id] = now[id] - 1
      if (count[id] or 0) > 0 then
        count[id] = count[id] - 1
        while todo[id] > 0 and Next() ~= id do end
      end
    end
  end
  while backup.journal[at] do Next() end
  return rows
end

-- the guild's books go back to how they were. everything else stays, and db.undo has what they were until now
local function PutGuildBack(backup)
  local db, guildKey, books = ns.db, backup.guild, backup.books
  local was, theirs = db.guilds[guildKey], ns.BackupFrom(backup)
  local Stays, new = LeavesAlone(backup)
  local again, open, left, whole = {}, {}, {}, {} -- left = units of an auction still up now
  for _, a in ipairs(backup.auctions) do again[a.char .. a.id], whole[a.char .. a.id] = a, true end
  for _, r in ipairs(db.journal) do
    local id = r.auction and r.char .. r.auction
    if id then left[id] = 0 end -- unless it's open
    if id and (r.guild or r.ownGuild) == guildKey then whole[id] = true end
  end
  for _, a in ipairs(db.auctions) do open[a.char .. a.id], left[a.char .. a.id] = true, ns.Remaining(a) end
  if was then
    -- of an auction with the guild's in it, your part goes in there too
    db.undo[guildKey] = { t = time(), text = PackGuild(guildKey, function(it)
      local id = it.id or it.auction
      return it.ownGuild == guildKey or id and whole[it.char .. id] or it.type and not Stays(it)
    end) }
  end

  for _, name in ipairs({ "hold", "relist" }) do
    for id, on in pairs(was and was[name] or {}) do
      if id:find("^mine:") then books[name][id] = on end
    end
  end
  for _, lot in ipairs(was and not theirs and was.struck or {}) do
    if not ns.Find(books.lots, lot.id) and not ns.Find(books.struck, lot.id) then table.insert(books.struck, lot) end
    books.nextLot = math.max(books.nextLot, lot.id + 1)
  end
  if theirs then books.coverDeposits = was and was.coverDeposits end -- that's up to who does the books
  db.journal, db.guilds[guildKey] = MergeRows(backup, Stays), books

  local auctions = {}
  local function Add(a)
    for i = #(a.own or {}), 1, -1 do -- you gave it to the guild later, so nobody knows that batch any more
      if not ns.Find(books.struck, a.own[i].lot) then table.remove(a.own, i) end
    end
    if not theirs then ns.LogListing(a) end
    -- what isn't up any more goes back in hand. that mail is booked already, or goes to somebody else
    local gone = ns.Remaining(a) - (theirs and 0 or left[a.char .. a.id] or ns.Remaining(a))
    if gone > 0 then ns.GiveBack(a, gone) end
    if ns.Remaining(a) > 0 then auctions[#auctions + 1] = a end
    again[a.char .. a.id] = nil
  end
  local function AddUntil(t) -- the ones that are only in the backup
    for _, a in ipairs(backup.auctions) do
      local id = a.char .. a.id
      if again[id] and not open[id] and a.t <= t then Add(a) end
    end
  end
  for _, a in ipairs(db.auctions) do
    local id = a.char .. a.id
    AddUntil(a.t)
    if again[id] then Add(again[id]) elseif not new[id] then auctions[#auctions + 1] = a end
  end
  AddUntil(math.huge)
  db.auctions = auctions
  -- what you struck is as far along as it is now, and the auctions aren't. so count again what's listed
  local lots = {}
  for _, list in ipairs({ books.lots, books.struck }) do
    for _, lot in ipairs(list) do lots[lot.id], lot.hand, lot.listed = lot, lot.hand + lot.listed, 0 end
  end
  local function Count(parts)
    for _, part in ipairs(parts) do
      local lot = lots[part.lot]
      part.left = math.min(part.left, lot.hand)
      lot.hand, lot.listed = lot.hand - part.left, lot.listed + part.left
    end
  end
  for _, a in ipairs(auctions) do
    if a.guild == guildKey then Count(a.parts) end
    if a.ownGuild == guildKey then Count(a.own) end
  end

  local seen = {}
  for _, mail in ipairs(db.seenMail) do seen[mail.print .. mail.expires] = true end
  for _, mail in ipairs(backup.seenMail) do
    if not seen[mail.print .. mail.expires] then table.insert(db.seenMail, mail) end
  end
end

-- into the same table, because the settings menu and the minimap button hold on to theirs
local function Refill(t, from)
  for k in pairs(t) do if from[k] == nil then t[k] = nil end end
  for k, v in pairs(from) do
    if type(v) == "table" and type(t[k]) == "table" then Refill(t[k], v) else t[k] = v end
  end
end

-- all of it, as if you never played since. what sold in the meantime gets booked again if its mail is still there
local function PutAllBack(backup)
  local db, settings = ns.db, ns.db.settings
  db.undoAll = { t = time(), text = ns.BackupText() }
  for name in pairs(db) do if not LEFT_OUT[name] then db[name] = nil end end
  for name, value in pairs(backup.all) do db[name] = value end
  Refill(settings, backup.all.settings)
  db.settings = settings
end

function ns.PutBack(backup)
  if backup.all then PutAllBack(backup) else PutGuildBack(backup) end
  ns.UpdateSave()
  ns.ForgetDonors()
  ns.Changed()
end

-- found a bug? the Debug page packs all we know into text, for whoever has to find it: the save, versions, other
-- addons, errors, prices, and what Selling says. never the keys. it doesn't start like a backup, so nobody restores it
local DEBUG = "SweatyGuildAccountantDebug:"
local KEEP_ERRORS = 10

-- ours of the last two weeks: the ones we kept, and the ones the game or BugGrabber has now. oldest first
local function Errors()
  local list, grabber = {}, BugGrabber and BugGrabber.GetDB and BugGrabber
  local function Add(e)
    local text, t = e.message .. "\n" .. (e.stack or ""), e.t or type(e.time) == "number" and e.time or time()
    if t < time() - 14 * 86400 or not text:find("AddOns/SweatyGuildAccountant/", 1, true) then return end
    for i, was in ipairs(list) do if was.message == e.message then table.remove(list, i) break end end
    local now = not e.session or e.session == grabber:GetSessionId() -- BugGrabber's can be from before an update
    list[#list + 1] = { message = e.message, stack = (e.stack or ""):sub(1, 3000), count = e.count or e.counter, t = t,
      time = type(e.time) == "string" and e.time or nil, version = e.version or now and ns.VERSION or nil }
  end
  local known = { ns.db.errors or {}, grabber and grabber:GetDB() or {},
    ScriptErrorsFrame and ScriptErrorsFrame.errorData or {} }
  -- some of the game's own can't be read by addons
  for _, errors in ipairs(known) do for _, e in ipairs(errors) do pcall(Add, e) end end
  while #list > KEEP_ERRORS do table.remove(list, 1) end
  return list
end
function ns.CountErrors() return #Errors() end

local function About()
  local version, build = GetBuildInfo()
  local about = { version = ns.VERSION, game = version .. " (" .. build .. ")", language = GetLocale(),
    char = ns.Character().full, guild = ns.GuildKey(), rules = ns.RealmType(), width = UIParent:GetWidth(),
    height = UIParent:GetHeight(), scale = UIParent:GetEffectiveScale(), money = GetMoney(), addons = {},
    daylight = DaylightUI ~= nil and ns.db.settings.daylight, helper = SweatyGuildAccountantFeedStatus,
    listings = ns.MarketTime() }
  for i = 1, C_AddOns.GetNumAddOns() do
    if C_AddOns.IsAddOnLoaded(i) then
      about.addons[C_AddOns.GetAddOnInfo(i)] = C_AddOns.GetAddOnMetadata(i, "Version") or "?"
    end
  end
  return about
end

-- what the other addons say about everything you have in your bags, in the guild bank and on Selling
local function Prices(bags)
  local prices, guild = {}, ns.Guild()
  local function Add(link)
    local key = link and ns.ItemKey(link)
    if not key or prices[key] then return end
    prices[key] = { link = link, auctionator = ns.LastScan(link), tsm = ns.LastTSM(key), blizzard = ns.Market(key),
      vendor = ns.VendorPrice(link) }
  end
  for _, item in ipairs(bags) do Add(item[1]) end
  for _, lot in ipairs(guild and guild.lots or {}) do if lot.hand + lot.listed > 0 then Add(lot.link) end end
  for _, look in pairs(guild and guild.bank or {}) do
    for _, item in pairs(look.items or {}) do Add(item[1]) end
  end
  return prices
end

-- if one part of it fails, that's worth knowing too
local function Debug()
  local debug = { all = {}, failed = {}, before = {} }
  local function Part(name, fn, ...)
    local ok, result = pcall(fn, ...)
    if ok then debug[name] = result else debug.failed[name] = tostring(result) end
  end
  for name, value in pairs(ns.db) do
    if type(value) ~= "table" or not value.text and not value.db and name ~= "undo" and name ~= "errors" then
      debug.all[name] = value
    end
  end
  for guildKey, was in pairs(ns.db.undo) do debug.before[guildKey] = was.t end -- when you put a backup back
  Part("errors", Errors)
  Part("about", About)
  Part("bags", function()
    local list, n, links = {}, ns.BagCounts()
    for key, qty in pairs(n) do list[#list + 1] = { links[key], qty } end
    return list
  end)
  Part("prices", Prices, debug.bags or {})
  Part("says", function()
    local list = {}
    for _, row in ipairs(ns.SellList()) do list[#list + 1] = ("%d x %s: %s"):format(row.qty, row.name, row.text) end
    return list
  end)
  return debug
end

-- what you want to know first
local function Intro(debug, short)
  local about, addons, lines = debug.about or {}, {}, {}
  local function Add(text, ...) lines[#lines + 1] = text:format(...) end
  for name, version in pairs(about.addons or {}) do addons[#addons + 1] = name .. " " .. version end
  table.sort(addons)
  Add("Sweaty Guild Accountant %s, %s", tostring(about.version), date("%Y-%m-%d %H:%M", debug.t or time()))
  Add("Game: %s, %s, %s", tostring(about.game), tostring(about.language), tostring(about.rules))
  Add("Character: %s, %s", tostring(about.char), tostring(about.guild or "no guild"))
  Add("Screen: %d x %d at %d%%, %s", about.width or 0, about.height or 0, (about.scale or 0) * 100,
    about.daylight and "DaylightUI's look" or "the game's look")
  Add("Addons: %s", table.concat(addons, ", "))
  for name, why in pairs(debug.failed or {}) do Add("Couldn't get %s: %s", name, why) end
  Add("")
  Add("Errors: %d", #(debug.errors or {}))
  for _, e in ipairs(debug.errors or {}) do
    Add("%sx, last %s, version %s\n%s\n%s", tostring(e.count), e.time or date("%Y-%m-%d %H:%M", e.t),
      tostring(e.version or "?"), e.message, short and "" or e.stack)
  end
  return table.concat(lines, "\n")
end

-- starts with a bit you can read. all in one line, the boxes to copy from and paste in only have one
function ns.DebugText()
  local debug = Debug()
  local text = Pack(DEBUG, debug)
  return Intro(debug, true):gsub("|", ""):gsub("%s*\n%s*", " / ") .. " / " .. text
end

function ns.CopyDebug() ns.CopyText(ns.DebugText(), "Ctrl+C, then paste it in a message or a file.") end

-- of any version. nil if it isn't a whole one
function ns.ReadDebug(text)
  local debug = Unpack(DEBUG, text)
  return debug and debug.all and debug or nil
end

-- what somebody sent you, to read. it doesn't go anywhere else, so it can't end up in your own books
function ns.DebugReport(debug)
  local all, lines = debug.all, { Intro(debug) }
  local function Add(text, ...) lines[#lines + 1] = text:format(...) end
  -- what's broken can be broken in here too
  local function Part(title, fn)
    Add("\n%s", title)
    local ok, why = pcall(fn)
    if not ok then Add("Couldn't read this: %s", tostring(why)) end
  end
  local function Day(t) return date("%b %d, %H:%M", t) end
  local function Changed(now, was, name)
    for k, v in pairs(now) do
      if type(v) == "table" then Changed(v, was and was[k], name .. k .. ".")
      elseif not was or was[k] ~= v then Add("%s%s = %s", name, tostring(k), tostring(v)) end
    end
  end
  Part("Settings they changed:", function() Changed(all.settings, ns.DEFAULTS, "") end)
  Part("Characters:", function()
    for char, who in pairs(all.chars) do
      Add("%s, %s%s", who.full or char, who.guild or "no guild", who.left and " (left)" or "")
    end
  end)
  Part("Guilds:", function()
    for name, guild in pairs(all.guilds) do
      local hand, listed, rows = 0, 0, 0
      for _, lot in ipairs(guild.lots) do hand, listed = hand + lot.hand, listed + lot.listed end
      for _, r in ipairs(all.journal) do if r.guild == name then rows = rows + 1 end end
      Add("%s (%s): %d ledger rows, %d batches, %d to sell, %d listed, %d crossed out", name, guild.rules or "?", rows,
        #guild.lots, hand, listed, #guild.struck)
      -- every unit is somewhere
      for _, lot in ipairs(guild.lots) do
        if lot.hand + lot.listed + lot.sold + lot.returned + (lot.vendored or 0) ~= lot.taken or lot.hand < 0 then
          Add("  Batch %d doesn't add up: %d x %s, %d in hand, %d listed, %d sold, %d back in the bank, %d to a vendor",
            lot.id, lot.taken, lot.name, lot.hand, lot.listed, lot.sold, lot.returned, lot.vendored or 0)
        end
      end
    end
  end)
  Part("Selling says:", function() for _, line in ipairs(debug.says or {}) do Add("%s", line) end end)
  Part("Open auctions:", function()
    for _, a in ipairs(all.auctions) do
      Add("%d x %s for %s each, %s until %s, %d sold, %d the guild's, %s", a.qty, a.name, ns.Money(a.unit), Day(a.t),
        Day(a.ends), a.sold, a.guildQty, a.char)
    end
  end)
  Part("Last 100 ledger rows:", function()
    for i = #all.journal, math.max(1, #all.journal - 99), -1 do
      local r = all.journal[i]
      Add("%s  %s, %s: %d x %s, %s%s", Day(r.t), r.side == "guild" and r.guild or "own", r.type, r.qty or 0,
        r.name or "?", ns.Money(r.net or 0), r.struck and " (crossed out)" or "")
    end
  end)
  return table.concat(lines, "\n")
end

-- addons can't write files, but the game saves this table on logout or /reload, and "Export ledger.cmd" turns
-- it into spreadsheets. it's a flat list of lines: "#book|folder/file", "#sheet|name" and its rows,
-- "#text|folder/file" with the lines of a Discord report, and "#backup|folder/file|time" with a backup. every guild
-- has its own folder, and what's only for you is in this one. no guild can have that name
ns.PRIVATE = "Everything (private)"

function ns.BuildExport()
  local lines = {}
  local function Book(folder, file, sheets)
    lines[#lines + 1] = ("#book|%s/%s"):format(folder, file)
    for _, s in ipairs(sheets) do
      lines[#lines + 1] = "#sheet|" .. s[1]
      for _, line in ipairs(Join(s[2], "|")) do lines[#lines + 1] = line end
    end
  end
  local function Backup(folder, guildKey)
    local n, _, last = ns.RowsOf(guildKey)
    if n == 0 or not ns.HasHelper() then return end
    -- a new file for each day and number of rows, so if books ever go missing, the last good one is still there
    lines[#lines + 1] = ("#backup|%s/Backups/%s, %d rows|%d"):format(folder, date("%Y-%m-%d", last), n, time())
    lines[#lines + 1] = ns.BackupText(guildKey)
  end
  local folders, names = {}, {}
  for guildKey in pairs(ns.db.guilds) do folders[guildKey] = true end
  for char in pairs(ns.db.chars) do folders[ns.BooksOf(char)] = true end
  for name in pairs(folders) do names[#names + 1] = name end
  table.sort(names)
  for _, name in ipairs(names) do
    local guild, own = ns.db.guilds[name], JournalSheet("personal", name)
    if guild and guild.backup then Backup(name, name) end
    if guild and (#guild.lots > 0 or #guild.struck > 0 or next(guild.log)) then
      Book(name, name .. " guild ledger", {
        { "Summary", SummarySheet("guild", name, name) },
        { "Items", ItemsSheet(guild, name) },
        { "Ledger", JournalSheet("guild", name) },
        { "Donors", DonorsSheet(name) },
        { "Bank items", BankSheet(guild) },
        { "Bank gold", BankMoneySheet(guild) },
      })
    end
    if #own > 1 then
      Book(ns.PRIVATE, "My personal ledger, " .. name, {
        { "Summary", SummarySheet("personal", name, "My own auctions") },
        { "Ledger", own },
      })
    end
  end
  if ns.db.settings.backup then Backup(ns.PRIVATE) end
  local function Text(file, text)
    lines[#lines + 1] = ("#text|%s/%s"):format(ns.GuildKey(), file)
    for line in (text .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = line end
  end
  if ns.db.guilds[ns.GuildKey() or ""] then
    local today = date("%Y-%m-%d")
    Text(today .. " Discord report, today", ns.DiscordReport("today"))
    Text(today .. " Discord report, last 7 days", ns.DiscordReport("week"))
    Text(today .. " Discord leaderboard", ns.DiscordLeaderboard("all"))
  end
  return lines
end

ns.On("PLAYER_LOGOUT", function()
  SweatyGuildAccountantExport = ns.BuildExport()
  -- BugGrabber keeps them itself, the game forgets them
  local errors = not BugGrabber and Errors()
  ns.db.errors = errors and errors[1] and errors or nil
end)
