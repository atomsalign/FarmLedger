-- FarmLedger core: sessions, loot values, repairs, instance runs.

if FarmLedger_Classic then setfenv(1, FarmLedger_Classic) end   -- newer clients, see Classic.lua

local FL = FarmLedger
local C = FL.compat
local getn = C.getn

local IDLE_STOP = 600        -- seconds without loot before a session stops
local LEFT_INSTANCE_STOP = 300
local RESUME_WINDOW = 600    -- resume a session after /reload or disconnect
local HOUR = 3600
local INSTANCE_LIMIT = 5

local DEFAULTS = {
  threshold = 200000,  -- 20g: non-gear items worth this much on the AH count at AH price
  alert = 500000,      -- 50g: notable drop alert
  sell = {},
  sound = true,
  locked = false,
}

-- quest items worth counting anyway: listed, not valued
FL.COUNT_QUEST = {
  [12840] = true,  -- Minion's Scourgestone
  [12841] = true,  -- Invader's Scourgestone
  [12843] = true,  -- Corruptor's Scourgestone
}

-- always counted at AH price, whatever the threshold
FL.SELL_DEFAULTS = {
  13446,  -- Major Healing Potion
  13444,  -- Major Mana Potion
  4500,   -- Traveler's Backpack
}

FL.state = "stopped"   -- "stopped" | "active" | "paused"

local function Print(msg)
  DEFAULT_CHAT_FRAME:AddMessage("|cffff7d0aFarm|r|cffbbbbbbLedger|r: " .. msg)
end
FL.Print = Print

-- Money text -----------------------------------------------------------------

function FL.MoneyText(copper, plain)
  local neg = copper < 0
  copper = math.floor(math.abs(copper) + 0.5)
  local g, s, c = math.floor(copper / 10000), math.floor(math.mod(copper, 10000) / 100), math.mod(copper, 100)
  local out
  if plain then
    out = (g > 0 and (g .. "g ") or "") .. ((g > 0 or s > 0) and (s .. "s ") or "") .. c .. "c"
  else
    out = (g > 0 and ("|cffffd700" .. g .. "g|r ") or "")
      .. ((g > 0 or s > 0) and ("|cffc7c7cf" .. s .. "s|r ") or "")
      .. "|cffeda55f" .. c .. "c|r"
  end
  return (neg and "-" or "") .. out
end

function FL.TimeText(seconds)
  seconds = math.floor(seconds or 0)
  local h, m, s = math.floor(seconds / 3600), math.floor(math.mod(seconds, 3600) / 60), math.mod(seconds, 60)
  if h > 0 then
    return string.format("%d:%02d:%02d", h, m, s)
  end
  return string.format("%d:%02d", m, s)
end

-- Session data ---------------------------------------------------------------

local function NewSession(reason)
  return {
    started = time(),
    lastLoot = time(),
    lastSeen = time(),
    active = 0,            -- farming seconds, pauses excluded
    activeAtLastLoot = 0,
    coins = 0,
    items = 0,             -- value of items in copper
    repairs = 0,
    repairCount = 0,
    loot = {},             -- [id] = { name, count, value }
    herbs = {},            -- [id] = { name, count } herbs, listed only
    counts = {},           -- [id] = { name, count } items without value
    zones = {},            -- [zone] = active seconds
    runs = 0,
    deaths = 0,
    instance = nil,
    reason = reason,
  }
end

function FL.Session()
  return FarmLedgerCDB and FarmLedgerCDB.session
end

function FL.Net(s)
  s = s or FL.Session()
  if not s then return 0 end
  return s.coins + s.items - s.repairs
end

function FL.PerHour(s)
  s = s or FL.Session()
  if not s or s.active < 60 then return nil end
  return FL.Net(s) / s.active * HOUR
end

-- the zone with the most farming time
function FL.Location(s)
  s = s or FL.Session()
  if not s then return "?" end
  if s.instance then return s.instance end
  local best, bestt = "?", -1
  for zone, t in pairs(s.zones) do
    if t > bestt then best, bestt = zone, t end
  end
  return best
end

-- Start / stop ---------------------------------------------------------------

function FL.Start(reason)
  if FL.state ~= "stopped" then return end
  FarmLedgerCDB.session = NewSession(reason)
  FL.state = "active"
  if C.InInstance() then
    FarmLedgerCDB.session.instance = C.Zone()
    FarmLedgerCDB.session.runs = 1
  end
  FL.UpdateState()
  Print("Farming started" .. (reason and (" (" .. reason .. ")") or "") .. ".")
