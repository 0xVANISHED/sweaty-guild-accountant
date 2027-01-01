-- the Goals page: how it works, a card for each goal, and on the right what it asks for and what people gave. or the
-- same goal to edit
local _, ns = ...

local Look = ns.Look
local Button, Text, Enable, Hint, Colored = Look.Button, Look.Text, Look.Enable, Look.Hint, Look.Colored

local HOW, LEFT, GAP = 220, 270, Look.GAP
local RIGHT = Look.INNER - HOW - LEFT - 2 * GAP
local CARD, ROOM = 64, 8 -- a goal, and the room below it
local ROW, TALL = Look.ROW, 42 -- tall = a donation that says where it is
local LIST = RIGHT - 26 -- next to the scroll bar
local WHAT, BAR = 190, 230 -- where what they gave starts, and the bar of something it asks for

local COLORS = { { 1, 0.78, 0.2 }, { 0.3, 0.72, 1 }, { 0.78, 0.5, 1 }, { 1, 0.5, 0.3 }, { 0.25, 0.85, 0.7 },
  { 1, 0.45, 0.68 } }
local DONE, DULL = { 0.35, 0.85, 0.36 }, { 0.55, 0.55, 0.55 }

-- nobank = without a guild bank, last = its last chat line then
local STEPS = {
  { "Put gold or items in the guild bank.",
    nobank = "No guild bank yet? Mail it to whoever collects." },
  { "Say it in guild chat. Shift-click puts an item in the line:", "!donate 5g", "!donate 20x[Runecloth]",
    "!donate [Runecloth] 5g", last = "!donate 5g to Magey Magerson" },
  { "For somebody else, in the guild or not:", "!donated Roguey Roguerson 5g" },
  { "It says \"In the bank\" once it's there.",
    nobank = "No bank? You get a check mark when whoever has it says so too." },
}

