-- how the window looks. if you run DaylightUI it gets drawn through their addon API,
-- so your font, accent and window style come along for the ride. if you don't (or you
-- typed /sweaty daylight off) you get the normal game look. UI.lua only draws with these
local _, ns = ...

local Look = {}
ns.Look = Look
local D -- DaylightUI's API while we're drawing with it

-- called once, before the window is made
function Look.Choose(allowed)
  local api = DaylightUI and DaylightUI.API
  D = allowed and api and api.major == 1 and (api.minor or 0) >= 18 and api or nil
  return D ~= nil
end

-- draw(...) in the game's look, for what sits in the game's own settings window
function Look.Plain(draw, ...)
  local daylight = D
  D = nil
  local result = draw(...)
  D = daylight
  return result
end

-- kind = { game font, DaylightUI size, DaylightUI color }
local TEXT = {
  small = { "GameFontHighlightSmall", "small", "VALUE" }, body = { "GameFontHighlight", "body", "VALUE" },
  row = { "GameFontHighlightMedium", "head", "VALUE" }, big = { "GameFontHighlightLarge", "title", "VALUE" },
  header = { "GameFontNormalSmall", "small", "LABEL" }, label = { "GameFontNormal", "body", "LABEL" },
  off = { "GameFontDisable", "body", "OFF" },
}
function Look.Text(parent, kind)
  local style = TEXT[kind or "small"]
  local t
  if D then
    t = D.Text(parent, style[2], "LEFT")
    local c = D.Colors()[style[3]]
    if c then t:SetTextColor(c[1], c[2], c[3]) end
  else
    t = parent:CreateFontString(nil, "OVERLAY", style[1])
    t:SetJustifyH("LEFT")
  end
  t:SetWordWrap(false)
  return t
end

function Look.Button(parent, text, width, onClick, height)
  local b
  if D then
    b = D.Button(parent, text, height or 22)
    function b:SetText(words) self.text:SetText(words) end
  else
    b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetText(text)
  end
  b:SetSize(width, height or 20)
  b:SetScript("OnClick", onClick)
  return b
end

function Look.Enable(b, on)
  on = on and true or false
  if b.enabledNow == on then return end -- leave it alone, you may be clicking it
  b.enabledNow = on
  if D and b.SetOff then b.SetOff(not on) else b:SetEnabled(on and true or false) end
end

-- the one button that matters most on a page
function Look.Main(b) if D and D.MainButton then D.MainButton(b, true) end end

-- one of a few choices: Look.Pick(b, true) shows it as the chosen one
function Look.Choice(parent, text, width, onClick, isTab)
  if not D then return Look.Button(parent, text, width, onClick) end
  local b = isTab and D.Tab(parent, text) or D.Chip(parent, text)
  b:SetWidth(width)
  b:SetScript("OnClick", onClick)
  return b
end

function Look.Pick(b, on)
  if D and b.Pick then b.Pick(on, true) elseif D and b.SetOn then b.SetOn(on) else b:SetEnabled(not on) end
end

-- a small rounded label to click, as wide as its text
function Look.Pill(parent, text)
  local b
  if D then
    b = D.Chip(parent, text)
    b.FitWidth()
  else
    b = Look.Button(parent, text, 60, nil, 18)
    b:SetWidth((b:GetTextWidth() or 40) + 20)
  end
  return b
end

-- an on/off box. onToggle(on) runs on a click; Look.SetChecked fills it
function Look.Check(parent, onToggle)
  local c
  if D then
    c = D.Switch(parent)
    c:SetScript("OnClick", function(self)
      Look.SetChecked(self, not self.checked)
      onToggle(self.checked)
    end)
  else
    c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    c:SetSize(24, 24)
    c:SetScript("OnClick", function(self) onToggle(self:GetChecked() and true or false) end)
  end
  return c
end

function Look.SetChecked(c, on)
  if D then c.checked = on and true or false c.SetOn(c.checked) else c:SetChecked(on) end
end

-- D wants onChange up front, so it goes in here
local function Box(parent, width, onChange)
  local e
  if D then
    e = D.Input(parent, onChange and { numeric = true, onChange = function(text) onChange(tonumber(text) or 0) end } or {})
    e:SetSize(width, 24)
  else
    e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    e:SetSize(width, 20)
    e:SetAutoFocus(false)
    e:SetScript("OnEnterPressed", function() e:ClearFocus() end)
  end
  return e
end

-- a box for a whole number. onChange(number) runs whenever it changes
function Look.Number(parent, width, onChange)
  local e = Box(parent, D and width + 10 or width, onChange)
  if not D then
    e:SetNumeric(true)
    e:SetMaxLetters(5)
    e:SetScript("OnTextChanged", function(self) onChange(self:GetNumber()) end)
  end
  return e
end

