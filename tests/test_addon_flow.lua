-- End-to-end test of the addon against a stubbed WoW API: load, flight map, tooltip, tickets,
-- landings, the window and /sf. Proves the code paths run and the pieces fit together; it does
-- NOT prove the real client behaves like the stubs (templates, events, tooltips).
-- Run from the repo root: lua5.1 tests/test_addon_flow.lua

local passed, failed = 0, 0
local function test(name, fn)
  local ok, err = pcall(fn)
  if ok then
    passed = passed + 1
    print("  ok   " .. name)
  else
    failed = failed + 1
    print("  FAIL " .. name .. "\n       " .. tostring(err))
  end
end
local function eq(actual, expected, what)
  if actual ~= expected then
    error((what or "value") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
  end
end

-- Minimal fake WoW API: frames accept any method; enough to run the addon's code paths.
-- Fake WoW API ---------------------------------------------------------------------------
local clock = 1000
function time()
  return clock
end
function date(f, t)
  return os.date(f, t)
end
strtrim = function(s)
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- A frame/widget that accepts any method call; a few methods keep state.
local methods = {
  SetScript = function(self, name, fn)
    self.scripts[name] = fn
  end,
  Show = function(self)
    self.shown = true
    if self.scripts.OnShow then
      self.scripts.OnShow(self)
    end
  end,
  Hide = function(self)
    self.shown = false
  end,
  IsShown = function(self)
    return self.shown
  end,
  SetChecked = function(self, v)
    self.checked = v
  end,
  GetChecked = function(self)
    return self.checked
  end,
  GetFontString = function()
    return {}
  end,
  GetPoint = function()
    return "CENTER", nil, "CENTER", 1, 2
  end,
  SetText = function(self, text)
    self.text = text
  end,
}
local function noop() end
local newObj
newObj = function()
  return setmetatable({ shown = true, scripts = {}, checked = false }, {
    __index = function(_, k)
      if methods[k] then
        return methods[k]
      elseif k:match("^Create") then
        return function()
          return newObj()
        end
      end
      return noop
    end,
  })
end

local frames = {}
function CreateFrame(_, name)
  local f = newObj()
  frames[#frames + 1] = f
  if name then
    _G[name] = f
  end
  return f
end
UIParent, TaxiFrame, GameTooltip = newObj(), newObj(), newObj()
local tooltip = {}
GameTooltip.AddLine = function(_, l)
  tooltip[#tooltip + 1] = l
end
local chat = {}
DEFAULT_CHAT_FRAME = {
  AddMessage = function(_, m)
    chat[#chat + 1] = m
  end,
}
UISpecialFrames, SlashCmdList = {}, {}
function DoesTemplateExist(name)
  return name ~= "BackdropTemplate" -- also exercise the no-template path
end
function UnitFactionGroup()
  return "Alliance"
end
function UnitName()
  return "Hero", "Brightwing" -- first name, surname (Forever)
end
local onTaxi = false
function UnitOnTaxi()
  return onTaxi
end
local hooks = {}
function hooksecurefunc(name, fn)
  hooks[name] = fn
end
TaxiNodeOnButtonEnter = noop

-- The open flight map: { name, type, cost } per node index.
local map
local function setMap(m)
  map = m
end
function NumTaxiNodes()
  return #map
end
function TaxiNodeName(i)
  return map[i][1] .. ", Somewhere"
end
function TaxiNodeGetType(i)
  return map[i][2]
end
function TaxiNodeCost(i)
  return map[i][3]
end

-- Load the addon -----------------------------------------------------------------------
local ns = {}
-- Every .lua file listed in SmartFlight.toc, in its order.
for line in io.lines("SmartFlight.toc") do
  local file = line:match("^([^#%s].-%.lua)%s*$")
  if file then
    assert(loadfile((file:gsub("\\", "/"))))("SmartFlight", ns)
  end
end

local function fire(event, ...)
  for _, f in ipairs(frames) do
    if f.scripts.OnEvent then
      f.scripts.OnEvent(f, event, ...)
    end
  end
end
local function button(i)
  return {
    GetID = function()
      return i
    end,
  }
end
local function hover(i)
  tooltip = {}
  hooks.TaxiNodeOnButtonEnter(button(i))
end
local function take(i)
  hooks.TakeTaxiNode(i)
end
local function fly(secs)
  onTaxi = true
  fire("PLAYER_CONTROL_LOST")
  clock = clock + secs
  onTaxi = false
  fire("PLAYER_CONTROL_GAINED")
end
local function tooltipHas(text)
  for _, l in ipairs(tooltip) do
    if l:find(text, 1, true) then
      return true
    end
  end
  return false
end

test("load, open the window, settings via /sf", function()
  fire("ADDON_LOADED", "SmartFlight")
  eq(type(hooks.TakeTaxiNode), "function", "TakeTaxiNode hooked")
  eq(type(hooks.TaxiNodeOnButtonEnter), "function", "TaxiNodeOnButtonEnter hooked")
  SlashCmdList.SMARTFLIGHT("")
  eq(SmartFlightWindow:IsShown(), true, "window shown")
  SlashCmdList.SMARTFLIGHT("fastest")
  eq(SmartFlightDB.settings.optimizeFor, "fastest", "fastest")
  SlashCmdList.SMARTFLIGHT("cheapest")
  SlashCmdList.SMARTFLIGHT("help")
end)

test("a split trip from the tooltip suggestion to arrival", function()
  -- Booty Bay, Honored (x0.9): Ironforge 612 direct; Darkshire 297 is the suggested first stop.
  setMap({ { "Booty Bay", "CURRENT", 0 }, { "Ironforge", "REACHABLE", 612 }, { "Stormwind", "REACHABLE", 567 },
    { "Sentinel Hill", "REACHABLE", 477 }, { "Darkshire", "REACHABLE", 297 } })
  fire("TAXIMAP_OPENED")
  hover(2)
  eq(tooltipHas("Cheaper with split tickets"), true, "suggestion shown")
  eq(tooltipHas("Darkshire > Sentinel Hill > Stormwind"), true, "stops")
  take(5)
  fly(175)
  eq(ns.NextStop(ns.PendingJourney(time())), "Sentinel Hill", "next ticket")
  for _, leg in ipairs({ { "Darkshire", "Sentinel Hill", 99, 93 }, { "Sentinel Hill", "Stormwind", 99, 82 },
    { "Stormwind", "Ironforge", 45, 259 } }) do
    setMap({ { leg[1], "CURRENT", 0 }, { leg[2], "REACHABLE", leg[3] } })
    fire("TAXIMAP_OPENED")
    take(2)
    fly(leg[4])
  end
  eq(SmartFlightCharDB.journey, nil, "journey done")
  eq(SmartFlightDB.stats.tripsCount, 1, "trips")
  eq(SmartFlightDB.recentTrips[1].saved, 612 - (297 + 99 + 99 + 45), "saved")
  eq(SmartFlightDB.recentTrips[1].character, "Hero Brightwing", "character: first name and surname")
  eq((ns.GetTime("Alliance", "Stormwind", "Ironforge")), 259, "measured time stored")
end)

test("flying to a stop that wasn't suggested counts nothing", function()
  setMap({ { "Booty Bay", "CURRENT", 0 }, { "Ironforge", "REACHABLE", 612 }, { "Sentinel Hill", "REACHABLE", 477 },
    { "Darkshire", "REACHABLE", 297 } })
  fire("TAXIMAP_OPENED")
  hover(2)
  take(3)
  fly(120)
  eq(SmartFlightCharDB.journey, nil, "no journey")
  eq(SmartFlightDB.stats.tripsCount, 1, "trips unchanged")
end)

test("no chat output outside debug mode", function()
  eq(#chat, 3, "only the replies to /sf fastest, cheapest and help")
end)

print(string.format("%d passed, %d failed", passed, failed))
if failed > 0 then
  os.exit(1)
end
