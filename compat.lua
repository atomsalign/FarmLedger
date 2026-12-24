-- FarmLedger compatibility layer.
-- Every call that differs between game clients goes through this file.
-- This version targets 1.12.1 (Lua 5.0). On Classic clients compat_classic.lua
-- loads after it and replaces what differs.

if FarmLedger_Classic then setfenv(1, FarmLedger_Classic) end   -- newer clients, see Classic.lua

FarmLedger = FarmLedger or {}
local FL = FarmLedger
local C = {}
FL.compat = C

C.client = "1.12.1"

-- Lua 5.0 helpers -----------------------------------------------------------
C.getn = table.getn
C.gmatch = string.gmatch or string.gfind

-- Turn a Blizzard format string ("You receive loot: %sx%d.") into a pattern.
function C.FormatToPattern(fmt)
  if not fmt then return nil end
  local p = string.gsub(fmt, "([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
  p = string.gsub(p, "%%s", "(.+)")
  p = string.gsub(p, "%%d", "(%%d+)")
  return "^" .. p .. "$"
end

-- Items ---------------------------------------------------------------------

-- "|cff...|Hitem:12345:0:678:0|h[Name]|h|r" -> 12345, 678, "item:12345:0:678:0"
function C.ParseLink(link)
  if not link then return nil end
  local _, _, itemstring = string.find(link, "|H(item:[%-%d:]+)|h")
  if not itemstring then return nil end
  local _, _, id, _, suffix = string.find(itemstring, "item:(%d+):(%-?%d+):(%-?%d+)")
  return tonumber(id), tonumber(suffix) or 0, itemstring
end

-- name, quality, isGear, isQuest for an item id (nil if not cached)
function C.ItemInfo(id)
  local name, _, quality, _, class, subclass, _, equipLoc = GetItemInfo(id)
  if not name then return nil end
  local isGear = equipLoc ~= nil and equipLoc ~= "" and equipLoc ~= "INVTYPE_BAG"
    and equipLoc ~= "INVTYPE_AMMO"
  local isQuest = class == "Quest"
  return name, quality, isGear, isQuest
end

-- Vendor sell price in copper per item, or nil when unknown.
-- Order: ClassicAPI, aux's merchant data, ShaguTweaks' price table.
function C.VendorPrice(id)
  local api = C_Item
  if api and type(api.GetItemSellPriceByID) == "function" then
    local ok, price = pcall(api.GetItemSellPriceByID, id)
    if ok and type(price) == "number" and price > 0 then return price end
  end
  local info = C.AuxModule("aux.util.info")
  if info and type(info.merchant_info) == "function" then
    local ok, price = pcall(info.merchant_info, id)
    if ok and type(price) == "number" and price > 0 then return price end
  end
  local db = ShaguTweaks and ShaguTweaks.SellValueDB
  if type(db) == "table" and type(db[id]) == "number" and db[id] > 0 then
    return db[id]
  end
  return nil
end

-- aux modules, if aux is loaded (it defines a global require for its modules)
local auxcache = {}
function C.AuxModule(name)
  if auxcache[name] ~= nil then return auxcache[name] or nil end
  local mod = false
  if type(require) == "function" and IsAddOnLoaded and IsAddOnLoaded("aux-addon") then
    local ok, m = pcall(require, name)
    if ok and type(m) == "table" then mod = m end
  end
  auxcache[name] = mod
  return mod or nil
end

-- The lower of aux's "Today" and long-term "Value", per item, or nil.
function C.AHPrice(id, suffix)
  local history = C.AuxModule("aux.core.history")
  if not history then return nil end
  local key = id .. ":" .. (suffix or 0)
  local okv, value = pcall(history.value, key)
  local okt, today = pcall(history.market_value, key)
  value = okv and type(value) == "number" and value > 0 and value or nil
  today = okt and type(today) == "number" and today > 0 and today or nil
  if value and today then return math.min(value, today) end
  return value or today
end

-- true when the item is not known yet and fn runs later (never on 1.12.1)
function C.WaitForItem()
  return false
end

-- Hooks ---------------------------------------------------------------------

-- fn runs when you repair everything
function C.HookRepairAll(fn)
  local orig = RepairAllItems
  function RepairAllItems(a1, a2, a3)
    fn()
    return orig(a1, a2, a3)
  end
end

-- fn(bag, slot) runs when you use or sell an item from your bags
function C.HookUseItem(fn)
  local orig = UseContainerItem
  function UseContainerItem(bag, slot, a3, a4)
    fn(bag, slot)
    return orig(bag, slot, a3, a4)
  end
end

-- link and stack size of a bag slot
function C.BagItem(bag, slot)
  local _, count = GetContainerItemInfo(bag, slot)
  return GetContainerItemLink(bag, slot), count
end

function C.ShortName(name)
  return name
end

-- World state ---------------------------------------------------------------

function C.InInstance()
  if type(IsInInstance) == "function" then
    local inside = IsInInstance()
    return inside and true or false
  end
  return false
end

function C.Zone()
  return GetRealZoneText() or GetZoneText() or "Unknown"
end

function C.OnTaxi()
  return UnitOnTaxi("player") and true or false
end

function C.IsAFK()
  return UnitIsAFK("player") and true or false
end

-- resting = in an inn or a capital city
function C.IsResting()
  return IsResting() and true or false
end

-- Money ---------------------------------------------------------------------

function C.Money()
  return GetMoney()
end

-- "1 Gold, 5 Silver, 3 Copper" -> copper
function C.ParseMoney(text)
  local total = 0
  local _, _, g = string.find(text, "(%d+) " .. (GOLD or "Gold"))
  local _, _, s = string.find(text, "(%d+) " .. (SILVER or "Silver"))
  local _, _, c = string.find(text, "(%d+) " .. (COPPER or "Copper"))
  total = (tonumber(g) or 0) * 10000 + (tonumber(s) or 0) * 100 + (tonumber(c) or 0)
  return total
end