end

-- herbs stay out of the value: kept for alchemy, and vendor or AH price
-- would both misstate them
FL.HERBS = {}
for _, id in ipairs({ 2447, 765, 2449, 785, 2450, 2452, 3820, 2453, 3355, 3369,
  3356, 3357, 3818, 3821, 3358, 3819, 4625, 8153, 8831, 8836, 8838, 8839, 8845,
  8846, 13463, 13464, 13465, 13466, 13467, 13468 }) do FL.HERBS[id] = true end

local function CopyList(t, withValue)
  local out = {}
  for id, e in pairs(t) do
    out[id] = { name = e.name, count = e.count, value = withValue and e.value or nil, source = e.source }
  end
  return out
end

local function Archive(s)
  local h = FarmLedgerCDB.history
  table.insert(h, 1, {
    location = FL.Location(s), started = s.started, active = s.active,
    net = FL.Net(s), coins = s.coins, items = s.items, repairs = s.repairs,
    runs = s.runs, deaths = s.deaths,
    loot = CopyList(s.loot, true), herbs = CopyList(s.herbs), counts = CopyList(s.counts),
  })
  while getn(h) > 30 do table.remove(h) end

  local loc = FL.Location(s)
  local per = FarmLedgerDB.locations[loc] or { sessions = 0, active = 0, net = 0, best = 0 }
  per.sessions = per.sessions + 1
  per.active = per.active + s.active
  per.net = per.net + FL.Net(s)
  local gph = FL.PerHour(s)
  if gph and gph > per.best then per.best = gph end
  FarmLedgerDB.locations[loc] = per
end

-- trim: cut the farming time back to the last loot (auto-stop)
function FL.Stop(why, trim)
  local s = FL.Session()
  if not s then FL.state = "stopped"; FL.UpdateState(); return end
  if trim then
    s.active = math.min(s.active, s.activeAtLastLoot)
  end
  if s.active >= 60 or FL.Net(s) > 0 then
    Archive(s)
    Print((why and (why .. ". ") or "") .. FL.ReportText(s, false))
  else
    Print("Farming stopped" .. (why and (" (" .. why .. ")") or "") .. ". Nothing to record.")
  end
  FarmLedgerCDB.session = nil
  FL.state = "stopped"
  FL.UpdateState()
end

function FL.Toggle()
  if FL.state == "stopped" then FL.Start("manual") else FL.Stop("Stopped") end
end

-- Values ---------------------------------------------------------------------

-- copper per item, or nil if the item has no value we trust
function FL.ItemValue(id, suffix, isGear)
  local vendor = C.VendorPrice(id)
  local onList = FarmLedgerDB.sell[id]
  if onList or not isGear then
    local ah = C.AHPrice(id, suffix)
    if ah and (onList or ah >= FarmLedgerDB.threshold) then
      return math.max(ah, vendor or 0), "ah"
    end
  end
  if vendor then return vendor, "vendor" end
  return nil
end

local lootSelfMulti, lootSelf

local function OnLoot(msg)
  local s = FL.Session()
  if not s then return end
  local link, count
  local _, _, l, n = string.find(msg, lootSelfMulti)
  if l then
    link, count = l, tonumber(n)
  else
    local _, _, l2 = string.find(msg, lootSelf)
    if not l2 then return end
    link, count = l2, 1
  end

  local id, suffix = C.ParseLink(link)
  if not id then return end
  if C.WaitForItem(id, function() OnLoot(msg) end) then return end
  local name, quality, isGear, isQuest = C.ItemInfo(id)
  if isQuest and not FL.COUNT_QUEST[id] then return end
  name = name or link

  s.lastLoot, s.activeAtLastLoot = time(), s.active

  if FL.HERBS[id] then
    if FL.DebugLoot then FL.DebugLoot(name, count, 0, nil, id, "herb") end
    local e = s.herbs[id] or { name = name, count = 0 }
    e.count = e.count + count
    s.herbs[id] = e
    FL.UpdateDisplay()
    return
  end

  local each, source = FL.ItemValue(id, suffix, isGear)
  if FL.DebugLoot then FL.DebugLoot(name, count, each or 0, source, id, not each and "no vendor price" or nil) end
  if not each then
    local e = s.counts[id] or { name = name, count = 0 }
    e.count = e.count + count
    s.counts[id] = e
  else
    local value = each * count
    s.items = s.items + value
    local e = s.loot[id] or { name = name, count = 0, value = 0, source = source }
    e.count, e.value = e.count + count, e.value + value
    s.loot[id] = e
    if value >= FarmLedgerDB.alert then
      Print("|cffffff00Notable drop:|r " .. link .. " (" .. FL.MoneyText(value) .. ")")
      if FarmLedgerDB.sound then PlaySound("RaidWarning") end
    end
  end

  if quality and quality >= 4 then
    Print("|cffa335eeEpic:|r " .. link)
  end
  FL.UpdateDisplay()
