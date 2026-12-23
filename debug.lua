-- FarmLedger debug ledger: off by default (/fl debug).
-- Logs every value FarmLedger counts and every change of the gold in your
-- bags, so you can find where the counted net and your real gold differ.

local FL = FarmLedger
local C = FL.compat
local getn = C.getn

local MAX_LINES = 1500

local function On() return FarmLedgerDB and FarmLedgerDB.debug end

local function G(copper)
  copper = math.floor((copper or 0) + 0.5)
  local sign = copper < 0 and "-" or ""
  copper = math.abs(copper)
  return string.format("%s%dg %02ds %02dc", sign, math.floor(copper / 10000),
    math.floor(math.mod(copper, 10000) / 100), math.mod(copper, 100))
end
FL.DebugMoney = G

local function D() return FarmLedgerCDB.debugData end

function FL.Debug(text)
  if not On() then return end
  local d = D()
  table.insert(d.lines, date("%H:%M:%S") .. "  " .. text)
  while getn(d.lines) > MAX_LINES do table.remove(d.lines, 1) end
end

local function Reset()
  FarmLedgerCDB.debugData = {
    lines = {}, startMoney = C.Money(), started = time(),
    coins = 0, items = 0, repairs = 0,
    sold = 0, soldCounted = 0, bought = 0, other = 0,
  }
end

-- calls from core.lua ---------------------------------------------------------

function FL.DebugLoot(name, count, each, source, id, kind)
  if not On() then return end
  if kind then
    FL.Debug(string.format("LOOT  %dx %s  not valued (%s)", count, name, kind))
    return
  end
  D().items = D().items + each * count
  local vendor = C.VendorPrice(id)
  local ah = C.AHPrice(id)
  FL.Debug(string.format("LOOT  %dx %s  = %s (%s each, %s)  [vendor %s, AH %s]",
    count, name, G(each * count), G(each), source,
    vendor and G(vendor) or "none", ah and G(ah) or "none"))
end

function FL.DebugCoins(copper)
  if not On() then return end
  D().coins = D().coins + copper
  FL.Debug("COIN  +" .. G(copper))
end

function FL.DebugRepair(copper, how)
  if not On() then return end
  D().repairs = D().repairs + copper
  FL.Debug("REPAIR  -" .. G(copper) .. " (" .. how .. ")")
end

-- vendor sales: remember what you sold, match it to the next gold change ------

local merchantOpen = false
local sales = {}

local orig_UseContainerItem = UseContainerItem
function UseContainerItem(bag, slot, a3, a4)
  if On() and merchantOpen then
    local link = GetContainerItemLink(bag, slot)
    local _, count = GetContainerItemInfo(bag, slot)
    local id, suffix = link and C.ParseLink(link)
    if id then
      local name, _, isGear = C.ItemInfo(id)
      local each = FL.ItemValue(id, suffix, isGear)
      table.insert(sales, {
        name = name or link, count = count or 1,
        counted = each and each * (count or 1) or 0,
        vendor = (C.VendorPrice(id) or 0) * (count or 1),
        herb = FL.HERBS[id],
      })
    end
  end
  return orig_UseContainerItem(bag, slot, a3, a4)
end

local lastMoney
local f = CreateFrame("Frame")
f:RegisterEvent("VARIABLES_LOADED")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:RegisterEvent("PLAYER_MONEY")
f:RegisterEvent("MERCHANT_SHOW")
f:RegisterEvent("MERCHANT_CLOSED")
f:RegisterEvent("TAXIMAP_OPENED")
f:SetScript("OnEvent", function()
  if event == "VARIABLES_LOADED" then
    if not FarmLedgerCDB.debugData then Reset() end
  elseif event == "PLAYER_ENTERING_WORLD" then
    lastMoney = C.Money()
  elseif event == "MERCHANT_SHOW" then
    merchantOpen = true
    if On() then FL.Debug("MERCHANT open") end
  elseif event == "MERCHANT_CLOSED" then
    merchantOpen = false
    sales = {}
  elseif event == "PLAYER_MONEY" then
    local now = C.Money()
    local delta = lastMoney and (now - lastMoney) or 0
    lastMoney = now
    if not On() or delta == 0 then return end
    local d = D()
    if delta > 0 and merchantOpen and getn(sales) > 0 then
      local sale = table.remove(sales, 1)
      d.sold = d.sold + delta
      d.soldCounted = d.soldCounted + sale.counted
      local diff = delta - sale.counted
      local note = ""
      if sale.herb then
        note = "  herb, counted 0"
      elseif math.abs(diff) > 0 then
        note = "  DIFF " .. (diff > 0 and "+" or "") .. G(diff)
      end
      FL.Debug(string.format("SELL  %dx %s  received %s, counted %s, vendor data %s%s",
        sale.count, sale.name, G(delta), G(sale.counted), G(sale.vendor), note))
    elseif delta < 0 and (FL.debugRepairPending or (InRepairMode and InRepairMode())) then
      FL.debugRepairPending = nil
      FL.Debug("GOLD  " .. G(delta) .. " (repair)")
    elseif delta < 0 and merchantOpen then
      d.bought = d.bought - delta
      FL.Debug("BUY   " .. G(delta) .. " (merchant)")
    else
      d.other = d.other + delta
      FL.Debug("GOLD  " .. (delta > 0 and "+" or "") .. G(delta) .. " (coins loot, mail, trade, flight or other)")
    end
  end
end)

