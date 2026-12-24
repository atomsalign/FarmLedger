-- FarmLedger on Classic clients. Loaded after compat.lua by the _Vanilla.toc
-- and replaces the calls that work differently there.

setfenv(1, FarmLedger_Classic)

local FL = FarmLedger
local C = FL.compat

C.client = "classic"

if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
  C_ChatInfo.RegisterAddonMessagePrefix("FarmLedger")
end

-- Items ---------------------------------------------------------------------

local ItemData = GetItemInfo or C_Item.GetItemInfo

-- item:id:enchant:gem:gem:gem:gem:suffix:unique, with empty fields
function C.ParseLink(link)
  if not link then return nil end
  local itemstring = string.match(link, "|H(item:[%-%d:]+)")
  if not itemstring then return nil end
  local id = string.match(itemstring, "^item:(%d+)")
  local suffix = string.match(itemstring, "^item:%d+:%-?%d*:%-?%d*:%-?%d*:%-?%d*:%-?%d*:(%-?%d+)")
  return tonumber(id), tonumber(suffix) or 0, itemstring
end

local NOT_GEAR = {
  [""] = true, INVTYPE_BAG = true, INVTYPE_AMMO = true, INVTYPE_NON_EQUIP = true,
  INVTYPE_NON_EQUIP_IGNORE = true,
}

function C.ItemInfo(id)
  local name, _, quality, _, _, _, _, _, equipLoc, _, _, classID = ItemData(id)
  if not name then return nil end
  local isGear = equipLoc ~= nil and not NOT_GEAR[equipLoc]
  return name, quality, isGear, classID == 12
end

-- the client knows vendor prices here
function C.VendorPrice(id)
  local price = select(11, ItemData(id))
  if type(price) == "number" and price > 0 then return price end
  return nil
end

-- Item data arrives late for items this client has not seen before. Returns
-- true when fn runs later instead.
local waited = {}
function C.WaitForItem(id, fn)
  if ItemData(id) or waited[id] or not (Item and Item.CreateFromItemID) then return false end
  waited[id] = true
  Item:CreateFromItemID(id):ContinueOnItemLoad(fn)
  return true
end

-- AH prices -------------------------------------------------------------------
-- aux keeps its functions private on Classic, but its price history is in its
-- saved data: "next push#today's lowest buyout#value@time;value@time;..."

local function AuxRecord(key)
  local data = _G.aux
  if type(data) ~= "table" or type(data.faction) ~= "table" then return nil end
  local faction = data.faction[GetRealmName() .. "|" .. (UnitFactionGroup("player") or "")]
  local record = type(faction) == "table" and type(faction.history) == "table" and faction.history[key]
  if type(record) ~= "string" then return nil end
  return string.match(record, "^([^#]*)#([^#]*)#(.*)$")
end

function C.AHPrice(id, suffix)
  local push, today, history = AuxRecord(id .. ":" .. (suffix or 0))
  if not push then return nil end
  push, today = tonumber(push), tonumber(today)

  -- the same weighted median aux shows as Value
  local points, total, newest = {}, 0, nil
  for value, at in string.gmatch(history, "([%d%.]+)@([%d%.]+)") do
    value, at = tonumber(value), tonumber(at)
    newest = newest or at
    local weight = 0.99 ^ math.floor((newest - at) / 86400 + 0.5)
    total = total + weight
    table.insert(points, { value = value, weight = weight })
  end
  table.sort(points, function(a, b) return a.value < b.value end)
  local value, sum = nil, 0
  for _, p in ipairs(points) do
    sum = sum + p.weight / total
    if sum >= 0.5 then value = p.value; break end
  end

  -- a scan from an earlier day is no longer today's price
  if today and push and push <= time() then
    value = value or today
    today = nil
  end
  if value and today then return math.min(value, today) end
  return value or today
end

-- Hooks -------------------------------------------------------------------------
-- Replacing a game function blocks protected actions here, so listen instead.

function C.HookRepairAll(fn)
  hooksecurefunc("RepairAllItems", fn)
end

function C.HookUseItem(fn)
  if C_Container and C_Container.UseContainerItem then
    hooksecurefunc(C_Container, "UseContainerItem", fn)
  else
    hooksecurefunc("UseContainerItem", fn)
  end
end

-- link and stack size of a bag slot
function C.BagItem(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if not info then return nil end
    return info.hyperlink, info.stackCount
  end
  local _, count = GetContainerItemInfo(bag, slot)
  return GetContainerItemLink(bag, slot), count
end

-- senders arrive as Name-Realm
function C.ShortName(name)
  return name and (string.gsub(name, "%-.*$", "")) or name
end