end

local moneyPatterns
local function OnMoney(msg)
  local s = FL.Session()
  if not s then return end
  local mine = false
  for _, p in ipairs(moneyPatterns) do
    if string.find(msg, p) then mine = true; break end
  end
  if not mine then return end
  local copper = C.ParseMoney(msg)
  if copper > 0 then
    s.coins = s.coins + copper
    if FL.DebugCoins then FL.DebugCoins(copper) end
    s.lastLoot, s.activeAtLastLoot = time(), s.active
    FL.UpdateDisplay()
  end
end

-- Repairs ----------------------------------------------------------------------

local lastMoney
C.HookRepairAll(function()
  local cost = GetRepairAllCost and GetRepairAllCost()
  local s = FL.Session()
  if s and cost and cost > 0 and cost <= C.Money() then
    s.repairs = s.repairs + cost
    s.repairCount = s.repairCount + 1
    FL.skipRepairMoney = true
    FL.debugRepairPending = true
    if FL.DebugRepair then FL.DebugRepair(cost, "repair all") end
    FL.UpdateDisplay()
  end
end)

-- single-item repairs: money that leaves while the repair cursor is active
local function OnMoneyChanged()
  local now = C.Money()
  local s = FL.Session()
  if s and lastMoney and now < lastMoney and InRepairMode and InRepairMode() then
    if FL.skipRepairMoney then
      FL.skipRepairMoney = nil
    else
      s.repairs = s.repairs + (lastMoney - now)
      s.repairCount = s.repairCount + 1
      if FL.DebugRepair then FL.DebugRepair(lastMoney - now, "single item") end
      FL.UpdateDisplay()
    end
  elseif FL.skipRepairMoney and lastMoney and now < lastMoney then
    FL.skipRepairMoney = nil
  end
  lastMoney = now
end

-- Instances ------------------------------------------------------------------

local resetPattern

-- entries into a fresh instance in the last hour (the game allows 5)
function FL.ResetsThisHour()
  local list, cutoff, n = FarmLedgerCDB.entries, time() - HOUR, 0
  for i = getn(list), 1, -1 do
    if list[i] < cutoff then table.remove(list, i) else n = n + 1 end
  end
  return n
end

-- One entry per instance ID. Walking out and back in, dying or reloading
-- keeps the ID. A reset message for the zone, or an hour without seeing the
-- inside of it, means the next entry creates a new ID.
local ID_STALE = 3600

-- dungeons only: raids and battlegrounds do not count toward the limit.
-- The four Scarlet Monastery wings count as one.
local function DungeonZone()
  local inside, kind = IsInInstance()
  if not inside or (kind and kind ~= "party") then return nil end
  local zone = C.Zone()
  if not zone or zone == "" then return nil end
  return (string.gsub(zone, "^(Scarlet Monastery).*", "%1"))
end
FL.DungeonZone = DungeonZone

local function CheckInstance()
  if not FarmLedgerCDB or not FarmLedgerCDB.ids then return end
  local zone = DungeonZone()
  if not zone then return end
  local now = time()
  local id = FarmLedgerCDB.ids[zone]
  if id and now - id.seen < ID_STALE then
    id.seen = now
    return
  end
  FarmLedgerCDB.ids[zone] = { started = now, seen = now }
  table.insert(FarmLedgerCDB.entries, now)
  local n = FL.ResetsThisHour()
  if n >= INSTANCE_LIMIT - 1 then
    Print("|cffff4040" .. n .. "/" .. INSTANCE_LIMIT .. " instances this hour.|r")
  end
  local s = FL.Session()
  if s and not (s.instance == zone and s.runs == 1 and now - s.started < 10) then
    s.instance = zone
    s.runs = s.runs + 1
  end
end

