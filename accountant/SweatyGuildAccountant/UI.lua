-- the window with its tabs, the settings in the game's own menu, and the minimap button
local _, ns = ...

-- the window is as big as what's on the page: at least this, and at most as big as MOST
local WIDTH, HEIGHT = 850, 494
local MOST = { 1250, 630 } -- thirteen rows
local SIDE, ABOVE, BELOW = 16, 68, 46 -- around a page
local INNER = WIDTH - 2 * SIDE -- what a page has at least
local beside = 0 -- how far the bank tabs stick out
local function Widest() return math.min(MOST[1], UIParent:GetWidth() - 20 - beside) - 2 * SIDE end -- and at most
local ROW, HEADER, PAD, SPACE = 34, 26, 8, 14 -- in a list: heights, at the sides, and between columns
local window
local tabs = {}
local current = "bank"
local report = { kind = "receipt", range = "all", side = "guild", format = "discord" }

local Look = ns.Look
local Button, Text, Enable = Look.Button, Look.Text, Look.Enable

-- in the strip below a page
local function Foot(widget, page, side, x)
  widget:SetPoint(side, page, "BOTTOM" .. side, x or 0, -BELOW / 2)
end

-- fill() writes the tooltip when you hover the widget. return false to show none
local function Tip(widget, fill, anchor)
  widget:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, anchor or "ANCHOR_RIGHT")
    if fill() == false then GameTooltip:Hide() else GameTooltip:Show() end
  end)
  widget:HookScript("OnLeave", GameTooltip_Hide)
end

local function Say(text, r, g, b) GameTooltip:AddLine(text, r or 1, g or 1, b or 1, true) end
local function Fact(label, value) GameTooltip:AddDoubleLine(label, value, 1, 0.82, 0, 1, 1, 1) end

local function Hint(widget, title, text)
  Tip(widget, function()
    GameTooltip:AddLine(title)
    Say(text)
  end)
end

-- a scrolling table. spec has
--   columns = { { title, most, align, text(item), sortBy(item), az, groups, about(), means(item), own, spare }, ... }.
--     a column is as wide as what's in it on the whole page, up to most, so it stays where it is when you pick another
--     filter. own = it goes by what the filter shows. about() writes the title's tooltip, means(item) returns one for
--     what the column says, nil for none
--   az = sorting starts at A. without it the most comes first
--   groups = lots of items have the same, so it counts before the other columns, and those sort what's in a group
--   spare = 1 is the first to go when names would get smaller than NAME, then 2 and so on
--   coins = text(item) returns gold, silver, copper and a note. each gets its own spot, so coins line up. a fifth text
--     goes across the coins, instead of them
--   sort = the columns it starts out sorted by, and what's the same in the ones you click stays in that order. only the
--     first one gets an arrow. a filter can have its own
--   rows = how many it shows at most
--   tooltip(item) writes a row's tooltip, style(row, item) does what isn't text
--   setup(row) adds things to a new row. what goes at the end sits on row.tail, and tail is how wide that is.
--     list.tail changes it
--   hides = a column with nothing in it isn't there
-- with list.id(item), a click picks a row: list.picked is its ID, list.item its item
local PICTURE, NAME = 35, 150
local GAP = 3 -- between coins
local function TextWidth(text) return math.ceil(text:GetUnboundedStringWidth()) + 1 end

-- texts next to each other
local function Sum(widths, last)
  local sum = 0
  for i = 1, last or #widths do if widths[i] > 0 then sum = sum + (sum > 0 and GAP or 0) + widths[i] end end
  return sum
end

