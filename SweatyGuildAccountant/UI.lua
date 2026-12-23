-- the window, and its tabs: guild bank, to sell, ledger, report, sort bank.
-- and the settings, in the game's own menu under AddOns
local _, ns = ...

local WIDTH, HEIGHT, ROW = 1152, 618, 22
local window
local tabs = {}
local current = "bank"
local reportRange, reportSide = "week", "guild"

local Look = ns.Look
local Button, Text, Enable = Look.Button, Look.Text, Look.Enable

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

-- a scrolling table. columns = { { title, width, align, sort } , ... }
-- fill(row, item) sets row.cells[i] text; tooltip(item) fills GameTooltip.
-- big = true gives taller rows in a larger font.
-- sections = titles; items then carry .section, and each group gets a heading
local function List(parent, columns, fill, tooltip, setupRow, big, sections)
  local rowHeight = big and 28 or ROW
  local list = { rows = {}, headings = {}, sort = nil, descending = true }
  local x = 4
  for i, col in ipairs(columns) do
    local header = CreateFrame("Button", nil, parent)
    header:SetSize(col[2], 18)
    header:SetPoint("TOPLEFT", x, 0)
    local label = Text(header, "header")
    label:SetAllPoints()
    label:SetJustifyH(col[3] or "LEFT")
    label:SetText(col[1])
    if col[4] then
      header:SetScript("OnClick", function()
        if list.sort == i then list.descending = not list.descending else list.sort, list.descending = i, true end
        ns.Refresh()
      end)
    end
    x = x + col[2] + 6
  end

  local scroll, Scrolled = Look.Scroll(parent)
  scroll:SetPoint("TOPLEFT", 0, -20)
  scroll:SetPoint("BOTTOMRIGHT", -26, 0)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(WIDTH - 60, 1)
  scroll:SetScrollChild(child)
  list.empty = Text(parent, "off")
  list.empty:SetPoint("CENTER", scroll)
  list.empty:SetWordWrap(true)
  list.empty:SetWidth(460)
  list.empty:SetJustifyH("CENTER")

  local function Heading(section, count, y)
    local heading = list.headings[section]
    if not heading then
      heading = Text(child, "big")
      list.headings[section] = heading
    end
    heading:ClearAllPoints()
    heading:SetPoint("TOPLEFT", 4, -y - 8)
    heading:SetText(("%s (%d)"):format(sections[section], count))
    heading:Show()
  end

  local function MakeRow()
    local row = CreateFrame("Button", nil, child)
    row:SetSize(WIDTH - 60, rowHeight)
    Look.RowHighlight(row)
    row.cells = {}
    local cx = 4
    for c, col in ipairs(columns) do
      local cell = Text(row, big and "row" or "small")
      cell:SetPoint("LEFT", cx, 0)
      cell:SetWidth(col[2])
      cell:SetJustifyH(col[3] or "LEFT")
      row.cells[c] = cell
      cx = cx + col[2] + 6
    end
    row.right = cx
    Tip(row, function() return row.item and tooltip(row.item) end)
    row:SetScript("OnClick", function(self)
      if not self.item then return end
      if self.item.link and HandleModifiedItemClick(ns.Label(self.item.link)) then return end
      if list.click then list.click(self.item) end
    end)
    if setupRow then setupRow(row) end
    return row
  end

  function list:Show(items, emptyText)
    local col = self.sort and columns[self.sort]
    if col then
      local value = col[4]
      table.sort(items, function(a, b)
        if a.section ~= b.section then return a.section < b.section end
        local va, vb = value(a), value(b)
        if va == vb then return (a.name or "") < (b.name or "") end
        if self.descending then return va > vb end
        return va < vb
      end)
    end
    for _, heading in pairs(self.headings) do heading:Hide() end
    local counts, y, last = {}, 0, nil
    for _, item in ipairs(sections and items or {}) do counts[item.section] = (counts[item.section] or 0) + 1 end
    for i, item in ipairs(items) do
      if item.section ~= last then
        last = item.section
        Heading(last, counts[last], y)
        y = y + 32
      end
      local row = self.rows[i] or MakeRow()
      self.rows[i] = row
      row:SetPoint("TOPLEFT", 0, -y)
      y = y + rowHeight
      row.item = item
      fill(row, item)
      row:Show()
    end
    for i = #items + 1, #self.rows do
      self.rows[i].item = nil
      self.rows[i]:Hide()
    end
    child:SetHeight(math.max(1, y))
    Scrolled()
    self.empty:SetText(#items == 0 and emptyText or "")
  end
  return list
end

local function Colored(color, text) return "|c" .. (color or "ff9d9d9d") .. text .. "|r" end
local function Price(copper) return copper and copper > 0 and ns.Coins(copper) or "-" end
local function Dim(copper) return (Price(copper):gsub("|cff%x%x%x%x%x%x", "|cff9d9d9d")) end

-- the first name, and how many more there are. donors = nil shows as none
local function DonorText(donors, none)
  if not donors then return none end
  local name = ns.ShortName(donors[1].name)
  if not name then return Colored(nil, "Unknown") end
  return #donors > 1 and ("%s +%d"):format(name, #donors - 1) or name
end

local SCORE_COLOR = { "ff9d9d9d", "ffffffff", "ffffff66", "ff66ff66", "ff33ccff" }
local function Since(t)
  local minutes = math.max(0, math.floor((time() - t) / 60))
  if minutes < 1 then return "just now" end
  if minutes < 60 then return minutes .. " min ago" end
  if minutes < 120 then return "1 hour ago" end
  if minutes < 2880 then return math.floor(minutes / 60) .. " hours ago" end
  return math.floor(minutes / 1440) .. " days ago"
end

local ADVICE_COLOR = { Sell = "ff66ff66", Reserve = "ff33ccff", Vendor = "ffffcc66", Wait = "ffff9966", Keep = "ff33ccff" }

local ADVICE_WHY = {
  Sell = "Not needed for raids, good price.",
  Reserve = "Looks like a raid item.",
  Vendor = "A vendor pays more.",
  Wait = "The price is low right now.",
  Keep = "In a protected tab.",
  ["No price"] = "Run an Auctionator scan.",
}

local function ItemTooltip(item)
  GameTooltip:SetHyperlink(item.link)
  local w = item.worth
  GameTooltip:AddLine(" ")
  if item.score then
    GameTooltip:AddLine(("Use for raids: %d of 5"):format(item.score), 1, 0.82, 0)
  end
  if item.why then Say(item.why) end
  Fact(w.now and "Price now, each (" .. ns.Age(w.age) .. ")" or "Price now, each", Price(w.now))
  Fact("Usual price, each", w.usual and Price(w.usual) or ("%d of 3 days recorded"):format(w.days))
  Fact("Vendor pays, each", Price(w.vendor))
  if w.afterCut then Fact("All of it, after the 5% cut", Price(w.afterCut * item.qty)) end
  for _, line in ipairs(ns.MarketLines(item.key)) do Fact(line[1], line[2]) end
  local neutral = ns.BetterAtNeutral(item.key, item.qty, w.vendor)
  if neutral then Say(neutral, 0.4, 1, 0.4) end
  if item.advice then
    Say(item.advice .. ": " .. ADVICE_WHY[item.advice])
  end
  if not item.donors then return end
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine("Most likely donated by", 1, 0.82, 0)
  for _, d in ipairs(item.donors) do
    if d.name then
      GameTooltip:AddDoubleLine(("%s (%d)"):format(ns.ShortName(d.name), d.qty), date("%b %d", d.t), 1, 1, 1, 0.6, 0.6, 0.6)
    else
      Say(("Unknown (%d): older than the bank log"):format(d.qty), 0.6, 0.6, 0.6)
    end
  end
end

-- away from the bank, its pages show how it looked last time, with a big orange border so you
-- can't mistake it for the real thing. returns the frame to fill, and Mark() to call on a refresh.
-- Mark returns true when there's nothing to show at all
local EDGE, STRIP = 5, 30
local function LastKnown(page)
  local content = CreateFrame("Frame", nil, page)
  content:SetPoint("BOTTOMRIGHT")
  local border = CreateFrame("Frame", nil, page)
  border:SetPoint("TOPLEFT", -7, 2)
  border:SetPoint("BOTTOMRIGHT", 7, -2)
  border:SetFrameLevel(page:GetFrameLevel() + 30) -- over the rows, but clicks go through
  border:Hide()
  for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" }, { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
    local line = border:CreateTexture(nil, "ARTWORK")
    line:SetPoint(side[1])
    line:SetPoint(side[2])
    line:SetSize(EDGE, EDGE)
    line:SetColorTexture(1, 0.5, 0)
  end
  local strip = border:CreateTexture(nil, "BACKGROUND")
  strip:SetPoint("TOPLEFT")
  strip:SetPoint("TOPRIGHT")
  strip:SetHeight(STRIP)
  strip:SetColorTexture(1, 0.5, 0, 0.3)
  border.says = Text(border, "big")
  border.says:SetPoint("CENTER", strip, 0, -2)
  return content, function()
    local t = ns.LastLook()
    border:SetShown(t ~= nil)
    content:SetPoint("TOPLEFT", 0, t and -STRIP - 4 or 0)
    if t then
      border.says:SetText(ns.AtBank() and "Loading the guild bank..."
        or ("Last known inventory (%s). Open the guild bank to update it."):format(Since(t)))
    end
    return not t and not ns.BankReady()
  end
end

-- guild bank

local LOCK = "|TInterface\\LFGFrame\\UI-LFG-ICON-LOCK:14:14:0:0:32:32:0:28:0:28:170:170:170|t" -- in gray

local function BuildBank(page)
  local Mark
  page, Mark = LastKnown(page)
  local body = CreateFrame("Frame", nil, page) -- the list, under the row of tabs
  body:SetPoint("BOTTOMRIGHT")
  local list = List(body, {
    { "Item", 195, "LEFT", function(i) return i.name or "" end },
    { "Qty", 40, "RIGHT", function(i) return i.qty end },
    { "Use", 34, "CENTER", function(i) return i.score or 0 end },
    { "Now, each", 92, "RIGHT", function(i) return i.worth.now or 0 end },
    { "Usual, each", 92, "RIGHT", function(i) return i.worth.usual or 0 end },
    { "Total after cut", 98, "RIGHT", function(i) return (i.worth.afterCut or 0) * i.qty end },
    { "Advice", 50, "CENTER", function(i) return i.advice end },
    { "Donor", 116, "LEFT", function(i) return i.donors and i.donors[1].name or "~" end },
  }, function(row, item)
    row.cells[1]:SetText(("|T%s:16|t %s"):format(item.icon or 134400, ns.Label(item.link)))
    row.cells[2]:SetText(item.qty)
    row.cells[3]:SetText(item.score and Colored(SCORE_COLOR[item.score], item.score .. "/5") or "...")
    row.cells[4]:SetText(Price(item.worth.now))
    row.cells[5]:SetText(Price(item.worth.usual))
    row.cells[6]:SetText(Price(item.worth.afterCut and item.worth.afterCut * item.qty))
    row.cells[7]:SetText(Colored(ADVICE_COLOR[item.advice], item.advice))
    row.take:SetShown(not item.protected and ns.BankReady())
    row.cells[8]:SetText(DonorText(item.donors, "-"))
  end, ItemTooltip, function(row)
    row.take = Button(row, "Sell", 60, function() ns.TakeToSell(row.item, IsShiftKeyDown()) end)
    row.take:SetPoint("LEFT", row.right, 0)
    Hint(row.take, "Take a stack to sell", "Shift-click takes all. Put it back to undo.")
  end)
  list.sort = 6

  local auto = Look.Check(page, function(on) ns.db.settings.autoTag = on end)
  auto:SetPoint("TOPLEFT", page, "BOTTOMLEFT", 0, -4)
  local label = Text(page)
  label:SetPoint("LEFT", auto, "RIGHT", 6, 0)
  label:SetText("Sell everything I take out for the guild")

  -- which tabs to list, right above the list. one that's locked for your rank is off and stays off
  local top = CreateFrame("Frame", nil, page)
  top:SetPoint("TOPLEFT")
  top:SetPoint("TOPRIGHT")
  top:EnableMouse(true)
  Tip(top, function()
    GameTooltip:AddLine("Bank tabs")
    Say("On: its items are in the list.")
    Say("Off: hidden, and never taken from.")
    Say("Protected: only to look at, never sold.")
    Say(LOCK .. " Locked: your rank can't take from it.")
  end, "ANCHOR_CURSOR")
  local from = Text(top, "label")
  from:SetPoint("LEFT", top, "TOPLEFT", 4, -12)
  from:SetText("Show items from")
  local boxes = {} -- [tab] = its box. box.tab comes from ns.BankTabs()
  local function TabBox(tab)
    local box = Look.Check(top, function() ns.ToggleTab(tab) end)
    box:SetMotionScriptsWhileDisabled(true)
    box.name = Text(box, "body")
    box.name:SetPoint("LEFT", box, "RIGHT", 6, 0)
    -- a thin frame around the switch and its name, so you see what goes together
    local back = box:CreateTexture(nil, "BACKGROUND")
    back:SetPoint("LEFT", -7, 0)
    back:SetPoint("RIGHT", box.name, 8, 0)
    back:SetHeight(24)
    back:SetColorTexture(1, 1, 1, 0.05)
    for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" }, { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
      local line = box:CreateTexture(nil, "BORDER")
      line:SetPoint(side[1], back)
      line:SetPoint(side[2], back)
      line:SetSize(1, 1)
      line:SetColorTexture(1, 1, 1, 0.3)
    end
    Tip(box, function()
      GameTooltip:AddLine(box.tab.name)
      if box.tab.locked then Say("Locked. Your rank can't take anything from this tab.") return end
      Say((box.tab.shown and "Shown. Click to hide." or "Hidden. Click to show.") .. (box.tab.protected and " Protected, never sold." or ""))
    end)
    boxes[tab] = box
    return box
  end
  local function TabBoxes()
    local tabs = ns.BankTabs()
    top:SetShown(#tabs > 0)
    for _, box in pairs(boxes) do box:Hide() end
    local x, y = (from:GetStringWidth() or 100) + 23, -12
    for _, t in ipairs(tabs) do
      local box = boxes[t.tab] or TabBox(t.tab)
      box.tab = t
      Look.SetChecked(box, t.shown)
      Enable(box, not t.locked)
      box:SetAlpha(t.locked and 0.6 or 1)
      local name = t.locked and LOCK .. " " .. t.name or t.name .. (t.protected and " (protected)" or "")
      box.name:SetText(t.shown and name or Colored("ff9d9d9d", name))
      local label = 6 + (box.name:GetStringWidth() or 80)
      local width = (box:GetWidth() or 24) + label
      if x + width + 8 > WIDTH - 28 then x, y = 11, y - 28 end
      box:SetPoint("LEFT", top, "TOPLEFT", x, y)
      box:SetHitRectInsets(-7, -label - 8, 0, 0) -- all of the frame is the button
      box:Show()
      x = x + width + 23
    end
    top:SetHeight(12 - y)
    body:SetPoint("TOPLEFT", 0, #tabs > 0 and y - 18 or 0)
  end

  return function()
    Look.SetChecked(auto, ns.db.settings.autoTag)
    TabBoxes()
    if Mark() then
      list:Show({}, ns.AtBank() and "Loading the guild bank..." or "Open the guild bank to see what's in it.")
      return
    end
    local items = {}
    local function Add(item, protected)
      item.protected = protected
      item.name = ns.ItemName(item.link)
      item.worth = ns.Worth(item.link)
      item.score, item.why, item.raid = ns.Rate(item.link, item.qty)
      item.advice = protected and "Keep" or ns.Advice(item.raid, item.worth)
      item.donors = not protected and ns.Donors(item.key, item.qty) or nil -- donors are worked out without these tabs
      items[#items + 1] = item
    end
    for _, item in pairs(ns.ScanBank(false, true)) do Add(item, false) end
    for _, item in pairs(ns.ScanBank(true, true)) do Add(item, true) end
    list:Show(items, "Nothing here. Switch on more tabs above.")
  end
end

-- striking

local STRIKE, RESTORE = "Interface\\RaidFrame\\ReadyCheck-NotReady", "Interface\\Buttons\\UI-RefreshButton"

local function Strike(rows)
  local key = rows[1].key
  for _, r in ipairs(rows) do ns.Strike(r) end
  if ns.sale and ns.InHand(key) < ns.sale.qty then ns.DropSale(key) end
end

-- rows = journal rows, one for each batch to strike
local function AskStrike(rows, link)
  local effect = ns.StrikeEffect(rows)
  local text = ("Cross %d x %s out of the guild ledger?\nIt's yours from now on. You can undo this."):format(effect.qty, ns.Label(link) or rows[1].name)
  if effect.listed > 0 then text = text .. "\nThe auction stays up." end
  if effect.net ~= 0 then
    text = text .. ("\nGuild profit: %s%s."):format(effect.net > 0 and "-" or "+", ns.Coins(math.abs(effect.net)))
  end
  if effect.net > 0 and effect.after < 0 then
    text = text .. ("\n|cffff9966You already paid the guild for it, so the guild will owe you %s.|r"):format(ns.Coins(-effect.after))
  end
  ns.Ask(text, function() Strike(rows) end)
end

-- the small X at the end of a row. onClick(item) runs when it's clicked
local function StrikeButton(row, onClick)
  local b = CreateFrame("Button", nil, row)
  b:SetSize(18, 18)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetAllPoints()
  b.icon:SetTexture(STRIKE)
  b:SetScript("OnClick", function() onClick(row.item) end)
  row.strike = b
  return b
end

-- to sell

local STAGE_COLOR = { unsure = "ffffd100", hand = "ffffffff", ended = "ffff9966", listed = "ff33ccff", soon = "ffffd100",
  booked = "ff66ff66", paid = "ff9d9d9d" }
local SECTIONS = { "Still to sell", "Check your mail", "On the auction house", "Sold" }
SECTIONS[0] = "Is this the guild's?"
local SECTION = { unsure = 0, hand = 1, ended = 2, listed = 3, soon = 4, booked = 4, paid = 4 }
local SOLD_TICK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:20|t"

-- the panel for listing one item. returns the frame and its refresh function
local function BuildSalePanel(page)
  local panel = CreateFrame("Frame", nil, page)
  panel:SetPoint("BOTTOMLEFT")
  panel:SetPoint("BOTTOMRIGHT")
  panel:SetHeight(160)
  local line = Look.Line(panel)
  line:SetPoint("TOPLEFT", 4, 0)
  line:SetPoint("TOPRIGHT", -4, 0)

  local step = Text(panel, "label")
  step:SetPoint("TOPRIGHT", -4, -12)
  step:SetJustifyH("RIGHT")
  local title = Text(panel, "big")
  title:SetPoint("TOPLEFT", 4, -10)
  title:SetWidth(700)
  local hover = CreateFrame("Button", nil, panel)
  hover:SetAllPoints(title)
  Tip(hover, function()
    if not ns.sale then return false end
    ItemTooltip({ link = ns.sale.link, qty = ns.sale.qty, worth = ns.Worth(ns.sale.link) })
  end, "ANCHOR_TOP")
  hover:SetScript("OnClick", function() if ns.sale then HandleModifiedItemClick(ns.Label(ns.sale.link)) end end)
  local market = Text(panel, "body")
  market:SetPoint("TOPLEFT", 4, -34)
  market:SetWidth(860)

  local function Label(text, anchor, x)
    local label = Text(panel, "label")
    if anchor then label:SetPoint("LEFT", anchor, "RIGHT", x, 0) else label:SetPoint("TOPLEFT", 4, -62) end
    label:SetText(text)
    return label
  end
  local qty = Look.Number(panel, 44, function(n) if ns.sale then ns.EditSale("qty", n) end end)
  qty:SetPoint("LEFT", Label("Quantity"), "RIGHT", 12, 0)
  local max = Label("", qty, 6)
  max:SetWidth(64)
  local money = Look.Money(panel, function(copper) ns.EditSale("unit", copper) end)
  money:SetPoint("LEFT", Label("Price each", max, 4), "RIGHT", 12, 0)

  local durations, before = {}, nil
  for i, text in ipairs({ "2h", "8h", "24h" }) do
    local b = Look.Choice(panel, text, 44, function() ns.EditSale("duration", i) end)
    if before then b:SetPoint("LEFT", before, "RIGHT", 2, 0) else b:SetPoint("LEFT", money, "RIGHT", 24, 0) end
    b:SetMotionScriptsWhileDisabled(true)
    Tip(b, function()
      if not ns.sale then return false end
      local hours = ({ 2, 8, 24 })[i]
      local sold, total = ns.SoldWithin(ns.sale.key, hours, ns.sale.neutral)
      GameTooltip:AddLine(("List for %d hours"):format(hours))
      Fact("Deposit", ns.Coins(ns.SaleDeposit(i)))
      local t = ns.sale.times and ns.sale.times[i]
      if t then
        Fact("Chance to sell", ("%d%%"):format(t.chance * 100))
        Fact("Likely lost deposits", ns.Coins(t.lost))
      end
      Say(total > 0 and ("%d of your last %d sold in %d hours."):format(sold, total, hours)
        or "No history yet.")
    end)
    durations[i], before = b, b
  end

  local summary = Text(panel, "big")
  summary:SetPoint("TOPLEFT", 4, -88)
  summary:SetWidth(590)
  local costs = Text(panel, "body")
  costs:SetPoint("TOPLEFT", 4, -108)
  costs:SetWidth(590)
  local advice = Text(panel, "body")
  advice:SetPoint("TOPLEFT", 4, -125)
  advice:SetWidth(690)
  local warning = Text(panel, "label")
  warning:SetPoint("TOPLEFT", 4, -143)
  warning:SetWidth(690)
  local cancel = Button(panel, "Close", 60, function() ns.CancelSale() end)
  cancel:SetPoint("BOTTOMRIGHT", -4, 28)
  local skip = Button(panel, "Skip", 60, function() ns.SkipSale() end)
  skip:SetPoint("RIGHT", cancel, "LEFT", -4, 0)
  local post = Button(panel, "Post", 120, function() ns.PostSale() end, 28)
  Look.Main(post)
  post:SetPoint("RIGHT", skip, "LEFT", -4, 0)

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
      qty:SetText(sale.qty)
      qty:ClearFocus()
    end
    if not sale.edited and price ~= sale.unit then
      price = sale.unit
      money.Fill(sale.unit)
    end
    title:SetText(("Listing %d x |T%s:20|t %s"):format(sale.qty, sale.icon or 134400, ns.Label(sale.link)))
    step:SetText(ns.run and ("Item %d of %d"):format(ns.RunStep()) or "")
    skip:SetShown(ns.run ~= nil)
    max:SetText(("of %d"):format(sale.max))
    local text
    if sale.state == "searching" then text = "Checking the auction house..."
    elseif sale.lowest then
      text = ("Lowest now %s each%s"):format(ns.Coins(sale.lowest),
        sale.mine and " (yours, so matched)" or sale.other and " (with another bonus)" or "")
      if type(sale.bait) == "table" then
        text = ("Going by %s each. Possible bait skipped: %d at %s."):format(ns.Coins(sale.lowest), sale.bait.qty, ns.Coins(sale.bait.unit))
      end
    elseif sale.stored and (sale.checking or sale.noAnswer) then
      text = ("Last price %s each (%s). %s"):format(ns.Coins(sale.stored), sale.source,
        sale.checking and "Checking..." or "No answer from the auction house.")
    else
      text = (sale.noAnswer and "No answer from the auction house." or "Nobody else is selling it.")
        .. (sale.from and (" Priced from the " .. sale.from .. ".") or " Set your own price.")
    end
    if sale.before and not sale.edited and sale.before ~= sale.unit then
      text = text .. Colored("ffffd100", ("  Your price: %s, now %s."):format(ns.Coins(sale.before), ns.Coins(sale.unit)))
    end
    market:SetText(text)
    for i, b in ipairs(durations) do Look.Pick(b, i == sale.duration) end
    local s = ns.SaleSummary()
    summary:SetText(("%d x %s = %s"):format(sale.qty, ns.Coins(sale.unit), Colored("ffffd100", ns.Coins(sale.unit * sale.qty))))
    costs:SetText(("You get %s after the %d%% cut. Deposit %s."):format(
      ns.Coins(s.total), ns.Cut(sale.neutral) * 100 + 0.5, ns.Coins(s.deposit)))
    advice:SetText(sale.best and ("Suggested: %s. %s"):format(
      ({ "2h", "8h", "24h" })[sale.best], sale.why) or "")
    warning:SetText(s.warning and Colored("ffff6633", s.warning) or "")
    post:SetText((s.spike or s.unsure or sale.state == "confirm") and "Post anyway" or "Post")
    Enable(post, s.canPost)
  end
end

local UNDERCUT = { small = { "Green", "ff66ff66" }, real = { "Orange", "ffff9933" }, huge = { "Red", "ffff4040" }, bait = { "Yellow", "ffffe066" } }

-- why an undercut row has its color
local function UndercutWhy(item)
  local c = item.cheaper
  local likely = c.chance and c.chance >= ns.db.settings.limits.likely / 100
  if c.level == "bait" then return "Could be bait, so wait." end
  if c.level == "small" then return likely and "Yours will likely still sell." or "Only a little below yours." end
  if likely then return "Yours could still sell." end
  return (c.level == "huge" and "Yours won't likely sell at %s." or "Yours may not sell in time at %s."):format(ns.Coins(item.unit))
end

-- the chance to sell in color, or "?"
local function ChanceText(odds)
  if not odds then return Colored(nil, "?") end
  local limits, percent = ns.db.settings.limits, math.floor(odds.chance * 100 + 0.5)
  return Colored(percent >= limits.likely and "ff66ff66" or percent >= limits.maybe and "ffff9933" or "ffff4040", percent .. "%")
end

-- where the chance comes from
local function ChanceFacts(item)
  local odds = item.odds
  Fact("Time left", item.left)
  if not odds then Fact("Chance to sell", "? (too few sales to tell)") return end
  Fact(item.qty > 1 and "Chance all of it sells in time" or "Chance it sells in time", ChanceText(odds))
  if item.qty > 1 and odds.some then Fact("Chance some of it sells", ("%d%%"):format(odds.some * 100 + 0.5)) end
  if odds.perDay then Fact("Sold per day", odds.perDay) end
  if odds.ahead > 0 then Fact("Cheaper ones sell first", odds.ahead) end
  Fact("Going by", odds.from)
end

local function SellTooltip(item)
  if not item.link then
    GameTooltip:AddLine(item.name)
    return
  end
  ItemTooltip(item)
  if (item.fees or 0) > 0 then
    Fact("Deposits lost so far", ns.Coins(item.fees))
  end
  if item.unit and item.stage ~= "hand" then Fact("Your price, each", Price(item.unit)) end
  if item.stage == "listed" then ChanceFacts(item) end
  if item.cheaper then
    local c = item.cheaper
    local name, color = unpack(UNDERCUT[c.level])
    local counts = {}
    if c.tiers then counts[1] = c.ahead .. " cheaper" end
    if c.odds and c.odds.perDay then counts[#counts + 1] = ("about %s sell per day"):format(c.odds.perDay) end
    counts = #counts > 0 and table.concat(counts, ", ") .. ". " or ""
    Say(Colored(color, ("%s: %sLowest is %s each. %s"):format(name, counts, ns.Coins(c.price), UndercutWhy(item))))
    Fact("Last look", ("%s, %s"):format(c.from, Since(c.t)))
    local more = c.tiers and #c.tiers - 5 or 0
    for i = 1, c.tiers and math.min(5, #c.tiers) or 0 do Fact(c.tiers[i].qty .. " listed at", ns.Coins(c.tiers[i].unit)) end
    if more > 0 then Say(("and %d more %s below yours"):format(more, more == 1 and "price" or "prices"), 0.6, 0.6, 0.6) end
  end
  if not item.givers then return end
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine("Donated by", 1, 0.82, 0)
  for _, g in ipairs(item.givers) do
    if g.name then
      GameTooltip:AddLine(("%s (%d)"):format(ns.ShortName(g.name), g.qty), 1, 1, 1)
    else
      Say(("Unknown (%d): older than the bank log"):format(g.qty), 0.6, 0.6, 0.6)
      if item.maker then Say(("Made by %s"):format(ns.ShortName(item.maker))) end
      Say("Know who? /sweaty donor [item] Name", 0.6, 0.6, 0.6)
    end
  end
end

local function BuildSell(page)
  local area = CreateFrame("Frame", nil, page)
  area:SetPoint("TOPLEFT")
  local panel, RefreshPanel = BuildSalePanel(page)

  local list = List(area, {
    { "", 32 },
    { "Item", 196, "LEFT", function(i) return i.name or "" end },
    { "Qty", 36, "RIGHT", function(i) return i.qty end },
    { "Stage", 252, "LEFT", function(i) return i.text end },
    { "Chance", 58, "RIGHT", function(i) return i.stage == "listed" and (i.odds and i.odds.chance or 0) or -1 end },
    { "After cut", 184, "RIGHT", function(i) return i.total or 0 end },
    { "Donor", 98, "LEFT", function(i) return i.givers and i.givers[1].name or "~" end },
  }, function(row, item)
    local hand = item.stage == "hand"
    local ready = hand and item.inBags > 0 and not item.hold
    row.cells[1]:SetText(item.section == 4 and SOLD_TICK or "")
    row.cells[2]:SetText(("|T%s:20|t %s"):format(item.icon or 134400, ns.Label(item.link) or item.name))
    row.cells[3]:SetText(item.qty)
    local level = item.cheaper and item.cheaper.level
    -- one color for all of it, coins too
    local text = level and item.text:gsub("|cff%x%x%x%x%x%x", "|c" .. UNDERCUT[level][2]) or item.text
    row.cells[4]:SetText(Colored(level and UNDERCUT[level][2] or item.vendorPaysMore and not item.hold and "ffffcc66" or STAGE_COLOR[item.hold and "ended" or item.stage], text))
    local cut = item.total and item.unit and math.floor(item.unit * item.qty + 0.5) - item.total or 0
    row.cells[5]:SetText(item.stage == "listed" and ChanceText(item.odds) or "")
    row.cells[6]:SetText(Price(item.total) .. (cut > 0 and Colored(nil, " (-" .. Dim(cut) .. ")") or ""))
    row.cells[7]:SetText(DonorText(item.givers, ""))
    row:SetAlpha(item.stage == "paid" and 0.6 or 1)
    row.tint:SetShown(level ~= nil and level ~= "small")
    if level then row.tint:SetColorTexture(1, level == "bait" and 0.85 or 0.45, 0, level == "bait" and 0.18 or 0.3) end
    row.relist:SetShown(item.cheaper ~= nil)
    Enable(row.relist, item.canCancel and ns.AtAuctionHouse() or false)
    for _, box in ipairs({ row.queued, row.sell, row.vendor }) do box:SetShown(hand) end
    Look.SetChecked(row.queued, not item.hold)
    Enable(row.sell, ready and ns.AtAuctionHouse())
    Enable(row.vendor, ready and ns.AtMerchant())
    row.guilds:SetShown(item.stage == "unsure")
    row.mine:SetShown(item.stage == "unsure")
    -- the item in the panel below stands out
    if hand and ns.sale and ns.sale.key == item.key then
      row.cells[4]:SetText(Colored("ffffd100", "Listing now, see below"))
      row:LockHighlight()
    else
      row:UnlockHighlight()
    end
    row.unsell:SetText(hand and "Untrack" or "Unsell")
    row.unsell:SetShown(hand or item.stage == "listed")
    Enable(row.unsell, hand or (item.canCancel and ns.AtAuctionHouse()) or false)
    row.strike:SetShown(item.strike ~= nil)
  end, SellTooltip, function(row)
    row.tint = row:CreateTexture(nil, "BACKGROUND")
    row.tint:SetAllPoints()
    row.queued = Look.Check(row, function(on)
      ns.SetHold(row.item.key, not on)
      if not on then ns.DropSale(row.item.key) end
    end)
    row.queued:SetPoint("LEFT", 2, 0)
    Hint(row.queued, "Ready to sell", "Untick to put it on hold.")
    local function Action(field, text, width, before, onClick, title, about)
      local b = Button(row, text, width, onClick, 22)
      if before then b:SetPoint("LEFT", before, "RIGHT", 2, 0) else b:SetPoint("LEFT", row.right, 0) end
      b:SetMotionScriptsWhileDisabled(true)
      if title then Hint(b, title, about) end
      row[field] = b
      return b
    end
    local b = Action("sell", "Sell", 46, nil, function() ns.StartSale(row.item.key) end, "List it on the auction house",
      "You see the price first. Needs the auction house open.")
    b = Action("vendor", "Vendor", 56, b, function() ns.VendorThis(row.item) end, "Sell it to this vendor",
      "Needs a merchant open. Buy it back to undo.")
    Action("unsell", "Unsell", 64, b, function() ns.Unsell(row.item) end)
    Tip(row.unsell, function()
      local listed = row.item.stage == "listed"
      GameTooltip:AddLine(listed and "Cancel the auction" or "Stop selling this")
      Say(listed and "You lose the deposit. Needs the auction house open." or "The guild ledger still shows you took it.")
    end)
    Action("relist", "Cancel & relist", 104, nil, function() ns.Relist(row.item) end, "List it again at a better price",
      "Cancel, get it from your mail, then post. You see the numbers first. Needs the auction house open.")
    b = Action("guilds", "Guild's", 70, nil, function() ns.SettleOwner(row.item, true) end, "This was the guild's",
      "Goes in the guild ledger.")
    Action("mine", "Mine", 54, b, function() ns.SettleOwner(row.item, false) end, "This was my own",
      "Goes in your own ledger.")
    local x = StrikeButton(row, function(item) AskStrike(item.strike, item.link) end)
    x:SetPoint("RIGHT", -2, 0)
    Hint(x, "Not a guild item", "Crosses it out of the guild ledger and makes it yours. You can undo this.")
  end, true, SECTIONS)
  -- clicking anywhere on an item opens it in the panel
  list.click = function(item)
    if item.stage == "hand" and not (ns.sale and ns.sale.key == item.key) then ns.StartSale(item.key) end
  end

  local hint = Text(page)
  hint:SetPoint("TOPLEFT", page, "BOTTOMLEFT", 4, -10)
  hint:SetWidth(690)
  local all = Button(page, "", 164, function() ns.SellAll() end, 26)
  all:SetPoint("TOPRIGHT", page, "BOTTOMRIGHT", 0, -3)
  all:SetMotionScriptsWhileDisabled(true)
  Hint(all, "List every ticked item", "One by one. Click Post for each.")
  local check = Button(page, "Check for undercuts", 164, function() ns.CheckUndercuts() end, 26)
  check:SetPoint("RIGHT", all, "LEFT", -6, 0)
  check:SetMotionScriptsWhileDisabled(true)
  Hint(check, "Look up all your listings now", "Needs the auction house open.")

  return function()
    RefreshPanel()
    area:SetPoint("BOTTOMRIGHT", 0, ns.sale and 166 or 0)
    local queued = #ns.Queue()
    all:SetText(("Sell all queued (%d)"):format(queued))
    Enable(all, ns.AtAuctionHouse() and queued > 0 and not ns.sale)
    local done, listed = ns.Checked()
    check:SetText(done < listed and ns.AtAuctionHouse() and ("Checking %d of %d"):format(done + 1, listed) or "Check for undercuts")
    Enable(check, ns.AtAuctionHouse() and listed > 0 and done == listed and not ns.sale)
    local pending = ns.db.pending[ns.Me()]
    if pending and pending.n > 0 and time() - pending.t < 3600 then
      hint:SetText(("%d sold, %s on the way by mail (your own included)."):format(pending.n, ns.Coins(pending.money)))
    elseif ns.AtAuctionHouse() then
      local undercut = ns.db.settings.undercut
      hint:SetText("Untick what you want to keep. " .. (undercut > 0 and ("Prices go %s%% below the lowest."):format(undercut)
        or "Prices match the lowest."))
    else
      hint:SetText(ns.AtMerchant() and "Click Vendor to sell to this merchant."
        or "Open the auction house to list these.")
    end
    local rows = ns.SellList()
    for _, item in ipairs(rows) do
      item.section = SECTION[item.stage]
      if item.link then
        item.worth = ns.Worth(item.link)
        item.icon = select(10, C_Item.GetItemInfo(item.link))
      end
      if item.stage == "hand" then
        item.unit = item.worth.now
        item.total = item.worth.afterCut and item.worth.afterCut * item.qty
      end
    end
    list:Show(rows, "Nothing to sell. Take something out of the guild bank.")
  end
end

-- ledger

local function BuildLedger(page)
  local summary = Text(page, "body")
  summary:SetPoint("TOPLEFT", page, "BOTTOMLEFT", 4, -8)
  summary:SetWidth(495)
  local side = "guild"
  local pay = Button(page, "Pay the guild", 110, nil)
  pay:SetPoint("TOPRIGHT", page, "BOTTOMRIGHT", 0, -4)
  local armed
  pay:SetScript("OnClick", function()
    if armed then
      armed = nil
      ns.PayGuild()
    else
      armed = true
      C_Timer.After(5, function() armed = nil ns.Refresh() end)
    end
    ns.Refresh()
  end)
  local toggle = Button(page, "", 130, function()
    side = side == "guild" and "personal" or "guild"
    ns.Refresh()
  end)
  toggle:SetPoint("RIGHT", pay, "LEFT", -6, 0)
  if ns.Accountant then ns.Accountant(page):SetPoint("RIGHT", toggle, "LEFT", -10, 0) end

  local list = List(page, {
    { "When", 84 }, { "What", 80 }, { "Item", 190 }, { "Qty", 36, "RIGHT" }, { "Sale price", 92, "RIGHT" },
    { "Costs", 78, "RIGHT" }, { "Net", 98, "RIGHT" }, { "Donor", 128 },
  }, function(row, item)
    local r = item.row
    row.cells[1]:SetText(r.pending and Colored("ffffd100", "Pending") or date("%b %d %H:%M", r.t))
    local listed = r.type == "Listed"
    row.cells[2]:SetText(listed and Colored("ff33ccff", ("Listed (%dh)"):format(r.hours)) or r.type)
    local icon = r.type == "Paid to guild" and "Interface\\Icons\\INV_Misc_Coin_01" or item.icon or 134400
    row.cells[3]:SetText(("|T%s:16|t %s"):format(icon, ns.Label(item.link) or r.name))
    row.cells[4]:SetText(r.qty)
    row.cells[5]:SetText(listed and Dim(r.unit * r.qty) or Price(r.gross or r.paid))
    row.cells[6]:SetText(listed and Dim(r.deposit) or Price((r.cut or 0) + (r.fee or 0)))
    row.cells[7]:SetText(r.net ~= 0 and Colored(r.pending and "ffffd100" or r.net > 0 and "ff66ff66" or "ffff6666", ns.Coins(r.net)) or "-")
    row.cells[8]:SetText(ns.ShortName(r.donor) or "")
    row.line:SetShown(r.struck or false)
    for _, cell in ipairs(row.cells) do cell:SetAlpha(r.struck and 0.45 or 1) end
    row.strike:SetShown(r.struck or ns.CanStrike(r))
    row.strike.icon:SetTexture(r.struck and RESTORE or STRIKE)
  end, function(item)
    if item.link then item.worth = ns.Worth(item.link) end
    SellTooltip(item)
    local r = item.row
    if r.type == "Listed" then
      Fact("Listed at", (r.guess and "%s each, for about %d hours" or "%s each, for %d hours"):format(ns.Coins(r.unit), r.hours))
      Fact(r.guess and "Deposit (estimate)" or "Deposit", ns.Coins(r.deposit))
      Say("Not counted yet. You get the deposit back if it sells.")
    end
    if r.pending then
      Say("Sold. Counts when the gold arrives by mail.", 1, 0.82, 0)
    end
    if r.struck then Say("Crossed out, not counted.", 1, 0.4, 0.4) end
  end, function(row)
    row.line = row:CreateTexture(nil, "OVERLAY")
    row.line:SetColorTexture(0.8, 0.8, 0.8, 0.6)
    row.line:SetHeight(1)
    row.line:SetPoint("LEFT", 4, 0)
    row.line:SetPoint("RIGHT", row, "LEFT", row.right - 6, 0)
    StrikeButton(row, function(item)
      if item.row.struck then ns.Restore(item.row) else AskStrike({ item.row }, item.link) end
    end)
    row.strike:SetPoint("LEFT", row.right, 0)
    Tip(row.strike, function()
      local struck = row.item.row.struck
      GameTooltip:AddLine(struck and "Undo" or "Not a guild item")
      Say(struck and "Puts it back in the guild ledger."
        or "Crosses it out of the guild ledger and makes it yours. You can undo this.")
    end)
  end)

  return function()
    local guildKey = ns.GuildKey()
    local rows = {}
    local function Add(r)
      local link = ns.RowLink(r)
      rows[#rows + 1] = { row = r, link = link, icon = link and select(10, C_Item.GetItemInfo(link)),
        name = r.name, qty = r.qty, donor = r.donor }
    end
    for _, r in ipairs(ns.PendingSales(side, guildKey)) do Add(r) end
    for i = #ns.db.journal, 1, -1 do
      local r = ns.db.journal[i]
      if r.side == side and (side ~= "guild" or r.guild == guildKey) then Add(r) end
      if #rows >= 200 then break end
    end
    list:Show(rows, side == "guild" and "Nothing yet." or "No auctions of your own yet.")
    local t = ns.Totals(side, guildKey)
    toggle:SetText(side == "guild" and "Show my own" or "Show the guild's")
    if side == "guild" then
      local owed = t.net - t.paid
      summary:SetText(("Guild profit %s    Paid in %s    %s %s"):format(ns.Coins(t.net), ns.Coins(t.paid),
        owed >= 0 and "You owe the guild" or "The guild owes you", Colored("ffffd100", ns.Coins(math.abs(owed)))))
      pay:SetShown(true)
      Enable(pay, ns.AtBank() and owed > 0)
      pay:SetText(armed and "Click to confirm" or "Pay the guild")
    else
      summary:SetText(("My own profit %s, after %s in cuts and %s in lost deposits"):format(ns.Coins(t.net), ns.Coins(t.cut), ns.Coins(t.fees)))
      pay:Hide()
    end
  end
end

-- report

local function BuildReport(page)
  local edit = Look.TextBox(page, WIDTH - 70)

  local function Fill(text)
    edit:SetText(text)
    edit:SetFocus()
    edit:HighlightText()
  end
  local x = 4
  local function Choice(label, width, fn)
    local b = Button(page, label, width, fn)
    b:SetPoint("TOPLEFT", x, -2)
    x = x + width + 4
  end
  local function Range(name) return function() reportRange = name Fill(ns.DiscordReport(name, reportSide)) end end
  Choice("Today", 70, Range("today"))
  Choice("7 days", 70, Range("week"))
  Choice("All time", 70, Range("all"))
  Choice("Guild", 70, function() reportSide = "guild" Fill(ns.DiscordReport(reportRange, reportSide)) end)
  Choice("My own", 70, function() reportSide = "personal" Fill(ns.DiscordReport(reportRange, reportSide)) end)
  Choice("Copy ledger for Sheets", 170, function() Fill(ns.SheetText(reportSide)) end)

  local donors = Look.Check(page, function(on)
    ns.db.settings.reportDonors = on
    Fill(ns.DiscordReport(reportRange, reportSide))
  end)
  donors:SetPoint("TOPLEFT", x + 8, -4)
  local label = Text(page)
  label:SetPoint("LEFT", donors, "RIGHT", 6, 0)
  label:SetText("Thank each donor")
  Hint(donors, "Who gave what, and what it made", "Guild report only.")

  local hint = Text(page)
  hint:SetPoint("TOPLEFT", page, "BOTTOMLEFT", 4, -8)
  hint:SetText("Ctrl+C, then paste into Discord.")
  return function(opened)
    Look.SetChecked(donors, ns.db.settings.reportDonors)
    if opened then Fill(ns.DiscordReport(reportRange, reportSide)) end
  end
end

-- sort bank

local CELL = 38

-- a picture of a bank tab, laid out like the real one. returns fill(items), its slots and its title
local function Grid(page, title, x)
  local label = Text(page, "label")
  label:SetPoint("TOPLEFT", x, -36)
  label:SetText(title)
  local cells = {}
  for slot = 1, 98 do
    local cell = CreateFrame("Button", nil, page)
    cell:SetSize(CELL - 3, CELL - 3)
    cell:SetPoint("TOPLEFT", x + math.floor((slot - 1) / 7) * CELL, -56 - (slot - 1) % 7 * CELL)
    cell.back = cell:CreateTexture(nil, "BACKGROUND")
    cell.back:SetAllPoints()
    cell.icon = cell:CreateTexture(nil, "ARTWORK")
    cell.icon:SetPoint("TOPLEFT", 3, -3)
    cell.icon:SetPoint("BOTTOMRIGHT", -3, 3)
    cell.rarity = cell:CreateTexture(nil, "OVERLAY") -- a line over green items and better
    cell.rarity:SetPoint("TOPLEFT", 3, -3)
    cell.rarity:SetPoint("TOPRIGHT", -3, -3)
    cell.rarity:SetHeight(4)
    cell.count = cell:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    cell.count:SetPoint("BOTTOMRIGHT", -4, 4)
    Tip(cell, function()
      if not cell.item then return false end
      GameTooltip:SetHyperlink(cell.item.link)
      Say(cell.item.group, cell.r, cell.g, cell.b)
      Fact("Value, each", Price(ns.Value(cell.item.link)))
    end)
    cell:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    cell:SetScript("OnClick", function(_, button)
      if not cell.item then return end
      if button == "RightButton" then ns.ToggleSpecial(cell.item.link) else HandleModifiedItemClick(ns.Label(cell.item.link)) end
    end)
    cells[slot] = cell
  end
  return function(items)
    for slot, cell in ipairs(cells) do
      local item = items[slot]
      cell.item = item
      cell.icon:SetShown(item ~= nil)
      cell.rarity:SetShown(item ~= nil and item.quality >= 2)
      cell.count:SetText(item and item.qty > 1 and item.qty or "")
      if item then
        cell.icon:SetTexture(item.icon)
        cell.r, cell.g, cell.b = Look.RGB(item.color)
        cell.back:SetColorTexture(cell.r, cell.g, cell.b, 0.9)
        local r, g, b = C_Item.GetItemQualityColor(item.quality)
        cell.rarity:SetColorTexture(r, g, b)
      else
        cell.back:SetColorTexture(1, 1, 1, 0.05)
      end
    end
  end, cells, label
end

local function BuildSort(page)
  local Mark
  page, Mark = LastKnown(page)
  local FillNow, _, now = Grid(page, "Now", 4)
  local FillAfter, sorted = Grid(page, "Sorted", WIDTH - 28 - 14 * CELL)
  local arrow = Text(page, "big")
  arrow:SetTextScale(2)
  arrow:SetText(">")
  arrow:SetPoint("CENTER", page, "TOPLEFT", WIDTH / 2 - 14, -56 - 3.5 * CELL)

  local orders = {}
  for i = #ns.SORT_BY, 1, -1 do
    local by = ns.SORT_BY[i]
    local b = Look.Choice(page, by, 64, function() ns.SetSortBy(by) end)
    b:SetPoint("TOPRIGHT", -8 - (#ns.SORT_BY - i) * 66, -31)
    orders[by] = b
  end
  local orderLabel = Text(page)
  orderLabel:SetPoint("RIGHT", orders[ns.SORT_BY[1]], "LEFT", -8, 0)
  orderLabel:SetText("Inside a group, by")
  local empty = Text(page, "off")
  empty:SetPoint("CENTER")
  local status = Text(page)
  status:SetPoint("TOPLEFT", page, "BOTTOMLEFT", 4, -10)
  status:SetWidth(800)

  local picked, shown -- the bank tab you clicked, and the one on the page
  local go = Button(page, "Sort this tab", 164, function()
    if ns.Sorting() then ns.StopSort("Sorting stopped.") else ns.SortTab(shown) end
  end, 26)
  Look.Main(go)
  go:SetPoint("TOPRIGHT", page, "BOTTOMRIGHT", 0, -3)

  local reset = Button(page, "Default order", 120, function() ns.ResetGroups() end, 26)
  reset:SetPoint("RIGHT", go, "LEFT", -6, 0)

  -- drag a group, by its name or by its items in the sorted tab, onto another one
  local chips, dragged = {}, nil
  local ghost = CreateFrame("Frame", nil, page) -- its name, stuck to the mouse
  ghost:SetFrameStrata("TOOLTIP")
  ghost:SetSize(1, 1)
  ghost:Hide()
  local ghostText = Text(ghost, "big")
  ghostText:SetPoint("BOTTOMLEFT", 12, 4)
  ghost:SetScript("OnUpdate", function()
    local x, y = GetCursorPosition()
    local scale = ghost:GetEffectiveScale()
    ghost:ClearAllPoints()
    ghost:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x / scale, y / scale)
  end)
  local function Draggable(widget)
    widget:RegisterForDrag("LeftButton")
    widget:SetScript("OnDragStart", function()
      if not widget.item or ns.Sorting() then return end
      dragged = widget.item.group
      ghostText:SetText(Colored("ff" .. widget.item.color, dragged))
      ghost:Show()
      GameTooltip:Hide()
    end)
    widget:SetScript("OnDragStop", function()
      local name = dragged
      dragged = nil
      ghost:Hide()
      if not name then return end
      for _, list in ipairs({ chips, sorted }) do
        for _, other in ipairs(list) do
          if other.item and other:IsShown() and other:IsMouseOver() then return ns.MoveGroup(name, other.item.group) end
        end
      end
    end)
  end
  for _, cell in ipairs(sorted) do Draggable(cell) end

  local function Chip(i)
    local chip = CreateFrame("Button", nil, page)
    chip:SetHeight(22)
    chip.back = chip:CreateTexture(nil, "BACKGROUND")
    chip.back:SetAllPoints()
    chip.text = Text(chip, "body")
    chip.text:SetPoint("CENTER")
    Look.RowHighlight(chip)
    Draggable(chip)
    chips[i] = chip
    return chip
  end
  local hint = Text(page, "off")
  -- the groups in this tab, left to right
  local function Chips(legend)
    local x, y = 4, -68 - 7 * CELL
    for i, g in ipairs(legend) do
      local chip = chips[i] or Chip(i)
      chip.item = { group = g.name, color = g.color }
      chip.text:SetText(Colored("ff" .. g.color, ("%s %d"):format(g.name, g.stacks)))
      local r, green, b = Look.RGB(g.color)
      chip.back:SetColorTexture(r, green, b, 0.15)
      local width = (chip.text:GetStringWidth() or 80) + 16
      if x + width > WIDTH - 28 then x, y = 4, y - 26 end
      chip:SetWidth(width)
      chip:SetPoint("TOPLEFT", x, y)
      chip:Show()
      x = x + width + 4
    end
    for i = #legend + 1, #chips do chips[i]:Hide() end
    hint:SetPoint("TOPLEFT", 4, y - 32)
    hint:SetText(#legend > 0 and "Drag a group to move it. Right-click an item to put it in Quest, raid and keys, or take it out." or "")
  end

  local choices = {} -- by number and name, since a name can change but a button's text can't
  local function Choices(tabs)
    for _, b in pairs(choices) do b:Hide() end
    for i, t in ipairs(tabs) do
      local id = t.tab .. t.name .. tostring(t.locked)
      local b = choices[id]
      if not b then
        b = Look.Choice(page, t.locked and LOCK .. " " .. Colored("ff808080", t.name) or t.name, 130, function()
          if t.locked then return end
          picked = t.tab
          ns.Refresh()
        end)
        if t.locked then Hint(b, t.name, "Locked. Your rank can't move items in this tab.") end
        choices[id] = b
      end
      b:SetPoint("TOPLEFT", 4 + (i - 1) * 134, 0)
      b:Show()
      Look.Pick(b, t == shown)
    end
  end

  return function(opened)
    if opened then
      dragged = nil
      ghost:Hide()
    end
    local nothing, sorting = Mark(), ns.Sorting()
    local tabs = ns.BankTabs()
    local want = sorting and sorting.tab or picked or GetCurrentGuildBankTab()
    shown = nil
    for _, t in ipairs(tabs) do
      if not t.locked and (t.tab == want or not shown) then shown = t end
    end
    Choices(tabs)
    local preview = shown and ns.SortPreview(shown.tab)
    now:SetText(ns.LastLook() and "Last known" or "Now")
    FillNow(preview and preview.now or {})
    FillAfter(preview and preview.plan or {})
    Chips(preview and preview.legend or {})
    for by, b in pairs(orders) do Look.Pick(b, by == ns.db.settings.sortBy) end
    reset:SetShown(ns.db.settings.sortOrder ~= nil)
    Enable(reset, not sorting)
    empty:SetText(nothing and (ns.AtBank() and "Loading the guild bank..." or "Open the guild bank to sort it.") or "")

    local why = shown and ns.CantSort(shown)
    go:SetText(sorting and "Stop" or "Sort this tab")
    Enable(go, sorting or preview and not why and preview.moves > 0)
    if not shown then status:SetText(#tabs > 0 and "Every tab is locked for your rank." or "")
    elseif sorting then status:SetText(preview and ("Sorting, %d to go."):format(preview.moves) or "Sorting...")
    elseif why then status:SetText(why)
    elseif not preview then status:SetText("Loading the items...")
    elseif preview.moves == 0 then
      status:SetText(ns.SortNote(shown.tab, true) or next(preview.now) and "Already sorted." or "This tab is empty.")
    else status:SetText((preview.moves == 1 and "1 move. " or ("%d moves. "):format(preview.moves)) .. (ns.SortNote(shown.tab, false) or "")) end
  end
end

-- settings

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
    local b = Button(page, label, width, function() ns.CopyText(text, how) end, 24)
    if before then b:SetPoint("LEFT", before, "RIGHT", 4, 0) else b:SetPoint("TOPLEFT", x, y) y = y - 32 end
    return b
  end

  Line("big", "Blizzard auction data (optional)", 30)
  Line("body", "Everything works without it. It double-checks prices every hour and counts sales per day.", 28)
  if not ns.HasHelper() then
    Line("body", "Needs Windows, a free Blizzard key and the GitHub version.", 28)
    Copy("Copy GitHub link", 150, "https://github.com/0xVANISHED/sweaty-guild-accountant/releases", "Ctrl+C, then paste it in your browser.")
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
  local regions = {}
  for i, region in ipairs(ns.REGIONS) do
    local b = Look.Choice(page, region:upper(), 44, function()
      ns.SetKey("region", region)
      Refresh()
    end)
    if i == 1 then Row("Region", b) else b:SetPoint("LEFT", regions[i - 1], "RIGHT", 2, 0) end
    regions[i] = b
  end
  local types = {}
  for i, realmType in ipairs(ns.REALM_TYPES) do
    local b = Look.Choice(page, realmType, #realmType * 7 + 26, function()
      ns.FindHouses(realmType)
      Refresh(true)
    end)
    if i == 1 then Row("Realm type", b) else b:SetPoint("LEFT", types[i - 1], "RIGHT", 2, 0) end
    types[i] = b
  end
  local names = {}
  local function House(label, field)
    local box = Row(label, Look.Number(page, 60, function(n)
      if n > 0 and n ~= ns.HouseNumber(field) then
        ns.SetKey(field, n)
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
    note:SetText(found and Colored("ff66ff66", "Found it. Works after you log out.") or Colored("ffff6666", "The game won't say. Pick your realm type above."))
  end, 24)
  find:SetPoint("LEFT", faction, "RIGHT", 150, 0)
  note = Line("body", "", 28)

  local forget = Button(page, "Forget keys", 110, function()
    ns.SetKey("clientId", nil)
    ns.SetKey("secret", nil)
    note:SetText("Keys cleared. Log out to remove them from disk.")
    Refresh()
  end, 24)
  forget:SetPoint("TOPLEFT", 8, y)
  y = y - 40
  local data, status = Line("body", ""), Line("body", "", 30)
  Line("small", "Setup: get a free key, enter it above, quit the game, then run the setup.", 16)
  Line("small", "To run a tool: copy its path, press Win+R, paste.", 22)
  local how = "Ctrl+C, then Win+R and paste.\nGame installed somewhere else? Change the first part."
  local b = Copy("Copy key website", 130, "https://develop.battle.net/access/clients", "Ctrl+C, then paste it in your browser.")
  b = Copy("Copy setup path", 130, ns.ToolPath("Set up auction data.cmd"), how, b)
  b = Copy('Copy "run it now" path', 160, ns.ToolPath("Get auction data now.cmd"), how, b)
  Copy("Copy spreadsheet path", 160, ns.ToolPath("Export ledger.cmd"), how, b)
  Line("small", "Keys are saved unencrypted, so don't share SweatyGuildAccountant_Data.lua.", 18)

  function Refresh(opened)
    id.Fill()
    secret.Fill()
    for i, region in ipairs(ns.REGIONS) do Look.Pick(regions[i], region == ns.Region()) end
    if opened then
      faction:SetText(tostring(ns.HouseNumber("faction") or ""))
      neutral:SetText(tostring(ns.HouseNumber("neutral") or ""))
      note:SetText("")
    end
    for field, name in pairs(names) do name:SetText(ns.HouseName(ns.HouseNumber(field)) or "") end
    local _, realmType = ns.HouseName(ns.HouseNumber("faction"))
    for i, t in ipairs(ns.REALM_TYPES) do Look.Pick(types[i], t == realmType) end
    local t, last = ns.MarketTime(), SweatyGuildAccountantFeedStatus
    data:SetText(t and ("Listings as of %s."):format(Since(t)) or "No auction data yet.")
    status:SetText(last and ("Helper, %s: %s"):format(Since(last.t), last.text) or "The helper hasn't run yet.")
  end
  return Refresh
end

-- its own page: the names come from the bank, and the game's Defaults button can't reach it
local function BuildTabsPage(page)
  local hint = Text(page, "body")
  hint:SetPoint("TOPLEFT", 10, -10)
  local boxes = {} -- one for each tab the bank can have
  for tab = 1, MAX_GUILDBANK_TABS or 8 do
    local box = Look.Check(page, function(on) ns.ProtectTab(tab, on) end)
    box:SetPoint("TOPLEFT", 10, -12 - tab * 28)
    box.name = Text(box, "label")
    box.name:SetPoint("LEFT", box, "RIGHT", 8, 0)
    boxes[tab] = box
  end
  return function()
    local tabs = ns.KnownTabs()
    hint:SetText(#tabs > 0 and "Ticked tabs are never touched." or "Open the guild bank once to see its tabs.")
    for _, box in ipairs(boxes) do box:Hide() end
    for _, t in ipairs(tabs) do
      local box = boxes[t.tab]
      box:Show()
      box.name:SetText(t.name)
      box:SetChecked(t.protected)
    end
  end
end

local category
local comeBack = false -- the window was open, so it returns when you close the settings

-- everything else uses the game's own checkboxes and sliders. DON'T use AddShownPredicate
-- in here: the game calls it unprotected, and then blames us for what it does next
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
    options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(n) return shownAs:format(math.floor(n + 0.5)) end)
    local setting = Setting(id, Settings.VarType.Number, label, default, get, function(n) set(math.floor(n + 0.5)) end)
    Settings.CreateSlider(category, setting, options, about)
  end
  local saved, defaults = ns.db.settings, ns.DEFAULTS

  Header("Selling")
  Slider("UNDERCUT", "Undercut by", "%d%%", "0 matches the lowest price.", 0, 50, defaults.undercut,
    function() return saved.undercut end, function(n) saved.undercut = n end)
  Check("BAIT", "Ignore bait prices", "Skips a few units listed cheap to trick you.", defaults.ignoreBait,
    function() return saved.ignoreBait end, function(on) saved.ignoreBait = on end)

  Header("Looks")
  Check("MINIMAP", "Minimap button", nil, true, function() return not saved.minimap.hide end, function(on) ns.ShowMinimapButton(on) end)
  if DaylightUI then
    Check("DAYLIGHT", "Match DaylightUI", nil, defaults.daylight, function() return saved.daylight end, function(on)
      saved.daylight = on
      ns.RedrawWindow()
    end)
  end

  Header("Undercut and bait limits")
  for _, l in ipairs(ns.LIMITS) do
    local id, low, high, label, shownAs, about = unpack(l)
    Slider(id:upper(), label, shownAs, about, low, high, defaults.limits[id], function() return saved.limits[id] end, function(n)
      ns.SetLimit(id, n)
      ns.SettingsChanged()
    end)
  end
  layout:AddInitializer(CreateSettingsButtonInitializer("Limits", "Reset to defaults", function()
    ns.ResetLimits()
    ns.SettingsChanged()
  end, "Only the limits above.", true))

  local function Page(title, build)
    local page, Refresh = CreateFrame("Frame"), nil
    page:Hide()
    function page.OnRefresh()
      Refresh = Refresh or Look.Plain(build, page)
      Refresh(true)
    end
    Settings.RegisterCanvasLayoutSubcategory(category, page, title)
  end
  Page("Protected bank tabs", BuildTabsPage)
  Page("Blizzard auction data", BuildDataPage)
  Settings.RegisterAddOnCategory(category)
  SettingsPanel:HookScript("OnHide", function()
    if not comeBack then return end
    comeBack = false
    -- right after this the game closes one open window, or else opens its menu.
    -- so it gets ours to close, and then we're back
    ns.ShowTab(current)
    C_Timer.After(0, function() ns.ShowTab(current) end)
  end)
end)

-- show values that changed somewhere else, like in chat
function ns.SettingsChanged()
  for _, id in ipairs({ "UNDERCUT", "MINIMAP", "DAYLIGHT" }) do Settings.NotifyUpdate("SWEATYGUILDACCOUNTANT_" .. id) end
  for _, l in ipairs(ns.LIMITS) do Settings.NotifyUpdate("SWEATYGUILDACCOUNTANT_" .. l[1]:upper()) end
end

function ns.OpenSettings()
  if InCombatLockdown() then ns.Print("The settings can't open in combat.") return end
  comeBack = window ~= nil and window:IsShown()
  if comeBack then window:Hide() end
  Settings.OpenToCategory(category:GetID())
end
-- window

local PAGES = {
  { "bank", "Guild bank", BuildBank }, { "sell", "To sell", BuildSell },
  { "ledger", "Ledger", BuildLedger }, { "report", "Report", BuildReport }, { "sort", "Sort bank", BuildSort },
}

local dataButton

local function Create()
  window = Look.Window("SweatyGuildAccountantFrame", "Sweaty Guild Accountant", WIDTH, HEIGHT)
  window:SetFrameStrata("HIGH")
  window:SetToplevel(true)
  window:SetClampedToScreen(true)
  window:SetMovable(true)
  window:EnableMouse(true)
  window:RegisterForDrag("LeftButton")
  window:SetScript("OnDragStart", window.StartMoving)
  window:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, relative, x, y = self:GetPoint()
    ns.db.settings.position = { point, relative, x, y }
  end)
  local p = ns.db.settings.position or { "CENTER", "CENTER", 0, 0 }
  window:SetPoint(p[1], UIParent, p[2], p[3], p[4])
  tinsert(UISpecialFrames, "SweatyGuildAccountantFrame") -- escape closes it

  for i, page in ipairs(PAGES) do
    local id, label, build = page[1], page[2], page[3]
    local frame = CreateFrame("Frame", nil, window)
    frame:SetPoint("TOPLEFT", 12, -60)
    frame:SetPoint("BOTTOMRIGHT", -12, 40)
    local button = Look.Choice(window, label, 110, function() ns.ShowTab(id) end, true)
    button:SetPoint("TOPLEFT", 12 + (i - 1) * 114, -32)
    tabs[id] = { frame = frame, button = button, refresh = build(frame) }
  end
  Tip(Look.Cog(window, ns.OpenSettings), function() GameTooltip:AddLine("Settings") end)
  dataButton = Button(window, "", 250, function() ns.GetNewData() end, 22)
  dataButton:SetPoint("TOPRIGHT", -12, -32)
  Hint(dataButton, "Blizzard's auction data", "Loads the newest copy. Sell always checks the live price too.")
  window:Hide()
end

function ns.Refresh(opened)
  if not window or not window:IsShown() then return end
  for id, tab in pairs(tabs) do
    tab.frame:SetShown(id == current)
    Look.Pick(tab.button, id == current)
  end
  local t = ns.MarketTime()
  dataButton:SetShown(ns.HasHelper())
  dataButton:SetText((ns.CanLoadData() and "Get new auction data" or "Reload for auction data") .. (t and (" (%s)"):format(Since(t)) or ""))
  tabs[current].refresh(opened)
end

function ns.ShowTab(id)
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
  current = id
  window:Show()
  ns.Refresh(true)
end

-- make the window again, after a change to how it looks
function ns.RedrawWindow()
  if not window then return end
  local open = window:IsShown()
  window:Hide()
  window = nil
  wipe(tabs)
  if open then ns.ShowTab(current) end
end

function ns.ToggleWindow()
  if window and window:IsShown() then window:Hide() else ns.ShowTab(ns.AtBank() and "bank" or (ns.AtAuctionHouse() or ns.AtMerchant()) and "sell" or current) end
end

function ns.ShowReport(range)
  reportRange, reportSide = range, "guild"
  ns.ShowTab("report")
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
for _, event in ipairs({ "GET_ITEM_INFO_RECEIVED", "GUILD_ROSTER_UPDATE", "BAG_UPDATE_DELAYED", "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" }) do
  ns.On(event, RefreshSoon)
end

-- minimap button
-- a plain one on purpose, not LibDBIcon's. with two addons collecting buttons, one takes
-- LibDBIcon's back out of the other's tray through its list, and you get an empty slot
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
  icon:SetTexture("Interface\\AddOns\\SweatyGuildAccountant\\icon")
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
