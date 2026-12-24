-- Classic client layer. Loaded only by the _Vanilla.toc, never on 1.12.1.
--
-- The shared files are written for 1.12.1, where scripts read the globals
-- this, event and arg1. This file gives them a private environment that
-- provides those names and the old functions on newer clients. Nothing here
-- changes the game's own globals. It checks which functions exist, not which
-- client is running, so later Classic clients work through the same file.

local addonName = ...
local _G = _G
local env = {}
_G[addonName .. "_Classic"] = env

setmetatable(env, {
  __index = _G,
  __newindex = function(_, key, value) _G[key] = value end,
})
local function Define(key, value) rawset(env, key, value) end

Define("CLASSIC_CLIENT", true)

-- run a script with the old names set, then put back what was there before
local function Call(fn, this, event, a1, a2, a3, a4, a5, a6, a7, a8, a9)
  local o0, oe = rawget(env, "this"), rawget(env, "event")
  local o1, o2, o3, o4, o5 = rawget(env, "arg1"), rawget(env, "arg2"), rawget(env, "arg3"), rawget(env, "arg4"), rawget(env, "arg5")
  local o6, o7, o8, o9 = rawget(env, "arg6"), rawget(env, "arg7"), rawget(env, "arg8"), rawget(env, "arg9")
  Define("this", this) Define("event", event)
  Define("arg1", a1) Define("arg2", a2) Define("arg3", a3) Define("arg4", a4) Define("arg5", a5)
  Define("arg6", a6) Define("arg7", a7) Define("arg8", a8) Define("arg9", a9)
  if event then
    fn(this, event, a1, a2, a3, a4, a5, a6, a7, a8, a9)
  else
    fn(this, a1, a2, a3, a4, a5, a6, a7, a8, a9)
  end
  Define("this", o0) Define("event", oe)
  Define("arg1", o1) Define("arg2", o2) Define("arg3", o3) Define("arg4", o4) Define("arg5", o5)
  Define("arg6", o6) Define("arg7", o7) Define("arg8", o8) Define("arg9", o9)
end

-- Events that were renamed. PLAYER_LOGIN replaces VARIABLES_LOADED: newer
-- clients fire VARIABLES_LOADED at an unreliable moment.
local EVENTS = {
  VARIABLES_LOADED = { "PLAYER_LOGIN" },
  PLAYER_AURAS_CHANGED = { "UNIT_AURA", "PLAYER_MOUNT_DISPLAY_CHANGED" },
  UPDATE_INVENTORY_ALERTS = { "UPDATE_INVENTORY_ALERTS", "UPDATE_INVENTORY_DURABILITY" },
}

local function RegisterEvent(self, name)
  local register = getmetatable(self).__index.RegisterEvent
  for _, real in ipairs(EVENTS[name] or { name }) do
    -- an event this client does not have raises an error: skip it
    if pcall(register, self, real) and real ~= name then
      self.classicEvents = self.classicEvents or {}
      self.classicEvents[real] = name
    end
  end
end

local function SetScript(self, script, fn)
  local set = getmetatable(self).__index.SetScript
  if not fn then return set(self, script, nil) end
  if script == "OnEvent" then
    set(self, script, function(frame, event, ...)
      if event == "UNIT_AURA" and ... ~= "player" then return end
      local old = frame.classicEvents and frame.classicEvents[event]
      Call(fn, frame, old or event, ...)
    end)
  else
    set(self, script, function(frame, ...) Call(fn, frame, nil, ...) end)
  end
end

Define("CreateFrame", function(kind, name, parent, template)
  if not template and kind == "Frame" and _G.BackdropTemplateMixin then
    template = "BackdropTemplate"
  end
  local frame = _G.CreateFrame(kind, name, parent, template)
  frame.SetScript = SetScript
  frame.RegisterEvent = RegisterEvent
  return frame
end)

-- Lua 5.0 names -------------------------------------------------------------

Define("getglobal", function(name) return _G[name] end)
Define("table", setmetatable({ getn = function(t) return #t end }, { __index = table }))
Define("math", setmetatable({ mod = math.fmod }, { __index = math }))

-- Game functions that changed -------------------------------------------------

local SOUNDS = { RaidWarning = 8959 }
Define("PlaySound", function(sound, ...)
  return _G.PlaySound(SOUNDS[sound] or sound, ...)
end)

if not _G.IsRightMouseButtonDown then
  Define("IsRightMouseButtonDown", function() return IsMouseButtonDown("RightButton") end)
end

if not _G.GetNumPartyMembers then
  Define("GetNumPartyMembers", function() return GetNumSubgroupMembers() end)
end

if not _G.SendAddonMessage and C_ChatInfo then
  Define("SendAddonMessage", function(prefix, ...) return C_ChatInfo.SendAddonMessage(prefix, ...) end)
end

if not _G.IsAddOnLoaded and C_AddOns then
  Define("IsAddOnLoaded", C_AddOns.IsAddOnLoaded)
end
