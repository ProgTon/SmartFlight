-- Flight prices and discounts. See "Price model" in docs/roadmap.md.
--
-- Price factors multiply a list price (no discounts) into what this character pays:
--   paid = list × reputation factor at the flight master × Frequent Flier factor.
-- Whether the two discounts multiply or add is unverified (roadmap open question 4).
local _, ns = ...

-- Frequent Flier (Forever Legacy perk, spell 1225490): 50% cheaper, 20% faster.
ns.FREQUENT_FLIER_PRICE = 0.5
ns.FREQUENT_FLIER_SPEED = 1.2
local FREQUENT_FLIER_NODE = 110300 -- Legacy "Adventure" tree node, as used by InFlight

-- Price factor per reputation standing (reaction 5 = Friendly ... 8 = Exalted). Believed values;
-- unverified for Forever. Calibrated values from SmartFlightDB.standingDiscount win.
ns.BUILTIN_STANDING_FACTOR = { [5] = 0.95, [6] = 0.90, [7] = 0.85, [8] = 0.80 }

local function ReadFrequentFlier()
  if not (C_Traits and C_Traits.GetConfigIDByTreeID and C_Traits.GetNodeInfo and Constants and
      Constants.LegacyConsts and Constants.LegacyConsts.LEGACY_TREE_ADVENTURE_ID) then
    return false
  end
  local ok, active = pcall(function()
    local configID = C_Traits.GetConfigIDByTreeID(Constants.LegacyConsts.LEGACY_TREE_ADVENTURE_ID)
    if not configID then
      return false
    end
    local info = C_Traits.GetNodeInfo(configID, FREQUENT_FLIER_NODE)
    return (info and info.activeRank and info.activeRank > 0) and true or false
  end)
  return ok and active or false
end

local hasFrequentFlier = nil

-- Re-read when the flight map opens (the perk can be learned at any time).
function ns.RefreshFrequentFlier()
  hasFrequentFlier = ReadFrequentFlier()
  return hasFrequentFlier
end

function ns.HasFrequentFlier()
  if hasFrequentFlier == nil then
    ns.RefreshFrequentFlier()
  end
  return hasFrequentFlier
end

function ns.PerkPriceFactor()
  return ns.HasFrequentFlier() and ns.FREQUENT_FLIER_PRICE or 1
end

-- Multiply a stored (unboosted) flight time by this to get this character's flight time.
function ns.SpeedFactor()
  return ns.HasFrequentFlier() and (1 / ns.FREQUENT_FLIER_SPEED) or 1
end

-- The character's reputation standing (reaction 1-8) with a faction, or nil.
function ns.GetReaction(factionID)
  if not (C_Reputation and C_Reputation.GetFactionDataByID) then
    return nil
  end
  local ok, data = pcall(C_Reputation.GetFactionDataByID, factionID)
  return ok and data and data.reaction or nil
end

local function Median(values)
  table.sort(values)
  local n = #values
  if n == 0 then
    return nil
  end
  if n % 2 == 1 then
    return values[(n + 1) / 2]
  end
  return (values[n / 2] + values[n / 2 + 1]) / 2
end

-- Flight masters at places both factions fly to (Booty Bay, Gadgetzan, Everlook, Cenarion Hold,
-- ...): both sides have a flight path there in the built-in prices. Their discount can come from
-- another faction than the faction cities' (which one is unknown), so discounts are only
-- borrowed within the same group.
local sharedNodes = nil

function ns.IsSharedNode(node)
  if not sharedNodes then
    sharedNodes = {}
    local a = ns.SegmentPrices and ns.SegmentPrices.Alliance or {}
    local h = ns.SegmentPrices and ns.SegmentPrices.Horde or {}
    for name in pairs(a) do
      if h[name] then
        sharedNodes[name] = true
      end
    end
  end
  return sharedNodes[node] or false
end

