local out = print
local W, ns

local function Files()
  local files = {}
  for line in io.lines(ADDON_DIR .. "/SweatyGuildGoals.toc") do files[#files + 1] = line:match("^%w+%.lua") end
  return files
end

local function Login()
  W.events, W.timers, W.frames = {}, {}, {}
  SweatyGuildGoalsFrame = nil
  W.LoadCommunities()
  ns = {}
  for _, file in ipairs(Files()) do
    local f = assert(io.open(ADDON_DIR .. "/" .. file))
    local code = f:read("*a") f:close()
    if W.release then code = code:gsub("%-%-@debug@.-%-%-@end%-debug@", "") end
    assert(loadstring(code, "@" .. file))("SweatyGuildGoals", ns)
  end
  W.Fire("ADDON_LOADED", "SweatyGuildGoals")
  W.Fire("PLAYER_LOGIN")
  W.Advance(1)
end
local function Reset(change)
  W = dofile(TEST_DIR .. "/mock_wow.lua")
  W.items = { [2589] = "Linen Cloth", [2592] = "Wool Cloth", [4306] = "Silk Cloth", [4338] = "Mageweave Cloth",
    [14047] = "Runecloth", [14530] = "Heavy Runecloth Bandage", [2840] = "Copper Bar", [3577] = "Gold Bar",
    [13510] = "Flask of the Titans", [13454] = "Greater Arcane Elixir", [15417] = "Devilsaur Leather" }
  DaylightUI, SweatyGuildGoalsDB = nil, nil
  if change then change() end
  Login()
end

local function On(text)
  for i = #W.frames, 1, -1 do
    local f = W.frames[i]
    if f.scripts.OnClick and f.template and f:IsVisible() and f:GetText():find(text, 1, true) == 1 then return f end
  end
  error("no button " .. text)
end
local function Boxes()
  local boxes = {}
  for _, f in ipairs(W.frames) do if f.template == "InputBoxTemplate" and f:IsVisible() then boxes[#boxes + 1] = f end end
  return boxes
end
local function Sees(text)
  for _, t in ipairs(W.strings) do if t:IsVisible() and t.text:find(text, 1, true) then return true end end
  return false
end
-- the box with the guild info on our page
local function Info()
  for _, f in ipairs(W.frames) do if f.template == "InputScrollFrameTemplate" and f:IsVisible() then return f.EditBox end end
end
local function Open(page)
  ns.ShowPage(page or "goals")
  W.Advance(1)
end
-- press the button on the guild info page. then everything in the box is marked
local function Press()
  Open("info")
  On("Update guild info"):Click() W.Advance(1)
  assert(W.focus == Info() and W.focus.marked, "nothing to copy")
  return W.focus.text
end
-- and paste it in the game's window
local function Save() W.Paste(Press()) end

-- the lines with what a goal asks for, as "Gold: 5g of 100g, Runecloth: 1 of 3"
local function NeedRows()
  local rows = {}
  for _, f in ipairs(W.frames) do if type(f.item) == "table" and f.item.line and f:IsVisible() then rows[#rows + 1] = f end end
  return rows
end
local function Needs()
  local says = {}
  for i, row in ipairs(NeedRows()) do
    says[i] = row.name.text .. ": " .. (row.bar:IsVisible() and row.bar.text.text or row.always.text)
  end
  return table.concat(says, ", ")
end
local function Card(goal) for _, f in ipairs(W.frames) do if f.item == goal and f.bar and f:IsVisible() then return f end end end

local passed, failed = 0, 0
local function Is(got, want, what)
  if got ~= want then error(("%s: got %s, want %s"):format(what or "?", tostring(got), tostring(want)), 2) end
end
local function Test(name, fn)
  local ok, err = pcall(fn)
  if ok then passed = passed + 1 else failed = failed + 1 out("FAILED " .. name .. "\n  " .. tostring(err)) end
end

local DEC25, DEC29 = 358, 362
local NOTE = "(save this line for Sweaty Guild Goals addon)"
local HEAD = "=== GUILD GOALS ===\n"
local GOLD, RUNE, FLASK = "gold", 14047, 13510
-- a guild info with two goals: 100g, and 10 items
local LINES = HEAD .. "New bank tab - 100g\nRaid supplies - 10 items\n"
local TWO = "SGG1B-vGkDqL.IqLlgLJn-GT7nGX-gCXDXLTDTFTpDE3-Be"
local RAID = { [5634] = 10, [9206] = 20, [12404] = 40, [13444] = 40, [13446] = 40, [13452] = 20, [13454] = 20,
  [13457] = 20, [13510] = 5, [14530] = 100 }

-- a goal that's up. what = gold, and { [itemID] = amount }
local function Goal(name, gold, items)
  local goal = ns.NewGoal()
  goal.name, goal.gold = name, gold
  for id, n in pairs(items or {}) do ns.AddItem(goal, id, n) end
  ns.Changed()
  return goal
end

Test("the code is the same as the reference coder's", function()
  Reset()
  local cloth = { [2589] = 100, [2592] = 100, [4306] = 100, [4338] = 100, [14047] = 100 }
  local records = { ns.Record({ gold = 100, day = DEC25, items = cloth }), ns.Record({ gold = 20, day = DEC25, items = {} }),
    ns.Record({ day = DEC25, items = { [15417] = 20, [15420] = 20 } }) }
  Is(table.concat(records), "GkDmL7hFeFejrDe-Be5+Se.GUmL.ImLzjeTFT.")
  local code = ns.Encode(records, 7)
  Is(code, "SGG1HJfGkDmL7hFeFejrDe-Be5+Se.GUmL.ImLzjeTFT")
  local goals, version = ns.Decode(code)
  Is(version, 7) Is(#goals, 3) Is(goals[1].gold, 100) Is(goals[1].items[14047], 100) Is(goals[2].gold, 20)
  Is(goals[3].items[15420], 20) Is(goals[3].gold, nil)
end)

Test("random goals come back the same, with any amount", function()
  Reset()
  math.randomseed(4)
  for _ = 1, 300 do
    local records = {}
    for g = 1, math.random(1, 4) do
      local goal = { items = {}, day = math.random(0, 4000), gold = math.random(2) == 1 and math.random(1, 99999) or nil }
      for _ = 1, math.random(0, 30) do goal.items[math.random(16, 250000)] = math.random(0, math.random(1, 99999)) end
      records[g] = ns.Record(goal)
      local back = ns.Decode(ns.Encode({ records[g] }, 1))[1]
      Is(back.gold, goal.gold)
      for id, n in pairs(goal.items) do Is(back.items[id], n) end
    end
    local back = assert(ns.Decode(ns.Encode(records, math.random(0, 63))))
    Is(#back, #records)
    for i, goal in ipairs(back) do Is(ns.Record(goal), records[i]) end
  end
end)

Test("a damaged code, or one from a newer version, isn't used", function()
  Reset()
  Is(select(2, ns.Decode(TWO:sub(1, -5))), "damaged")
  Is(select(2, ns.Decode("SGG1")), "damaged")
  Is(select(2, ns.Decode(ns.Encode({ "Zabc" }, 1))), "newer")
end)

Test("our section goes below the guild's own text, which stays as it is", function()
  Reset(function() W.info = "  Welcome!\n\nRaids on Sunday. :)\n" end)
  Goal("New bank tab", 100)
  local goal = Goal("Raid supplies", nil, RAID) goal.order = nil
  ns.NewGoal().name = "Not ready"
  Is(ns.WholeInfo():match("^(.*SGG1B)"), "  Welcome!\n\nRaids on Sunday. :)\n\n" .. HEAD
    .. "New bank tab - 100g\nRaid supplies - [Greater Arcane Elixir][Flask of the Titans] (+8)\n\n" .. NOTE .. "\nSGG1B")
  Is(ns.Unsent(), 2)
  Save()
  Is(ns.Unsent(), 0) Is(ns.InfoState(), "ok") Is(ns.db.tests.save.ok, true)
  Is(ns.Guild().before.text, "  Welcome!\n\nRaids on Sunday. :)\n")
  -- once more, after someone wrote something below it
  W.info = W.info .. "\n\nNo ninjas!"
  goal.items[2840], goal.gold = 23, 5
  W.Fire("GUILD_ROSTER_UPDATE") C_GuildInfo.GuildRoster() W.Advance(1)
  Save()
  assert(W.info:find("^  Welcome!\n\nRaids on Sunday. :%)\n\n=== GUILD GOALS ===\n"), W.info)
  assert(W.info:find("Raid supplies %- 5g %+ %[.-%]%[.-%] %(%+9%)\n\n%(save this line for Sweaty Guild Goals addon%)\nSGG1C[^\n]+\n\nNo ninjas!$"), W.info)
  Is(select(2, W.info:gsub("SGG1", "")), 1)
end)

Test("the guild info is never saved when it hasn't loaded, or when it doesn't fit", function()
  Reset(function() W.info = "" end)
  Goal("New bank tab", 100)
  assert(ns.Problem():find("hasn't loaded"))
  Is(ns.WholeInfo(), nil)
  Reset(function() W.info = ("x"):rep(470) end)
  Goal("New bank tab", 100)
  assert(ns.Problem():find("letters too many"))
  Open("info") Is(On("Update guild info").enabled, false)
end)

Test("the lines get shorter when there's little room, but the titles stay", function()
  local seen = {}
  for room = 498, 60, -1 do
    Reset(function() W.info = ("x"):rep(499 - room) end)
    Goal("Bank tab", 100) Goal("Raid", nil, { [RUNE] = 60, [FLASK] = 5, [2589] = 20 }).order = { FLASK, RUNE, 2589 }
    if ns.Problem() then break end
    local text = ns.WholeInfo()
    local lines = text:match("x\n\n(.*)\nSGG1") assert(#text <= 499, #text)
    if seen[#seen] ~= lines then seen[#seen + 1] = lines end
    ns.Guild().goals = {} W.info = text C_GuildInfo.GuildRoster() W.Advance(1)
    Is(ns.Guild().goals[1].name, "Bank tab") Is(ns.Guild().goals[2].name, "Raid")
  end
  local SHORT, full = "GUILD GOALS\n", "Bank tab - 100g\nRaid - [Flask of the Titans][Runecloth] (+1)"
  Is(table.concat(seen, "\n"), table.concat({ HEAD .. full .. "\n\n" .. NOTE, HEAD .. full, SHORT .. full,
    SHORT .. "Bank tab - 100g\nRaid - [Flask of the Titans] (+2)", SHORT .. "Bank tab - 100g\nRaid - 3 items",
    SHORT .. "Bank tab - 100g\nRaid", SHORT .. "Bank tab\nRaid" }, "\n"))
end)

Test("a guildmate's addon has the titles from the lines, also when somebody changed them by hand", function()
  Reset()
  Goal("Phase 1 - Onyxia's head", 100)
  Goal("Straße & Öl", nil, { [RUNE] = 60, [FLASK] = 5, [2589] = 20 }).order = { FLASK, RUNE, 2589 }
  Goal("20g drive - 5 items", 20, { [RUNE] = 5 })
  local text = ns.WholeInfo()
  local ONE, TWO, THREE = "Phase 1 - Onyxia's head - 100g\n", "Straße & Öl - [Flask of the Titans][Runecloth] (+1)\n",
    "20g drive - 5 items - 20g + [Runecloth]\n"
  assert(text:find("Sunday.\n\n" .. HEAD .. ONE .. TWO .. THREE .. "\n" .. NOTE .. "\nSGG1", 1, true), text)
  local function Reads(from, to, ...)
    local at, stop = text:find(from, 1, true)
    Reset(function() W.info = text:sub(1, at - 1) .. to .. text:sub(stop + 1) end)
    Is(ns.InfoState(), "ok") Is(#ns.Guild().goals, 3)
    for i, name in ipairs({ ... }) do Is(ns.GoalName(ns.Guild().goals[i]), name, to) end
  end
  local a, b, c = "Phase 1 - Onyxia's head", "Straße & Öl", "20g drive - 5 items"
  Reads(ONE, ONE, a, b, c)
  Reads("Phase 1 - Onyxia's head", "Ony", "Ony", b, c)
  Reads(ONE, "", "Guild goal", b, c)
  Reads(TWO, "", a, "Guild goal", c)
  Reads(ONE .. TWO, TWO .. ONE, a, b, c)
  Reads("100g", "100g (almost there!)", a, b, c)
  Reads("100g", "150g", a, b, c)
  Reads("[Flask of the Titans][Runecloth]", "[Fläschchen - 5g][Runenstoff]", a, b, c)
  Reads(TWO, TWO .. "\nthank you all!\n", a, b, c)
  Reads(HEAD, "", a, b, c)
  Reads(ONE .. TWO .. THREE, "", "Guild goal", "Guild goal", "Guild goal")
  Reads("\nSGG1", "\n\nSGG1", a, b, c)
  Reads(NOTE .. "\n", "", a, b, c)
  Reads(ONE .. TWO .. THREE, ONE .. TWO, a, b, "Guild goal")
  Reads(TWO .. THREE, "", a, "Guild goal", "Guild goal")
  -- only the note is left above the code
  Reads(HEAD .. ONE .. TWO .. THREE .. "\n", "", "Guild goal", "Guild goal", "Guild goal")
  Is(ns.NewInfo(), "Welcome!\nRaids on Sunday.") Is(select(2, ns.WholeInfo():gsub("save this line", "")), 1)
end)

Test("you still know a title when somebody took its line out", function()
  Reset() local goal = Goal("New bank tab", 100) Save() Is(ns.Unsent(), 0)
  W.info = W.info:gsub("New bank tab %- 100g\n", "") C_GuildInfo.GuildRoster() W.Advance(1)
  Is(goal.name, "New bank tab") Is(#ns.Guild().goals, 1) Is(ns.Unsent(), 0) Is(goal.over, nil)
  goal.name = "Bank tab 7" Is(ns.Unsent(), 1) Save() Is(ns.Unsent(), 0)
  assert(W.info:find(HEAD .. "Bank tab 7 - 100g\n\n" .. NOTE .. "\nSGG1", 1, true), W.info)
end)

Test("the empty line above the heading stays one, and nobody has to update because of it", function()
  Reset() local goal = Goal("New bank tab", 100)
  for gold = 1, 3 do
    goal.gold = gold Save() Is(ns.IsBehind(), false)
    assert(W.info:find("Sunday.\n\n" .. HEAD .. "New bank tab - " .. gold .. "g\n\n" .. NOTE .. "\nSGG1", 1, true), W.info)
  end
  W.info = W.info:gsub("\n\n", "\n") C_GuildInfo.GuildRoster() W.Advance(1) Is(ns.IsBehind(), false)
end)

Test("our section is replaced, and what the guild wrote itself never is", function()
  for _, own in ipairs({ "Hi", "GUILD GOALS\nBe nice - 20g", "GUILD GOALS!\nHave fun\n\nBye", HEAD .. "Have fun" }) do
    for _, head in ipairs({ "\nGUILD GOALS\n", "\n\nGUILD GOALS\n", "\n\n" .. HEAD }) do
      Reset(function() W.info = own .. head .. "New bank tab - 100g\nRaid supplies - 10 items\n" .. TWO .. "\n\nNo ninjas!" end)
      Is(ns.Guild().goals[1].name, "New bank tab") ns.Guild().goals[1].gold = 200
      local before, _, after = ns.NewInfo()
      Is(before, own) Is(after, "No ninjas!") Is(select(2, ns.WholeInfo():gsub("SGG1", "")), 1)
    end
  end
end)

Test("a guildmate's addon reads the goals, and loses the ones that are taken out", function()
  Reset(function() W.canEdit = false
    W.info = "Hi\n\n" .. LINES .. TWO end)
  local goals = ns.Guild().goals
  Is(#goals, 2) Is(goals[2].name, "Raid supplies") Is(goals[2].items[14530], 100) Is(ns.Unsent(), 0)
  local id = goals[2].id
  W.info = "Hi\n\n" .. HEAD .. "Raid stuff - [Runecloth] (+9)\n" .. ns.Encode({ ns.Record(goals[2]) }, 2)
  C_GuildInfo.GuildRoster() W.Advance(1)
  Is(#goals, 2) Is(ns.FindGoal(id).name, "Raid stuff") Is(goals[1].over ~= nil, true) Is(ns.Unsent(), 0)
  W.info = "Hi"
  C_GuildInfo.GuildRoster() W.Advance(1)
  Is(ns.FindGoal(id).over ~= nil, true)
end)

Test("a code broken over two lines still reads", function()
  Reset(function() W.info = "Hi\n" .. HEAD .. TWO:sub(1, 30) .. "\n" .. TWO:sub(31) .. "\nBye" end)
  Is(#ns.Guild().goals, 2)
  local before, _, after = ns.NewInfo()
  Is(before, "Hi") Is(after, "Bye")
end)

Test("your own changes stay when the guild info changes", function()
  Reset()
  local mine, draft = Goal("Mine", nil, { [2840] = 20 }), ns.NewGoal()
  draft.name = "Raid supplies"
  W.info = "Hi\n" .. TWO
  C_GuildInfo.GuildRoster() W.Advance(1)
  Is(#ns.Guild().goals, 4) Is(ns.Unsent(), 1) Is(mine.over, nil) Is(draft.over, nil) Is(draft.live, nil)
  ns.Guild().goals[3].gold = 200 -- the bank tab
  Is(ns.Unsent(), 2)
  W.info = W.info .. " " W.Fire("GUILD_ROSTER_UPDATE") C_GuildInfo.GuildRoster() W.Advance(1)
  Is(ns.Guild().goals[3].gold, 200)
end)

Test("the button shows the new text to copy, and sees when you pasted it", function()
  Reset() Goal("New bank tab", 100) Open()
  Is(pcall(On, "Update guild info"), false, "it's on the other page")
  Open("info") Is(W.focus, nil, "looking at the page doesn't take your keys") Is(Sees("Please update the guild info"), true)
  On("Update guild info"):Click()
  assert(W.focus.text:find("Sunday.\n\n" .. HEAD, 1, true), W.focus.text) Is(W.focus.marked, true)
  Is(Sees("Press Ctrl+C. Then"), true) Is(W.info, "Welcome!\nRaids on Sunday.")
  W.Advance(30) Is(ns.Unsent(), 1) Is(CommunitiesGuildTextEditFrame.shown, false)
  Save()
  Is(ns.Unsent(), 0) Is(ns.db.tests.save.ok, true) Is(Sees("The guild info is up to date"), true)
  Is(On("Update guild info").enabled, false) Is(Sees("Press Ctrl+C"), false)
  Is(ns.Guild().before.text, "Welcome!\nRaids on Sunday.")
  -- the game's window is only ever used by you
  Is(W.refused, nil) Is(next(CommunitiesGuildTextEditFrame.scripts), nil)
end)

Test("it says so when you pasted something else, and your old text is still there", function()
  Reset() Goal("New bank tab", 100) Open("info")
  W.Paste(W.info .. Press())
  Is(Sees("isn't just what you copied"), true) Is(ns.Guild().before.text, "Welcome!\nRaids on Sunday.")
  W.Paste(ns.Guild().before.text) Is(Sees("isn't just what you copied"), false) Is(W.info, "Welcome!\nRaids on Sunday.")
  ns.BringBack(ns.LastDeleted()) W.Paste(Press():sub(1, -4))
  Is(ns.InfoState(), "damaged") Is(Sees("Please update the guild info"), true) Is(ns.Unsent(), 1)
  Is(ns.Guild().before.text, "Welcome!\nRaids on Sunday.") Save() Is(ns.InfoState(), "ok")
  -- somebody else changed it before you got to it
  Goal("Raid feast", 20) Open("info") W.info = "Hi\n" .. TWO C_GuildInfo.GuildRoster() W.Advance(1)
  Is(Sees("isn't just what you copied"), false) Is(ns.Unsent(), 1) assert(Press():find("^Hi\n\n=== GUILD"))
  Save() Is(ns.Unsent(), 0) Is(ns.db.tests.save.ok, true)
end)

Test("Ctrl+C always has the text", function()
  Reset() Goal("New bank tab", 100) Open("info") On("Update guild info"):Click()
  local box = W.focus box:ClearFocus() W.Advance(1) Is(W.focus, nil) Is(Sees("Please update the guild info"), true)
  for _, there in ipairs({ box, box.around }) do
    box:ClearFocus() box.marked = false there.scripts.OnMouseUp(there)
    Is(W.focus, box) Is(box.marked, true) Is(Sees("Press Ctrl+C. Then"), true)
  end
  -- a click next to the box takes the keyboard, but not in our window
  W.over = SweatyGuildGoalsFrame Is(box:HasStickyFocus(), true) W.over = nil Is(box:HasStickyFocus(), false)
  -- and a key you press by accident doesn't get into the text
  local text = box.text box.marked = false box:Type("w") Is(box.text, text) Is(box.marked, true)
  On("Goals"):Click() W.Advance(1) Is(W.focus, nil)
end)

Test("it stops asking after a while", function()
  Reset() Goal("New bank tab", 100) Open("info") W.Advance(700)
  local asked, Real = 0, C_GuildInfo.GuildRoster
  C_GuildInfo.GuildRoster = function() asked = asked + 1 Real() end
  W.Advance(60) Is(asked, 0) Save() ns.ShowPage("info") W.Advance(1) Is(ns.Unsent(), 0)
end)

Test("in a fight it neither reads nor saves the guild info", function()
  for _, where in ipairs({ "fight", "boss" }) do
    Reset() Goal("New bank tab", 100) Open()
    W[where] = true
    for _ = 1, 5 do W.Fire("GUILD_ROSTER_UPDATE") end
    Is(ns.InfoState(), "none") assert(ns.WholeInfo():find("Sunday", 1, true))
    assert(Press():find("Sunday", 1, true))
    Is(W.refused, nil)
    W[where] = nil W.info = "Hi\n" .. TWO C_GuildInfo.GuildRoster() W.Fire("PLAYER_REGEN_ENABLED") W.Advance(1)
    Is(ns.InfoState(), "ok") Is(#ns.Guild().goals, 3)
  end
end)

Test("the debug log has what you pressed and what the game said, and isn't in a release", function()
  local function Logged(text)
    for _, line in ipairs(ns.db.debug) do if line.text:find(text, 1, true) then return line end end
  end
  Reset() Goal("New bank tab", 100) Open() Save()
  W.Say("hello everyone") W.Say("!donate 5g")
  for _, text in ipairs({ "0.3.7, game 1.60.1 71619", "page: goals", "press: Update guild info", "guild info: none",
    "to copy, ", "GUILD_ROSTER_UPDATE", "guild info: ok, version 1, 1 goals", "test save: true", "words: 5g" }) do
    assert(Logged(text), "not in the log: " .. text)
  end
  Is(Logged("hello"), nil, "guild chat is none of its business")
  W.Advance(3) W.file = 0 ns.Log("something") W.Advance(3)
  Is(W.file > 49152, true, "enough for the game to write its file") W.file = 0
  for _ = 1, 5 do W.Fire("GUILD_ROSTER_UPDATE", false) end W.Advance(20) Is(W.file < 1000, true, "not for every event")
  for i = 1, 3 do ns.Log("same %d", 1) end Is(Logged("same").again, 2)
  for i = 1, 1200 do ns.Log("line " .. i) end Is(#ns.db.debug, 1000) Login() assert(Logged("line 1200"))
  W.release = true Login() Is(ns.db.debug, nil) Open() W.Say("!donate 1g") Is(ns.db.debug, nil)
end)

local function Last() local gifts = ns.Guild().gifts return gifts[#gifts], #gifts end
local function Gave(text, item, qty, goal, copper)
  W.Say("!donate " .. text)
  local gift = Last()
  Is(gift.item, item, text .. ", item") Is(gift.qty, qty, text .. ", qty")
  Is(gift.copper, copper, text .. ", copper") Is(gift.goal, goal and goal.id, text .. ", goal")
end

-- what a line in guild chat is read as: "who: 20 14047, 5g"
local function Heard(line, sender)
  local from = #ns.Guild().gifts
  W.Say(line, sender)
  local list, who = {}, nil
  for i = from + 1, #ns.Guild().gifts do
    local g = ns.Guild().gifts[i]
    who = g.who
    list[#list + 1] = g.copper and ns.Money(g.copper) or g.qty .. " " .. tostring(g.item)
  end
  return (who or "nobody") .. ": " .. table.concat(list, ", ")
end

Test("!donate lines, linked and typed", function()
  Reset(function() W.bags = { [1] = 2840, [3] = 3577 } end)
  W.Fire("BAG_UPDATE_DELAYED")
  local tab = Goal("New bank tab", 100, { [2589] = 100, [2592] = 100, [4306] = 100, [4338] = 100, [14047] = 100 })
  local feast = Goal("Raid feast", 100)
  local raid = Goal("Flask night", nil, { [13510] = 5, [14530] = 20 })
  Gave("20x" .. W.Link(14047), 14047, 20, tab)
  Gave("20x " .. W.Link(14047), 14047, 20, tab)
  Gave("20 " .. W.Link(14047), 14047, 20, tab)
  Gave(W.Link(14047) .. " x40", 14047, 40, tab)
  Gave(W.Link(14047), 14047, 1, tab)
  Gave("|cffffffff|Hitem:14047::::::::60:::::|h[Runecloth]|h|r 5 for the feast", 14047, 5, feast)
  Gave("50x[Runecloth]", 14047, 50, tab)
  Gave("50xrunecloth", 14047, 50, tab)
  Gave("50 rune cloth!", 14047, 50, tab)
  Gave("runecloth", 14047, 1, tab)
  Gave("1,000 linen", 2589, 1000, tab)
  Gave("heavy runecloth bandages 20x", 14530, 20, raid)
  Gave("3 flasks of the titans", 13510, 3, raid)
  Gave("3x flask of the titans", 13510, 3, raid)
  Is(ns.db.names.woolcloth, 2592) ns.db.names.woolcloth = nil ns.DeleteGoal(tab)
  Gave("7 wool cloth", 2592, 7, nil) -- only the game knows it
  Gave("wool cloth", 2592, 1, nil)
  ns.BringBack({ tab })
  Gave("5g", nil, nil, nil, 50000) -- two goals want gold
  Gave("5g bank tab", nil, nil, tab, 50000)
  Gave("2g 50s for the feast", nil, nil, feast, 25000)
  Gave("2g50s feast", nil, nil, feast, 25000)
  Gave("1.5 gold tab", nil, nil, tab, 15000)
  Gave("20 gold bars", 3577, 20, nil)
  Gave("4 copper bar", 2840, 4, nil)
  Gave("my old boots", nil, 1, nil)
  Is(Last().words, "my old boots") Is(Last().who, "Mirelle Dawn")
  local n = select(2, Last())
  W.Say("he !donate 20 runecloth") W.Say("!donates 5g") W.Say("!donation 5g") W.Say("donate 20 runecloth")
  W.Say("!gave 5g") W.Say("!donate") W.Say("!donate  ") W.Say("!donated")
  W.secret = "!donate 5g" W.Say(W.secret)
  Is(select(2, Last()), n)
  W.secret = nil W.Say("  !DONATE 5g", "Brunda Oak-Forever")
  Is(Last().who, "Brunda Oak")
  Is(ns.db.tests.link.ok, true) Is(ns.db.tests.typed.ok, true) Is(ns.db.tests.typed.says, "Works.")
  -- 0.13 kept who gave what in there
end)

Test("many things in one !donate", function()
  Reset()
  local linen, rune = W.Link(2589), W.Link(14047)
  local raid, tab = Goal("Raid", nil, { [14047] = 200 }), Goal("Bank tab", 100)
  Is(Heard("!donate 20x" .. rune .. " 5g"), "Mirelle Dawn: 20 14047, 5g")
  Is(ns.Given(raid, 14047), 20) Is(ns.Given(tab, "gold"), 50000)
  Is(Heard("!donate 5g 20x" .. rune), "Mirelle Dawn: 20 14047, 5g")
  Is(Heard("!donate " .. linen .. " 20x" .. rune), "Mirelle Dawn: 1 2589, 20 14047")
  Is(Heard("!donate 20x" .. linen .. rune .. " 3x[Flask of the Titans]"), "Mirelle Dawn: 20 2589, 1 14047, 3 13510")
  Is(Heard("!donate 20 " .. linen .. ", 40 " .. rune), "Mirelle Dawn: 20 2589, 40 14047")
  Is(Heard("!donate " .. linen .. " 20 " .. rune .. " 40"), "Mirelle Dawn: 20 2589, 40 14047", "number after each")
  Is(Heard("!donate 20x runecloth 5x heavy runecloth bandage 2g 50s"), "Mirelle Dawn: 20 14047, 5 14530, 2g 50s")
  Is(Heard("!donate 20xrunecloth 5 linen cloth and 3g"), "Mirelle Dawn: 20 14047, 5 2589, 3g")
  Is(Heard("!donate 2g 3g 50 silver"), "Mirelle Dawn: 5g 50s")
end)

Test("money in any combination", function()
  Reset()
  local tab, rune = Goal("Bank tab", 100), W.Link(14047)
  for text, copper in pairs({ ["1g"] = 10000, ["1g2s"] = 10200, ["1g20c"] = 10020, ["2g2s1c"] = 20201, ["2g1s0c"] = 20100,
    ["5s"] = 500, ["7c"] = 7, ["3s4c"] = 304, ["12g34s56c"] = 123456, ["1G2S3C"] = 10203, ["1g 2s 3c"] = 10203,
    ["1g2s 3c"] = 10203, ["1 g 2 s"] = 10200, ["1gold20silver"] = 12000, ["0g5s"] = 500, ["02g1s"] = 20100, ["02g01s00c"] = 20100, ["007g"] = 70000,
    [".5g"] = 5000, ["0.5g"] = 5000, ["1.5g"] = 15000, ["01.50g"] = 15000, ["1.25g"] = 12500, ["1g.5s"] = 10050, [".29g"] = 2900,
    ["1.5g 2s"] = 15200, ["20.5c"] = 20, ["20.9c"] = 20, ["1g20.5c"] = 10020, ["1.5 copper"] = 1, ["1.00019g"] = 10001,
    ["1.555s"] = 155, ["2.5c1g"] = 10002, ["1.5g20s0c"] = 17000, ["1.5g1.5s"] = 15150, [".5g.5s"] = 5050, ["1.5 gold"] = 15000, [".5 gold"] = 5000, ["20c1g"] = 10020, ["1c2s2g"] = 20201, ["100g99s99c"] = 1009999 }) do
    for _, line in ipairs({ "!donate ", "!donated Brunda Oak " }) do
      local n = #ns.Guild().gifts
      W.Say(line .. text) Is(#ns.Guild().gifts, n + 1, line .. text) Is(Last().copper, copper, line .. text)
      Is(Last().goal, tab.id) Is(Last().who, line == "!donate " and "Mirelle Dawn" or "Brunda Oak")
    end
  end
  -- each of them alone, two or all three, in any order, together or apart
  local worth = { g = 10000, s = 100, c = 1 }
  local function Try(text, copper, left)
    for _, gap in ipairs(text ~= "" and { "", " " } or {}) do
      Is(Heard("!donate " .. text:gsub("%a", "%1" .. gap)), "Mirelle Dawn: " .. ns.Money(copper), text)
    end
    for coin in left:gmatch("%a") do
      for _, n in ipairs({ 2, 20 }) do Try(text .. n .. coin, copper + n * worth[coin], (left:gsub(coin, ""))) end
    end
  end
  Try("", 0, "gsc")
  Is(Heard("!donate .5c"), "nobody: ") Is(Heard("!donate 0g"), "nobody: ") Is(Heard("!donate 0 gold"), "nobody: ")
  Is(Heard("!donate .5c " .. rune), "Mirelle Dawn: 1 14047") Is(ns.AddGift(tab, "brunda", "0g"), false)
  for n = 1, 999 do -- and never one less because of how computers count
    W.Say(("!donate %d.%02dg"):format(n / 100, n % 100)) Is(Last().copper, n * 100)
    W.Say(("!donate %d.%02ds"):format(n / 100, n % 100)) Is(Last().copper, n)
  end
  Is(Heard("!donate 02x" .. rune .. " .5g"), "Mirelle Dawn: 2 14047, 50s")
  Is(Heard("!donate 2g2s1c 20x" .. rune), "Mirelle Dawn: 20 14047, 2g 2s 1c")
  Is(Heard("!donate 20x" .. rune .. "1g20c"), "Mirelle Dawn: 20 14047, 1g 20c")
  Is(Heard("!donated brunda " .. rune .. " 2g1s0c"), "Brunda Oak: 1 14047, 2g 1s")
end)

Test("!donated is for somebody else", function()
  Reset()
  local raid = Goal("Raid", nil, { [14047] = 200 }) Goal("Bank tab", 100)
  local rune = W.Link(14047)
  Is(Heard("!donated Brunda Oak 20x" .. rune .. " 5g"), "Brunda Oak: 20 14047, 5g")
  Is(Last().by, "Mirelle Dawn") Is(Last().words, "20x" .. rune .. " 5g")
  Is(Heard("!donated brunda 5g"), "Brunda Oak: 5g")
  Is(Heard("!donated brunda oak runecloth"), "Brunda Oak: 1 14047")
  Is(Heard("!donated brunda " .. rune), "Brunda Oak: 1 14047")
  Is(Heard("!DONATED Brunda Oak, 2x " .. rune), "Brunda Oak: 2 14047")
  Is(Heard("!donated mirelle 5g"), "Mirelle Dawn: 5g") Is(Last().by, nil)
  -- not in the guild, or two with that name
  Is(Heard("!donated Someone Else 3g"), "Someone Else: 3g")
  Is(Heard("!donated Someone " .. rune), "Someone: 1 14047")
  Is(Heard("!donated Someone Else runecloth"), "Someone Else: 1 14047")
  Is(Heard("!donated Someone Else runecloth 5g"), "Someone Else: 1 14047, 5g")
  Is(Heard("!donated Someone Else heavy runecloth bandage"), "Someone Else: 1 14530")
  Is(Heard("!donated Someone Else 20xrunecloth"), "Someone Else: 20 14047")
  Is(Heard("!donated Someone Else " .. rune .. " 2g"), "Someone Else: 1 14047, 2g")
  Is(Heard("!donated Someone for the raid 5g"), "Someone: 5g") Is(Heard("!donated Someone Else"), "nobody: ")
  -- the same first name as somebody in the guild
  Is(Heard("!donated Brunda Stone 5g"), "Brunda Stone: 5g") Is(Heard("!donated Brunda Stone runecloth"), "Brunda Stone: 1 14047")
  Is(Heard("!donated Brunda Stone " .. rune), "Brunda Stone: 1 14047") Is(Heard("!donated Brunda Stone"), "nobody: ")
  Is(Heard("!donated brunda heavy runecloth bandage 5g"), "Brunda Oak: 1 14530, 5g")
  Is(Heard("!donated brunda for the bank tab 5g"), "Brunda Oak: 5g") Is(Heard("!donated brunda o 5g"), "Brunda Oak: 5g")
  Is(Heard("!donated runecloth"), "Mirelle Dawn: 1 14047") Is(Heard("!donated runecloth 5g"), "Mirelle Dawn: 1 14047, 5g")
  Is(Heard("!donated Someone Else .5g"), "Someone Else: 50s") Is(Heard("!donated brunda .5g"), "Brunda Oak: 50s")
  Is(Heard("!donated Someone runecloth"), "Someone: 1 14047")
  W.members[#W.members + 1] = "Brunda Elm"
  Is(Heard("!donated brunda 5g"), "brunda: 5g") Is(Heard("!donated Brunda Elm 5g"), "Brunda Elm: 5g")
  Is(Heard("!donated 5g"), "Mirelle Dawn: 5g") Is(Heard("!donated 2x" .. rune), "Mirelle Dawn: 2 14047")
  Is(Heard("!donated " .. rune), "Mirelle Dawn: 1 14047") Is(Last().by, nil)
  Is(Heard("!donated Brunda Oak"), "nobody: ")
  -- and who wrote it can put it in the bank for them
  Reset() raid = Goal("Raid", nil, { [14047] = 200 })
  W.Say("!donated mirelle 50x" .. rune, "Dorla Fernhollow") W.Advance(3 * 86400)
  W.Bank(true) W.Log("deposit", "Dorla Fernhollow", 14047, 50) W.Advance(6)
  Is(ns.Given(raid, 14047), 50) Is(ns.Given(raid, 14047, "Mirelle Dawn"), 50)
end)

-- a goal's rows as text, newest first
local function Rows(goal)
  local rows = {}
  for i, r in ipairs(ns.GiftsOf(goal)) do
    rows[i] = r.who:match("^%S+") .. " " .. (r.copper and ns.Money(r.copper) or tostring(r.qty) .. " " .. tostring(r.item))
      .. (r.banked and " ok" or "") .. (r.cancelled and " cancelled" or "") .. (r.passed and " passed" or "")
  end
  return table.concat(rows, ", ")
end

Test("gifts come from !donate and from the bank's log, and one in both counts once", function()
  Reset()
  local tab, raid = Goal("Bank tab", 100), Goal("Raid", nil, { [FLASK] = 5, [RUNE] = 200 })
  W.Say("!donate 50 runecloth")
  W.Bank(true)
  Is(Rows(raid), "Mirelle 50 14047")
  for _, n in ipairs({ 20, 20, 10 }) do W.Log("deposit", "Mirelle Dawn", RUNE, n) end
  W.Log("deposit", "Brunda Oak", FLASK, 2) W.Log("deposit", "Brunda Oak", FLASK, 1)
  W.Log("deposit", "Thrunk Ironjaw", GOLD, 123456) W.Log("deposit", "Thrunk Ironjaw", 2840, 20)
  W.Advance(6)
  Is(Rows(raid), "Brunda 3 13510 ok, Mirelle 50 14047 ok") Is(Rows(tab), "Thrunk 12g 34s 56c ok") Is(Rows(nil), "")
  Is(select(2, ns.Share(raid)), "53 of 205") Is(select(2, ns.Share(tab)), "12g of 100g")
  -- the other way around, and more than they said
  W.Log("deposit", "Brunda Oak", GOLD, 80000) W.Advance(4000) W.Say("!donate 5g", "Brunda Oak")
  Is(Rows(tab), "Brunda 5g ok, Brunda 3g ok, Thrunk 12g 34s 56c ok") Is(ns.Given(tab, GOLD), 203456)
  -- taking it out again changes nothing for them
  W.Log("withdraw", "Dorla Fernhollow", RUNE, 50) W.Log("withdraw", "Dorla Fernhollow", GOLD, 200000)
  W.Log("repair", "Brunda Oak", GOLD, 8901) W.Advance(6)
  Is(select(2, ns.Share(raid)), "53 of 205") Is(ns.Given(tab, GOLD), 203456)
  -- days later, after a reload, away from the bank
  Save() local before = Rows(tab) .. Rows(raid)
  W.Bank(false) Login() W.Bank(true) Is(Rows(tab) .. Rows(raid), before)
  W.Bank(false) W.Advance(90000) W.Bank(true) Is(Rows(tab) .. Rows(raid), before)
  for tabID, n in pairs({ [0] = 4, [1] = 7 }) do Is(#ns.Guild().log[tabID], n) end
end)

Test("without a number it's one, and the rest they put in the bank counts too", function()
  Reset()
  local raid = Goal("Raid", nil, { [RUNE] = 200 })
  W.Say("!donate " .. W.Link(RUNE)) Is(Rows(raid), "Mirelle 1 14047")
  W.Bank(true) W.Log("deposit", "Mirelle Dawn", RUNE, 20) W.Log("deposit", "Mirelle Dawn", RUNE, 15) W.Advance(6)
  Is(Rows(raid), "Mirelle 34 14047 ok, Mirelle 1 14047 ok") Is(ns.Given(raid, RUNE), 35)
  W.Say("!donate 50 runecloth", "Brunda Oak") W.Log("deposit", "Brunda Oak", RUNE, 40) W.Advance(6)
  Is(ns.Given(raid, RUNE), 85) Is(ns.GiftsOf(raid)[1].part, 40, "10 are still missing")
end)

Test("putting back what you took isn't a gift", function()
  Reset()
  local tab, raid = Goal("Bank tab", 100), Goal("Raid", nil, { [RUNE] = 200 })
  W.Bank(true)
  W.Log("withdraw", "Brunda Oak", RUNE, 20) W.Log("withdraw", "Brunda Oak", GOLD, 50000)
  W.Advance(3000)
  W.Log("deposit", "Brunda Oak", RUNE, 20) W.Log("deposit", "Brunda Oak", RUNE, 5) W.Log("deposit", "Brunda Oak", GOLD, 50000)
  W.Log("deposit", "Mirelle Dawn", RUNE, 7) W.Advance(6)
  Is(Rows(raid), "Mirelle 7 14047 ok, Brunda 5 14047 ok") Is(Rows(tab), "")
end)

Test("only what went in while the goal was up", function()
  Reset()
  W.Log("deposit", "Mirelle Dawn", GOLD, 10000) W.Advance(3 * 86400)
  local tab = Goal("Bank tab", 100) local draft = ns.NewGoal() draft.name = "Nothing yet"
  W.Bank(true) W.Log("deposit", "Mirelle Dawn", GOLD, 20000) W.Advance(6)
  Is(Rows(tab), "Mirelle 2g ok") W.Advance(60) ns.DeleteGoal(tab) W.Advance(60)
  W.Log("deposit", "Mirelle Dawn", GOLD, 30000) W.Say("!donate 1g") W.Advance(6)
  Is(Rows(draft), "") Is(Rows(nil), "Mirelle 1g ok, Mirelle 2g ok")
end)

Test("a cancelled gift stays cancelled, also in the bank", function()
  Reset()
  local tab = Goal("Bank tab", 100)
  W.Bank(true) W.Say("!donate 5g") W.Log("deposit", "Mirelle Dawn", GOLD, 50000) W.Log("deposit", "Brunda Oak", GOLD, 10000)
  W.Advance(6) Is(Rows(tab), "Brunda 1g ok, Mirelle 5g ok")
  for _, row in ipairs(ns.GiftsOf(tab)) do ns.CancelGift(row) end
  Is(Rows(tab), "Brunda 1g ok cancelled, Mirelle 5g ok cancelled") Is(ns.Given(tab, GOLD), 0)
  Save() W.Advance(8000) Login() W.Bank(true) Is(ns.Given(tab, GOLD), 0)
  W.Log("deposit", "Brunda Oak", GOLD, 20000) W.Advance(6) Is(ns.Given(tab, GOLD), 20000)
  for _, row in ipairs(ns.GiftsOf(tab)) do if row.cancelled then ns.CancelGift(row) end end
  Is(Rows(tab), "Brunda 3g ok, Mirelle 5g ok") Is(ns.Given(tab, GOLD), 80000)
end)

Test("the log is copied without holes or copies, however the game shows it", function()
  Reset()
  local tab = Goal("Bank tab", 9999) Save()
  local names, sum, n = W.members, 0, 0
  math.randomseed(11)
  local function Give(many)
    for _ = 1, many do
      local copper = math.random(3) * 10000
      W.Log(math.random(6) == 1 and "repair" or "deposit", names[math.random(4)], GOLD, copper)
      n = n + 1
      if W.logs[9][#W.logs[9]].kind == "deposit" then sum = sum + copper end
    end
  end
  for _ = 1, 60 do
    Give(math.random(0, 12)) W.Bank(true)
    if math.random(3) == 1 then Give(math.random(0, 9)) W.Advance(6) end
    W.Bank(false)
    if math.random(4) == 1 then Login() end
    W.Advance(math.random(10, 20000))
    for _, l in ipairs(W.logs[9]) do if W.now - l.t > 7200 and l.kind == "repair" then l.kind = "withdraw" end end
  end
  W.Bank(true)
  Is(#ns.Guild().log[0], n) Is(ns.Given(tab, GOLD), sum)
end)

Test("items and names that load later, and another guild's bank", function()
  Reset()
  local raid = Goal("Raid", nil, { [RUNE] = 200 })
  W.loading[RUNE] = true W.Log("deposit", nil, RUNE, 20) W.Bank(true) Is(Rows(raid), "")
  W.loading[RUNE] = nil W.logs[1][1].who = "Mirelle Dawn" W.Advance(6)
  Is(Rows(raid), "Mirelle 20 14047 ok") Is(#ns.Guild().log[1], 1)
  W.Bank(false) W.guild = "Other Guild" W.Bank(true) Is(#ns.Guild().goals, 0) W.guild = nil Is(Rows(raid), "Mirelle 20 14047 ok")
end)

Test("away from the bank it asks now and then, if the game answers", function()
  Reset() W.asked = nil W.Advance(4000) Is(W.asked, 1, "no answer, so just once") Is(ns.db.tests.log, nil)
  Goal("Bank tab", 100) Save() W.Log("deposit", "Mirelle Dawn", GOLD, 10000) W.Bank(true) W.Bank(false)
  W.far = true W.Log("deposit", "Mirelle Dawn", GOLD, 20000) Login() W.Advance(700)
  Is(Rows(ns.Guild().goals[1]), "Mirelle 3g ok") Is(ns.db.tests.log.ok, true)
end)

Test("a gift handed to someone counts for who gave it, not for who puts it in the bank", function()
  Reset()
  local tab, raid = Goal("Bank tab", 100), Goal("Raid", nil, { [RUNE] = 200 })
  -- Dorla writes it down, so it's hers to put in
  ns.AddGift(raid, "mirelle dawn", "50 runecloth") Is(Rows(raid), "Mirelle 50 14047") Is(ns.GiftsOf(raid)[1].who, "Mirelle Dawn")
  W.Advance(90000) W.Bank(true) W.Log("deposit", "Dorla Fernhollow", RUNE, 60) W.Advance(6)
  Is(Rows(raid), "Dorla 10 14047 ok, Mirelle 50 14047 ok")
  -- it was only said in chat, so she has to pick it. 8g from two people in one go
  W.Say("!donate 5g") W.Advance(60) W.Say("!donate 2g", "Brunda Oak") W.Advance(90000)
  W.Log("deposit", "Dorla Fernhollow", GOLD, 80000) W.Advance(6)
  Is(Rows(tab), "Dorla 8g ok, Brunda 2g, Mirelle 5g") Is(ns.Given(tab, GOLD), 150000)
  Is(ns.GiftsOf(tab)[1].offer.who, "Brunda Oak") ns.PassOn(ns.GiftsOf(tab)[1])
  Is(ns.Given(tab, GOLD), 130000)
  for _, row in ipairs(ns.GiftsOf(tab)) do if row.offer then Is(row.offer.who, "Mirelle Dawn") ns.PassOn(row) break end end
  Is(ns.Given(tab, GOLD), 80000) Is(ns.Given(tab, GOLD, "Dorla Fernhollow"), 10000) Is(ns.Given(tab, GOLD, "Mirelle Dawn"), 50000)
  for _, row in ipairs(ns.GiftsOf(tab)) do if row.passed then ns.CancelGift(row) break end end
  Is(ns.Given(tab, GOLD), 150000)
  -- for other people's deposits it only asks when it's the same amount
  W.Log("deposit", "Thrunk Ironjaw", GOLD, 70000) W.Advance(6) Is(ns.GiftsOf(tab)[1].offer, nil)
  W.Advance(86400) W.Log("deposit", "Thrunk Ironjaw", GOLD, 50000) W.Advance(6) Is(ns.GiftsOf(tab)[1].offer.who, "Mirelle Dawn")
end)

Test("in a goal with gold each member has their own share, and the bar is the gold", function()
  Reset()
  local tab = Goal("Bank tab", 100, { [RUNE] = 100 })
  W.Say("!donate 60 runecloth") W.Say("!donate 30 runecloth", "Dorla Fernhollow") W.Say("!donate 25g")
  local share, says = ns.Share(tab)
  Is(share, 0.25) Is(says, "25g of 100g") Is(ns.Progress(tab, RUNE), 30) Is(ns.Given(tab, RUNE), 90)
  assert(ns.WholeInfo():find("Bank tab - 100g + [Runecloth]\n\n" .. NOTE .. "\nSGG1", 1, true), ns.WholeInfo())
end)

local function Unassigned()
  for _, f in ipairs(W.frames) do
    if f:IsVisible() and type(f.item) == "table" and f.item.unplaced then return f end
  end
end

local function Amount(line)
  for _, b in ipairs(Boxes()) do if b.parent.item == line then return b end end
end

Test("a new goal: a title, then gold and items, and it's up right away", function()
  Reset()
  Open()
  On("New goal"):Click() W.Advance(1)
  local goal = ns.Guild().goals[1]
  Is(goal.draft, true) Is(goal.gold, nil) Is(next(goal.items), nil) Is(goal.name, "")
  local title, add = unpack(Boxes()) Is(#Boxes(), 2)
  Is(W.focus, title) Is(Sees("Add gold or items to it"), true) Is(ns.IsBehind(), false)
  On("New goal"):Click() W.Advance(1) Is(#ns.Guild().goals, 1, "one empty one is enough")
  title:Type("Raid supplies") title:Enter() Is(W.focus, add) W.Advance(1) Is(goal.name, "Raid supplies")
  add:Type("50g") add:Enter() W.Advance(1) Is(goal.gold, 50) Is(W.focus, add) Is(goal.draft, nil) Is(ns.IsBehind(), true)
  assert(ns.WholeInfo():find("Raid supplies - 50g\n", 1, true))
  add:Type("5 flask of the titans") add:Enter() W.Advance(1) Is(goal.items[13510], 5) Is(W.focus, add)
  add:Type("Runecloth x40") add:Enter() W.Advance(1) Is(goal.items[14047], 40)
  add:Type("Gold") add:Enter() W.Advance(1) Is(goal.gold, 50) Is(W.focus, Amount("gold")) W.focus:Type("1200") W.focus:Enter()
  W.Advance(1) Is(goal.gold, 1200) add:Type("50 Gold") add:Enter() W.Advance(1) Is(goal.gold, 50)
  add:Type("nonsense") add:Enter() W.Advance(1) Is(#ns.Lines(goal), 3)
  add:Type("linen cloth") add:Enter() W.Advance(1)
  Is(goal.items[2589], 0) Is(W.focus, Amount(2589)) Is(Sees("How much"), false)
  W.focus:Type("123") W.focus:Enter() W.Advance(1) Is(goal.items[2589], 123) Is(W.focus, add)
  -- shift-click, unless you're typing in chat. and dropping one
  ChatFrameUtil.InsertLink(W.Link(14530)) W.typing = {} ChatFrameUtil.InsertLink(W.Link(2840)) W.typing = nil W.Advance(1)
  Is(goal.items[14530], 0) Is(goal.items[2840], nil) Is(StackSplitFrame:IsShown(), false) Is(W.focus, Amount(14530))
  W.focus:Type("60") W.Advance(1)
  W.cursor = 13454 add.scripts.OnReceiveDrag(add) W.Advance(1)
  Is(goal.items[13454], 0) Is(W.cursor, nil) Is(goal.items[14530], 60) Is(Amount(14530):GetText(), "60")
  W.focus:Type("7") W.Advance(1)
  Is(table.concat(ns.Lines(goal), " "), "gold 13454 14530 2589 14047 13510")
  for _, f in ipairs(W.frames) do if f.text == "x" and f:IsVisible() and f.parent.item == 14047 then f:Click() break end end
  W.Advance(1) Is(goal.items[14047], nil) Is(#ns.Lines(goal), 5)
  Is(W.info, "Welcome!\nRaids on Sunday.")
  On("Guild info"):Click() Is(W.focus, Info(), "ready to copy, without another click") Is(W.focus.marked, true)
  Save() On("Goals"):Click() W.Advance(1)
  assert(W.info:find("Raid supplies - 50g + [Greater Arcane Elixir][Heavy Runecloth Bandage] (+2)\n\n" .. NOTE .. "\nSGG1B", 1, true), W.info)
  Is(goal.draft, nil) Is(ns.Unsent(), 0) Is(#Boxes(), 0, "now it shows the gifts")
end)

Test("a goal that's up shows its gifts, and Edit goes back to building", function()
  Reset()
  local goal = Goal("Raid supplies", nil, { [13510] = 5 }) Save() ns.ShowPage("goals")
  W.Say("!donate 2 flask of the titans")
  Open()
  Is(#Boxes(), 0) On("Cancel") Is(pcall(On, "Update guild info"), false)
  On("Edit"):Click() W.Advance(1) Is(#Boxes(), 3) Is(On("Done").text, "Done")
  Amount(13510):Type("10") W.Advance(1) Is(ns.Unsent(), 1)
  On("Done"):Click() W.Advance(1) Is(#Boxes(), 0)
  On("Edit"):Click() W.Advance(1) Save() On("Goals"):Click() W.Advance(1)
  Is(ns.Unsent(), 0) Is(#Boxes(), 0) Is(ns.Decode(W.info:match("SGG1[^\n]+"))[1].items[13510], 10)
  local function Delete()
    On("Edit"):Click() W.Advance(1) On("Delete goal"):Click() W.Advance(1) Is(#ns.Goals(), 1) On("Sure?"):Click() W.Advance(1)
  end
  Delete() Is(ns.Unsent(), 1) Is(#ns.Goals(), 0)
  On("Undo"):Click() W.Advance(1) Is(ns.Unsent(), 0) Is(ns.Goals()[1], goal) Is(Needs(), "Flask of the Titans: 2 of 10")
  Delete() Save() On("Goals"):Click() W.Advance(1) assert(not W.info:find("SGG1", 1, true), W.info) Is(#ns.Goals(), 0)
end)

Test("adding a gift by hand, and saying whose it was", function()
  Reset()
  local raid = Goal("Raid", nil, { [RUNE] = 200, [FLASK] = 5 }) Save() ns.ShowPage("goals")
  Open() Is(#Boxes(), 0)
  On("Add donation manually"):Click() W.Advance(1)
  local who, what = unpack(Boxes()) Is(#Boxes(), 2) Is(W.focus, who)
  who:Keys("brunda") who:Enter() Is(who:GetText(), "Brunda Oak") Is(W.focus, what) what:Type("something") what:Enter() W.Advance(1)
  Is(Rows(raid), "") Is(Sees("Don't know that item"), true)
  what:Type("50") ChatFrameUtil.InsertLink(W.Link(RUNE)) Is(what:GetText(), "50 Runecloth") what:Enter() W.Advance(1)
  Is(Rows(raid), "Brunda 50 14047") Is(W.focus, who) Is(who:GetText() .. what:GetText(), "")
  Is(raid.items[2840], nil) Is(Sees("Don't know that item"), false)
  who:Type("Someone Else") On("Add"):Click() Is(W.focus, what) what:Type("3g") On("Add"):Click() W.Advance(1)
  Is(Rows(raid), "Someone 3g, Brunda 50 14047")
  On("Close"):Click() W.Advance(1) Is(#Boxes(), 0)
  W.Say("!donate 2 flask of the titans") W.Bank(true) W.Log("deposit", "Dorla Fernhollow", FLASK, 2) W.Advance(6)
  Is(Rows(raid), "Dorla 2 13510 ok, Mirelle 2 13510, Someone 3g, Brunda 50 14047")
  On("From Mirelle?"):Click() W.Advance(1)
  Is(Rows(raid), "Dorla 2 13510 passed, Mirelle 2 13510 ok, Someone 3g, Brunda 50 14047") Is(ns.Given(raid, FLASK), 2)
  for _, f in ipairs(W.frames) do if f:IsVisible() and type(f.item) == "table" and f.item.who then f:Run("OnEnter") end end
  On("Undo"):Click() W.Advance(1) On("From Mirelle?") Is(ns.Given(raid, FLASK), 4)
end)

Test("a donation by hand, from any character", function()
  Reset()
  W.members[#W.members + 1] = "Mirelle Oak"
  local raid = Goal("Raid", 50, { [RUNE] = 200 }) Save() ns.ShowPage("goals") Open()
  local function Add(keys, name, what)
    if not pcall(On, "Close") then On("Add donation manually"):Click() W.Advance(1) end
    local who, thing = unpack(Boxes())
    who:Keys(keys) who:Enter() Is(who:GetText(), name, keys) Is(W.focus, thing) thing:Type(what) thing:Enter() W.Advance(1)
    return ns.Guild().gifts[#ns.Guild().gifts]
  end
  -- enter takes the first of the list
  Is(Add("b", "Brunda Oak", "5g").who, "Brunda Oak") Is(Add("BRUNDA OAK", "Brunda Oak", "5g").who, "Brunda Oak")
  Is(Add("dawn", "Mirelle Dawn", "5g").who, "Mirelle Dawn") Is(Add("mirelle o", "Mirelle Oak", "5g").who, "Mirelle Oak")
  -- and nobody else turns into a guildie
  Is(Add("Brunda Stone", "Brunda Stone", "5g").who, "Brunda Stone") Is(Add("ash<", "as", "5g").who, "as")
  Is(Add("Olga Farwalker", "Olga Farwalker", "20x runecloth 1g50s").who, "Olga Farwalker")
  Is(ns.Given(raid, RUNE, "Olga Farwalker"), 20) Is(ns.Given(raid, GOLD, "Olga Farwalker"), 15000)
  Is(Sees("Olga Farwalker"), true) Is(Last().by, "Dorla Fernhollow")
end)

Test("deleting a goal nobody saw asks once, when there's something in it", function()
  Reset() Open()
  On("New goal"):Click() W.Advance(1) On("Delete"):Click() W.Advance(1) Is(#ns.Guild().goals, 0)
  On("New goal"):Click() W.Advance(1)
  ns.AddItem(ns.Guild().goals[1], 13510, 5) W.Advance(1)
  On("Delete"):Click() W.Advance(1) Is(#ns.Guild().goals, 1) On("Sure?") W.Advance(7) On("Delete"):Click()
  W.Advance(1) On("Sure?"):Click() W.Advance(1) Is(#ns.Guild().goals, 0) Is(Sees("New goal is deleted."), true)
  On("Undo"):Click() W.Advance(1) Is(ns.Goals()[1].items[13510], 5) Is(pcall(On, "Undo"), false)
end)

Test("what a deleted goal got waits for another one, unless it had everything", function()
  Reset(function() W.tabs = 0 end)
  local raid, tab, feast = Goal("Raid", nil, { [FLASK] = 5 }), Goal("Bank tab", 3), Goal("Feast", nil, { [2589] = 20 })
  W.Say("!donate 2 flask of the titans") W.Advance(60) W.Say("!donate flask of the titans", "Brunda Oak") W.Advance(60)
  W.Say("!donate 3g") W.Advance(60) W.Say("!donate 1 flask of the titans") ns.CancelGift(ns.GiftsOf(raid)[1]) W.Advance(60)
  Save() Open() local report = ns.Leaderboard()
  local function Delete(goal)
    Card(goal):Click() W.Advance(1) On("Edit"):Click() W.Advance(1) On("Delete goal"):Click() W.Advance(1)
  end
  Delete(raid) Is(Sees("Its 2 donations go to Unassigned donations."), true) On("Sure?"):Click() W.Advance(1)
  Is(Card(raid), nil) Is(Sees("Raid is deleted."), true) Is(Rows(nil), "Brunda 1 13510, Mirelle 2 13510")
  Is(#ns.Guild().gifts, 4) Is(report:find("LOOT PILE", 1, true), nil)
  report = ns.Leaderboard() assert(report:find("LOOT PILE (not for a goal)\n 1 Mirelle Dawn                2 items", 1, true), report)
  Delete(tab) Is(Sees("What people gave still counts in the report."), true) On("Sure?"):Click() W.Advance(1)
  Is(Rows(nil), "Brunda 1 13510, Mirelle 2 13510") Is(ns.Leaderboard(), report) Is(ns.Unsent(), 2)
  -- it stays there until you pick another goal, and undo brings the rest back
  local night = Goal("Raid night", nil, { [FLASK] = 9 }) W.Advance(1) Is(Rows(night), "")
  Unassigned():Click() W.Advance(1) On("Assign"):Click() Is(table.concat(W.menu.says, ", "), "Assign to, Raid night")
  W.menu.Pick("Raid night") W.Advance(1) Is(Rows(night), "Mirelle 2 13510") Is(Rows(nil), "Brunda 1 13510")
  On("Cancel"):Click() W.Advance(1) Is(Rows(nil), "Brunda 1 13510 cancelled") On("Undo"):Click() W.Advance(1)
  Save() Is(ns.Unsent(), 0) Login() Open() Is(#ns.Goals(), 2) Is(Rows(nil), "Brunda 1 13510")
  ns.BringBack(ns.LastDeleted()) ns.BringBack(ns.LastDeleted()) Is(#ns.LastDeleted(), 0) Is(ns.Unsent(), 2)
  Is(Rows(raid), "Mirelle 1 13510 cancelled, Brunda 1 13510") Is(Rows(tab), "Mirelle 3g") Is(Rows(nil), "")
  ns.DeleteGoal(feast) W.Advance(86401) Is(#ns.LastDeleted(), 0)
end)

Test("a deleted goal doesn't come back from an older guild info", function()
  Reset() local raid, tab = Goal("Raid", nil, { [FLASK] = 5 }), Goal("Bank tab", 100) Save()
  local function Read(info) W.info = info C_GuildInfo.GuildRoster() W.Advance(1) end
  local function There(names)
    local says = {}
    for i, goal in ipairs(ns.Goals()) do says[i] = ns.GoalName(goal) end
    if table.concat(says, ", ") ~= names then error("There: " .. table.concat(says, ", ") .. " want " .. names, 2) end
  end
  -- somebody has a change that they copied before they knew
  local old = W.info tab.gold = 200 ns.Changed() local theirs = ns.WholeInfo() tab.gold = 100
  ns.DeleteGoal(raid) Read((old:gsub("Welcome", "Hello"))) There("Bank tab") Is(ns.Unsent(), 1)
  Login() There("Bank tab") Is(ns.Unsent(), 1) Save() There("Bank tab") Is(ns.Unsent(), 0) local without = W.info
  Read(theirs) There("Bank tab") Is(ns.Unsent(), 1) Is(ns.Goals()[1].gold, 200)
  Login() There("Bank tab") Is(ns.Unsent(), 1) Save() Is(W.info:find("Raid -", 1, true), nil) Is(ns.Unsent(), 0)
  -- but when somebody brings it back after that, it is
  local mine = ns.BackupText(GetGuildInfo("player")) ns.BringBack({ raid }) Save() local back = W.info
  ns.PutBack(ns.ReadBackup(mine)) Read(without) There("Bank tab") Read(back) There("Raid, Bank tab") Is(ns.Unsent(), 0)
  -- a new one with the same title is another one
  raid = ns.Goals()[1] ns.DeleteGoal(raid) local new = Goal("Raid", nil, { [FLASK] = 5 }) Is(ns.Unsent(), 2)
  Save() There("Bank tab, Raid") Is(ns.Unsent(), 0) Is(new.live ~= nil, true) Is(raid.live, nil)
  -- your own change doesn't keep one that somebody else deleted
  new.items[FLASK] = 7 ns.Changed() Read((without:gsub("SGG1[^\n]+", ns.Encode({ ns.Record(ns.Goals()[1]) }, 30)))) There("Bank tab")
  -- somebody took out our whole part
  Read("Hi") There("") Open() Is(Sees("Bank tab is deleted."), true) ns.BringBack({ new })
  Save() W.Advance(60) Goal("Feast", 5) Save() Read("Hi") Open() Is(Sees("2 goals are deleted."), true)
  On("Undo"):Click() W.Advance(1) There("Raid, Feast") Is(ns.Unsent(), 2)
end)

Test("without the right to edit the guild info it's all only there to look at", function()
  Reset(function() W.tabs = 0 W.info = "Hi\n\n" .. LINES .. TWO end)
  local mine = Goal("Mine", nil, { [2840] = 5 }) Open()
  W.Say("!donate 5g") W.Say("!donated Brunda Oak 3g", "Thrunk Ironjaw") W.Say("!donate 9 wool cloth") W.Advance(1)
  On("New goal") On("Edit") On("Add donation manually"):Click() On("Cancel") W.Advance(1) Is(Sees("Thrunk Ironjaw has it"), true)
  Is(Sees("Who has it?"), true) Is(Sees("Unassigned donations"), true) Is(On("Guild info"):GetText():find("!", 1, true) ~= nil, true)
  W.canEdit = false C_GuildInfo.GuildRoster() W.Advance(1)
  for _, text in ipairs({ "New goal", "Edit", "Close", "Add", "Cancel", "Assign", "Done", "Undo" }) do Is(pcall(On, text), false, text) end
  Is(#Boxes(), 0) Is(Sees("Unassigned donations"), false) Is(Sees("Who has it?"), false) Is(Sees("Mine"), false)
  Is(Sees("Thrunk Ironjaw has it"), true) Is(Sees("Mirelle Dawn"), true) Is(On("Guild info"):GetText(), "Guild info")
  -- what they say in chat still counts, and nothing of yours is gone
  W.Say("!donate 2g") W.Advance(1) Is(Sees("2g"), true) W.Say("!donate 5 copper bar") Is(Last().goal, nil) Is(#ns.Guild().goals, 3)
  On("Report"):Click() Is(W.focus ~= nil, true)
  On("Guild info"):Click() W.Advance(1)
  local box = Info() Is(box.text, W.info) Is(box.enabled, false) Is(W.focus, nil) Is(Sees("Ctrl+C"), false)
  Is(Sees("You don't have permissions to edit the guild info"), true) Is(Sees("Please"), false)
  W.canEdit = true W.Fire("GUILD_RANKS_UPDATE") W.Advance(1) Is(Sees("Please update the guild info"), true)
  On("Goals"):Click() W.Advance(1) On("New goal") Is(Sees("Mine"), true) Is(mine.over, nil)
end)

Test("right after you log in it's what you could do last time", function()
  Reset() Goal("Bank tab", 100) Save() Open() On("New goal")
  local info = W.info W.canEdit, W.info = false, "" Login() Open() On("New goal") Is(ns.CanEdit(), true)
  W.canEdit, W.info = true, info C_GuildInfo.GuildRoster() W.Advance(1) On("New goal")
  W.canEdit = false C_GuildInfo.GuildRoster() W.Advance(1) Is(pcall(On, "New goal"), false)
  Login() Open() Is(pcall(On, "New goal"), false)
end)

Test("a goal without a title gets one, and stays the same goal", function()
  Reset() local goal = Goal("", 100) Is(ns.Unsent(), 1) Save()
  Is(#ns.Guild().goals, 1) Is(goal.name, "New goal") Is(ns.Unsent(), 0) Is(ns.IsBehind(), false)
end)

Test("the red ! is there until the guild info is right", function()
  Reset() Open()
  local function Marked() W.Advance(1) return On("Guild info"):GetText():find("|cffff2020!|r", 1, true) ~= nil end
  Is(Marked(), false) local goal = Goal("Bank tab", 100) Is(Marked(), true)
  Save() Is(Marked(), false) On("Goals"):Click() Is(Marked(), false)
  goal.gold = 150 ns.Changed() Is(Marked(), true) goal.gold = 100 ns.Changed() Is(Marked(), false)
  ns.DeleteGoal(goal) Is(Marked(), true) Save() Is(Marked(), false)
end)

Test("an item without an amount is always needed", function()
  Reset() local goal = Goal("Raid", nil, { [FLASK] = 2 }) ns.AddItem(goal, RUNE) Open()
  W.Say("!donate flask of the titans") W.Say("!donate 30 runecloth") W.Advance(1)
  Is(Needs(), "Runecloth: always needed, 30 so far, Flask of the Titans: 1 of 2")
  W.Say("!donate flask of the titans") W.Advance(1) Is(ns.Share(goal), 1) Is(Needs():match("[^,]+$"), " Flask of the Titans: 2 of 2")
  Is(ns.Leaderboard():find("GOODIES", 1, true) ~= nil, true)
  -- with nothing else in it there's no end
  goal.items[FLASK] = nil ns.Changed() W.Advance(1) Is(ns.Share(goal), 0) Is(Sees("30 so far"), true)
  -- one is an amount like any other
  goal.items[FLASK] = 1 ns.Changed() W.Advance(1) Is(ns.Share(goal), 1)
  -- everybody else gets the same from the guild info
  Save() local text = W.info Reset(function() W.info = text W.canEdit = false end)
  goal = ns.Guild().goals[1] Is(goal.items[RUNE], 0) Is(goal.items[FLASK], 1) Is(ns.IsWaiting(goal), false)
  Open() Is(Needs(), "Flask of the Titans: 2 of 1, Runecloth: always needed, 30 so far") Is(ns.Given(goal, FLASK), 2) Is(ns.Given(goal, RUNE), 30)
  -- the two boxes say how it works
  W.canEdit = true ns.Refresh() On("Edit"):Click() W.Advance(1)
  W.tip = "" Boxes()[2]:Run("OnEnter") Is(W.tip:find("Without one it's always needed", 1, true) ~= nil, true)
  W.tip = "" Amount(RUNE):Run("OnEnter") Is(W.tip, "How many you need, once. Leave it empty if it's always needed.\n")
  Is(Amount(RUNE):GetText(), "") Is(Amount(FLASK):GetText(), "1")
end)

Test("what's said in a boss fight counts when it's over", function()
  Reset() local goal = Goal("New bank tab", 100)
  W.SayInFight("!donate 5g") W.SayInFight("nice pull") W.SayInFight("!donate 2g", "Brunda Oak-Forever")
  W.Fire("ADDON_RESTRICTION_STATE_CHANGED", 1, 0) W.Advance(2) Is(#ns.Guild().gifts, 0, "another fight")
  W.secret = nil W.Fire("ADDON_RESTRICTION_STATE_CHANGED", 1, 0) W.Advance(2)
  Is(Rows(goal), "Brunda 2g, Mirelle 5g")
  W.Fire("ADDON_RESTRICTION_STATE_CHANGED", 1, 0) W.Advance(2) Is(#ns.Guild().gifts, 2)
end)

Test("a line from Discord counts for their character", function()
  Reset() local goal = Goal("New bank tab", 100)
  W.SayOnDiscord("!donate 5g", "Mirelle Dawn")
  W.SayOnDiscord("!donate 2g", nil, "mirelle#1", "CHAT_MSG_GUILD_DISCORD")
  W.SayOnDiscord("nothing to see here", "Mirelle Dawn")
  local gifts = ns.Guild().gifts
  Is(#gifts, 2) Is(gifts[1].who, "Mirelle Dawn") Is(gifts[1].goal, goal.id) Is(gifts[2].who, "mirelle#1")
end)

-- somebody else's addon, or yours after you installed it again: all it has is the guild info
local function Fresh(can)
  local text = W.info
  Reset(function() W.info = text W.canEdit = can or false end)
  return ns.Guild().goals
end

Test("the guild info says how much there is, for an addon that didn't see it", function()
  Reset()
  local tab, raid = Goal("Bank tab", 100), Goal("Raid", nil, { [FLASK] = 5, [RUNE] = 60 })
  Save() Is(#W.info:match("SGG1[^\n]+"), 24, "nothing given, nothing in there")
  W.Say("!donate 12g 34s 5c") W.Say("!donate 2x[Flask of the Titans]", "Brunda Oak") W.Say("!donate 40 runecloth", "Brunda Oak")
  W.Advance(3600) local code = W.info Save()
  Is(#W.info - #code, 13, "a minute and three numbers")
  local goals = Fresh()
  Is(ns.Given(goals[1], GOLD), 123405) Is(ns.Given(goals[2], FLASK), 2) Is(ns.Given(goals[2], RUNE), 40)
  Is(Rows(goals[1]), "Earlier 12g 34s 5c") Is(ns.Share(goals[2]), 42 / 65) Is(ns.Given(goals[1], GOLD, "Earlier"), 0)
  Open() Is(Sees("Earlier"), true) Is(Sees("12g of 100g"), true)
  assert(ns.Leaderboard():find("ALL OF US +12g 34s 5c %+ 42 items"), ns.Leaderboard())
  -- what it sees from now on comes on top, also from the same person
  W.Advance(7200) W.Say("!donate 5g") W.Advance(1) Is(ns.Given(goals[1], GOLD), 173405) Is(Rows(goals[1]), "Mirelle 5g, Earlier 12g 34s 5c")
  Is(ns.Share(goals[1]), 0.173405)
end)

Test("what's in the guild info and in your list counts once", function()
  Reset() local tab = Goal("Bank tab", 100)
  W.Say("!donate 10g") W.Advance(7200) W.Say("!donate 5g", "Brunda Oak") W.Advance(60) Save()
  Is(ns.Given(tab, GOLD), 150000) Is(Rows(tab), "Brunda 5g, Mirelle 10g")
  local all = W.info
  -- somebody who was away for the first one
  Reset(function() W.info = "Hi" end) W.Advance(7200) W.Say("!donate 5g", "Brunda Oak") W.Advance(60) W.info = all
  C_GuildInfo.GuildRoster() W.Advance(1) tab = ns.Guild().goals[1]
  Is(ns.Given(tab, GOLD), 150000) Is(Rows(tab), "Brunda 5g, Earlier 10g")
  -- and who then writes it, writes all of it
  W.Say("!donate 1g", "Brunda Oak") W.Advance(1) Save() Is(ns.Given(tab, GOLD), 160000)
  Is(ns.Given(Fresh()[1], GOLD), 160000)
  -- your list has more than whoever wrote it knew
  Reset() tab = Goal("Bank tab", 100) W.Say("!donate 20g") W.Advance(7200) W.info = all C_GuildInfo.GuildRoster() W.Advance(1)
  Is(#ns.OpenGoals(), 1) Is(Rows(tab), "Mirelle 20g") Is(ns.Given(tab, GOLD), 200000)
end)

Test("taking a donation out again changes the total in the guild info", function()
  Reset() local tab, feast = Goal("Bank tab", 100), Goal("Feast", 50)
  W.Say("!donate 10g bank") W.Say("!donate 3g bank", "Brunda Oak") W.Advance(600) Save()
  ns.CancelGift(ns.GiftsOf(tab)[1]) Is(ns.Given(tab, GOLD), 100000) Is(ns.HasNews() ~= nil, true)
  W.Advance(600) Save() Is(ns.Given(tab, GOLD), 100000) Is(ns.HasNews(), nil)
  ns.Assign(ns.GiftsOf(tab)[2], feast) Is(ns.Given(tab, GOLD), 0) Is(ns.Given(feast, GOLD), 100000)
  W.Advance(600) Save() Is(ns.Given(tab, GOLD), 0) Is(ns.Given(feast, GOLD), 100000)
  local goals = Fresh() Is(ns.Given(goals[1], GOLD), 0) Is(ns.Given(goals[2], GOLD), 100000)
end)

Test("new donations only ask for an update after a week", function()
  Reset() local tab = Goal("Bank tab", 100) Save() Open("info") Is(Sees("The guild info is up to date"), true)
  W.Say("!donate 5g") W.Advance(60)
  Is(ns.IsBehind(), false) Is(Sees("The newest donations aren't in there yet"), true)
  Is(On("Update guild info").enabled, true) Is(Sees("|cffff2020!|r"), false)
  W.Advance(8 * 86400) ns.Changed() W.Advance(1) Is(ns.IsBehind(), true) Is(Sees("Please update the guild info"), true)
  Save() Is(ns.IsBehind(), false) Is(Sees("The guild info is up to date"), true)
end)

Test("a donation says when it's in the bank", function()
  Reset() local tab = Goal("Bank tab", 100) Open()
  W.Say("!donate 5g") W.Advance(1) Is(Sees("cIn the bank"), false) Is(Sees("has it"), false)
  W.Bank(true) W.Log("deposit", "Mirelle Dawn", GOLD, 50000) W.Advance(6) Is(Sees("cIn the bank"), true)
  for _, row in ipairs(ns.GiftsOf(tab)) do ns.CancelGift(row) end W.Advance(1) Is(Sees("cIn the bank"), false)
  -- and when somebody had it until there was a bank
  Reset(function() W.tabs = 0 end) Goal("Bank tab", 100) Open()
  W.Say("!donate 5g to Dorla") W.Advance(1) Is(Sees("Dorla Fernhollow has it"), true) Is(Sees("cIn the bank"), false)
  W.tabs = 2 W.Bank(true) W.Log("deposit", "Dorla Fernhollow", GOLD, 50000) W.Advance(6)
  Is(Sees("has it"), false) Is(Sees("cIn the bank"), true)
end)

Test("everything a goal asks for has its own line above the donations", function()
  Reset() local raid = Goal("Raid", nil, { [FLASK] = 5 }) Open() Is(Needs(), "Flask of the Titans: 0 of 5")
  W.Say("!donate 2 flask of the titans") W.Advance(1) Is(Needs(), "Flask of the Titans: 2 of 5")
  -- one you just added shows right away, and one without an amount has no bar
  On("Edit"):Click() W.Advance(1) ns.AddItem(raid, RUNE, 20) ns.AddItem(raid, 2589) On("Done"):Click() W.Advance(1)
  Is(Needs(), "Linen Cloth: always needed, Runecloth: 0 of 20, Flask of the Titans: 2 of 5")
  Is(NeedRows()[1].bar:IsVisible(), false) Is(NeedRows()[2].bar:IsVisible(), true)
  -- gold is one too, to the copper. the items are your share then
  local tab = Goal("Bank tab", 100, { [RUNE] = 5 }) W.Advance(1) Card(tab):Click() W.Advance(1)
  W.Say("!donate 2g10c tab") W.Say("!donate 9 runecloth tab") W.Say("!donate 3 runecloth tab", "Dorla Fernhollow") W.Advance(1)
  Is(Needs(), "Gold: 2g 10c of 100g, Runecloth: 3 of 5 from you") Is(Sees("2g of 100g"), true)
  -- what's in no goal asks for nothing
  W.Say("!donate 3 copper bar") W.Advance(1) Unassigned():Click() W.Advance(1) Is(Needs(), "")
end)

Test("any item in the game says so when a goal still needs it", function()
  Reset() Is(W.Hover(FLASK), "")
  local raid, tab = Goal("Raid", nil, { [FLASK] = 2, [2589] = 0 }), Goal("Bank tab", 100, { [RUNE] = 100, [FLASK] = 5 })
  local function Says(id) return (W.Hover(id):gsub("|T.-|t ", "")) end
  Is(Says(FLASK), " \nGUILD GOAL ITEM!\nRaid (need 2 of 2)\nBank tab (need 5 of 5 from you)\n")
  W.Say("!donate flask of the titans for the raid") Is(Says(FLASK):match("Raid[^\n]*"), "Raid (need 1 of 2)")
  Is(Says(2589), " \nGUILD GOAL ITEM!\nRaid (always needed)\n") Is(Says(2840), "")
  -- not when there's enough, or the goal is over
  W.Say("!donate flask of the titans for the raid") Is(Says(FLASK), " \nGUILD GOAL ITEM!\nBank tab (need 5 of 5 from you)\n")
  ns.DeleteGoal(tab) Is(Says(FLASK), "") Is(Says(RUNE), "")
  -- nothing it can't read, and for who only looks too
  W.secret = 2589 Is(Says(2589), "") W.secret = nil W.forbidden = true Is(Says(2589), "") W.forbidden = nil
  W.onItem(GameTooltip, nil) W.onItem(GameTooltip, {})
  -- always needed is never a share of your own
  ns.AddItem(raid, 2840) raid.gold = 10 ns.Changed() Is(Says(2840):match("Raid[^\n]*"), "Raid (always needed)")
  W.Say("!donate 7 copper bar", "Mirelle Dawn") Is((ns.Progress(raid, 2840)), 7) raid.gold = nil raid.items[2840] = nil ns.Changed()
  Save() W.canEdit = false C_GuildInfo.GuildRoster() W.Advance(1) Is(Says(2589), " \nGUILD GOAL ITEM!\nRaid (always needed)\n")
  W.guild = false Is(Says(2589), "")
end)

-- the names in the list below a box. "*" is the one enter takes
local function Names()
  local names = {}
  for _, f in ipairs(W.frames) do
    if f.who and f.on and f:IsVisible() then names[#names + 1] = (f.on:IsShown() and "*" or "") .. f.who end
  end
  return table.concat(names, ", ")
end

Test("a name box shows who you could mean", function()
  Reset(function() W.tabs = 0 end)
  W.members[#W.members + 1] = "Mirelle Oak"
  local raid = Goal("Raid", nil, { [RUNE] = 200 }) Open() On("Add donation manually"):Click() W.Advance(1)
  local who, what, has = unpack(Boxes()) Is(Names(), "")
  -- first names, then last names, then who isn't in the guild
  who:Keys("b") Is(Names(), "*Brunda Oak, Bruno Ashdown") who:Keys("<oa") Is(Names(), "*Brunda Oak, Mirelle Oak")
  who:Keys("<<mirelle") Is(Names(), "*Mirelle Dawn, Mirelle Oak")
  who:Run("OnTabPressed") Is(Names(), "Mirelle Dawn, *Mirelle Oak") who:Run("OnArrowPressed", "DOWN") Is(Names(), "*Mirelle Dawn, Mirelle Oak")
  who:Run("OnArrowPressed", "UP") who:Enter() Is(who:GetText(), "Mirelle Oak") Is(W.focus, what) Is(Names(), "")
  -- with the mouse. the game would take the keyboard away at the click, but not while you're over the list
  who:Type("brun") Is(Names(), "*Brunda Oak, Bruno Ashdown") Is(who:HasStickyFocus(), false)
  local function Pick(name) for _, f in ipairs(W.frames) do if f.who == name and f:IsVisible() then W.over = f.parent
    Is(W.focus:HasStickyFocus(), true) f:Run("OnEnter") f:Click() W.over = nil return end end error("no " .. name) end
  Pick("Bruno Ashdown") Is(who:GetText(), "Bruno Ashdown") Is(W.focus, what)
  -- any other name is fine, escape puts the list away, and the whole name doesn't need one
  who:Type("Brunda Oak") Is(Names(), "") who:Type("bru") who:Run("OnEscapePressed") Is(Names(), "") Is(W.focus, who)
  who:Type("Olga Farwalker") Is(Names(), "") who:Enter() Is(who:GetText(), "Olga Farwalker")
  who:Type("bru") what:SetFocus() Is(Names(), "")
  has:Keys("thr") Is(Names(), "*Thrunk Ironjaw") Pick("Thrunk Ironjaw") Is(has:GetText(), "Thrunk Ironjaw") Is(W.focus, has)
  who:Type("Olga Farwalker") what:Type("5 runecloth") On("Add"):Click() W.Advance(1) Is(ns.GiftsOf(raid)[1].who, "Olga Farwalker")
  for _, f in ipairs(W.frames) do if f.hold and f:IsVisible() and f.hold:IsVisible() then f.hold:Click() break end end
  W.Advance(1) W.focus:Keys("bru") Pick("Brunda Oak") W.Advance(1)
  Is(ns.GiftsOf(raid)[1].has, "Brunda Oak") Is(Sees("Brunda Oak has it"), true)
end)

Test("a shift-click fills in a name or an item", function()
  Reset(function() W.tabs = 0 end)
  local raid = Goal("Raid", nil, { [RUNE] = 200 }) Open()
  W.ClickName("Brunda Oak") On("Add donation manually"):Click() W.Advance(1)
  local who, what, has = unpack(Boxes()) Is(who:GetText(), "")
  W.ClickName("Brunda Oak") Is(who:GetText(), "Brunda Oak") Is(W.focus, what)
  -- a link in chat comes by twice for one click
  what:Type("20x") ChatFrameUtil.InsertLink(W.Link(RUNE)) ChatFrameUtil.InsertLink(W.Link(RUNE)) Is(what:GetText(), "20x Runecloth")
  has:SetFocus() W.ClickName("Olga Farwalker") Is(has:GetText(), "Olga Farwalker") Is(who:GetText(), "Brunda Oak")
  -- without shift you whisper them, and while you type in chat it goes there
  SetItemRef("player:Mirelle Dawn-Forever:12:GUILD", "", "LeftButton") Is(has:GetText(), "Olga Farwalker")
  W.typing = {} W.ClickName("Mirelle Dawn") W.typing = nil Is(has:GetText(), "Olga Farwalker")
  has:Enter() W.Advance(1) Is(Rows(raid), "Brunda 20 14047 ok") Is(ns.GiftsOf(raid)[1].has, "Olga Farwalker")
  On("Close"):Click() W.Advance(1) W.ClickName("Mirelle Dawn") Is(#Boxes(), 0)
end)

Test("after you log in the guild info decides", function()
  Reset() local raid, tab = Goal("Raid", nil, { [FLASK] = 5 }), Goal("Bank tab", 100) Save()
  W.Say("!donate 2 flask of the titans") W.Say("!donate 5g")
  -- not in there yet: a new goal with something given for it, an empty one, a change, and one you deleted
  local feast = Goal("Feast", nil, { [2589] = 20 }) W.Say("!donate 5 linen") W.Say("!donate 5g feast") W.Advance(1)
  ns.NewGoal() raid.items[FLASK] = 9 ns.DeleteGoal(tab) W.Advance(1)
  Open() local dashed = 0
  for _, f in ipairs(W.frames) do if f.Paint and f:IsVisible() then
    W.tip = "" f:Run("OnEnter") if W.tip:find("gone after a /reload", 1, true) then dashed = dashed + 1 end end end
  Is(dashed, 2)
  -- as long as the game hasn't told what's in there, or it can't be read, nothing goes away
  local info = W.info
  for _, wrong in ipairs({ "", "Hi\nSGG1BxxDamaged", (info:gsub("SGG1", "SGG2")) }) do W.info = wrong Login() Is(#ns.Guild().goals, 4) end
  W.info = info Login() Open()
  Is(#ns.Guild().goals, 2) Is(raid.items[FLASK], 5) Is(raid.over, nil) Is(Rows(raid), "Mirelle 2 13510")
  Is(#ns.Goals(), 1) Is(ns.Unsent(), 1, "what you deleted stays deleted") Is(ns.IsBehind(), true)
  Is(Rows(nil), "Mirelle 5g, Mirelle 5 2589, Mirelle 5g") Is(#ns.Guild().gifts, 4)
  -- one that was in there and isn't any more is deleted
  W.info = "Hi" Login() Is(#ns.Guild().goals, 2) Is(#ns.OpenGoals(), 0) Is(#ns.Guild().gifts, 4) Is(ns.Unsent(), 0)
end)

-- everything that's saved about the guilds, always in the same order
local function Books(from)
  local function Say(v)
    if type(v) ~= "table" then return tostring(v) end
    local parts = {}
    for k, x in pairs(v) do parts[#parts + 1] = tostring(k) .. "=" .. Say(x) end
    table.sort(parts)
    return "{" .. table.concat(parts, ",") .. "}"
  end
  return Say(from or ns.db.guilds)
end
local function OpenSettings()
  Open()
  for _, f in ipairs(W.frames) do -- the cog
    if f.scripts.OnClick and not f.template and f:IsVisible() and f.scripts.OnEnter and not f.item then
      W.tip = "" f.scripts.OnEnter(f)
      if W.tip == "Settings\n" then f:Click() return end
    end
  end
  error("no cog")
end
-- a guild with a bit of everything
local function Busy()
  local raid, tab = Goal("Raid", nil, { [FLASK] = 5, [RUNE] = 0 }), Goal("Bank tab", 100)
  W.Say("!donate 5g for the tab") W.Say("!donate 2 flask of the titans", "Brunda Oak") W.Say("!donate my old boots")
  ns.AddGift(tab, "Someone Else", "1g") W.Advance(1) Save() W.Advance(1)
  return raid, tab
end

Test("the Debug tab is only there when you want it", function()
  Reset() Open()
  Is(pcall(On, "Debug"), false) Is(ns.db.settings.debug, false)
  OpenSettings() Is(SweatyGuildGoalsFrame:IsShown(), false) Is(Sees("Debug"), true)
  local function Box() for _, f in ipairs(W.frames) do if f.kind == "CheckButton" and f:IsVisible() then return f end end end
  Is(Box():GetChecked(), false) Box():Click() W.CloseSettings() W.Advance(1)
  Is(SweatyGuildGoalsFrame:IsShown(), true) On("Debug"):Click() W.Advance(1) Is(Sees("Reading typed gold and items"), true)
  OpenSettings() Box():Click() W.CloseSettings() W.Advance(1)
  Is(pcall(On, "Debug"), false) Is(Sees("Reading typed gold and items"), false) On("New goal")
  W.fight = true ns.OpenSettings() Is(W.settings:IsShown(), false)
end)

Test("a guild's backup puts back what it was", function()
  Reset() local raid = Busy()
  local before, info = Books(), W.info
  OpenSettings() Is(Sees("Goals: 2. Donations from chat or by hand: 4."), true)
  On("Copy backup"):Click() local text = W.popup.box.text
  Is(text:match("^SweatyGuildGoals:[%w+/=]+$") ~= nil, true) Is(W.popup.box.marked, true)
  Is(W.popup.text, "Ctrl+C, then paste it in a file.") Is(pcall(On, "Undo"), false)
  On("Restore"):Click() W.Answer(text) Is(W.popup.text, "Test Guild goes back to how it was on " .. date("%b %d, %H:%M") .. ".")
  W.Answer() W.Advance(1) Is(Books(), before) Is(ns.Unsent(), 0) Is(ns.IsBehind(), false)
  -- later it takes away what's newer, and says so
  W.CloseSettings() W.Advance(1)
  W.Say("!donate 3g for the tab") ns.DeleteGoal(ns.FindGoal(raid.id)) W.Advance(1) Save() W.Advance(1) Is(#ns.OpenGoals(), 1)
  local after = Books()
  OpenSettings() On("Restore"):Click() W.Answer("  " .. text:sub(1, 90) .. "\n" .. text:sub(91) .. " ")
  Is(W.popup.text:match("go away: (%d+)"), "1") W.Answer() W.Advance(1)
  Is(#ns.Guild().gifts, 4) Is(#ns.OpenGoals(), 2, "the goal is back") Is(ns.IsBehind(), true, "and not in the guild info")
  On("Undo"):Click() W.Answer() W.Advance(1) Is(Books(), after) Is(ns.IsBehind(), false)
  W.Advance(15 * 86400) Login() Is(next(ns.db.undo), nil)
  Is(W.info ~= info, true)
end)

Test("what isn't a backup does nothing", function()
  Reset() Busy() local before = Books()
  local text = ns.BackupText("Test Guild")
  OpenSettings()
  for _, wrong in ipairs({ "", "hello", "SweatyGuildGoals:", text:sub(1, 200), "SweatyGuildAccountant:" .. text:match(":(.*)") }) do
    W.prints = {} On("Restore"):Click() W.Answer(wrong)
    Is(W.popup, nil) Is(W.prints[1]:find("not a whole backup", 1, true) ~= nil, true)
  end
  ns.db.version = 7 text = ns.BackupText("Test Guild") ns.db.version = 6 Is(ns.ReadBackup(text), nil)
  Is(Books(), before)
end)

Test("somebody else can take over with a backup", function()
  Reset() Busy() local text, info = ns.BackupText("Test Guild"), W.info
  Reset(function() W.info = info end) Open() Is(#ns.Guild().gifts, 0)
  ns.Me = function() return "Mirelle Dawn" end
  OpenSettings() On("Restore"):Click() W.Answer(text)
  Is(W.popup.text:match("^[^\n]*"), "Test Guild goes back to how Dorla Fernhollow had it on " .. date("%b %d, %H:%M", W.now) .. ".")
  W.Answer() W.Advance(1) Is(#ns.Guild().gifts, 4) Is(#ns.OpenGoals(), 2) Is(ns.IsBehind(), false)
  -- who only looks goes by the guild info
  Reset(function() W.canEdit = false W.info = "Hi" end) Open() ns.PutBack(ns.ReadBackup(text)) W.Advance(1)
  Is(#ns.Guild().gifts, 4) Is(#ns.OpenGoals(), 0)
end)

-- several people in a guild, each with their own game and addon. what one addon sends gets to the others that are on
local function Person(me, change)
  local env = setmetatable({ SweatyGuildGoalsDB = {} }, { __index = _G })
  env._G = env
  env.math = setmetatable({ random = function(from) return from + #me end }, { __index = math }) -- the same every time
  local function Run(file) return setfenv(assert(loadfile(file)), env) end
  local p = { on = true, env = env }
  function p.Login()
    local w = p.W
    w.events, w.timers, w.frames = {}, {}, {}
    env.SweatyGuildGoalsFrame, p.ns = nil, {}
    w.LoadCommunities()
    for _, file in ipairs(Files()) do
      Run(ADDON_DIR .. "/" .. file)("SweatyGuildGoals", p.ns)
    end
    w.Fire("ADDON_LOADED", "SweatyGuildGoals") w.Fire("PLAYER_LOGIN")
  end
  p.W = Run(TEST_DIR .. "/mock_wow.lua")()
  p.W.items, p.W.me = W.items, { me:match("(%S+) (%S+)") }
  p.W.members = { "Dorla Fernhollow", "Mirelle Dawn", "Brunda Oak", "Thrunk Ironjaw" }
  p.W.canEdit = me == "Dorla Fernhollow" or me == "Mirelle Dawn"
  if change then change(p.W) end
  p.Login()
  return p
end
local function Wait(seconds, people)
  for _ = 1, seconds * 2 do
    for _, p in ipairs(people) do p.W.Advance(0.5) end
    for _, p in ipairs(people) do
      local sent = p.W.sent
      p.W.sent = {}
      for _, text in ipairs(sent) do
        p.all = (p.all or 0) + 1
        for _, other in ipairs(people) do
          if other ~= p and other.on and p.on then other.W.Hidden(text, table.concat(p.W.me, " ")) end
        end
      end
    end
  end
end
local function Say(people, text, who) for _, p in ipairs(people) do if p.on then p.W.Say(text, who) end end end
local function Gifts(p)
  local out = {}
  for _, row in ipairs(p.ns.Gifts()) do
    local goal = row.goal and p.ns.FindGoal(row.goal)
    out[#out + 1] = ("%s %s%s%s%s"):format(row.who:match("^%S+"), row.copper and p.ns.Money(row.copper) or row.qty .. "x" .. row.item,
      goal and " " .. p.ns.GoalName(goal) or "", row.cancelled and " off" or "", row.banked and " bank" or "")
  end
  table.sort(out)
  return table.concat(out, ", ")
end
-- Dorla and Mirelle can edit the guild info, Brunda can't. they all have its goals
local function Guild()
  Reset() local goal = Goal("Bank tab", 100) Goal("Feast", nil, { [RUNE] = 200 }) Save()
  local function Same(w) w.info, w.now = W.info, W.now end
  local all = { Person("Dorla Fernhollow", Same), Person("Mirelle Dawn", Same), Person("Brunda Oak", Same) }
  Wait(60, all)
  return all[1], all[2], all[3], all
end

Test("what you missed comes from somebody who was there", function()
  local dorla, mirelle, brunda, all = Guild()
  for _, p in ipairs(all) do Is(p.all, 1, "nothing to say but hello") end
  brunda.on = false
  Say(all, "!donate 5g", "Thrunk Ironjaw") Wait(600, all) Say(all, "!donate 20 runecloth", "Mirelle Dawn") Wait(600, all)
  Is(Gifts(dorla), "Mirelle 20x14047 Feast, Thrunk 5g Bank tab") Is(Gifts(brunda), "")
  brunda.on, dorla.all, mirelle.all = true, 0, 0 brunda.Login() Wait(60, all)
  Is(Gifts(brunda), Gifts(dorla)) Is(dorla.all == 0 or mirelle.all == 0, true, "only one of them answers")
  for _, p in ipairs(all) do p.all = 0 p.Login() end Wait(60, all)
  for _, p in ipairs(all) do Is(Gifts(p), "Mirelle 20x14047 Feast, Thrunk 5g Bank tab") Is(p.all, 1) end
end)

Test("everybody ends up with everything, each donation once", function()
  local dorla, mirelle, brunda, all = Guild()
  local function Only(p) for _, q in ipairs(all) do q.on = q == p end end
  Only(dorla) Say(all, "!donate 1g", "Thrunk Ironjaw") Wait(300, all)
  Only(mirelle) Say(all, "!donate 2g", "Thrunk Ironjaw") Wait(300, all)
  Only(brunda) Say(all, "!donate 3g", "Thrunk Ironjaw") Wait(300, all)
  for _, p in ipairs(all) do p.on = true end Say(all, "!donate 4g", "Thrunk Ironjaw") Say(all, "!donate 4g", "Thrunk Ironjaw") Wait(5, all)
  brunda.Login() Wait(120, all)
  local want = "Thrunk 1g Bank tab, Thrunk 2g Bank tab, Thrunk 3g Bank tab, Thrunk 4g Bank tab, Thrunk 4g Bank tab"
  for _, p in ipairs(all) do Is(Gifts(p), want) Is(#p.ns.Guild().gifts, 5) end
  for _, p in ipairs(all) do p.all = 0 p.Login() end Wait(60, all)
  for _, p in ipairs(all) do Is(p.all, 1, "they all have the same") Is(Gifts(p), want) end
end)

Test("!donate and !donated are one, also when each of you only saw one", function()
  local dorla, mirelle, brunda, all = Guild()
  brunda.on = false Say(all, "!donate 5g", "Thrunk Ironjaw") Wait(3600, all)
  brunda.on, dorla.on, mirelle.on = true, false, false Say(all, "!donated Thrunk 5g", "Dorla Fernhollow") Wait(60, all)
  dorla.on, mirelle.on = true, true dorla.Login() Wait(60, all)
  for _, p in ipairs(all) do
    Is(Gifts(p), "Thrunk 5g Bank tab") local gift = p.ns.Guild().gifts[1]
    Is(#p.ns.Guild().gifts, 1) Is(gift.by, nil) Is(gift.both - gift.t, 3600)
  end
  for _, p in ipairs(all) do p.all = 0 p.Login() end Wait(60, all)
  for _, p in ipairs(all) do Is(p.all, 1) end
end)

Test("what you change gets to the others, if you can edit the guild info", function()
  local dorla, mirelle, brunda, all = Guild()
  Say(all, "!donate 5g", "Thrunk Ironjaw") Say(all, "!donate 7g", "Thrunk Ironjaw") Wait(60, all)
  mirelle.on = false dorla.ns.CancelGift(dorla.ns.Gifts()[1]) Wait(30, all)
  Is(Gifts(brunda), "Thrunk 5g Bank tab, Thrunk 7g Bank tab off") Is(Gifts(mirelle), "Thrunk 5g Bank tab, Thrunk 7g Bank tab")
  mirelle.on = true mirelle.Login() Wait(60, all) Is(Gifts(mirelle), Gifts(brunda))
  mirelle.ns.CancelGift(mirelle.ns.Gifts()[1]) Wait(30, all) for _, p in ipairs(all) do Is(Gifts(p), "Thrunk 5g Bank tab, Thrunk 7g Bank tab") end
  -- somebody who can't edit it doesn't change anything for you
  brunda.ns.CancelGift(brunda.ns.Gifts()[2]) Wait(30, all) Is(Gifts(dorla), "Thrunk 5g Bank tab, Thrunk 7g Bank tab")
end)

Test("what somebody saw in the guild bank", function()
  local dorla, mirelle, brunda, all = Guild()
  local function Log(...) for _, p in ipairs(all) do p.W.Log(...) end end
  Log("deposit", "Thrunk Ironjaw", RUNE, 20) Log("deposit", "Thrunk Ironjaw", FLASK, 1) Log("withdraw", "Mirelle Dawn", RUNE, 20) Wait(3600, all)
  Log("deposit", "Mirelle Dawn", RUNE, 30) Wait(10, all)
  dorla.W.Bank(true) Wait(60, all)
  for _, p in ipairs(all) do Is(Gifts(p), "Mirelle 10x14047 Feast bank, Thrunk 20x14047 Feast bank") end
  Is(#brunda.ns.Guild().told, 2, "not what no goal asks for") Is(next(brunda.ns.Guild().log[1] or {}), nil)
  Wait(5400, all) for _, p in ipairs(all) do p.all = 0 end brunda.W.Bank(true) Wait(60, all)
  Is(Gifts(brunda), Gifts(dorla)) Is(#brunda.ns.Guild().told, 0) Is(#brunda.ns.Guild().log[1], 4)
  for _, p in ipairs(all) do p.Login() end Wait(60, all) for _, p in ipairs(all) do Is(Gifts(p), Gifts(dorla)) end
end)

Test("a new one gets what people gave for deleted goals as well", function()
  local dorla, mirelle, brunda, all = Guild()
  Say(all, "!donate 20 runecloth", "Thrunk Ironjaw") Wait(60, all)
  dorla.ns.DeleteGoal(dorla.ns.Goals()[2]) for _, p in ipairs(all) do p.W.info = dorla.ns.WholeInfo() p.W.Fire("GUILD_ROSTER_UPDATE") end
  Wait(60, all) for _, p in ipairs(all) do p.env.C_GuildInfo.GuildRoster() end Wait(5, all) Is(#mirelle.ns.OpenGoals(), 1)
  local thrunk = Person("Thrunk Ironjaw", function(w) w.info, w.now = dorla.W.info, dorla.W.now end)
  all[4] = thrunk Is(#thrunk.ns.Goals(), 0) Wait(60, all) Is(#thrunk.ns.OpenGoals(), 1)
  Is(Gifts(thrunk), "Thrunk 20x14047") Is(thrunk.ns.FindGoal(2).over ~= nil, true) Is(thrunk.ns.FindGoal(2).items[RUNE], 200)
end)

Test("nonsense in a hidden message does nothing", function()
  Reset() local goal = Goal("Bank tab", 100) Save() W.Say("!donate 5g") local before = Rows(goal)
  local function Hidden(t) W.Hidden("7:1:1:" .. ns.Pack(t), "Brunda Oak") W.Advance(30) end
  W.Hidden("hello", "Brunda Oak") W.Hidden("1:1:1:zz", "Brunda Oak") W.Hidden("1:1:2:" .. ns.Pack({ ask = {} }), "Brunda Oak")
  Hidden({}) Hidden({ books = 5 }) Hidden({ books = { goals = {}, gifts = { 1, "x" }, told = {} } }) Hidden({ ask = { x = "y" } })
  Hidden({ books = { goals = { { id = 1 }, { id = 2, day = 1, items = { a = "b" }, order = { {} } } }, gifts = { { t = W.now, who = "Brunda Oak" }, { t = W.now + 90000, who = "Brunda Oak", copper = 5 },
    { t = W.now, who = 5, copper = 5 }, { t = W.now, who = "Brunda Oak", copper = -5 } },
    told = { { t = W.now, who = "Brunda Oak", copper = 5, goal = 2 }, { tab = 1, net = 5, t = W.now, who = "Brunda Oak", qty = 5 } } } })
  Is(Rows(goal), before) Is(#ns.Guild().gifts, 1) Is(#ns.Guild().told, 0)
  W.secret = "hidden" W.Fire("CHAT_MSG_ADDON", "SGG", W.secret, "GUILD", W.secret, W.secret) W.secret = nil
end)

Test("hidden messages wait for the end of the boss fight, and give up when the game doesn't send them", function()
  Reset() local goal = Goal("Bank tab", 100) Save() W.Say("!donate 5g") W.Advance(60) W.sent = {}
  W.secret = "hidden" ns.CancelGift(ns.GiftsOf(goal)[1]) W.Advance(60) Is(#W.sent, 0)
  W.secret = nil W.Advance(20) Is(#W.sent > 0, true) W.sent, W.busy = {}, true
  ns.CancelGift(ns.GiftsOf(goal)[1]) W.Advance(30) W.busy = nil W.Advance(10) local n = #W.sent Is(n > 0, true)
  W.busy = true ns.CancelGift(ns.GiftsOf(goal)[1]) W.Advance(300) W.busy = nil W.Advance(60) Is(#W.sent, n)
end)

Test("merging a backup adds what you don't have", function()
  Reset() local raid = Busy() ns.Guild().canEdit = true
  W.Bank(true) W.Log("deposit", "Brunda Oak", GOLD, 30000) W.Advance(6) W.Bank(false)
  local old = ns.BackupText("Test Guild") local all = ns.BackupText() local before = Books()
  local function Merge(text) On("Merge"):Click() W.prints = {} W.Answer(text) end
  OpenSettings() Merge(old) Is(W.popup, nil) Is(W.prints[1]:find("You have all of that already.", 1, true) ~= nil, true) Is(Books(), before)
  -- somebody else's has one more, and one less
  W.Advance(600) W.Say("!donate 9g for the tab", "Thrunk Ironjaw") W.Say("!donate 8g for the tab", "Thrunk Ironjaw") W.Advance(1)
  local theirs = ns.BackupText("Test Guild")
  ns.PutBack(ns.ReadBackup(old)) ns.db.undo = {} W.Say("!donate 9g for the tab", "Thrunk Ironjaw") W.Advance(600) W.Say("!donate 1g for the tab") W.Advance(1)
  before = Books() Merge(theirs) Is(W.popup.text, "New donations: 1 from chat\nAdd them?") Is(Books(), before, "it only asks") W.Answer() W.Advance(1)
  Is(#ns.Guild().gifts, 7) On("Undo"):Click() W.Answer() W.Advance(1) Is(#ns.Guild().gifts, 6)
  Merge(all) Is(W.popup, nil)
  Merge("nope") Is(W.prints[1]:find("not a whole backup", 1, true) ~= nil, true)
  W.guild = "Other Guild" C_GuildInfo.GuildRoster() W.Advance(1) local other = ns.BackupText("Other Guild") W.guild = nil W.Advance(1)
  Merge(other) Is(W.prints[1]:find("another guild", 1, true) ~= nil, true)
  ns.Guild().canEdit = nil W.canEdit = false OpenSettings() Is(pcall(On, "Merge"), false) On("Restore")
end)

Test("where a backup says something else you pick", function()
  Reset() local tab, feast = Goal("Bank tab", 100), Goal("Feast", 50) Save()
  W.Say("!donate 5g bank") W.Say("!donate 3g feast", "Brunda Oak") W.Advance(60) local theirs = ns.BackupText("Test Guild") W.Advance(600)
  ns.CancelGift(ns.GiftsOf(tab)[1]) ns.Assign(ns.GiftsOf(feast)[1], tab) W.Advance(600)
  local function Merge() OpenSettings() On("Merge"):Click() W.Answer(theirs) end
  Merge() Is(W.popup.text, "New donations: none\n\nThe backup has these differently:\nMirelle Dawn, 5g: not cancelled\nBrunda Oak, 3g: for Feast")
  W.Answer() W.Advance(1) Is(ns.Given(tab, GOLD), 30000) Is(ns.Given(feast, GOLD), 0)
  Merge() W.Answer(nil, true) W.Advance(1) tab, feast = unpack(ns.Goals()) Is(ns.Given(tab, GOLD), 50000) Is(ns.Given(feast, GOLD), 30000)
  On("Undo"):Click() W.Answer() W.Advance(1) tab, feast = unpack(ns.Goals()) Is(ns.Given(tab, GOLD), 30000) Is(ns.Given(feast, GOLD), 0)
end)

Test("everything comes back too", function()
  Reset() Busy()
  W.guild = "Other Guild" W.info = "Hi" C_GuildInfo.GuildRoster() W.Advance(1) Goal("Feast", 20) Save()
  ns.db.settings.minimap.pos = 90
  local before = Books()
  OpenSettings() On("Everything"):Click() Is(Sees("All guilds and your settings."), true)
  On("Copy backup"):Click() local text = W.popup.box.text
  ns.NewGoal().name = "Later" ns.Changed() ns.db.guilds["Test Guild"] = nil ns.db.settings.minimap.pos = 10
  local minimap, after = ns.db.settings.minimap, Books()
  Is(ns.ReadBackup(text).all.debug, nil)
  On("Restore"):Click() W.Answer(text) Is(W.popup.text:match("^Everything goes back") ~= nil, true) W.Answer() W.Advance(1)
  Is(Books(ns.Guild()), Books(ns.db.guilds["Other Guild"])) Is(#ns.db.guilds["Test Guild"].gifts, 4)
  Is(ns.db.settings.minimap, minimap) Is(minimap.pos, 90)
  W.guild = nil C_GuildInfo.GuildRoster() W.Advance(1)
  On("Undo"):Click() W.Answer() Is(#ns.Guild().gifts, 0) Is(minimap.pos, 10)
  Is(#before > #after, true)
end)

Test("old guild chat lines you click", function()
  Reset() W.club = 1 local tab = Goal("Bank tab", 100) Save() W.Advance(20 * 3600)
  W.Old(W.now - 7200, "Thrunk Ironjaw", { fromDiscord = false, userID = 7, type = 0, lastOnlineName = "Bruno Ashdown" }) W.Old(W.now - 3600, nil, { fromDiscord = true, type = 0, lastOnlineName = "Brunda Oak" })
  W.Old(W.now - 1800, nil, { fromDiscord = true, type = 2, globalName = "|Kz3|k" }) W.Old(W.now, "Mirelle Dawn")
  W.server[1].content = "|Kw1|k" W.Say("!donate 50s", "Mirelle Dawn") W.Advance(1)
  ns.db.settings.debug = true Open("debug")
  local function Lines()
    local rows = {}
    for _, f in ipairs(W.frames) do if f.item and f.item.words and f:IsVisible() then rows[#rows + 1] = f end end
    return rows
  end
  local function Said()
    local texts = {}
    for i, row in ipairs(Lines()) do texts[i] = ("%s, %s, %s, %s"):format(row.when.text, row.name.text, row.words.text, row.gave.text) end
    return table.concat(texts, "\n")
  end
  local function Box() for _, f in ipairs(W.frames) do if f.template == "InputBoxTemplate" and f:IsVisible() and f.parent.item and f.parent.item.words then return f end end end
  Is(Said(), "Dec 30, 20:00, Mirelle Dawn, |Kw4|k, |cff59d95c50s|r\nDec 30, 19:30, |Kz3|k, |Kw3|k, |cff59d95c|r\n"
    .. "Dec 30, 19:00, Brunda Oak, |Kw2|k, |cff59d95c|r\nDec 30, 18:00, Thrunk Ironjaw, |Kw1|k, |cff59d95c|r")
  Is(On("Add").enabled, false) Is(Box(), nil)
  local function Type(row, text) Lines()[row]:Click() W.Advance(0.5) Box():Type(text) Box():Enter() W.Advance(0.5) end
  Type(3, "hm") Is(Sees("Don't know that item, shift-click it."), true) Is(#ns.Gifts(), 1)
  Box():Type("5g") On("Add"):Click() W.Advance(0.5) Is(Sees("Added. Undo is in the settings."), true) Is(Box(), nil)
  Is(Lines()[3].gave.text, "|cff59d95c5g|r") Is(ns.Given(tab, GOLD), 55000) Is(ns.Gifts()[2].who, "Brunda Oak") Is(date("%H:%M", ns.Gifts()[2].t), "19:00")
  -- the same one twice, one for somebody else, and one without a name
  Type(3, "5g") Is(Sees("You have that one already."), true) Is(ns.Given(tab, GOLD), 55000)
  Type(4, "Mirelle Dawn 2g") Is(ns.Given(tab, GOLD), 75000) Is(ns.Gifts()[3].who, "Mirelle Dawn") Is(ns.Gifts()[3].gift.by, "Thrunk Ironjaw") Is(Lines()[4].gave.text, "|cff59d95c2g|r")
  Type(2, "3g") Is(Sees("Put the name in front"), true) Type(2, "Brunda Oak 3g") Is(ns.Given(tab, GOLD), 105000)
  -- a shift-clicked item goes in the box
  Lines()[1]:Click() W.Advance(0.5) ChatFrameUtil.InsertLink(W.Link(RUNE)) W.Advance(0.5) Is(Box().text, "Runecloth")
  -- back on the page nothing is picked
  ns.ShowPage("goals") ns.ShowPage("debug") W.Advance(0.5) Is(Box(), nil) Is(On("Add").enabled, false) Is(#Lines(), 4)
  -- two in the same minute, each at its own line
  W.Say("!donate 1g", "Thrunk Ironjaw") W.Old(W.now, "Thrunk Ironjaw") W.Advance(24) W.Say("!donate 9g", "Thrunk Ironjaw") W.Old(W.now, "Thrunk Ironjaw")
  W.old = { unpack(W.server) } ns.Changed() W.Advance(0.5) Is(Lines()[1].gave.text, "|cff59d95c9g|r") Is(Lines()[2].gave.text, "|cff59d95c1g|r")
  -- a new line while it's open, and a boss fight
  W.Old(W.now, "Brunda Oak") W.old, W.clubLines = { unpack(W.server) }, { [W.server[7].messageId] = W.server[7] } W.Fire("CLUB_MESSAGE_ADDED", 1, 1, W.server[7].messageId) W.Advance(0.5) Is(#Lines(), 7)
  W.secret = "hidden" ns.Changed() W.Advance(0.5) Is(#Lines(), 0)
  -- who can't edit the guild info can only read it
  W.secret = nil W.canEdit, ns.Guild().canEdit = false, nil ns.Changed() W.Advance(0.5) Is(#Lines(), 7) Lines()[1]:Click() W.Advance(0.5)
  Is(Box(), nil) Is(pcall(On, "Add"), false)
end)

Test("one from old guild chat and the same one somebody heard are one", function()
  local dorla, mirelle, brunda, all = Guild()
  Wait(3600 * 20, all) dorla.on, brunda.on = false, false Say(all, "!donate 5g", "Thrunk Ironjaw") Wait(3600, all)
  Say(all, "!donate 5g", "Thrunk Ironjaw") Wait(600, all)
  dorla.on = true
  for _, ago in ipairs({ 4200, 600 }) do Is(dorla.ns.AddOldGift({ who = "Thrunk Ironjaw", t = dorla.W.now - ago }, "5g"), nil) end
  Is(Gifts(dorla), "Thrunk 5g Bank tab, Thrunk 5g Bank tab")
  dorla.Login() Wait(60, all) brunda.on = true brunda.Login() Wait(60, all)
  for _, p in ipairs(all) do
    Is(Gifts(p), "Thrunk 5g Bank tab, Thrunk 5g Bank tab") p.all = 0 p.Login()
  end
  Wait(60, all) for _, p in ipairs(all) do Is(p.all, 1, "they all have the same") end
end)

Test("every button and tab says what it does", function()
  Reset(function() W.tabs = 0 end) Goal("Raid", nil, { [FLASK] = 5 }) Goal("Cloth", nil, { [RUNE] = 5 }) Open()
  W.Say("!donate 2 flask of the titans") W.Say("!donate 5g") W.Advance(1)
  local function All()
    W.Advance(1)
    for _, f in ipairs(W.frames) do
      if f.template == "UIPanelButtonTemplate" and f:IsVisible() then
        W.tip = "" assert(f.scripts.OnEnter, "no tooltip: " .. f:GetText()) f:Run("OnEnter")
        Is(#W.tip > 5 and #W.tip < 75, true, f:GetText() .. ": " .. W.tip)
      end
    end
  end
  All() On("Add donation manually"):Click() All() On("Cancel"):Click() All() On("Edit"):Click() All()
  Unassigned():Click() All() On("Assign"):Click() W.menu.Pick("Cloth") All()
  ns.db.settings.debug = true
  for _, page in ipairs({ "report", "info", "debug" }) do Open(page) All() end
end)

Test("the chat lines in the how-to work", function()
  Reset() local raid, tab = Goal("Raid", nil, { [RUNE] = 200 }), Goal("New bank tab", 100) Open()
  local heard = {}
  for _, t in ipairs({ unpack(W.strings) }) do
    local line = t:IsVisible() and t.text:match("^|cff40ff40(!donate.+)|r$")
    if line then heard[#heard + 1] = line .. " = " .. Heard(line, "Brunda Oak") end
  end
  Is(table.concat(heard, "\n"), "!donate 5g = Brunda Oak: 5g\n!donate 20x[Runecloth] = Brunda Oak: 20 14047\n"
    .. "!donate [Runecloth] 5g = Brunda Oak: 1 14047, 5g\n!donated Roguey Roguerson 5g = Roguey Roguerson: 5g")
  Is(#ns.GiftsOf(nil), 0) Is(ns.Given(tab, GOLD), 150000) Is(ns.Given(raid, RUNE), 21)
end)

Test("a guild without a bank", function()
  Reset(function() W.tabs = 0 end)
  local raid, tab = Goal("Raid", nil, { [RUNE] = 200 }), Goal("New bank tab", 100) Open()
  Is(Sees("No guild bank yet?"), true) Is(Sees("No bank?"), true)
  local function Is1(rows) Is(Rows(tab), rows) end
  -- they say it, and whoever got it says it too
  W.Say("!donate 5g") Is1("Mirelle 5g") Is(ns.Given(tab, GOLD), 50000) Is(ns.GiftsOf(tab)[1].has, nil)
  W.Advance(3 * 86400) W.Say("!donated mirelle 5g", "Dorla Fernhollow") Is1("Mirelle 5g ok") Is(ns.Given(tab, GOLD), 50000)
  Is(ns.GiftsOf(tab)[1].has, "Dorla Fernhollow")
  -- once more is another one. the other way around, and only the same amount
  W.Say("!donated mirelle 5g", "Dorla Fernhollow") Is1("Mirelle 5g ok, Mirelle 5g ok")
  W.Advance(600) W.Say("!donate 5g") Is1("Mirelle 5g ok, Mirelle 5g ok") W.Say("!donate 5g") Is1("Mirelle 5g, Mirelle 5g ok, Mirelle 5g ok")
  W.Say("!donated mirelle 4g", "Dorla Fernhollow") Is(ns.Given(tab, GOLD), 190000)
  -- they can say who they gave it to. it gets a check mark when that one says so as well
  W.Say("!donate 20x runecloth to thrunk", "Brunda Oak")
  Is(Rows(raid), "Brunda 20 14047") Is(ns.GiftsOf(raid)[1].has, "Thrunk Ironjaw")
  W.Say("!donated brunda 20x runecloth", "Thrunk Ironjaw") Is(Rows(raid), "Brunda 20 14047 ok")
  W.Say("!donated Olga Farwalker 7x runecloth to Brunda Oak", "Thrunk Ironjaw") Is(ns.GiftsOf(raid)[1].has, "Brunda Oak")
  Is(ns.GiftsOf(raid)[1].who, "Olga Farwalker") Is(Rows(raid), "Olga 7 14047 ok, Brunda 20 14047 ok")
  -- to a goal isn't to somebody
  W.Say("!donate 1g to the bank tab") Is(Last().goal, tab.id) Is(Last().has, nil) Is(Last().copper, 10000)
  W.Say("!donate 1g to Dorla Fernhollow bank tab") Is(Last().goal, tab.id) Is(Last().has, "Dorla Fernhollow")
  for _, f in ipairs(W.frames) do if f:IsVisible() and type(f.item) == "table" and f.item.who then f:Run("OnEnter") end end
end)

Test("who has it stops when it's in the bank, and nothing counts twice", function()
  Reset(function() W.tabs = 0 end)
  local raid, tab = Goal("Raid", nil, { [RUNE] = 200 }), Goal("New bank tab", 100)
  W.Say("!donated mirelle 20x runecloth 5g", "Dorla Fernhollow") W.Say("!donated brunda 30x runecloth", "Dorla Fernhollow")
  W.Say("!donate 15x runecloth", "Thrunk Ironjaw")
  Is(ns.Given(raid, RUNE), 65) Is(ns.Given(tab, GOLD), 50000)
  -- weeks later there's a bank, and she puts it in
  W.Advance(40 * 86400) W.tabs = 1 W.Bank(true)
  W.Log("deposit", "Dorla Fernhollow", RUNE, 20) W.Advance(6)
  Is(Rows(raid), "Thrunk 15 14047, Brunda 30 14047 ok, Mirelle 20 14047 ok")
  Is(ns.GiftsOf(raid)[2].has, "Dorla Fernhollow") Is(ns.GiftsOf(raid)[3].has, nil)
  W.Log("deposit", "Dorla Fernhollow", RUNE, 30) W.Log("deposit", "Dorla Fernhollow", GOLD, 50000)
  W.Log("deposit", "Thrunk Ironjaw", RUNE, 15) W.Advance(6)
  Is(Rows(raid), "Thrunk 15 14047 ok, Brunda 30 14047 ok, Mirelle 20 14047 ok") Is(ns.Given(raid, RUNE), 65)
  Is(Rows(tab), "Mirelle 5g ok") Is(ns.GiftsOf(tab)[1].has, nil) Is(ns.GiftsOf(raid)[2].has, nil)
  Open() Is(Sees("No guild bank yet?"), false) Is(Sees("Put gold or items in the guild bank."), true)
  -- from now on it has to be in the bank
  W.Say("!donated mirelle 1g", "Dorla Fernhollow") Is(Rows(tab), "Mirelle 1g, Mirelle 5g ok") Is(ns.GiftsOf(tab)[1].has, nil)
  -- somewhere else the game may not know the tabs
  W.Bank(false) W.tabs = 0 Login() Open() Is(Sees("No guild bank yet?"), false)
end)

Test("saying who has it by hand", function()
  Reset(function() W.tabs = 0 end)
  local tab = Goal("New bank tab", 100) Save() ns.ShowPage("goals") Open()
  local function Hold(text)
    for i = #W.frames, 1, -1 do
      local f = W.frames[i]
      if f.hold and f:IsVisible() and f.hold:IsVisible() and f.has:GetText() == text then return f.hold:Click() end
    end
    error("nobody " .. text)
  end
  W.Say("!donate 5g") W.Advance(1) Is(#Boxes(), 0)
  Hold("Who has it?") W.Advance(1) Is(#Boxes(), 1) Is(W.focus:GetText(), "Dorla Fernhollow") Is(W.focus.marked, true)
  W.Say("!donate 2g", "Brunda Oak") W.Advance(1)
  W.focus:Keys("thr") W.focus:Enter() W.Advance(1)
  Is(#Boxes(), 0) Is(Sees("Thrunk Ironjaw has it"), true) Is(Rows(tab), "Brunda 2g, Mirelle 5g ok") Is(#W.posted, 0)
  Hold("Thrunk Ironjaw has it") W.Advance(1) W.focus:Type("") W.focus:Enter() W.Advance(1)
  Is(Rows(tab), "Brunda 2g, Mirelle 5g") Is(Sees("Ironjaw has it"), false)
  Hold("Who has it?") W.Advance(1) W.focus:ClearFocus() W.Advance(1) Is(#Boxes(), 0) Is(Rows(tab), "Brunda 2g, Mirelle 5g")
  -- and if they say it in chat after that it's still the same one
  Hold("Who has it?") W.Advance(1) W.focus:Enter() W.Say("!donated mirelle 5g", "Thrunk Ironjaw")
  Is(Rows(tab), "Brunda 2g, Mirelle 5g ok") Is(ns.GiftsOf(tab)[2].has, "Thrunk Ironjaw")
  -- with a bank there's none of that
  W.tabs = 1 W.Say("!donate 3g") W.Advance(1) Is(ns.GiftsOf(tab)[1].out, nil)
end)

Test("a donation by hand is said in guild chat", function()
  Reset()
  local raid, tab, feast = Goal("Raid", nil, { [RUNE] = 200, [2589] = 20 }), Goal("New bank tab", 100), Goal("Raid feast", 50)
  local guild = ns.Guild()
  local function Said(line, goal, who, text, has)
    local n = #guild.gifts
    Is(ns.AddGift(goal, who, text, has), true) W.Advance(1)
    Is(W.posted[#W.posted], line) local mine = #guild.gifts - n
    -- somebody else's addon hears the same
    local gifts = { unpack(guild.gifts, n + 1) }
    for _ = 1, mine do table.remove(guild.gifts) end
    W.Say(line, "Thrunk Ironjaw") Is(#guild.gifts, n + mine, "as many for them")
    for i, g in ipairs(gifts) do
      local theirs = guild.gifts[n + i]
      for _, k in ipairs({ "who", "item", "qty", "copper", "goal" }) do Is(theirs[k], g[k], line .. ", " .. k) end
      theirs.cancelled = 1
    end
  end
  Said("!donated Olga Farwalker 20x" .. W.Link(RUNE), raid, "Olga Farwalker", "20x runecloth")
  Said("!donated Brunda Oak " .. W.Link(RUNE), raid, "brunda oak", "runecloth")
  Said("!donated Brunda Oak 1g50s bank", tab, "Brunda Oak", "1.5g")
  Said("!donated Brunda Oak 2g raid", feast, "Brunda Oak", "2g")
  Said("!donated Brunda Oak 20x" .. W.Link(2589) .. " 5x" .. W.Link(RUNE) .. " 2g feast", feast, "Brunda Oak", "20x linen 5x runecloth 2g")
  local n, many = #W.posted, #guild.gifts
  W.Link = (function(link) return function(id) return link(id):gsub("|h%[", (":1"):rep(40) .. "|h[") end end)(W.Link)
  ns.AddGift(raid, "Mirelle Dawn", "20x linen 5x runecloth") Is(#W.posted, n + 1, "one at a time") W.Advance(1)
  Is(#W.posted, n + 2) W.Advance(1) Is(#W.posted, n + 2) Is(#guild.gifts, many + 2)
  -- the game can change the line a bit
  W.Heard = function(line) return line .. " :)" end ns.AddGift(tab, "Mirelle Dawn", "9g") W.Advance(1) Is(#guild.gifts, many + 3)
  W.Heard = nil
  -- the same line again is another one, and so is one you type yourself
  ns.AddGift(tab, "Mirelle Dawn", "9g") W.Advance(1) Is(#guild.gifts, many + 4)
  W.Say(W.posted[#W.posted], "Dorla Fernhollow") Is(#guild.gifts, many + 5) Is(ns.db.tests.post.ok, true)
  W.tabs = 0 guild.log = {} ns.AddGift(tab, "Dorla Fernhollow", "1g", "Dorla Fernhollow") W.Advance(1)
  Is(W.posted[#W.posted], "!donate 1g bank to Dorla Fernhollow")
end)

Test("when the game doesn't let us say it, it's in the chat box", function()
  Reset(function() W.mute = true end)
  local tab = Goal("New bank tab", 100) local gifts = ns.Guild().gifts
  ns.AddGift(tab, "Mirelle Dawn", "5g") W.Advance(3) Is(W.chatbox, nil) W.typing = {} W.Advance(2) Is(W.chatbox, nil)
  W.typing = nil W.Advance(5) Is(W.chatbox, "/g !donated Mirelle Dawn 5g") Is(ns.db.tests.post.ok, false)
  W.Say("!donated Mirelle Dawn 5g", "Dorla Fernhollow") Is(#gifts, 1)
  -- next time right away. one you never send doesn't get in the way, and when you send it after all it's still the same
  ns.AddGift(tab, "Brunda Oak", "2g") Is(W.chatbox, "/g !donated Brunda Oak 2g")
  ns.AddGift(tab, "Brunda Oak", "3g") Is(W.chatbox, "/g !donated Brunda Oak 3g") Is(#gifts, 3)
  W.Say("!donated Brunda Oak 2g", "Dorla Fernhollow") W.Say("!donated Brunda Oak 3g", "Dorla Fernhollow") Is(#gifts, 3)
  Is(ns.db.tests.post.ok, false) Is(ns.Given(tab, GOLD), 100000)
end)

Test("adding one they said already counts once", function()
  Reset()
  local tab = Goal("New bank tab", 100) Save() ns.ShowPage("goals") Open()
  W.Say("!donate 5g") On("Add donation manually"):Click() W.Advance(1)
  local who, what = unpack(Boxes()) Is(#Boxes(), 2)
  who:Keys("mirelle") who:Enter() what:Type("5g") what:Enter() W.Advance(1)
  Is(Rows(tab), "Mirelle 5g") Is(Sees("so it counts once"), true)
  who:Keys("mirelle") who:Enter() what:Type("5g") what:Enter() W.Advance(1) Is(Rows(tab), "Mirelle 5g, Mirelle 5g") Is(Sees("so it counts once"), false)
  -- without a bank there's also who has it, and that's you if you don't say anything
  W.tabs = 0 ns.Refresh() W.Advance(1) On("Close"):Click() W.Advance(1) On("Add donation manually"):Click() W.Advance(1)
  local who, what, has = unpack(Boxes()) Is(#Boxes(), 3) Is(has:GetText(), "Dorla Fernhollow")
  who:Type("Olga Farwalker") what:Type("2g") what:Enter() W.Advance(1)
  Is(ns.GiftsOf(tab)[1].has, "Dorla Fernhollow") Is(W.posted[#W.posted], "!donated Olga Farwalker 2g")
  who:Type("Olga Farwalker") what:Type("3g") has:Keys("bru") has:Enter() Is(W.focus, has) has:Enter() W.Advance(1)
  Is(ns.GiftsOf(tab)[1].has, "Brunda Oak") Is(W.posted[#W.posted], "!donated Olga Farwalker 3g to Brunda Oak")
end)

Test("unassigned, and assigning it to a goal", function()
  Reset()
  local tab, feast = Goal("Bank tab", 100), Goal("Raid feast", 50, { [2589] = 20 })
  Open() Is(Unassigned(), nil)
  W.Say("!donate 5g") W.Say("!donate my old boots") W.Say("!donate 5x linen")
  W.Bank(true) W.Log("deposit", "Brunda Oak", GOLD, 30000) W.Log("deposit", "Brunda Oak", 2840, 7) W.Advance(6)
  Is(Rows(tab), "") Is(Rows(feast), "Mirelle 5 2589") Is(Rows(nil), "Brunda 3g ok, Mirelle 1 nil, Mirelle 5g")
  Is(Sees("3 to assign"), true) Is(pcall(On, "Assign"), false)
  Unassigned():Click() W.Advance(1) Is(#Boxes(), 0) Is(pcall(On, "Add donation"), false) Is(pcall(On, "Edit"), false)
  -- the last button is the oldest one
  On("Assign"):Click() Is(table.concat(W.menu.says, ", "), "Assign to, Bank tab, Raid feast")
  W.menu.Pick("Raid feast") W.Advance(1)
  Is(Rows(feast), "Mirelle 5 2589, Mirelle 5g") Is(ns.Given(feast, GOLD), 50000)
  On("Assign"):Click() W.menu.Pick("Bank tab") W.Advance(1)
  On("Assign"):Click() W.menu.Pick("Bank tab") W.Advance(1)
  Is(Rows(nil), "") Is(Rows(tab), "Brunda 3g ok, Mirelle 1 nil") Is(ns.Given(tab, GOLD), 30000)
  Is(Unassigned(), nil)
  -- it's still there later, and only what was picked moves
  W.Bank(false) Save() Login() W.Bank(true) Is(Rows(tab), "Brunda 3g ok, Mirelle 1 nil")
  W.Log("deposit", "Brunda Oak", GOLD, 10000) W.Advance(6) Is(Rows(nil), "Brunda 1g ok") Is(ns.Given(tab, GOLD), 30000)
  -- when it gets there by itself there's Cancel. otherwise Undo, and it's unassigned again
  Open() On("Undo"):Click() W.Advance(1) Is(Rows(tab), "Brunda 3g ok")
  On("Undo"):Click() W.Advance(1) Is(Rows(tab), "") Is(Rows(nil), "Brunda 4g ok, Mirelle 1 nil") Is(ns.Given(tab, GOLD), 0)
  Is(ns.Guild().gifts[2].assigned, nil) Is(ns.Guild().gifts[2].cancelled, nil)
end)

Test("a second goal for gold doesn't change what was given before it", function()
  Reset()
  local tab = Goal("Bank tab", 100) W.Advance(600)
  W.Bank(true) W.Log("deposit", "Brunda Oak", GOLD, 30000) W.Advance(600) W.Say("!donate 5g") W.Advance(600)
  Is(Rows(tab), "Mirelle 5g, Brunda 3g ok")
  local feast = Goal("Raid feast", 50) Is(Rows(tab), "Mirelle 5g, Brunda 3g ok") Is(Rows(nil), "")
  W.Advance(600) W.Log("deposit", "Brunda Oak", GOLD, 20000) W.Advance(6)
  Is(Rows(tab), "Mirelle 5g, Brunda 3g ok") Is(Rows(nil), "Brunda 2g ok")
  ns.DeleteGoal(tab) Is(Rows(nil), "Brunda 2g ok, Mirelle 5g, Brunda 3g ok") W.Advance(60) W.Log("deposit", "Thrunk Ironjaw", GOLD, 10000) W.Advance(6)
  Is(Rows(feast), "Thrunk 1g ok")
end)

Test("you pick from the goals that ask for it, or from all of them if none does", function()
  Reset()
  Goal("Bank tab", 100) Goal("Raid", nil, { [2589] = 20 }) Goal("Cloth", nil, { [2589] = 50, [RUNE] = 50 }) Open()
  local function Offered()
    Unassigned():Click() W.Advance(1) On("Assign"):Click()
    return table.concat(W.menu.says, ", ")
  end
  W.Say("!donate 5g 3 runecloth") W.Advance(1) Is(Unassigned(), nil, "one goal each, so they go there")
  W.Say("!donate 5 linen cloth") W.Advance(1) Is(Offered(), "Assign to, Raid, Cloth")
  W.menu.Pick("Cloth") W.Advance(1) Is(Rows(ns.Guild().goals[3]), "Mirelle 5 2589, Mirelle 3 14047")
  W.Say("!donate 7 copper bar") W.Advance(1) Is(Offered(), "Assign to, Bank tab, Raid, Cloth")
  W.menu.Pick("Bank tab") W.Advance(1)
  W.Say("!donate my old boots") W.Advance(1) Is(Offered(), "Assign to, Bank tab, Raid, Cloth")
end)

Test("what was given first waits for the goal", function()
  Reset(function() W.tabs = 0 end)
  local tab = Goal("Bank tab", 100) Open()
  W.Say("!donate 2g") W.Say("!donate " .. W.Link(FLASK)) W.Advance(1)
  Is(Rows(tab), "Mirelle 2g") Is(Rows(nil), "Mirelle 1 13510")
  -- it goes to the new goal right away, and waits again when the goal is deleted
  local raid = ns.NewGoal() raid.name = "Raid" W.Advance(1) Is(Rows(nil), "Mirelle 1 13510")
  ns.AddItem(raid, FLASK, 5) W.Advance(1) Is(Rows(raid), "Mirelle 1 13510") Is(Sees("1 of 5"), true) Is(Unassigned(), nil)
  ns.DeleteGoal(raid) Is(#ns.Guild().goals, 1) Is(Rows(nil), "Mirelle 1 13510")
  raid = Goal("Raid", nil, { [FLASK] = 5 }) W.Advance(1) Is(Rows(nil), "") Is(Rows(raid), "Mirelle 1 13510")
  -- not again after you took it out
  for _, f in ipairs(W.frames) do if f:IsVisible() and f.item == raid then f:Click() break end end
  W.Advance(1) On("Undo"):Click() W.Advance(1) Is(Rows(nil), "Mirelle 1 13510")
  ns.DeleteGoal(raid) ns.BringBack({ raid }) Is(Rows(nil), "Mirelle 1 13510")
end)

Test("what waits goes to a goal that asks for it later on, if it's the only one", function()
  Reset() local raid = Goal("Raid", nil, { [FLASK] = 5 }) Open()
  W.Say("!donate 5 linen cloth") W.Say("!donate 2 wool cloth") W.Advance(1) Is(Rows(nil), "Mirelle 2 2592, Mirelle 5 2589")
  ns.AddItem(raid, 2589, 20) Is(Rows(raid), "Mirelle 5 2589")
  raid.items[2589] = nil ns.Changed() Is(Rows(raid), "", "you changed your mind") Is(Rows(nil), "Mirelle 2 2592, Mirelle 5 2589")
  ns.AddItem(raid, 2589, 20) Is(Rows(raid), "Mirelle 5 2589")
  -- one from somebody else's addon, through the guild info
  Save()
  ns.TakeOver({ { name = "Raid", day = raid.day, items = CopyTable(raid.items) },
    { name = "Wool", day = ns.Today(), items = { [2592] = 10 } } }) ns.Changed()
  Is(Rows(ns.Guild().goals[2]), "Mirelle 2 2592") Is(Rows(nil), "")
  -- two that ask for it: it waits
  Goal("Cloth", nil, { [4306] = 10 }) local more = Goal("More", nil, { [4306] = 5 }) W.Say("!donate 3 silk cloth") Is(Rows(nil), "Mirelle 3 4306")
  Goal("Even more", nil, { [4306] = 5 }) Is(Rows(nil), "Mirelle 3 4306") Is(more.over, nil)
end)

Test("cancelling what's unassigned", function()
  Reset()
  Goal("Raid", nil, { [2589] = 20 })
  Open()
  W.Say("!donate my old boots") W.Say("!donate 5 linen for the raid") W.Advance(1)
  for _, page in ipairs({ "info", "debug", "goals" }) do Open(page) end
  Unassigned():Click() W.Advance(1)
  On("Cancel"):Click() W.Advance(1)
  Is(ns.Guild().gifts[1].cancelled ~= nil, true) Is(#ns.Guild().gifts, 2) Is(pcall(On, "Assign"), false)
  On("Undo"):Click() W.Advance(1)
  Is(ns.Guild().gifts[1].cancelled, nil) On("Assign")
  On("Cancel"):Click() W.Advance(1) assert(Unassigned(), "you can still undo it")
  Is(Sees("0 to assign"), true)
  for _, f in ipairs(W.frames) do if f:IsVisible() and type(f.item) == "table" and f.item.name == "Raid" then f:Click() break end end
  W.Advance(1) Is(Unassigned(), nil)
end)

Test("unassigned is only for who can edit the guild info", function()
  Reset(function() W.canEdit = false end)
  Goal("Raid", nil, { [2589] = 20 }) Open()
  W.Say("!donate 5g") W.Advance(1) Is(Rows(nil), "Mirelle 5g") Is(Unassigned(), nil) Is(Sees("Unassigned donations"), false)
  W.canEdit = true ns.Refresh() W.Advance(1) assert(Unassigned())
  Unassigned():Click() W.Advance(1) W.canEdit = false ns.Refresh() W.Advance(1)
  Is(Sees("Unassigned donations"), false) Is(Sees("Raid"), false, "nobody else has that one")
end)

Test("the leaderboard ranks each kind its own way", function()
  Reset()
  local tab, raid = Goal("Bank tab", 100, { [RUNE] = 100 }), Goal("Raid", nil, { [FLASK] = 5, [13454] = 20 })
  ns.NewGoal().name = "Later"
  Is(ns.Leaderboard():find("\n   nobody gave anything. sweating.\n", 1, true) ~= nil, true)
  Is(ns.Leaderboard():find("since", 1, true), nil)
  W.Say("!donate 10g", "Brunda Oak") W.Say("!donate 2g", "Brunda Oak") W.Say("!donate 5g50s") W.Say("!donate 99g")
  W.Say("!donate 8 flask of the titans", "Thrunk Ironjaw") -- three more than it needs
  W.Say("!donate 5 greater arcane elixir") W.Say("!donate 50 runecloth") W.Say("!donate 20 linen cloth", "Brunda Oak")
  ns.AddGift(tab, "Someone Else", "1g") W.Advance(1)
  for _, row in ipairs(ns.GiftsOf(tab)) do if row.copper == 990000 then ns.CancelGift(row) end end
  W.Say("!donate 30 silk cloth", "Brunda Oak") W.Say("!donate my old boots") W.Advance(1)
  Is(ns.Leaderboard(), table.concat({ "```",
    "          SWEATY GUILD GOALS",
    (" "):rep(math.floor((38 - #GetGuildInfo("player")) / 2)) .. GetGuildInfo("player"),
    "             LEADERBOARD",
    "          since " .. date("%b %d, %Y", W.now),
    ("="):rep(38),
    "            COLD HARD CASH",
    " 1 Brunda Oak                      12g",
    " 2 Mirelle Dawn                 5g 50s",
    " 3 Someone Else                     1g",
    " 4g 50s 1c and Someone passes Mirelle",
    ("-"):rep(38),
    "KEEPS US STOCKED (share of the goals)",
    " 1 Mirelle Dawn                    20%",
    " 2 Thrunk Ironjaw                  20%",
    ("-"):rep(38),
    "     GOODIES (more for the goals)",
    " 1 Mirelle Dawn               50 items",
    ("-"):rep(38),
    "               JACKPOT",
    "         10g from Brunda Oak",
    ("="):rep(38),
    "      LOOT PILE (not for a goal)",
    " 1 Brunda Oak                 50 items",
    ("="):rep(38),
    "ALL OF US          18g 50s + 113 items",
    "        keep juicein' the bank", "```" }, "\n"))
  local sheet, preview = ns.LeaderSheet()
  Is(sheet, "Name\tGold\tNeeded items\tShare of goals\tMore items\tGold (no goal)\tItems (no goal)\n"
    .. "Brunda Oak\t12.0000\t\t\t\t\t50\nMirelle Dawn\t5.5000\t5\t20.0%\t50\t\t\n"
    .. "Someone Else\t1.0000\t\t\t\t\t\nThrunk Ironjaw\t\t5\t20.0%\t\t\t")
  Is(preview:match("\n(Mir[^\n]*)"):gsub(" +", " "), "Mirelle Dawn 5.5000 5 20.0% 50 ")
  Is(ns.LeaderSheet(true):match("\n(Mir[^\n]*)"), "Mirelle Dawn,5.5000,5,20.0%,50,,")
end)

Test("the leaderboard only has what there's something to say about", function()
  local function Parts()
    local parts = {}
    for _, part in ipairs({ "COLD HARD CASH", "KEEPS US STOCKED", "GOODIES", "JACKPOT", "LOOT PILE" }) do
      if ns.Leaderboard():find(part, 1, true) then parts[#parts + 1] = part end
    end
    return table.concat(parts, ", ")
  end
  local function Row(n) for _, row in ipairs(ns.Gifts()) do if (row.copper or row.qty) == n then return row end end end
  Reset() local tab = Goal("Bank tab", 100)
  W.Say("!donate 10g", "Brunda Oak") W.Advance(1) Is(Parts(), "COLD HARD CASH")
  W.Say("!donate 7g") W.Advance(1) Is(Parts(), "COLD HARD CASH", "10g from Brunda is on top already")
  W.Say("!donate 4g") W.Advance(1) Is(Parts(), "COLD HARD CASH, JACKPOT")
  local raid = Goal("Raid", nil, { [FLASK] = 8 }) Is(Parts(), "COLD HARD CASH, JACKPOT")
  W.Say("!donate 1 flask of the titans") W.Advance(1) Is(Parts(), "COLD HARD CASH, KEEPS US STOCKED, JACKPOT")
  W.Say("!donate 30 silk cloth") W.Advance(1) Is(Parts(), "COLD HARD CASH, KEEPS US STOCKED, JACKPOT, LOOT PILE")
  ns.Assign(Row(30), tab) Is(Parts(), "COLD HARD CASH, KEEPS US STOCKED, GOODIES, JACKPOT")
  -- a goal that's deleted doesn't count any more, only if it had everything
  ns.DeleteGoal(raid) Is(Parts(), "COLD HARD CASH, GOODIES, JACKPOT, LOOT PILE")
  ns.BringBack(ns.LastDeleted()) raid.items[FLASK] = 1 ns.Changed() ns.DeleteGoal(raid)
  Is(Parts(), "COLD HARD CASH, KEEPS US STOCKED, GOODIES, JACKPOT")
  -- gold that waits is at the bottom, above the items
  ns.Assign(Row(100000), nil) ns.Assign(Row(30), nil)
  Is(Parts(), "COLD HARD CASH, KEEPS US STOCKED, JACKPOT, LOOT PILE")
  assert(ns.Leaderboard():find("LOOT PILE (not for a goal)\n 1 Brunda Oak                      10g\n" .. ("-"):rep(38)
    .. "\n 1 Mirelle Dawn               30 items\n=", 1, true), ns.Leaderboard())
end)

Test("the leaderboard counts a gift once, for who it's from", function()
  Reset() local tab = Goal("Bank tab", 100)
  W.Bank(true) W.Say("!donate 5g") W.Advance(60) W.Log("deposit", "Mirelle Dawn", "gold", 50000)
  ns.AddGift(tab, "Brunda Oak", "3g") W.Advance(60) W.Log("deposit", "Dorla Fernhollow", "gold", 30000) W.Advance(10)
  local board = ns.Leaderboard()
  assert(board:find(" 1 Mirelle Dawn                     5g", 1, true), board)
  assert(board:find(" 2 Brunda Oak                       3g", 1, true), board)
  assert(board:find("ALL OF US                           8g", 1, true), board)
  Is(board:find("Dorla", 1, true), nil)
end)

Test("a long leaderboard is still one Discord message", function()
  Reset() local tab = Goal("Bank tab", 100) Goal("Raid", nil, { [FLASK] = 500 })
  for i = 1, 90 do
    local who = ("Gärtner Nümmer%s%s"):format(string.char(97 + math.floor(i / 26)), string.char(97 + i % 26))
    ns.AddGift(tab, who, i .. "g")
    if i < 30 then ns.AddGift(tab, who, i .. " runecloth") ns.AddGift(ns.Guild().goals[2], who, "1 flask of the titans") end
  end
  local board = ns.Leaderboard()
  local long = select(2, board:gsub("[^\128-\191]", ""))
  Is(long <= 2000 and long > 1900, true, long)
  for line in board:gmatch("[^\n]+") do assert(select(2, line:gsub("[^\128-\191]", "")) <= 38, line) end
  assert(board:find("COLD HARD CASH\n 1 Gärtner", 1, true)) assert(board:find("    %+ %d+ more"))
  assert(board:find("KEEPS US STOCKED", 1, true)) assert(board:find("GOODIES", 1, true))
  Is(select(2, ns.LeaderSheet():gsub("\n", "")), 90, "everybody is on the sheet")
end)

Test("the report page", function()
  Reset() local tab = Goal("Bank tab", 100) W.Say("!donate 5g") Open("report")
  local edit, preview
  for _, f in ipairs(W.frames) do
    if f.template == "InputScrollFrameTemplate" and f:IsVisible() then
      if f.EditBox.enabled == false then preview = f.EditBox else edit = f.EditBox end
    end
  end
  Is(edit.text, ns.Leaderboard()) Is(W.focus, edit) Is(edit.marked, true)
  Is("```\n" .. preview.text .. "\n```", edit.text)
  On("Format CSV"):Click() Is(edit.text, (ns.LeaderSheet(true))) Is(preview.text, (select(2, ns.LeaderSheet()))) Is(edit.marked, true)
  On("Format for Sheets"):Click() Is(edit.text, (ns.LeaderSheet()))
  edit:Keys("x") Is(edit.text, (ns.LeaderSheet())) Is(edit.marked, true)
  edit:ClearFocus() W.Say("!donate 2g", "Brunda Oak") W.Advance(1)
  Is(edit.text:find("Brunda Oak", 1, true) ~= nil, true, "new ones show up by themselves") Is(W.focus, nil)
  On("Goals"):Click() Is(edit:IsVisible(), false)
  On("Report"):Click() Is(W.focus, edit) Is(edit.text, (ns.LeaderSheet()))
end)

Test("everything is still there after a reload, and another guild has its own", function()
  Reset()
  Goal("Raid supplies", nil, { [13510] = 5 })
  W.Say("!donate 2 flask of the titans")
  Save() Login()
  Is(#ns.Guild().goals, 1) Is(#ns.GiftsOf(ns.Guild().goals[1]), 1)
  W.guild = "Other Guild"
  Is(#ns.Guild().goals, 0)
  W.guild = false
  Is(ns.Guild(), nil)
  ns.ToggleWindow()
  W.Say("!donate 5g") W.Fire("GUILD_ROSTER_UPDATE") W.Advance(1)
end)

Test("other windows can go in front of it", function()
  Reset() ns.ToggleWindow()
  local window, bags = SweatyGuildGoalsFrame, CreateFrame("Frame", nil, UIParent)
  Is(window.strata, nil, "in the same layer as the game's windows") Is(window.toplevel, true, "a click brings it back")
  Is(W.front, window, "in front when you open it")
  bags:Raise() ns.Changed() W.Advance(1) Is(W.front, bags, "stays behind when something changes")
end)

Test("the minimap button opens the window, and can be moved and hidden", function()
  Reset(function() SweatyGuildGoalsDB = { version = 6, guilds = {}, names = {}, tests = {}, settings = { daylight = true } } end)
  local b = SweatyGuildGoalsMinimapButton
  Is(b.shown, true) Is(b.parent, Minimap)
  Goal("Raid feast", 200) ns.NewGoal()
  W.tip = "" b.scripts.OnEnter(b) Is(W.tip, "Sweaty Guild Goals\nRaid feast=0g of 200g\n")
  b:Click() Is(SweatyGuildGoalsFrame.shown, true) b:Click() Is(SweatyGuildGoalsFrame.shown, false)
  W.mouse = { 0, 50 } b.scripts.OnDragStart() b.scripts.OnUpdate() b.scripts.OnDragStop()
  Is(ns.db.settings.minimap.pos, 90) Is(b.scripts.OnUpdate, nil)
  SlashCmdList.SWEATYGUILDGOALS("minimap") Is(b.shown, false)
  Login() b = SweatyGuildGoalsMinimapButton
  Is(b.shown, false, "stays hidden") Is(ns.db.settings.minimap.pos, 90)
  SlashCmdList.SWEATYGUILDGOALS(" Minimap ") Is(b.shown, true)
  W.guild = false b.scripts.OnEnter(b) b:Click()
end)

out(("%d of %d tests passed"):format(passed, passed + failed))
if failed > 0 then error("failed") end