-- the zone name is not always final when the loading screen ends: check
-- again after a moment, and keep the ID marked as seen while inside
local instanceTimer = CreateFrame("Frame")
local checkIn, seenTick = nil, 0
instanceTimer:SetScript("OnUpdate", function()
  if checkIn then
    checkIn = checkIn - arg1
    if checkIn <= 0 then checkIn = nil; CheckInstance() end
  end
  seenTick = seenTick + arg1
  if seenTick >= 30 then
    seenTick = 0
    local zone = DungeonZone()
    if zone and FarmLedgerCDB and FarmLedgerCDB.ids then
      local id = FarmLedgerCDB.ids[zone]
      if id then id.seen = time() end
    end
  end
end)

function FL.EnterInstance()
  checkIn = 3
end

-- a reset clears every instance ID, not only the zone in the message.
-- Only the party leader sees the message, so pass it on to the party.
function FL.OnReset(zone, from)
  if not FarmLedgerCDB or not FarmLedgerCDB.ids then return end
  FarmLedgerCDB.ids = {}
  if not from and GetNumPartyMembers() > 0 then
    SendAddonMessage("FarmLedger", "RESET:" .. (zone or ""), "PARTY")
  end
end

-- State: active or paused --------------------------------------------------------

function FL.UpdateState()
  if FL.state ~= "stopped" then
    local paused = C.OnTaxi() or C.IsAFK() or (C.IsResting() and not C.InInstance())
    FL.state = paused and "paused" or "active"
  end
  FL.UpdateDisplay()
end

local accum, idleCheck = 0, 0
local ticker = CreateFrame("Frame")
ticker:SetScript("OnUpdate", function()
  local s = FL.Session()
  if not s then return end
  accum = accum + arg1
  if accum < 1 then return end
  local step = accum
  accum = 0

  FL.UpdateState()
  if FL.state == "active" then
    s.active = s.active + step
    local zone = C.Zone()
    s.zones[zone] = (s.zones[zone] or 0) + step
  end
  s.lastSeen = time()

  idleCheck = idleCheck + step
  if idleCheck >= 5 then
    idleCheck = 0
    -- farming time since the last loot, so pauses never trigger this
    if s.active - s.activeAtLastLoot >= IDLE_STOP then
      FL.Stop("No loot for 10 minutes", true)
      return
    end
    if s.instance and not C.InInstance() then
      s.leftAt = s.leftAt or time()
      if time() - s.leftAt >= LEFT_INSTANCE_STOP then
        FL.Stop("Left the instance", true)
        return
      end
    else
      s.leftAt = nil
    end
  end
  FL.UpdateDisplay()
end)

-- Events ---------------------------------------------------------------------------

