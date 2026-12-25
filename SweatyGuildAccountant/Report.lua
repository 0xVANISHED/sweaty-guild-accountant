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
-- field = which amount: "gross" is what the buyer paid, "net" is after the cut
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
  table.sort(list, function(a, b)
    if a.amount ~= b.amount then return a.amount > b.amount end
    return a.name < b.name
  end)
  return list, total
end

local function IsSale(r) return r.type == "Sale" or r.type == "Vendored" end

local function ItemsSold(side, books, since)
  local rows = {}
  for _, r in ipairs(ns.db.journal) do
    if ns.InBooks(r, side, books) and IsSale(r) and not r.struck and r.t >= since then rows[#rows + 1] = r end
  end
  return (PerItem(rows, "gross"))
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

local function NotCounted(report, most)
  Rule("-")
  Center("NOT COUNTED YET")
  if #report.listed > 0 then
    Sides("QTY ITEM", "AMOUNT")
    List(report.listed, most.listed, Item)
    Line("    if it all sells", report.listedTotal)
  end
  if report.inTheMail > 0 then Line("    sold, in the mail", report.inTheMail) end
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

-- most = how many { items, listed, donors } to show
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
  if report.inTheMail > 0 or #report.listed > 0 then NotCounted(report, most) end
  if #report.bank > 0 then InTheBank(report) end
  if report.thanks then
    Rule("-")
    Center("BIG UPS TO")
    List(report.donors, most.donors, Donor)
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

local function Board(report, most)
  local function Place(row, i) return ("%2d %s"):format(i, row.name) end
  out = { "```" }
  Center("SWEATY GUILD ACCOUNTANT")
  Center(report.guildKey)
  Center("LEADERBOARD")
  Center("since " .. Day(report.since))
  Rule("=")
  Center("MONEY MAKERS")
  if #report.made == 0 and report.unknown <= 0 then Center("nothing sold. sweating.")
  else Sides(" # WHOSE STUFF SOLD", "MADE") end
  List(report.made, most.made, Place)
  if report.unknown > 0 then Line(" - no idea who", report.unknown) end
  if #report.gave > 0 then
    Rule("-")
    Center("BIGGEST GIVERS")
    Sides(" # GOLD AND ITEMS", "GAVE")
    List(report.gave, most.gave, Place)
  end
  Rule("=")
  Center("keep juicein' the bank")
  Add("```")
  return table.concat(out, "\n")
end

-- always one message. too long? take lines off the longest of these lists
local function Fit(Draw, report, lists)
  local most = {}
  for _, list in ipairs(lists) do most[list] = math.min(#report[list], 50) end -- more than 50 never fit
  while true do
    local text = Draw(report, most)
    local longest = lists[1]
    for _, list in ipairs(lists) do if most[list] > most[longest] then longest = list end end
    if Length(text) <= DISCORD_LIMIT or most[longest] == 0 then return text end
    most[longest] = most[longest] - 1
  end
end

-- all time: whose items made the most, and who gave the most in all: that, gold, and what didn't get sold
local function Leaderboard(guildKey)
  local made, gave, byName, unknown = {}, {}, {}, 0
  local function Give(name, amount)
    if not byName[name] then
      byName[name] = { name = name, amount = 0 }
      gave[#gave + 1] = byName[name]
    end
    byName[name].amount = byName[name].amount + amount
  end
  for _, d in ipairs(DonorTotals(guildKey, 0)) do
    if d.name == UNKNOWN then unknown = d.all
    else
      if d.sold then made[#made + 1] = d end
      Give(d.name, d.all)
    end
  end
  local gifts, since = ns.Gifts()
  for name, gift in pairs(gifts) do
    Give(name, gift.gold)
    for link, qty in pairs(gift.items) do Give(name, qty * Worth(link)) end
  end
  for i = #gave, 1, -1 do if gave[i].amount <= 0 then table.remove(gave, i) end end
  table.sort(gave, function(a, b)
    if a.amount ~= b.amount then return a.amount > b.amount end
    return a.name < b.name
  end)
  local report = { guildKey = guildKey, since = since, made = made, gave = gave, unknown = unknown }
  return Fit(Board, report, { "gave", "made" })
end

-- a receipt in a code block, so it lines up
function ns.DiscordReport(rangeName, side)
  side = side or "guild"
  local books = ns.Books(side)
  local guildKey = side == "guild" and books or nil
  if side == "guild" and not guildKey then return "You're not in a guild." end
  if guildKey and rangeName == "leaderboard" then return Leaderboard(guildKey) end
  local since, title = Range(rangeName)
  local pending, open = ns.OpenAuctions(side, books)
  local report = { guildKey = guildKey, title = title, totals = ns.Totals(side, books, since),
    items = ItemsSold(side, books, since), donors = {}, bank = {} }
  if guildKey then report.bank, report.bankTotal = BankWorth() end
  report.listed, report.listedTotal = PerItem(open, "net")
  report.inTheMail = select(2, PerItem(pending, "net"))
  for _, d in ipairs(guildKey and DonorTotals(guildKey, since) or {}) do
    if d.sold then
      table.insert(report.donors, d)
      report.thanks = report.thanks or d.name ~= UNKNOWN
    end
  end
  return Fit(Receipt, report, { "listed", "items", "donors" })
end

-- a sheet is a list of rows. the header row marks column types for the desktop script:
-- "~g" gold, "~i" whole number, nothing for text

local function Gold(copper)
  if not copper then return "" end
  if copper == 0 then copper = 0 end -- turns -0 into 0
  return ("%.4f"):format(copper / 10000)
end
local function Stamp(t) return date("%Y-%m-%d %H:%M", t) end

local function JournalSheet(side, books)
  local rows = { { "Date", "What", "Item", "Qty~i",
    "Sale price~g", "AH cut~g", "Lost deposit~g", "Net~g", "Paid to guild~g", "Vendor price each~g",
    "Donated by", "Note", "Character", "Listed at each~g", "Deposit held~g", "Listed for" } }
  local WholeName = ns.WholeNames(books)
  for _, r in ipairs(ns.db.journal) do
    if ns.InBooks(r, side, books) then
      -- struck rows keep their place without amounts, so the columns still add up
      local g = r.struck and {} or r
      rows[#rows + 1] = { Stamp(r.t), (r.struck and "Struck: " or "") .. r.type, r.name, r.qty,
        Gold(g.gross), Gold(g.cut), Gold(g.fee), Gold(g.net), Gold(g.paid), Gold(g.vendor),
        WholeName(r.donor) or "", r.note or "", ns.ShortName(r.char) or "",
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
  local rows = JournalSheet(side, ns.Books(side))
  for i, name in ipairs(rows[1]) do rows[1][i] = name:gsub("~g", " (gold)"):gsub("~i", "") end
  return table.concat(Join(rows, "\t"), "\n")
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

-- how many rows a guild has, when the first and last one were
function ns.RowsOf(guildKey)
  local n, first, last = 0, nil, nil
  for _, r in ipairs(ns.db.journal) do
    if r.guild == guildKey then n, first, last = n + 1, math.min(first or r.t, r.t), math.max(last or r.t, r.t) end
  end
  return n, first, last
end

-- a backup is a guild's part of what we save, packed into text. nothing of yours or another guild's is in it, so you
-- can give it to whoever does the books next. the helper puts it in a file
local BACKUP = "SweatyGuildAccountant:"

function ns.BackupText(guildKey)
  local backup = { version = ns.db.version, guild = guildKey, t = time(), books = CopyTable(ns.db.guilds[guildKey]),
    journal = {}, auctions = {}, seenMail = {}, chars = {} }
  for _, list in ipairs({ backup.books.hold, backup.books.relist }) do
    for id in pairs(list) do if id:find("^mine:") then list[id] = nil end end
  end
  for char in pairs(ns.MembersOf(guildKey)) do backup.chars[char] = ns.db.chars[char].full end
  -- the mail that's booked goes along, so it isn't booked again: sales by item and gold, and what came back of an
  -- item the guild sold. up to 1.0.4 the rows of one mail didn't say what it sold for, but they have the same time
  local sales, mails, names = {}, {}, {}
  for _, r in ipairs(ns.db.journal) do
    if r.guild == guildKey then table.insert(backup.journal, r) end
    if r.type == "Sale" then
      local id = table.concat({ r.char, r.name, r.t }, "|")
      mails[id] = mails[id] or { r.char, "sale", r.name, 0 }
      mails[id][4], mails[id].guilds = mails[id][4] + r.gross, mails[id].guilds or r.guild == guildKey
      if r.guild == guildKey then sales[table.concat({ r.char, "sale", r.name, r.mail or r.gross }, "|")] = true end
    end
  end
  for _, mail in pairs(mails) do if mail.guilds then sales[table.concat(mail, "|")] = true end end
  for _, list in ipairs({ backup.books.lots, backup.books.struck }) do
    for _, lot in ipairs(list) do names[lot.name] = true end
  end
  for _, a in ipairs(ns.db.auctions) do if a.guild == guildKey then table.insert(backup.auctions, a) end end
  for _, seen in ipairs(ns.db.seenMail) do
    local char, name, gross = seen.print:match("^([^|]*)|sale|(.*)|[^|]*|([^|]*)|[^|]*|[^|]*$")
    local back = seen.print:match("^[^|]*|back|.-: (.+)$")
    back = back and back:gsub("%s*%(%d+%)$", "") -- a stack's has how many
    if char and sales[table.concat({ char, "sale", name, gross }, "|")] or names[back] then
      table.insert(backup.seenMail, seen)
    end
  end
  local C = C_EncodingUtil
  return BACKUP .. C.EncodeBase64(C.CompressString(C.SerializeCBOR(backup)))
end

-- nil if it isn't a whole one, or from a newer version
function ns.ReadBackup(text)
  local ok, backup = pcall(function()
    local C, code = C_EncodingUtil, text:gsub("%s", ""):match(BACKUP .. "([%w+/=]+)")
    return C.DeserializeCBOR(C.DecompressString(C.DecodeBase64(code)))
  end)
  return ok and type(backup) == "table" and backup.books and backup.version <= ns.db.version and backup or nil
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

-- how many of the guild's rows aren't in this backup
function ns.NotInBackup(backup)
  local count, n = CountRows(backup.journal), 0
  for _, r in ipairs(ns.db.journal) do
    local id = RowID(r)
    if r.guild == backup.guild and (count[id] or 0) <= 0 then n = n + 1 end
    count[id] = (count[id] or 0) - 1
  end
  return n
end

-- the guild's books go back to how they were. everything else stays, and db.undo has what they were until now
function ns.PutBack(backup)
  local db, guildKey, rows, at = ns.db, backup.guild, {}, 1
  local was = db.guilds[guildKey]
  if was then db.undo[guildKey] = { t = time(), text = ns.BackupText(guildKey) } end
  local now, count, todo = CountRows(db.journal), CountRows(backup.journal), CountRows(backup.journal)
  local left = {} -- units of an auction still up now
  local function Next() -- row of the backup
    local r = backup.journal[at]
    local id = RowID(r)
    rows[#rows + 1], at, todo[id] = r, at + 1, todo[id] - 1
    return id
  end
  for _, r in ipairs(db.journal) do
    local id = RowID(r)
    if r.auction then left[r.char .. r.auction] = 0 end -- unless it's open, see below
    if (count[id] or 0) > 0 then -- in both: it stays where it is
      count[id] = count[id] - 1
      while todo[id] > 0 and Next() ~= id do end
    elseif r.guild ~= guildKey then
      while backup.journal[at] and backup.journal[at].t < r.t and not now[RowID(backup.journal[at])] do Next() end
      rows[#rows + 1] = r
    end
  end
  while backup.journal[at] do Next() end
  for _, name in ipairs({ "hold", "relist" }) do
    for id, on in pairs(was and was[name] or {}) do
      if id:find("^mine:") then backup.books[name][id] = on end
    end
  end
  db.journal, db.guilds[guildKey] = rows, backup.books

  local auctions, again = {}, {}
  for _, a in ipairs(backup.auctions) do again[a.char .. a.id] = true end
  for _, a in ipairs(db.auctions) do
    left[a.char .. a.id] = ns.Remaining(a)
    if a.guild ~= guildKey and not again[a.char .. a.id] then auctions[#auctions + 1] = a end
  end
  local theirs = ns.BackupFrom(backup)
  if theirs then backup.books.coverDeposits = was and was.coverDeposits end -- that's up to who does the books
  for _, a in ipairs(backup.auctions) do
    -- what isn't up any more goes back in hand. that mail is booked already, or goes to somebody else
    local gone = ns.Remaining(a) - (theirs and 0 or left[a.char .. a.id] or ns.Remaining(a))
    if gone > 0 then ns.GiveBack(a, gone) end
    if ns.Remaining(a) > 0 then auctions[#auctions + 1] = a end
  end
  db.auctions = auctions

  local seen = {}
  for _, mail in ipairs(db.seenMail) do seen[mail.print .. mail.expires] = true end
  for _, mail in ipairs(backup.seenMail) do
    if not seen[mail.print .. mail.expires] then table.insert(db.seenMail, mail) end
  end
  ns.ForgetDonors()
  ns.Changed()
end

-- addons can't write files, but the game saves this table on logout or /reload, and "Export ledger.cmd" turns
-- it into spreadsheets. it's a flat list of lines: "#book|folder/file", "#sheet|name" and its rows,
-- "#text|folder/file" with the lines of a Discord report, and "#backup|folder/file|time" with a backup. every guild
-- has its own folder
function ns.BuildExport()
  local lines = {}
  local function Book(folder, file, sheets)
    lines[#lines + 1] = ("#book|%s/%s"):format(folder, file)
    for _, s in ipairs(sheets) do
      lines[#lines + 1] = "#sheet|" .. s[1]
      for _, line in ipairs(Join(s[2], "|")) do lines[#lines + 1] = line end
    end
  end
  local folders, names = {}, {}
  for guildKey in pairs(ns.db.guilds) do folders[guildKey] = true end
  for char in pairs(ns.db.chars) do folders[ns.BooksOf(char)] = true end
  for name in pairs(folders) do names[#names + 1] = name end
  table.sort(names)
  for _, name in ipairs(names) do
    local guild, own = ns.db.guilds[name], JournalSheet("personal", name)
    local n, _, last = ns.RowsOf(name)
    if n > 0 and guild.backup and ns.HasHelper() then
      -- a new file for each day and number of rows, so if books ever go missing, the last good one is still there
      lines[#lines + 1] = ("#backup|%s/Backups/%s, %d rows|%d"):format(name, date("%Y-%m-%d", last), n, time())
      lines[#lines + 1] = ns.BackupText(name)
    end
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
      Book(name, "My personal ledger", {
        { "Summary", SummarySheet("personal", name, "My own auctions") },
        { "Ledger", own },
      })
    end
  end
  local function Text(file, text)
    lines[#lines + 1] = ("#text|%s/%s"):format(ns.GuildKey(), file)
    for line in (text .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = line end
  end
  if ns.db.guilds[ns.GuildKey() or ""] then
    local today = date("%Y-%m-%d")
    Text(today .. " Discord report, today", ns.DiscordReport("today"))
    Text(today .. " Discord report, last 7 days", ns.DiscordReport("week"))
    Text(today .. " Discord leaderboard", ns.DiscordReport("leaderboard"))
  end
  return lines
end

ns.On("PLAYER_LOGOUT", function() SweatyGuildAccountantExport = ns.BuildExport() end)