local function List(parent, spec)
  local columns = spec.columns
  local list = { rows = {}, tail = spec.tail }
  local headers = {} -- [column]
  local texts = {} -- [item] = what it says in each column
  local widths = {} -- of each text in a column
  local gone, spares = 0, 0 -- how many of the spare columns had to go
  local room = 0 -- how wide it was last time
  local ruler, measured = Text(parent), {} -- [text] = how wide it is
  ruler:Hide()

  -- list.sort = the titles you clicked: { { col, up }, ... }. each one is for what's the same in the ones before it,
  -- and the rest goes by start
  local start = spec.sort
  list.sort = {}
  local function By(col) return { col = col, up = col.az } end

  local function Sorted(col)
    for i, by in ipairs(#list.sort > 0 and list.sort or { By(start[1]) }) do if by.col == col then return by, i end end
  end

  local function LikeItStarted()
    local by = list.sort[1]
    return not by or #list.sort == 1 and by.col == start[1] and by.up == by.col.az
  end

  -- the first click sorts by it, the second turns it around, the third takes it out. without shift it's just this one
  local function ClickTitle(col)
    local by, at = Sorted(col)
    if not IsShiftKeyDown() or LikeItStarted() then list.sort, at = { by }, 1 end
    if not by then
      at = #list.sort + 1
      while col.groups and at > 1 and not list.sort[at - 1].col.groups do at = at - 1 end
      table.insert(list.sort, at, By(col))
    elseif by.up == col.az then
      by.up = not by.up
    else
      table.remove(list.sort, at)
    end
    ns.Refresh()
  end

  for _, col in ipairs(columns) do
    local header = Look.Header(parent, col.title, col.align or "LEFT")
    if col.sortBy then
      header:SetScript("OnClick", function() ClickTitle(col) end)
      Tip(header, function()
        if col.about then col.about() else GameTooltip:AddLine(col.title) end
        Say("Shift-click to sort by more than one column.", 0.6, 0.6, 0.6)
      end)
    end
    headers[col] = header
    spares = math.max(spares, col.spare or 0)
  end

  local rule = Look.Line(parent)
  rule:SetPoint("TOPLEFT", 0, -22)
  rule:SetPoint("TOPRIGHT", 0, -22)
  local scroll, Scrolled = Look.Scroll(parent)
  scroll:SetPoint("TOPLEFT", 0, -HEADER)
  scroll:SetPoint("BOTTOMRIGHT", -26, 0)
  local child = CreateFrame("Frame", nil, scroll)
  scroll:SetScrollChild(child)
  local empty = Text(parent, "off")
  empty:SetPoint("CENTER", scroll)
  empty:SetWordWrap(true)
  empty:SetWidth(460)
  empty:SetJustifyH("CENTER")

  function list.Pick(item)
    local id = list.id(item)
    list.picked = list.picked ~= id and id or nil
    ns.Refresh()
  end
  function list.click(item) if list.id then list.Pick(item) end end

  -- a tooltip for just this cell. clicks still go to the row
  local function AddHover(row, cell)
    local hover = CreateFrame("Frame", nil, row)
    hover:SetPoint("LEFT", cell[1])
    hover:SetPoint("RIGHT", cell[1])
    hover:SetHeight(ROW)
    Tip(hover, function() return hover.means and Say(hover.means) end)
    hover:SetMouseMotionEnabled(true)
    hover:SetMouseClickEnabled(false)
    cell.hover = hover
  end

  local function MakeRow()
    local row = CreateFrame("Button", nil, child)
    row:SetHeight(ROW)
    Look.RowHighlight(row)
    row.tint = row:CreateTexture(nil, "BACKGROUND")
    row.tint:SetAllPoints()
    row.border = row:CreateTexture(nil, "BORDER")
    row.border:SetSize(26, 26)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(24, 24)
    row.icon:SetPoint("CENTER", row.border)
    row.cells = {}
    for i, col in ipairs(columns) do
      local cell = {}
      for t = 1, col.coins and 5 or 1 do
        cell[t] = Text(row)
        cell[t]:SetJustifyH(t ~= 4 and col.align or "LEFT")
      end
      if col.means then AddHover(row, cell) end
      row.cells[i] = cell
    end
    row.tail = CreateFrame("Frame", nil, row)
    row.tail:SetSize(1, ROW)
    Tip(row, function() return row.item and spec.tooltip(row.item) end)
    row:SetScript("OnClick", function()
      local item = row.item
      if not item or item.link and HandleModifiedItemClick(ns.Label(item.link)) then return end
      list.click(item)
    end)
    if spec.setup then spec.setup(row) end
    return row
  end

  local function FillRow(row, item)
    row.item = item
    row.icon:SetTexture(item.icon or ns.Icon(item.link))
    local r, g, b = C_Item.GetItemQualityColor(item.link and select(3, C_Item.GetItemInfo(item.link)) or 1)
    row.border:SetColorTexture(r, g, b)
    for i, says in ipairs(texts[item]) do
      for t, text in ipairs(row.cells[i]) do text:SetText(says[t] or "") end
      local hover = row.cells[i].hover
      if hover then
        hover.means = columns[i].means(item)
        hover:SetShown(hover.means ~= nil)
      end
    end
    local picked = list.picked ~= nil and list.id(item) == list.picked
    if picked then list.item = item end
    r, g, b = Look.Accent()
    row.tint:SetColorTexture(r, g, b, 0.18)
    row.tint:SetShown(picked)
    if spec.style then spec.style(row, item) end
    row:Show()
  end

  -- what's the same in all of them goes by name, then stays in the order it came in
  local function Sort(items)
    local order, values = { unpack(list.sort) }, {}
    for _, col in ipairs(start) do order[#order + 1] = By(col) end
    for at, item in ipairs(items) do
      local v = {}
      for i, by in ipairs(order) do v[i] = by.col.sortBy(item) or "\255" end -- no text is after Z
      v[#v + 1] = item.name or ""
      v[#v + 1] = at
      values[item] = v
    end
    table.sort(items, function(a, b)
      for i, va in ipairs(values[a]) do
        local vb, by = values[b][i], order[i]
        if va ~= vb then
          if by and not by.up then return va > vb end
          return va < vb
        end
      end
      return false
    end)
  end

  local function MarkSorted()
    for col, header in pairs(headers) do
      local by, at = Sorted(col)
      header.Mark(by, #list.sort > 1 and at or nil)
    end
  end

  local function Wide(says)
    if not says or says == "" then return 0 end
    if not measured[says] then
      ruler:SetText(says)
      measured[says] = TextWidth(ruler)
    end
    return measured[says]
  end

  -- how wide each text in a column has to be for these items, and no smaller than they were
  local function Widths(i, items, were)
    local col, now = columns[i], {}
    if col.title == "" then return { col.most } end
    for t = 1, col.coins and 4 or 1 do
      now[t] = were and were[t] or 0
      for _, item in ipairs(items) do now[t] = math.max(now[t], Wide(texts[item][i][t])) end
    end
    local across = TextWidth(headers[col].label) + (#list.sort > 1 and Sorted(col) and Look.NUMBER or 0)
    if not col.coins then return { math.max(math.min(now[1], col.most), across) } end
    for _, item in ipairs(items) do across = math.max(across, Wide(texts[item][i][5])) end
    now[1] = now[1] + math.max(0, across - Sum(now, 3))
    return now
  end

  local function Blank(i, items)
    for _, item in ipairs(items) do
      for _, says in pairs(texts[item][i]) do if says and says ~= "" then return false end end
    end
    return true
  end

  -- which columns there's room for, and how wide that is with the names in full
  local function Shown(items)
    local total, shown = PAD + PICTURE + (list.tail or 0) + PAD, {}
    for i, col in ipairs(columns) do
      shown[i] = (col.spare or math.huge) > gone and not (spec.hides and Blank(i, items))
      if shown[i] then total = total + Sum(widths[i]) + SPACE end
    end
    return shown, total
  end

  -- line up the titles and the rows, and return how wide that is. all = everything on the page. opened = you just
  -- opened it, so it can get smaller too. fresh = so can the columns
  local function FitColumns(items, all, opened, fresh)
    if fresh then gone = 0 end
    local name = 0
    for i, col in ipairs(columns) do
      widths[i] = Widths(i, col.own and items or all, not fresh and widths[i])
      if col.title == "Item" then name = widths[i][1] end
    end
    local shown, total = Shown(items)
    local function TooWide() return math.max(0, total - (Widest() - 26)) end
    while gone < spares and name - TooWide() < math.min(name, NAME) do
      gone = gone + 1
      shown, total = Shown(items)
    end
    local cut = math.min(TooWide(), name - math.min(name, NAME))
    total = total - cut
    local spare = math.max(0, math.max(INNER - 26, not opened and room or 0) - total)
    room = total + spare

    local x = PAD
    for i, col in ipairs(columns) do
      local isItem = col.title == "Item"
      headers[col]:SetShown(shown[i])
      headers[col]:SetPoint("TOPLEFT", x, 0)
      local picture, less = isItem and PICTURE or 0, isItem and cut or 0
      local wide = picture + Sum(widths[i]) - less
      headers[col]:SetWidth(col.coins and Sum(widths[i], 3) or wide)
      for r = 1, #items do
        local row, left = list.rows[r], x + picture
        if isItem then row.border:SetPoint("LEFT", x, 0) end
        for t, text in ipairs(row.cells[i]) do
          local width = t == 5 and Sum(widths[i], 3) or widths[i][t]
          text:SetShown(shown[i] and width > 0)
          text:SetPoint("LEFT", t == 5 and x or left, 0)
          text:SetWidth(width - less)
          if width > 0 then left = left + width + GAP end
        end
      end
      if shown[i] then x = x + wide + SPACE end
    end
    child:SetWidth(room)
    for r = 1, #items do
      list.rows[r]:SetWidth(room)
      list.rows[r].tail:SetPoint("LEFT", x + spare, 0)
    end
    return room + 26
  end

  -- returns the size it needs. view = the filter you're on, all = what the page has without it
  function list.Show(items, emptyText, opened, view, all)
    start = view.sort or spec.sort
    Sort(items)
    MarkSorted()
    for i = #items, (spec.rows or #items) + 1, -1 do items[i] = nil end
    texts = {}
    if opened then measured = {} end
    for _, item in ipairs(all) do
      texts[item] = {}
      for i, col in ipairs(columns) do texts[item][i] = { col.text(item) } end
    end
    list.item = nil
    for i, item in ipairs(items) do
      local row = list.rows[i] or MakeRow()
      list.rows[i] = row
      row:SetPoint("TOPLEFT", 0, -ROW * (i - 1))
      FillRow(row, item)
    end
    for i = #items + 1, #list.rows do
      list.rows[i].item = nil
      list.rows[i]:Hide()
    end
    local width = FitColumns(items, all, opened, opened or view ~= list.view)
    list.view = view
    child:SetHeight(math.max(1, ROW * #items))
    Scrolled()
    empty:SetText(#items == 0 and emptyText or "")
    return width, HEADER + ROW * #items
  end
  return list
end

-- the top of a page: a title, some facts below it, and buttons to filter the list by.
-- filters = { { name, test(item), hides, apart, about, empty }, ... }. hides = it's only there when it finds something,
-- apart = a line before it, about = its tooltip, empty = what the list says when it finds nothing. returns
-- Say(title, facts), and Filter(items), which gives the ones that pass, and the filter. filters.on = the one you're on,
-- filters.stay = also when it's empty
local FILTERS, TOP = -48, 82
local function Any() return true end
local function Top(page, filters)
  local title, facts = Text(page, "big"), Text(page)
  title:SetPoint("TOPLEFT", 0, -2)
  facts:SetPoint("TOPLEFT", 0, -26)
  facts:SetAlpha(0.75)
  local buttons = {}
  filters.on, filters.stay = filters[1], false
  for _, filter in ipairs(filters) do
    local b = Look.Choice(page, "", 80, function()
      filters.on, filters.stay = filter, false
      ns.Refresh()
    end)
    if filter.about then
      b:SetMotionScriptsWhileDisabled(true)
      Hint(b, filter.name, filter.about)
    end
    if filter.apart then Look.Divider(page):SetPoint("CENTER", b, "LEFT", -12, 0) end
    buttons[filter] = b
  end

  local function SayTop(name, about)
    title:SetText(name)
    facts:SetText(table.concat(about, "   ·   "))
  end
  local function Filter(items)
    local found = {}
    for _, filter in ipairs(filters) do
      found[filter] = {}
      for _, item in ipairs(items) do if filter.test(item) then table.insert(found[filter], item) end end
    end
    if filters.on.hides and not filters.stay and #found[filters.on] == 0 then filters.on = filters[1] end
    local on, x = filters.on, 0
    for _, filter in ipairs(filters) do
      local b, n = buttons[filter], #found[filter]
      b:SetShown(n > 0 or not filter.hides or filter == on)
      if b:IsShown() then
        Look.Fit(b, filter.name .. " " .. n)
        Look.Pick(b, filter == on)
        if filter.apart then x = x + 18 end
        b:SetPoint("TOPLEFT", x, FILTERS)
        x = x + b:GetWidth() + 6
      end
    end
    return found[on], on
  end
  return SayTop, Filter
end

-- a button at the end of a row, for that row's item
local function RowButton(row, text, width, title, about, onClick)
  local b = Button(row, text, width, function() onClick(row.item) end)
  b:SetPoint("LEFT", row.tail)
  b:SetMotionScriptsWhileDisabled(true)
  Hint(b, title, about)
  return b
end

-- buttons under a list for the row you clicked. actions = { { label, title, about, shows(item), onClick(item),
-- danger = red }, ... }. returns Show(item), without one it shows none
local function Actions(page, actions)
  local picked
  local buttons = {}
  for i, action in ipairs(actions) do
    local b = Button(page, action.label, 80, function() action.onClick(picked) end)
    Hint(b, action.title, action.about)
    if action.danger then Look.Danger(b) end
    buttons[i] = b
  end
  return function(item)
    picked = item
    local x = 0
    for i, action in ipairs(actions) do
      local b = buttons[i]
      b:SetShown(item and action.shows(item) or false)
      if b:IsShown() then
        Look.Fit(b, action.label)
        Foot(b, page, "LEFT", x)
        x = x + b:GetWidth() + 6
      end
    end
  end
end

local function Colored(color, text) return "|c" .. (color or "ff9d9d9d") .. text .. "|r" end
local function Price(copper) return copper and copper > 0 and ns.Coins(copper) or "-" end
local function Gray(text) return (text:gsub("|cff%x%x%x%x%x%x", "|cff9d9d9d")) end
local function Dim(copper) return Gray(Price(copper)) end
-- a price for a column with coins. Paint(text) gives it another color
local function Coins(copper, Paint)
  if not copper or copper == 0 then return "", "", "-" end
  local gold, silver, rest = ns.SplitCoins(copper)
  if Paint then return Paint(gold), Paint(silver), Paint(rest) end
  return gold, silver, rest
end

local function NameLink(link) return (ns.Label(link):gsub("|h%[(.-)%]|h", "|h%1|h")) end

-- what the columns of a list say. item.gray = only to look at
local function ItemText(item)
  if item.gray or item.bound then return Colored(nil, item.name or "loading...") end
  return item.link and NameLink(item.link) or item.name
end
local function Qty(item) return item.qty end
local function Money(item, copper) return Coins(copper, item.gray and Gray) end

local BAIT = "ffffe066"
local function AuctionText(item)
  if item.total or not item.worth or not item.worth.bait then return Money(item, item.total) end
  return "", "", "", "", Colored(not item.gray and BAIT, "Bait AH Pricing")
end

-- coins in one color
local function Tinted(color, text) return Colored(color, (text:gsub("|cff%x%x%x%x%x%x(%d+)|r", "%1"))) end

local function Red(text) return text ~= "" and Tinted("ffff6666", text) or "" end

-- your own, not the guild's
local function Yours(item) return item.mine or item.stage == "bag" and not item.guilds end

-- the first name, and how many more there are. blue = it's yours, white = you gave it to the guild
local function DonorText(item)
  if Yours(item) then return Colored("ff33ccff", ns.Me()) end
  if not item.donors then return "" end
  local name, more = ns.ShortName(item.donors[1].name), #item.donors - 1
  if not name then return Colored(nil, "Unknown") end
  return more > 0 and ("%s +%d"):format(name, more) or name
end
-- yours come after what you gave the guild, not in between
local function DonorOrder(item) return Yours(item) and ns.Me() .. " " or item.donors and item.donors[1].name end

-- the same on every page that has them
local ITEM = { title = "Item", most = 250, text = ItemText, az = true, sortBy = function(i) return i.name end }
local QTY = { title = "Qty", most = 40, align = "RIGHT", text = Qty, sortBy = function(i) return i.qty or 0 end }
local AUCTION = { title = "Auction house", coins = true, align = "RIGHT", text = AuctionText,
  sortBy = function(i) return i.total or 0 end,
  about = function()
    GameTooltip:AddLine("What all of it brings, after the cut")
    Say("What it really goes for, not what somebody asks. Once it's listed, it's your own price.")
  end }

local ADVICE_COLOR = {
  [ns.RESERVED] = "ffff6666", ["Reserve it"] = "ff33ccff",
  ["Auction it"] = "ff66ff66", ["Vendor it!"] = "ffffcc66", ["Vendor...?"] = "ffffff66",
  Wait = "ffff9966", Relist = "ff66ff66", ["Cancel and vendor it"] = "ffffcc66",
  DE = "ffcc99ff", ["DE + Sell"] = "ffcc99ff", ["Cancel and DE"] = "ffcc99ff",
}
local ADVICE_WHY = {
  [ns.RESERVED] = "On a reserved square, or in a protected or locked tab.",
  ["Reserve it"] = "The guild needs it, so better not sell it.",
  ["Auction it"] = "Brings the most on the auction house.",
  ["Vendor it!"] = "A vendor pays the same or more.",
  ["Vendor...?"] = "A vendor pays nearly as much, right away.",
  Wait = "The price is low right now, so sell it later.",
  ["No price"] = "No auction house price to go by yet.",
  DE = "Disenchant it, the guild needs the materials.",
  ["DE + Sell"] = "Disenchant it and sell the materials, that brings more.",
  Relist = "Cancel it and list it again, or it likely won't sell in time.",
  ["Cancel and vendor it"] = "Cancel it and vendor it, a sale likely won't bring more.",
  ["Cancel and DE"] = "Cancel it and disenchant it, a sale likely won't bring more.",
}
local function AdviceWhy(item)
  if item.advice == "Wait" and item.cheaper then return "Leave it up, it may still sell." end
  return ADVICE_WHY[item.advice]
end

-- all of it at a vendor, and how much less that is than at the auction house
local function VendorText(item)
  if not item.vendor then return end
  local gold, silver, copper = Money(item, item.vendor)
  if not item.less or item.vendor <= 0 then return gold, silver, copper end
  local near = item.less >= -ns.db.settings.limits.vendor
  local color = item.less >= 0 and ADVICE_COLOR["Vendor it!"] or near and ADVICE_COLOR["Vendor...?"]
  return gold, silver, copper, Colored(not item.gray and color, ("(%+d%%)"):format(item.less))
end

local VENDOR = { title = "Vendor", coins = true, align = "RIGHT", text = VendorText, spare = 2,
  sortBy = function(i) return i.less or i.worth and i.worth.vendorOnly and math.huge or -math.huge end,
  about = function()
    GameTooltip:AddLine("What a vendor pays for all of it")
    Say("Next to it: how much less than at the auction house, after the cut.")
    Say(Colored(ADVICE_COLOR["Vendor...?"], ("Up to %d%% less: Vendor...?"):format(ns.db.settings.limits.vendor)))
    Say(Colored(ADVICE_COLOR["Vendor it!"], "The same or more: Vendor it!"))
  end }
local ADVICE = { title = "Advice", most = 130, az = true, groups = true, means = AdviceWhy,
  sortBy = function(i) return i.advice end,
  text = function(i) return i.advice and Colored(ADVICE_COLOR[i.advice], i.advice) or "" end }
local DONOR = { title = "Donor", most = 120, own = true, text = DonorText, az = true, groups = true,
  sortBy = DonorOrder }
local WHEN = { title = "When", most = 110,
  text = function(i)
    if i.pending then return Colored("ffffd100", "Pending") end
    return i.t and date("%b %d %H:%M", i.t) or ""
  end,
  sortBy = function(i) return i.pending and math.huge or i.t or 0 end,
  about = function()
    GameTooltip:AddLine("When")
    Say("An auction counts as sold when you check your mail.")
  end }

-- a vendor compared to the auction house: less = -40 is 40% less
local function CompareVendor(item)
  item.vendor = item.worth.vendor * item.qty
  item.less = (item.total or 0) > 0 and math.floor(item.vendor / item.total * 100 + 0.5) - 100 or nil
end

-- what an item is worth, and what to do with it. inBank = how many of it the bank has
local function Judge(item, inBank)
  item.worth = item.bound and { vendor = ns.VendorPrice(item.link) } or ns.Worth(item.link)
  item.total = item.worth.afterCut and item.worth.afterCut * item.qty
  CompareVendor(item)
  item.score, item.why, item.raid = ns.Rate(item.link, inBank)
  item.mats = ns.Materials(item.link)
  if item.mine or item.stage == "bag" or item.stage == "bank" then -- your own, so only the money counts
    item.raid = nil
    if item.mats then item.mats.keep = false end
  end
  item.advice = ns.Advice(item)
end

-- a faded row, but not its buttons
local function Fade(row, alpha)
  row.icon:SetAlpha(alpha)
  row.border:SetAlpha(alpha)
  for _, texts in ipairs(row.cells) do for _, text in ipairs(texts) do text:SetAlpha(alpha) end end
end

-- in minutes, as exact as HowLong says it
local function Age(t)
  local minutes = math.max(0, math.floor((time() - t) / 60))
  return minutes - minutes % (minutes < 60 and 1 or minutes < 2880 and 60 or 1440)
end
local function HowLong(t)
  local minutes = Age(t)
  if minutes < 60 then return minutes .. " min" end
  if minutes < 120 then return "1 hour" end
  if minutes < 2880 then return minutes / 60 .. " hours" end
  return minutes / 1440 .. " days"
end
local function Since(t) return time() - t < 60 and "just now" or HowLong(t) .. " ago" end

local SCORE_COLOR = { "ff9d9d9d", "ffffffff", "ffffff66", "ff66ff66", "ff33ccff" }
-- what to do about "No price"
local function NoPriceWhy()
  if ns.db.settings.prices == "none" then return "Prices from other addons are off in the settings." end
  if ns.HasAuctionator() then return "Run an Auctionator scan." end
  return ns.HasTSM() and "TSM has none either." or "Auctionator or TSM can tell you."
end

-- inBank = we go by the log, so it's not certain
local function DonorLines(donors, inBank)
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine(inBank and "Most likely donated by" or "Donated by", 1, 0.82, 0)
  for _, d in ipairs(donors) do
    local who = ("%s (%d)"):format(ns.ShortName(d.name) or "Unknown", d.qty)
    if not d.name then
      Say(who .. ": older than the bank log", 0.6, 0.6, 0.6)
      if not inBank then Say("Know who? /sweaty donor [item] Name", 0.6, 0.6, 0.6) end
    elseif inBank then
      GameTooltip:AddDoubleLine(who, d.t and date("%b %d", d.t) or "made it", 1, 1, 1, 0.6, 0.6, 0.6)
    else
      GameTooltip:AddLine(who, 1, 1, 1)
    end
  end
end

-- what's in there, if that's what to do with it
local function MaterialLines(item)
  if not item.mats or item.mats.value == 0 then return end
  Fact("Disenchanted, each, after the cut", "about " .. ns.Coins(item.mats.value))
  if not item.advice or not item.advice:find("^DE") then return end
  for _, mat in ipairs(item.mats) do
    local qty = mat.least == mat.most and mat.most or mat.least .. " to " .. mat.most
    GameTooltip:AddDoubleLine(("  %d%%: %s %s"):format(mat.chance * 100 + 0.5, qty, ns.ItemName(mat.link)),
      Price(mat.each) .. " each", 0.6, 0.6, 0.6, 0.6, 0.6, 0.6)
  end
end

local function ItemTooltip(item)
  GameTooltip:SetHyperlink(item.link)
  local w = item.worth
  GameTooltip:AddLine(" ")
  if item.score and item.stage ~= "bank" and not item.bound then
    GameTooltip:AddLine(("Use for the guild: %d of 5"):format(item.score), 1, 0.82, 0)
  end
  if item.bound then Say("Soulbound, can't be auctioned.") elseif item.why then Say(item.why) end
  if w.bait then
    Fact(("Cheapest, each (%s)"):format(w.from), Tinted(BAIT, ns.Coins(w.bait)))
    local asks = ns.VendorAsks(ns.ItemKey(item.link))
    Say(("Bait AH Pricing: vendors always have it for %s."):format(ns.Coins(asks)), 1, 0.88, 0.4)
  elseif not item.bound then
    Fact("Realistic price, each", Price(w.real))
    if w.why then Say(w.why, 0.6, 0.6, 0.6) end
  end
  if w.vendor > 0 then Fact("Vendor pays, each", ns.Coins(w.vendor)) else Say("Vendors won't buy it.") end
  if w.afterCut then Fact("All of it, after the 5% cut", Price(w.afterCut * item.qty)) end
  MaterialLines(item)
  if item.chance then Fact("Chance to sell", ("%d%%"):format(item.chance * 100)) end
  for _, line in ipairs(not item.bound and ns.MarketLines(item.key) or {}) do Fact(line[1], line[2]) end
  local neutral = not item.bound and ns.BetterAtNeutral(item.key, item.qty, ns.BasePrice(item.link))
  if neutral then Say(neutral, 0.4, 1, 0.4) end
  local why = AdviceWhy(item)
  if item.advice == "No price" then why = not w.bait and NoPriceWhy() end
  if why and not (item.cheaper and item.advice == "Wait") then
    Say(item.advice .. (item.advice:find("[?!]") and " " or ": ") .. why)
  end
end

local function BankTooltip(item)
  ItemTooltip(item)
  DonorLines(item.donors, true)
end

-- away from a bank, its pages show how it looked last time, with an orange banner so you can't mistake it for the real
-- thing. returns the frame to fill, and Mark() to call on a refresh: true when there's nothing to show at all, and how
-- much room the banner takes
local GUILDS = { LastLook = ns.LastLook, IsOpen = ns.BankReady, Says = function(t)
  return ns.AtBank() and "Loading the guild bank..."
    or ("Last known inventory (%s). Open the guild bank to update it."):format(Since(t))
end }
local YOURS = { LastLook = ns.OwnLastLook, IsOpen = ns.AtOwnBank, Says = function(t)
  return ("Last known bank (%s). Open your bank to update it."):format(Since(t))
end }
local BANNER = 30
local function LastKnown(page, bank)
  local content = CreateFrame("Frame", nil, page)
  content:SetPoint("BOTTOMRIGHT")
  local banner = CreateFrame("Frame", nil, page)
  banner:SetPoint("TOPLEFT")
  banner:SetPoint("TOPRIGHT")
  banner:SetHeight(BANNER)
  banner:Hide()
  local orange = banner:CreateTexture(nil, "BACKGROUND")
  orange:SetAllPoints()
  orange:SetColorTexture(1, 0.5, 0, 0.3)
  banner.says = Text(banner, "big")
  banner.says:SetPoint("CENTER")
  return content, function()
    local t = bank.LastLook()
    banner:SetShown(t ~= nil)
    content:SetPoint("TOPLEFT", 0, t and -BANNER - 8 or 0)
    if t then banner.says:SetText(bank.Says(t)) end
    return not t and not bank.IsOpen(), t and BANNER + 8 or 0
  end
end

local LOCK = "|TInterface\\LFGFrame\\UI-LFG-ICON-LOCK:14:14:0:0:32:32:0:28:0:28:170:170:170|t" -- in gray

-- the bank tabs, on the outside of the window like the game's own. the one you pick counts for every page that has them
local bankTab -- its number or "All". nil = none yet, since you opened the window
local ShowBankTabs -- (bankTabs, picked, about). none hides them. about(t) returns the tooltip, nil for none
local TAB, TAB_MOST = 28, 120 -- how high each one is, and how wide at most
local function BankTabs(parent)
  local side, row = Look.Panel(parent), {}
  side:SetPoint("TOPLEFT", parent, "TOPRIGHT", 2, -ABOVE)
  side:EnableMouse(true)
  local function MakeTab(i)
    local b
    b = Look.Choice(side, "", TAB_MOST, function()
      bankTab = b.tab.tab
      ns.Refresh()
    end, true)
    b:SetPoint("TOPLEFT", PAD, -PAD - (i - 1) * TAB)
    b:SetMotionScriptsWhileDisabled(true)
    Tip(b, function()
      if not b.about then return false end
      GameTooltip:AddLine(b.tab.name)
      Say(b.about)
    end)
    row[i] = b
    return b
  end
  return function(bankTabs, picked, about)
    local width = 60
    for i, t in ipairs(bankTabs) do
      local b = row[i] or MakeTab(i)
      b.tab, b.about = t, about(t)
      Look.Fit(b, t.locked and LOCK .. " " .. (t.tab == picked and t.name or Colored("ff808080", t.name)) or t.name)
      width = math.max(width, math.min(b:GetWidth(), TAB_MOST))
    end
    for i, b in ipairs(row) do
      b:SetShown(i <= #bankTabs)
      b:SetWidth(width)
      Look.Pick(b, b.tab.tab == picked)
    end
    side:SetSize(width + 2 * PAD, #bankTabs * TAB - 4 + 2 * PAD)
    side:SetShown(#bankTabs > 0)
    beside = #bankTabs > 0 and width + 2 * PAD + 2 or 0
    parent:SetClampRectInsets(0, beside, 0, 0) -- they stay on the screen too
  end
end

-- not a column, just what these start out sorted by
local RANK = { { az = true, sortBy = function(i) return i.rank end } }
local BEST = { name = "Best to sell", test = function(i) return i.rank end, hides = true, sort = RANK,
  about = "What the guild doesn't need, best first: what a vendor should get, then little use to the guild and good "
    .. "money." }
local BANK_FILTERS = { { name = "All", test = Any }, BEST }
local function AddAdvice(filters, names)
  for _, advice in ipairs(names) do
    -- DE also has the ones to sell after that
    local function Test(i) return i.advice and i.advice:find(advice, 1, true) == 1 end
    table.insert(filters, { name = advice, test = Test, hides = true })
  end
end
AddAdvice(BANK_FILTERS, { "Auction it", "Reserve it", "Vendor it!", "Vendor...?", "DE", "Wait", "No price",
  ns.RESERVED })

local function UseText(item)
  if not item.score then return "..." end
  return Colored(not item.gray and SCORE_COLOR[item.score], item.score .. "/5")
end

local IN_BANK = { title = "In bank", most = 70, align = "RIGHT", spare = 1,
  text = function(i) return i.longer and HowLong(i.since):gsub("%d+", "%0+") or HowLong(i.since) end,
  sortBy = function(i) return Age(i.since) + (i.longer and 0.5 or 0) end, -- 2+ days is more than 2 days
  about = function()
    GameTooltip:AddLine("How long it's been collecting dust")
    Say("The oldest one counts. Taking it out and putting it back changes nothing.")
    Say("2+ days: at least that long, the bank's log doesn't say.")
  end }

local BANK_COLUMNS = {
  ITEM, QTY,
  { title = "Use", most = 34, align = "CENTER", text = UseText, sortBy = function(i) return i.score or 0 end },
  AUCTION, VENDOR, ADVICE, IN_BANK, DONOR,
}

-- the bank tab you picked, or else the first one you can sell from
local function ShownTab(bankTabs)
  local first
  for _, t in ipairs(bankTabs) do
    if t.tab == bankTab then return bankTab end
    if not (t.protected or t.locked) then first = first or t.tab end
  end
  return bankTab ~= "All" and first or "All"
end

-- what's in a tab, or in "All" of them
local function BankItems(view)
  local items = {}
  for _, protected in ipairs({ false, true }) do
    for _, item in pairs(ns.ScanBank(protected, view)) do
      item.view, item.protected, item.gray = view, protected, protected and view == "All"
      item.name = ns.ItemName(item.link)
      Judge(item, item.qty)
      if protected then item.advice = ns.RESERVED end
      item.donors = ns.Donors(item.key, item.qty, item.made, item.tabs)
      item.since, item.longer = ns.InBankSince(item.key, item.tabs)
      items[#items + 1] = item
    end
  end
  ns.Rank(items)
  return items
end

local function AboutBankTab(tab)
  if tab.tab == "All" then return "Every tab. The gray ones are only to look at, and don't count in the worth." end
  if tab.protected then return "Protected, never sold." end
  if tab.locked then return "Locked, your rank can't take from it." end
end

-- what the items you see are worth, the best way to sell each
local function Worth(items)
  local worth = 0
  for _, item in ipairs(items) do
    worth = worth + math.max(item.total or 0, item.vendor, item.mats and item.mats.value * item.qty or 0)
  end
  return "Worth " .. ns.Coins(worth) .. " after the cut"
end
local function Count(items) return #items == 1 and "1 item" or #items .. " items" end

local GRAB = 92 -- how wide "Grab 'n sell" is
local function BuildBank(page)
  local Mark
  page, Mark = LastKnown(page, GUILDS)
  local SayTop, Filter = Top(page, BANK_FILTERS)
  local body = CreateFrame("Frame", nil, page)
  body:SetPoint("TOPLEFT", 0, -TOP)
  body:SetPoint("BOTTOMRIGHT")

  local list = List(body, { columns = BANK_COLUMNS, sort = { AUCTION }, tooltip = BankTooltip, tail = GRAB,
    setup = function(row)
      row.grab = RowButton(row, "Grab 'n sell", GRAB, "Take a stack to sell",
        "Shift-click takes all. Put it back to undo.", function(item) ns.TakeToSell(item, IsShiftKeyDown()) end)
    end,
    style = function(row, item)
      row.icon:SetDesaturated(item.gray)
      Fade(row, item.gray and 0.6 or 1)
      for i, col in ipairs(BANK_COLUMNS) do if col == ADVICE then row.cells[i][1]:SetAlpha(1) end end
      row.grab:SetShown(item.advice ~= ns.RESERVED)
      Enable(row.grab, ns.BankReady())
    end })

  local label = Text(page)
  Foot(label, page, "RIGHT")
  label:SetText("Sell everything I take out for the guild")
  local auto = Look.Check(page, function(on)
    local guild = ns.Guild()
    if guild then guild.autoTag = on end
  end)
  auto:SetPoint("RIGHT", label, "LEFT", -6, 0)

  return function(opened)
    auto:SetChecked(ns.GuildSettings().autoTag)
    local nothing, strip = Mark()
    local bankTabs = ns.BankTabs()
    local tab = ShownTab(bankTabs)
    if #bankTabs > 0 then table.insert(bankTabs, 1, { tab = "All", name = "All" }) end
    ShowBankTabs(bankTabs, tab, AboutBankTab)

    local all = BankItems(tab)
    local items, filter = Filter(all)
    local counts = {}
    for _, item in ipairs(items) do
      if not item.gray or filter.name == ns.RESERVED then counts[#counts + 1] = item end
    end
    SayTop(Count(items), { Worth(counts) })
    local empty = not nothing and "Nothing here." or ns.AtBank() and "Loading the guild bank..."
      or "Open the guild bank to see what's in it."
    local width, height = list.Show(items, empty, opened, filter, all)
    return width, height + TOP + strip
  end
end

-- what you took out of the guild bank may not be yours
local THE_GUILDS = "You took this many out of the guild bank. Are these those?"
local function IfYours(item, onYes)
  if not item.guilds then onYes() return end
  ns.Ask(("You took %s out of the guild bank.\nIs what's in your %s your own?"):format(ns.Label(item.link),
    item.stage == "bank" and "bank" or "bags"), onYes)
end

-- the same for your own bank. it's a page of its own, never a pick next to the guild's
local MY_FILTERS = { { name = "All", test = Any }, { name = BEST.name, test = BEST.test, hides = true, sort = RANK,
  about = "What a vendor should get first, then what brings the most." } }
AddAdvice(MY_FILTERS, { "Auction it", "Vendor it!", "Vendor...?", "DE", "Wait", "No price" })

local function MyBankItems()
  local items = ns.OwnBankList()
  for _, item in ipairs(items) do
    Judge(item, 0)
    -- how much the guild could use it doesn't matter
    item.score, item.why = item.score and 1, item.worth.vendorOnly and item.why or nil
  end
  ns.Rank(items)
  return items
end

local function MyBankTooltip(item)
  ItemTooltip(item)
  if item.guilds then Say(THE_GUILDS) end
end

local SELL_FOR = 106 -- how wide those buttons are
local function BuildMyBank(page)
  local Mark
  page, Mark = LastKnown(page, YOURS)
  local SayTop, Filter = Top(page, MY_FILTERS)
  local body = CreateFrame("Frame", nil, page)
  body:SetPoint("TOPLEFT", 0, -TOP)
  body:SetPoint("BOTTOMRIGHT")

  local list = List(body, { columns = { ITEM, QTY, AUCTION, VENDOR, ADVICE }, sort = { AUCTION },
    tooltip = MyBankTooltip, tail = 2 * SELL_FOR + 6,
    setup = function(row)
      row.forGuild = RowButton(row, "Sell for guild", SELL_FOR, "Take a stack to sell for the guild",
        "On To sell and in the guild ledger, with you as the donor. Shift-click takes all.",
        function(item) ns.TakeFromOwnBank(item.key, IsShiftKeyDown(), true) end)
      row.forMe = RowButton(row, "Sell for myself", SELL_FOR, "Take a stack to sell for yourself",
        "On To sell as yours, the money is too. Shift-click takes all.", function(item)
          local all = IsShiftKeyDown()
          IfYours(item, function() ns.TakeFromOwnBank(item.key, all) end)
        end)
      row.forMe:SetPoint("LEFT", row.forGuild, "RIGHT", 6, 0)
    end,
    style = function(row, item)
      row.forGuild:SetShown(not item.bound)
      row.forMe:SetShown(not item.bound)
      Enable(row.forGuild, ns.AtOwnBank() and ns.Guild() ~= nil)
      Enable(row.forMe, ns.AtOwnBank())
    end })

  return function(opened)
    local nothing, strip = Mark()
    local all = MyBankItems()
    local items, filter = Filter(all)
    SayTop(Count(items), { Worth(items) })
    local empty = nothing and "Open your bank to see what's in it." or "Nothing here."
    local width, height = list.Show(items, empty, opened, filter, all)
    return width, height + TOP + strip
  end
end

-- rows = journal rows, one for each batch to strike
local function AskStrike(rows, link)
  local effect = ns.StrikeEffect(rows)
  local text = ("Cross %d x %s out of the guild ledger?\nIt's yours from now on. You can undo this."):format(
    effect.qty, ns.Label(link) or rows[1].name)
  if effect.listed > 0 then text = text .. "\nThe auction stays up." end
  if effect.net ~= 0 then
    text = text .. ("\nGuild profit: %s%s."):format(effect.net > 0 and "-" or "+", ns.Coins(math.abs(effect.net)))
  end
  if effect.net > 0 and effect.after < 0 then
    text = text .. ("\n|cffff9966You already paid the guild for it, so the guild will owe you %s.|r"):format(
      ns.Coins(-effect.after))
  end
  ns.Ask(text, function()
    local key = rows[1].key
    for _, r in ipairs(rows) do ns.Strike(r) end
    if ns.sale and ns.InHand(key) < ns.sale.qty then ns.DropSale(key) end
  end)
end

local NOT_GUILDS = "Crosses it out of the guild ledger and makes it yours. You can undo this."

-- what we know of the auction house, and where your price comes from
local function MarketText(sale)
  if sale.state == "searching" then return "Checking the auction house..." end
  local less = sale.less and ", but it usually goes for less" or ""
  if sale.lowest and type(sale.bait) == "table" then
    return ("Going by %s each%s. Possible bait skipped: %d at %s."):format(
      ns.Coins(sale.lowest), less, sale.bait.qty, ns.Coins(sale.bait.unit))
  end
  if sale.lowest then
    local whose = sale.mine and " (yours, so matched)" or sale.other and " (with another bonus)" or ""
    return ("Lowest now %s each%s%s"):format(ns.Coins(sale.lowest), whose, less)
  end
  if sale.stored and (sale.checking or sale.noAnswer) then
    return ("Last price %s each (%s)%s. %s"):format(ns.Coins(sale.stored), sale.source, less,
      sale.checking and "Checking..." or "No answer from the auction house.")
  end
  return (sale.noAnswer and "No answer from the auction house." or "Nobody else is selling it.")
    .. (sale.from and " Priced from the " .. sale.from .. "." or " Set your own price.")
end

local function PriceChange(sale)
  if not sale.before or sale.edited or sale.before == sale.unit then return "" end
  return Colored("ffffd100", ("  Your price: %s, now %s."):format(ns.Coins(sale.before), ns.Coins(sale.unit)))
end

-- the listing times. returns Show(sale)
local function TimeButtons(panel, after)
  local buttons = {}
  for i, hours in ipairs(ns.TIMES) do
    local b = Look.Choice(panel, hours .. "h", 44, function() ns.EditSale("duration", i) end)
    b:SetPoint("LEFT", buttons[i - 1] or after, "RIGHT", i == 1 and 24 or 6, 0)
    b:SetMotionScriptsWhileDisabled(true)
    Tip(b, function()
      local sale = ns.sale
      if not sale then return false end
      GameTooltip:AddLine(("List for %d hours"):format(hours))
      Fact("Deposit", ns.Coins(ns.SaleDeposit(i)))
      local time = sale.times and sale.times[i]
      if time then
        Fact(("Chance it sells in %dh"):format(hours), ("%d%%"):format(time.chance * 100))
        Fact("Likely lost deposits", ns.Coins(time.lost))
      end
      local sold, total = ns.SoldWithin(sale.key, hours, sale.neutral)
      Say(total > 0 and ("%d of your last %d sold in %d hours."):format(sold, total, hours) or "No history yet.")
    end)
    buttons[i] = b
  end
  return function(sale)
    for i, b in ipairs(buttons) do Look.Pick(b, i == sale.duration) end
  end
end

-- the panel for listing one item. returns the frame and its refresh function
local function BuildSalePanel(page)
  local panel = CreateFrame("Frame", nil, page)
  panel:SetPoint("BOTTOMLEFT")
  panel:SetPoint("BOTTOMRIGHT")
  panel:SetHeight(160)
  local line = Look.Line(panel)
  line:SetPoint("TOPLEFT", 0, 0)
  line:SetPoint("TOPRIGHT", 0, 0)

  local step = Text(panel, "label")
  step:SetPoint("TOPRIGHT", 0, -12)
  step:SetJustifyH("RIGHT")
  local title = Text(panel, "big")
  title:SetPoint("TOPLEFT", 0, -10)
  title:SetWidth(INNER - 130)
  local hover = CreateFrame("Button", nil, panel)
  hover:SetAllPoints(title)
  Tip(hover, function()
    if not ns.sale then return false end
    ItemTooltip({ link = ns.sale.link, qty = ns.sale.qty, worth = ns.Worth(ns.sale.link) })
  end, "ANCHOR_TOP")
  hover:SetScript("OnClick", function() if ns.sale then HandleModifiedItemClick(ns.Label(ns.sale.link)) end end)
  local market = Text(panel)
  market:SetPoint("TOPLEFT", 0, -34)
  market:SetWidth(INNER)

  local function Label(text, anchor, x)
    local label = Text(panel, "label")
    if anchor then label:SetPoint("LEFT", anchor, "RIGHT", x, 0) else label:SetPoint("TOPLEFT", 0, -62) end
    label:SetText(text)
    return label
  end
  local qty = Look.Number(panel, 44, function(n) if ns.sale then ns.EditSale("qty", n) end end)
  qty:SetPoint("LEFT", Label("Quantity"), "RIGHT", 12, 0)
  local max = Label("", qty, 6)
  max:SetWidth(64)
  local money = Look.Money(panel, function(copper) ns.EditSale("unit", copper) end)
  money:SetPoint("LEFT", Label("Price each", max, 4), "RIGHT", 12, 0)

  local ShowTime = TimeButtons(panel, money)

  local summary = Text(panel, "big")
  summary:SetPoint("TOPLEFT", 0, -88)
  local besides = INNER - 270 -- next to the buttons
  summary:SetWidth(besides)
  local costs = Text(panel)
  costs:SetPoint("TOPLEFT", 0, -108)
  costs:SetWidth(besides)
  local advice = Text(panel)
  advice:SetPoint("TOPLEFT", 0, -125)
  advice:SetWidth(besides)
  local warning = Text(panel, "label")
  warning:SetPoint("TOPLEFT", 0, -143)
  warning:SetWidth(INNER)
  local cancel = Button(panel, "Close", 60, function() ns.CancelSale() end)
  cancel:SetPoint("BOTTOMRIGHT", 0, 26)
  local skip = Button(panel, "Skip", 60, function() ns.SkipSale() end)
  skip:SetPoint("RIGHT", cancel, "LEFT", -6, 0)
  local post = Button(panel, "Post", 120, function() ns.PostSale() end)
  Look.Main(post)

  local shown, price -- the sale and price the boxes were last filled with
  return panel, function()
    local sale = ns.sale
    panel:SetShown(sale ~= nil)
    if not sale then
      shown, price = nil, nil
      return
    end
    if shown ~= sale then
      shown, price = sale, nil
      if sale.edited then money.Fill(sale.unit) end -- you switched looks halfway, keep your price
      qty:SetText(sale.qty)
      qty:ClearFocus()
    end
    if not sale.edited and price ~= sale.unit then
      price = sale.unit
      money.Fill(sale.unit)
    end
    title:SetText(("Listing %d x |T%s:20|t %s%s"):format(
      sale.qty, sale.icon or 134400, NameLink(sale.link), sale.own and " (mine)" or ""))
    step:SetText(ns.run and ("Item %d of %d"):format(ns.RunStep()) or "")
    skip:SetShown(ns.run ~= nil)
    post:SetPoint("RIGHT", ns.run and skip or cancel, "LEFT", -6, 0)
    max:SetText(("of %d"):format(sale.max))
    market:SetText(MarketText(sale) .. PriceChange(sale))
    ShowTime(sale)
    local s = ns.SaleSummary()
    local gross = Colored("ffffd100", ns.Coins(sale.unit * sale.qty))
    summary:SetText(("%d x %s = %s"):format(sale.qty, ns.Coins(sale.unit), gross))
    costs:SetText(("You get %s after the %d%% cut. Deposit %s."):format(
      ns.Coins(s.total), ns.Cut(sale.neutral) * 100 + 0.5, ns.Coins(s.deposit)))
    advice:SetText(sale.best and ("Suggested: %dh. %s"):format(ns.TIMES[sale.best], sale.why) or "")
    warning:SetText(s.warning and Colored("ffff6633", s.warning) or "")
    post:SetText((s.spike or s.unsure or sale.state == "confirm") and "Post anyway" or "Post")
    Enable(post, s.canPost)
  end
end

local UNDERCUT = {
  small = { "Green", "ff66ff66" }, real = { "Orange", "ffff9933" }, huge = { "Red", "ffff4040" },
  bait = { "Yellow", BAIT },
}

-- the chance to sell, in color and in words
local LIKELY = { "ff66ff66", "Yours will likely still sell." }
local MAYBE = { "ffff9933", "Yours might still sell." }
local UNLIKELY = { "ffff4040", "Yours likely won't sell in time." }
local function Chance(odds)
  local limits, percent = ns.db.settings.limits, math.floor(odds.chance * 100 + 0.5)
  return percent >= limits.likely and LIKELY or percent >= limits.maybe and MAYBE or UNLIKELY, percent
end

-- should you worry about an undercut?
local function UndercutWhy(item)
  local c = item.cheaper
  if c.level == "bait" then return "Could be bait, so wait." end
  if c.odds then return Chance(c.odds)[2] end
  if c.level == "small" then return "Only a little below yours." end
  local why = c.level == "huge" and "Yours likely won't sell at %s." or "Yours may not sell in time at %s."
  return why:format(ns.Coins(item.unit))
end

local function ChanceText(odds)
  if not odds then return Colored(nil, "no data") end
  local level, percent = Chance(odds)
  return Colored(level[1], percent .. "%")
end

local function AboutChance()
  local limits = ns.db.settings.limits
  GameTooltip:AddLine("Chance to sell")
  Say("How likely all of it sells before the time runs out.")
  Say(Colored(LIKELY[1], ("%d%% or more: likely"):format(limits.likely)))
  Say(Colored(MAYBE[1], ("%d%% or more: maybe"):format(limits.maybe)))
  Say(Colored(UNLIKELY[1], "Less: unlikely"))
  Say(Colored(nil, "No data: too few sales to tell"))
end

local function ChanceFacts(item)
  local odds = item.odds
  Fact("Time left", item.left)
  if not odds then Fact("Chance to sell", "too few sales to tell") return end
  Fact(item.qty > 1 and "Chance all of it sells in time" or "Chance it sells in time", ChanceText(odds))
  if item.qty > 1 and odds.some then Fact("Chance at least one sells", ("%d%%"):format(odds.some * 100 + 0.5)) end
  if odds.perDay then Fact("Sold per day, by everyone", odds.perDay) end
  if odds.ahead > 0 then Fact("Others that sell first", odds.ahead) end
  Fact("Based on", odds.from)
end

local function Unlisted(item) return item.stage == "hand" or item.stage == "bag" end

local function SellTooltip(item)
  if not item.link then
    GameTooltip:AddLine(item.name)
    return
  end
  ItemTooltip(item)
  if (item.fees or 0) > 0 then Fact("Deposits lost so far", ns.Coins(item.fees)) end
  if (item.fees or 0) > 0 and item.profit then
    Fact("Profit after those", item.profit < 0 and Red(ns.Coins(item.profit)) or ns.Coins(item.profit))
  end
  if item.unit and not Unlisted(item) then Fact("Your price, each", Price(item.unit)) end
  if item.stage == "listed" then ChanceFacts(item) end
  if item.cheaper then
    local c = item.cheaper
    local name, color = unpack(UNDERCUT[c.level])
    local count = c.tiers and c.ahead .. " cheaper. " or ""
    Say(Colored(color, ("%s: %sLowest is %s each. %s"):format(name, count, ns.Coins(c.price), UndercutWhy(item))))
    Fact("Last look", ("%s, %s"):format(c.from, Since(c.t)))
    local tiers = c.tiers or {}
    for i = 1, math.min(5, #tiers) do Fact(tiers[i].qty .. " listed at", ns.Coins(tiers[i].unit)) end
    if #tiers > 5 then
      Say(("and %d more %s below yours"):format(#tiers - 5, #tiers == 6 and "price" or "prices"), 0.6, 0.6, 0.6)
    end
  end
  if item.look and item.look.newer then
    Say(("%d at your price were listed after yours, so they sell first."):format(item.look.newer))
  end
  if item.mine then Say("Yours, so it's not in the guild's books.") end
  if item.guilds then Say(THE_GUILDS) end
  if item.donors then DonorLines(item.donors) end
end

local STAGE_COLOR = {
  unsure = "ffffd100", bag = "ffffffff", hand = "ffffffff", ended = "ffff9966", listed = "ff33ccff", soon = "ffffd100",
  booked = "ff66ff66", paid = "ff9d9d9d",
}
local SOLD = { soon = 1, booked = 2, paid = 3 } -- in the order they happen

-- its text and color, one color for all of it, coins too
local function StageText(item)
  if item.stage == "hand" and ns.sale and ns.sale.id == item.id then return Colored("ffffd100", "Listing now") end
  local color = STAGE_COLOR[(item.hold or item.guilds) and "ended" or item.stage]
  if not item.cheaper then return Colored(color, item.text) end
  return Tinted(UNDERCUT[item.cheaper.level][2], item.text)
end

-- how wide "Cancel (Open AH)" is, and the ones next to each other
local CANCEL, BUTTON = 118, 78

local STATUS = { title = "Status", most = 330, own = true, text = StageText, az = true, groups = true,
  sortBy = function(i) return (SOLD[i.stage] or 0) .. i.text end }

local SELL_FILTERS = {
  { name = "To sell", test = function(i) return i.stage == "hand" end, tail = 2 * BUTTON + 6,
    empty = "Nothing to sell. Take something out of the guild bank, or sell your own from My bag or My bank." },
  { name = "Whose is it?", test = function(i) return i.stage == "unsure" end, hides = true },
  { name = "Check your mail", test = function(i) return i.stage == "ended" end, hides = true },
  { name = "Listed", test = function(i) return i.stage == "listed" end },
  { name = "Undercut", test = function(i) return i.cheaper ~= nil end },
  { name = "Sold", test = function(i) return SOLD[i.stage] end, sort = { STATUS, WHEN } },
  { name = "My bag", test = function(i) return i.stage == "bag" or i.stage == "hand" and i.mine and i.inBags > 0 end,
    apart = true, tail = 3 * BUTTON + 12, about = "Your own things. The money is yours." },
}

local SELL_COLUMNS = {
  { title = "", most = 26, text = function(i) return Unlisted(i) and " " or "" end }, -- room for the tick box
  ITEM, QTY, AUCTION, VENDOR, ADVICE,
  STATUS, WHEN,
  { title = "Time left", most = 60, align = "RIGHT", spare = 3,
    text = function(i) return i.stage == "listed" and i.left or "" end,
    sortBy = function(i)
      local hours = i.stage == "listed" and (i.ends - time()) / 3600 or 0
      return hours < 1 and hours or math.floor(hours + 0.5)
    end },
  { title = "Sell chance", most = 72, align = "RIGHT", about = AboutChance,
    text = function(i) return i.stage == "listed" and ChanceText(i.odds) or "" end,
    sortBy = function(i)
      if i.stage ~= "listed" then return -1 end
      return i.odds and select(2, Chance(i.odds)) or 0
    end },
  { title = "Profit", coins = true, align = "RIGHT", own = true, spare = 1,
    text = function(i) if i.profit then return Coins(i.profit, i.profit < 0 and Red) end end,
    sortBy = function(i) return i.profit or -math.huge end,
    about = function()
      GameTooltip:AddLine("Profit")
      Say("After the cut and the deposits it already lost.")
      Say("Advice doesn't count those: they're gone, also at a vendor.")
    end },
  DONOR,
}

local function SellFacts(rows)
  local listed, worth, sold, gold, look = 0, 0, 0, 0, nil
  for _, item in ipairs(rows) do
    if item.stage == "listed" then
      listed, worth = listed + 1, worth + item.total
      if item.look then look = math.max(look or 0, item.look.t) end
    elseif item.stage == "soon" then
      sold, gold = sold + 1, gold + item.total
    end
  end
  local facts = {}
  if listed > 0 then facts[1] = ns.Coins(worth) .. " if it all sells" end
  if sold > 0 then
    facts[#facts + 1] = Colored("ff66ff66", sold .. " sold") .. ", " .. ns.Coins(gold) .. " on the way by mail"
  end
  if look then facts[#facts + 1] = "checked " .. Since(look) end
  return listed > 0 and listed .. " listed" or "Nothing listed", facts
end

-- as long as nothing lost a deposit, it's what Auction house says
local function AddProfit(items)
  local lost = false
  for _, item in ipairs(items) do lost = lost or item.total ~= nil and (item.fees or 0) > 0 end
  for _, item in ipairs(items) do item.profit = lost and item.total and item.total - (item.fees or 0) or nil end
end


local function Auction(item)
  if item.stage == "hand" then ns.StartSale(item.id) return end
  IfYours(item, function() ns.AuctionMine(item) end)
end

local function AskDonate(item)
  ns.Ask(("Donate %d x %s to the guild?"):format(item.qty, ns.Label(item.link)), function() ns.Donate(item) end)
end

local function CanAuction(item) return Unlisted(item) and not item.bound end
local function IsUnsure(item) return item.stage == "unsure" end
local function CanSell(item)
  return item.stage == "bag" or item.stage == "hand" and item.inBags > 0 and not item.hold
end

local SELL_ACTIONS = {
  { label = "Untrack", title = "Take it off this list", about = "The guild ledger still shows you took it.",
    shows = function(item) return item.stage == "hand" and not item.mine end, onClick = ns.Untrack },
  { label = "Untrack", title = "Take it off this list", about = "If it's listed, the auction stays up.",
    shows = function(item) return item.mine end, onClick = ns.Untrack },
  { label = "It's the guild's", title = "This was the guild's", about = "Goes in the guild ledger.",
    shows = IsUnsure, onClick = function(item) ns.SettleOwner(item, true) end },
  { label = "It's mine", title = "This was my own", about = "Goes in your own ledger.",
    shows = IsUnsure, onClick = function(item) ns.SettleOwner(item, false) end },
  { label = "Not a guild item", title = "Not a guild item", about = NOT_GUILDS, danger = true,
    shows = function(item) return item.strike ~= nil end,
    onClick = function(item) AskStrike(item.strike, item.link) end },
}

-- what you're selling, and the rest of your bags
local function SellRows()
  local rows = ns.SellList()
  for _, item in ipairs(ns.OtherItems()) do rows[#rows + 1] = item end
  for _, item in ipairs(rows) do
    if Unlisted(item) then
      Judge(item, 0)
    elseif item.link then
      item.worth = ns.Worth(item.link)
      if not SOLD[item.stage] then CompareVendor(item) end
    end
  end
  return rows
end

local function BuildSell(page)
  local SayTop, Filter = Top(page, SELL_FILTERS)
  local area = CreateFrame("Frame", nil, page)
  area:SetPoint("TOPLEFT", 0, -TOP)
  local _, RefreshPanel = BuildSalePanel(page)

  local list = List(area, { columns = SELL_COLUMNS, sort = { AUCTION }, hides = true, tooltip = SellTooltip,
    setup = function(row)
      row.queued = Look.Check(row, function(on)
        local item = row.item
        if item.stage == "bag" then
          IfYours(item, function() ns.AddMine(item) end)
          ns.Refresh() -- no tick until you say yes
          return
        end
        ns.SetHold(item.id, not on)
        if not on then ns.DropSale(item.id) end
      end)
      row.queued:SetPoint("LEFT", PAD, 0)
      Hint(row.queued, "Ready to sell", "Sell all queued lists what's ticked.")
      row.cancel = RowButton(row, "", CANCEL, "Cancel the auction",
        "It goes back on your To sell list. You lose the deposit.", ns.CancelAuction)
      row.auction = RowButton(row, "Auction it", BUTTON, "List it on the auction house",
        "You see the price first. Needs the auction house open.", Auction)
      row.vendor = RowButton(row, "Vendor it", BUTTON, "Sell all of it to a vendor",
        "Needs a vendor open. Buy it back to undo.", ns.VendorThis)
      row.vendor:SetPoint("LEFT", row.auction, "RIGHT", 6, 0)
      row.donate = RowButton(row, "Donate", BUTTON, "Give it to the guild",
        "Goes in the guild ledger and on To sell, with you as the donor.", AskDonate)
      row.donate:SetPoint("LEFT", row.vendor, "RIGHT", 6, 0)
    end,
    style = function(row, item)
      row:SetAlpha(item.stage == "paid" and 0.6 or 1)
      row.queued:SetShown(CanAuction(item))
      row.queued:SetChecked(item.stage == "hand" and not item.hold)
      row.cancel:SetShown(item.canCancel or false)
      row.cancel:SetText(ns.AtAuctionHouse() and "Cancel" or "Cancel (Open AH)")
      Enable(row.cancel, ns.AtAuctionHouse())
      row.auction:SetShown(CanAuction(item))
      Enable(row.auction, ns.AtAuctionHouse() and CanSell(item))
      row.vendor:SetShown(Unlisted(item) and item.vendor > 0)
      Enable(row.vendor, ns.AtMerchant() and CanSell(item))
      row.donate:SetShown(item.stage == "bag" and not item.guilds and not item.bound)
    end })
  function list.id(item)
    local which = item.auction or item.sale and item.sale.t or item.bound and "bound " or ""
    return item.stage .. which .. (item.id or item.key)
  end
  -- with a sale open below, a click on something else to sell goes on with that
  function list.click(item)
    if not ns.sale then list.Pick(item) elseif CanAuction(item) then Auction(item) end
  end

  local ShowActions = Actions(page, SELL_ACTIONS)
  local all = Button(page, "", 164, function() ns.SellAll() end)
  Foot(all, page, "RIGHT")
  all:SetMotionScriptsWhileDisabled(true)
  Hint(all, "List every ticked item", "One by one. Click Post for each.")
  local check = Button(page, "Check for undercuts", 164, function() ns.CheckUndercuts() end)
  check:SetPoint("RIGHT", all, "LEFT", -6, 0)
  check:SetMotionScriptsWhileDisabled(true)
  Hint(check, "Look up all your listings now", "Needs the auction house open.")

  local function ShowButtons()
    local open, queued = ns.AtAuctionHouse() and not ns.sale, #ns.Queue()
    all:SetText(("Sell all queued (%d)"):format(queued))
    Enable(all, open and queued > 0)
    local done, listed = ns.Checked()
    local checking = done < listed and ns.AtAuctionHouse()
    check:SetText(checking and ("Checking %d of %d"):format(done + 1, listed) or "Check for undercuts")
    Enable(check, open and listed > 0 and done == listed)
  end

  return function(opened)
    RefreshPanel()
    ShowButtons()
    local panel = ns.sale and 168 or 0
    area:SetPoint("BOTTOMRIGHT", 0, panel)
    if ns.sale then list.picked = "hand" .. ns.sale.id end

    local rows = SellRows()
    SayTop(SellFacts(rows))
    local items, filter = Filter(rows)
    AddProfit(items)
    list.tail = filter.tail or CANCEL
    local width, height = list.Show(items, filter.empty or "Nothing here.", opened, filter, rows)
    ShowActions(not ns.sale and list.item)
    return width, height + TOP + panel
  end
end

local LEDGER_FILTERS = {
  { name = "All", test = Any },
  { name = "Sold", test = function(r) return r.type == "Sale" or r.type == "Vendored" end },
  { name = "Listed", test = function(r) return r.type == "Listed" end },
  { name = "Taken", test = function(r) return r.type == "Taken" or r.type == "Withdrawn" end,
    about = "Out of the guild bank, by anyone." },
  { name = "Lost deposits", test = function(r) return r.type == "Lost deposit" end },
  { name = "Paid in", test = function(r) return r.type == "Paid to guild" end, hides = true },
  { name = "Paid out", test = function(r) return r.type == "Paid to you" end, hides = true },
}

local TYPE = { -- what it says for a kind of row, and its color
  Sale = { "Sold", "ffffffff" }, ["Paid to guild"] = { "Paid in", "ff66ff66" },
  ["Paid to you"] = { "Paid out", "ffffd100" }, ["Lost deposit"] = { "Lost deposit", "ffff6666" },
}
local function TypeText(item)
  local r = item.row
  if r.type == "Listed" then return Colored("ff33ccff", ("Listed (%dh)"):format(r.hours)) end
  local says = TYPE[r.type]
  return says and Colored(says[2], says[1]) or r.type
end

local function NetText(item)
  local r = item.row
  local color = r.pending and "ffffd100" or r.net > 0 and "ff66ff66" or "ffff6666"
  return Coins(r.net, function(text) return text ~= "" and Colored(color, text) or "" end)
end

-- a listing's price and deposit are gray, that money hasn't moved
local function RowCoins(item, copper) return Coins(copper, item.row.type == "Listed" and Gray) end
local function SalePrice(item)
  local r = item.row
  return r.type == "Listed" and r.unit * r.qty or r.gross or math.abs(r.paid or 0)
end
local function Toll(item)
  local r = item.row
  return r.type == "Listed" and r.deposit or (r.cut or 0) + (r.fee or 0)
end

local LEDGER_COLUMNS = {
  WHEN,
  { title = "What", most = 110, text = TypeText, az = true, groups = true,
    sortBy = function(i) return i.row.type end },
  { title = "Who", most = 100, az = true, groups = true,
    text = function(i) return ns.ShortName(i.row.char) or Colored(nil, "Unknown") end,
    sortBy = function(i) return i.row.char end },
  ITEM, QTY,
  { title = "Sale price", coins = true, align = "RIGHT", text = function(i) return RowCoins(i, SalePrice(i)) end,
    sortBy = SalePrice },
  { title = "Troll Toll", coins = true, align = "RIGHT", text = function(i) return RowCoins(i, Toll(i)) end,
    sortBy = Toll,
    about = function()
      GameTooltip:AddLine("Troll Toll")
      Say("What the auction house keeps: its cut and lost deposits.")
      Say(Colored(nil, "Gray: a deposit you get back if it sells."))
    end },
  { title = "Net", coins = true, align = "RIGHT", text = NetText, sortBy = function(i) return i.row.net end },
  { title = "Donor", most = 100, text = function(i) return ns.ShortName(i.row.donor) or "" end,
    az = true, groups = true, sortBy = function(i) return i.row.donor end },
}

local function LedgerTooltip(item)
  if item.link then item.worth = ns.Worth(item.link) end
  SellTooltip(item)
  local r = item.row
  if r.type == "Listed" then
    Fact("Listed at", ("%s each, for %s%d hours"):format(ns.Coins(r.unit), r.guess and "about " or "", r.hours))
    Fact(r.guess and "Deposit (estimate)" or "Deposit", ns.Coins(r.deposit))
    Say("Not counted yet. You get the deposit back if it sells.")
  end
  if r.pending then Say("Sold. Counts when the gold arrives by mail.", 1, 0.82, 0) end
  if (r.took or r.qty) > r.qty then Say(("Took %d and put %d back."):format(r.took, r.took - r.qty)) end
  if r.since then
    Say(("Gone since you last looked, %s. The bank's log doesn't say who."):format(date("%b %d %H:%M", r.since)))
  end
  if r.covered then Say("The guild's item. You pay for its lost deposits.") end
  if r.struck then Say("Crossed out, not counted.", 1, 0.4, 0.4) end
end

-- the line through a row that's crossed out, and the small X at its end
local function SetupLedgerRow(row)
  row.line = row:CreateTexture(nil, "OVERLAY")
  row.line:SetColorTexture(0.8, 0.8, 0.8, 0.6)
  row.line:SetHeight(1)
  row.line:SetPoint("LEFT", PAD, 0)
  row.line:SetPoint("RIGHT", row.tail, "LEFT", -6, 0)
  row.strike = CreateFrame("Button", nil, row)
  row.strike:SetSize(18, 18)
  row.strike:SetPoint("LEFT", row.tail)
  row.strike.icon = row.strike:CreateTexture(nil, "ARTWORK")
  row.strike.icon:SetAllPoints()
  row.strike:SetScript("OnClick", function()
    local item = row.item
    if item.row.struck then ns.Restore(item.row) else AskStrike({ item.row }, item.link) end
  end)
  Tip(row.strike, function()
    local struck = row.item.row.struck
    GameTooltip:AddLine(struck and "Undo" or "Not a guild item")
    Say(struck and "Puts it back in the guild ledger." or NOT_GUILDS)
  end)
end

local function StyleLedgerRow(row, item)
  local r = item.row
  Fade(row, r.struck and 0.45 or 1)
  row.line:SetShown(r.struck or false)
  row.strike:SetShown(r.struck or ns.CanStrike(r))
  row.strike.icon:SetTexture(r.struck and "Interface\\Buttons\\UI-RefreshButton"
    or "Interface\\RaidFrame\\ReadyCheck-NotReady")
end

-- sales whose gold is still on the way, the journal, and what others took
local function LedgerRows(side, books)
  local rows = side == "guild" and ns.TakenByOthers() or {}
  for _, r in ipairs((ns.OpenAuctions(side, books))) do rows[#rows + 1] = r end
  for i = #ns.db.journal, 1, -1 do
    local r = ns.db.journal[i]
    if ns.InBooks(r, side, books) then rows[#rows + 1] = r end
  end
  return rows
end

local COIN = "Interface\\Icons\\INV_Misc_Coin_01"

local function BuildLedger(page)
  local SayTop, Filter = Top(page, LEDGER_FILTERS)
  local side, sides = "guild", {}
  for i, choice in ipairs({ { "personal", "My own" }, { "guild", "The guild's" } }) do
    local id, label = unpack(choice)
    sides[id] = Look.Choice(page, label, 90, function()
      side = id
      ns.Refresh()
    end)
    sides[id]:SetPoint("TOPRIGHT", (1 - i) * 96, FILTERS)
  end

  local armed = false -- clicked once, the second click pays
  local pay = Button(page, "", 130, function()
    if armed then
      ns.SettleUp()
    else
      C_Timer.After(5, function()
        armed = false
        ns.Refresh()
      end)
    end
    armed = not armed
    ns.Refresh()
  end)
  Foot(pay, page, "RIGHT")
  local debt = Text(page, "big")
  debt:SetPoint("RIGHT", pay, "LEFT", -12, 0)

  local area = CreateFrame("Frame", nil, page)
  area:SetPoint("TOPLEFT", 0, -TOP)
  area:SetPoint("BOTTOMRIGHT")
  local list = List(area, { columns = LEDGER_COLUMNS, sort = { WHEN }, rows = 200, tooltip = LedgerTooltip,
    setup = SetupLedgerRow, style = StyleLedgerRow, tail = 20 })

  local function ShowDebt(owed)
    pay:SetShown(side == "guild")
    debt:SetShown(side == "guild")
    Enable(pay, ns.AtBank() and owed ~= 0)
    pay:SetText(armed and "Click to confirm" or owed < 0 and "Gimmie ma money" or "Pay the homies")
    debt:SetText(owed == 0 and "All paid up"
      or (owed > 0 and "You owe the guild " or "The guild owes you ") .. ns.Coins(math.abs(owed)))
  end

  return function(opened)
    local books = ns.Books(side)
    local t = ns.Totals(side, books)
    local toll, facts = t.cut + t.fees, {}
    if toll > 0 then table.insert(facts, ns.Coins(toll) .. " Troll Toll") end
    if t.paid > 0 then table.insert(facts, ns.Coins(t.paid) .. " paid in") end
    if t.paid < 0 then table.insert(facts, ns.Coins(-t.paid) .. " paid out") end
    SayTop((side == "guild" and "Guild profit " or "Your own profit ") .. ns.Coins(t.net), facts)
    ShowDebt(t.net - t.paid)
    for id, b in pairs(sides) do Look.Pick(b, id == side) end

    local all, items = LedgerRows(side, books), {}
    local found, filter = Filter(all)
    for i, r in ipairs(found) do
      items[i] = { row = r, link = ns.RowLink(r), icon = r.paid and COIN or nil, name = r.name, qty = r.qty, t = r.t,
        pending = r.pending }
    end
    local empty = #all > 0 and "Nothing here." or side == "guild" and "Nothing yet." or "No auctions of your own yet."
    local width, height = list.Show(items, empty, opened, filter, items)
    return width, height + TOP
  end
end

local HALF = INNER / 2 - 37 -- the text in each of the two boxes
local function BuildReport(page)
  local left, right = CreateFrame("Frame", nil, page), CreateFrame("Frame", nil, page)
  left:SetPoint("TOPLEFT")
  left:SetPoint("BOTTOMRIGHT", page, "BOTTOM", -5, 0)
  right:SetPoint("TOPRIGHT")
  right:SetPoint("BOTTOMLEFT", page, "BOTTOM", 5, 0)
  local preview, edit = Look.TextBox(right, HALF, true), Look.TextBox(left, HALF)
  for box, words in pairs({ [left] = "Copy this (Ctrl+C)", [right] = "Preview" }) do
    local label = Text(box, "label")
    label:SetPoint("TOPLEFT", 2, -34)
    label:SetText(words)
  end
  local choices, x = {}, 0

  -- sheet = its rows lined up, for the preview. for Discord that's the text without the backticks
  local function Fill(text, sheet)
    preview.Show(sheet or text:match("^```\n(.*)\n```$") or "")
    edit:SetWidth(sheet and HALF or INNER) -- the lines of ==== can be too wide in some fonts, no need to wrap them
    edit:SetText(text)
    edit:SetFocus()
    edit:HighlightText()
  end
  local function Report()
    if report.format ~= "discord" then
      Fill(ns.SheetText(report.kind, report.range, report.side, report.format == "csv"))
    elseif report.kind == "leaderboard" then
      Fill(ns.DiscordLeaderboard(report.range))
    else
      Fill(ns.DiscordReport(report.range, report.side))
    end
    for b, pick in pairs(choices) do Look.Pick(b, report[pick.what] == pick.id) end
  end
  local function Choice(what, id, label, width, foot)
    local b = Look.Choice(page, label, width, function()
      report[what] = id
      if report.kind == "leaderboard" and report.side == "personal" then -- there's none for just you
        if what == "side" then report.kind = "receipt" else report.side = "guild" end
      end
      Report()
    end)
    if foot then Foot(b, page, "LEFT", x) else b:SetPoint("TOPLEFT", x, 0) end
    x = x + width + 6
    choices[b] = { what = what, id = id }
  end
  local function Divide()
    Look.Divider(page):SetPoint("CENTER", page, "TOPLEFT", x + 3, -12)
    x = x + 12
  end
  Choice("kind", "receipt", "Receipt", 76)
  Choice("kind", "leaderboard", "Leaderboard", 100)
  Divide()
  Choice("range", "today", "Today", 76)
  for _, hours in ipairs({ "24h", "48h", "72h" }) do Choice("range", hours, hours, 50) end
  Choice("range", "week", "7 days", 76)
  Choice("range", "all", "All time", 76)
  Divide()
  Choice("side", "guild", "The guild's", 76)
  Choice("side", "personal", "My own", 76)
  x = 0
  Choice("format", "sheets", "Format for Sheets", 140, true)
  Choice("format", "discord", "Format for Discord", 140, true)
  Choice("format", "csv", "Format CSV", 100, true)

  return function(opened)
    if opened then Report() end
    return INNER, MOST[2] -- always the same size, however long the text is
  end
end

local ROWS, COLUMNS = ns.ROWS, ns.COLUMNS
local CELL, GAP = 44, 6 -- from one square to the next, and how much of that is empty
local GRID = 32 -- where the squares start
local CIRCLE = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

-- a picture of a bank tab, laid out like the real one. returns fill(items, reserved, paint, focus) and its slots.
-- focus = the label to show off: its squares get more color, and the rest fades
local function Grid(page, x)
  local cells = {}
  for slot = 1, ns.SLOTS do
    local cell = CreateFrame("Button", nil, page)
    cell:SetSize(CELL - GAP, CELL - GAP)
    cell:SetPoint("TOPLEFT", x + math.floor((slot - 1) / ROWS) * CELL, -GRID - (slot - 1) % ROWS * CELL)
    cell:SetHitRectInsets(0, -GAP, 0, -GAP) -- no gaps for the mouse
    local back = cell:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(1, 1, 1, 0.05)
    cell.icon = cell:CreateTexture(nil, "ARTWORK")
    cell.icon:SetAllPoints()
    cell.tint = cell:CreateTexture(nil, "ARTWORK", nil, 1) -- the color of its kind, over the item
    cell.tint:SetAllPoints()
    cell.ring = cell:CreateTexture(nil, "OVERLAY")
    cell.ring:SetTexture(CIRCLE)
    cell.ring:SetSize(9, 9)
    cell.ring:SetPoint("TOPLEFT", 2, -2)
    cell.rarity = cell:CreateTexture(nil, "OVERLAY", nil, 1)
    cell.rarity:SetTexture(CIRCLE)
    cell.rarity:SetSize(7, 7)
    cell.rarity:SetPoint("CENTER", cell.ring)
    cell.count = cell:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    cell.count:SetPoint("BOTTOMRIGHT", -4, 4)
    cells[slot] = cell
  end
  return function(items, reserved, paint, focus)
    local colors = {}
    for _, b in ipairs(ns.Brushes()) do colors[b.name] = b.color end
    for slot, cell in ipairs(cells) do
      local item = items[slot] or reserved[slot]
      cell.item, cell.paint = item, paint[slot]
      cell.icon:SetShown(item ~= nil)
      cell.ring:SetShown(item ~= nil)
      cell.rarity:SetShown(item ~= nil)
      cell.count:SetText(item and item.qty > 1 and item.qty or "")
      if item then
        cell.icon:SetTexture(item.icon)
        local r, g, b = C_Item.GetItemQualityColor(item.quality)
        cell.ring:SetVertexColor(r, g, b)
        cell.rarity:SetVertexColor(r * 0.8, g * 0.8, b * 0.8) -- darker inside, so white has a border too
      end
      cell.kind = (cell.paint == ns.RESERVED or not item) and cell.paint or item and item.group
      local strong = focus and cell.paint == focus
      local name = strong and focus or cell.kind
      cell.tint:SetShown(name ~= nil)
      if name then
        cell.r, cell.g, cell.b = Look.RGB(colors[name])
        cell.tint:SetColorTexture(cell.r, cell.g, cell.b, strong and 0.55 or 0.35)
      end
      cell:SetAlpha((not focus or name == focus) and 1 or 0.4)
    end
  end, cells
end

local function ViewOnly(tab) return tab and (tab.locked or tab.protected) end
local function CanPaint(tab) return tab and not ViewOnly(tab) and not ns.Sorting() end

-- hold the mouse button and move over squares to paint them. start on one that has that paint, and it comes off.
-- without a label it moves all squares of a color, and a click picks its label.
-- view is what the Sort bank page has going on:
--   tab = the one it shows, brush = the label you picked, hovered = the type under the mouse
--   grab = what you're dragging: { name, squares, paint = all of it from before, x, y, by, moved }
local function Painter(page, cells, view)
  local painter = CreateFrame("Frame", nil, page)
  local erase, going, lastX, lastY = false, false, 0, 0
  painter:Hide()

  local function Mouse() -- from the top left corner of the picture
    local x, y = GetCursorPosition()
    local scale = page:GetEffectiveScale()
    return x / scale - cells[1]:GetLeft(), cells[1]:GetTop() - y / scale
  end

  local function Stroke(slot)
    local tab, brush = view.tab.tab, view.brush
    if (ns.Paint(tab)[slot] == brush) ~= erase then return end
    going = ns.PaintSlot(tab, slot, not erase and brush or nil, going) or going
  end

  -- a fast mouse skips squares, so go there in small steps
  local function StrokeTo(x, y)
    local steps = math.max(1, math.ceil(math.max(math.abs(x - lastX), math.abs(y - lastY)) / CELL * 2))
    for i = 1, steps do
      local column = math.floor((lastX + (x - lastX) * i / steps) / CELL)
      local row = math.floor((lastY + (y - lastY) * i / steps) / CELL)
      if column >= 0 and column < COLUMNS and row >= 0 and row < ROWS then Stroke(column * ROWS + row + 1) end
    end
    lastX, lastY = x, y
  end

  -- all of its paint, or where its items go if it doesn't have any
  local function Grab(name)
    local squares, paint = {}, ns.Paint(view.tab.tab)
    for slot, painted in pairs(paint) do if painted == name then squares[slot] = true end end
    if not next(squares) then
      for slot, cell in ipairs(cells) do if cell.kind == name and not cell.paint then squares[slot] = true end end
    end
    if not next(squares) then return end
    local x, y = Mouse()
    view.grab = { name = name, squares = squares, paint = CopyTable(paint),
      x = math.floor(x / CELL), y = math.floor(y / CELL), by = 0 }
    painter:Show()
    ns.Refresh()
  end

  local function DragTo(x, y)
    local grab = view.grab
    local columns, rows = math.floor(x / CELL) - grab.x, math.floor(y / CELL) - grab.y
    if columns ~= 0 or rows ~= 0 then grab.moved = true end -- so it's no click any more
    local paint, by = ns.MovePaint(grab.paint, grab.name, grab.squares, columns, rows)
    if by == grab.by then return end
    grab.by = by
    going = ns.SetPaint(view.tab.tab, paint, going) or going
  end

  local function Drop()
    if going and view.grab.by == 0 then ns.UndoPaint(view.tab.tab) end -- back where it was
    view.grab = nil
    ns.Refresh()
  end

  painter:SetScript("OnUpdate", function()
    if not IsMouseButtonDown("LeftButton") or not CanPaint(view.tab) or not (view.grab or view.brush) then
      painter:Hide()
      if view.grab then Drop() end
    elseif view.grab then
      DragTo(Mouse())
    else
      StrokeTo(Mouse())
    end
  end)

  function painter.Start(slot, cell)
    GameTooltip:Hide()
    going = false
    if view.brush then
      erase = cell.paint == view.brush
      lastX, lastY = Mouse()
      painter:Show()
      Stroke(slot)
    elseif cell.kind then
      Grab(cell.kind)
    end
  end
  return painter
end

local function CellTooltip(cell, view)
  local item, reserved = cell.item, cell.paint == ns.RESERVED
  if not item and not cell.paint then return false end
  if item then
    GameTooltip:SetHyperlink(item.link)
    if not reserved then Say(item.group, Look.RGB(item.color)) end
    Fact("Value, each", Price(ns.Value(item.link)))
  end
  if reserved then
    Say("Reserved: never sold, never sorted.", 1, 0.4, 0.4)
  elseif cell.paint and not (item and item.group == cell.paint) then
    Say(cell.paint .. " go here first.", cell.r, cell.g, cell.b)
  end
  if not CanPaint(view.tab) then return end
  if view.brush then return Say(("Right-click to let go of %s."):format(view.brush)) end
  if cell.kind then Say(("Click to pick %s, drag to move all of it."):format(cell.kind)) end
  if item then Say("Right-click to move it in or out of Quest, raid and keys.") end
end

-- a label for everything you can paint with. click it to pick it, drag it onto another one to change the order.
-- returns a function to redraw them. legend = the groups in this tab, see ns.SortPreview
local function Labels(page, x, width, view)
  local chips, dragged = {}, nil
  local ghost = CreateFrame("Frame", nil, page) -- its name, stuck to the mouse
  ghost:SetFrameStrata("TOOLTIP")
  ghost:SetSize(1, 1)
  ghost:Hide()
  local ghostText = Text(ghost, "big")
  ghostText:SetPoint("BOTTOMLEFT", 12, 4)
  ghost:SetScript("OnUpdate", function()
    local mouseX, mouseY = GetCursorPosition()
    local scale = ghost:GetEffectiveScale()
    ghost:ClearAllPoints()
    ghost:SetPoint("CENTER", UIParent, "BOTTOMLEFT", mouseX / scale, mouseY / scale)
  end)

  local function Chip(i)
    local chip = CreateFrame("Button", nil, page)
    chip:SetSize(width, 20)
    chip:SetPoint("TOPLEFT", x, -GRID - math.floor((i - 1) * (ROWS * CELL - GAP - 20) / (#ns.Brushes() - 1)))
    chip.back = chip:CreateTexture(nil, "BACKGROUND")
    chip.back:SetAllPoints()
    chip.text = Text(chip)
    chip.text:SetPoint("LEFT", 8, 0)
    Look.RowHighlight(chip)
    Tip(chip, function()
      GameTooltip:AddLine(chip.brush.name)
      if chip.brush.name == ns.RESERVED then
        Say("Paint squares for what the guild keeps. Never sold, never sorted.")
      else
        Say("Paint squares for these. They fill up first, the rest goes where there's room.")
        Say("Drag it onto another label to change the order.")
      end
      if chip.brush.name == view.brush then Say("Paint a square again to clear it. Click here again to let go.") end
    end)
    chip:SetScript("OnClick", function()
      view.brush = view.brush ~= chip.brush.name and chip.brush.name or nil
      ns.Refresh()
    end)
    chip:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    chip:RegisterForDrag("LeftButton")
    chip:SetScript("OnDragStart", function()
      if chip.brush.name == ns.RESERVED or ns.Sorting() then return end
      dragged = chip.brush.name
      ghostText:SetText(Colored("ff" .. chip.brush.color, dragged))
      ghost:Show()
      GameTooltip:Hide()
    end)
    chip:SetScript("OnDragStop", function()
      local name = dragged
      dragged = nil
      ghost:Hide()
      for _, other in ipairs(name and chips or {}) do
        if other.brush.name ~= ns.RESERVED and other:IsMouseOver() then
          return ns.MoveGroup(name, other.brush.name)
        end
      end
    end)
    chips[i] = chip
    return chip
  end

  return function(legend, opened)
    if opened then
      dragged = nil
      ghost:Hide()
    end
    local stacks = {}
    for _, g in ipairs(legend) do stacks[g.name] = g.stacks end
    for i, b in ipairs(ns.Brushes()) do
      local chip, n = chips[i] or Chip(i), stacks[b.name]
      local on, under = b.name == view.brush, b.name == view.hovered
      chip.brush = b
      local text = n and ("%s (%d)"):format(b.name, n) or b.name
      chip.text:SetText(Colored((on or under) and "ffffffff" or "ff" .. b.color, text))
      local r, green, blue = Look.RGB(b.color)
      chip.back:SetColorTexture(r, green, blue, on and 0.6 or under and 0.45 or 0.15)
      chip:SetAlpha((on or under or n or b.name == ns.RESERVED) and 1 or 0.6)
    end
  end
end

local function SortStatus(tab, preview)
  if not tab then return "" end
  if ns.Sorting() then return preview and ("Sorting, %d to go."):format(preview.moves) or "Sorting..." end
  local why = ns.CantSort(tab)
  if why then return ViewOnly(tab) and "Preview only. " .. why or why end
  if not preview then return "Loading the items..." end

  local crowded, extra = "", preview.extra
  if extra then
    crowded = (" No room to clear the reserved squares: %d stack%s too many."):format(extra, extra == 1 and "" or "s")
  end
  if preview.moves > 0 then
    local moves = preview.moves == 1 and "1 move." or ("%d moves."):format(preview.moves)
    return moves .. crowded .. " " .. (ns.SortNote(tab.tab, false) or "")
  end
  local done = ns.SortNote(tab.tab, true)
  if not done then
    done = next(preview.now) and "Already sorted." or next(preview.reserved) and "Everything in this tab is reserved."
      or "This tab is empty."
  end
  return done .. crowded
end

-- Undo, Reset and Auto-assign, up to x. returns a function to refresh them
local function PaintButtons(page, x, y, view)
  local auto = Button(page, "Auto-assign", 110, function()
    local tab = view.tab.tab
    local function Go() ns.AutoPaint(tab) end
    for _, name in pairs(ns.Paint(tab)) do
      if name ~= ns.RESERVED then
        return ns.Ask(("Paint %s again?\nReserved squares stay."):format(view.tab.name), Go)
      end
    end
    Go()
  end)
  auto:SetPoint("TOPRIGHT", page, "TOPLEFT", x, y)
  Hint(auto, "Paint it for me", "Every type in this tab gets its own columns. Reserved squares stay.")
  local clear = Button(page, "Reset", 70, function()
    local tab = view.tab.tab
    ns.Ask(("Clear all the paint in %s?\nReserved squares too."):format(view.tab.name), function()
      ns.SetPaint(tab, {})
    end)
  end)
  clear:SetPoint("RIGHT", auto, "LEFT", -6, 0)
  local undo = Button(page, "Undo", 60, function() ns.UndoPaint(view.tab.tab) end)
  undo:SetPoint("RIGHT", clear, "LEFT", -6, 0)
  return function(loaded)
    local tab = view.tab
    local can = CanPaint(tab)
    Enable(auto, can and loaded)
    Enable(clear, can and next(ns.Paint(tab.tab)) ~= nil)
    Enable(undo, can and ns.CanUndo(tab.tab))
  end
end

-- a label with a button for each name next to it. returns all of that, and { [name] = button }
local function ButtonRow(page, words, names, width, onPick)
  local box, buttons = CreateFrame("Frame", nil, page), {}
  local label = Text(box)
  label:SetPoint("LEFT")
  label:SetText(words)
  local x = label:GetUnboundedStringWidth() + 8
  for i, name in ipairs(names) do
    local b = Look.Choice(box, name, width, function() onPick(name) end)
    b:SetPoint("LEFT", x + (i - 1) * (width + 6), 0)
    buttons[name] = b
  end
  box:SetSize(x + #names * (width + 6) - 6, 24)
  return box, buttons
end

-- how the items inside a group get sorted: by what over the picture, and from which side under it. returns a function
-- to refresh them
local function SortChoices(page, left, right, below)
  local order, orders = ButtonRow(page, "Inside a group, by", ns.SORT_BY, 76, ns.SetSortBy)
  order:SetPoint("TOPRIGHT", page, "TOPLEFT", right, 0)
  for by, b in pairs(orders) do Hint(b, by, "Click it again to turn it around.") end
  local align, sides = ButtonRow(page, "Align", ns.ALIGN, 60, ns.SetAlign)
  align:SetPoint("TOPLEFT", left, below)
  for side, b in pairs(sides) do
    b:SetMotionScriptsWhileDisabled(true)
    Hint(b, "Align " .. side:lower(), ("Fills every group from the %s."):format(side:lower()))
  end
  return function()
    local guild = ns.GuildSettings()
    for by, b in pairs(orders) do Look.PickOrder(b, by == guild.sortBy, ns.SortsUp()) end
    for side, b in pairs(sides) do Look.Pick(b, side == guild.align) end
  end
end

-- the bank tab that's being sorted, the one you picked, or the one the bank shows. a locked one only if you picked it
local function SortedTab(bankTabs)
  local sorting, first = ns.Sorting(), nil
  local want = sorting and sorting.tab or bankTab ~= "All" and bankTab or GetCurrentGuildBankTab()
  for _, t in ipairs(bankTabs) do
    if t.tab == want and (t.tab == bankTab or not t.locked) then return t end
    if not t.locked then first = first or t end
  end
  return first or bankTabs[1]
end

local LABEL = 176 -- how wide a label is
local function BuildSort(page)
  local Mark
  page, Mark = LastKnown(page, GUILDS)
  local side = math.floor((INNER - COLUMNS * CELL + GAP - LABEL - 12) / 2) -- the labels, and the picture next to them
  local left, below = side + LABEL + 12, -GRID - ROWS * CELL
  local right = left + COLUMNS * CELL - GAP
  local Fill, cells = Grid(page, left)
  local title = Text(page, "label")
  title:SetPoint("LEFT", page, "TOPLEFT", left, -12)
  title:SetText("After sorting")
  local empty = Text(page, "off")
  empty:SetPoint("CENTER", page, "TOPLEFT", left + COLUMNS / 2 * CELL, below + ROWS / 2 * CELL)
  local status = Text(page)
  Foot(status, page, "LEFT")
  status:SetWidth(INNER - 310)

  local view = {} -- see Painter
  local go = Button(page, "Sort this tab", 164, function()
    if ns.Sorting() then ns.StopSort("Sorting stopped.") else ns.SortTab(view.tab) end
  end)
  Look.Main(go)
  Foot(go, page, "RIGHT")
  local reset = Button(page, "Default order", 120, function() ns.ResetGroups() end)
  reset:SetPoint("RIGHT", go, "LEFT", -6, 0)
  local painter, ShowLabels = Painter(page, cells, view), Labels(page, side, LABEL, view)
  local ShowPaint = PaintButtons(page, right, below - 4, view)
  local ShowChoices = SortChoices(page, left, right, below - 4)

  local preview
  local function Draw(opened)
    -- with a label picked its squares stand out, so then only the label shows what's under the mouse
    local focus = view.grab and view.grab.name or not ns.Sorting() and view.brush or view.hovered
    local paint = view.tab and ns.Paint(view.tab.tab) or {}
    Fill(preview and preview.plan or {}, preview and preview.reserved or {}, paint, focus)
    ShowLabels(preview and preview.legend or {}, opened)
  end
  local function Hover(name)
    view.hovered = name
    Draw()
  end
  for slot, cell in ipairs(cells) do
    cell:HookScript("OnEnter", function() Hover(cell.kind) end)
    cell:HookScript("OnLeave", function() Hover(nil) end)
    Tip(cell, function() return not painter:IsShown() and CellTooltip(cell, view) end)
    cell:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    cell:SetScript("OnMouseDown", function(_, button)
      if button == "LeftButton" and not IsModifiedClick() and CanPaint(view.tab) then painter.Start(slot, cell) end
    end)
    cell:SetScript("OnClick", function(_, button)
      local link = cell.item and cell.item.link
      if button == "RightButton" and view.brush then
        view.brush = nil
        GameTooltip:Hide()
        ns.Refresh()
      elseif button == "RightButton" then
        if link and CanPaint(view.tab) then ns.ToggleSpecial(link) end
      elseif IsModifiedClick() then
        if link then HandleModifiedItemClick(ns.Label(link)) end
      elseif not view.brush and not ns.Sorting() and not (view.grab and view.grab.moved) then
        view.brush = cell.kind
        ns.Refresh()
      end
    end)
  end

  local function About(t) return t.locked and "Preview only. Your rank can't move items in this tab." or nil end

  return function(opened)
    if opened then
      view.grab, view.brush, view.hovered = nil, nil, nil
      painter:Hide()
    end
    local nothing, strip = Mark()
    local sorting, bankTabs = ns.Sorting(), ns.BankTabs()
    local tab = SortedTab(bankTabs)
    view.tab = tab
    preview = tab and ns.SortPreview(tab.tab)
    ShowBankTabs(bankTabs, tab and tab.tab, About)
    Draw(opened)
    ShowPaint(preview ~= nil)
    ShowChoices()
    reset:SetShown(ns.GuildSettings().sortOrder ~= nil)
    Enable(reset, not sorting)
    empty:SetText(nothing and (ns.AtBank() and "Loading the guild bank..." or "Open the guild bank to sort it.") or "")
    go:SetText(sorting and "Stop" or "Sort this tab")
    Enable(go, sorting or preview and preview.moves > 0 and not ns.CantSort(tab))
    status:SetText(SortStatus(tab, preview))
    return INNER, 40 - below + strip
  end
end

-- the page with the keys. it needs boxes and buttons the game's settings don't have
local function BuildDataPage(page)
  local x, y = 10, -10
  local function Line(kind, text, gap)
    local t = Text(page, kind)
    t:SetPoint("TOPLEFT", x, y)
    t:SetText(text)
    y = y - (gap or 22)
    return t
  end
  local function Row(label, box)
    box:SetPoint("LEFT", Line("label", label, 32), "LEFT", 190, 0)
    return box
  end

  -- a button that opens a box with text to copy. the game can't open files or links
  local function Copy(label, width, text, how, before)
    local b = Button(page, label, width, function() ns.CopyText(text, how) end)
    if before then b:SetPoint("LEFT", before, "RIGHT", 4, 0) else b:SetPoint("TOPLEFT", x, y) y = y - 32 end
    return b
  end

  Line("big", "Blizzard auction data (optional)", 30)
  Line("body", "Gets prices from Blizzard every hour and counts sales per day.", 28)
  if not ns.HasHelper() then
    Line("body", "Needs Windows, a free Blizzard key and the GitHub version.", 28)
    Copy("Copy GitHub link", 150, "https://github.com/0xVANISHED/sweaty-guild-accountant/releases",
      "Ctrl+C, then paste it in your browser.")
    return function() end
  end

  local note, Refresh
  local function Key(label, field)
    return Row(label, Look.Secret(page, 330, function() return ns.MaskedKey(field) end, function(text)
      note:SetText(ns.SetKey(field, text) and Colored("ff66ff66", "Saved. Works after you log out.")
        or Colored("ffff6666", "Not a key: only letters and numbers."))
    end))
  end
  local id, secret = Key("Client ID", "clientId"), Key("Client secret", "secret")
  -- a button for each name. returns Show(picked)
  local function Choices(label, names, onPick, Says)
    local buttons = {}
    for i, name in ipairs(names) do
      local b = Look.Choice(page, Says and Says(name) or name, #name * 7 + 26, function() onPick(name) end)
      if i == 1 then Row(label, b) else b:SetPoint("LEFT", buttons[i - 1], "RIGHT", 2, 0) end
      buttons[i] = b
    end
    return function(picked)
      for i, name in ipairs(names) do Look.Pick(buttons[i], name == picked) end
    end
  end
  local ShowRegion = Choices("Region", ns.REGIONS, function(region)
    ns.SetKey("region", region)
    Refresh()
  end, string.upper)
  local ShowType = Choices("Realm type", ns.REALM_TYPES, function(realmType)
    ns.FindHouses(realmType)
    Refresh(true)
  end)
  local names = {}
  local function House(label, field)
    local box = Row(label, Look.Number(page, 60, function(n)
      if n > 0 and n ~= ns.HouseNumber(field) then
        ns.SetHouse(field, n)
        Refresh()
      end
    end))
    names[field] = Text(page)
    names[field]:SetPoint("LEFT", box, "RIGHT", 10, 0)
    return box
  end
  local faction, neutral = House("Your auction house", "faction"), House("Neutral auction house", "neutral")
  local find = Button(page, "Find my auction house", 170, function()
    local found = ns.FindHouses()
    Refresh(true)
    note:SetText(found and Colored("ff66ff66", "Found it. Works after you log out.")
      or Colored("ffff6666", "The game won't say. Pick your realm type above."))
  end)
  find:SetPoint("LEFT", faction, "RIGHT", 150, 0)
  Hint(find, "Find my auction house", "Each of your characters has its own.")
  note = Line("body", "", 28)

  local forget = Button(page, "Forget keys", 110, function()
    ns.SetKey("clientId", nil)
    ns.SetKey("secret", nil)
    note:SetText("Keys cleared. Log out to remove them from disk.")
    Refresh()
  end)
  forget:SetPoint("TOPLEFT", 8, y)
  y = y - 40
  local data, status = Line("body", ""), Line("body", "", 30)
  local get = Button(page, "", 200, function()
    ns.GetNewData()
    Refresh()
  end)
  get:SetPoint("LEFT", data, "RIGHT", 12, 0)
  Hint(get, "Blizzard's auction data", "Loads the newest copy. Opening the auction house usually does too.")
  Line("body", "Setup: get a free key, enter it above, quit the game, then run the setup.", 22)
  local how = "Ctrl+C, then Win+R and paste.\nGame installed somewhere else? Change the first part."
  local b = Copy("Copy key website", 130, "https://develop.battle.net/access/clients",
    "Ctrl+C, then paste it in your browser.")
  b = Copy("Copy setup path", 130, ns.ToolPath("Set up auction data.cmd"), how, b)
  b = Copy('Copy "run it now" path', 160, ns.ToolPath("Get auction data now.cmd"), how, b)
  Copy("Copy spreadsheet path", 160, ns.ToolPath("Export ledger.cmd"), how, b)
  Line("body", "Keys are saved unencrypted, so don't share SweatyGuildAccountant_Data.lua.", 18)

  function Refresh(opened)
    id.Fill()
    secret.Fill()
    ShowRegion(ns.Region())
    if opened then
      faction:SetText(tostring(ns.HouseNumber("faction") or ""))
      neutral:SetText(tostring(ns.HouseNumber("neutral") or ""))
      note:SetText("")
    end
    for field, name in pairs(names) do name:SetText(ns.HouseName(ns.HouseNumber(field)) or "") end
    ShowType((select(2, ns.HouseName(ns.HouseNumber("faction")))))
    local t, last = ns.MarketTime(), SweatyGuildAccountantFeedStatus
    data:SetText(t and ("Listings as of %s."):format(Since(t)) or "No auction data yet.")
    Look.Fit(get, ns.CanLoadData() and "Get new auction data" or "Reload for auction data")
    status:SetText(last and ("Helper, %s: %s"):format(Since(last.t), last.text) or "The helper hasn't run yet.")
  end
  return Refresh
end

-- one text with everything, for whoever has to find a bug. and a place to read one that somebody sent you
local function BuildDebugPage(page)
  local y = -10
  local function Line(kind, text, gap)
    local t = Text(page, kind)
    t:SetPoint("TOPLEFT", 10, y)
    t:SetText(text)
    y = y - (gap or 20)
    return t
  end

  Line("big", "Found a bug?", 30)
  Line("body", "Copy this and send it to whoever fixes it. Discord turns it into a file by itself.")
  Line("body", "It's everything: your ledger, your own items and sales, your guilds, your list of addons.")
  Line("body", "So don't post it in public. Your Blizzard keys are never in it.", 26)
  local copy = Button(page, "Copy debug data", 150, ns.CopyDebug)
  copy:SetPoint("TOPLEFT", 8, y)
  local errors = Text(page)
  errors:SetPoint("LEFT", copy, "RIGHT", 10, 0)
  y = y - 48

  Line("big", "Somebody sent you one?", 30)
  Line("body", "Only to read. None of it goes in your own books.", 26)
  local box
  local open = Button(page, "Read debug data", 150, function()
    ns.PasteText("Paste what they sent you.", function(text)
      local debug = ns.ReadDebug(text)
      if not debug then ns.Print("That's not whole debug data.") return end
      box:SetText(ns.DebugReport(debug))
      box:SetCursorPosition(0)
    end)
  end)
  open:SetPoint("TOPLEFT", 8, y)
  local room = CreateFrame("Frame", nil, page)
  room:SetPoint("TOPLEFT", 6, y + 20) -- the box leaves 56 for a title
  room:SetPoint("BOTTOMRIGHT", -26, 0)
  box = Look.TextBox(room, 570)

  return function()
    local n = ns.CountErrors()
    errors:SetText(n == 0 and "No errors lately." or n == 1 and "1 error lately, it's in there."
      or n .. " errors lately, they're in there.")
  end
end

-- what's kept for each guild, also the ones you left, and for all of it. the game's Defaults button can't reach this
-- page
local function BuildGuildsPage(page)
  local picked, choices, Refresh = nil, {}, nil -- picked = a guild, or nil for everything
  local all, body, bottom = CreateFrame("Frame", nil, page), CreateFrame("Frame", nil, page),
    CreateFrame("Frame", nil, page)

  local y = 0
  local function Row(label, parent)
    local t, value = Text(parent or body, "label"), Text(parent or body)
    t:SetPoint("TOPLEFT", 10, y)
    t:SetText(label)
    value:SetPoint("LEFT", t, "LEFT", 130, 0)
    y = y - 24
    return value, t
  end
  local guilds, everybody, rows, yours = Row("Guilds", all), Row("Your characters", all), Row("Ledger rows", all),
    Row("Your own", all)
  all:SetSize(600, -y)

  y = 0
  local ruleset, who, saved, selling, owed = Row("Ruleset"), Row("Your characters"), Row("Ledger rows"), Row("Selling"),
    Row("You owe")
  local paid = Button(body, "Paid", 60, function()
    local copper = ns.OwedToGuild(picked)
    ns.Ask(("Did you give %s the %s?"):format(picked, ns.Coins(copper)), function()
      ns.RecordPayment(copper, picked)
      Refresh()
    end)
  end)
  paid:SetPoint("LEFT", owed, "RIGHT", 12, 0)
  Hint(paid, "Paid", "You left, so the button at the guild bank can't do it.")

  local payer, payerLabel = Row("Lost deposits")
  local cover = Look.Check(body, function(on) ns.db.guilds[picked].coverDeposits = on or nil end)
  cover:SetPoint("LEFT", payerLabel, "LEFT", 126, 0)
  payer:SetPoint("LEFT", cover, "RIGHT", 6, 0)
  payer:SetText("I pay them myself")
  Hint(cover, "Lost deposits", "Off: they come out of the guild's profit. Only counts for new ones.")

  local noTabs = Row("Protected tabs")
  local boxes = {} -- one for each tab the bank can have
  for tab = 1, MAX_GUILDBANK_TABS or 8 do
    local box = Look.Check(body, function(on) ns.ProtectTab(tab, on, picked) end)
    box:SetPoint("TOPLEFT", tab % 2 == 1 and 136 or 360, y + 30 - math.floor((tab - 1) / 2) * 26)
    box.name = Text(box)
    box.name:SetPoint("LEFT", box, "RIGHT", 6, 0)
    Hint(box, "Protected", "Never sold, never sorted.")
    boxes[tab] = box
  end
  body:SetSize(600, 88 - y)

  y = 0
  bottom:SetSize(600, 60)
  local last, label = Row("Backup", bottom)
  local keep = Look.Check(bottom, function(on) (ns.db.guilds[picked or ""] or ns.db.settings).backup = on end)
  keep:SetPoint("LEFT", label, "LEFT", 126, 0)
  if ns.HasHelper() then last:SetPoint("LEFT", keep, "RIGHT", 6, 0) else keep:Hide() end
  Tip(keep, function()
    GameTooltip:AddLine("Backup")
    Say(("A copy of %s in your Documents, after you log out."):format(picked and "its books" or "everything"))
  end)
  local function PutBack(text)
    local backup = ns.ReadBackup(text)
    if not backup then ns.Print("That's not a whole backup.") return end
    local from, lost = ns.BackupFrom(backup), ns.NotInBackup(backup)
    local ask = "%s goes back to how it was on %s."
    if backup.all then
      ask = "%s goes back to how it was on %s: all guilds, your own items and sales, and the settings."
      if from then ask = ask .. "\nIt's from %s." end
    elseif from then
      ask = "Take over the books of %s, as of %s, from %s?\nThey still have the items to sell, and the guild's gold."
    end
    if lost > 0 then ask = ask .. "\n" .. Colored("ffff9966", "Newer ledger rows that go away: " .. lost) end
    ns.Ask(ask:format(backup.guild or "Everything", date("%b %d, %H:%M", backup.t), from), function()
      ns.PutBack(backup)
      if backup.all then
        ns.UseDaylight(ns.db.settings.daylight)
        ns.ShowMinimapButton(not ns.db.settings.minimap.hide)
      end
      picked = backup.guild
      Refresh()
    end)
  end
  local restore = Button(bottom, "", 190, function() ns.PasteText("Paste a backup here.", PutBack) end)
  restore:SetPoint("TOPLEFT", 8, y - 8)
  Hint(restore, "Restore", "From a backup, of a guild or of everything. It asks first.\n"
    .. "Yours are in Documents\\Sweaty Guild Accountant.")
  local copy = Button(bottom, "Copy backup", 110, function()
    ns.CopyText(ns.BackupText(picked), "Ctrl+C, then paste it in a file.")
  end)
  copy:SetPoint("LEFT", restore, "RIGHT", 4, 0)
  Tip(copy, function()
    GameTooltip:AddLine("Copy backup")
    Say(picked and "To keep, or for whoever does the books next. Only has what's the guild's."
      or "All guilds, your own items and sales, prices and settings. Only for you.")
  end)
  local function Before() return picked and ns.db.undo[picked] or not picked and ns.db.undoAll or nil end
  local undo = Button(bottom, "Undo restore", 110, function() PutBack(Before().text) end)
  undo:SetPoint("LEFT", copy, "RIGHT", 4, 0)
  local renamed = Button(bottom, "It has a new name", 150, function() ns.AskRenamed(picked) end)
  renamed:SetPoint("LEFT", undo, "RIGHT", 4, 0)
  Hint(renamed, "It has a new name", "The same guild as the one you're in now? Then its books move along.")

  -- everything is the last one, after a line
  local apart = Look.Divider(page)
  local function Choose(names)
    local x, top = 8, -8
    for i = 1, #names + 1 do
      choices[i] = choices[i] or Look.Plain(Look.Choice, page, "", 100, function(self)
        picked = self.guild
        Refresh()
      end)
      local b, name = choices[i], names[i]
      b.guild = name
      Look.Fit(b, name or "Everything")
      if not name and i > 1 then x = x + 18 end
      if x > 8 and x + b:GetWidth() > 600 then x, top = 8, top - 26 end
      b:SetPoint("TOPLEFT", x, top)
      Look.Pick(b, name == picked)
      x = x + b:GetWidth() + 2
    end
    for i, b in ipairs(choices) do b:SetShown(i <= #names + 1) end
    apart:SetPoint("CENTER", choices[#names + 1], "LEFT", -10, 0)
    apart:SetShown(#names > 0)
    local shown = picked and body or all
    shown:SetPoint("TOPLEFT", 0, top - 40)
    bottom:SetPoint("TOPLEFT", shown, "BOTTOMLEFT")
  end

  local function Names(chars)
    local list = {}
    for char, isIn in pairs(chars) do list[#list + 1] = char .. (isIn and "" or " (left)") end
    table.sort(list)
    return table.concat(list, ", ")
  end
  local function SaysRows(guildKey)
    local n, first = ns.RowsOf(guildKey)
    return n > 0 and ("%d, since %s"):format(n, date("%b %d", first)) or "None yet"
  end

  function Refresh(opened)
    local current, names = select(2, ns.Guild()), {}
    for name in pairs(ns.db.guilds) do names[#names + 1] = name end
    table.sort(names)
    if opened then picked = current or names[1] end
    if not ns.db.guilds[picked or ""] then picked = nil end
    all:SetShown(not picked)
    body:SetShown(picked ~= nil)
    Choose(names)
    Look.Fit(restore, names[1] and not picked and "Restore everything" or "Restore / add guild data")
    local made = SweatyGuildAccountantBackups and SweatyGuildAccountantBackups[picked or ns.PRIVATE]
    keep:SetChecked((ns.db.guilds[picked or ""] or ns.db.settings).backup)
    last:SetText(not ns.HasHelper() and "Only by hand. The GitHub version can do it for you."
      or made and "Last one " .. Since(made) or "None yet. It's made after you log out.")
    undo:SetShown(Before() ~= nil)
    renamed:SetShown(picked ~= nil and ns.CanRename(picked))
    if not picked then
      guilds:SetText(#names > 0 and table.concat(names, ", ") or "None yet")
      everybody:SetText(Names(ns.db.chars))
      rows:SetText(SaysRows())
      local mine, own = 0, 0
      for _, r in ipairs(ns.db.journal) do if r.side == "personal" then own = own + 1 end end
      for _, char in pairs(ns.db.chars) do mine = mine + #char.mine end
      yours:SetText(("%d ledger rows, %d items on Selling"):format(own, mine))
      return
    end

    local guild = ns.db.guilds[picked]
    ruleset:SetText(guild.rules or "?")
    who:SetText(Names(ns.MembersOf(picked)))
    saved:SetText(SaysRows(picked))
    local hand, listed = 0, 0
    for _, lot in ipairs(guild.lots) do hand, listed = hand + lot.hand, listed + lot.listed end
    selling:SetText(("%d to sell, %d listed"):format(hand, listed))
    local copper = ns.OwedToGuild(picked)
    owed:SetText(copper < 0 and "Nothing, it owes you " .. ns.Coins(-copper) or ns.Coins(copper))
    paid:SetShown(copper > 0 and picked ~= current)
    cover:SetChecked(guild.coverDeposits or false)

    local known = ns.KnownTabs(picked)
    noTabs:SetText(#known == 0 and "Open the guild bank once to see its tabs." or "")
    for _, box in ipairs(boxes) do box:Hide() end
    for _, t in ipairs(known) do
      local box = boxes[t.tab]
      box:Show()
      box.name:SetText(t.name)
      box:SetChecked(t.protected)
    end
  end
  return Refresh
end

local PAGES = {
  { "bank", "Guild bank", BuildBank, BANK_FILTERS }, { "sell", "Selling", BuildSell, SELL_FILTERS },
  { "ledger", "Ledger", BuildLedger, LEDGER_FILTERS }, { "report", "Report", BuildReport },
  { "sort", "Sort bank", BuildSort }, { "mybank", "My bank", BuildMyBank, MY_FILTERS },
}

local category
local comeBack = false -- the window was open, so it returns when you close the settings

-- everything else uses the game's own checkboxes and sliders. DON'T use AddShownPredicate in here: the game calls it
-- unprotected, and then blames us for what it does next
ns.On("ADDON_LOADED", function(name)
  if name ~= "SweatyGuildAccountant" then return end
  local layout
  category, layout = Settings.RegisterVerticalLayoutCategory("Sweaty Guild Accountant")

  local function Header(text)
    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(text))
  end
  local function Setting(id, kind, label, default, get, set)
    return Settings.RegisterProxySetting(category, "SWEATYGUILDACCOUNTANT_" .. id, kind, label, default, get, set)
  end
  local function Check(id, label, about, default, get, set)
    return Settings.CreateCheckbox(category, Setting(id, Settings.VarType.Boolean, label, default, get, set), about)
  end
  local function Slider(id, label, shownAs, about, low, high, default, get, set)
    local options = Settings.CreateSliderOptions(low, high, 1)
    options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(n)
      return shownAs:format(math.floor(n + 0.5))
    end)
    local setting = Setting(id, Settings.VarType.Number, label, default, get, function(n) set(math.floor(n + 0.5)) end)
    Settings.CreateSlider(category, setting, options, about)
  end
  -- every page and its filters: "sell:Listed" = Selling: Listed. My bank is only there where it makes sense
  local function PageChoices(place)
    local choices = Settings.CreateControlTextContainer()
    if place == "byHand" then choices:Add("none", "None") end
    for _, page in ipairs(PAGES) do
      local id, label, _, filters = unpack(page)
      local here = id ~= "mybank" or place == "bank" or place == "byHand"
      if not filters then choices:Add(id, label) end
      for _, filter in ipairs(here and filters or {}) do
        choices:Add(id .. ":" .. filter.name, label .. ": " .. filter.name)
      end
    end
    return choices:GetData()
  end
  local saved, defaults = ns.db.settings, ns.DEFAULTS

  Header("Selling")
  Settings.CreateDropdown(category, Setting("PRICES", Settings.VarType.String, "Prices from other addons",
    defaults.prices, function() return saved.prices end, function(first) saved.prices = first end),
    function()
      local choices = Settings.CreateControlTextContainer()
      choices:Add("newest", "Automatic")
      choices:Add("auctionator", "Auctionator first" .. (ns.HasAuctionator() and "" or " (not installed)"))
      choices:Add("tsm", "TSM first" .. (ns.HasTSM() and "" or " (not installed)"))
      choices:Add("none", "None")
      return choices:GetData()
    end, "Automatic picks the most relevant price from Auctionator, TSM and Blizzard.")
  Slider("UNDERCUT", "Undercut by", "%d%%", "0 matches the lowest price. At the same price, the newest sells first.",
    0, 50, defaults.undercut, function() return saved.undercut end, function(n) saved.undercut = n end)
  Settings.CreateDropdown(category, Setting("UNDERCUT_MOST", Settings.VarType.Number, "Undercut at most",
    defaults.undercutMost, function() return saved.undercutMost end, function(n) saved.undercutMost = n end),
    function()
      local choices = Settings.CreateControlTextContainer()
      for _, most in ipairs({ 1000, 2500, 5000, 10000, 20000, 50000, 100000 }) do choices:Add(most, ns.Coins(most)) end
      choices:Add(0, "No limit")
      return choices:GetData()
    end, "Per item. The percentage never takes off more than this.")
  Check("BAIT", "Ignore bait prices", "Skips a few units listed cheap to trick you, and huge markups on vendor goods.",
    defaults.ignoreBait, function() return saved.ignoreBait end, function(on) saved.ignoreBait = on end)
  Check("DISENCHANT", "Recommend disenchanting", "When the materials are worth more. Takes an enchanter.",
    defaults.disenchant, function() return saved.disenchant end, function(on) saved.disenchant = on end)
  for _, limit in ipairs(ns.LIMITS) do
    local id = limit.id
    Slider(id:upper(), limit.label, limit.shownAs, limit.about, limit.low, limit.high, defaults.limits[id],
      function() return saved.limits[id] end,
      function(n)
        ns.SetLimit(id, n)
        ns.SettingsChanged()
      end)
  end
  layout:AddInitializer(CreateSettingsButtonInitializer("Selling", "Reset to defaults", function()
    ns.ResetSelling()
    ns.SettingsChanged()
  end, "Everything under Selling.", true))

  Header("Auto-open")
  local function OpenOn(place, label, about)
    Settings.CreateDropdown(category, Setting("OPEN_ON_" .. place:upper(), Settings.VarType.String, label,
      defaults.openOn[place], function() return saved.openOn[place] end, function(on) saved.openOn[place] = on end),
      function() return PageChoices(place) end, about)
  end
  local function AutoOpen(place, label, show, about)
    Check("OPEN_" .. place:upper(), label, about, defaults.autoOpen[place],
      function() return saved.autoOpen[place] end, function(on) saved.autoOpen[place] = on end)
    OpenOn(place, show, "What it opens on.")
  end
  AutoOpen("guildBank", "Guild bank", "Show at the guild bank")
  AutoOpen("bank", "Your bank", "Show at your bank", "My bank always opens, other pages if you have something to sell.")
  AutoOpen("auctionHouse", "Auction house", "Show at the auction house", "If you have something to sell or listed.")
  AutoOpen("vendor", "Vendors", "Show at vendors", "If you have something to sell.")
  OpenOn("byHand", "Show when you open it", "None goes by where you are, or where you left off.")

  Header("Looks")
  Check("MINIMAP", "Minimap button", nil, true,
    function() return not saved.minimap.hide end, function(on) ns.ShowMinimapButton(on) end)
  if Look.Daylight() then
    Check("DAYLIGHT", "Match DaylightUI", nil, defaults.daylight,
      function() return saved.daylight end, function(on) ns.UseDaylight(on) end)
  end

  local function Page(title, build)
    local page, Refresh = CreateFrame("Frame"), nil
    page:Hide()
    function page.OnRefresh()
      Refresh = Refresh or Look.Plain(build, page)
      Refresh(true)
    end
    Settings.RegisterCanvasLayoutSubcategory(category, page, title)
  end
  Page("Data", BuildGuildsPage)
  Page("Blizzard auction data", BuildDataPage)
  Page("Debug", BuildDebugPage)
  Settings.RegisterAddOnCategory(category)
  SettingsPanel:HookScript("OnHide", function()
    if not comeBack then return end
    comeBack = false
    -- right after this the game closes one open window, or else opens its menu. so it gets ours to close, and then
    -- we're back
    ns.ShowTab(current)
    C_Timer.After(0, function() ns.ShowTab(current) end)
  end)
end)

-- show values that changed somewhere else, like in chat
function ns.SettingsChanged()
  local ids = { "PRICES", "UNDERCUT", "UNDERCUT_MOST", "BAIT", "DISENCHANT", "MINIMAP", "DAYLIGHT", "OPEN_ON_BYHAND" }
  for _, limit in ipairs(ns.LIMITS) do ids[#ids + 1] = limit.id:upper() end
  for place in pairs(ns.DEFAULTS.autoOpen) do
    ids[#ids + 1] = "OPEN_" .. place:upper()
    ids[#ids + 1] = "OPEN_ON_" .. place:upper()
  end
  for _, id in ipairs(ids) do Settings.NotifyUpdate("SWEATYGUILDACCOUNTANT_" .. id) end
end

function ns.OpenSettings()
  if InCombatLockdown() then ns.Print("The settings can't open in combat.") return end
  comeBack = window ~= nil and window:IsShown()
  if comeBack then window:Hide() end
  Settings.OpenToCategory(category:GetID())
end

tinsert(UISpecialFrames, "SweatyGuildAccountantFrame") -- escape closes it

-- keep the top left corner where it is, whatever size it gets
local function Pin()
  local left, top = window:GetLeft(), window:GetTop()
  if not left then return end
  window:ClearAllPoints()
  window:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
  return { "TOPLEFT", "BOTTOMLEFT", left, top }
end

-- a page tells how much room it needs. the window can get smaller when you open it or go to another page. while you're
-- looking at it, it only grows, so nothing jumps around under your mouse
local size
local function Fit(width, height, opened)
  width = math.max(WIDTH, math.min(width, Widest()) + 2 * SIDE, not opened and size[1] or 0)
  height = math.max(HEIGHT, math.min(height + ABOVE + BELOW, MOST[2]), not opened and size[2] or 0)
  if size and size[1] == width and size[2] == height then return end
  size = { width, height }
  window:SetSize(width, height)
end

local function Create()
  size = nil
  window = Look.Window("SweatyGuildAccountantFrame", "Sweaty Guild Accountant", WIDTH, HEIGHT)
  window:SetToplevel(true)
  window:SetClampedToScreen(true)
  window:SetMovable(true)
  window:EnableMouse(true)
  window:RegisterForDrag("LeftButton")
  window:SetScript("OnDragStart", window.StartMoving)
  window:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    ns.db.settings.position = Pin()
  end)
  local p = ns.db.settings.position or { "CENTER", "CENTER", 0, 0 }
  window:SetPoint(p[1], UIParent, p[2], p[3], p[4])
  ShowBankTabs = BankTabs(window)

  for i, page in ipairs(PAGES) do
    local id, label, build, filters = unpack(page)
    local frame = CreateFrame("Frame", nil, window)
    frame:SetPoint("TOPLEFT", SIDE, -ABOVE)
    frame:SetPoint("BOTTOMRIGHT", -SIDE, BELOW)
    local button = Look.Choice(window, label, 110, function() ns.ShowTab(id) end, true)
    local apart = id == "mybank" and 18 or 0 -- that one isn't about the guild
    button:SetPoint("TOPLEFT", SIDE + (i - 1) * 114 + apart, -32)
    if apart > 0 then Look.Divider(window):SetPoint("CENTER", button, "LEFT", -11, 0) end
    tabs[id] = { frame = frame, button = button, refresh = build(frame), filters = filters }
  end
  local line = Look.Line(window)
  line:SetPoint("BOTTOMLEFT", SIDE, BELOW)
  line:SetPoint("BOTTOMRIGHT", -SIDE, BELOW)
  Tip(Look.Cog(window, ns.OpenSettings), function() GameTooltip:AddLine("Settings") end)
  Look.Switch(window, function(daylight) ns.UseDaylight(daylight) end)
  window:Hide()
end

function ns.Refresh(opened)
  if not window or not window:IsShown() then return end
  for id, tab in pairs(tabs) do
    tab.frame:SetShown(id == current)
    Look.Pick(tab.button, id == current)
  end
  if current ~= "bank" and current ~= "sort" then ShowBankTabs({}) end
  local width, height = tabs[current].refresh(opened)
  Fit(width, height, opened)
end

-- filter = the name of one of its filters, or nil for the one you were on
function ns.ShowTab(id, filter)
  if not window then
    local daylight = Look.Choose(ns.db.settings.daylight)
    local ok, err = pcall(Create)
    if not ok and daylight then
      -- a DaylightUI update changed something: carry on with the game's look
      if window then window:Hide() end
      wipe(tabs)
      Look.Choose(false)
      Create()
      ns.Print("Couldn't use DaylightUI's look. (%s)", tostring(err))
    elseif not ok then
      error(err, 0)
    end
  end
  local filters = tabs[id].filters
  for _, f in ipairs(filters or {}) do if f.name == filter then filters.on, filters.stay = f, true end end
  current = id
  if window:IsShown() then Pin() end
  window:Show()
  window:Raise()
  ns.Refresh(true)
end

-- a closed window forgets which bank tab you picked. not when it's only gone for the settings or a new look
local function Open(id, filter)
  if not (window and window:IsShown()) then bankTab = nil end
  ns.ShowTab(id, filter)
end

function ns.ToFront()
  if window and window:IsShown() then window:Raise() end
end

-- on what you picked for this place in the settings
function ns.OpenOn(place) Open(ns.db.settings.openOn[place]:match("(%a+):?(.*)")) end

-- make the window again, after a change to how it looks
function ns.RedrawWindow()
  if not window then return end
  local open = window:IsShown()
  window:Hide()
  window = nil
  wipe(tabs)
  if open then ns.ShowTab(current) end
end

function ns.UseDaylight(on)
  ns.db.settings.daylight = on
  ns.RedrawWindow()
  ns.SettingsChanged()
end

function ns.ToggleWindow()
  if window and window:IsShown() then window:Hide() return end
  if ns.db.settings.openOn.byHand ~= "none" then ns.OpenOn("byHand") return end
  local selling = ns.AtAuctionHouse() or ns.AtMerchant()
  Open(ns.AtBank() and "bank" or ns.AtOwnBank() and "mybank" or selling and "sell" or current)
end

function ns.ShowReport(kind, range)
  report = { kind = kind, range = range, side = "guild", format = "discord" }
  Open("report")
end

-- redraw at most a few times a second, however fast events arrive
local waiting = false
local function RefreshSoon()
  if waiting then return end
  waiting = true
  C_Timer.After(0.2, function()
    waiting = false
    ns.Refresh()
  end)
end
ns.OnChange(RefreshSoon)
ns.On("GET_ITEM_INFO_RECEIVED", RefreshSoon)
ns.On("GUILD_ROSTER_UPDATE", RefreshSoon)
ns.On("BAG_UPDATE_DELAYED", RefreshSoon)
ns.On("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", RefreshSoon)

-- a plain minimap button on purpose, not LibDBIcon's. with two addons collecting buttons, one takes LibDBIcon's back
-- out of the other's tray through its list, and you get an empty slot
local minimapButton

local function Clicked(_, mouse)
  if mouse == "RightButton" then ns.OpenSettings() else ns.ToggleWindow() end
end

local function MinimapTooltip(tip)
  tip:AddLine("Sweaty Guild Accountant")
  local n = { hand = 0, ended = 0, soon = 0 }
  for _, row in ipairs(ns.SellList()) do if n[row.stage] then n[row.stage] = n[row.stage] + 1 end end
  local mail, owed = n.ended + n.soon, ns.OwedToGuild()
  if n.hand > 0 then tip:AddDoubleLine("Ready to list", n.hand, 1, 1, 1, 1, 1, 1) end
  if mail > 0 then tip:AddDoubleLine("Check your mail", mail, 1, 1, 1, 1, 1, 1) end
  if owed > 0 then tip:AddDoubleLine("You owe the guild", ns.Coins(owed), 1, 1, 1, 1, 1, 1) end
  tip:AddLine("Right-click for settings.", 0.7, 0.7, 0.7)
end

ns.On("PLAYER_LOGIN", function()
  local settings = ns.db.settings.minimap
  local b = CreateFrame("Button", "SweatyGuildAccountantMinimapButton", Minimap)
  b:SetSize(31, 31)
  b:SetFrameStrata("MEDIUM")
  b:SetFrameLevel(8)
  b:RegisterForClicks("AnyUp")
  b:RegisterForDrag("LeftButton")
  b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  local back = b:CreateTexture(nil, "BACKGROUND")
  back:SetSize(24, 24)
  back:SetPoint("CENTER")
  back:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
  local icon = b:CreateTexture(nil, "ARTWORK")
  icon:SetSize(18, 18)
  icon:SetPoint("CENTER")
  icon:SetTexture(Look.ICON)
  local ring = b:CreateTexture(nil, "OVERLAY")
  ring:SetSize(53, 53)
  ring:SetPoint("TOPLEFT")
  ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

  local function Place()
    local angle, radius = math.rad(settings.minimapPos or 225), Minimap:GetWidth() / 2 + 5
    b:ClearAllPoints()
    b:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
  end
  local function Drag()
    local x, y = Minimap:GetCenter()
    local mouseX, mouseY = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    settings.minimapPos = math.deg(math.atan2(mouseY / scale - y, mouseX / scale - x)) % 360
    Place()
  end
  b:SetScript("OnDragStart", function() b:SetScript("OnUpdate", Drag) end)
  b:SetScript("OnDragStop", function() b:SetScript("OnUpdate", nil) end)
  b:SetScript("OnClick", Clicked)
  Tip(b, function() MinimapTooltip(GameTooltip) end, "ANCHOR_LEFT")
  Place()
  b:SetShown(not settings.hide)
  minimapButton = b
end)

function ns.ShowMinimapButton(on)
  ns.db.settings.minimap.hide = not on
  minimapButton:SetShown(on)
  ns.SettingsChanged()
  if not on then ns.Print("Minimap button hidden. /sweaty minimap brings it back.") end
end
