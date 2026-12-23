-- selling to a merchant. whatever leaves your bags gets booked, and buying it back
-- undoes that. nothing counts until the item is actually gone
local _, ns = ...

local isOpen = false
-- [key] = { start = in bags before, own = units of yours that go first, want = units
-- to book, booked, slots = stacks clicked, back = true for a buyback }
local moving = {}

function ns.AtMerchant() return isOpen end

local function Settle()
  local bags = ns.BagCounts()
  for key, m in pairs(moving) do
    local change = (m.start - (bags[key] or 0)) * (m.back and -1 or 1)
    local n = math.min(change - m.own, m.want) - m.booked
    if n > 0 then
      m.booked = m.booked + n
      if m.back then
        n = ns.BoughtBack(key, n)
        if n > 0 then ns.Print("%d bought back, in To sell again.", n) end
      else
        ns.Vendored(key, n)
        ns.Print("Vendored %d x %s for %s.", n, ns.Label(m.link), ns.Coins(n * ns.VendorPrice(m.link)))
      end
    end
    if m.want > 0 and m.booked >= m.want and not (m.total and change < m.total) then moving[key] = nil end
  end
end
ns.On("BAG_UPDATE_DELAYED", Settle)

local function Expect(key, link, want, own, back)
  local m = moving[key]
  if not m then
    m = { start = ns.BagCounts()[key] or 0, booked = 0, slots = {} }
    moving[key] = m
  end
  m.link, m.want, m.own, m.back, m.clicks = link, want, own, back or false, (m.clicks or 0) + 1
  local click = m.clicks
  C_Timer.After(5, function()
    if moving[key] ~= m or m.clicks ~= click then return end
    Settle()
    if moving[key] ~= m then return end
    moving[key] = nil
    if not back and m.want > m.booked then ns.Print("%d x %s didn't sell.", m.want - m.booked, ns.Label(link)) end
  end)
  return m
end

-- sell exactly qty: whole stacks first, then part of one, so your own units stay
local ours = false
local function SellToMerchant(key, link, qty)
  if not isOpen or moving[key] then return end
  local stacks = {}
  ns.EachBagItem(function(info, bag, slot, k)
    if k == key and not info.isLocked then stacks[#stacks + 1] = { bag = bag, slot = slot, qty = info.stackCount or 1 } end
  end)
  table.sort(stacks, function(a, b) return a.qty > b.qty end)
  Expect(key, link, qty, 0)
  ours = true
  for _, s in ipairs(stacks) do
    if s.qty <= qty then
      C_Container.UseContainerItem(s.bag, s.slot)
      s.sold, qty = true, qty - s.qty
    end
  end
  for _, s in ipairs(stacks) do
    if qty > 0 and not s.sold then
      ClearCursor()
      C_Container.SplitContainerItem(s.bag, s.slot, qty)
      if CursorHasItem() then SellCursorItem() end
      break
    end
  end
  ours = false
end

function ns.VendorThis(row)
  if not isOpen then return end
  local qty = math.min(row.inBags, ns.InHand(row.key))
  local each = ns.VendorPrice(row.link)
  if qty < 1 then return end
  if each <= 0 then ns.Print("Vendors don't buy %s.", ns.Label(row.link)) return end
  local text = ("Sell %d x %s to this vendor for %s?"):format(qty, ns.Label(row.link), ns.Coins(each * qty))
  local worth = ns.Worth(row.link)
  if worth.afterCut and worth.afterCut > each then
    text = text .. ("\n\n|cffff9966The auction house pays about %s after the cut.|r"):format(ns.Coins(worth.afterCut * qty))
  end
  ns.Ask(text, function() SellToMerchant(row.key, row.link, qty) end)
end

-- right-clicking a tagged item at a merchant counts too. if you also have your
-- own units of it, those go first: only what the guild is then short is booked
hooksecurefunc(C_Container, "UseContainerItem", function(bag, slot)
  if ours or not isOpen then return end
  local info = C_Container.GetContainerItemInfo(bag, slot)
  local key = info and ns.ItemKey(info.hyperlink)
  if not key or ns.InHand(key) == 0 or ns.VendorPrice(info.hyperlink) <= 0 then return end
  local m, id = moving[key], bag .. ":" .. slot
  if m and (not m.total or m.slots[id]) then return end -- already counted
  local total = (m and m.total or 0) + (info.stackCount or 1)
  local hand = m and m.hand or ns.InHand(key)
  local own = m and m.own or math.max(0, (ns.BagCounts()[key] or 0) - hand)
  m = Expect(key, info.hyperlink, math.max(0, math.min(hand, total - own)), own)
  m.total, m.hand, m.slots[id] = total, hand, true
end)

hooksecurefunc("BuybackItem", function(index)
  local link = GetBuybackItemLink(index)
  local key = ns.ItemKey(link)
  if key and not moving[key] then Expect(key, link, select(4, GetBuybackItemInfo(index)) or 1, 0, true) end
end)

ns.On("MERCHANT_SHOW", function() isOpen = true ns.Changed() end)
ns.On("MERCHANT_CLOSED", function()
  isOpen = false
  ns.StopAsking()
  ns.Changed()
end)
