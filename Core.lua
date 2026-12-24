-- Everything that touches the game: events, flight map scan, tooltip, side panel, trip
-- tracking, flight timing and /sf commands.
local addonName, ns = ...

local PREFIX = "|cff00ff00[SmartFlight]|r "

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("TAXIMAP_OPENED")
frame:RegisterEvent("TAXIMAP_CLOSED")
frame:RegisterEvent("PLAYER_CONTROL_GAINED")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
frame:RegisterEvent("MODIFIER_STATE_CHANGED")

local currentOrigin = nil -- flight master the open map belongs to
local livePrices = {} -- [dest] = copper, from the open map (loaded prices only, see ReadLivePrices)
local reachable = {} -- [dest] = map index of every REACHABLE node on the open map
local nodeNames = {} -- [map index] = node name, from the open map
local currentIndex = nil -- map index of the flight master the open map belongs to
local nodeButtons = {} -- [map index] = the map's button, as passed to the hover hook
-- The split-ticket routes on the table: those of the last destination shown in a tooltip on this
-- map. Shown in the side panel and on the map; buying a route's first ticket starts tracking the
-- trip (Trips.lua).
-- { finalDestination, directPrice, directTime, cheapest = split or nil, fastest = split or nil }
-- A split: { path, finalDestination, directPrice, directTime, totalPrice, totalTime, priceUnknown,
-- saved, timeDiff, estimated }. A split that is both is the same table in both fields.
local offer = nil
local pendingTicket = nil -- ticket clicked, take-off not seen yet

-- Buying a ticket can fail (not enough money, interrupted), and take-off isn't immediate. Like
-- InFlight, wait until the player is on the taxi before recording anything.
local TAKEOFF_CHECK = 0.5 -- seconds between checks
local TAKEOFF_TIMEOUT = 5 -- give up after this long
-- At PLAYER_CONTROL_GAINED on landing, UnitOnTaxi is still true (seen in game, 1.60.1 build
-- 71427), so the landing is confirmed with checks like the take-off.
local LANDING_CHECK = 0.5
local LANDING_TIMEOUT = 5
-- Flying on automatically at a stop waits for the onward ticket's price (0 until loaded), so the
-- trip's saving uses what was really paid.
local AUTO_FLY_CHECK = 0.25
local AUTO_FLY_TIMEOUT = 2
local mapOpen = false
local buying = nil -- the latest purchase waiting for its price (a token, see BuyWhenPriced)

local taxiPanel, statsLabel, netLabel, hintLabel, goButton, dropButton, settingsTitle
local blocks = {} -- [kind] = { label, button }: the panel's Cheapest and Fastest blocks
local panelChecks = {} -- the settings checkboxes in the flight map panel, by setting

local KINDS = { "cheapest", "fastest" }
local HEADINGS = {
  cheapest = "|cff33ff66Cheapest|r",
  fastest = "|cff66ccffFastest|r",
  both = "|cff33ff66Cheapest and fastest|r",
}

local function Print(msg)
  DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. msg)
end

local function Debug(msg)
  if SmartFlightDB and SmartFlightDB.settings.debugMode then
    DEFAULT_CHAT_FRAME:AddMessage("|cffff55ff[SmartFlight Debug]|r " .. msg)
  end
end

local FormatMoney, FormatTime = ns.FormatMoney, ns.FormatTime