local function BuildHow(page)
  local title = Text(page, "big")
  title:SetPoint("TOPLEFT", 0, -3)
  title:SetText("How it works")
  local above, lines = title, {}
  for i, step in ipairs(STEPS) do
    local number, words = Text(page, "big"), Text(page)
    words:SetPoint("TOPLEFT", above, "BOTTOMLEFT", i == 1 and 24 or 0, -14)
    words:SetWidth(HOW - 24)
    words:SetWordWrap(true)
    number:SetPoint("TOPLEFT", words, -24, 2)
    number:SetText(i)
    number:SetTextColor(unpack(COLORS[i]))
    lines[i] = { words = words }
    above = words
    for n = 2, #step do
      local said = CreateFrame("Frame", nil, page)
      said:SetSize(HOW - 24, 24)
      said:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, n == 2 and -8 or -4)
      local back = said:CreateTexture(nil, "BACKGROUND")
      back:SetAllPoints()
      back:SetColorTexture(0, 0, 0, 0.45)
      local line = Text(said)
      line:SetPoint("LEFT", 8, 0)
      line:SetText(Colored(Look.GUILD, step[n]))
      lines[i].last = line
      above = said
    end
  end
  return function()
    local bank = ns.HasBank()
    for i, step in ipairs(STEPS) do
      local nobank = not bank and step.nobank
      lines[i].words:SetText(nobank and step[1] .. "\n" .. Colored(Look.GRAY, nobank) or step[1])
      if step.last then lines[i].last:SetText(Colored(Look.GUILD, bank and step[#step] or step.last)) end
    end
  end
end

local function ColorOf(goal)
  if goal.unplaced then return DULL end
  return ns.Share(goal) >= 1 and DONE or COLORS[(goal.id - 1) % #COLORS + 1]
end

local function IsPrivate(goal) return not goal.unplaced and not goal.live end

local function MakeCard(row)
  row.Paint = Look.Card(row, ROOM)
  row.frame = row:CreateTexture(nil, "ARTWORK")
  row.frame:SetSize(42, 42)
  row.frame:SetPoint("TOPLEFT", 10, -11)
  row.icon = row:CreateTexture(nil, "ARTWORK", nil, 1)
  row.icon:SetSize(38, 38)
  row.icon:SetPoint("CENTER", row.frame)
  row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  row.done = row:CreateTexture(nil, "OVERLAY")
  row.done:SetSize(20, 20)
  row.done:SetPoint("CENTER", row.frame, "BOTTOMRIGHT", -3, 3)
  row.done:SetTexture(Look.CHECK)
  row.name = Text(row, "big")
  row.name:SetPoint("RIGHT", -8, 0)
  row.bar = Look.Bar(row, 18)
  row.bar:SetPoint("RIGHT", -10, 0)
end

local function FillCard(row, goal, isPicked)
  local color, x = ColorOf(goal), goal.unplaced and 10 or 62
  row.Paint(color, isPicked, IsPrivate(goal))
  row.name:SetPoint("TOPLEFT", x, -11)
  row.bar:SetPoint("TOPLEFT", x, -35)
  row.frame:SetShown(not goal.unplaced)
  row.icon:SetShown(not goal.unplaced)
  if goal.unplaced then
    row.name:SetText("Unassigned donations")
    row.bar.Set(0, 1, color)
    row.bar.text:SetText(goal.count .. " to assign")
    row.done:Hide()
    return
  end
  local share, says = ns.Share(goal)
  local state = goal.draft and " (empty)" or ns.CanEdit() and ns.IsWaiting(goal) and " (waiting)" or ""
  local first = ns.Lines(goal)[1]
  row.frame:SetColorTexture(color[1], color[2], color[3], 0.9)
  row.icon:SetTexture(first and ns.LineIcon(first) or 134400)
  row.name:SetText(ns.GoalName(goal))
  row.bar.Set(share, row:GetWidth() - 72, color)
  row.bar.text:SetText(says .. state)
  row.done:SetShown(share >= 1)
end

-- the goals, then what isn't in any of them
local function Cards(picked)
  local cards = ns.Goals()
  local rows, left = ns.CanEdit() and ns.GiftsOf(nil) or {}, 0
  for _, row in ipairs(rows) do if not row.cancelled and not row.passed then left = left + 1 end end
  -- cancelled ones stay until you look at something else
  if left > 0 or picked == 0 and #rows > 0 then cards[#cards + 1] = { id = 0, unplaced = true, count = left } end
  return cards
end

-- what happens to its donations
local function AfterDelete(goal)
  local n = 0
  for _, row in ipairs(ns.GiftsOf(goal)) do
    if not row.cancelled and not row.passed and not row.earlier then n = n + 1 end
  end
  if n == 0 then return end
  if ns.Share(goal) >= 1 then return "What people gave still counts in the report." end
  return n == 1 and "Its donation goes to Unassigned donations."
    or ("Its %d donations go to Unassigned donations."):format(n)
end

-- the boxes for a donation by hand. OnAdd(who, what, has) returns false when that didn't work
local function BuildForm(view, OnAdd)
  local form = CreateFrame("Frame", nil, view)
  form:SetPoint("TOPLEFT", 0, -58)
  form:SetPoint("TOPRIGHT", 0, -58)
  form:SetHeight(30)
  local who = Look.Entry(form, 150, nop, "Character name")
  who:SetPoint("LEFT", 4, 0)
  Hint(who, "Who gave it", "Any character, in your guild or not. You can shift-click a name in chat.")
  local what = Look.Entry(form, 200, nop, "5g, or 20x runecloth")
  what:SetPoint("LEFT", who, "RIGHT", 10, 0)
  Hint(what, "What they gave", "Gold like 5g, items like 20x runecloth, or both. You can shift-click items.")
  local has = Look.Entry(form, 124, nop, "Who has it")
  has:SetPoint("LEFT", what, "RIGHT", 10, 0)
  Hint(has, "Who has it", "Without a guild bank, whoever got it keeps it for now.")
  has:HookScript("OnEditFocusGained", function(self) self:HighlightText() end)

  local function Add()
    local name, gave = ns.Trim(who:GetText()), ns.Trim(what:GetText())
    local holder = has:IsShown() and ns.Trim(has:GetText()) or ""
    if name == "" then who:SetFocus() return end
    if gave == "" then what:SetFocus() return end
    if not OnAdd(name, gave, holder ~= "" and holder or nil) then return end
    who:SetText("")
    what:SetText("")
    who:SetFocus()
  end
  who:SetScript("OnEnterPressed", function() what:SetFocus() end)
  what:SetScript("OnEnterPressed", Add)
  has:SetScript("OnEnterPressed", Add)
  Look.NameBox(who, function() what:SetFocus() end)
  Look.NameBox(has)
  local add = Button(form, "Add", 50, Add)
  add:SetPoint("RIGHT")
  Hint(add, "Add it", "It also goes in guild chat, so everybody's addon has it.")

  function form.Start()
    has:SetText(ns.Me())
    who:SetFocus()
  end
  function form.Settle()
    who:ClearFocus()
    what:ClearFocus()
    has:ClearFocus()
  end
  function form.Fit()
    local bank = ns.HasBank()
    has:SetShown(not bank)
    who:SetWidth(bank and 150 or 124)
    what:SetWidth(bank and 200 or 146)
  end
  function form.Link(link) if form:IsVisible() then Look.AddLink(what, link) end end
  function form.TakeName(name) if form:IsVisible() then who.Take(name) end end
  return form
end

local holding -- the gift you're saying who has it

-- for the tooltip of a donation
local function About(row)
  local gift, line = row.gift, row.lines[1]
  if row.earlier then return "From the guild info. Your addon didn't see who gave it." end
  if row.passed then return "From " .. row.passed .. ", so it counts as theirs." end
  if not gift then return "Put in the guild bank" end
  local says = gift.by and "Added by " .. gift.by or "!donate " .. (gift.words or ns.What(row))
  if row.has then says = says .. "\n" .. row.has .. " has it." end
  if row.part == 0 then return says end
  local what = row.part >= (row.qty or row.copper) and "it" or row.copper and ns.Money(row.part)
    or row.part .. " of them"
  return ("%s\n%s put %s in the guild bank."):format(says, line.who, what)
end

local function MakeDonation(row)
  row.when = Text(row, "off")
  row.when:SetWidth(50)
  row.who = Text(row)
  row.who:SetWidth(114)
  row.check = row:CreateTexture(nil, "ARTWORK")
  row.check:SetSize(14, 14)
  row.check:SetTexture(Look.CHECK)
  row.what = Text(row)

  row.cancel = Button(row, "Cancel", 64, function()
    local gift = row.item
    if gift.assigned and not gift.cancelled and not gift.passed then ns.Assign(gift) else ns.CancelGift(gift) end
  end)
  row.cancel:SetPoint("RIGHT")
  Hint(row.cancel, function()
    local gift = row.item
    if gift.cancelled then return "Count it again." end
    if gift.passed then return "It wasn't from " .. ns.FirstName(gift.passed) .. "." end
    return gift.assigned and "Take it out of this goal." or "Don't count it."
  end)
  row.assign = Button(row, "Assign", 64, function()
    local gift = row.item
    MenuUtil.CreateContextMenu(row.assign, function(_, menu)
      menu:CreateTitle("Assign to")
      for _, goal in ipairs(ns.Choices(gift)) do
        menu:CreateButton(ns.GoalName(goal), function() ns.Assign(gift, goal) end)
      end
    end)
  end)
  row.assign:SetPoint("RIGHT", row.cancel, "LEFT", -6, 0)
  Hint(row.assign, "Pick a goal for it.")
  row.pass = Button(row, "", 116, function() ns.PassOn(row.item) end)
  row.pass:SetPoint("RIGHT", row.cancel, "LEFT", -6, 0)
  Hint(row.pass, function()
    local offer = row.item.offer
    return "Was this from " .. offer.who .. "?",
      ("%s gave %s, and it's not in the guild bank yet. If this is it, it counts once, as theirs.")
        :format(ns.FirstName(offer.who), ns.What(offer.gift))
  end)

  -- who has it, and the box to change that
  row.hold = CreateFrame("Button", nil, row)
  row.hold:SetSize(160, 16)
  row.hold:SetPoint("TOPLEFT", WHAT, -23)
  row.hold:SetScript("OnClick", function()
    holding = row.item.gift
    ns.Refresh()
  end)
  Hint(row.hold, "Who has it", "Press it to change that.")
  row.has = Text(row.hold, "off")
  row.has:SetPoint("LEFT")
  row.name = Look.Entry(row, 150, nop)
  row.name:SetPoint("TOPLEFT", WHAT, -19)
  local function Hold()
    local name = ns.Trim(row.name:GetText())
    holding = nil
    ns.Hold(row.item, name ~= "" and name or nil)
  end
  row.name:SetScript("OnEnterPressed", Hold)
  Look.NameBox(row.name, Hold)
  row.name:HookScript("OnEditFocusLost", function()
    if row.typing and holding == row.typing then holding = nil end
    ns.Refresh()
  end)

  local line = row:CreateTexture(nil, "BACKGROUND")
  line:SetColorTexture(1, 1, 1, 0.07)
  line:SetPoint("BOTTOMLEFT")
  line:SetPoint("BOTTOMRIGHT")
  line:SetHeight(1)
  Look.Tooltip(row, function()
    GameTooltip:AddLine(row.item.who)
    GameTooltip:AddLine(ns.What(row.item), 1, 1, 1)
    GameTooltip:AddLine(About(row.item), 1, 1, 1, true)
    if not row.item.earlier then GameTooltip:AddLine(date("%b %d, %H:%M", row.item.t), 0.6, 0.6, 0.6) end
  end)
end

local function FillDonation(row, gift)
  local can, says = ns.CanEdit(), ns.What(gift)
  local gone = gift.cancelled and " (cancelled)" or gift.passed and " (from " .. ns.FirstName(gift.passed) .. ")"
  row.when:SetText(gift.earlier and "" or date("%b %d", gift.t))
  row.who:SetText(gift.earlier and Colored(Look.GRAY, gift.who) or gift.who)
  row.what:SetText(gone and Colored(Look.GRAY, says .. gone) or says)
  row.check:SetShown(gift.banked and gift.out and not gone)
  row.cancel:SetText((gone or gift.assigned) and "Undo" or "Cancel")
  row.cancel:SetShown(can and not gift.earlier)
  row.assign:SetShown(can and not gift.goal and not gone)
  Enable(row.assign, #ns.Choices(gift) > 0)
  row.pass:SetShown(can and gift.goal ~= nil and gift.offer ~= nil)
  if gift.offer then row.pass:SetText("From " .. ns.FirstName(gift.offer.who) .. "?") end

  local inBank = gift.banked and not gift.out and not gone
  local hold = gift.out and not gone and (can or gift.has)
  local typing = holding ~= nil and holding == gift.gift
  row.hold:EnableMouse(can and not inBank)
  row.hold:SetShown(inBank or hold and not typing)
  row.has:SetText(inBank and Colored(Look.GOOD, "In the bank") or gift.has and gift.has .. " has it" or "Who has it?")
  row.name:SetShown(hold and typing)
  if typing and row.typing ~= holding then
    row.typing = holding
    row.name:SetText(gift.has or ns.Me())
    row.name:SetFocus()
    row.name:HighlightText()
  elseif not typing then
    row.typing = nil
  end

  -- makes room for where it is
  local up = (hold or inBank) and 8 or 0
  row.when:SetPoint("LEFT", 0, up)
  row.who:SetPoint("LEFT", 54, up)
  row.check:SetPoint("LEFT", 172, up)
  row.what:ClearAllPoints()
  row.what:SetPoint("LEFT", WHAT, up)
  local button = row.assign:IsShown() and row.assign or row.pass:IsShown() and row.pass or row.cancel
  if button:IsShown() then row.what:SetPoint("RIGHT", button, "LEFT", -8, up)
  else row.what:SetPoint("RIGHT", 0, up) end
end

-- one thing a goal asks for, with a bar when it has an amount
local function MakeNeed(row)
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(22, 22)
  row.icon:SetPoint("LEFT")
  row.name = Text(row)
  row.name:SetPoint("LEFT", 30, 0)
  row.name:SetWidth(BAR - 38)
  row.bar = Look.Bar(row, 16)
  row.bar:SetPoint("LEFT", BAR, 0)
  row.bar:SetPoint("RIGHT")
  row.always = Text(row, "off")
  row.always:SetPoint("LEFT", BAR, 0)
  Hint(row, function() return row.name:GetText(), row.says end)
end

local function FillNeed(row, need)
  local share, says = ns.LineShare(need.goal, need.line)
  row.says = says
  row.icon:SetTexture(ns.LineIcon(need.line))
  row.name:SetText(ns.LineName(need.line))
  row.bar:SetShown(share ~= nil)
  row.always:SetText(share and "" or says)
  if not share then return end
  row.bar.Set(share, LIST - BAR, share >= 1 and DONE or ColorOf(need.goal))
  row.bar.text:SetText(says)
end

-- view.Fill(goal) shows what it asks for and its donations, nil = the ones in no goal. view.Settle() stops the typing
local function BuildDonations(side, edit)
  local view = CreateFrame("Frame", nil, side)
  view:SetAllPoints()
  local shown, adding, note -- note = about the one you just added
  holding = nil
  local title = Text(view, "big")
  title:SetPoint("TOPLEFT", 0, -3)
  local bar = Look.Bar(view, 14)
  bar:SetPoint("TOPLEFT", 0, -36)
  bar:SetPoint("TOPRIGHT", 0, -36)
  local form = BuildForm(view, function(who, what, has)
    local ok, same = ns.AddGift(shown, who, what, has)
    note = not ok and "Don't know that item, shift-click it."
      or same and "They said that one in chat already, so it counts once." or nil
    ns.Refresh()
    return ok
  end)
  function view.Settle()
    holding = nil
    form.Settle()
  end
  local open = Button(view, "Add donation manually", 170, function()
    adding, note = not adding, nil
    view.Settle()
    ns.Refresh()
    if adding then form.Start() end
  end)
  open:SetPoint("RIGHT", edit, "LEFT", -8, 0)
  Hint(open, function() return adding and "Hide the boxes." or "Write down what somebody gave." end)
  Look.Main(open)
  title:SetPoint("RIGHT", open, "LEFT", -12, 0)

  local about = Text(view)
  about:SetPoint("TOPLEFT", 0, -92)
  about:SetWidth(RIGHT)
  local scroll, list, Fit = Look.ScrollBox(view, LIST)
  local ShowNeeds = Look.Stack(list, LIST, MakeNeed, FillNeed)
  local ShowDonations = Look.Stack(list, LIST, MakeDonation, FillDonation)
  local empty = Text(list, "off")
  empty:SetText("Nothing yet. Guildies type !donate in guild chat, or put it in the guild bank.")

  view.Link, view.TakeName = form.Link, form.TakeName
  function view.Fill(goal)
    if goal ~= shown then adding, note = nil, nil end
    shown = goal
    local can = ns.CanEdit()
    if not can then adding, holding = nil, nil end
    title:SetText(goal and ns.GoalName(goal) or "Unassigned donations")
    bar:SetShown(goal ~= nil)
    if goal then bar.Set(ns.Share(goal), RIGHT, ColorOf(goal)) end
    open:SetShown(can and goal ~= nil)
    open:SetText(adding and "Close" or "Add donation manually")
    form:SetShown(adding == true)
    form.Fit()

    about:SetText(note or "")
    scroll:SetPoint("TOPLEFT", 0, not goal and -34 or note and -116 or adding and -96 or -58)
    scroll:SetPoint("BOTTOMRIGHT", -26, 8)

    local needs, rows, height = {}, ns.GiftsOf(goal), ROW
    for i, line in ipairs(goal and ns.Lines(goal) or {}) do needs[i] = { goal = goal, line = line } end
    for _, row in ipairs(rows) do if (row.out or row.banked) and not row.cancelled then height = TALL end end
    local top = ShowNeeds(needs, ROW, 0) + (#needs > 0 and 10 or 0)
    empty:SetShown(#rows == 0)
    empty:SetPoint("TOPLEFT", 0, -top - 6)
    Fit(math.max(ShowDonations(rows, height, top), top + ROW))
  end
  return view
end

-- view.Fill(goal) shows what it asks for, to change it
local function BuildEditor(side)
  local view = CreateFrame("Frame", nil, side)
  view:SetAllPoints()
  local goal, typing, jump -- jump = the line whose amount you type next

  local add
  local title = Look.Entry(view, 290, function(text)
    goal.name = text
    ns.Changed()
  end, "Title")
  title:SetPoint("TOPLEFT", 4, 0)
  title:SetMaxLetters(40)
  local area = CreateFrame("Frame", nil, view)
  area:SetPoint("TOPLEFT", 0, -30)
  area:SetPoint("BOTTOMRIGHT")

  function view.Settle()
    title:ClearFocus()
    add:ClearFocus()
    if typing then typing:ClearFocus() end
  end
  local function Put(line, amount)
    view.Settle()
    if line == "gold" then
      goal.gold = amount or goal.gold or 0
      ns.Changed()
    else
      ns.AddItem(goal, line, amount)
    end
    if amount then add:SetFocus() else jump = line end
  end

  local function Drop()
    local kind, id = GetCursorInfo()
    if kind ~= "item" then return end
    ClearCursor()
    Put(id)
  end
  local function Droppable(frame)
    frame:EnableMouse(true)
    frame:SetScript("OnReceiveDrag", Drop)
    frame:HookScript("OnMouseUp", Drop)
  end

  local unknown = Text(area, "off")
  add = Look.Entry(area, 260, function() unknown:SetText("") end, "Add an item, or gold like 50g")
  add:SetPoint("TOPLEFT", 4, -6)
  unknown:SetPoint("LEFT", add, "RIGHT", 10, 0)
  Hint(add, "Add to the goal", "Shift-click an item, drop it here, or type it, like 20x runecloth. With an amount "
    .. "it's needed once. Without one it's always needed.")
  title:SetScript("OnEnterPressed", function() add:SetFocus() end)
  add:SetScript("OnEnterPressed", function(self)
    if ns.Trim(self:GetText()) == "" then self:ClearFocus() return end
    local line, amount = ns.ReadNeed(self:GetText())
    if not line then unknown:SetText("Don't know that one, shift-click it.") return end
    self:SetText("")
    Put(line, amount)
  end)

  local scroll, Show = Look.Rows(area, LIST, ROW, function(row)
    Droppable(row)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(22, 22)
    row.icon:SetPoint("LEFT", 4, 0)
    row.gone = Button(row, "x", 24, function()
      view.Settle()
      if row.item == "gold" then goal.gold = nil else goal.items[row.item] = nil end
      ns.Changed()
    end)
    row.gone:SetPoint("RIGHT")
    Hint(row.gone, "Take it out of the goal.")
    row.amount = Look.Entry(row, 60, function(text)
      local amount = tonumber(text) or 0
      if row.item == "gold" then goal.gold = amount else goal.items[row.item] = amount end
      ns.Changed()
    end, "always")
    Hint(row.amount, function()
      return row.item == "gold" and "How much gold you need."
        or "How many you need, once. Leave it empty if it's always needed."
    end)
    row.amount:SetNumeric(true)
    row.amount:SetMaxLetters(5)
    row.amount:SetScript("OnEnterPressed", function() add:SetFocus() end)
    row.amount:HookScript("OnEditFocusGained", function(self) typing = self end)
    row.each = Text(row, "off")
    row.each:SetPoint("RIGHT", row.gone, "LEFT", -8, 0)
    row.each:SetText("each")
    row.name = Text(row)
    row.name:SetPoint("LEFT", 34, 0)
    row.name:SetPoint("RIGHT", row.amount, "LEFT", -12, 0)
  end, function(row, line)
    local shows, amount = goal.id .. ":" .. line, line == "gold" and goal.gold or goal.items[line]
    if row.shows ~= shows then row.amount:ClearFocus() end
    row.shows = shows
    row.icon:SetTexture(ns.LineIcon(line))
    row.name:SetText(ns.LineName(line))
    Look.Refill(row.amount, amount > 0 and tostring(amount) or "")
    row.each:SetShown(ns.IsEach(goal, line))
    row.amount:SetPoint("RIGHT", row.gone, "LEFT", goal.gold and -44 or -8, 0)
    if jump == line then
      jump = nil
      row.amount:SetFocus()
    end
  end)
  scroll:SetPoint("TOPLEFT", 0, -42)
  scroll:SetPoint("BOTTOMRIGHT", -26, 8)
  Droppable(area)
  Droppable(add)

  function view.Link(link)
    if not view:IsVisible() then return end
    Put(ns.ItemID(link))
    -- a shift-click in your bags opens that as well
    C_Timer.After(0, function() if StackSplitFrame and StackSplitFrame:IsShown() then StackSplitFrame:Hide() end end)
  end
  function view.Fill(now)
    local isNew = goal ~= now
    goal = now
    title:SetWidth(RIGHT - (goal.draft and 96 or 184))
    Look.Refill(title, goal.name or "")
    if isNew then
      unknown:SetText("")
      if goal.name == "" then title:SetFocus() end
    end
    Show(ns.Lines(goal))
  end
  return view
end

function ns.BuildGoals(page)
  local picked, editing, sure -- picked = the ID of a goal, 0 = what's in none. sure = you pressed Delete once
  local FillHow = BuildHow(page)
  Look.Divider(page, HOW)
  Look.Divider(page, HOW + GAP + LEFT)
  local function Goal() return (ns.FindGoal(picked)) end
  local function Pick(id, edit)
    page.Leave()
    picked, editing, sure = id, edit, nil
    ns.Refresh()
  end

  local title = Text(page, "big")
  title:SetPoint("TOPLEFT", HOW + GAP, -3)
  title:SetText("Goals")
  local new = Button(page, "New goal", 90, function()
    page.Leave()
    Pick(ns.NewGoal().id, true)
  end)
  new:SetPoint("TOPLEFT", HOW + GAP + LEFT - 90, 0)
  Hint(new, "Collect gold or items for something.")
  local scroll, ShowCards = Look.Rows(page, LEFT - 26, CARD + ROOM, function(row)
    MakeCard(row)
    row:SetScript("OnClick", function() Pick(row.item.id) end)
    Hint(row, function()
      return IsPrivate(row.item) and "Not in the guild info yet, so only you see it. It's gone after a /reload."
    end)
  end, function(row, goal) FillCard(row, goal, goal.id == picked) end)
  scroll:SetPoint("TOPLEFT", HOW + GAP, -34)
  scroll:SetPoint("BOTTOM", 0, 8)
  scroll:SetWidth(LEFT - 26)

  local side = CreateFrame("Frame", nil, page)
  side:SetPoint("TOPLEFT", Look.INNER - RIGHT, 0)
  side:SetPoint("BOTTOMRIGHT")
  local edit = Button(side, "Edit", 80, function() Pick(picked, not editing) end)
  edit:SetPoint("TOPRIGHT")
  Hint(edit, function() return editing and "Back to the donations." or "Change the title, gold or items." end)
  local delete = Button(side, "", 90, function()
    local goal = Goal()
    if #ns.Lines(goal) > 0 and sure ~= picked then
      sure = picked
      C_Timer.After(6, function()
        sure = nil
        ns.Refresh()
      end)
      ns.Refresh()
      return
    end
    page.Leave()
    sure = nil
    ns.DeleteGoal(goal)
  end)
  Hint(delete, function()
    return sure == picked and "Press again to delete it." or "Remove this goal. What people gave stays saved."
  end)
  local donations, editor = BuildDonations(side, edit), BuildEditor(side)
  local says = Text(page)
  says:SetPoint("LEFT", page, "BOTTOMLEFT", Look.INNER - RIGHT, -Look.BELOW / 2)
  says:SetPoint("RIGHT", page, "BOTTOMRIGHT", 0, -Look.BELOW / 2)

  local gone = Text(page, "off")
  gone:SetPoint("LEFT", page, "BOTTOMLEFT", HOW + GAP, -Look.BELOW / 2)
  local undo = Button(page, "Undo", 64, function()
    local goals = ns.LastDeleted()
    ns.BringBack(goals)
    Pick(goals[1].id)
  end)
  undo:SetPoint("RIGHT", page, "BOTTOMLEFT", HOW + GAP + LEFT, -Look.BELOW / 2)
  gone:SetPoint("RIGHT", undo, "LEFT", -8, 0)
  local function ShowGone()
    local goals = ns.CanEdit() and ns.LastDeleted() or {}
    gone:SetText(#goals == 1 and ns.GoalName(goals[1]) .. " is deleted." or #goals .. " goals are deleted.")
    gone:SetShown(#goals > 0)
    undo:SetShown(#goals > 0)
  end

  page.TakeName = donations.TakeName
  function page.Link(link)
    donations.Link(link)
    editor.Link(link)
  end
  function page.Leave()
    donations.Settle()
    editor.Settle()
    editing = nil
  end
  return function()
    local can, cards, goal = ns.CanEdit(), Cards(picked), nil
    for _, card in ipairs(cards) do if card.id == picked then goal = card end end
    if not goal then
      goal = cards[1]
      picked, editing = goal and goal.id, nil
    end
    FillHow()
    ShowCards(cards)
    ShowGone()
    new:SetShown(can)
    side:SetShown(goal ~= nil)
    says:SetText("")
    if not goal then return end

    if goal.draft then editing = true end
    local isGoal = not goal.unplaced
    local building = can and isGoal and editing == true
    donations:SetShown(not building)
    editor:SetShown(building)
    edit:SetShown(can and isGoal and not goal.draft)
    edit:SetText(building and "Done" or "Edit")
    delete:SetShown(building)
    if not building then donations.Fill(isGoal and goal or nil) return end
    delete:ClearAllPoints()
    delete:SetPoint("TOPRIGHT", goal.draft and 0 or -88, 0)
    delete:SetText(sure == picked and "Sure?" or "Delete goal")
    says:SetText(sure == picked and AfterDelete(goal) or ns.Missing(goal) or "")
    editor.Fill(goal)
  end
end
