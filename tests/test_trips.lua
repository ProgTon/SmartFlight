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

test("every flight is logged and counted", function()
  fresh()
  local f = ns.RecordFlight("A", "C", 300, 120, 2000, "Hero")
  eq(SmartFlightDB.recentFlights[1], f, "listed")
  eq(f.journey, nil, "not a trip leg")
  eq(SmartFlightDB.stats.flightsCount, 1, "flights")
  eq(SmartFlightDB.stats.copperSpent, 300, "spent")
  eq(SmartFlightDB.stats.airTime, 120, "air time")
  ns.RecordFlight("C", "A", nil, nil, 3000, "Hero") -- price and landing unknown
  eq(SmartFlightDB.stats.flightsCount, 2, "flights")
  eq(SmartFlightDB.stats.copperSpent, 300, "unknown price adds nothing")
  eq(SmartFlightDB.stats.airTime, 120, "unknown time adds nothing")
end)

test("a completed trip takes its legs out of the flight list", function()
  fresh()
  ns.RecordFlight("X", "A", 100, 60, 900, "Hero") -- an earlier direct flight
  ns.OnTicketBought("A", "B", 200, 1000, suggestion())
  ns.RecordFlight("A", "B", 200, 90, 1100, "Hero")
  eq(SmartFlightDB.recentFlights[1].journey, 1000, "first leg tagged")
  ns.OnArrived("B", 1100, "Hero")
  ns.OnTicketBought("B", "D", 250, 1130, nil)
  ns.RecordFlight("B", "D", 250, 110, 1250, "Hero")
  local r = ns.OnArrived("D", 1250, "Hero")
  eq(r, "arrived", "trip")
  eq(#SmartFlightDB.recentFlights, 1, "only the direct flight is left")
  eq(SmartFlightDB.recentFlights[1].to, "A", "the direct flight")
  local s = SmartFlightDB.stats
  eq(s.flightsCount, 3, "all flights")
  eq(s.splitFlights, 2, "split legs")
  eq(s.splitCopperSpent, 450, "split spent")
  eq(s.splitAirTime, 200, "split air time")
  eq(s.copperSpent - s.splitCopperSpent, 100, "direct spent")
end)

test("a leg of a trip that wasn't continued stays a direct flight", function()
  fresh()
  ns.OnTicketBought("A", "B", 200, 1000, suggestion())
  ns.RecordFlight("A", "B", 200, 90, 1100, "Hero")
  ns.OnArrived("B", 1100, "Hero")
  ns.OnTicketBought("B", "X", 80, 1200, nil) -- somewhere else
  ns.RecordFlight("B", "X", 80, 40, 1250, "Hero")
  ns.OnArrived("X", 1250, "Hero")
  eq(#SmartFlightDB.recentFlights, 2, "both listed")
  eq(SmartFlightDB.stats.splitFlights, 0, "no split legs")
  eq(SmartFlightDB.stats.tripsCount, 0, "no trip")
end)

test("an interrupted leg leaves the trip without a time difference", function()
  fresh()
  ns.OnTicketBought("A", "B", 200, 1000, suggestion())
  ns.OnArrived("B", 1100, "Hero")
  ns.OnTicketBought("B", "D", 250, 1130, nil)
  ns.InterruptJourney() -- logged out on the way to D
  local _, trip = ns.OnArrived("D", 9000, "Hero")
  eq(trip.saved, 50, "money still counted")
  eq(trip.timeDiff, nil, "no time difference")
  eq(SmartFlightDB.stats.totalExtraTime, 0, "no extra time counted")
end)

test("the flight list keeps the newest", function()
  fresh()
  for i = 1, ns.MAX_RECENT_FLIGHTS + 5 do
    ns.RecordFlight("A", "B", 10, 30, i * 100, "Hero")
  end
  eq(#SmartFlightDB.recentFlights, ns.MAX_RECENT_FLIGHTS, "length")
  eq(SmartFlightDB.recentFlights[1].time, (ns.MAX_RECENT_FLIGHTS + 5) * 100, "newest first")
  eq(SmartFlightDB.stats.flightsCount, ns.MAX_RECENT_FLIGHTS + 5, "all counted")
end)

test("list entries per filter, newest first", function()
  local flights = { { time = 50, from = "A" }, { time = 30, from = "B" }, { time = 10, from = "C" } }
  local trips = { { time = 40, path = {} }, { time = 20, path = {} } }
  local function times(list)
    local t = {}
    for i, e in ipairs(list) do
      t[i] = e.time
    end
    return table.concat(t, ",")
  end
  eq(times(ns.ListEntries(flights, trips, "all", 8)), "50,40,30,20,10", "all")
  eq(times(ns.ListEntries(flights, trips, "all", 3)), "50,40,30", "at most max")
  eq(times(ns.ListEntries(flights, trips, "split", 8)), "40,20", "split")
  eq(times(ns.ListEntries(flights, trips, "direct", 8)), "50,30,10", "direct")
  eq(#ns.ListEntries({}, {}, "all", 8), 0, "empty")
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
