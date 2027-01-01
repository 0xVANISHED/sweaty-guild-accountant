-- how the window looks. if you run DaylightUI it's drawn through their addon API, so your font, accent and
-- window style come along for the ride. if you don't, or picked "Original", you get the normal game look
local _, ns = ...

local Look = { ICON = "Interface\\AddOns\\SweatyGuildAccountant\\icon" }
ns.Look = Look
local D -- DaylightUI's API while we're drawing with it

-- nil if it isn't installed, or too old to draw with
function Look.Daylight()
  local api = DaylightUI and DaylightUI.API
  return api and api.major == 1 and (api.minor or 0) >= 18 and api or nil
end

-- called before the window is made
function Look.Choose(allowed)
  D = allowed and Look.Daylight() or nil
  return D ~= nil
end

-- draw(...) in the game's look, for the game's own settings window
function Look.Plain(draw, ...)
  local daylight = D
  D = nil
  local result = draw(...)
  D = daylight
  return result
end

-- kind = { game font, DaylightUI size, DaylightUI color }. two sizes for the whole addon: big for the headline of a
-- page, and one for everything else
local TEXT = {
  big = { "GameFontHighlightLarge", "title", "VALUE" },
  body = { "GameFontHighlight", "body", "VALUE" },
  label = { "GameFontNormal", "body", "LABEL" },
  off = { "GameFontDisable", "body", "OFF" },
}
function Look.Text(parent, kind)
  local style = TEXT[kind or "body"]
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

-- DaylightUI's controls get the game's own calls, so nothing below has to know which one it got
local function Words(b)
  function b:SetText(words) self.text:SetText(words) end
  function b:GetTextWidth() return self.text:GetUnboundedStringWidth() end
  return b
end

local TALL = 24 -- every button
function Look.Button(parent, text, width, onClick)
  local b
  if D then
    b = Words(D.Button(parent, text, TALL))
  else
    b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetText(text)
  end
  b:SetSize(width, TALL)
  b:SetScript("OnClick", onClick)
  return b
end

function Look.Enable(b, on)
  on = on and true or false
  if b.enabledNow == on then return end -- leave it alone, you may be clicking it
  b.enabledNow = on
  if b.SetOff then b.SetOff(not on) else b:SetEnabled(on) end
end

-- as wide as its words
function Look.Fit(b, words)
  b:SetText(words)
  b:SetWidth(b:GetTextWidth() + 26)
end

-- the button that matters most on a page
function Look.Main(b) if D and D.MainButton then D.MainButton(b, true) end end

-- a red one. the game's own buttons already are
function Look.Danger(b)
  if not D then return end
  local red = b:CreateTexture(nil, "BORDER")
  red:SetPoint("TOPLEFT", 3, -3)
  red:SetPoint("BOTTOMRIGHT", -3, 3)
  red:SetColorTexture(0.75, 0.15, 0.12, 0.6)
end

-- one of a few choices. Look.Pick shows which one is on
function Look.Choice(parent, text, width, onClick, isTab)
  if not D then return Look.Button(parent, text, width, onClick) end
  local b = Words(isTab and D.Tab(parent, text) or D.Chip(parent, text))
  b:SetSize(width, TALL)
  b:SetScript("OnClick", onClick)
  return b
end

-- the arrow next to what something is sorted by. arrow.Turn(up, r, g, b), up = nil for no arrow
local function Arrow(parent)
  local arrow = parent:CreateTexture(nil, "ARTWORK")
  arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
  arrow:SetSize(9, 8)
  arrow:SetDesaturated(D ~= nil)
  function arrow.Turn(up, r, g, b)
    arrow:SetShown(up ~= nil)
    if up == nil then return end
    if D then arrow:SetVertexColor(math.min(1, r * 1.4), math.min(1, g * 1.4), math.min(1, b * 1.4)) end -- it's gray
    arrow:SetTexCoord(0, 0.5625, up and 1 or 0, up and 0 or 1)
  end
  return arrow
end

function Look.Pick(b, on)
  if b.Pick then b.Pick(on, true) elseif b.SetOn then b.SetOn(on) else b:SetEnabled(not on) end
end

-- the same for one you can click again to turn it around. up = where its arrow points
function Look.PickOrder(b, on, up)
  b.arrow = b.arrow or Arrow(b)
  b.arrow:SetPoint("LEFT", b, "CENTER", b:GetTextWidth() / 2 + 3, 0)
  local ink = 1
  if D then
    b.SetOn(on)
    local red, green, blue = D.Accent()
    if red * 0.3 + green * 0.59 + blue * 0.11 > 0.55 then ink = 0.08 end -- dark on a light accent, like the words
  elseif on then
    b:LockHighlight()
  else
    b:UnlockHighlight()
  end
  if on then b.arrow.Turn(up, ink, ink, ink) else b.arrow.Turn(nil) end
end

