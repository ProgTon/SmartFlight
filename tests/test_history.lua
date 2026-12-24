-- Tests for History.lua (the flight log and what the window shows from it). Pure logic.
-- Run from the repo root: lua5.1 tests/test_history.lua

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

date = os.date
local ns

local function fresh(db)
  ns = {}
  for _, f in ipairs({ "Database.lua", "Trips.lua", "History.lua" }) do
    assert(loadfile(f))("SmartFlight", ns)
  end
  SmartFlightDB, SmartFlightCharDB = db, nil
  ns.InitDB()
end

-- A time in the given month (local time), on day `day`.
local function at(year, month, day)
  return os.time({ year = year, month = month, day = day or 10, hour = 12 })
end

local function flight(t, from, to, price, char)
  ns.LogFlight({ time = t, from = from, to = to, price = price, duration = 60, character = char or "Hero" })
end

test("the lists kept before 0.9.0 move into the log", function()
  fresh({
    recentFlights = {
      { time = 300, character = "Hero", from = "B", to = "C", price = 20, duration = 50 },
      { time = 100, character = "Hero", from = "A", to = "B", journey = 90 },
      { time = 50, character = "Hero" }, -- broken: dropped
    },
    recentTrips = { { time = 200, character = "Alt", path = { "X", "Y", "Z" }, saved = 15, timeDiff = -10 } },
  })
  eq(SmartFlightDB.recentFlights, nil, "old flights list removed")
  eq(SmartFlightDB.recentTrips, nil, "old trips list removed")
  local items = ns.HistoryItems()
  eq(#items, 3, "two flights and a trip")
  eq(items[1].time, 300, "newest first")
  eq(items[1].price, 20, "price")
  eq(items[2].kind, "trip", "trip in time order")
  eq(table.concat(items[2].path, ">"), "X>Y>Z", "trip path")
  eq(items[2].saved, 15, "saved")
  eq(items[2].timeDiff, -10, "time difference")
  eq(#items[2].legs, 0, "no legs: they weren't kept back then")
  eq(items[3].price, nil, "unknown price stays unknown")
  eq(items[3].duration, nil, "unknown time stays unknown")
  eq(items[3].kind, "flight", "a leg of a journey never finished is a direct flight")
  ns.InitDB() -- loading again changes nothing
  eq(#ns.HistoryItems(), 3, "migrated once")
end)

test("names are stored once", function()
  fresh(nil)
  for i = 1, 10 do
    flight(i, "Stormwind, Elwynn", "Ironforge, Dun Morogh", 45)
  end
  local h = SmartFlightDB.history
  eq(#h.nodes, 2, "two flight masters")
  eq(#h.chars, 1, "one character")
  eq(h.flights[1], "1|1|2|45|60|1|", "compact entry")
end)

test("history rows: months, newest open, filters, character and search", function()
  fresh(nil)
  flight(at(2026, 11, 5), "Stormwind, Elwynn", "Ironforge, Dun Morogh", 45, "Alt")
  flight(at(2026, 12, 1), "Ironforge, Dun Morogh", "Menethil Harbor, Wetlands", 297)
  flight(at(2026, 12, 2), "Menethil Harbor, Wetlands", "Darkshire, Duskwood", nil)
  local rows = ns.HistoryRows({ filter = "all" })
  eq(#rows, 4, "December open (two flights), November closed")
  eq(rows[1].kind, "month", "header")
  eq(rows[1].label, "December 2026", "month name")
  eq(rows[1].count, 2, "flights in December")
  eq(rows[1].spent, 297, "spent in December (unknown price adds nothing)")
  eq(rows[2].item.to, "Darkshire, Duskwood", "newest first")
  eq(rows[2].light, true, "first row light")
  eq(rows[3].light, false, "then dark")
  eq(rows[4].open, false, "November closed")
  eq(rows[4].count, 1, "but counted")
  rows = ns.HistoryRows({ filter = "all", months = { ["2026-11"] = true, ["2026-12"] = false } })
  eq(#rows, 3, "opened and closed by hand")
  eq(#ns.HistoryRows({ filter = "split" }), 0, "no trips")
  eq(#ns.HistoryRows({ filter = "all", character = "Alt" }), 2, "Alt's month and flight (newest month open)")
  rows = ns.HistoryRows({ filter = "all", search = "ironforge" })
  eq(#rows, 4, "searching opens every month")
  eq(#ns.HistoryRows({ filter = "all", search = "alt" }), 2, "character names match too")
end)

test("summary: this month, last month (across the new year), top routes, characters", function()
  fresh(nil)
  flight(at(2026, 12, 20), "Stormwind, Elwynn", "Ironforge, Dun Morogh", 45)
  flight(at(2027, 1, 2), "Stormwind, Elwynn", "Ironforge, Dun Morogh", 45)
  flight(at(2027, 1, 3), "Stormwind, Elwynn", "Ironforge, Dun Morogh", 45, "Alt")
  flight(at(2027, 1, 4), "Ironforge, Dun Morogh", "Stormwind, Elwynn", 50)
  local s = ns.HistorySummary(at(2027, 1, 15))
  eq(s.thisMonth.flights, 3, "January")
  eq(s.thisMonth.spent, 140, "January spent")
  eq(s.lastMonth.flights, 1, "December")
  eq(s.routes[1].name, "Stormwind > Ironforge", "top route, short names")
  eq(s.routes[1].count, 3, "top route count")
  eq(s.places[1].name, "Ironforge", "most landings")
  eq(s.characters[1].name, "Hero", "busiest character first")
  eq(s.characters[1].flights, 3, "Hero's flights")
  eq(s.first, at(2026, 12, 20), "first logged flight")
end)

test("percentages: only for what the log can tell", function()
  fresh(nil)
  ns.FormatMoney = nil
  assert(loadfile("UI.lua"))("SmartFlight", ns)
  eq(ns.Percent(72, 612), "12%", "rounded")
  eq(ns.Percent(-72, 612), "12%", "the sign is the caller's")
  eq(ns.Percent(1, 1000), "<1%", "small but not nothing")
  eq(ns.Percent(0, 612), "0%", "nothing")
  eq(ns.Percent(5, 0), nil, "free flight")
  eq(ns.Percent(5, nil), nil, "unknown price")

  local function trip(change)
    local t = { time = 1000, saved = 100, timeDiff = 20, path = { "A", "B", "C" },
      legs = { { time = 600, duration = 100, price = 200 }, { time = 1000, duration = 300, price = 200 } } }
    if change then change(t) end
    return { ns.TripDirect(t) }
  end
  local r = trip()
  eq(r[1], 500, "direct price: paid + saved")
  eq(r[2], 480, "direct time: 500 s door to door, 20 s more than direct")
  eq(trip(function(t) t.legs[1].price = nil end)[1], nil, "a flight of unknown price")
  eq(trip(function(t) t.legs[2].price = nil end)[1], nil, "also the last one")
  eq(trip(function(t) table.remove(t.legs, 1) end)[1], nil, "a flight missing")
  eq(trip(function(t) t.legs = {} end)[1], nil, "a trip from before 0.9.0")
  eq(trip(function(t) t.timeDiff = nil end)[2], nil, "not timed")

  -- A total whose known part goes the other way than the whole shows no percentage.
  ns.SplitSums = function()
    return { trips = 1, priced = 1, saved = 50, price = 500, timed = 1, untimable = 0, diff = -30, time = 300 }
  end
  eq(ns.SavedPercent({ tripsCount = 2, totalCopperSaved = -10 }), "", "lost overall")
  eq(ns.TimePercent({ tripsCount = 1, totalTimeSaved = 30, totalExtraTime = 0 }), " (10%)", "time won")
  eq(ns.TimePercent({ tripsCount = 2, totalTimeSaved = 90, totalExtraTime = 0 }), " (10% on 1 of 2 trips)",
      "a trip from before the log")
  eq(ns.TimePercent({ tripsCount = 1, totalTimeSaved = 0, totalExtraTime = 9 }), "", "slower overall")
end)

test("an empty log", function()
  fresh(nil)
  eq(#ns.HistoryRows({ filter = "all" }), 0, "no rows")
  local s = ns.HistorySummary(at(2026, 12, 1))
  eq(s.first, nil, "no first flight")
  eq(#s.routes, 0, "no routes")
end)

test("a trip whose first leg is trimmed away is dropped with it", function()
  fresh(nil)
  local cap = ns.MAX_HISTORY
  ns.MAX_HISTORY = 3
  SmartFlightCharDB.journey = nil
  ns.OnTicketBought("A", "B", 200, 1000,
    { finalDestination = "D", path = { "A", "B", "D" }, directPrice = 500, directTime = 300 })
  ns.RecordFlight("A", "B", 200, 90, 1090, "Hero")
  ns.OnArrived("B", 1090, "Hero")
  ns.OnTicketBought("B", "D", 250, 1100, nil)
  ns.RecordFlight("B", "D", 250, 90, 1190, "Hero")
  ns.OnArrived("D", 1190, "Hero")
  eq(ns.HistoryItems()[1].kind, "trip", "trip logged")
  for i = 1, 2 do
    ns.RecordFlight("D", "E", 10, 30, 2000 + i, "Hero")
  end
  local items = ns.HistoryItems()
  eq(#SmartFlightDB.history.flights, 3, "capped")
  eq(#items, 3, "two direct flights and the trip's remaining leg")
  eq(items[3].kind, "flight", "the leg left over shows as a flight")
  ns.MAX_HISTORY = cap
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
