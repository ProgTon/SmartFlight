-- Tests for Router.lua (route finding). Pure logic: no game client needed.
-- Run from the repo root: lua5.1 tests/test_router.lua
-- A stub SmartFlightDB replaces SavedVariables; nothing here proves in-game behavior.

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

dofile("Router.lua")

local function edge(cost, time, mode, waitTime)
  return { cost = cost, time = time, mode = mode or "flight", waitTime = waitTime, isEstimated = true }
end

local function setDB(edges, settings)
  SmartFlightDB = {
    edges = edges,
    settings = settings or {
      optimizeFor = "cheapest", allowBoat = true, allowZeppelin = true, allowTram = true, allowWalk = true,
    },
  }
end

local function known(...)
  local t = {}
  for _, n in ipairs({ ... }) do
    t[n] = true
  end
  return t
end

-- The Facebook example: A->B direct is expensive, A->C->B is cheaper but slower.
local function splitTicketGraph()
  return {
    A = { B = edge(2727, 100), C = edge(300, 80) },
    C = { B = edge(339, 90), A = edge(300, 80) },
    B = {},
  }
end

print("Router.lua")

test("cheapest: finds the cheaper split-ticket route", function()
  setDB(splitTicketGraph())
  local r = SmartFlight_FindOptimalPath("A", "B", known("A", "B", "C"), nil, "cheapest")
  eq(table.concat(r.path, ">"), "A>C>B", "path")
  eq(r.totalCost, 639, "totalCost")
  eq(r.totalTime, 170, "totalTime")
end)

test("fastest: keeps the direct flight", function()
  setDB(splitTicketGraph())
  local r = SmartFlight_FindOptimalPath("A", "B", known("A", "B", "C"), nil, "fastest")
  eq(table.concat(r.path, ">"), "A>B", "path")
  eq(r.totalTime, 100, "totalTime")
end)

test("live costs from the open flight map override stored first-leg costs", function()
  setDB(splitTicketGraph())
  local r = SmartFlight_FindOptimalPath("A", "B", known("A", "B", "C"), { B = 500, C = 300 }, "cheapest")
  eq(table.concat(r.path, ">"), "A>B", "path")
  eq(r.totalCost, 500, "totalCost")
end)

test("nodes the character doesn't know are not used as stops", function()
  setDB(splitTicketGraph())
  local r = SmartFlight_FindOptimalPath("A", "B", known("A", "B"), nil, "cheapest")
  eq(table.concat(r.path, ">"), "A>B", "path")
end)

test("disabled transport modes are skipped (delete with non-flight travel)", function()
  setDB({
    A = { B = edge(1000, 100), C = edge(0, 60, "boat", 120) },
    C = { B = edge(100, 60) },
    B = {},
  }, { optimizeFor = "cheapest", allowBoat = false, allowZeppelin = true, allowTram = true, allowWalk = true })
  local r = SmartFlight_FindOptimalPath("A", "B", known("A", "B", "C"), nil, "cheapest")
  eq(table.concat(r.path, ">"), "A>B", "path")
end)

test("fastest: waitTime counts toward total time (delete with non-flight travel)", function()
  setDB({
    A = { B = edge(1000, 200), C = edge(0, 60, "boat", 120) },
    C = { B = edge(100, 60) },
    B = {},
  })
  local r = SmartFlight_FindOptimalPath("A", "B", known("A", "B", "C"), nil, "fastest")
  eq(table.concat(r.path, ">"), "A>B", "path") -- 60 + 120 wait + 60 = 240 > 200
end)

test("fastest: legs with unknown time are not used", function()
  setDB({
    A = { B = edge(1000, 200), C = edge(10, 0) },
    C = { B = edge(10, 10) },
    B = {},
  })
  local r = SmartFlight_FindOptimalPath("A", "B", known("A", "B", "C"), nil, "fastest")
  eq(table.concat(r.path, ">"), "A>B", "path")
end)

test("cheapest: unknown leg time is flagged as missing", function()
  setDB({
    A = { B = edge(1000, 200), C = edge(10, 0) },
    C = { B = edge(10, 10) },
    B = {},
  })
  local r = SmartFlight_FindOptimalPath("A", "B", known("A", "B", "C"), nil, "cheapest")
  eq(table.concat(r.path, ">"), "A>C>B", "path")
  eq(r.hasMissingTime, true, "hasMissingTime")
end)

test("no route returns nil", function()
  setDB({ A = {}, B = {} })
  eq(SmartFlight_FindOptimalPath("A", "B", known("A", "B"), nil, "cheapest"), nil, "result")
end)

-- Documents current behavior (see docs/addon-architecture.md, "Known issues").
-- Delete this test when non-flight travel is removed.
-- transfer points that are not flight masters, like "Stormwind (Tram)", are never
-- in knownNodes, so routes through them are never found.
test("current behavior: non-flight-master transfer nodes are never used", function()
  setDB({
    A = { B = edge(1000, 300), ["A (Tram)"] = edge(0, 35, "walk") },
    ["A (Tram)"] = { ["B (Tram)"] = edge(0, 90, "tram") },
    ["B (Tram)"] = { B = edge(0, 35, "walk") },
    B = {},
  })
  local r = SmartFlight_FindOptimalPath("A", "B", known("A", "B"), nil, "cheapest")
  eq(table.concat(r.path, ">"), "A>B", "path")
end)

print(string.format("%d passed, %d failed", passed, failed))
if failed > 0 then
  os.exit(1)
end
