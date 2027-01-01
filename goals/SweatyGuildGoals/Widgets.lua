-- what the pages are made of, and the sizes and colors they share
local _, ns = ...

local Look = ns.Look

Look.WIDTH, Look.HEIGHT = 1050, 520
Look.SIDE, Look.ABOVE, Look.BELOW = 16, 68, 46 -- around a page
Look.INNER = Look.WIDTH - 2 * Look.SIDE
Look.GAP = 24 -- between two columns
Look.ROW = 28
Look.CHECK = "Interface\\RaidFrame\\ReadyCheck-Ready"

Look.GOOD, Look.BAD, Look.GRAY, Look.GUILD = "ff59d95c", "ffff6b5e", "ff9d9d9d", "ff40ff40"
function Look.Colored(color, text) return "|c" .. color .. text .. "|r" end

-- rows below each other. make(row) adds things to a new one, fill(row, item) writes them. returns Show(items, height,
-- top), and that returns where they end
function Look.Stack(parent, width, make, fill)
  local rows = {}
  return function(items, height, top)
    for i, item in ipairs(items) do
      local row = rows[i]
      if not row then
        row = CreateFrame("Button", nil, parent)
        make(row)
        rows[i] = row
      end
      row.item = item
      row:SetSize(width, height)
      row:SetPoint("TOPLEFT", 0, -top - height * (i - 1))
      fill(row, item)
      row:Show()
    end
    for i = #items + 1, #rows do rows[i]:Hide() end
    return top + height * #items
  end
end

-- returns what scrolls, the frame to put things in, and Fit(height) for after that
function Look.ScrollBox(parent, width)
  local scroll, Scrolled = Look.Scroll(parent)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetWidth(width)
  scroll:SetScrollChild(child)
  return scroll, child, function(height)
    child:SetHeight(math.max(1, height))
    Scrolled()
  end
end

-- both of them, when rows are all there is
function Look.Rows(parent, width, height, make, fill)
  local scroll, child, Fit = Look.ScrollBox(parent, width)
  local Show = Look.Stack(child, width, make, fill)
  return scroll, function(items) Fit(Show(items, height, 0)) end
end

-- not while you're typing in it
function Look.Refill(box, text) if not box:HasFocus() and box:GetText() ~= text then box:SetText(text) end end

-- the strip below a page
function Look.Foot(page, left, label, onClick)
  local button = Look.Button(page, label, 160, onClick)
  button:SetPoint("RIGHT", page, "BOTTOMRIGHT", 0, -Look.BELOW / 2)
  Look.Main(button)
  local text = Look.Text(page)
  text:SetPoint("LEFT", page, "BOTTOMLEFT", left, -Look.BELOW / 2)
  text:SetPoint("RIGHT", button, "LEFT", -12, 0)
  return text, button
end

-- a line in the middle of the gap after x
function Look.Divider(page, x)
  local line = page:CreateTexture(nil, "ARTWORK")
  line:SetPoint("TOPLEFT", x + Look.GAP / 2, 0)
  line:SetPoint("BOTTOMLEFT", x + Look.GAP / 2, 8)
  line:SetWidth(1)
  line:SetColorTexture(1, 1, 1, 0.08)
end

-- a shift-clicked item goes after what's already there
function Look.AddLink(box, link)
  ns.Learn(ns.ItemID(link))
  box:SetText(ns.Trim(box:GetText() .. " " .. (link:match("%[(.-)%]") or "")))
  box:SetFocus()
end

-- with a list of who you could mean. the game has one too, but that also works for the chat, so leave it alone.
-- box.Take(name) fills it in and then runs Done. call this last, it goes before the keys the box already has.
-- Look.naming = the one you're typing in
local MOST_NAMES = 6
function Look.NameBox(box, Done)
  local list, rows, at -- at = the row you'd take with enter
  local function Close() if list then list:Hide() end end
  local function IsOpen() return list ~= nil and list:IsShown() end
  local function Point(i)
    at = i
    for n, row in ipairs(rows) do row.on:SetShown(n == i) end
  end
  function box.Take(name)
    box:SetText(name)
    box:SetCursorPosition(#name)
    Close()
    if Done then Done(box) end
  end
  local function Open()
    local typed = ns.Trim(box:GetText())
    local names = typed ~= "" and ns.Suggest(typed, MOST_NAMES) or {}
    if #names == 0 or #names == 1 and names[1].name == typed then return Close() end
    if not list then
      list, rows = Look.List(box), {}
      list:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -2)
    end
    local wide, first = box:GetWidth(), 1
    for i, who in ipairs(names) do
      local row = rows[i]
      if not row then
        row = CreateFrame("Button", nil, list)
        row:SetPoint("TOPLEFT", 1, -4 - 20 * (i - 1))
        row.on = row:CreateTexture(nil, "ARTWORK")
        row.on:SetAllPoints()
        row.on:SetColorTexture(1, 1, 1, 0.12)
        row.name = Look.Text(row)
        row.name:SetPoint("LEFT", 8, 0)
        row:SetScript("OnEnter", function() Point(i) end)
        row:SetScript("OnClick", function() box.Take(row.who) end)
        rows[i] = row
      end
      row.who = who.name
      row.name:SetText(who.isMember and Look.Colored(Look.GUILD, who.name) or who.name)
      wide = math.max(wide, row.name:GetUnboundedStringWidth() + 18)
      if who.name:lower() == typed:lower() then first = i end
      row:Show()
    end
    for i, row in ipairs(rows) do
      row:SetSize(wide - 2, 20)
      if i > #names then row:Hide() end
    end
    list:SetSize(wide, 8 + 20 * #names)
    list:Show()
    Point(first)
  end

  -- with the list open a key is for the list
  local function Key(name, fn)
    local before = box:GetScript(name)
    box:SetScript(name, function(self, ...)
      if IsOpen() then fn(...) elseif before then before(self, ...) end
    end)
  end
  local function Step(by)
    local n = 0
    for _, row in ipairs(rows) do if row:IsShown() then n = n + 1 end end
    Point((at - 1 + by) % n + 1)
  end
  box:SetAltArrowKeyMode(false)
  Key("OnEnterPressed", function() box.Take(rows[at].who) end)
  Key("OnEscapePressed", Close)
  Key("OnTabPressed", function() Step(IsShiftKeyDown() and -1 or 1) end)
  Key("OnArrowPressed", function(key) if key == "UP" then Step(-1) elseif key == "DOWN" then Step(1) end end)
  box:HookScript("OnTextChanged", function(_, typed) if typed then Open() else Close() end end)
  box:HookScript("OnEditFocusGained", function() Look.naming = box end)
  box:HookScript("OnEditFocusLost", function()
    if Look.naming == box then Look.naming = nil end
    Close()
    box:HighlightText(0, 0)
  end)
  function box:HasStickyFocus() return IsOpen() and list:IsMouseOver() end -- or the game takes it before your click
end
