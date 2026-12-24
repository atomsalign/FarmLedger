-- FarmLedger display, tooltip, menu, copy box and slash commands.

if FarmLedger_Classic then setfenv(1, FarmLedger_Classic) end   -- newer clients, see Classic.lua

local FL = FarmLedger
local C = FL.compat
local getn = C.getn
local Print = FL.Print

local COLORS = {
  active = { 0.25, 0.9, 0.3 },
  paused = { 1.0, 0.8, 0.15 },
  stopped = { 0.5, 0.5, 0.5 },
}

local frame

function FL.CreateDisplay()
  if frame then return end
  frame = CreateFrame("Frame", "FarmLedgerFrame", UIParent)
  frame:SetWidth(150)
  frame:SetHeight(34)
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:SetClampedToScreen(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 10,
    insets = { left = 2, right = 2, top = 2, bottom = 2 },
  })
  frame:SetBackdropColor(0, 0, 0, 0.6)
  frame:SetBackdropBorderColor(0.4, 0.4, 0.4, 0.8)

  local pos = FarmLedgerDB.pos
  if pos then
    frame:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
  else
    frame:SetPoint("CENTER", UIParent, "CENTER", 0, -180)
  end

  frame:SetScript("OnDragStart", function()
    if not FarmLedgerDB.locked then this:StartMoving() end
  end)
  frame:SetScript("OnDragStop", function()
    this:StopMovingOrSizing()
    local p, _, rp, x, y = this:GetPoint(1)
    FarmLedgerDB.pos = { p, rp, x, y }
  end)

  -- the dot is the on/off button
  local dot = CreateFrame("Button", nil, frame)
  dot:SetWidth(14)
  dot:SetHeight(14)
  dot:SetPoint("TOPLEFT", frame, "TOPLEFT", 6, -4)
  dot:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  dot.tex = dot:CreateTexture(nil, "ARTWORK")
  dot.tex:SetAllPoints(dot)
  dot.tex:SetTexture("Interface\\AddOns\\FarmLedger\\dot")
  dot:SetScript("OnClick", function()
    if arg1 == "RightButton" then FL.ShowMenu() else FL.Toggle() end
  end)
  frame.dot = dot

  local money = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  money:SetPoint("LEFT", dot, "RIGHT", 4, 0)
  money:SetJustifyH("LEFT")
  frame.money = money

  local timeText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  timeText:SetPoint("TOPLEFT", money, "BOTTOMLEFT", 0, -3)
  timeText:SetJustifyH("LEFT")
  timeText:SetTextColor(0.75, 0.75, 0.75)
  frame.timeText = timeText

  -- hover anywhere for the breakdown
  local function Enter() frame.hovered = true; FL.ShowTooltip(frame) end
  local function Leave() frame.hovered = nil; GameTooltip:Hide() end
  frame:SetScript("OnEnter", Enter)
  frame:SetScript("OnLeave", Leave)
  dot:SetScript("OnEnter", Enter)
  dot:SetScript("OnLeave", Leave)
  frame:SetScript("OnMouseUp", function()
    if arg1 == "RightButton" then FL.ShowMenu() end
  end)

  if FarmLedgerDB.hidden then frame:Hide() end
  FL.UpdateDisplay()
end

function FL.UpdateDisplay()
  if not frame then return end
  local c = COLORS[FL.state] or COLORS.stopped
  frame.dot.tex:SetVertexColor(c[1], c[2], c[3])

  local s = FL.Session()
  if not s then
    frame.money:SetText("|cff888888Farm stopped|r")
    frame.timeText:SetText("|cff888888click the dot to start|r")
  else
    frame.money:SetText(FL.MoneyText(FL.Net(s)))
    local gph = FL.PerHour(s)
    frame.timeText:SetText(FL.TimeText(s.active)
      .. (gph and ("   " .. FL.MoneyText(gph, true) .. "/h") or "")
      .. (FL.state == "paused" and "  |cffffcc33paused|r" or ""))
  end
  local w = math.max(frame.money:GetStringWidth(), frame.timeText:GetStringWidth())
  frame:SetWidth(w + 30)
  if frame.hovered then FL.ShowTooltip(frame) end
end

-- Tooltip breakdown ------------------------------------------------------------

local function Sorted(t, key)
  local list = {}
  for _, e in pairs(t or {}) do table.insert(list, e) end
  table.sort(list, function(a, b) return a[key] > b[key] end)
  return list
end
local function SortedLoot(s) return Sorted(s.loot, "value") end

