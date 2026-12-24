-- Tests for Router.lua (route search). Pure logic: no game client needed.
-- Run from the repo root: lua5.1 tests/test_router.lua
-- The graph, prices and times here are made up; nothing here proves in-game behavior.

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

local ns = {}
assert(loadfile("Router.lua"))("SmartFlight", ns)

-- graph[from][to] = { price, time }; price or time may be false (unknown).
local function opts(graph, mode, known, estimated)
  return {
    mode = mode,
    neighbors = function(node)
      local out = {}
      for to in pairs(graph[node] or {}) do
        out[to] = true
      end
      return out
    end,
    usable = function(node)
      return not known or known[node]
    end,
    legPrice = function(from, to)
      local p = graph[from][to][1]
      return p or nil, estimated and estimated[from .. ">" .. to]
    end,
    legTime = function(from, to)
      return graph[from][to][2] or nil
    end,
  }
end

local function pathStr(r)
  return r and table.concat(r.path, ">") or "nil"
end

-- A -> D direct costs 100; A -> C -> D costs 30 + 40.
local graph = {
  A = { D = { 100, 200 }, C = { 30, 100 }, B = { 10, 50 } },
  C = { D = { 40, 90 } },
  B = { D = { 95, 60 } },
}

test("cheapest picks the split ticket", function()
  local r = ns.FindRoute("A", "D", opts(graph, "cheapest"))
  eq(pathStr(r), "A>C>D", "path")
  eq(r.totalPrice, 70, "price")
  eq(r.totalTime, 100 + 90 + 15, "time incl. 15 s layover")
end)

test("fastest weighs time plus layovers", function()
  -- A>B>D = 50 + 60 + 15 = 125 beats direct 200 and A>C>D 205.
  local r = ns.FindRoute("A", "D", opts(graph, "fastest"))
  eq(pathStr(r), "A>B>D", "path")
  eq(r.totalTime, 125, "time")
  eq(r.totalPrice, 105, "price")
end)

test("stops must be known to the character", function()
  -- Without C, the next best split (A>B>D, 105) costs more than direct (100).
  local r = ns.FindRoute("A", "D", opts(graph, "cheapest", { A = true, D = true, B = true }))
  eq(pathStr(r), "A>D", "path")
end)

test("goal is allowed even if not known", function()
  local r = ns.FindRoute("A", "D", opts(graph, "cheapest", { C = true }))
  eq(pathStr(r), "A>C>D", "path")
end)

test("cheapest skips legs with unknown price", function()
  local g = { A = { D = { 100, 200 }, C = { 30, 100 } }, C = { D = { false, 90 } } }
  local r = ns.FindRoute("A", "D", opts(g, "cheapest"))
  eq(pathStr(r), "A>D", "path")
end)

test("fastest skips legs with unknown time, flags unknown price", function()
  local g = { A = { D = { 100, false }, C = { 30, 100 } }, C = { D = { false, 90 } } }
  local r = ns.FindRoute("A", "D", opts(g, "fastest"))
  eq(pathStr(r), "A>C>D", "path")
  eq(r.priceUnknown, true, "priceUnknown")
  eq(r.timeUnknown, false, "timeUnknown")
end)

test("cheapest flags unknown time", function()
  local g = { A = { C = { 30, false } }, C = { D = { 40, 90 } } }
  local r = ns.FindRoute("A", "D", opts(g, "cheapest"))
  eq(r.timeUnknown, true, "timeUnknown")
end)

test("estimated leg prices mark the route", function()
  local r = ns.FindRoute("A", "D", opts(graph, "cheapest", nil, { ["C>D"] = true }))
  eq(r.priceEstimated, true, "priceEstimated")
  local r2 = ns.FindRoute("A", "D", opts(graph, "cheapest"))
  eq(r2.priceEstimated, false, "priceEstimated without estimates")
end)