-- Median of the discounts this character has seen at other flight masters of the same group
-- (shared or faction flight masters), or nil.
local function SeenElsewhere(node)
  local shared = ns.IsSharedNode(node)
  local values = {}
  for other, factor in pairs(SmartFlightCharDB and SmartFlightCharDB.discounts or {}) do
    if other ~= node and type(factor) == "number" and factor > 0 and ns.IsSharedNode(other) == shared then
      values[#values + 1] = factor
    end
  end
  return Median(values)
end

-- Reputation price factor at flight master `node`, and where it came from:
-- "seen" (measured at this flight master), "calibrated" / "builtin" (from the flight master's
-- faction and the character's standing), "elsewhere" (median of the discounts this character
-- has seen at other flight masters of the same group, see ns.IsSharedNode), or "none" (no
-- discount assumed).
function ns.ReputationFactor(side, node)
  local seen = SmartFlightCharDB and SmartFlightCharDB.discounts and SmartFlightCharDB.discounts[node]
  if seen then
    return seen, "seen"
  end
  local factionID = ns.NodeFactions and ns.NodeFactions[side] and ns.NodeFactions[side][node]
  local reaction = factionID and ns.GetReaction(factionID)
  if reaction then
    local calibrated = SmartFlightDB and SmartFlightDB.standingDiscount and SmartFlightDB.standingDiscount[reaction]
    if calibrated then
      return calibrated, "calibrated"
    end
    return ns.BUILTIN_STANDING_FACTOR[reaction] or 1, "builtin"
  end
  local elsewhere = SeenElsewhere(node)
  if elsewhere then
    return elsewhere, "elsewhere"
  end
  return 1, "none"
end

local function Round3(x)
  return math.floor(x * 1000 + 0.5) / 1000
end

-- Called with the live prices on an open flight map at `node`. Works out this character's
-- reputation factor there from destinations that are a single flight path (whose base price
-- is known), then stores list prices for every destination. Returns the factor, or nil when
-- no single-path destination had a usable price (then nothing is stored).
function ns.ObserveDiscount(side, node, livePrices)
  local perk = ns.PerkPriceFactor()
  local ratios = {}
  for dest, live in pairs(livePrices) do
    local base = ns.GetSegmentPrice(side, node, dest)
    if base and base > 0 and live and live > 0 then
      ratios[#ratios + 1] = live / (base * perk)
    end
  end
  local factor = Median(ratios)
  if not factor then
    return nil
  end
  factor = Round3(factor)

  SmartFlightCharDB.discounts[node] = factor

  local factionID = ns.NodeFactions and ns.NodeFactions[side] and ns.NodeFactions[side][node]
  local reaction = factionID and ns.GetReaction(factionID)
  if reaction then
    SmartFlightDB.standingDiscount[reaction] = factor
  end

  for dest, live in pairs(livePrices) do
    if live and live > 0 then
      ns.RecordListPrice(side, node, dest, math.floor(live / (factor * perk) + 0.5))
    end
  end
  return factor
end

-- Price this character pays for a ticket from -> to, bought at `from`.
-- livePrices: prices on the open flight map, valid only when from == start.
-- Returns price, info; price is nil when unknown. info = { source = "live" | "seen" |
-- "segment", discount = reputation factor source, estimated = true unless the price is exact
-- or the discount at `from` was seen }.
function ns.LegPrice(side, from, to, start, livePrices)
  if from == start and livePrices and livePrices[to] then
    return livePrices[to], { source = "live", estimated = false }
  end
  local list, source = ns.GetListPrice(side, from, to), "seen"
  if not list then
    list, source = ns.GetSegmentPrice(side, from, to), "segment"
  end
  if not list then
    return nil, { source = "unknown", estimated = true }
  end
  local rep, repSource = ns.ReputationFactor(side, from)
  local price = math.floor(list * rep * ns.PerkPriceFactor() + 0.5)
  return price, { source = source, discount = repSource, estimated = repSource ~= "seen" }
end
