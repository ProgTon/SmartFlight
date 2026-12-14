-- Tests for Trips.lua (split-ticket trip detection). Pure logic: no game client needed.
-- Run from the repo root: lua5.1 tests/test_trips.lua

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

local ns

local function fresh()
  ns = {}
  for _, f in ipairs({ "Database.lua", "Trips.lua" }) do
    assert(loadfile(f))("SmartFlight", ns)
  end
  SmartFlightDB, SmartFlightCharDB = nil, nil
  ns.InitDB()
end

-- Shown at A: D directly costs 500 and takes 300 s; split route A > B > D.
local function suggestion()
  return { finalDestination = "D", path = { "A", "B", "D" }, directPrice = 500, directTime = 300 }
end

test("completed split trip is counted with the prices paid", function()
  fresh()
  eq(ns.OnTicketBought("A", "B", 200, 1000, suggestion()), "started", "first ticket")
  local r, j = ns.OnArrived("B", 1100, "Hero")
  eq(r, "stop", "at stop")
  eq(j.finalDestination, "D", "final")
  eq(ns.NextStop(j), "D", "next stop")
  eq(ns.OnTicketBought("B", "D", 250, 1130, nil), "continued", "second ticket")
  local r2, trip = ns.OnArrived("D", 1250, "Hero")
  eq(r2, "arrived", "arrived")
  eq(trip.saved, 50, "saved")
  eq(trip.timeDiff, -50, "time diff (250 s vs 300 s)")
  eq(table.concat(trip.path, ">"), "A>B>D", "path flown")
  eq(trip.character, "Hero", "character")
  eq(SmartFlightDB.stats.totalCopperSaved, 50, "stats saved")
  eq(SmartFlightDB.stats.totalTimeSaved, 50, "stats time saved")
  eq(SmartFlightDB.stats.tripsCount, 1, "trips")
  eq(SmartFlightDB.recentTrips[1], trip, "recent trips")
  eq(SmartFlightCharDB.journey, nil, "journey cleared")
end)

test("staying at the stop counts nothing", function()
  fresh()
  ns.OnTicketBought("A", "B", 200, 1000, suggestion())
  ns.OnArrived("B", 1100)
  eq(ns.PendingJourney(1100 + ns.TRIP_WINDOW + 1), nil, "hint expires")
  eq(ns.OnTicketBought("B", "D", 250, 1100 + ns.TRIP_WINDOW + 1, nil), nil, "too late")
  eq(ns.OnArrived("D", 2000), nil, "not counted")
  eq(SmartFlightDB.stats.tripsCount, 0, "trips")
end)

test("flying somewhere else from the stop counts nothing", function()
  fresh()
  ns.OnTicketBought("A", "B", 200, 1000, suggestion())
  ns.OnArrived("B", 1100)
  eq(ns.OnTicketBought("B", "E", 90, 1120, nil), nil, "other ticket")
  eq(SmartFlightCharDB.journey, nil, "journey dropped")
end)

test("a ticket without a shown suggestion starts nothing", function()
  fresh()
  eq(ns.OnTicketBought("A", "B", 200, 1000, nil), nil, "no suggestion")
  eq(SmartFlightCharDB.journey, nil, "journey")
end)

test("landing somewhere unexpected drops the journey", function()
  fresh()
  ns.OnTicketBought("A", "B", 200, 1000, suggestion())
  eq(ns.OnArrived("X", 1100), nil, "elsewhere")
  eq(SmartFlightCharDB.journey, nil, "journey dropped")
end)

test("opening the map at the stop after landing repeats the stop", function()
  fresh()
  ns.OnTicketBought("A", "B", 200, 1000, suggestion())
  ns.OnArrived("B", 1100)
  eq((ns.OnArrived("B", 1105)), "stop", "map at stop")
end)

test("several stops, and skipping a stop", function()
  fresh()
  local s = { finalDestination = "D", path = { "A", "B", "C", "D" }, directPrice = 900, directTime = 600 }
  ns.OnTicketBought("A", "B", 100, 0, s)
  ns.OnArrived("B", 100)
  eq(ns.OnTicketBought("B", "C", 100, 120, nil), "continued", "B > C")
  ns.OnArrived("C", 200)
  eq(ns.OnTicketBought("C", "D", 100, 220, nil), "continued", "C > D")
  local _, trip = ns.OnArrived("D", 400)
  eq(trip.saved, 600, "saved")
  eq(table.concat(trip.path, ">"), "A>B>C>D", "path")

  ns.OnTicketBought("A", "B", 100, 1000, s)
  ns.OnArrived("B", 1100)
  eq(ns.OnTicketBought("B", "D", 300, 1120, nil), "continued", "B > D skips C")
  local _, trip2 = ns.OnArrived("D", 1300)
  eq(trip2.saved, 500, "saved")
end)

test("a split trip that cost more is recorded honestly", function()
  fresh()
  ns.OnTicketBought("A", "B", 300, 0, suggestion())
  ns.OnArrived("B", 100)
  ns.OnTicketBought("B", "D", 250, 110, nil)
  local _, trip = ns.OnArrived("D", 400)
  eq(trip.saved, -50, "saved")
  eq(SmartFlightDB.stats.totalCopperSaved, -50, "stats")
  eq(SmartFlightDB.stats.totalExtraTime, 100, "extra time")
end)

test("recent trips keep the newest", function()
  fresh()
  for i = 1, ns.MAX_RECENT_TRIPS + 3 do
    ns.OnTicketBought("A", "B", 200, i * 1000, suggestion())
    ns.OnArrived("B", i * 1000 + 100)
    ns.OnTicketBought("B", "D", 250, i * 1000 + 110, nil)
    ns.OnArrived("D", i * 1000 + 300)
  end
  eq(#SmartFlightDB.recentTrips, ns.MAX_RECENT_TRIPS, "length")
  eq(SmartFlightDB.recentTrips[1].time, (ns.MAX_RECENT_TRIPS + 3) * 1000 + 300, "newest first")
end)

test("old active trips are removed at load", function()
  fresh()
  SmartFlightCharDB.activeTrip = { path = { "A", "B" } }
  ns.InitDB()
  eq(SmartFlightCharDB.activeTrip, nil, "activeTrip")
end)

print(string.format("%d passed, %d failed", passed, failed))
if failed > 0 then
  os.exit(1)
end