test("cheapest breaks price ties on time", function()
  local g = { A = { D = { 70, 300 }, C = { 30, 100 } }, C = { D = { 40, 90 } } }
  local r = ns.FindRoute("A", "D", opts(g, "cheapest"))
  eq(pathStr(r), "A>C>D", "path")
end)

test("no route returns nil", function()
  eq(ns.FindRoute("A", "Z", opts(graph, "cheapest")), nil, "route")
  eq(ns.FindRoute("A", "A", opts(graph, "cheapest")), nil, "same node")
end)

test("several stops", function()
  local g = {
    A = { D = { 500, 100 }, B = { 10, 10 } },
    B = { C = { 10, 10 }, D = { 400, 10 } },
    C = { D = { 10, 10 } },
  }
  local r = ns.FindRoute("A", "D", opts(g, "cheapest"))
  eq(pathStr(r), "A>B>C>D", "path")
  eq(r.totalPrice, 30, "price")
  eq(r.totalTime, 30 + 2 * 15, "time")
end)

test("split saving: only savings above rounding count", function()
  local two = { path = { "A", "B", "C" }, totalPrice = 98 }
  eq(ns.SplitSaving(100, two), 2, "2 tickets, 2c saved")
  eq(ns.SplitSaving(99, two), nil, "2 tickets, 1c is rounding")
  local four = { path = { "A", "B", "C", "D", "E" }, totalPrice = 97 }
  eq(ns.SplitSaving(100, four), nil, "4 tickets, 3c is rounding")
  eq(ns.SplitSaving(101, four), 4, "4 tickets, 4c saved")
  eq(ns.SplitSaving(nil, two), nil, "unknown direct price")
  eq(ns.SplitSaving(100, { path = { "A", "B", "C" }, totalPrice = 10, priceUnknown = true }), nil, "unknown leg")
  eq(ns.SplitSaving(100, { path = { "A", "C" }, totalPrice = 10 }), nil, "direct route")
end)

local function route(path, price, secs, flags)
  local r = { path = path, totalPrice = price, totalTime = secs }
  for k, v in pairs(flags or {}) do
    r[k] = v
  end
  return r
end

test("time saving: only from 15 seconds", function()
  eq(ns.SplitTimeSaving(100, route({ "A", "B", "C" }, 1, 85.1)), nil, "14.9 s")
  eq(ns.SplitTimeSaving(100, route({ "A", "B", "C" }, 1, 85)), 15, "15 s")
  eq(ns.SplitTimeSaving(nil, route({ "A", "B", "C" }, 1, 10)), nil, "no direct time")
  eq(ns.SplitTimeSaving(100, route({ "A", "B", "C" }, 1, 10, { timeUnknown = true })), nil, "unknown time")
  eq(ns.SplitTimeSaving(100, route({ "A", "C" }, 1, 10)), nil, "direct route")
end)

test("picking the cheapest and the fastest split", function()
  local cheap = route({ "A", "B", "D" }, 50, 120)
  local fast = route({ "A", "C", "D" }, 120, 70)
  local c, f = ns.PickSplits(100, 100, cheap, fast)
  eq(c, cheap, "cheapest")
  eq(f, fast, "fastest")
  c, f = ns.PickSplits(100, 100, cheap, route({ "A", "D" }, 100, 100))
  eq(c, cheap, "cheapest only")
  eq(f, nil, "no faster one")
  c, f = ns.PickSplits(100, 100, route({ "A", "D" }, 100, 100), fast)
  eq(c, nil, "no cheaper one")
  eq(f, fast, "fastest only")
  local both = route({ "A", "B", "D" }, 50, 70)
  c, f = ns.PickSplits(100, 100, both, route({ "A", "B", "D" }, 50, 70))
  eq(c, both, "cheapest")
  eq(f, c, "one route that is both: the same table")
end)

print(string.format("%d passed, %d failed", passed, failed))
if failed > 0 then
  os.exit(1)
end