local events = CreateFrame("Frame")
events:RegisterEvent("VARIABLES_LOADED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("ZONE_CHANGED_NEW_AREA")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:RegisterEvent("CHAT_MSG_LOOT")
events:RegisterEvent("CHAT_MSG_MONEY")
events:RegisterEvent("CHAT_MSG_SYSTEM")
events:RegisterEvent("CHAT_MSG_ADDON")
events:RegisterEvent("PLAYER_MONEY")
events:RegisterEvent("PLAYER_DEAD")

local function Init()
  if type(FarmLedgerDB) ~= "table" then FarmLedgerDB = {} end
  for k, v in pairs(DEFAULTS) do
    if FarmLedgerDB[k] == nil then FarmLedgerDB[k] = v end
  end
  -- default sell list entries get added once, so a removal with /farm sell sticks
  FarmLedgerDB.sellSeen = FarmLedgerDB.sellSeen or {}
  for _, id in ipairs(FL.SELL_DEFAULTS) do
    if not FarmLedgerDB.sellSeen[id] then
      FarmLedgerDB.sell[id] = true
      FarmLedgerDB.sellSeen[id] = true
    end
  end
  FarmLedgerDB.locations = FarmLedgerDB.locations or {}
  if type(FarmLedgerCDB) ~= "table" then FarmLedgerCDB = {} end
  FarmLedgerCDB.history = FarmLedgerCDB.history or {}
  if FarmLedgerCDB.session then FarmLedgerCDB.session.herbs = FarmLedgerCDB.session.herbs or {} end
  FarmLedgerCDB.entries = FarmLedgerCDB.entries or {}
  -- 1.1.1 and older counted some entries twice: start the count over once
  if not FarmLedgerCDB.ids then
    FarmLedgerCDB.ids = {}
    FarmLedgerCDB.entries = {}
    FarmLedgerCDB.lastInstance, FarmLedgerCDB.wasReset = nil, nil
  end

  lootSelfMulti = C.FormatToPattern(LOOT_ITEM_SELF_MULTIPLE or "You receive loot: %sx%d.")
  lootSelf = C.FormatToPattern(LOOT_ITEM_SELF or "You receive loot: %s.")
  moneyPatterns = {
    C.FormatToPattern(YOU_LOOT_MONEY or "You loot %s"),
    C.FormatToPattern(LOOT_MONEY_SPLIT or "Your share of the loot is %s."),
  }
  resetPattern = C.FormatToPattern(INSTANCE_RESET_SUCCESS or "%s has been reset.")

  -- resume a session after /reload or a short disconnect
  local s = FL.Session()
  if s then
    if time() - (s.lastSeen or 0) <= RESUME_WINDOW then
      FL.state = "active"
    else
      FL.state = "active"
      FL.Stop("Session from earlier ended", true)
    end
  end
  lastMoney = C.Money()
  FL.CreateDisplay()
  FL.UpdateState()
end

events:SetScript("OnEvent", function()
  if event == "VARIABLES_LOADED" then
    Init()
  elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
    if event == "PLAYER_ENTERING_WORLD" and not FL.slashChecked and FL.CheckSlashConflict then
      FL.slashChecked = true
      FL.CheckSlashConflict()
    end
    if C.InInstance() then FL.EnterInstance() end
    lastMoney = C.Money()
    FL.UpdateState()
  elseif event == "PLAYER_REGEN_DISABLED" then
    if FL.state == "stopped" and C.InInstance() then
      FL.Start("combat in " .. C.Zone())
    end
  elseif event == "CHAT_MSG_LOOT" then
    if lootSelf then OnLoot(arg1) end
  elseif event == "CHAT_MSG_MONEY" then
    if moneyPatterns then OnMoney(arg1) end
  elseif event == "CHAT_MSG_SYSTEM" then
    if resetPattern then
      local _, _, zone = string.find(arg1 or "", resetPattern)
      if zone then FL.OnReset(zone) end
    end
  elseif event == "CHAT_MSG_ADDON" then
    local from = C.ShortName(arg4)
    if arg1 == "FarmLedger" and from ~= UnitName("player") then
      local _, _, zone = string.find(arg2 or "", "^RESET:(.*)")
      if zone then
        FL.OnReset(zone, from)
        Print((zone ~= "" and zone or "Instances") .. " reset by " .. from .. ".")
      end
    end
  elseif event == "PLAYER_MONEY" then
    OnMoneyChanged()
  elseif event == "PLAYER_DEAD" then
    local s = FL.Session()
    if s then s.deaths = s.deaths + 1 end
  end
end)

-- Reports --------------------------------------------------------------------------

function FL.ReportText(s, plain)
  s = s or FL.Session()
  if not s then return "No farming session." end
  local M = function(v) return FL.MoneyText(v, plain) end
  local parts = {
    (plain and "" or "Farming in ") .. FL.Location(s) .. (plain and " farm: " or ": ") .. FL.TimeText(s.active),
    M(FL.Net(s)) .. " net",
  }
  local gph = FL.PerHour(s)
  if gph then parts[2] = parts[2] .. " (" .. M(gph) .. "/h)" end
  if s.runs > 0 then table.insert(parts, s.runs .. (s.runs == 1 and " run" or " runs")) end
  if s.repairs > 0 then table.insert(parts, "repairs " .. M(s.repairs)) end
  if s.deaths > 0 then table.insert(parts, s.deaths .. (s.deaths == 1 and " death" or " deaths")) end
  return table.concat(parts, ", ")
end

function FL.Report(channel, target)
  local text = FL.ReportText(FL.Session() or nil, true)
  if not FL.Session() then
    local last = FarmLedgerCDB.history[1]
    if not last then Print("Nothing to report yet."); return end
    text = FL.HistoryLine(last)
  end
  if not channel or channel == "" then
    Print(text)
  elseif channel == "whisper" then
    if not target then Print("Usage: /fl report whisper <name>"); return end
    SendChatMessage(text, "WHISPER", nil, target)
  else
    SendChatMessage(text, string.upper(channel))
  end
end

function FL.HistoryLine(h)
  local gph = h.active >= 60 and (h.net / h.active * HOUR) or nil
  local line = h.location .. " farm: " .. FL.TimeText(h.active) .. ", " .. FL.MoneyText(h.net, true) .. " net"
  if gph then line = line .. " (" .. FL.MoneyText(gph, true) .. "/h)" end
  if h.runs and h.runs > 0 then line = line .. ", " .. h.runs .. " runs" end
  if h.repairs and h.repairs > 0 then line = line .. ", repairs " .. FL.MoneyText(h.repairs, true) end
  return line
end
