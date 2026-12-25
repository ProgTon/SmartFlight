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

test("a whole ticket's time is used only when it fits the ticket's route", function()
  local hops = { ["A>B"] = 100, ["B>C"] = 202, ["C>D"] = 102, ["A>Ironforge"] = 100, ["Ironforge>C"] = 244 }
  local function hop(from, to)
    return hops[from .. ">" .. to]
  end
  local function time(route, whole, exact, tolerance)
    local t, added = ns.TicketTime(route, whole, exact, hop, tolerance)
    return tostring(t) .. (added and " added" or "")
  end
  -- 100 + 202 s, and 2 s less for not landing at B: 300 s.
  eq(time({ "A", "B", "C" }, 280, true), "280", "20 s shorter")
  eq(time({ "A", "B", "C" }, 279, true), "300 added", "too short for this route")
  eq(time({ "A", "B", "C" }, 320, true), "320", "20 s longer")
  eq(time({ "A", "B", "C" }, 321, true), "300 added", "too long for the game's route")
  eq(time({ "A", "B", "C", "D" }, nil, true), "400 added", "past two flight masters")
  eq(time({ "A", "Ironforge", "C" }, nil, true), "300 added", "44 s less for not landing in Ironforge")
  eq(time({ "A", "B", "C" }, 900, false), "900", "a guessed route can't show it is too long")
  eq(time({ "A", "B", "C" }, 200, false), "300 added", "but it can show it is too short")
  eq(time({ "A", "B", "C" }, 240, true, 60), "240", "a wider tolerance")
  eq(time({ "A", "B", "C" }, 239, true, 60), "300 added", "and its limit")
  eq(time({ "A", "B", "X" }, 50, true), "50", "a flight path with no time: can't check")
  eq(time({ "A", "B" }, 50, true), "50", "one flight path")
  eq(time(nil, 50, true), "50", "route unknown")
end)

print(string.format("%d passed, %d failed", passed, failed))
if failed > 0 then
  os.exit(1)
end