local function AddCountSection(title, t)
  local list = Sorted(t, "count")
  if getn(list) == 0 then return end
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine(title, 1, 0.82, 0)
  for i = 1, getn(list) do
    GameTooltip:AddDoubleLine(list[i].name, list[i].count, 0.8, 0.8, 0.8, 1, 1, 1)
  end
end

function FL.ShowTooltip(owner)
  GameTooltip:SetOwner(owner, "ANCHOR_BOTTOMRIGHT")
  GameTooltip:AddLine("|cffff7d0aFarm|r|cffbbbbbbLedger|r")
  local s = FL.Session()
  if not s then
    GameTooltip:AddLine("Not farming. Starts on combat in an instance,", 0.8, 0.8, 0.8)
    GameTooltip:AddLine("or click the dot.", 0.8, 0.8, 0.8)
    local last = FarmLedgerCDB.history[1]
    if last then
      GameTooltip:AddLine(" ")
      GameTooltip:AddLine("Last: " .. FL.HistoryLine(last), 0.7, 0.7, 0.7, 1)
      local top = Sorted(last.loot, "value")
      for i = 1, math.min(5, getn(top)) do
        GameTooltip:AddDoubleLine(top[i].count .. "x " .. top[i].name, FL.MoneyText(top[i].value), 1, 1, 1)
      end
      if getn(top) > 0 then GameTooltip:AddLine("/fl log for the full list", 0.5, 0.5, 0.5) end
    end
  else
    GameTooltip:AddDoubleLine("Location", FL.Location(s), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine("Coins", FL.MoneyText(s.coins), 0.8, 0.8, 0.8)
    GameTooltip:AddDoubleLine("Items", FL.MoneyText(s.items), 0.8, 0.8, 0.8)
    if s.repairs > 0 then
      GameTooltip:AddDoubleLine("Repairs (" .. s.repairCount .. ")", FL.MoneyText(-s.repairs), 0.8, 0.8, 0.8)
    end
    GameTooltip:AddDoubleLine("Net", FL.MoneyText(FL.Net(s)), 1, 1, 1)
    if s.runs > 0 then
      GameTooltip:AddDoubleLine("Runs", s.runs .. (s.deaths > 0 and ("  (" .. s.deaths .. " deaths)") or ""), 0.8, 0.8, 0.8, 1, 1, 1)
      if s.repairs > 0 then
        GameTooltip:AddDoubleLine("Repairs per run", FL.MoneyText(s.repairs / s.runs), 0.8, 0.8, 0.8)
      end
    end

    local list = SortedLoot(s)
    if getn(list) > 0 then
      GameTooltip:AddLine(" ")
      GameTooltip:AddLine("Top items", 1, 0.82, 0)
      for i = 1, math.min(5, getn(list)) do
        local e = list[i]
        GameTooltip:AddDoubleLine(e.count .. "x " .. e.name .. (e.source == "ah" and " |cff888888(AH)|r" or ""),
          FL.MoneyText(e.value), 1, 1, 1)
      end
    end
    AddCountSection("Herbs", s.herbs)
    AddCountSection("No vendor value", s.counts)
  end

  local n = FL.ResetsThisHour()
  if n > 0 then
    GameTooltip:AddLine(" ")
    local r = n >= 4 and 1 or 0.8
    GameTooltip:AddDoubleLine("Instances this hour", n .. "/5", 0.8, 0.8, 0.8, r, n >= 4 and 0.3 or 0.8, n >= 4 and 0.3 or 0.8)
  end
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine("Click dot: start/stop   Right-click: menu", 0.5, 0.5, 0.5)
  GameTooltip:Show()
end

-- Copy box (WoW cannot write to the clipboard; Ctrl+C from a selected box) ------

local copy
function FL.ShowCopy(text)
  if not copy then
    copy = CreateFrame("Frame", "FarmLedgerCopy", UIParent)
    copy:SetWidth(460)
    copy:SetHeight(60)
    copy:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
    copy:SetFrameStrata("DIALOG")
    copy:SetBackdrop({
      bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 12,
      insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    copy:SetBackdropColor(0, 0, 0, 0.9)
    local label = copy:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetPoint("TOPLEFT", copy, "TOPLEFT", 10, -8)
    label:SetText("Press Ctrl+C to copy, then Esc")
    local box = CreateFrame("EditBox", "FarmLedgerCopyBox", copy)
    box:SetPoint("TOPLEFT", copy, "TOPLEFT", 10, -24)
    box:SetPoint("RIGHT", copy, "RIGHT", -10, 0)
    box:SetHeight(24)
    box:SetFontObject(ChatFontNormal)
    box:SetAutoFocus(true)
    box:SetScript("OnEscapePressed", function() copy:Hide() end)
    box:SetScript("OnEnterPressed", function() copy:Hide() end)
    box:SetScript("OnTextChanged", function()
      if this:GetText() ~= copy.text then this:SetText(copy.text); this:HighlightText() end
    end)
    copy.box = box
  end
  copy.text = text
  copy.box:SetText(text)
  copy:Show()
  copy.box:SetFocus()
  copy.box:HighlightText()
end

function FL.Copy()
  local s = FL.Session()
  if s then
    FL.ShowCopy(FL.ReportText(s, true))
  elseif FarmLedgerCDB.history[1] then
    FL.ShowCopy(FL.HistoryLine(FarmLedgerCDB.history[1]))
  else
    Print("Nothing to copy yet.")
  end
end

-- Right-click menu ---------------------------------------------------------------

local menu = CreateFrame("Frame", "FarmLedgerMenu", UIParent, "UIDropDownMenuTemplate")
local function MenuInit()
  local function Add(text, func, disabled)
    local info = {}
    info.text, info.func, info.notCheckable = text, func, 1
    info.disabled = disabled
    UIDropDownMenu_AddButton(info)
  end
  local title = { text = "FarmLedger", isTitle = 1, notCheckable = 1 }
  UIDropDownMenu_AddButton(title)
  Add(FL.state == "stopped" and "Start farming" or "Stop farming", FL.Toggle)
  Add("Copy report", FL.Copy)
  Add("Report to party", function() FL.Report("party") end, GetNumPartyMembers() == 0)
  Add("Report to guild", function() FL.Report("guild") end, not IsInGuild())
  Add("History", FL.PrintHistory)
  Add("Last session log", function() FL.PrintLog(1) end, not FarmLedgerCDB.history[1])
  Add(FarmLedgerDB.locked and "Unlock frame" or "Lock frame", function()
    FarmLedgerDB.locked = not FarmLedgerDB.locked
  end)
end

function FL.ShowMenu()
  UIDropDownMenu_Initialize(menu, MenuInit, "MENU")
  ToggleDropDownMenu(1, nil, menu, "cursor", 0, 0)
end

-- History ------------------------------------------------------------------------

function FL.PrintHistory()
  local h = FarmLedgerCDB.history
  if getn(h) == 0 then Print("No sessions yet."); return end
  Print("Recent sessions:")
  for i = 1, math.min(10, getn(h)) do
    DEFAULT_CHAT_FRAME:AddMessage("  " .. date("%d %b %H:%M", h[i].started) .. "  " .. FL.HistoryLine(h[i]))
  end
  Print("Per location (best / average g/h):")
  for loc, p in pairs(FarmLedgerDB.locations) do
    local avg = p.active >= 60 and (p.net / p.active * 3600) or 0
    DEFAULT_CHAT_FRAME:AddMessage(string.format("  %s: %d sessions, best %s, avg %s", loc, p.sessions,
      FL.MoneyText(p.best, true), FL.MoneyText(avg, true)))
  end
end

-- Session log ---------------------------------------------------------------------

function FL.PrintLog(n)
  n = n or 1
  local h = FarmLedgerCDB.history[n]
  if not h then Print("No session " .. n .. ". You have " .. getn(FarmLedgerCDB.history) .. "."); return end
  Print(date("%d %b %H:%M", h.started) .. "  " .. FL.HistoryLine(h))
  if not h.loot then
    DEFAULT_CHAT_FRAME:AddMessage("  |cff999999No item list for this session.|r")
    return
  end
  local function Line(text) DEFAULT_CHAT_FRAME:AddMessage("  " .. text) end
  for _, e in ipairs(Sorted(h.loot, "value")) do
    Line(e.count .. "x " .. e.name .. "  " .. FL.MoneyText(e.value) .. (e.source == "ah" and " |cff888888(AH)|r" or ""))
  end
  local herbs = Sorted(h.herbs, "count")
  if getn(herbs) > 0 then
    Line("|cffffd100Herbs|r")
    for _, e in ipairs(herbs) do Line(e.count .. "x " .. e.name) end
  end
  local other = Sorted(h.counts, "count")
  if getn(other) > 0 then
    Line("|cffffd100No vendor value|r")
    for _, e in ipairs(other) do Line(e.count .. "x " .. e.name) end
  end
end

-- Slash commands ------------------------------------------------------------------

BINDING_HEADER_FARMLEDGER = "FarmLedger"
BINDING_NAME_FARMLEDGER_TOGGLE = "Start / stop farming"
BINDING_NAME_FARMLEDGER_COPY = "Copy farm report"

local function Help()
  local Y, G = "|cffff7d0a", "|cff999999"
  Print("commands:")
  local function H(cmd, text) DEFAULT_CHAT_FRAME:AddMessage("  " .. Y .. cmd .. "|r " .. G .. "- " .. text .. "|r") end
  H("/fl", "start or stop farming")
  H("/fl debug [show|clear]", "debug log of every counted value and gold change")
  H("/fl report [party|guild|say|whisper <name>]", "post the report, or print it")
  H("/fl copy", "copy the report for Discord")
  H("/fl history", "recent sessions and best g/h per location")
  H("/fl log [n]", "item list of the last session, or of session n")
  H("/fl sell <item link>", "count this item at AH price (again to remove)")
  H("/fl threshold <gold>", "AH price needed before non-gear counts at AH (now " .. FarmLedgerDB.threshold / 10000 .. "g)")
  H("/fl alert <gold>", "notable drop alert (now " .. FarmLedgerDB.alert / 10000 .. "g)")
  H("/fl sound", "alert sound on/off")
  H("/fl show | hide | lock | unlock | reset", "the display")
end

SLASH_FARMLEDGER1 = "/farm"
SLASH_FARMLEDGER2 = "/farmledger"
SLASH_FARMLEDGER3 = "/fl"

-- another addon can claim /farm; find it and point to /fl instead
function FL.CheckSlashConflict()
  for key, value in pairs(getfenv(0)) do
    if type(key) == "string" and type(value) == "string" and string.lower(value) == "/farm"
      and string.find(key, "^SLASH_") and not string.find(key, "^SLASH_FARMLEDGER") then
      local owner = string.gsub(string.gsub(key, "^SLASH_", ""), "%d+$", "")
      SLASH_FARMLEDGER1 = "/fl"
      Print("/farm belongs to another addon (" .. owner .. "). Use /fl for FarmLedger.")
      return
    end
  end
end
SlashCmdList["FARMLEDGER"] = function(msg)
  msg = msg or ""
  local _, _, cmd, rest = string.find(msg, "^%s*(%S*)%s*(.-)%s*$")
  cmd = string.lower(cmd or "")

  if cmd == "" then
    FL.Toggle()
  elseif cmd == "help" then
    Help()
  elseif cmd == "start" then
    FL.Start("manual")
  elseif cmd == "stop" then
    FL.Stop("Stopped")
  elseif cmd == "report" then
    local _, _, chan, target = string.find(rest, "^(%S*)%s*(%S*)")
    chan = string.lower(chan or "")
    FL.Report(chan ~= "" and chan or nil, target ~= "" and target or nil)
  elseif cmd == "copy" then
    FL.Copy()
  elseif cmd == "debug" then
    FL.DebugCommand(rest)
  elseif cmd == "log" then
    FL.PrintLog(tonumber(rest))
  elseif cmd == "history" then
    FL.PrintHistory()
  elseif cmd == "sell" then
    local id = C.ParseLink(rest)
    if not id then Print("Usage: /fl sell <shift-click an item>"); return end
    if FarmLedgerDB.sell[id] then
      FarmLedgerDB.sell[id] = nil
      Print(rest .. " now counts at vendor price.")
    else
      FarmLedgerDB.sell[id] = true
      Print(rest .. " now counts at AH price (the lower of Today and Value).")
    end
  elseif cmd == "threshold" and tonumber(rest) then
    FarmLedgerDB.threshold = tonumber(rest) * 10000
    Print("Non-gear items count at AH price from " .. rest .. "g.")
  elseif cmd == "alert" and tonumber(rest) then
    FarmLedgerDB.alert = tonumber(rest) * 10000
    Print("Notable drop alert from " .. rest .. "g.")
  elseif cmd == "sound" then
    FarmLedgerDB.sound = not FarmLedgerDB.sound
    Print("Alert sound " .. (FarmLedgerDB.sound and "on" or "off") .. ".")
  elseif cmd == "show" then
    FarmLedgerDB.hidden = nil; frame:Show()
  elseif cmd == "hide" then
    FarmLedgerDB.hidden = true; frame:Hide()
  elseif cmd == "lock" then
    FarmLedgerDB.locked = true; Print("Display locked.")
  elseif cmd == "unlock" then
    FarmLedgerDB.locked = false; Print("Display unlocked, drag to move.")
  elseif cmd == "reset" then
    FarmLedgerDB.pos = nil
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", UIParent, "CENTER", 0, -180)
  else
    Help()
  end
end

function FarmLedger_KeyToggle() FL.Toggle() end
function FarmLedger_KeyCopy() FL.Copy() end
