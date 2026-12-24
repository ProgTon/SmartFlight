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

-- A frame/widget that accepts any method call (capitalized key); a few methods keep state.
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
  GetParent = function(self)
    return self.parent
  end,
  SetShown = function(self, shown)
    if shown then
      self:Show()
    else
      self:Hide()
    end
  end,
  HookScript = function(self, name, fn)
    self.hooked = self.hooked or {}
    self.hooked[name] = fn
  end,
  GetWidth = function()
    return 140
  end,
  GetHeight = function()
    return 140
  end,
}
local function noop() end
local created = {} -- every font string, texture and line the addon created
local newObj
newObj = function(parent)
  return setmetatable({ shown = true, scripts = {}, checked = false, parent = parent }, {
    __index = function(_, k)
      if methods[k] then
        return methods[k]
      elseif k:match("^Create") then
        return function(self)
          local o = newObj(self)
          created[#created + 1] = o
          return o
        end
      elseif k:match("^%u") then
        return noop -- any other widget method (methods are capitalized; fields aren't)
      end
      return nil
    end,
  })
end

local frames = {}
function CreateFrame(_, name, parent)
  local f = newObj(parent)
  frames[#frames + 1] = f
  if name then
    _G[name] = f
  end
  return f
end
UIParent, TaxiFrame, GameTooltip = newObj(), newObj(), newObj()
_G.Minimap = newObj() -- used by LibDBIcon
local tooltip = {}
GameTooltip.AddLine = function(_, l)
  tooltip[#tooltip + 1] = l
end
GameTooltip.AddDoubleLine = function(_, l, r)
  tooltip[#tooltip + 1] = l .. "    " .. r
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
-- C_Timer.After callbacks wait in `timers` until runTimers() (the clock doesn't move).
local timers = {}
C_Timer = {
  After = function(_, fn)
    timers[#timers + 1] = fn
  end,
}
local function runTimers()
  local n = 0
  while #timers > 0 and n < 100 do
    table.remove(timers, 1)()
    n = n + 1
  end
end
local hooks = {}
function hooksecurefunc(name, fn)
  hooks[name] = fn
end
TaxiNodeOnButtonEnter = noop
function TakeTaxiNode(i) -- the real one is hooked with hooksecurefunc: the hook runs after it
  if hooks.TakeTaxiNode then
    hooks.TakeTaxiNode(i)
  end
end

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
-- Every file listed in SmartFlight.toc, in its order. An .xml file is followed to the scripts it
-- includes. Libraries (libs\\) come from the packager: loaded if present (after a packager build),
-- skipped if not; Broker.lua copes without them.
local function exists(path)
  local f = io.open(path)
  if f then
    f:close()
  end
  return f ~= nil
end
local function loadEntry(path)
  if path:match("%.xml$") then
    local dir = path:match("^(.*/)") or ""
    for line in io.lines(path) do
      local script = line:match('<Script file="([^"]+)"')
      if script then
        loadEntry(dir .. script:gsub("\\", "/"))
      end
    end
  else
    assert(loadfile(path))("SmartFlight", ns)
  end
end
ns.libsLoaded = exists("libs/LibStub/LibStub.lua")
for line in io.lines("SmartFlight.toc") do
  local file = line:match("^([^#%s].-%.%a+)%s*$")
  if file then
    file = file:gsub("\\", "/")
    if not file:match("^libs/") or ns.libsLoaded then
      loadEntry(file)
    end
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
  runTimers() -- take-off seen
  fire("PLAYER_CONTROL_LOST")
  clock = clock + secs
  onTaxi = false
  fire("PLAYER_CONTROL_GAINED")
end
-- The newest flight in the log.
local function lastFlight()
  local h = SmartFlightDB.history
  return ns.DecodeFlight(h, h.flights[#h.flights])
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
  eq(chat[#chat]:find("Destinations with two splits now start on the fastest.", 1, true) ~= nil, true,
    "/sf fastest reply")
  eq(SmartFlightDB.settings.preferred, "fastest", "/sf fastest")
  SlashCmdList.SMARTFLIGHT("cheapest")
  eq(SmartFlightDB.settings.preferred, "cheapest", "/sf cheapest")
  SlashCmdList.SMARTFLIGHT("help")
end)

test("a split trip from the tooltip suggestion to arrival", function()
  -- Booty Bay, Honored (x0.9): Ironforge 612 direct; Darkshire 297 is the suggested first stop.
  setMap({ { "Booty Bay", "CURRENT", 0 }, { "Ironforge", "REACHABLE", 612 }, { "Stormwind", "REACHABLE", 567 },
    { "Sentinel Hill", "REACHABLE", 477 }, { "Darkshire", "REACHABLE", 297 } })
  fire("TAXIMAP_OPENED")
  hover(2)
  eq(tooltipHas("Cheapest|r: "), true, "suggestion shown")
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
  local trip = ns.HistoryItems()[1]
  eq(trip.saved, 612 - (297 + 99 + 99 + 45), "saved")
  eq(trip.character, "Hero Brightwing", "character: first name and surname")
  eq((ns.GetTime("Alliance", "Stormwind", "Ironforge")), 259, "measured time stored")
  local s = SmartFlightDB.stats
  eq(#ns.HistoryItems(), 1, "the trip stands for its four flights")
  eq(#trip.legs, 4, "its four flights are kept as its legs")
  eq(s.flightsCount, 4, "flights")
  eq(s.splitFlights, 4, "split flights")
  eq(s.copperSpent, 297 + 99 + 99 + 45, "spent")
  eq(s.airTime, 175 + 93 + 82 + 259, "air time")
  -- Percentages are worked out from the logged flights: 72c off a direct 612c.
  local directPrice, directTime = ns.TripDirect(trip)
  eq(directPrice, 612, "direct price of the trip")
  eq(directTime ~= nil, true, "direct time of the trip")
  eq(ns.SavedPercent(s), " (12%)", "all-time share saved")
  s.tripsCount = 3
  eq(ns.SavedPercent(s), " (12% on 1 of 3 trips)", "older trips without flights")
  eq(ns.SavedPercent(s, true), "", "no room to say so")
  s.tripsCount = 1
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
  local f = lastFlight()
  eq(f.from .. ">" .. f.to, "Booty Bay>Sentinel Hill", "listed as a direct flight")
  eq(f.price, 477, "price paid")
  eq(f.duration, 120, "time in the air")
  eq(f.character, "Hero Brightwing", "character: first name and surname")
end)

test("real prices: splits through flight masters never visited (seen in game 2026-12-16)", function()
  -- Built-in segment prices from SmartFlight_Prices.lua; live prices as the game showed them
  -- (10% discount). Thelsamar and Ironforge maps were never opened in this test.
  local routes, discounts, listPrices = SmartFlightDB.routes, SmartFlightCharDB.discounts,
    SmartFlightCharDB.listPrices -- restored at the end
  SmartFlightDB.routes, SmartFlightCharDB.listPrices = {}, {}
  SmartFlightCharDB.discounts = { ["Booty Bay"] = 0.9 }
  setMap({ { "Menethil Harbor", "CURRENT", 0 }, { "Darkshire", "REACHABLE", 639 }, { "Thelsamar", "REACHABLE", 99 },
    { "Ironforge", "REACHABLE", 297 }, { "Stormwind", "REACHABLE", 342 }, { "Southshore", "REACHABLE", 297 } })
  fire("TAXIMAP_OPENED")
  hover(2)
  eq(tooltipHas("Thelsamar > Ironforge > Stormwind"), true, "Menethil Harbor > Darkshire stops")
  eq(tooltipHas("(save 99c, "), true, "full saving with the estimated discount at Thelsamar")
  eq(tooltipHas("(est.)"), true, "marked est.")

  SmartFlightCharDB.discounts = { ["Booty Bay"] = 0.9 }
  setMap({ { "Thelsamar", "CURRENT", 0 }, { "Southshore", "REACHABLE", 594 }, { "Ironforge", "REACHABLE", 99 },
    { "Menethil Harbor", "REACHABLE", 297 } })
  fire("TAXIMAP_OPENED")
  hover(2)
  eq(tooltipHas("Stopover: Ironforge"), true, "Thelsamar > Southshore via Ironforge")
  eq(tooltipHas("(save 1s 98c, "), true, "the saving seen in game")
  SmartFlightDB.routes, SmartFlightCharDB.discounts, SmartFlightCharDB.listPrices = routes, discounts, listPrices
end)

test("minimap button and display-addon data", function()
  if not ns.libsLoaded then
    print("       (libs/ not present: skipped; run after a packager build)")
    eq(ns.HasMinimapButton(), false, "no button without libraries")
    return
  end
  local ldb = LibStub("LibDataBroker-1.1")
  local obj = ldb:GetDataObjectByName("SmartFlight")
  eq(obj.text, "Saved 72c", "text for Titan Panel")
  eq(ns.HasMinimapButton(), true, "minimap button")
  SmartFlightWindow:Hide()
  obj.OnClick(nil, "LeftButton")
  eq(SmartFlightWindow:IsShown(), true, "left-click opens the window")
  SmartFlightWindow:Hide()
  obj.OnClick(nil, "RightButton")
  eq(SmartFlightWindow:IsShown(), true, "right-click opens the window too")
  local lines = {}
  obj.OnTooltipShow({ AddLine = function(_, l) lines[#lines + 1] = l end })
  eq(#lines >= 3, true, "tooltip lines")
  ns.SetMinimapButtonShown(false)
  eq(SmartFlightDB.settings.minimap.hide, true, "hidden setting saved")
  ns.SetMinimapButtonShown(true)
end)

test("no chat output outside debug mode", function()
  eq(#chat, 3, "only the replies to /sf fastest, cheapest and help")
end)

test("a ticket that never takes off records nothing", function()
  -- E.g. not enough money: the click happens, the flight doesn't.
  SmartFlightCharDB.journey, SmartFlightCharDB.flight = nil, nil
  setMap({ { "Booty Bay", "CURRENT", 0 }, { "Ironforge", "REACHABLE", 612 }, { "Darkshire", "REACHABLE", 297 } })
  fire("TAXIMAP_OPENED")
  hover(2)
  take(3)
  runTimers() -- still on the ground when the checks give up
  eq(SmartFlightCharDB.flight, nil, "no flight recorded")
  eq(SmartFlightCharDB.journey, nil, "no journey started")
  local before = ns.GetTime("Alliance", "Booty Bay", "Darkshire")
  clock = clock + 60
  fire("PLAYER_CONTROL_LOST") -- stunned a minute later
  clock = clock + 3
  fire("PLAYER_CONTROL_GAINED")
  eq((ns.GetTime("Alliance", "Booty Bay", "Darkshire")), before, "no bogus time stored")
end)

test("a newer ticket replaces one still waiting for take-off", function()
  setMap({ { "Booty Bay", "CURRENT", 0 }, { "Ironforge", "REACHABLE", 612 }, { "Darkshire", "REACHABLE", 297 } })
  fire("TAXIMAP_OPENED")
  take(3)
  take(2)
  fly(200)
  eq((ns.GetTime("Alliance", "Booty Bay", "Ironforge")), 200, "only the second ticket's flight is timed")
end)

test("a landing during a loading screen is listed without a time", function()
  setMap({ { "Booty Bay", "CURRENT", 0 }, { "Darkshire", "REACHABLE", 297 } })
  fire("TAXIMAP_OPENED")
  take(2)
  onTaxi = true
  runTimers()
  clock = clock + 400
  onTaxi = false
  fire("PLAYER_ENTERING_WORLD")
  local f = lastFlight()
  eq(f.to, "Darkshire", "listed")
  eq(f.price, 297, "price")
  eq(f.duration, nil, "no time")
  eq(SmartFlightCharDB.flight, nil, "measurement dropped")
end)

test("logged out in the air: listed, but the time isn't measured", function()
  setMap({ { "Booty Bay", "CURRENT", 0 }, { "Darkshire", "REACHABLE", 297 } })
  fire("TAXIMAP_OPENED")
  take(2)
  onTaxi = true
  runTimers()
  local before = ns.GetTime("Alliance", "Booty Bay", "Darkshire")
  clock = clock + 7200 -- two hours offline, then logging in while still on the taxi
  fire("PLAYER_ENTERING_WORLD", true, false)
  eq(SmartFlightCharDB.flight.interrupted, true, "marked")
  clock = clock + 60
  onTaxi = false
  fire("PLAYER_CONTROL_GAINED")
  local f = lastFlight()
  eq(f.to .. tostring(f.duration), "Darkshirenil", "listed without a time")
  eq(ns.GetTime("Alliance", "Booty Bay", "Darkshire"), before, "no bogus time stored")
end)

test("a /reload in the air still measures the flight", function()
  setMap({ { "Booty Bay", "CURRENT", 0 }, { "Darkshire", "REACHABLE", 297 } })
  fire("TAXIMAP_OPENED")
  take(2)
  onTaxi = true
  runTimers()
  clock = clock + 100
  fire("PLAYER_ENTERING_WORLD", false, true)
  eq(SmartFlightCharDB.flight.interrupted, nil, "not marked")
  clock = clock + 80
  onTaxi = false
  fire("PLAYER_CONTROL_GAINED")
  eq(lastFlight().duration, 180, "measured")
end)

local function textShown(pattern)
  for _, o in ipairs(created) do
    if type(o.text) == "string" and o.text:find(pattern, 1, true) then
      return o
    end
  end
  for _, f in ipairs(frames) do
    if type(f.text) == "string" and f.text:find(pattern, 1, true) and f.shown then
      return f
    end
  end
  return nil
end

test("window: tabs, history list, filters, search and scrolling", function()
  SmartFlightWindow:Show()
  local buttons, tabs = {}, {}
  for _, f in ipairs(frames) do
    if f.filterKey then
      buttons[f.filterKey] = f
    end
    if f.tabKey then
      tabs[f.tabKey] = f
    end
  end
  -- The list rows on show, top to bottom.
  local function shownRows()
    local out = {}
    for _, f in ipairs(frames) do
      if f.row and f.shown and f.parent.shown then
        out[#out + 1] = f
      end
    end
    return out
  end
  eq(SmartFlightDB.settings.windowTab, "history", "opens on History")
  eq(SmartFlightDB.settings.listFilter, "all", "default")
  eq(buttons.all.text, "|cffffffffAll|r", "selected button marked")
  buttons.direct.scripts.OnClick(buttons.direct)
  eq(SmartFlightDB.settings.listFilter, "direct", "direct selected")
  eq(buttons.direct.text, "|cffffffffDirect|r", "direct marked")
  eq(buttons.all.text, "All", "all unmarked")
  eq(#shownRows(), 1 + 5, "a month and five direct flights")
  buttons.split.scripts.OnClick(buttons.split)
  eq(SmartFlightDB.settings.listFilter, "split", "split selected")
  eq(#shownRows(), 1 + 1, "a month and the trip")
  buttons.all.scripts.OnClick(buttons.all)

  local s = SmartFlightDB.stats
  eq(ns.TotalsText(s, "direct"):find("5|r direct flights", 1, true) ~= nil, true, "direct count")
  eq(ns.TotalsText(s, "all"):find("9|r flights", 1, true) ~= nil, true, "all count")
  eq(ns.TotalsText(s, "split"):find("1|r split-ticket trip\n", 1, true) ~= nil, true, "split totals, singular")
  eq(ns.TotalsText({ flightsCount = 1 }, "all"):find("1|r flight,", 1, true) ~= nil, true, "one flight")

  local rows = shownRows()
  eq(#rows, 1 + 6, "a month, five flights and one trip")
  local month = rows[1].row
  eq(month.kind, "month", "month header first")
  eq(month.count, 9, "the month counts every flight, legs included")
  local label, value = ns.RowText(rows[2].row)
  eq(label:find("Booty Bay > Darkshire", 1, true) ~= nil, true, "flight route")
  eq(value, "2s 97c   3m 0s", "price and time")
  value = select(2, ns.RowText(rows[3].row))
  eq(value:find("2s 97c   |cff888888time unknown|r", 1, true) ~= nil, true, "flight without a time")
  local tripLine
  for _, l in ipairs(rows) do
    if l.row.kind == "trip" then
      tripLine = l
    end
  end
  label, value = ns.RowText(tripLine.row)
  eq(label:find("Booty Bay > Darkshire > Sentinel Hill > Stormwind > Ironforge", 1, true) ~= nil, true, "trip route")
  eq(value:find("saved 72c", 1, true) ~= nil, true, "trip saved")
  eq(select(2, ns.RowText({ kind = "flight", item = { time = 0, from = "A", to = "B" } })):find("price unknown", 1,
      true) ~= nil, true, "unknown price spelled out")

  -- Click the trip: its four flights show under it; again: hidden.
  tripLine.scripts.OnClick(tripLine)
  eq(#shownRows(), 1 + 6 + 4, "legs shown")
  tripLine = nil
  for _, l in ipairs(shownRows()) do
    if l.row.kind == "trip" then
      tripLine = l
    end
  end
  tripLine.scripts.OnClick(tripLine)
  eq(#shownRows(), 1 + 6, "legs hidden")
  -- Click the month: closed.
  local monthLine = shownRows()[1]
  monthLine.scripts.OnClick(monthLine)
  eq(#shownRows(), 1, "month closed")
  monthLine.scripts.OnClick(monthLine)
  eq(#shownRows(), 1 + 6, "month open")

  -- Search: flight master names.
  local box = SmartFlightWindowSearchBox
  box.GetText = function()
    return " Ironforge "
  end
  box.hooked.OnTextChanged(box)
  eq(#shownRows(), 1 + 2, "the trip and the flight to Ironforge")
  box.GetText = function()
    return "nowhere"
  end
  box.hooked.OnTextChanged(box)
  eq(#shownRows(), 0, "nothing matches")
  eq(textShown("Nothing matches.") ~= nil, true, "said so")
  box.GetText = function()
    return ""
  end
  box.hooked.OnTextChanged(box)

  -- Character: cycles All > Hero Brightwing > All.
  local charButton = textShown("All characters")
  charButton.scripts.OnClick(charButton, "LeftButton")
  eq(charButton.text, "Hero Brightwing", "one character")
  eq(#shownRows(), 1 + 6, "all of them are Hero's")
  charButton.scripts.OnClick(charButton, "LeftButton")
  eq(charButton.text, "All characters", "back to all")

  -- Overview and Settings tabs.
  tabs.overview.scripts.OnClick(tabs.overview)
  eq(SmartFlightDB.settings.windowTab, "overview", "overview selected")
  eq(textShown("Most flown routes") ~= nil, true, "overview sections")
  tabs.settings.scripts.OnClick(tabs.settings)
  eq(#shownRows(), 0, "no list on Settings")
  tabs.history.scripts.OnClick(tabs.history)
end)

test("window: a long history scrolls through reused rows", function()
  local saved = SmartFlightDB.history
  SmartFlightDB.history = nil
  ns.InitHistory(SmartFlightDB)
  for i = 1, 2000 do
    ns.LogFlight({ time = 86400 * 40 + i * 600, from = "Stormwind", to = "Ironforge", price = 45, duration = 100,
      character = "Hero Brightwing" })
  end
  local before = #frames
  SmartFlightWindow:Hide()
  SmartFlightWindow:Show()
  eq(#frames, before, "no new frames for 2000 flights")
  local first
  for _, f in ipairs(frames) do
    if f.row and f.shown and not first then
      first = f
    end
  end
  eq(first.row.kind, "month", "newest month on top")
  local wheel = first.parent.scripts.OnMouseWheel
  wheel(first.parent, -1) -- scroll down 3 rows
  eq(first.row.kind, "flight", "scrolled")
  for _ = 1, 2000 do
    wheel(first.parent, 1)
  end
  eq(first.row.kind, "month", "back at the top, and no further")
  SmartFlightDB.history = saved
  ns.InitHistory(SmartFlightDB)
  SmartFlightWindow:Hide()
  SmartFlightWindow:Show()
end)

test("a price of 0 when the map opens is read again on hover and purchase", function()
  -- Seen in game: TaxiNodeCost returned 0 for Darkshire at TAXIMAP_OPENED, 639 on hover.
  SmartFlightCharDB.journey, SmartFlightCharDB.flight = nil, nil
  local m = { { "Menethil Harbor", "CURRENT", 0 }, { "Darkshire", "REACHABLE", 0 }, { "Ironforge", "REACHABLE", 0 } }
  setMap(m)
  fire("TAXIMAP_OPENED")
  eq(ns.GetListPrice("Alliance", "Menethil Harbor", "Darkshire"), nil, "0 not stored")
  hover(2)
  eq(tooltipHas("Direct: |cffaaaaaaunknown price|r"), true, "still 0: unknown, not 0c")
  m[2][3], m[3][3] = 639, 512
  hover(2)
  eq(tooltipHas("Direct: |cffffffff6s 39c|r"), true, "price read again on hover")
  eq(ns.GetListPrice("Alliance", "Menethil Harbor", "Ironforge") ~= nil, true, "other prices stored too")
  m[2][3] = 0 -- after the click the map may answer 0 again; the known price is kept
  take(2)
  fly(300)
  eq(lastFlight().price, 639, "the ticket's real price is logged")
end)

test("a landing is seen when the taxi ends just after control comes back", function()
  -- Seen in game: at PLAYER_CONTROL_GAINED on landing, UnitOnTaxi is still true.
  SmartFlightCharDB.journey, SmartFlightCharDB.flight = nil, nil
  setMap({ { "Menethil Harbor", "CURRENT", 0 }, { "Ironforge", "REACHABLE", 297 } })
  fire("TAXIMAP_OPENED")
  take(2)
  onTaxi = true
  runTimers() -- take-off seen
  clock = clock + 150
  fire("PLAYER_CONTROL_GAINED") -- still on the taxi
  eq(SmartFlightCharDB.flight ~= nil, true, "not ended yet")
  table.remove(timers, 1)() -- half a second later, still on the taxi
  onTaxi = false
  table.remove(timers, 1)() -- off the taxi
  eq(SmartFlightCharDB.flight, nil, "landing seen")
  eq((ns.GetTime("Alliance", "Menethil Harbor", "Ironforge")), 150, "time measured")
  eq(#timers, 0, "no checks left running")
end)

test("still on the taxi after the checks: the flight stays open", function()
  SmartFlightCharDB.flight = { from = "A", to = "B", startTime = clock, speedFactor = 1 }
  onTaxi = true
  fire("PLAYER_CONTROL_GAINED")
  runTimers()
  eq(SmartFlightCharDB.flight ~= nil, true, "kept")
  eq(#timers, 0, "checks stopped")
  onTaxi = false
  SmartFlightCharDB.flight = nil
end)

test("the Trip section shows any flight under way", function()
  SmartFlightCharDB.journey, SmartFlightCharDB.flight = nil, nil
  onTaxi = false
  eq(ns.TripStatus():find("Not flying", 1, true) ~= nil, true, "on the ground")
  setMap({ { "Menethil Harbor", "CURRENT", 0 }, { "Ironforge", "REACHABLE", 297 } })
  fire("TAXIMAP_OPENED")
  take(2)
  onTaxi = true
  runTimers() -- take-off seen
  local text = ns.TripStatus()
  eq(text:find("Flying from |cffffffffMenethil Harbor|r to |cffffffffIronforge|r.", 1, true) ~= nil, true, "direct")
  local f = SmartFlightCharDB.flight
  eq(f.expectedExact, true, "measured earlier in these tests: exact")
  eq(text:find("Lands in |cffffffff2m 30s|r.", 1, true) ~= nil, true, "countdown")
  clock = clock + 100
  eq(ns.TripStatus():find("Lands in |cffffffff50s|r.", 1, true) ~= nil, true, "counting down")
  clock = clock + 60
  eq(ns.TripStatus():find("Landing any moment.", 1, true) ~= nil, true, "past the expected time")
  clock = clock - 160
  f.expectedExact = false
  eq(ns.TripStatus():find("Lands around |cffffffff" .. date("%H:%M", f.startTime + f.expected), 1, true) ~= nil,
      true, "built-in time: landing time, no countdown")
  f.interrupted = true
  eq(ns.TripStatus():find("Lands", 1, true), nil, "no landing time after logging in mid-air")
  f.interrupted, f.expectedExact = nil, true

  -- The window (open since an earlier test) started counting down at take-off: one check a second
  -- while it's open, stopping when it closes.
  eq(SmartFlightWindow:IsShown(), true, "window open")
  eq(#timers, 1, "countdown running")
  table.remove(timers, 1)()
  eq(#timers, 1, "next second scheduled")
  SmartFlightWindow:Show() -- refreshing again doesn't start a second countdown
  eq(#timers, 1, "one countdown")
  SmartFlightWindow:Hide()
  table.remove(timers, 1)()
  eq(#timers, 0, "stopped with the window closed")
  SmartFlightWindow:Show()
  eq(#timers, 1, "restarted when the window opens again")
  timers[1] = nil
  -- A split trip: first leg in the air.
  SmartFlightCharDB.journey = { to = "Ironforge", finalDestination = "Stormwind", path = { "Menethil Harbor",
    "Ironforge", "Stormwind" }, flown = { "Menethil Harbor", "Ironforge" }, paid = 297, tickets = 1, startTime = clock }
  eq(ns.TripStatus():find("Flying to |cffffffffIronforge|r, then on to |cffffffffStormwind|r.", 1, true) ~= nil,
      true, "split trip leg")
  clock = clock + 150
  onTaxi = false
  fire("PLAYER_CONTROL_GAINED")
  eq(ns.TripStatus():find("Continuing to", 1, true) ~= nil, true, "at the stop")
  SmartFlightCharDB.journey = nil
  eq(ns.TripStatus():find("Not flying", 1, true) ~= nil, true, "landed")
end)


test("hovering a destination with no split clears the panel's split, except on its stops", function()
  SmartFlightCharDB.journey = nil
  setMap({ { "Booty Bay", "CURRENT", 0 }, { "Ironforge", "REACHABLE", 612 }, { "Stormwind", "REACHABLE", 567 },
    { "Sentinel Hill", "REACHABLE", 477 }, { "Darkshire", "REACHABLE", 297 }, { "Nowhere Point", "REACHABLE", 100 } })
  fire("TAXIMAP_OPENED")
  runTimers()
  hover(2)
  eq(textShown("Split to |cffffffffIronforge|r") ~= nil, true, "offer in the panel")
  hover(5)
  eq(textShown("Split to |cffffffffIronforge|r") ~= nil, true, "kept on its first stop")
  hover(6)
  eq(textShown("Split to |cffffffffIronforge|r"), nil, "cleared on a destination with no split")
  eq(textShown("Hover a destination") ~= nil, true, "back to the hint")
  -- The Clear button empties the panel and the map by hand.
  hover(2)
  local clear = textShown("Clear")
  eq(clear ~= nil and clear.shown, true, "Clear shown with a split on the table")
  clear.scripts.OnClick(clear)
  eq(textShown("Split to |cffffffffIronforge|r"), nil, "cleared")
  eq(textShown("Hover a destination") ~= nil, true, "back to the hint")
  fire("TAXIMAP_CLOSED")
end)

test("Shift-click on a destination with a split takes the split, like Go", function()
  SmartFlightCharDB.journey = nil
  local shift = false
  IsShiftKeyDown = function()
    return shift
  end
  setMap({ { "Booty Bay", "CURRENT", 0 }, { "Ironforge", "REACHABLE", 612 }, { "Stormwind", "REACHABLE", 567 },
    { "Sentinel Hill", "REACHABLE", 477 }, { "Darkshire", "REACHABLE", 297 } })
  fire("TAXIMAP_OPENED")
  runTimers()
  local before = #frames
  local node = button(2)
  node.IsMouseOver = function()
    return true
  end
  tooltip = {}
  hooks.TaxiNodeOnButtonEnter(node)
  eq(tooltipHas("Shift-click to take"), true, "hint in the tooltip")
  eq(#frames, before, "no layer without Shift")
  shift = true
  fire("MODIFIER_STATE_CHANGED", "LSHIFT", 1)
  local layer = frames[#frames]
  eq(#frames, before + 1, "layer made")
  eq(layer.shown, true, "layer over the node")
  layer.scripts.OnClick(layer)
  eq(layer.shown, false, "layer gone after the click")
  fly(175)
  eq(SmartFlightCharDB.journey and SmartFlightCharDB.journey.to, "Darkshire", "flew to the first stop")
  eq(SmartFlightCharDB.journey.autoFly, true, "counts as Go: flies on at the stops")
  shift = false
  fire("MODIFIER_STATE_CHANGED", "LSHIFT", 0)
  fire("TAXIMAP_CLOSED")
  SmartFlightCharDB.journey = nil
  IsShiftKeyDown = nil
end)

test("the split on the table: side panel, map route and Go button", function()
  SmartFlightCharDB.journey = nil
  local drawn
  local show = ns.ShowRouteOnMap
  ns.ShowRouteOnMap = function(path, buttonOf)
    drawn = table.concat(path, ">")
    return show(path, buttonOf)
  end
  setMap({ { "Booty Bay", "CURRENT", 0 }, { "Ironforge", "REACHABLE", 612 }, { "Stormwind", "REACHABLE", 567 },
    { "Sentinel Hill", "REACHABLE", 477 }, { "Darkshire", "REACHABLE", 297 } })
  fire("TAXIMAP_OPENED")
  runTimers()
  eq(textShown("Hover a destination") ~= nil, true, "empty panel hint")
  hover(2)
  eq(textShown("Split to |cffffffffIronforge|r") ~= nil, true, "offer in the panel")
  eq(textShown("Stopovers: Darkshire > Sentinel Hill > Stormwind") ~= nil, true, "stops in the panel")
  eq(drawn, "Booty Bay>Darkshire>Sentinel Hill>Stormwind>Ironforge", "route drawn on the map")
  -- Hovering the first stop to click it keeps the offer.
  hover(5)
  eq(textShown("Split to |cffffffffIronforge|r") ~= nil, true, "offer kept")
  -- Go buys the first ticket, and the trip is tracked as with a click on the map.
  local go = textShown("Go to Darkshire")
  eq(go ~= nil, true, "Go button")
  go.scripts.OnClick(go)
  fly(175)
  eq(SmartFlightCharDB.journey and SmartFlightCharDB.journey.finalDestination, "Ironforge", "trip tracked")
  -- At the stop: Go buys the next ticket, and the rest of the trip is drawn.
  setMap({ { "Darkshire", "CURRENT", 0 }, { "Sentinel Hill", "REACHABLE", 99 }, { "Stormwind", "REACHABLE", 297 } })
  fire("TAXIMAP_OPENED")
  eq(drawn, "Darkshire>Sentinel Hill>Stormwind>Ironforge", "rest of the trip drawn")
  eq(textShown("Go to Sentinel Hill") ~= nil, true, "Go to the next stop")
  fire("TAXIMAP_CLOSED")
  SmartFlightCharDB.journey = nil
  ns.ShowRouteOnMap = show
end)

test("map drawings can be switched off, from the panel or the window, in step", function()
  SmartFlightCharDB.journey = nil
  local drawn, cleared
  local show, clear = ns.ShowRouteOnMap, ns.ClearRouteOnMap
  ns.ShowRouteOnMap = function(path)
    drawn = table.concat(path, ">")
  end
  ns.ClearRouteOnMap = function()
    cleared = true
  end
  setMap({ { "Booty Bay", "CURRENT", 0 }, { "Ironforge", "REACHABLE", 612 }, { "Stormwind", "REACHABLE", 567 },
    { "Sentinel Hill", "REACHABLE", 477 }, { "Darkshire", "REACHABLE", 297 } })
  fire("TAXIMAP_OPENED")
  runTimers()
  -- The panel's checkbox (the label is a font string on it).
  local panelCheck = textShown("Draw routes on the map").parent
  eq(panelCheck.checked, true, "on by default")
  panelCheck.checked = false
  panelCheck.scripts.OnClick(panelCheck)
  eq(SmartFlightDB.settings.mapDrawings, false, "switched off from the panel")
  eq(cleared, true, "drawing removed")
  drawn = nil
  hover(2)
  eq(drawn, nil, "nothing drawn while off")
  eq(textShown("Split to |cffffffffIronforge|r") ~= nil, true, "the panel still shows the split")
  eq(tooltipHas("Cheapest|r: "), true, "the tooltip still shows it")
  local windowCheck = textShown("Draw routes on the flight map").parent
  eq(windowCheck.checked, false, "the window's checkbox follows")
  windowCheck.checked = true
  windowCheck.scripts.OnClick(windowCheck)
  eq(panelCheck.checked, true, "the panel's checkbox follows the window")
  eq(drawn, "Booty Bay>Darkshire>Sentinel Hill>Stormwind>Ironforge", "drawn again")
  -- Every setting is in the panel.
  for _, label in ipairs({ "Fly On at stops", "Debug info" }) do
    eq(textShown(label) ~= nil, true, label .. " in the panel")
  end
  -- Hovering a panel setting shows the description the window shows under it.
  for k in pairs(tooltip) do
    tooltip[k] = nil
  end
  panelCheck.hooked.OnEnter(panelCheck)
  eq(tooltipHas(ns.SETTING_NOTES.mapDrawings), true, "the panel setting's description on hover")
  eq(textShown(ns.SETTING_NOTES.mapDrawings) ~= nil, true, "the same text in the window")
  fire("TAXIMAP_CLOSED")
  ns.ShowRouteOnMap, ns.ClearRouteOnMap = show, clear
end)

test("at a stop the next ticket is bought automatically, unless Shift is held or it's off", function()
  local shift = false
  IsShiftKeyDown = function()
    return shift
  end
  local function startTrip()
    SmartFlightCharDB.journey = nil
    setMap({ { "Booty Bay", "CURRENT", 0 }, { "Ironforge", "REACHABLE", 612 }, { "Stormwind", "REACHABLE", 567 },
      { "Sentinel Hill", "REACHABLE", 477 }, { "Darkshire", "REACHABLE", 297 } })
    fire("TAXIMAP_OPENED")
    hover(2)
    local go = textShown("Go to Darkshire")
    go.scripts.OnClick(go)
    fly(175)
    fire("TAXIMAP_CLOSED")
    eq(ns.NextStop(ns.PendingJourney(time())), "Sentinel Hill", "at the first stop")
  end
  local stopMap = { { "Darkshire", "CURRENT", 0 }, { "Sentinel Hill", "REACHABLE", 0 },
    { "Stormwind", "REACHABLE", 297 } }

  -- Price 0 when the map opens: waits for it, then flies on.
  startTrip()
  setMap(stopMap)
  fire("TAXIMAP_OPENED")
  stopMap[2][3] = 99
  onTaxi = true
  runTimers()
  eq(SmartFlightCharDB.journey.to, "Sentinel Hill", "flew on to the next stop")
  eq(SmartFlightCharDB.journey.paid, 297 + 99, "real price paid")
  clock = clock + 90
  onTaxi = false
  fire("PLAYER_CONTROL_GAINED")
  runTimers()
  fire("TAXIMAP_CLOSED")

  -- Shift held: stays.
  startTrip()
  shift = true
  setMap(stopMap)
  fire("TAXIMAP_OPENED")
  runTimers()
  eq(SmartFlightCharDB.journey.at, "Darkshire", "Shift: still at the stop")
  fire("TAXIMAP_CLOSED")
  shift = false

  -- Trip started with a click on the stop (maybe just a flight there): stays.
  SmartFlightCharDB.journey = nil
  setMap({ { "Booty Bay", "CURRENT", 0 }, { "Ironforge", "REACHABLE", 612 }, { "Stormwind", "REACHABLE", 567 },
    { "Sentinel Hill", "REACHABLE", 477 }, { "Darkshire", "REACHABLE", 297 } })
  fire("TAXIMAP_OPENED")
  hover(2)
  hover(5)
  take(5)
  fly(175)
  fire("TAXIMAP_CLOSED")
  clock = clock + 120
  setMap(stopMap)
  fire("TAXIMAP_OPENED")
  runTimers()
  eq(SmartFlightCharDB.journey.at, "Darkshire", "map click: still at the stop")
  -- Go at the stop then buys the next ticket, and the trip flies on from there.
  local go = textShown("Go to Sentinel Hill")
  go.scripts.OnClick(go)
  onTaxi = true
  runTimers()
  eq(SmartFlightCharDB.journey.autoFly, true, "Go: flies on from the next stop")
  clock = clock + 90
  onTaxi = false
  fire("PLAYER_CONTROL_GAINED")
  runTimers()
  fire("TAXIMAP_CLOSED")

  -- The fly-on warning: on the Go button, and on the stop's flight master (recognised from an
  -- earlier visit, by the NPC ID in its GUID) before talking to them.
  local units = { npc = "Creature-0-1-0-1-352-00001", mouseover = "Creature-0-1-0-1-352-00002" }
  UnitGUID = function(unit)
    return units[unit]
  end
  startTrip()
  setMap(stopMap)
  shift = true
  fire("TAXIMAP_OPENED") -- this visit teaches SmartFlight who Darkshire's flight master is
  runTimers()
  shift = false
  eq(SmartFlightDB.flightMasters[352], "Darkshire", "flight master remembered")
  fire("TAXIMAP_CLOSED")
  GameTooltip:Show()
  tooltip = {}
  fire("UPDATE_MOUSEOVER_UNIT")
  runTimers()
  eq(tooltipHas("Talking to this flight master flies you on to Sentinel Hill"), true, "warning on the flight master")
  units.mouseover = "Creature-0-1-0-1-999-00003"
  tooltip = {}
  fire("UPDATE_MOUSEOVER_UNIT")
  runTimers()
  eq(tooltipHas("flies you on"), false, "not on another NPC")
  units.mouseover = "Player-6949-02AD118C"
  fire("UPDATE_MOUSEOVER_UNIT")
  runTimers()
  eq(tooltipHas("flies you on"), false, "not on a player")
  SmartFlightCharDB.journey = nil
  setMap({ { "Booty Bay", "CURRENT", 0 }, { "Ironforge", "REACHABLE", 612 }, { "Stormwind", "REACHABLE", 567 },
    { "Sentinel Hill", "REACHABLE", 477 }, { "Darkshire", "REACHABLE", 297 } })
  fire("TAXIMAP_OPENED")
  hover(2)
  go = textShown("Go to Darkshire")
  tooltip = {}
  go.scripts.OnEnter(go)
  eq(tooltipHas("Fly to Darkshire"), true, "Go: where it flies")
  eq(tooltipHas("Then on to Ironforge via Sentinel Hill > Stormwind, a new ticket at each stop."), true, "Go: the rest")
  eq(tooltipHas("Fly On at stops: on"), true, "Go: the setting")
  eq(tooltipHas("To talk to the flight master at a stop without flying on, hold Shift while you talk."), true,
    "Go: how to stay")
  fire("TAXIMAP_CLOSED")
  UnitGUID = nil

  -- Setting off: stays.
  startTrip()
  SmartFlightDB.settings.autoFly = false
  setMap(stopMap)
  fire("TAXIMAP_OPENED")
  runTimers()
  eq(SmartFlightCharDB.journey.at, "Darkshire", "off: still at the stop")
  fire("TAXIMAP_CLOSED")
  SmartFlightDB.settings.autoFly = true
  SmartFlightCharDB.journey = nil
end)

test("the Go button waits for the ticket's price before buying", function()
  SmartFlightDB.settings.autoFly = false
  SmartFlightCharDB.journey = nil
  setMap({ { "Booty Bay", "CURRENT", 0 }, { "Ironforge", "REACHABLE", 612 }, { "Stormwind", "REACHABLE", 567 },
    { "Sentinel Hill", "REACHABLE", 477 }, { "Darkshire", "REACHABLE", 297 } })
  fire("TAXIMAP_OPENED")
  hover(2)
  local go = textShown("Go to Darkshire")
  go.scripts.OnClick(go)
  fly(175)
  local stopMap = { { "Darkshire", "CURRENT", 0 }, { "Sentinel Hill", "REACHABLE", 0 } }
  setMap(stopMap)
  fire("TAXIMAP_OPENED")
  go = textShown("Go to Sentinel Hill")
  go.scripts.OnClick(go) -- price still 0: waits
  eq(SmartFlightCharDB.journey.tickets, 1, "nothing bought yet")
  stopMap[2][3] = 99
  onTaxi = true
  runTimers()
  eq(SmartFlightCharDB.journey.paid, 297 + 99, "bought at the real price")
  clock = clock + 93
  onTaxi = false
  fire("PLAYER_CONTROL_GAINED")
  runTimers()
  eq(lastFlight().price, 99, "logged with its price")
  fire("TAXIMAP_CLOSED")
  SmartFlightCharDB.journey = nil
  SmartFlightDB.settings.autoFly = true
end)

-- Made-up flight masters, so each case is exact: direct 1000c / 200 s from Alpha to Omega; Beta is
-- the cheap stop, Gamma the fast one.
local function madeUp(extra)
  local function leg(from, to, price, secs)
    ns.DefaultTimes.Alliance[from] = ns.DefaultTimes.Alliance[from] or {}
    ns.DefaultTimes.Alliance[from][to] = { cost = 0, time = secs }
    ns.SegmentPrices.Alliance[from] = ns.SegmentPrices.Alliance[from] or {}
    ns.SegmentPrices.Alliance[from][to] = price
  end
  for _, from in ipairs({ "Alpha", "Beta", "Gamma", "Hub", "Slow" }) do
    ns.DefaultTimes.Alliance[from], ns.SegmentPrices.Alliance[from] = nil, nil
  end
  leg("Alpha", "Omega", nil, 200)
  leg("Alpha", "Beta", 100, 150)
  leg("Alpha", "Gamma", 900, 60)
  leg("Beta", "Omega", 200, 100)
  leg("Gamma", "Omega", 500, 50)
  for _, l in ipairs(extra or {}) do
    leg(l[1], l[2], l[3], l[4])
  end
  SmartFlightCharDB.discounts, SmartFlightDB.standingDiscount = {}, {}
  SmartFlightCharDB.journey, SmartFlightCharDB.flight = nil, nil
  SmartFlightDB.routes = {}
  SmartFlightCharDB.knownNodes.Slow = true -- a stop that isn't on the made-up map
  -- Omega 1000 direct; the stops as the open map prices them.
  local m = { { "Alpha", "CURRENT", 0 }, { "Omega", "REACHABLE", 1000 }, { "Beta", "REACHABLE", 100 },
    { "Gamma", "REACHABLE", 900 }, { "Hub", "REACHABLE", 100 } }
  fire("TAXIMAP_CLOSED")
  setMap(m)
  fire("TAXIMAP_OPENED")
  runTimers()
  return m
end

local shiftDown = false
local function keys(shift, key)
  shiftDown = shift
  fire("MODIFIER_STATE_CHANGED", key or "LSHIFT", shift and 1 or 0)
end
local function hoverOver(i)
  local node = button(i)
  node.IsMouseOver = function()
    return true
  end
  tooltip = {}
  hooks.TaxiNodeOnButtonEnter(node)
end
-- The cover button over a node, if one is up.
local function cover()
  for _, f in ipairs(frames) do
    if f.node and f.split then
      return f.shown and f or nil
    end
  end
  return nil
end
-- The frame that takes the scroll wheel over a node, if it is up.
local function wheelFrame()
  for _, f in ipairs(frames) do
    if f.scripts.OnMouseWheel and f.node then
      return f
    end
  end
  return nil
end
-- Scrolls over the node last hovered: 1 up (cheapest), -1 down (fastest). The game's handler
-- starts the tooltip over.
local function scroll(delta)
  local layer = wheelFrame()
  eq(layer and layer.shown, true, "wheel over the node")
  local real = TaxiNodeOnButtonEnter
  TaxiNodeOnButtonEnter = function(node)
    tooltip = {}
    hooks.TaxiNodeOnButtonEnter(node)
  end
  layer.scripts.OnMouseWheel(layer, delta)
  TaxiNodeOnButtonEnter = real
end
local function goButtons()
  local out = {}
  for _, f in ipairs(frames) do
    if f.shown and f.split and not f.node then
      out[#out + 1] = f
    end
  end
  return out
end

test("tooltip and panel: two different splits, cheapest only, fastest only, both, none", function()
  madeUp()
  hover(2)
  local est = " |cffaaaaaa(est.)|r, "
  eq(tooltipHas("Cheapest|r: 3s 0c |cff33ff66(save 7s 0c, 70%)|r" .. est .. "4m 25s |cffffaa00(+1m 5s, +33%)|r"), true,
    "cheapest line")
  eq(tooltipHas("  Fastest: 14s 0c (+4s 0c, +40%) (est.), 2m 5s (-1m 15s, -38%)"), true, "fastest line")
  eq(tooltipHas("> |cff33ff66Cheapest|r: "), true, "cheapest marked")
  eq(tooltipHas("|cff999999  Fastest: 14s 0c"), true, "fastest dimmed, without colour codes")
  eq(tooltipHas("Scroll to switch, Shift-click to take"), true, "hint")
  eq(textShown("> |cff33ff66Cheapest|r") ~= nil, true, "marked in the panel")
  local go = goButtons()
  eq(#go, 2, "two Go buttons")
  eq(go[1].text .. ", " .. go[2].text, "Go to Beta, Go to Gamma", "one each")

  madeUp({ { "Gamma", "Omega", 500, 300 } }) -- Gamma is slow now
  hover(2)
  eq(tooltipHas("Cheapest|r: "), true, "cheapest only")
  eq(tooltipHas("Fastest|r"), false, "no fastest block")
  eq(#goButtons(), 1, "one Go button")

  madeUp({ { "Beta", "Omega", 2000, 100 } }) -- Beta costs more than direct now
  hover(2)
  eq(tooltipHas("Cheapest|r"), false, "no cheapest block")
  eq(tooltipHas("Fastest|r: "), true, "fastest only")

  madeUp({ { "Gamma", "Omega", nil, 50 } })
  hover(2)
  eq(tooltipHas("  Fastest: unknown price, 2m 5s"), true, "fastest with an unknown price")

  madeUp({ { "Alpha", "Beta", 100, 40 }, { "Beta", "Omega", 200, 40 } })
  hover(2)
  eq(tooltipHas("Cheapest and fastest|r: "), true, "one block")
  eq(tooltipHas("Shift-click to take"), true, "hint")
  eq(tooltipHas("Scroll to switch"), false, "nothing to switch")
  eq(wheelFrame() and wheelFrame().shown or false, false, "no wheel")
  eq(tooltipHas("Fastest|r: "), false, "not listed twice")
  eq(#goButtons(), 1, "one button")

  local m = madeUp({ { "Alpha", "Gamma", 2000, 300 } })
  m[3][3], m[4][3] = 2000, 2000
  hover(2)
  eq(tooltipHas("No split worth taking: fly direct."), true, "no split")
  eq(#goButtons(), 0, "no Go")
  eq(textShown("Hover a destination to compare flights.") ~= nil, true, "panel hint")
end)

local sameFirst = { { "Alpha", "Hub", 100, 20 }, { "Hub", "Omega", 600, 20 }, { "Hub", "Slow", 10, 200 },
  { "Slow", "Omega", 10, 200 } }
local function shiftClick()
  keys(true)
  local layer = cover()
  eq(layer ~= nil, true, "cover button")
  layer.scripts.OnClick(layer)
  fly(20)
  keys(false)
  return table.concat(SmartFlightCharDB.journey.path, ">")
end

test("scrolling picks what Shift-click takes, even with the same first stop, and is remembered", function()
  IsShiftKeyDown = function()
    return shiftDown
  end
  madeUp(sameFirst)
  hoverOver(2)
  scroll(-1)
  eq(SmartFlightDB.settings.preferred, "fastest", "down")
  eq(tooltipHas("> |cff66ccffFastest|r: "), true, "marker moved")
  eq(tooltipHas("|cff999999  Cheapest: "), true, "the other dimmed")
  eq(textShown("> |cff66ccffFastest|r") ~= nil, true, "panel marker moved")
  eq(shiftClick(), "Alpha>Hub>Omega", "fastest")

  madeUp(sameFirst)
  hoverOver(2)
  eq(tooltipHas("> |cff66ccffFastest|r: "), true, "starts on the last pick")
  ns.InitDB()
  eq(SmartFlightDB.settings.preferred, "fastest", "kept over a reload")
  scroll(-1)
  eq(SmartFlightDB.settings.preferred, "fastest", "the same way twice changes nothing")
  scroll(1)
  eq(shiftClick(), "Alpha>Hub>Slow>Omega", "cheapest again")

  -- Scrolling while Shift is held changes what the click takes.
  madeUp(sameFirst)
  hoverOver(2)
  keys(true)
  scroll(-1)
  eq(table.concat(cover().split.path, ">"), "Alpha>Hub>Omega", "the cover follows")
  keys(false)
  eq(cover(), nil, "released")

  -- A plain click on the shared first stop: the selected split.
  take(5)
  fly(20)
  eq(table.concat(SmartFlightCharDB.journey.path, ">"), "Alpha>Hub>Omega", "selected first")
  SmartFlightDB.settings.preferred = "cheapest"
  fire("TAXIMAP_CLOSED")
  SmartFlightCharDB.journey = nil
  IsShiftKeyDown = nil
end)

test("one split ignores the pick, and the wheel is only over two different splits", function()
  IsShiftKeyDown = function()
    return shiftDown
  end
  madeUp()
  hover(2)
  eq(wheelFrame().shown, true, "two splits")
  hover(3) -- Beta: no split
  eq(wheelFrame().shown, false, "hidden on another hover")
  hover(2)
  fire("TAXIMAP_CLOSED")
  eq(wheelFrame().shown, false, "hidden at map close")

  madeUp({ { "Gamma", "Omega", 500, 300 } }) -- cheapest only
  SmartFlightDB.settings.preferred = "fastest"
  hoverOver(2)
  eq(wheelFrame().shown, false, "one split: the wheel is left alone")
  eq(shiftClick(), "Alpha>Beta>Omega", "takes it")
  eq(SmartFlightDB.settings.preferred, "fastest", "pick unchanged")

  madeUp({ { "Beta", "Omega", 2000, 100 } }) -- fastest only
  SmartFlightDB.settings.preferred = "cheapest"
  hoverOver(2)
  eq(shiftClick(), "Alpha>Gamma>Omega", "takes the fastest")
  eq(SmartFlightDB.settings.preferred, "cheapest", "pick unchanged")
  fire("TAXIMAP_CLOSED")
  SmartFlightCharDB.journey = nil
  IsShiftKeyDown = nil
end)

test("scrolling during a price wait doesn't change the purchase", function()
  local m = madeUp()
  m[3][3], m[4][3] = 0, 0
  fire("TAXIMAP_CLOSED")
  fire("TAXIMAP_OPENED")
  runTimers()
  hoverOver(2)
  local go = goButtons()[1]
  go.scripts.OnClick(go)
  scroll(-1)
  m[3][3], m[4][3] = 100, 900
  onTaxi = true
  runTimers()
  eq(table.concat(SmartFlightCharDB.journey.path, ">"), "Alpha>Beta>Omega", "the clicked split")
  onTaxi = false
  SmartFlightCharDB.journey, SmartFlightCharDB.flight = nil, nil
  SmartFlightDB.settings.preferred = "cheapest"
  fire("TAXIMAP_CLOSED")
end)

test("the map draws the selected split only, in its colour", function()
  local drawn, show = nil, ns.ShowRouteOnMap
  ns.ShowRouteOnMap = function(path, _, _, kind)
    drawn = table.concat(path, ">") .. " " .. kind
  end
  madeUp()
  hover(2)
  eq(drawn, "Alpha>Beta>Omega cheapest", "cheapest")
  scroll(-1)
  eq(drawn, "Alpha>Gamma>Omega fastest", "fastest")
  SlashCmdList.SMARTFLIGHT("cheapest")
  eq(drawn, "Alpha>Beta>Omega cheapest", "/sf redraws")
  madeUp({ { "Alpha", "Beta", 100, 40 }, { "Beta", "Omega", 200, 40 } })
  hover(2)
  eq(drawn, "Alpha>Beta>Omega cheapest", "both: green")
  ns.ShowRouteOnMap = show
  fire("TAXIMAP_CLOSED")
end)

test("both Go buttons buy their own split, and a hover during the price wait doesn't change it", function()
  for n, path in ipairs({ "Alpha>Beta>Omega", "Alpha>Gamma>Omega" }) do
    local m = madeUp()
    hover(2)
    local go = goButtons()[n]
    tooltip = {}
    go.scripts.OnEnter(go)
    eq(tooltipHas("Fly to " .. (n == 1 and "Beta" or "Gamma")), true, "Go tooltip is its own split's")
    m[3][3], m[4][3] = 0, 0 -- the prices not loaded yet
    fire("TAXIMAP_CLOSED")
    fire("TAXIMAP_OPENED")
    runTimers()
    hover(2)
    go = goButtons()[n]
    go.scripts.OnClick(go)
    eq(SmartFlightCharDB.journey, nil, "waiting for the price")
    hover(5) -- another destination: the offer goes
    m[3][3], m[4][3] = 100, 900
    onTaxi = true
    runTimers()
    eq(table.concat(SmartFlightCharDB.journey.path, ">"), path, "the chosen split")
    onTaxi = false
    SmartFlightCharDB.journey, SmartFlightCharDB.flight = nil, nil
  end
  fire("TAXIMAP_CLOSED")
end)

test("a split picked at a stop of another trip replaces that trip", function()
  madeUp({ { "Beta", "Slow", 10, 50 }, { "Slow", "Omega", 10, 50 }, { "Slow", "Hub", 10, 50 },
    { "Beta", "Hub", 5000, 900 } })
  hover(2)
  take(3) -- a plain click on Beta, the first stop toward Omega
  fly(150)
  eq(table.concat(SmartFlightCharDB.journey.path, ">"), "Alpha>Beta>Slow>Omega", "first trip")
  setMap({ { "Beta", "CURRENT", 0 }, { "Hub", "REACHABLE", 5000 }, { "Slow", "REACHABLE", 10 } })
  fire("TAXIMAP_OPENED")
  runTimers()
  IsShiftKeyDown = function()
    return shiftDown
  end
  hoverOver(2)
  keys(true)
  local layer = cover()
  layer.scripts.OnClick(layer) -- to Hub, also through Slow
  keys(false)
  fly(50)
  eq(table.concat(SmartFlightCharDB.journey.path, ">"), "Beta>Slow>Hub", "the picked split")
  eq(ns.NextStop(SmartFlightCharDB.journey), "Hub", "flies on to Hub, not Omega")
  IsShiftKeyDown = nil
  SmartFlightCharDB.journey = nil
  fire("TAXIMAP_CLOSED")
end)

test("Shift-click takes the hovered destination's split while the panel keeps another", function()
  madeUp({ { "Beta", "Omega", 200, 100 }, { "Hub", "Beta", 10, 30 } })
  map[3][3] = 400 -- Beta: 400 direct, 110 through Hub
  hover(2)
  SmartFlightCharDB.knownNodes.Hub = true
  ns.SegmentPrices.Alliance.Alpha.Beta = 100
  local before = SmartFlightCharDB.journey
  eq(before, nil, "no trip yet")
  IsShiftKeyDown = function()
    return shiftDown
  end
  hoverOver(3)
  eq(tooltipHas("Stopover: Hub"), true, "Beta's own split")
  eq(tooltipHas("Shift-click to take"), true, "with its key")
  keys(true)
  local layer = cover()
  eq(layer ~= nil, true, "cover button")
  layer.scripts.OnClick(layer)
  fly(50)
  keys(false)
  eq(table.concat(SmartFlightCharDB.journey.path, ">"), "Alpha>Hub>Beta", "Beta's split")
  IsShiftKeyDown = nil
  SmartFlightCharDB.journey = nil
  fire("TAXIMAP_CLOSED")
end)

test("a direct price that loads after the hover still gives a trip that flies on", function()
  IsShiftKeyDown = function()
    return shiftDown
  end
  local m = madeUp()
  m[2][3], m[4][3] = 0, 0
  fire("TAXIMAP_CLOSED")
  fire("TAXIMAP_OPENED")
  runTimers()
  hoverOver(2)
  eq(tooltipHas("Direct: |cffaaaaaaunknown price|r"), true, "not loaded yet")
  m[2][3], m[4][3] = 1000, 900
  keys(true)
  local layer = cover()
  layer.scripts.OnClick(layer)
  fly(60)
  keys(false)
  eq(SmartFlightCharDB.journey.directPrice, 1000, "the price loaded by the click")
  eq(SmartFlightCharDB.journey.autoFly, true, "flies on")
  IsShiftKeyDown = nil
  SmartFlightCharDB.journey = nil
  fire("TAXIMAP_CLOSED")
end)

test("Clear drops both splits", function()
  madeUp()
  hover(2)
  local clear = textShown("Clear")
  clear.scripts.OnClick(clear)
  eq(#goButtons(), 0, "no Go buttons")
  eq(textShown("Stopover: "), nil, "no blocks")
  fire("TAXIMAP_CLOSED")
end)

test("the old mode setting becomes the preferred split", function()
  for _, case in ipairs({ { "fastest", "fastest" }, { "cheapest", "cheapest" }, { nil, "cheapest" } }) do
    SmartFlightDB.settings.preferred, SmartFlightDB.settings.optimizeFor = nil, case[1]
    ns.InitDB()
    eq(SmartFlightDB.settings.preferred, case[2], "preferred from " .. tostring(case[1]))
    eq(SmartFlightDB.settings.optimizeFor, nil, "optimizeFor")
  end
end)

test("a split never stops at a flight master the character hasn't discovered", function()
  -- Hub makes the cheapest route (its price at Alpha was seen earlier), but isn't discovered: the map
  -- lists it as "NONE", and versions up to 0.9.0 had saved it as known.
  madeUp({ { "Beta", "Hub", 10, 20 }, { "Hub", "Omega", 10, 20 } })
  SmartFlightCharDB.knownNodes.Hub, SmartFlightCharDB.knownNodes.Slow = true, nil
  local m = { { "Alpha", "CURRENT", 0 }, { "Omega", "REACHABLE", 1000 }, { "Beta", "REACHABLE", 100 },
    { "Hub", "NONE", 0 }, { "Gamma", "UNREACHABLE", 0 }, { "Beta", "NONE", 0 }, { "Far", "DISTANT", 0 } }
  setMap(m)
  fire("TAXIMAP_OPENED")
  runTimers()
  hover(2)
  eq(tooltipHas("Hub"), false, "no undiscovered stop")
  eq(tooltipHas("Stopover: Beta"), true, "the best route through discovered ones")
  local known = SmartFlightCharDB.knownNodes
  eq(known.Hub, nil, "Hub forgotten")
  eq(known.Far, nil, "a node only shown on a route's way isn't known")
  eq(known.Gamma, nil, "nor one that can't be flown to from here")
  eq(known.Beta, true, "discovered, though its name is also listed as undiscovered")
  m[4][2] = "REACHABLE"
  setMap(m)
  fire("TAXIMAP_OPENED")
  runTimers()
  hover(2)
  eq(tooltipHas("Stopover: Hub"), true, "used once discovered")
  fire("TAXIMAP_CLOSED")
end)

test("a flight that is free in the game's data shows 0c and is flown on to", function()
  SmartFlightCharDB.journey = { path = { "Darkshire", "Rut'theran Village", "Auberdine" }, startTime = clock,
    finalDestination = "Auberdine", directPrice = 500, flown = { "Darkshire", "Rut'theran Village" }, paid = 0,
    tickets = 1, at = "Rut'theran Village", to = "Rut'theran Village", landedAt = clock, autoFly = true }
  setMap({ { "Rut'theran Village", "CURRENT", 0 }, { "Auberdine", "REACHABLE", 0 }, { "Astranaar", "REACHABLE", 0 } })
  fire("TAXIMAP_OPENED")
  hover(2)
  eq(tooltipHas("|cffffffff0c|r"), true, "Auberdine is free")
  hover(3)
  eq(tooltipHas("unknown price"), true, "any other 0 is a price not loaded yet")
  onTaxi = true
  runTimers()
  eq(SmartFlightCharDB.journey.tickets, 2, "flew on")
  onTaxi = false
  SmartFlightCharDB.journey, SmartFlightCharDB.flight = nil, nil
  fire("TAXIMAP_CLOSED")
end)

-- A trip at Beta that flies on to Omega as soon as its price loads.
local function waitingAtBeta()
  madeUp()
  fire("TAXIMAP_CLOSED")
  SmartFlightCharDB.journey = { path = { "Alpha", "Beta", "Omega" }, startTime = clock, finalDestination = "Omega",
    directPrice = 1000, flown = { "Alpha", "Beta" }, paid = 100, tickets = 1, to = "Beta", at = "Beta",
    landedAt = clock, autoFly = true }
  local m = { { "Beta", "CURRENT", 0 }, { "Omega", "REACHABLE", 0 } }
  setMap(m)
  fire("TAXIMAP_OPENED")
  table.remove(timers, 1)() -- Fly On starts waiting for the price
  m[2][3] = 200
end

test("Not continuing, or switching Fly On off, stops a ticket waiting for its price", function()
  local bought = 0
  local realHook = hooks.TakeTaxiNode
  hooks.TakeTaxiNode = function(i)
    bought = bought + 1
    realHook(i)
  end
  waitingAtBeta()
  ns.DropJourney()
  runTimers()
  eq(bought, 0, "after Not continuing")
  waitingAtBeta()
  SmartFlightDB.settings.autoFly = false
  runTimers()
  eq(bought, 0, "after switching the setting off")
  SmartFlightDB.settings.autoFly = true
  waitingAtBeta()
  runTimers()
  eq(bought, 1, "otherwise it flies on")
  hooks.TakeTaxiNode = realHook
  SmartFlightCharDB.journey, SmartFlightCharDB.flight = nil, nil
  fire("TAXIMAP_CLOSED")
end)

test("a click on the map, a closed map or the panel's drop button stops a waiting purchase", function()
  local bought = {}
  local realHook = hooks.TakeTaxiNode
  hooks.TakeTaxiNode = function(i)
    bought[#bought + 1] = map[i][1]
    realHook(i)
  end
  local function click(text, parent)
    for _, f in ipairs(frames) do
      if f.shown and f.text == text and f.parent == parent then
        f.scripts.OnClick(f)
        return
      end
    end
    error("no button " .. text)
  end
  local panel = SmartFlightTaxiPanel

  -- Fly On waits for Omega's price; the player clicks Gamma on the map meanwhile.
  waitingAtBeta()
  runTimers()
  SmartFlightCharDB.flight, bought = nil, {}
  setMap({ { "Beta", "CURRENT", 0 }, { "Omega", "REACHABLE", 0 }, { "Gamma", "REACHABLE", 50 } })
  fire("TAXIMAP_OPENED")
  table.remove(timers, 1)()
  TakeTaxiNode(3)
  map[2][3] = 200
  onTaxi = true
  runTimers()
  onTaxi = false
  eq(table.concat(bought, ","), "Gamma", "only the clicked ticket")
  eq(SmartFlightCharDB.flight and SmartFlightCharDB.flight.to, "Gamma", "and that flight is timed")

  -- The map is closed and opened again with Shift held (stay here) before the price arrives.
  bought = {}
  waitingAtBeta()
  fire("TAXIMAP_CLOSED")
  IsShiftKeyDown = function()
    return true
  end
  fire("TAXIMAP_OPENED")
  runTimers()
  IsShiftKeyDown = nil
  eq(#bought, 0, "after closing the map")

  -- Go, then Not continuing (in the panel or the window), then the price arrives.
  for _, parent in ipairs({ panel, SmartFlightWindow }) do
    waitingAtBeta()
    map[2][3] = 0
    fire("TAXIMAP_CLOSED")
    SmartFlightCharDB.journey.autoFly = nil
    fire("TAXIMAP_OPENED")
    runTimers()
    click("Go to Omega", panel)
    click("Not continuing", parent)
    map[2][3] = 200
    runTimers()
    eq(#bought, 0, "after Go and Not continuing")
  end

  -- Go for an offered split, then Clear.
  local m = madeUp()
  m[3][3] = 0
  fire("TAXIMAP_CLOSED")
  fire("TAXIMAP_OPENED")
  runTimers()
  hover(2)
  click("Go to Beta", panel)
  click("Clear", panel)
  m[3][3] = 100
  runTimers()
  eq(#bought, 0, "after Go and Clear")

  hooks.TakeTaxiNode = realHook
  SmartFlightCharDB.journey, SmartFlightCharDB.flight = nil, nil
  fire("TAXIMAP_CLOSED")
end)

test("a landing missed while logged out: the trip flies on only within the trip window", function()
  local function missedLanding(waited, savedBy090)
    waitingAtBeta()
    ns.DropJourney()
    fire("TAXIMAP_CLOSED")
    runTimers()
    SmartFlightCharDB.journey = { path = { "Alpha", "Beta", "Omega" }, startTime = clock, finalDestination = "Omega",
      directPrice = 1000, flown = { "Alpha", "Beta" }, paid = 100, tickets = 1, to = "Beta", autoFly = true }
    SmartFlightCharDB.flight = { from = "Alpha", to = "Beta", price = 100, startTime = clock, speedFactor = 1 }
    if savedBy090 then
      SmartFlightCharDB.flight = nil -- 0.9.0 dropped the flight but left the trip in the air
    end
    onTaxi = false
    clock = clock + 86400
    fire("PLAYER_ENTERING_WORLD", true, false)
    clock = clock + waited
    setMap({ { "Beta", "CURRENT", 0 }, { "Omega", "REACHABLE", 200 } })
    fire("TAXIMAP_OPENED")
    onTaxi = true
    runTimers()
    onTaxi = false
    fire("TAXIMAP_CLOSED")
    return SmartFlightCharDB.flight ~= nil
  end
  eq(missedLanding(60), true, "a minute after logging in: flies on")
  eq(missedLanding(86400), false, "a day later: no ticket bought")
  eq(missedLanding(86400, true), false, "nor for a trip 0.9.0 left behind")
  SmartFlightCharDB.journey, SmartFlightCharDB.flight = nil, nil
end)

test("the last landing missed while logged out: the window doesn't say the trip is still flying", function()
  SmartFlightCharDB.journey = { path = { "Alpha", "Beta", "Omega" }, startTime = clock, finalDestination = "Omega",
    directPrice = 1000, flown = { "Alpha", "Beta", "Omega" }, paid = 300, tickets = 2, to = "Omega" }
  SmartFlightCharDB.flight = { from = "Beta", to = "Omega", price = 200, startTime = clock, speedFactor = 1 }
  clock = clock + 86400
  fire("PLAYER_ENTERING_WORLD", true, false)
  eq(ns.TripStatus():find("Not flying", 1, true) ~= nil, true, ns.TripStatus())
  eq(SmartFlightCharDB.journey ~= nil, true, "still counted when a map is opened there")
  SmartFlightCharDB.journey = nil
end)

test("times of an hour or more show hours", function()
  eq(ns.FormatTime(3599), "59m 59s", "just under an hour")
  eq(ns.FormatTime(3599.6), "1h 0m", "rounds up to an hour")
  eq(ns.FormatTime(1234 * 60 + 5), "20h 34m", "a long total")
end)

print(string.format("%d passed, %d failed", passed, failed))
if failed > 0 then
  os.exit(1)
end