-- The player's name for trip records: "First Last". On Forever, UnitName's second value is the
-- surname (see the kit's findings.md, 2026-12-16), so first names alone can repeat.
function ns.CharacterName()
  local first, surname = UnitName("player")
  if type(surname) == "string" and surname ~= "" then
    return first .. " " .. surname
  end
  return first
end

local function CleanNodeName(rawName)
  if not rawName then
    return nil
  end
  local commaPos = string.find(rawName, ",")
  if commaPos then
    return string.sub(rawName, 1, commaPos - 1)
  end
  return rawName
end

-- Flight time for this character (Frequent Flier applied), or nil.
local function LegTime(side, from, to)
  local t = ns.GetTime(side, from, to)
  return t and t * ns.SpeedFactor() or nil
end

-------------------------------------------------------------------------------
-- Side panel
-------------------------------------------------------------------------------

-- The map's button for a node, or nil: the one seen by the hover hook, else Blizzard's
-- TaxiButton<index> (seen in game 2026-12-19, build 71542).
local function NodeButton(name)
  local index = (name == currentOrigin) and currentIndex or reachable[name]
  if not index then
    return nil
  end
  return nodeButtons[index] or _G["TaxiButton" .. index]
end

-- The journey waiting for its next ticket at this flight master, or nil.
local function JourneyHere()
  local journey = ns.PendingJourney(time())
  if journey and currentOrigin and journey.at == currentOrigin then
    return journey
  end
  return nil
end

-- What the Go button buys during a trip at its stop: the next ticket.
local function GoTarget()
  local journey = JourneyHere()
  return journey and ns.NextStop(journey) or nil
end

-- "save 99c" plus its share of the direct price or time, as text to put after it.
local function Share(part, whole, sign)
  local percent = ns.Percent(part, whole)
  return percent and (", " .. (sign or "") .. percent) or ""
end

local function TwoSplits(splits)
  return splits.cheapest ~= nil and splits.fastest ~= nil and splits.cheapest ~= splits.fastest
end

-- The split Shift-click takes among a destination's splits, and its kind: of two different ones
-- the preferred (scroll wheel), else the only one there is. One that is both counts as cheapest.
local function SelectedSplit(splits)
  if TwoSplits(splits) then
    local kind = SmartFlightDB.settings.preferred
    return splits[kind], kind
  end
  if splits.cheapest then
    return splits.cheapest, "cheapest"
  end
  return splits.fastest, "fastest"
end

-- The offer's splits to show, in order: { { kind, split }, ... }. One that is both is listed once.
local function OfferedSplits(o)
  local list = {}
  if o.cheapest and o.cheapest == o.fastest then
    list[1] = { kind = "cheapest", heading = "both", split = o.cheapest }
  else
    for _, kind in ipairs(KINDS) do
      if o[kind] then
        list[#list + 1] = { kind = kind, heading = kind, split = o[kind] }
      end
    end
  end
  return list
end

local function StopoverText(path)
  local stops = {}
  for i = 2, #path - 1 do
    stops[#stops + 1] = path[i]
  end
  return (#stops == 1 and "Stopover: " or "Stopovers: ") .. table.concat(stops, " > ")
end

-- "15s 75c (save 12s 24c)": a split's price against the direct ticket.
local function PriceText(split)
  if split.priceUnknown then
    return "|cffaaaaaaunknown price|r"
  end
  local text = FormatMoney(split.totalPrice)
  if split.saved and split.saved > 0 then
    text = text .. " |cff33ff66(save " .. FormatMoney(split.saved) .. Share(split.saved, split.directPrice) .. ")|r"
  elseif split.saved and split.saved < 0 then
    text = text .. " |cffffaa00(+" .. FormatMoney(-split.saved) .. Share(split.saved, split.directPrice, "+") .. ")|r"
  end
  if split.estimated then
    text = text .. " |cffaaaaaa(est.)|r"
  end
  return text
end

-- "11m 24s (+15s)": a split's time against the direct flight.
local function SplitTimeText(split)
  if not split.totalTime then
    return "|cffaaaaaaunknown time|r"
  end
  local text = FormatTime(split.totalTime)
  if split.timeDiff and split.timeDiff >= 0.5 then
    text = text .. " |cffffaa00(+" .. FormatTime(split.timeDiff) ..
        Share(split.timeDiff, split.directTime, "+") .. ")|r"
  elseif split.timeDiff and split.timeDiff <= -0.5 then
    text = text .. " |cff33ff66(-" .. FormatTime(-split.timeDiff) ..
        Share(split.timeDiff, split.directTime, "-") .. ")|r"
  elseif split.timeDiff then
    text = text .. " |cffaaaaaa(same)|r"
  end
  return text
end

-- Draws the routes the panel is about on the map: the rest of the trip under way, else the offer.
local function RefreshMapRoute()
  if not ns.ShowRouteOnMap then
    return
  end
  if not SmartFlightDB.settings.mapDrawings then
    ns.ClearRouteOnMap()
    return
  end
  local journey = JourneyHere()
  if journey then
    local route, from = {}, nil
    for i, node in ipairs(journey.path) do
      if node == journey.at then
        from = i
      end
      if from then
        route[#route + 1] = node
      end
    end
    ns.ShowRouteOnMap(route, NodeButton, "Next")
  elseif offer then
    local split, kind = SelectedSplit(offer)
    ns.ShowRouteOnMap(split.path, NodeButton, nil, kind)
  else
    ns.ClearRouteOnMap()
  end
end

-- Places the panel's parts one under the other and sizes the panel to them, so nothing overlaps
-- however long the routes are.
local function LayoutPanel()
  local previous, previousX, height = nil, 0, 26 -- below the title
  local function Place(region, x, gap, regionHeight)
    region:ClearAllPoints()
    if previous then
      region:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", x - previousX, -gap)
      height = height + gap
    else
      region:SetPoint("TOPLEFT", taxiPanel, "TOPLEFT", x, -26)
    end
    previous, previousX = region, x
    height = height + regionHeight
  end
  local function TextHeight(label)
    local lines = 1
    for _ in string.gmatch(label.value or "", "\n") do
      lines = lines + 1
    end
    -- Wrapped lines only show in the measured height.
    return math.max(label:GetStringHeight() or 0, lines * 12)
  end
  local function Text(label, gap)
    if label:IsShown() then
      Place(label, 12, gap, TextHeight(label))
    end
  end
  local function Button(button, gap)
    if button:IsShown() then
      Place(button, 12, gap, 22)
    end
  end

  Text(hintLabel, 0)
  for _, kind in ipairs(KINDS) do
    Text(blocks[kind].label, 8)
    Button(blocks[kind].button, 4)
  end
  Button(goButton, 6)
  Button(dropButton, 4)
  Place(settingsTitle, 12, 12, 12)
  for _, key in ipairs({ "autoFly", "mapDrawings", "minimap", "debugMode" }) do
    if panelChecks[key]:IsShown() then
      Place(panelChecks[key], 10, key == "autoFly" and 2 or 0, 20)
    end
  end
  Place(statsLabel, 12, 8, math.max(statsLabel:GetStringHeight() or 0, 12))
  Place(netLabel, 12, 2, 12)
  taxiPanel:SetHeight(height + 12)
end

local function SetPanelText(label, text)
  label.value = text
  label:SetText(text)
  label:SetShown(text ~= "")
end

local function RefreshTaxiPanel()
  if not taxiPanel or not SmartFlightDB then
    return
  end
  local cfg = SmartFlightDB.settings
  local stats = SmartFlightDB.stats
  statsLabel:SetText("Saved: " .. FormatMoney(stats.totalCopperSaved or 0) .. ns.SavedPercent(stats, true))
  netLabel:SetText(ns.NetTimeText(stats))
  panelChecks.autoFly:SetChecked(cfg.autoFly and true or false)
  panelChecks.mapDrawings:SetChecked(cfg.mapDrawings and true or false)
  panelChecks.debugMode:SetChecked(cfg.debugMode and true or false)
  local hasMinimap = ns.HasMinimapButton and ns.HasMinimapButton()
  panelChecks.minimap:SetShown(hasMinimap and true or false)
  if hasMinimap then
    panelChecks.minimap:SetChecked(not cfg.minimap.hide)
  end

  local journey = JourneyHere()
  local splits = {}
  if journey then
    local nextStop = ns.NextStop(journey)
    local text = "Next ticket: |cff00ff00" .. tostring(nextStop) .. "|r"
    if nextStop ~= journey.finalDestination then
      text = text .. "\n|cffaaaaaatoward " .. journey.finalDestination .. "|r"
    end
    SetPanelText(hintLabel, text)
    dropButton:SetText("Not continuing")
    dropButton:Show()
  elseif offer then
    for _, entry in ipairs(OfferedSplits(offer)) do
      splits[entry.kind] = entry
    end
    SetPanelText(hintLabel, "Split to |cffffffff" .. offer.finalDestination .. "|r")
    dropButton:SetText("Clear")
    dropButton:Show()
  else
    SetPanelText(hintLabel, "|cffaaaaaaHover a destination to compare flights.|r")
    dropButton:Hide()
  end

  local selected
  if offer and not journey and TwoSplits(offer) then
    selected = select(2, SelectedSplit(offer))
  end
  for _, kind in ipairs(KINDS) do
    local block, entry = blocks[kind], splits[kind]
    block.button.split = entry and entry.split or nil
    if entry then
      local split = entry.split
      local heading = (kind == selected and "> " or "") .. HEADINGS[entry.heading]
      SetPanelText(block.label, heading .. "\n|cffaaaaaa" .. StopoverText(split.path) .. "|r\n" ..
          PriceText(split) .. "\n" .. SplitTimeText(split))
    else
      SetPanelText(block.label, "")
    end
    local first = entry and entry.split.path[1] == currentOrigin and entry.split.path[2]
    if first and reachable[first] then
      block.button:SetText("Go to " .. first)
      block.button:Show()
    else
      block.button:Hide()
    end
  end

  local target = GoTarget()
  if target and reachable[target] then
    goButton:SetText("Go to " .. target)
    goButton:Show()
  else
    goButton:Hide()
  end
  LayoutPanel()
  RefreshMapRoute()
end

-- Refreshes everything SmartFlight shows (flight map panel and window).
function ns.RefreshUI()
  RefreshTaxiPanel()
  if ns.RefreshWindow then
    ns.RefreshWindow()
  end
  if ns.RefreshBroker then
    ns.RefreshBroker()
  end
end

-- A Go button's tooltip: what it buys, and whether the trip will fly on by itself at its stops.
-- button.split is set on the panel's Cheapest and Fastest buttons, not on the trip's Go.
local function ShowGoTooltip(button)
  local split = button.split
  local target, path
  if split then
    target, path = split.path[2], split.path
  else
    local journey = JourneyHere()
    target, path = GoTarget(), journey and journey.path or {}
  end
  if not target then
    return
  end
  local final = path[#path]
  -- The stops after the one this ticket goes to.
  local later, after = {}, false
  for i = 1, #path - 1 do
    if after then
      later[#later + 1] = path[i]
    end
    after = after or path[i] == target
  end
  GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
  GameTooltip:AddLine("Fly to " .. target)
  if target ~= final and final then
    GameTooltip:AddLine("Then on to " .. final .. (#later > 0 and (" via " .. table.concat(later, " > ")) or "") ..
        ", a new ticket at each stop.", 1, 1, 1, true)
    GameTooltip:AddLine(" ")
    if SmartFlightDB.settings.autoFly then
      GameTooltip:AddLine("Fly On at stops: on", 0.2, 1, 0.4)
      GameTooltip:AddLine("When you talk to the flight master at a stop, SmartFlight buys the next ticket " ..
          "and you take off.", 1, 1, 1, true)
      GameTooltip:AddLine("To talk to the flight master at a stop without flying on, " ..
          "hold Shift while you talk.", 1, 0.82, 0, true)
    else
      GameTooltip:AddLine("At each stop, talk to the flight master and click Go again.", 1, 1, 1, true)
    end
  end
  GameTooltip:Show()
end

local function EnsureTaxiPanel()
  if taxiPanel then
    RefreshTaxiPanel()
    return
  end
  if not TaxiFrame then
    return
  end

  taxiPanel = ns.CreateBackdropFrame("SmartFlightTaxiPanel", TaxiFrame)
  taxiPanel:SetWidth(190)
  taxiPanel:SetPoint("TOPLEFT", TaxiFrame, "TOPRIGHT", 36, -12)

  local title = taxiPanel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  title:SetPoint("TOPLEFT", taxiPanel, "TOPLEFT", 12, -10)
  title:SetText("|cff00ff00SmartFlight|r")

  local function Text()
    local label = taxiPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetJustifyH("LEFT")
    label:SetWidth(166)
    return label
  end
  -- Buys the ticket like a click on the map; the TakeTaxiNode hook then tracks the trip.
  local function GoButton(onClick)
    local b = ns.CreateButton(taxiPanel, 166, "Go", onClick)
    b:SetScript("OnEnter", ShowGoTooltip)
    b:SetScript("OnLeave", function()
      GameTooltip:Hide()
    end)
    return b
  end

  hintLabel = Text()
  for _, kind in ipairs(KINDS) do
    blocks[kind] = {
      label = Text(),
      button = GoButton(function(self)
        local split = self.split
        local target = split and split.path[1] == currentOrigin and split.path[2]
        if target and reachable[target] then
          ns.BuyWhenPriced(currentOrigin, target, split, 0)
        end
      end),
    }
  end
  goButton = GoButton(function()
    local target = GoTarget()
    if target and reachable[target] then
      ns.BuyWhenPriced(currentOrigin, target, nil, 0)
    end
  end)

  -- "Not continuing" during a trip at its stop; "Clear" for the splits on the table.
  dropButton = ns.CreateButton(taxiPanel, 166, "Not continuing", function()
    ns.StopWaitingPurchase()
    if JourneyHere() then
      ns.DropJourney()
    else
      offer = nil
    end
    ns.RefreshUI()
  end)

  -- The same settings as the window's Settings tab; each refreshes both.
  settingsTitle = taxiPanel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  settingsTitle:SetText("Settings")
  local function Setting(key, label, onClick)
    local check = ns.CreateCheck(taxiPanel, label, onClick or function(checked)
      SmartFlightDB.settings[key] = checked
      ns.RefreshUI()
    end)
    ns.AddSettingTooltip(check, label, key)
    panelChecks[key] = check
  end
  Setting("autoFly", "Fly On at stops")
  Setting("mapDrawings", "Draw routes on the map")
  Setting("minimap", "Minimap button", function(checked)
    ns.SetMinimapButtonShown(checked)
    ns.RefreshUI()
  end)
  Setting("debugMode", "Debug info")

  statsLabel = taxiPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  statsLabel:SetTextColor(0.7, 1, 0.7)
  netLabel = taxiPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  netLabel:SetTextColor(0.7, 1, 0.7)
  statsLabel:SetJustifyH("LEFT")
  statsLabel:SetWidth(118) -- left of the More button; a long total wraps

  local moreButton = ns.CreateButton(taxiPanel, 50, "More", function()
    if ns.ToggleWindow then
      ns.ToggleWindow()
    end
  end)
  moreButton:SetPoint("BOTTOMRIGHT", taxiPanel, "BOTTOMRIGHT", -10, 8)

  local logoTex = taxiPanel:CreateTexture(nil, "ARTWORK")
  logoTex:SetWidth(24)
  logoTex:SetHeight(24)
  logoTex:SetPoint("TOPRIGHT", taxiPanel, "TOPRIGHT", -10, -8)
  logoTex:SetTexture("Interface\\AddOns\\SmartFlight\\logo")

  RefreshTaxiPanel()
end

-------------------------------------------------------------------------------
-- Split-ticket trips
-------------------------------------------------------------------------------

-- The player is at flight master `node`: landed there, or opened its map.
local function ArrivedAt(node)
  local result, info = ns.OnArrived(node, time(), ns.CharacterName())
  if result == "arrived" then
    Debug("Split-ticket trip to " .. node .. " done, saved " .. FormatMoney(info.saved) .. ".")
  elseif result == "stop" then
    Debug("At a stop: continuing to " .. info.finalDestination .. "?")
  end
  ns.RefreshUI()
end

-------------------------------------------------------------------------------
-- Flight map
-------------------------------------------------------------------------------

-- Reads the open map's prices. TaxiNodeCost can return 0 right after the map opens, before the
-- prices have arrived (seen in game: 0 at TAXIMAP_OPENED, 639 on hover), so 0 means "not known yet",
-- except on the few flight paths that are free in the game's data (such as Rut'theran Village -
-- Auberdine).
-- Returns true if a price was new or changed.
local function ReadLivePrices()
  local changed = false
  local side = ns.PlayerSide()
  for name, i in pairs(reachable) do
    local cost = TaxiNodeCost(i)
    local known = cost and (cost > 0 or ns.GetSegmentPrice(side, currentOrigin, name) == 0)
    if known and livePrices[name] ~= cost then
      livePrices[name] = cost
      changed = true
    end
  end
  return changed
end

-- Buys the ticket to `target` with TakeTaxiNode, as the Go button and Fly On at stops do, once its
-- price has loaded (0 until then), so the flight log and the trip's saving use the real price. Gives
-- up after AUTO_FLY_TIMEOUT when flying on automatically; the Go button (a click) buys anyway.
-- A newer purchase, any ticket bought on the map, closing the map, and "Not continuing" or "Clear" stop it.
-- The TakeTaxiNode hook then tracks the ticket like a click on the map.
local buyingWithGo = false -- set while a Go or Shift click (not Fly On) calls TakeTaxiNode
local buyingSplit = nil -- the split a Go or Shift click chose, set while it calls TakeTaxiNode
local function BuyWhenPriced(origin, target, split, waited, auto, token)
  if not token then
    token = {}
    buying = token
  end
  if buying ~= token or not mapOpen or currentOrigin ~= origin then
    return -- stopped or replaced, map closed or another one opened
  end
  if auto and (GoTarget() ~= target or not SmartFlightDB.settings.autoFly) then
    return -- "Not continuing" clicked, or the setting switched off, while waiting for the price
  end
  local index = reachable[target]
  if not index then
    return
  end
  ReadLivePrices()
  if livePrices[target] or (not auto and waited >= AUTO_FLY_TIMEOUT) then
    if auto then
      Debug("Flying on to " .. target .. " (hold Shift when you talk to the flight master to stay).")
    else
      buyingWithGo, buyingSplit = true, split
    end
    buying = nil
    TakeTaxiNode(index)
    buyingWithGo, buyingSplit = false, nil
  elseif waited < AUTO_FLY_TIMEOUT then
    C_Timer.After(AUTO_FLY_CHECK, function()
      BuyWhenPriced(origin, target, split, waited + AUTO_FLY_CHECK, auto, token)
    end)
  else
    Debug("No price for " .. target .. " yet: not flying on automatically.")
  end
end
ns.BuyWhenPriced = BuyWhenPriced

-- For the "Not continuing" and "Clear" buttons (panel and window): forget a ticket still waiting.
function ns.StopWaitingPurchase()
  buying = nil
end

-- A unit's GUID, or nil if there is none or it's a secret value (restricted in instances/combat).
local function SafeGUID(unit)
  local guid = UnitGUID and UnitGUID(unit)
  if issecretvalue and issecretvalue(guid) then -- first: a secret value may not be compared
    return nil
  end
  return guid
end

local FLY_ON_COLOR = "|cffffd100"

-- The fly-on warning on a flight master's tooltip: at a stop of a split trip that flies on by
-- itself, the stop's flight master (recognised from an earlier visit) gets a line saying so.
-- Called a frame after UPDATE_MOUSEOVER_UNIT, once the game has filled the unit tooltip.
local function AddFlyOnWarning()
  local journey = ns.FlyOnJourney(time())
  if not journey or not GameTooltip:IsShown() then
    return
  end
  local npc = ns.NpcID(SafeGUID("mouseover"))
  if not npc or SmartFlightDB.flightMasters[npc] ~= journey.at then
    return
  end
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine(FLY_ON_COLOR .. "[SmartFlight]|r Talking to this flight master flies you on to " ..
      tostring(ns.NextStop(journey)) .. ". To talk without flying on, hold Shift while you talk.", 1, 1, 1, true)
  GameTooltip:Show()
end

-- At a stop of a split trip taken with Go or Shift-click: buy the next ticket. A trip
-- started with a plain click on the map may only be a flight to the stop itself, so it never flies on.
local function AutoFly(origin)
  local journey = JourneyHere()
  if journey and journey.autoFly then
    BuyWhenPriced(origin, ns.NextStop(journey), nil, 0, true)
  end
end

local function ScanTaxiMap()
  EnsureTaxiPanel()
  ns.RefreshFrequentFlier()

  currentOrigin, currentIndex = nil, nil
  livePrices = {}
  reachable = {}
  nodeNames = {}
  nodeButtons = {}
  offer = nil

  local side = ns.PlayerSide()
  local known = SmartFlightCharDB.knownNodes
  -- The map also lists flight masters the character hasn't discovered, as "NONE" (Blizzard's
  -- TaxiFrame hides those). Only count the ones a ticket can be bought to from here: the game sells
  -- tickets over several flight paths, so any stop of a split from here is among them, whatever
  -- "UNREACHABLE" and "DISTANT" mean exactly. Forget every listed name first: versions up to 0.9.0
  -- saved them all as known, and one name can be listed twice (Booty Bay, Moonglade).
  for i = 1, NumTaxiNodes() do
    local name = CleanNodeName(TaxiNodeName(i))
    if name then
      known[name] = nil
    end
  end
  for i = 1, NumTaxiNodes() do
    local name = CleanNodeName(TaxiNodeName(i))
    if name then
      nodeNames[i] = name
      local nodeType = TaxiNodeGetType(i)
      if nodeType == "CURRENT" or nodeType == "REACHABLE" then
        known[name] = true
      end
      if nodeType == "CURRENT" then
        currentOrigin, currentIndex = name, i
      elseif nodeType == "REACHABLE" then
        reachable[name] = i
      end
    end
  end
  ReadLivePrices()

  if not currentOrigin or not side then
    return
  end

  -- Remember who this flight master is, to recognise them before their map opens (fly-on warning).
  local npc = ns.NpcID(SafeGUID("npc"))
  if npc then
    SmartFlightDB.flightMasters[npc] = currentOrigin
  end

  local factor = ns.ObserveDiscount(side, currentOrigin, livePrices)
  Debug(string.format("Map at %s: reputation factor %s, Frequent Flier %s", currentOrigin, tostring(factor),
      tostring(ns.HasFrequentFlier())))

  ArrivedAt(currentOrigin)
  if SmartFlightDB.settings.autoFly and JourneyHere() and not (IsShiftKeyDown and IsShiftKeyDown()) then
    local origin = currentOrigin
    C_Timer.After(0, function()
      AutoFly(origin)
    end)
  end
  -- Blizzard may place the map's node buttons after this event: draw the route again next frame.
  C_Timer.After(0, RefreshMapRoute)
end

local function AddDebugLines(side, dest, directPrice, directTime, routes)
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine("|cffff55ff[SmartFlight Debug]|r")
  GameTooltip:AddLine(string.format("  %s -> %s (%s)", tostring(currentOrigin), tostring(dest), tostring(side)))
  local _, timeSrc = ns.GetTime(side, currentOrigin, dest)
  GameTooltip:AddLine(string.format("  Direct: %s c (live), %s s (%s)", tostring(directPrice),
      tostring(directTime and math.floor(directTime + 0.5)), tostring(timeSrc)))
  local rep, repSrc = ns.ReputationFactor(side, currentOrigin)
  GameTooltip:AddLine(string.format("  Discount here: x%s (%s), Frequent Flier: %s", tostring(rep), repSrc,
      ns.HasFrequentFlier() and "yes" or "no"))
  for _, kind in ipairs(KINDS) do
    local best = routes[kind]
    if not best then
      GameTooltip:AddLine("  " .. kind .. " route: none")
    else
      GameTooltip:AddLine("  " .. kind .. " route: " .. table.concat(best.path, " > ") .. "  shown=" ..
          tostring(routes.shown[kind] == true))
      for i = 1, #best.path - 1 do
        local a, b = best.path[i], best.path[i + 1]
        local price, info = ns.LegPrice(side, a, b, currentOrigin, livePrices)
        local t, tSrc = ns.GetTime(side, a, b)
        GameTooltip:AddLine(string.format("    %s > %s: %s c (%s, discount %s), %s s (%s)", a, b,
            tostring(price), info.source, tostring(info.discount or "-"), tostring(t), tostring(tSrc)))
      end
    end
  end
end

local function FindBestRoute(side, dest, mode)
  local known = SmartFlightCharDB.knownNodes
  return ns.FindRoute(currentOrigin, dest, {
    mode = mode,
    neighbors = function(node)
      if node == currentOrigin then
        return reachable
      end
      return ns.Destinations(side, node)
    end,
    usable = function(node)
      return known[node]
    end,
    legPrice = function(from, to)
      local price, info = ns.LegPrice(side, from, to, currentOrigin, livePrices)
      return price, info.estimated
    end,
    legTime = function(from, to)
      return LegTime(side, from, to)
    end,
  })
end

local function Plain(text)
  return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- The tooltip's split blocks. Of two, the selected one is marked and the other one dimmed.
local function AddSplitLines(found)
  local two = TwoSplits(found)
  local selected = SelectedSplit(found)
  for _, entry in ipairs(OfferedSplits(found)) do
    local split = entry.split
    local line = HEADINGS[entry.heading] .. ": " .. PriceText(split) .. ", " .. SplitTimeText(split)
    local stops = StopoverText(split.path)
    if two and split ~= selected then
      GameTooltip:AddLine("|cff999999  " .. Plain(line) .. "|r")
      GameTooltip:AddLine("|cff999999    " .. stops .. "|r")
    else
      GameTooltip:AddLine((two and "> " or "") .. line)
      GameTooltip:AddLine((two and "    " or "  ") .. "|cffffffff" .. stops .. "|r")
    end
  end
  GameTooltip:AddLine("|cffaaaaaa" .. (two and "Scroll to switch, Shift-click to take" or "Shift-click to take") ..
      "|r")
end

-- Shift-click on a destination takes its selected split, as the Go buttons do. The game buys the
-- direct ticket as soon as a node is clicked, so while Shift is held over a node with a split,
-- SmartFlight puts its own button on top of it to take that click.
local shiftLayer -- the button over the node
local wheelLayer -- over a node with two different splits: takes the scroll wheel, not the mouse
local splitNode -- the node button under the mouse, if its destination has a split
local hoveredSplits -- that destination's splits, like `offer` (which may stay on another destination)

local function HideShiftLayer()
  if shiftLayer then
    shiftLayer:Hide()
  end
end

local function HideWheelLayer()
  if wheelLayer then
    wheelLayer:Hide()
  end
end

-- The split Shift-click would take on the hovered node right now, or nil.
local function ShiftSplit()
  if not splitNode or not hoveredSplits or not (IsShiftKeyDown and IsShiftKeyDown()) then
    return nil
  end
  return (SelectedSplit(hoveredSplits))
end

local function ShowShiftLayer(split)
  if not shiftLayer then
    shiftLayer = CreateFrame("Button", nil, TaxiFrame)
    shiftLayer:SetFrameStrata("FULLSCREEN")
    shiftLayer:RegisterForClicks("LeftButtonUp")
    shiftLayer:SetScript("OnClick", function(self)
      self:Hide()
      local chosen = self.split
      local target = chosen and chosen.path[1] == currentOrigin and chosen.path[2]
      if target and reachable[target] then
        ns.BuyWhenPriced(currentOrigin, target, chosen, 0)
      end
    end)
    -- The node lost the mouse to this button: show its tooltip again (our hook adds our lines).
    shiftLayer:SetScript("OnEnter", function(self)
      if self.node and TaxiNodeOnButtonEnter then
        TaxiNodeOnButtonEnter(self.node)
      end
    end)
    shiftLayer:SetScript("OnLeave", function(self)
      GameTooltip:Hide()
      self:Hide()
    end)
  end
  shiftLayer.node = splitNode
  shiftLayer.split = split
  shiftLayer:ClearAllPoints()
  shiftLayer:SetAllPoints(splitNode)
  shiftLayer:Show()
end

local function UpdateShiftLayer()
  local split = ShiftSplit()
  if split then
    ShowShiftLayer(split)
  else
    HideShiftLayer()
  end
end

-- Scroll up selects the cheapest (the upper block), down the fastest: a direction, not a toggle,
-- so several notches can't flip back and forth. A purchase already waiting keeps its own split.
local function OnWheel(self, delta)
  local kind = delta > 0 and "cheapest" or "fastest"
  if SmartFlightDB.settings.preferred == kind then
    return
  end
  SmartFlightDB.settings.preferred = kind
  -- Blizzard's handler starts the tooltip over, and our hook adds the lines with the new marker.
  if self.node and TaxiNodeOnButtonEnter then
    TaxiNodeOnButtonEnter(self.node)
  end
  ns.RefreshUI() -- panel and map, also when the offer is on another destination
end

local function ShowWheelLayer(node)
  if not wheelLayer then
    wheelLayer = CreateFrame("Frame", nil, TaxiFrame)
    wheelLayer:SetFrameStrata("FULLSCREEN_DIALOG") -- above the Shift button
    wheelLayer:EnableMouse(false) -- hovering and clicking go to what is below
    wheelLayer:EnableMouseWheel(true)
    wheelLayer:SetScript("OnMouseWheel", OnWheel)
  end
  wheelLayer.node = node
  wheelLayer:ClearAllPoints()
  wheelLayer:SetAllPoints(node)
  wheelLayer:Show()
end

local function IsOnPath(split, name)
  if not split then
    return false
  end
  for _, v in ipairs(split.path) do
    if v == name then
      return true
    end
  end
  return false
end

local function MakeSplit(route, dest, directPrice, directTime)
  return {
    finalDestination = dest,
    path = route.path,
    directPrice = directPrice,
    directTime = directTime,
    totalPrice = route.totalPrice,
    totalTime = not route.timeUnknown and route.totalTime or nil,
    priceUnknown = route.priceUnknown,
    saved = (directPrice and not route.priceUnknown) and (directPrice - route.totalPrice) or nil,
    timeDiff = (directTime and not route.timeUnknown) and (route.totalTime - directTime) or nil,
    estimated = route.priceEstimated and not route.priceUnknown,
  }
end

local function OnTaxiNodeEnter(button)
  if not button or not button.GetID or not currentOrigin or not SmartFlightDB then
    return
  end
  local index = button:GetID()
  nodeButtons[index] = button
  splitNode, hoveredSplits = nil, nil
  HideWheelLayer()
  if TaxiNodeGetType(index) ~= "REACHABLE" then
    return
  end
  local side = ns.PlayerSide()
  local dest = nodeNames[index] or CleanNodeName(TaxiNodeName(index))
  if not side or not dest then
    return
  end

  if ReadLivePrices() then
    ns.ObserveDiscount(side, currentOrigin, livePrices)
  end
  local directPrice = livePrices[dest]
  local directTime = LegTime(side, currentOrigin, dest)

  local journey = ns.PendingJourney(time())
  if journey and journey.at == currentOrigin and ns.NextStop(journey) == dest then
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(dest == journey.finalDestination and
                            "|cff00ff00[SmartFlight] Last ticket of your split trip|r" or
                            ("|cff00ff00[SmartFlight] Next ticket toward " .. journey.finalDestination .. "|r"))
  end

  GameTooltip:AddLine(" ")
  GameTooltip:AddLine("|cffffd100[SmartFlight]|r Direct: " ..
                          (directPrice and ("|cffffffff" .. FormatMoney(directPrice) .. "|r") or
                              "|cffaaaaaaunknown price|r") .. ", " ..
                          (directTime and FormatTime(directTime) or "|cffaaaaaaunknown time|r"))

  local routes = {
    cheapest = FindBestRoute(side, dest, "cheapest"),
    fastest = FindBestRoute(side, dest, "fastest"),
  }
  local cheapRoute, fastRoute = ns.PickSplits(directPrice, directTime, routes.cheapest, routes.fastest)
  routes.shown = { cheapest = cheapRoute ~= nil, fastest = fastRoute ~= nil }

  if cheapRoute or fastRoute then
    local found = { finalDestination = dest, directPrice = directPrice, directTime = directTime }
    found.cheapest = cheapRoute and MakeSplit(cheapRoute, dest, directPrice, directTime)
    if fastRoute then
      found.fastest = fastRoute == cheapRoute and found.cheapest or
                          MakeSplit(fastRoute, dest, directPrice, directTime)
    end
    -- Hovering the first stop of one of the offer's splits (to click it) keeps the offer.
    local keep = offer and ((offer.cheapest and offer.cheapest.path[2] == dest) or
                     (offer.fastest and offer.fastest.path[2] == dest))
    if not keep then
      offer = found
      RefreshTaxiPanel()
    end
    AddSplitLines(found)
    splitNode, hoveredSplits = button, found
    if TwoSplits(found) then
      ShowWheelLayer(button)
    end
  else
    if directPrice and directTime then
      GameTooltip:AddLine("|cffaaaaaaNo split worth taking: fly direct.|r")
    end
    if offer and not (IsOnPath(offer.cheapest, dest) or IsOnPath(offer.fastest, dest)) then
      -- No split to this destination: the panel stops offering the last one, unless this is one of
      -- its own stops (the player may be on the way to click its first stop).
      offer = nil
      RefreshTaxiPanel()
    end
  end
  UpdateShiftLayer()

  if SmartFlightDB.settings.debugMode then
    AddDebugLines(side, dest, directPrice, directTime, routes)
  end
  GameTooltip:Show()
end

-- The player is in the air on a ticket bought on this map.
local function OnTakeoff(ticket)
  -- Kept in SavedVariables so a /reload in the air doesn't lose the measurement; time() (not
  -- GetTime) so the clock is still valid after a client restart.
  SmartFlightCharDB.flight = {
    from = ticket.from,
    to = ticket.to,
    price = ticket.price,
    startTime = time(),
    speedFactor = ns.SpeedFactor(),
  }
  -- For the window: a time the player measured gives a countdown, a built-in one "lands around".
  local t, source = ns.GetTime(ns.PlayerSide(), ticket.from, ticket.to)
  if t then
    SmartFlightCharDB.flight.expected = t * ns.SpeedFactor()
    SmartFlightCharDB.flight.expectedExact = source == "measured"
  end

  local result = ns.OnTicketBought(ticket.from, ticket.to, ticket.price, time(), ticket.suggestion,
      ticket.chosen)
  if (result == "started" or result == "continued") and ticket.withGo then
    SmartFlightCharDB.journey.autoFly = true -- the player chose the split itself: Fly On at stops applies
  end
  if result then
    Debug("Split-ticket trip: " .. result .. " (" .. ticket.from .. " -> " .. ticket.to .. ")")
  end
  ns.RefreshUI()
end

local function WatchTakeoff(ticket, waited)
  if pendingTicket ~= ticket then
    return -- a newer ticket replaced this one
  end
  if UnitOnTaxi("player") then
    pendingTicket = nil
    OnTakeoff(ticket)
  elseif waited >= TAKEOFF_TIMEOUT then
    pendingTicket = nil
    Debug("No take-off after buying " .. ticket.from .. " -> " .. ticket.to .. ": nothing recorded.")
  else
    C_Timer.After(TAKEOFF_CHECK, function()
      WatchTakeoff(ticket, waited + TAKEOFF_CHECK)
    end)
  end
end

local function OnTakeTaxiNode(index)
  buying = nil -- a ticket is bought: one still waiting for its price must not follow it
  local dest = nodeNames[index]
  if not currentOrigin or not dest then
    return
  end
  ReadLivePrices()
  -- The split chosen with Go or Shift; a plain click on a first stop: the offer's split that
  -- starts there, the selected one first.
  local suggestion = buyingSplit
  if not suggestion and offer then
    local selected = SelectedSplit(offer)
    local other = selected == offer.cheapest and offer.fastest or offer.cheapest
    for _, split in ipairs({ selected, other }) do
      if split.path[1] == currentOrigin and split.path[2] == dest then
        suggestion = split
        break
      end
    end
  end
  if suggestion and not suggestion.directPrice then
    -- The direct price hadn't loaded when the split was found; without it the trip isn't tracked.
    suggestion.directPrice = livePrices[suggestion.finalDestination]
  end
  pendingTicket = { from = currentOrigin, to = dest, price = livePrices[dest], suggestion = suggestion,
    withGo = buyingWithGo, chosen = buyingSplit ~= nil }
  WatchTakeoff(pendingTicket, 0)
end

-- Landing: record the measured time and the flight, then check for a split-ticket trip.
local function OnFlightEnded()
  local f = SmartFlightCharDB.flight
  SmartFlightCharDB.flight = nil
  local elapsed = time() - f.startTime
  if f.interrupted then
    -- Logged out in the air: elapsed includes the time offline.
    ns.RecordFlight(f.from, f.to, f.price, nil, time(), ns.CharacterName())
    Debug(string.format("Landed at %s after logging in mid-flight: time not recorded.", f.to))
    ArrivedAt(f.to)
    return
  end
  ns.RecordFlight(f.from, f.to, f.price, elapsed, time(), ns.CharacterName())
  local stored, reason = ns.RecordTime(ns.PlayerSide(), f.from, f.to, elapsed, f.speedFactor)
  if stored then
    Debug(string.format("Recorded %s -> %s: %ds (stored %ds without boosts)", f.from, f.to, math.floor(elapsed),
        stored))
  else
    Debug(string.format("Ignored time %s -> %s: %ds (%s)", f.from, f.to, math.floor(elapsed), tostring(reason)))
  end
  ArrivedAt(f.to)
end

local function WatchLanding(waited)
  if not SmartFlightCharDB.flight then
    return -- already handled (e.g. a second PLAYER_CONTROL_GAINED)
  end
  if not UnitOnTaxi("player") then
    OnFlightEnded()
  elseif waited < LANDING_TIMEOUT then
    C_Timer.After(LANDING_CHECK, function()
      WatchLanding(waited + LANDING_CHECK)
    end)
  end
end

-------------------------------------------------------------------------------
-- Events and hooks
-------------------------------------------------------------------------------

frame:SetScript("OnEvent", function(_, event, arg1, arg2)
  if event == "ADDON_LOADED" and arg1 == addonName then
    local migrated = ns.InitDB()
    if ns.InitBroker then
      ns.InitBroker()
    end
    if TaxiNodeOnButtonEnter then
      hooksecurefunc("TaxiNodeOnButtonEnter", OnTaxiNodeEnter)
    end
    hooksecurefunc("TakeTaxiNode", OnTakeTaxiNode)
    if migrated > 0 then
      Print("Kept " .. migrated .. " measured flight times from the previous version.")
    end
  elseif event == "TAXIMAP_OPENED" then
    mapOpen = true
    ScanTaxiMap()
  elseif event == "TAXIMAP_CLOSED" then
    mapOpen = false
    buying = nil
    offer = nil
    splitNode, hoveredSplits = nil, nil
    HideShiftLayer()
    HideWheelLayer()
    if ns.ClearRouteOnMap then
      ns.ClearRouteOnMap()
    end
  elseif event == "MODIFIER_STATE_CHANGED" then
    if arg1 == "LSHIFT" or arg1 == "RSHIFT" then
      if mapOpen and splitNode and splitNode.IsMouseOver and splitNode:IsMouseOver() then
        UpdateShiftLayer()
      elseif arg2 == 0 then
        HideShiftLayer()
      end
    end
  elseif event == "UPDATE_MOUSEOVER_UNIT" then
    if SmartFlightDB and ns.FlyOnJourney(time()) then
      C_Timer.After(0, AddFlyOnWarning)
    end
  elseif event == "PLAYER_CONTROL_GAINED" then
    if SmartFlightCharDB and SmartFlightCharDB.flight then
      WatchLanding(0)
    end
  elseif event == "PLAYER_ENTERING_WORLD" then
    local isInitialLogin = arg1
    if isInitialLogin and SmartFlightCharDB and SmartFlightCharDB.flight and UnitOnTaxi("player") then
      -- Logged in mid-air (a /reload keeps the measurement; a logout doesn't).
      SmartFlightCharDB.flight.interrupted = true
      ns.InterruptJourney()
    end
    -- Landed during a loading screen or while logged out: the time can't be trusted.
    local missed = SmartFlightCharDB and not UnitOnTaxi("player")
    if missed and SmartFlightCharDB.flight then
      Debug("Dropped the flight time measurement: landed while not watching.")
      local f = SmartFlightCharDB.flight
      SmartFlightCharDB.flight = nil
      ns.InterruptJourney()
      ns.RecordFlight(f.from, f.to, f.price, nil, time(), ns.CharacterName())
    end
    -- Also without a stored flight: 0.9.0 dropped it but left its trip "in the air".
    if missed then
      ns.LandingMissed(time())
      ns.RefreshUI()
    end
  end
end)

-------------------------------------------------------------------------------
-- Slash commands
-------------------------------------------------------------------------------

local function OnOff(v)
  return v and "ON" or "OFF"
end

SLASH_SMARTFLIGHT1 = "/sf"
SLASH_SMARTFLIGHT2 = "/smartflight"
SlashCmdList["SMARTFLIGHT"] = function(msg)
  local cmd = string.lower(strtrim(msg or ""))
  local cfg = SmartFlightDB.settings

  if cmd == "" then
    ns.ToggleWindow()
  elseif cmd == "cheapest" or cmd == "fastest" then
    cfg.preferred = cmd
    ns.RefreshUI()
    Print("Destinations with two splits now start on the " .. cmd .. ".")
  elseif cmd == "debug" then
    cfg.debugMode = not cfg.debugMode
    ns.RefreshUI()
    Print("Debug: |cffffffff" .. OnOff(cfg.debugMode) .. "|r.")
    local side = ns.PlayerSide()
    local times, prices = ns.CountSaved(side)
    Debug(string.format("%s: %d measured times, %d seen prices, Frequent Flier %s", tostring(side), times, prices,
        tostring(ns.RefreshFrequentFlier())))
  else
    Print("|cffffff00/sf|r opens the SmartFlight window. Shortcuts: |cffffff00/sf cheapest|r, " ..
        "|cffffff00/sf fastest|r, |cffffff00/sf debug|r")
  end
end