-- summary and window ------------------------------------------------------------

function FL.DebugSummary()
  local d = D()
  local now = C.Money()
  local real = now - d.startMoney
  local counted = d.coins + d.items - d.repairs
  local lines = {
    "FarmLedger debug summary since " .. date("%d %b %H:%M", d.started),
    "Gold then " .. G(d.startMoney) .. ", now " .. G(now) .. ", change " .. G(real),
    "Counted: coins " .. G(d.coins) .. " + items " .. G(d.items) .. " - repairs " .. G(d.repairs) .. " = " .. G(counted),
    "Sold to vendors: received " .. G(d.sold) .. " for items counted at " .. G(d.soldCounted)
      .. " (difference " .. G(d.sold - d.soldCounted) .. ")",
    "Bought at merchants: " .. G(d.bought),
    "Other gold changes, looted coins left out: " .. G(d.other - d.coins),
    "Items counted but not sold here: " .. G(d.items - d.soldCounted),
    "Gap, real change minus counted: " .. G(real - counted),
    "The gap should equal: sale difference - bought + other - items not sold.",
  }
  return lines
end

local win
local function ShowWindow(text)
  if not win then
    win = CreateFrame("Frame", "FarmLedgerDebugFrame", UIParent)
    win:SetWidth(640); win:SetHeight(420)
    win:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    win:SetFrameStrata("DIALOG")
    win:SetMovable(true); win:EnableMouse(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", function() this:StartMoving() end)
    win:SetScript("OnDragStop", function() this:StopMovingOrSizing() end)
    win:SetBackdrop({
      bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 12,
      insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    win:SetBackdropColor(0, 0, 0, 0.92)
    local title = win:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", win, "TOPLEFT", 10, -8)
    title:SetText("FarmLedger debug: click the text, Ctrl+A, Ctrl+C. Esc closes.")
    local close = CreateFrame("Button", nil, win, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", win, "TOPRIGHT", 0, 0)
    local scroll = CreateFrame("ScrollFrame", "FarmLedgerDebugScroll", win, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", win, "TOPLEFT", 10, -28)
    scroll:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -30, 10)
    local box = CreateFrame("EditBox", "FarmLedgerDebugBox", scroll)
    box:SetMultiLine(true)
    box:SetAutoFocus(false)
    box:SetFontObject(ChatFontNormal)
    box:SetWidth(590)
    box:SetScript("OnEscapePressed", function() win:Hide() end)
    box:SetScript("OnTextChanged", function()
      if this:GetText() ~= win.text then this:SetText(win.text) end
      scroll:UpdateScrollChildRect()
    end)
    scroll:SetScrollChild(box)
    win.box = box
    table.insert(UISpecialFrames, "FarmLedgerDebugFrame")
  end
  win.text = text
  win.box:SetText(text)
  win:Show()
end

function FL.DebugCommand(rest)
  rest = string.lower(rest or "")
  local Print = FL.Print
  if rest == "" or rest == "on" or rest == "off" then
    local on = rest == "on" or (rest == "" and not FarmLedgerDB.debug)
    FarmLedgerDB.debug = on or nil
    if on then
      Reset()
      Print("Debug log on and cleared. Farm and sell as usual, then /fl debug show.")
    else
      Print("Debug log off. /fl debug show still shows the last log.")
    end
  elseif rest == "show" then
    local out = FL.DebugSummary()
    table.insert(out, "")
    for _, l in ipairs(D().lines) do table.insert(out, l) end
    ShowWindow(table.concat(out, "\n"))
  elseif rest == "clear" then
    Reset()
    Print("Debug log cleared.")
  else
    Print("/fl debug: on or off.  /fl debug show: summary and log.  /fl debug clear: start over.")
  end
end