function Look.Check(parent, onToggle)
  local c
  if D then
    c = D.Switch(parent)
    function c:SetChecked(on)
      self.checked = on and true or false
      self.SetOn(self.checked)
    end
    c:SetScript("OnClick", function(self)
      self:SetChecked(not self.checked)
      onToggle(self.checked)
    end)
  else
    c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    c:SetSize(24, 24)
    c:SetScript("OnClick", function(self) onToggle(self:GetChecked() and true or false) end)
  end
  return c
end

-- DaylightUI wants onChange up front, so it goes in here
local function Box(parent, width, onChange)
  local e
  if D then
    local options = {}
    if onChange then
      options = { numeric = true, onChange = function(text) onChange(tonumber(text) or 0) end }
    end
    e = D.Input(parent, options)
    e:SetSize(width, 24)
  else
    e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    e:SetSize(width, 20)
    e:SetAutoFocus(false)
    e:SetScript("OnEnterPressed", function() e:ClearFocus() end)
  end
  return e
end

function Look.Number(parent, width, onChange)
  local e = Box(parent, D and width + 10 or width, onChange)
  if not D then
    e:SetNumeric(true)
    e:SetMaxLetters(5)
    e:SetScript("OnTextChanged", function(self) onChange(self:GetNumber()) end)
  end
  return e
end

-- a box for a key. it only ever shows what masked() returns. clicking it empties it for a new key, which stays
-- invisible while you type, and onSave(text) runs when you're done.
-- DON'T use EditBox:SetPassword in here. only the login screen gets to do that, and the whole game crashed
-- (build 71619) when this page opened with it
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

-- gold, silver and copper boxes. onChange(copper) only runs for what you type, not for m.Fill(copper)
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

-- returns the scroll frame, and a function to call after refilling it
function Look.Scroll(parent)
  if not D then return CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate"), function() end end
  local scroll = CreateFrame("ScrollFrame", nil, parent)
  local bar = D.Scroll(scroll)
  return scroll, function() bar.Update() end
end

-- "ff8000" -> 1, 0.5, 0
function Look.RGB(hex)
  local n = tonumber(hex, 16)
  return math.floor(n / 65536) / 255, math.floor(n / 256) % 256 / 255, n % 256 / 255
end

function Look.Accent()
  if D then return D.Accent() end
  return 1, 0.82, 0
end

-- the title of a column. header.Mark(by, number) makes the ones you sort by stand out, with an arrow that points up if
-- by.up. number = which one it is, if there's more than one
Look.NUMBER = 12 -- what the number needs. the arrow fits between two columns
function Look.Header(parent, title, side)
  local header = CreateFrame("Button", nil, parent)
  header:SetHeight(18)
  local label, number = Look.Text(header, "label"), Look.Text(header, "label")
  header.label = label
  label:SetAllPoints()
  label:SetJustifyH(side)
  label:SetText(title)
  local arrow = Arrow(header)
  local plain = { label:GetTextColor() }

  function header.Mark(by, nth)
    local r, g, b = 1, 1, 1
    if not by then r, g, b = unpack(plain) elseif D then r, g, b = D.Accent() end
    label:SetTextColor(r, g, b)
    number:SetTextColor(r, g, b)
    number:SetText(nth or "")
    if not by then arrow.Turn(nil) return end
    arrow.Turn(by.up or false, r, g, b)
    local wide = label:GetUnboundedStringWidth()
    if side == "LEFT" then
      arrow:SetPoint("LEFT", wide + 3, 0)
      number:SetPoint("LEFT", arrow, "RIGHT", 1, 0)
    else -- the title stays right above what's in the column
      arrow:SetPoint("RIGHT", header, side, -(side == "CENTER" and wide / 2 or wide) - 3, 0)
      number:SetPoint("RIGHT", arrow, "LEFT", -1, 0)
    end
  end
  return header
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

-- a short upright line between two buttons. DaylightUI's own line is too faint to see at this size
function Look.Divider(parent)
  local line = parent:CreateTexture(nil, "ARTWORK")
  if D then line:SetColorTexture(1, 1, 1, 0.3) else line:SetColorTexture(1, 0.82, 0, 0.5) end
  line:SetSize(1, 18)
  return line
end

-- a bar under something that's too wide, to scroll it sideways. returns fit(wide, seen)
local function Sideways(scroll, below)
  local bar = CreateFrame("Slider", nil, scroll:GetParent())
  bar:SetOrientation("HORIZONTAL")
  bar:SetPoint("TOPLEFT", scroll, "BOTTOMLEFT", 0, -below)
  bar:SetPoint("TOPRIGHT", scroll, "BOTTOMRIGHT", 0, -below)
  bar:SetHeight(6)
  bar:SetHitRectInsets(0, 0, -4, -4) -- easier to grab
  local track = bar:CreateTexture(nil, "BACKGROUND")
  track:SetAllPoints()
  track:SetColorTexture(1, 1, 1, 0.08)
  bar:SetThumbTexture("Interface\\Buttons\\WHITE8X8")
  local thumb = bar:GetThumbTexture()
  if D then thumb:SetVertexColor(1, 1, 1, 0.3) else thumb:SetVertexColor(1, 0.82, 0, 0.5) end
  bar:SetScript("OnValueChanged", function(_, x) scroll:SetHorizontalScroll(x) end)
  return function(wide, seen)
    bar:SetShown(wide > seen)
    bar:SetMinMaxValues(0, wide - seen)
    bar:SetValue(0)
    thumb:SetSize(math.max(30, seen * seen / wide), 6)
  end
