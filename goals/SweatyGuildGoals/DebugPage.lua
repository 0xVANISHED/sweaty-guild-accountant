-- the Debug page: what works in your game, and old guild chat
local _, ns = ...

local Look = ns.Look
local Text, Enable, Hint, Colored = Look.Text, Look.Enable, Look.Hint, Look.Colored

local TESTS = {
  { "read", "Reading the guild info" },
  { "save", "Saving the guild info" },
  { "link", "Reading linked items" },
  { "typed", "Reading typed gold and items" },
  { "post", "Posting in guild chat" },
  { "log", "Reading the guild bank's log" },
}
local CHECKS = 300
local WHEN, NAME, GAVE = 94, 156, 160 -- columns of the chat

local function BuildChecks(page)
  local results = {}
  for i, test in ipairs(TESTS) do
    local title, result = Text(page, "big"), Text(page)
    title:SetPoint("TOPLEFT", 0, -48 * (i - 1))
    title:SetText(test[2])
    result:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
    result:SetWidth(CHECKS)
    results[test[1]] = result
  end
  return function()
    for name, result in pairs(results) do
      local test = ns.db.tests[name]
      result:SetText(test and Colored(test.ok and Look.GOOD or Look.BAD, date("%H:%M  ", test.t) .. test.says)
        or Colored(Look.GRAY, "Not seen yet"))
    end
  end
end

-- an addon can't read these lines, but you can: click one and type what it says
local list
local function BuildOldChat(page)
  local left, wide = CHECKS + Look.GAP, Look.INNER - CHECKS - Look.GAP - 26
  local picked, says = nil, "" -- picked = the line you clicked
  local title = Text(page, "big")
  title:SetPoint("TOPLEFT", left, 0)
  title:SetText("Old guild chat")

  local box = Look.Entry(page, GAVE - 8, function() says = "" end, "5g, or 20x runecloth")
  local function Pick(id, text)
    if picked ~= id then box:SetText("") end
    picked, says = id, text or ""
    ns.Refresh()
    if picked then box:SetFocus() else box:ClearFocus() end
  end
  local function Add()
    if ns.Trim(box:GetText()) == "" then box:SetFocus() return end
    for _, line in ipairs(ns.OldChat()) do
      if line.id == picked then
        local wrong = ns.AddOldGift(line, box:GetText())
        Pick(wrong and picked, wrong and Colored(Look.BAD, wrong) or "Added. Undo is in the settings.")
        return
      end
    end
  end
  box:SetScript("OnEnterPressed", Add)
  local foot, add = Look.Foot(page, left, "Add", Add)
  Hint(add, "Adds what you typed as their donation.")

  local scroll, Show = Look.Rows(page, wide, Look.ROW, function(row)
    row.when, row.name, row.words, row.gave = Text(row, "off"), Text(row), Text(row), Text(row)
    row.when:SetPoint("LEFT")
    row.when:SetWidth(WHEN - 6)
    row.name:SetPoint("LEFT", WHEN, 0)
    row.name:SetWidth(NAME - 8)
    row.words:SetPoint("LEFT", WHEN + NAME, 0)
    row.gave:SetPoint("RIGHT", -4, 0)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row:SetScript("OnClick", function() if ns.CanEdit() then Pick(row.item.id) end end)
    Hint(row, function() return row.item.words end)
  end, function(row, line)
    local isPicked, gave = line.id == picked, {}
    for i, gift in ipairs(line.gifts) do gave[i] = ns.What(gift) end
    row.when:SetText(date("%b %d, %H:%M", line.t))
    row.name:SetText(line.name)
    row.words:SetText(line.words)
    row.words:SetWidth(wide - WHEN - NAME - ((isPicked or #gave > 0) and GAVE or 4))
    row.gave:SetText(isPicked and "" or Colored(Look.GOOD, table.concat(gave, ", ")))
    if isPicked then
      box:SetParent(row)
      box:SetPoint("RIGHT", row, -2, 0)
    end
  end)
  list = scroll
  scroll:SetPoint("TOPLEFT", left, -24)
  scroll:SetPoint("BOTTOMRIGHT", -26, 8)

  function page.Leave()
    picked, says = nil, ""
    box:ClearFocus()
  end
  function page.Link(link) if picked then Look.AddLink(box, link) end end
  return function(opened)
    if opened then ns.AskOldChat() end
    local can = ns.CanEdit()
    Show(ns.OldChat())
    box:SetShown(can and picked ~= nil)
    add:SetShown(can)
    Enable(add, picked)
    foot:SetText(says ~= "" and says or can and "Click a line and type what they gave." or "")
  end
end

function ns.BuildDebug(page)
  local ShowChecks = BuildChecks(page)
  Look.Divider(page, CHECKS)
  local ShowChat = BuildOldChat(page)
  return function(opened)
    ShowChecks()
    ShowChat(opened)
  end
end

for _, event in ipairs({ "CLUB_MESSAGE_ADDED", "CLUB_MESSAGE_HISTORY_RECEIVED" }) do
  ns.On(event, function() if list and list:IsVisible() then ns.RefreshSoon() end end)
end
