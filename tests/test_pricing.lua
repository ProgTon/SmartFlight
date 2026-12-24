-- Tests for Database.lua and Pricing.lua: times, prices, discounts, migration.
-- Run from the repo root: lua5.1 tests/test_pricing.lua
-- Game APIs are stubbed; nothing here proves in-game behavior (e.g. real discount rules).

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
local reactions -- [factionID] = reaction returned by the stubbed reputation API
local frequentFlier

local function load()
  ns = {}
  for _, f in ipairs({ "Database.lua", "Pricing.lua", "History.lua" }) do
    assert(loadfile(f))("SmartFlight", ns)
  end
  ns.DefaultTimes = {
    Alliance = {
      Stormwind = { Ironforge = { time = 200 }, Darkshire = { time = 120 }, ["Menethil Harbor"] = { time = 300 } },
    },
    Horde = { Orgrimmar = { ["Thunder Bluff"] = { time = 250 } } },
  }
  ns.SegmentPrices = {
    Alliance = { Stormwind = { Ironforge = 50, Darkshire = 330 }, Ironforge = { ["Menethil Harbor"] = 330 } },
    Horde = { Orgrimmar = { ["Thunder Bluff"] = 400 } },
  }
  ns.NodeFactions = { Alliance = { Stormwind = 72 }, Horde = {} }
  reactions, frequentFlier = {}, false
  ns.GetReaction = function(id)
    return reactions[id]
  end
  ns.RefreshFrequentFlier = function()
    return frequentFlier
  end
  ns.HasFrequentFlier = function()
    return frequentFlier
  end
end

local function fresh()
  load()
  SmartFlightDB, SmartFlightCharDB = nil, nil
  ns.InitDB()
end

test("InitDB creates tables and defaults", function()
  fresh()
  eq(SmartFlightDB.version, 2, "version")
  eq(SmartFlightDB.settings.optimizeFor, nil, "no mode setting")
  eq(SmartFlightDB.settings.showSplitSuggestions, nil, "split setting removed")
  eq(SmartFlightDB.stats.tripsCount, 0, "trips")
  eq(type(SmartFlightCharDB.discounts), "table", "discounts")
end)

test("built-in time is used until a time is measured", function()
  fresh()
  local t, src = ns.GetTime("Alliance", "Stormwind", "Ironforge")
  eq(t, 200, "builtin")
  eq(src, "builtin", "source")
  eq(ns.RecordTime("Alliance", "Stormwind", "Ironforge", 180, 1), 180, "stored")
  t, src = ns.GetTime("Alliance", "Stormwind", "Ironforge")
  eq(t, 180, "measured")
  eq(src, "measured", "source")
end)

test("measured times survive a reload (built-ins never overwrite them)", function()
  fresh()
  ns.RecordTime("Alliance", "Stormwind", "Ironforge", 180, 1)
  load()
  ns.InitDB()
  eq((ns.GetTime("Alliance", "Stormwind", "Ironforge")), 180, "time")
end)

test("times are stored without the Frequent Flier boost", function()
  fresh()
  local stored = ns.RecordTime("Alliance", "Stormwind", "Ironforge", 150, 1 / 1.2)
  eq(stored, 180, "stored")
end)

test("implausible measurements are ignored", function()
  fresh()
  local stored, reason = ns.RecordTime("Alliance", "Stormwind", "Ironforge", 5, 1)
  eq(stored, nil, "too short")
  eq(reason, "too short", "reason")
  stored = ns.RecordTime("Alliance", "Stormwind", "Ironforge", 401, 1)
  eq(stored, nil, "too long")
  eq((ns.GetTime("Alliance", "Stormwind", "Ironforge")), 200, "unchanged")
end)

test("live price wins for legs from where the player stands", function()
  fresh()
  local price, info = ns.LegPrice("Alliance", "Stormwind", "Darkshire", "Stormwind", { Darkshire = 297 })
  eq(price, 297, "price")
  eq(info.source, "live", "source")
  eq(info.estimated, false, "estimated")
end)