-- a box for a key. it only ever shows the masked text from masked(). clicking it
-- empties it for a new key, invisible while typing; onSave(text) runs when you're done.
-- DON'T use EditBox:SetPassword in here. only the login screen gets to do that, and the
-- whole game crashed (build 71619) when this page opened with it
function Look.Secret(parent, width, masked, onSave)
  local e = Box(parent, width)
  local r, g, b = e:GetTextColor()
  local hint = Look.Text(e, "off")
  hint:SetPoint("LEFT", 8, 0)
  hint:SetText("Paste the new key, then press Enter")
  hint:Hide()
  local typing, cancelled = false, false
  function e.Fill()
    if typing then return end
    e:SetText(masked())
    e:SetTextColor(r or 1, g or 1, b or 1, 1)
  end
  e:HookScript("OnEditFocusGained", function()
    typing, cancelled = true, false
    e:SetText("")
    e:SetTextColor(r or 1, g or 1, b or 1, 0)
    hint:Show()
  end)
  e:HookScript("OnEditFocusLost", function()
    local text = e:GetText():match("^%s*(.-)%s*$")
    if typing and not cancelled and text ~= "" then onSave(text) end
    typing = false
    hint:Hide()
    e.Fill()
  end)
  e:SetScript("OnEnterPressed", function() e:ClearFocus() end)
  e:SetScript("OnEscapePressed", function()
    cancelled = true
    e:ClearFocus()
  end)
  return e
end

-- gold, silver and copper boxes. m.Fill(copper) sets them; onChange(copper) runs
-- when the player types something else
function Look.Money(parent, onChange)
  local m
  if D then
    m = D.Money(parent)
    local last = 0
    function m.Fill(copper)
      last = copper
      m.Set(copper)
    end
    m:SetScript("OnUpdate", function()
      local now = m.Copper()
      if now ~= last then
        last = now
        onChange(now)
      end
    end)
  else
    m = CreateFrame("Frame", "SweatyGuildAccountantPrice", parent, "MoneyInputFrameTemplate")
    local filling
    MoneyInputFrame_SetOnValueChangedFunc(m, function()
      if not filling then onChange(MoneyInputFrame_GetCopper(m)) end
    end)
    function m.Fill(copper)
      filling = true
      MoneyInputFrame_SetCopper(m, copper)
      filling = false
    end
  end
  return m
end

-- a scrolling area. returns the scroll frame and a function to call after refilling
function Look.Scroll(parent)
  if not D then return CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate"), function() end end
  local scroll = CreateFrame("ScrollFrame", nil, parent)
  local bar = D.Scroll(scroll)
  return scroll, function() bar.Update() end
end

function Look.RowHighlight(row)
  if not D then row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD") return end
  row:SetHighlightTexture("Interface\\Buttons\\WHITE8X8")
  row:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.07)
end

function Look.Line(parent)
  if D then return D.Rule(parent) end
  local line = parent:CreateTexture(nil, "ARTWORK")
  line:SetColorTexture(1, 0.82, 0, 0.35)
  line:SetHeight(1)
  return line
end

-- a large box of text to copy. returns the edit box
function Look.TextBox(parent, width)
  local edit
  if D then
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetPoint("TOPLEFT", 4, -32)
    frame:SetPoint("BOTTOMRIGHT", -4, 4)
    D.Skin(frame, { noBevel = true })
    local scroll, update = Look.Scroll(frame)
    scroll:SetPoint("TOPLEFT", 10, -8)
    scroll:SetPoint("BOTTOMRIGHT", -16, 8)
    edit = CreateFrame("EditBox", nil, scroll)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetFont(D.Font(), 13, "")
    scroll:SetScrollChild(edit)
    edit:SetScript("OnTextChanged", function() C_Timer.After(0, update) end)
  else
    local box = CreateFrame("ScrollFrame", nil, parent, "InputScrollFrameTemplate")
    box:SetPoint("TOPLEFT", 6, -30)
    box:SetPoint("BOTTOMRIGHT", -10, 6)
    if box.CharCount then box.CharCount:Hide() end
    edit = box.EditBox
    edit:SetFontObject("ChatFontNormal")
  end
  edit:SetWidth(width)
  edit:SetMaxLetters(0)
  edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  return edit
end

-- the settings cog
function Look.Cog(parent, onClick)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(18, 18)
  b:SetNormalTexture("Interface\\Buttons\\UI-OptionsButton")
  b:SetPoint("TOPRIGHT", D and -36 or -30, D and -9 or -3)
  b:SetFrameLevel(parent:GetFrameLevel() + 10) -- above the title bar
  b:SetScript("OnClick", onClick)
  return b
end

function Look.Window(name, titleText, width, height)
  local w = CreateFrame("Frame", name, UIParent, not D and "BasicFrameTemplateWithInset" or nil)
  w:SetSize(width, height)
  local title = Look.Text(w, D and "big" or "label")
  title:SetText(titleText)
  if D then
    D.Skin(w, { window = true })
    title:SetPoint("TOPLEFT", 16, -10)
    D.Close(w, function() w:Hide() end):SetPoint("TOPRIGHT", -8, -6)
    D.On("StyleChanged", function() ns.Refresh() end, "SweatyGuildAccountant")
  else
    title:SetPoint("TOP", 0, -5)
  end
  return w
end