end

local MONO = "Interface\\AddOns\\SweatyGuildAccountant\\Font\\SourceCodePro-Regular.ttf"
-- a large box of text to copy. mono = just to look at, in a font that lines up like a code block. fill that one with
-- edit.Show(text): it's as wide as the first line, and you can scroll there
function Look.TextBox(parent, width, mono)
  local edit, scroll
  if D then
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetPoint("TOPLEFT", 0, -52)
    frame:SetPoint("BOTTOMRIGHT", 0, 10)
    D.Skin(frame, { noBevel = true })
    local update
    scroll, update = Look.Scroll(frame)
    scroll:SetPoint("TOPLEFT", 10, -8)
    scroll:SetPoint("BOTTOMRIGHT", -16, 8)
    edit = CreateFrame("EditBox", nil, scroll)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetFont(D.Font(), 13, "")
    scroll:SetScrollChild(edit)
    edit:SetScript("OnTextChanged", function() C_Timer.After(0, update) end)
  else
    scroll = CreateFrame("ScrollFrame", nil, parent, "InputScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 6, -56)
    scroll:SetPoint("BOTTOMRIGHT", -6, 17)
    if scroll.CharCount then scroll.CharCount:Hide() end
    edit = scroll.EditBox
    edit:SetFontObject("GameFontHighlight")
  end
  if mono then
    local file, size = edit:GetFont()
    edit:SetFont(MONO, 12, "")
    if not edit:GetFont() then edit:SetFont(file, size, "") end -- the game finds new files when it starts
    edit:SetSpacing(2)
    edit:SetEnabled(false)
    local ruler, Fit = parent:CreateFontString(nil, nil, "GameFontNormal"), Sideways(scroll, D and 0 or 7)
    ruler:SetFont(edit:GetFont())
    ruler:Hide()
    function edit.Show(text)
      ruler:SetText(("0"):rep(#text:match("[^\n]*")))
      local wide = math.max(width, ruler:GetUnboundedStringWidth() + 10)
      edit:SetWidth(wide)
      Fit(wide, width)
      edit:SetText(text)
      edit:SetCursorPosition(0) -- back to the top
    end
  end
  edit:SetWidth(width)
  edit:SetMaxLetters(0)
  edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  return edit
end

function Look.Cog(parent, onClick)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(18, 18)
  b:SetNormalTexture("Interface\\Buttons\\UI-OptionsButton")
  b:SetPoint("TOPRIGHT", D and -36 or -30, D and -9 or -3)
  b:SetFrameLevel(parent:GetFrameLevel() + 10) -- above the title bar
  b:SetScript("OnClick", onClick)
  return b
end

-- "Original" and "DaylightUI" next to the cog, only if you have it. onPick(true) means DaylightUI
function Look.Switch(parent, onPick)
  if not Look.Daylight() then return end
  local now = D ~= nil
  for i, name in ipairs({ "DaylightUI", "Original" }) do
    local daylight = i == 1
    local b = Look.Choice(parent, name, 84, function() if daylight ~= now then onPick(daylight) end end)
    b:SetHeight(D and 20 or 18)
    b:SetPoint("TOPRIGHT", (D and -62 or -56) - (i - 1) * 88, D and -8 or -3)
    b:SetFrameLevel(parent:GetFrameLevel() + 10) -- above the title bar
    Look.Pick(b, daylight == now)
  end
end

-- a small one on the outside of the window
function Look.Panel(parent)
  local p = CreateFrame("Frame", nil, parent, not D and "BackdropTemplate" or nil)
  if D then
    D.Skin(p, { window = true })
  else
    p:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14,
      insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  return p
end

local listening = false -- the window gets made again when you switch looks, this only once
function Look.Window(name, titleText, width, height)
  local w = CreateFrame("Frame", name, UIParent, not D and "BasicFrameTemplateWithInset" or nil)
  w:SetSize(width, height)
  local title = Look.Text(w, D and "big" or "label")
  title:SetText(titleText)
  local face, size = w:CreateTexture(nil, "OVERLAY"), D and 20 or 16
  face:SetTexture(Look.ICON)
  face:SetSize(size, size)
  face:SetPoint("RIGHT", title, "LEFT", -6, 0)
  if D then
    D.Skin(w, { window = true })
    title:SetPoint("TOPLEFT", 42, -10)
    D.Close(w, function() w:Hide() end):SetPoint("TOPRIGHT", -8, -6)
    if not listening then D.On("StyleChanged", function() ns.Refresh() end, "SweatyGuildAccountant") end
    listening = true
  else
    title:SetPoint("TOP", 11, -5)
  end
  return w
end