test("segment price without known discount is estimated at full price", function()
  fresh()
  local price, info = ns.LegPrice("Alliance", "Ironforge", "Menethil Harbor", "Stormwind", {})
  eq(price, 330, "price")
  eq(info.source, "segment", "source")
  eq(info.discount, "none", "discount")
  eq(info.estimated, true, "estimated")
end)

test("unknown leg price", function()
  fresh()
  eq(ns.LegPrice("Alliance", "Darkshire", "Ironforge", "Stormwind", {}), nil, "price")
end)

test("observed discount: median over single-path destinations", function()
  fresh()
  -- Honored-like 10% off: Ironforge 50 -> 45, Darkshire 330 -> 297. Menethil (2 segments) ignored.
  local f = ns.ObserveDiscount("Alliance", "Stormwind", { Ironforge = 45, Darkshire = 297, ["Menethil Harbor"] = 342 })
  eq(f, 0.9, "factor")
  eq(SmartFlightCharDB.discounts.Stormwind, 0.9, "stored per character")
  -- List prices are stored without the discount.
  eq(ns.GetListPrice("Alliance", "Stormwind", "Menethil Harbor"), 380, "list price")
  local rep, src = ns.ReputationFactor("Alliance", "Stormwind")
  eq(rep, 0.9, "rep")
  eq(src, "seen", "source")
end)

test("a price of 0 is never stored or used", function()
  fresh()
  ns.RecordListPrice("Alliance", "Stormwind", "Darkshire", 0)
  eq(ns.GetListPrice("Alliance", "Stormwind", "Darkshire"), nil, "0 not stored")
  -- A 0 stored by an earlier build is ignored.
  SmartFlightDB.routes.Alliance = { Stormwind = { Darkshire = { listPrice = 0 } } }
  eq(ns.GetListPrice("Alliance", "Stormwind", "Darkshire"), nil, "stored 0 ignored")
  eq((ns.LegPrice("Alliance", "Stormwind", "Darkshire", "Stormwind", {})) ~= 0, true, "falls back to built-in")
end)

test("seen list price is used with the seen discount (not estimated)", function()
  fresh()
  ns.ObserveDiscount("Alliance", "Stormwind", { Ironforge = 45, Darkshire = 297, ["Menethil Harbor"] = 342 })
  local price, info = ns.LegPrice("Alliance", "Stormwind", "Menethil Harbor", "Ironforge", {})
  eq(price, 342, "price")
  eq(info.source, "seen", "source")
  eq(info.estimated, false, "estimated")
end)

test("no single-path destination: nothing observed or stored", function()
  fresh()
  eq(ns.ObserveDiscount("Alliance", "Stormwind", { ["Menethil Harbor"] = 342 }), nil, "factor")
  eq(ns.GetListPrice("Alliance", "Stormwind", "Menethil Harbor"), nil, "list price")
end)

test("Frequent Flier is taken out of observed discounts and applied to prices", function()
  fresh()
  frequentFlier = true
  local f = ns.ObserveDiscount("Alliance", "Stormwind", { Ironforge = 25, Darkshire = 165 })
  eq(f, 1, "factor")
  eq(ns.GetListPrice("Alliance", "Stormwind", "Darkshire"), 330, "list price")
  local price = ns.LegPrice("Alliance", "Ironforge", "Menethil Harbor", "Stormwind", {})
  eq(price, 165, "segment price with perk")
end)

test("discount from faction standing: calibrated wins over built-in", function()
  fresh()
  reactions[72] = 6 -- Honored with Stormwind
  local rep, src = ns.ReputationFactor("Alliance", "Stormwind")
  eq(rep, 0.9, "builtin factor")
  eq(src, "builtin", "source")
  -- Another character sees the real factor for Honored somewhere with a known faction.
  SmartFlightDB.standingDiscount[6] = 0.92
  rep, src = ns.ReputationFactor("Alliance", "Stormwind")
  eq(rep, 0.92, "calibrated factor")
  eq(src, "calibrated", "source")
end)

