-- SavedVariables, built-in data lookups and migration. No UI.
--
-- Account-wide (SmartFlightDB), per faction side ("Alliance" / "Horde"):
--   routes[side][from][to] = { time = seconds, listPrice = copper }
--     time:      measured by a player, stored WITHOUT speed boosts (Frequent Flier).
--     listPrice: seen at a flight master, stored WITHOUT discounts (reputation, Frequent Flier).
--   Built-in times (ns.DefaultTimes) and segment prices (ns.SegmentPrices) are never copied
--   into SavedVariables, so they can't overwrite what players measured.
--   standingDiscount[reaction] = price factor seen for that reputation standing.
-- Per character (SmartFlightCharDB):
--   knownNodes[name] = true, discounts[node] = reputation price factor seen there, journey (Trips.lua),
--   flight (the flight being timed), listPrices[from][to] = list price seen by this character for
--   a ticket over more than one flight path (the game's route depends on the flight masters known).
local _, ns = ...

ns.SCHEMA_VERSION = 2
ns.MIN_MEASURED_SECONDS = 10 -- shorter "flights" are aborted or broken measurements
ns.MAX_MEASURED_RATIO = 2 -- measurements over 2x the built-in time are ignored

function ns.PlayerSide()
  local side = UnitFactionGroup and UnitFactionGroup("player")
  if side == "Alliance" or side == "Horde" then
    return side
  end
  return nil
end

local function SideRoutes(side, create)
  local routes = SmartFlightDB and SmartFlightDB.routes
  if not routes or not side then
    return nil
  end
  if not routes[side] and create then
    routes[side] = {}
  end
  return routes[side]
end

local function SavedRoute(side, from, to, create)
  local sideRoutes = SideRoutes(side, create)
  if not sideRoutes then
    return nil
  end
  if not sideRoutes[from] then
    if not create then
      return nil
    end
    sideRoutes[from] = {}
  end
  if not sideRoutes[from][to] and create then
    sideRoutes[from][to] = {}
  end
  return sideRoutes[from][to]
end

local function BuiltinTime(side, from, to)
  local t = ns.DefaultTimes and ns.DefaultTimes[side] and ns.DefaultTimes[side][from]
  t = t and t[to]
  if t and t.time and t.time > 0 then
    return t.time
  end
  return nil
end

-- Flight time in seconds without speed boosts, and where it came from ("measured" | "builtin").
function ns.GetTime(side, from, to)
  local saved = SavedRoute(side, from, to, false)
  if saved and saved.time and saved.time > 0 then
    return saved.time, "measured"
  end
  local builtin = BuiltinTime(side, from, to)
  if builtin then
    return builtin, "builtin"
  end
  return nil
end

-- Records a measured flight. actualSeconds is what the flight took; speedFactor is the
-- character's speed factor (1, or 1/1.2 with Frequent Flier). Returns the stored time, or
-- nil and a reason when the measurement is ignored.
function ns.RecordTime(side, from, to, actualSeconds, speedFactor)
  if not side or not from or not to or not actualSeconds then
    return nil, "missing data"
  end
  if actualSeconds < ns.MIN_MEASURED_SECONDS then
    return nil, "too short"
  end
  local stored = math.floor(actualSeconds / (speedFactor or 1) + 0.5)
  local builtin = BuiltinTime(side, from, to)
  if builtin and stored > builtin * ns.MAX_MEASURED_RATIO then
    return nil, "much longer than expected"
  end
  SavedRoute(side, from, to, true).time = stored
  return stored
end

-- List price (copper, without discounts) seen earlier for from -> to. A ticket over several flight
-- paths costs the sum along the route the game flies, and that route only goes through flight
-- masters the character knows, so such prices are only used by the character who saw them.
-- Single flight paths cost the same for everyone and are shared account-wide.
function ns.GetListPrice(side, from, to)
  local price
  if ns.GetSegmentPrice(side, from, to) then
    local saved = SavedRoute(side, from, to, false)
    price = saved and saved.listPrice
  else
    local mine = SmartFlightCharDB and SmartFlightCharDB.listPrices and SmartFlightCharDB.listPrices[from]
    price = mine and mine[to]
  end
  -- A 0 may have been stored before prices of 0 were known to mean "not loaded yet".
  return type(price) == "number" and price > 0 and price or nil
end

-- Stored account-wide for every route (tools/check_prices.lua reads them), and for this
-- character too when from -> to is more than one flight path.
function ns.RecordListPrice(side, from, to, listPrice)
  if side and from and to and listPrice and listPrice > 0 then
    SavedRoute(side, from, to, true).listPrice = listPrice
    if not ns.GetSegmentPrice(side, from, to) and SmartFlightCharDB and SmartFlightCharDB.listPrices then
      local mine = SmartFlightCharDB.listPrices
      mine[from] = mine[from] or {}
      mine[from][to] = listPrice
    end
  end
end

-- Base price of a single direct flight path (one segment), or nil.
function ns.GetSegmentPrice(side, from, to)
  local p = ns.SegmentPrices and ns.SegmentPrices[side] and ns.SegmentPrices[side][from]
  return p and p[to] or nil
end

-- All destinations SmartFlight knows anything about from `from` (built-in times, segment
-- prices, saved routes). Used by the route search.
function ns.Destinations(side, from)
  local out = {}
  local sources = {
    ns.DefaultTimes and ns.DefaultTimes[side] and ns.DefaultTimes[side][from],
    ns.SegmentPrices and ns.SegmentPrices[side] and ns.SegmentPrices[side][from],
    SideRoutes(side, false) and SideRoutes(side, false)[from],
  }
  for _, source in pairs(sources) do
    for to in pairs(source) do
      out[to] = true
    end
  end
  return out
end

-- v0.7.0 stored edges[node][dest] = { cost, time, mode, isEstimated, waitTime } for both
-- factions together; the unreleased per-faction version stored edges[side][node][dest] with
-- built-in times copied in. Keep only times a player measured (v0.7.0 isEstimated == false,
-- flights only, and only where the faction is unambiguous); prices are re-collected.
local function MigrateEdges(db)
  local edges = db.edges
  if type(edges) ~= "table" then
    return 0
  end
  local kept = 0
  for from, dests in pairs(edges) do
    local isSideTable = (from == "Alliance" or from == "Horde")
    if not isSideTable and type(dests) == "table" then
      for to, e in pairs(dests) do
        if type(e) == "table" and e.isEstimated == false and (e.mode or "flight") == "flight" and e.time and
            e.time > 0 then
          local matches = {}
          for side in pairs({ Alliance = true, Horde = true }) do
            if BuiltinTime(side, from, to) or ns.GetSegmentPrice(side, from, to) then
              matches[#matches + 1] = side
            end
          end
          if #matches == 1 then
            local saved = SavedRoute(matches[1], from, to, true)
            if not saved.time then
              saved.time = e.time
              kept = kept + 1
            end
          end
        end
      end
    end
  end
  db.edges = nil
  return kept
end

local function Default(t, key, value)
  if t[key] == nil then
    t[key] = value
  end
end

function ns.InitDB()
  if type(SmartFlightDB) ~= "table" then
    SmartFlightDB = {}
  end
  local db = SmartFlightDB

  if type(db.routes) ~= "table" then
    db.routes = {}
  end
  if type(db.flightMasters) ~= "table" then
    db.flightMasters = {} -- [NPC ID] = flight master node name, seen when its map opened
  end
  if type(db.standingDiscount) ~= "table" then
    db.standingDiscount = {}
  end

  if type(db.settings) ~= "table" then
    db.settings = {}
  end
  local s = db.settings
  Default(s, "debugMode", false)
  Default(s, "mapDrawings", true) -- draw the split's route on the flight map (MapOverlay.lua)
  Default(s, "autoFly", true) -- buy the next ticket of a split trip when the map opens at a stop
  if type(s.minimap) ~= "table" then
    s.minimap = {} -- LibDBIcon-1.0 keeps the button's position and `hide` here
  end
  -- Removed in 0.8.0 (flights only).
  s.allowBoat, s.allowZeppelin, s.allowTram, s.allowWalk, s.secondsPerUnit = nil, nil, nil, nil, nil
  s.showSplitSuggestions = nil -- removed: suggestions are always on
  -- Which of two different splits is selected (the scroll wheel on the flight map). Players who
  -- chose Fastest in 0.9.0 (`optimizeFor`, replaced by this) keep it.
  if s.preferred ~= "cheapest" and s.preferred ~= "fastest" then
    s.preferred = s.optimizeFor == "fastest" and "fastest" or "cheapest"
  end
  s.optimizeFor = nil

  if s.listFilter ~= "split" and s.listFilter ~= "direct" then
    s.listFilter = "all"
  end

  if s.windowTab ~= "overview" and s.windowTab ~= "settings" then
    s.windowTab = "history" -- the window's open tab
  end

  if type(db.stats) ~= "table" then
    db.stats = {}
  end
  for _, key in ipairs({ "totalCopperSaved", "totalTimeSaved", "totalExtraTime", "tripsCount", "flightsCount",
    "copperSpent", "airTime", "splitFlights", "splitCopperSpent", "splitAirTime" }) do
    Default(db.stats, key, 0)
  end
  ns.InitHistory(db) -- the flight log (History.lua); moves the old recent lists into it

  local migrated = 0
  if (db.version or 0) < ns.SCHEMA_VERSION then
    migrated = MigrateEdges(db)
    db.version = ns.SCHEMA_VERSION
  end

  if type(SmartFlightCharDB) ~= "table" then
    SmartFlightCharDB = {}
  end
  local c = SmartFlightCharDB
  if type(c.knownNodes) ~= "table" then
    c.knownNodes = {}
  end
  if type(c.discounts) ~= "table" then
    c.discounts = {}
  end
  if type(c.listPrices) ~= "table" then
    c.listPrices = {}
  end
  c.activeTrip = nil -- replaced by `journey` (Trips.lua) after 0.7.0
  if c.journey and (type(c.journey.path) ~= "table" or type(c.journey.flown) ~= "table") then
    c.journey = nil
  end
  -- A flight from an earlier session is kept, however old: Core.lua lists it at
  -- PLAYER_ENTERING_WORLD (landing missed) or marks its time as unusable (logged in mid-air).
  if c.flight and (type(c.flight.startTime) ~= "number" or type(c.flight.from) ~= "string" or
      type(c.flight.to) ~= "string") then
    c.flight = nil
  end

  return migrated
end

-- Counts for the debug output: measured times and seen prices for a side.
function ns.CountSaved(side)
  local times, prices = 0, 0
  for _, dests in pairs(SideRoutes(side, false) or {}) do
    for _, r in pairs(dests) do
      if r.time then
        times = times + 1
      end
      if r.listPrice then
        prices = prices + 1
      end
    end
  end
  return times, prices
end