test("observing at a flight master with a known faction calibrates the standing", function()
  fresh()
  reactions[72] = 7
  ns.ObserveDiscount("Alliance", "Stormwind", { Ironforge = 43, Darkshire = 281 })
  eq(SmartFlightDB.standingDiscount[7], 0.856, "calibrated")
end)

test("unknown faction: no discount assumed", function()
  fresh()
  local rep, src = ns.ReputationFactor("Alliance", "Ironforge")
  eq(rep, 1, "factor")
  eq(src, "none", "source")
end)

test("unvisited flight master: discount estimated from those seen elsewhere", function()
  fresh()
  SmartFlightCharDB.discounts = { Stormwind = 0.9, Darkshire = 0.9, ["Booty Bay"] = 0.95 }
  local rep, src = ns.ReputationFactor("Alliance", "Ironforge")
  eq(rep, 0.9, "median of the seen discounts")
  eq(src, "elsewhere", "source")
  local price, info = ns.LegPrice("Alliance", "Ironforge", "Menethil Harbor", "Stormwind", {})
  eq(price, 297, "segment price with the estimated discount")
  eq(info.discount, "elsewhere", "discount source")
  eq(info.estimated, true, "marked est.")
  -- A discount seen at the flight master itself still wins.
  SmartFlightCharDB.discounts.Ironforge = 1
  rep, src = ns.ReputationFactor("Alliance", "Ironforge")
  eq(rep, 1, "seen here")
  eq(src, "seen", "source")
end)

test("a known faction standing wins over discounts seen elsewhere", function()
  fresh()
  SmartFlightCharDB.discounts = { Ironforge = 0.95 }
  reactions[72] = 6
  local rep, src = ns.ReputationFactor("Alliance", "Stormwind")
  eq(rep, 0.9, "builtin standing")
  eq(src, "builtin", "source")
end)

test("discounts are only borrowed within the same group (shared or faction flight masters)", function()
  fresh()
  -- Booty Bay has a flight path for both factions: a shared flight master.
  ns.SegmentPrices.Alliance["Booty Bay"] = { Stormwind = 630 }
  ns.SegmentPrices.Horde["Booty Bay"] = { Orgrimmar = 630 }
  ns.SegmentPrices.Horde.Gadgetzan = { Orgrimmar = 730 }
  ns.SegmentPrices.Alliance.Gadgetzan = { Ironforge = 730 }
  eq(ns.IsSharedNode("Booty Bay"), true, "Booty Bay shared")
  eq(ns.IsSharedNode("Stormwind"), false, "Stormwind not shared")
  SmartFlightCharDB.discounts = { Stormwind = 0.9, Darkshire = 0.9, ["Booty Bay"] = 0.8 }
  local rep, src = ns.ReputationFactor("Alliance", "Ironforge")
  eq(rep, 0.9, "faction flight master: faction discounts only")
  eq(src, "elsewhere", "source")
  rep, src = ns.ReputationFactor("Alliance", "Gadgetzan")
  eq(rep, 0.8, "shared flight master: shared discounts only")
  eq(src, "elsewhere", "source")
  SmartFlightCharDB.discounts = { Stormwind = 0.9 }
  rep, src = ns.ReputationFactor("Alliance", "Gadgetzan")
  eq(rep, 1, "no shared discount seen: full price")
  eq(src, "none", "source")
end)

test("multi-path list prices belong to the character who saw them", function()
  fresh()
  ns.ObserveDiscount("Alliance", "Stormwind", { Ironforge = 45, Darkshire = 297, ["Menethil Harbor"] = 342 })
  eq(ns.GetListPrice("Alliance", "Stormwind", "Menethil Harbor"), 380, "seen by this character")
  eq(SmartFlightDB.routes.Alliance.Stormwind["Menethil Harbor"].listPrice, 380, "also kept account-wide")
  -- Another character: single flight paths are shared, multi-path prices aren't.
  SmartFlightCharDB = nil
  ns.InitDB()
  eq(ns.GetListPrice("Alliance", "Stormwind", "Menethil Harbor"), nil, "not used by another character")
  eq(ns.GetListPrice("Alliance", "Stormwind", "Darkshire"), 330, "single path shared")
  local price, info = ns.LegPrice("Alliance", "Stormwind", "Menethil Harbor", "Ironforge", {})
  eq(price, nil, "unknown for this character")
  eq(info.source, "unknown", "source")
end)

test("destinations combine built-in times, segments and saved routes", function()
  fresh()
  ns.RecordListPrice("Alliance", "Stormwind", "Booty Bay", 600)
  local d = ns.Destinations("Alliance", "Stormwind")
  eq(d.Ironforge, true, "Ironforge")
  eq(d["Menethil Harbor"], true, "Menethil")
  eq(d["Booty Bay"], true, "Booty Bay")
  eq(ns.Destinations("Alliance", "Nowhere").Ironforge, nil, "unknown node")
end)

test("migration keeps measured v0.7.0 flight times only", function()
  load()
  SmartFlightCharDB = nil
  SmartFlightDB = {
    settings = { optimizeFor = "fastest", allowBoat = true },
    edges = {
      Stormwind = {
        Ironforge = { cost = 50, time = 190, mode = "flight", isEstimated = false },
        Darkshire = { cost = 297, time = 115, mode = "flight", isEstimated = true },
        ["Menethil Harbor"] = { cost = 342, time = 300, mode = "boat", isEstimated = false },
      },
      Orgrimmar = { ["Thunder Bluff"] = { cost = 400, time = 240, isEstimated = false } },
    },
  }
  eq(ns.InitDB(), 2, "kept")
  eq(SmartFlightDB.edges, nil, "edges removed")
  eq(SmartFlightDB.settings.allowBoat, nil, "allowBoat removed")
  eq(SmartFlightDB.settings.optimizeFor, nil, "mode removed")
  eq((ns.GetTime("Alliance", "Stormwind", "Ironforge")), 190, "Alliance time")
  eq((ns.GetTime("Horde", "Orgrimmar", "Thunder Bluff")), 240, "Horde time")
  eq(select(2, ns.GetTime("Alliance", "Stormwind", "Darkshire")), "builtin", "estimate dropped")
  eq(ns.GetListPrice("Alliance", "Stormwind", "Ironforge"), nil, "prices re-collected")
end)

test("migration drops the unreleased per-faction edges", function()
  load()
  SmartFlightCharDB = nil
  SmartFlightDB = { edges = { Alliance = { Stormwind = { Ironforge = { cost = 50, time = 200 } } } } }
  eq(ns.InitDB(), 0, "kept")
  eq(SmartFlightDB.edges, nil, "edges removed")
end)

test("migration runs once", function()
  fresh()
  SmartFlightDB.edges = { Stormwind = { Ironforge = { time = 190, isEstimated = false } } }
  eq(ns.InitDB(), 0, "kept on second run")
end)

test("a flight from an earlier session is kept at load, a broken one dropped", function()
  fresh()
  time = function() return 100000 end
  SmartFlightCharDB.flight = { from = "Stormwind", to = "Ironforge", startTime = 100000 - 40000 }
  ns.InitDB()
  eq(SmartFlightCharDB.flight.from, "Stormwind", "old flight kept (Core.lua lists it)")
  SmartFlightCharDB.flight = { from = "Stormwind", startTime = "x" }
  ns.InitDB()
  eq(SmartFlightCharDB.flight, nil, "broken flight dropped")
  time = nil
end)

print(string.format("%d passed, %d failed", passed, failed))
if failed > 0 then
  os.exit(1)
end
