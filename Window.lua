-- The SmartFlight window (/sf): the flight or trip under way, flights (filter, totals, recent list) and
-- settings.
local _, ns = ...

local FormatMoney, FormatTime = ns.FormatMoney, ns.FormatTime
local RECENT_ENTRIES = 5 -- each entry takes two lines
local ENTRY_HEIGHT = 28
local WIDTH = 340

local window
local tripText, dropButton, totalsText, recentLines, noTripsText, filterButtons
local modeButton, splitCheck, debugCheck, minimapCheck

-- The list filter: buttons in this order; the setting is SmartFlightDB.settings.listFilter.
local FILTERS = {
  { key = "all", label = "All", width = 44 },
  { key = "split", label = "Split tickets", width = 92 },
  { key = "direct", label = "Direct flights", width = 100 },
}

local function Time(sec)
  return sec > 0 and FormatTime(sec) or "0s"
end

local function Count(n, singular, plural)
  return "|cffffffff" .. n .. "|r " .. (n == 1 and singular or plural)
end

-- The two lines above the list, for the selected filter.
function ns.TotalsText(s, filter)
  if filter == "split" then
    local saved, extra = s.totalTimeSaved or 0, s.totalExtraTime or 0
    local net = saved >= extra and (Time(saved - extra) .. " saved") or (Time(extra - saved) .. " lost")
    return string.format("Saved |cffffffff%s|r on %s\nTime: %s saved, %s extra (net %s)",
        FormatMoney(s.totalCopperSaved or 0), Count(s.tripsCount or 0, "split-ticket trip", "split-ticket trips"),
        Time(saved), Time(extra), net)
  end
  local count, spent, air = s.flightsCount or 0, s.copperSpent or 0, s.airTime or 0
  local singular, plural = "flight", "flights"
  if filter == "direct" then
    count = count - (s.splitFlights or 0)
    spent = spent - (s.splitCopperSpent or 0)
    air = air - (s.splitAirTime or 0)
    singular, plural = "direct flight", "direct flights"
  end
  return string.format("%s, |cffffffff%s|r spent\n%s in the air", Count(count, singular, plural), FormatMoney(spent),
      Time(air))
end

-- One entry of the list, as two lines: the route, then (indented) date, character, cost and time.
-- A direct flight or a split-ticket trip.
function ns.EntryText(e)
  local who = string.format("|cffaaaaaa%s %s|r", date("%m-%d", e.time), tostring(e.character or ""))
  if e.path then
    local savedText = e.saved >= 0 and ("|cff33ff66saved " .. FormatMoney(e.saved) .. "|r") or
                          ("|cffffaa00" .. FormatMoney(-e.saved) .. " more|r")
    local timeText = "|cffaaaaaatime unknown|r"
    if e.timeDiff and e.timeDiff < 0 then
      timeText = FormatTime(-e.timeDiff) .. " faster"
    elseif e.timeDiff and e.timeDiff > 0 then
      timeText = FormatTime(e.timeDiff) .. " slower"
    elseif e.timeDiff then
      timeText = "same time"
    end
    return table.concat(e.path, " > "), who .. "  " .. savedText .. ", " .. timeText
  end
  return e.from .. " > " .. e.to, who .. "  " .. (e.price and FormatMoney(e.price) or "|cffaaaaaaprice unknown|r") ..
             ", " .. (e.duration and FormatTime(e.duration) or "|cffaaaaaatracking interrupted|r")
end

-- The Trip section: the flight or split-ticket trip under way. Returns text, whether the
-- "Not continuing" button applies, and whether the text is a countdown (changes every second).
function ns.TripStatus()
  local now = time()
  local pending = ns.PendingJourney(now)
  if pending then
    return string.format("Continuing to |cffffffff%s|r?\nNext ticket at %s: |cff00ff00%s|r (buy it within %s)",
        pending.finalDestination, pending.at, tostring(ns.NextStop(pending)), FormatTime(ns.TRIP_WINDOW)), true
  end
  local j = SmartFlightCharDB and SmartFlightCharDB.journey
  local f = SmartFlightCharDB and SmartFlightCharDB.flight
  if f then
    local text
    if j and not j.at and j.to == f.to and j.finalDestination ~= f.to then
      text = string.format("Flying to |cffffffff%s|r, then on to |cffffffff%s|r.", f.to, j.finalDestination)
    else
      text = string.format("Flying from |cffffffff%s|r to |cffffffff%s|r.", f.from, f.to)
    end
    -- No landing time after logging in mid-air: the flight's clock includes the time offline.
    if f.expected and not f.interrupted then
      local landing = f.startTime + f.expected
      if f.expectedExact then
        local left = landing - time()
        if left > 0 then
          return text .. "\nLands in |cffffffff" .. FormatTime(left) .. "|r.", false, true
        end
        return text .. "\nLanding any moment.", false, true
      end
      text = text .. "\nLands around |cffffffff" .. date("%H:%M", landing) .. "|r."
    end
    return text, false
  end
  if j and not j.at then
    return string.format("On the way to |cffffffff%s|r, then |cffffffff%s|r.", j.to, j.finalDestination), false
  end
  return "|cffaaaaaaNot flying.|r", false
end

-- While the window is open on a flight with a measured time, the Trip text counts down once a
-- second. Stops by itself when the window closes or the countdown ends.
local countdownRunning = false
local function Countdown()
  countdownRunning = false
  if not window or not window:IsShown() then
    return
  end
  local status, _, ticking = ns.TripStatus()
  if ticking then
    tripText:SetText(status)
    countdownRunning = true
    C_Timer.After(1, Countdown)
  end
end

local function SectionTitle(text, y)
  local fs = window:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  fs:SetPoint("TOPLEFT", window, "TOPLEFT", 14, y)
  fs:SetText(text)
  return fs
end

local function SmallText(y, x)
  local fs = window:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  fs:SetPoint("TOPLEFT", window, "TOPLEFT", x or 16, y)
  fs:SetWidth(WIDTH - 32)
  fs:SetJustifyH("LEFT")
  return fs
end

local function SavePosition()
  local point, _, relativePoint, x, y = window:GetPoint()
  SmartFlightDB.settings.window = { point = point, relativePoint = relativePoint, x = x, y = y }
end

local function CreateWindow()
  window = ns.CreateBackdropFrame("SmartFlightWindow", UIParent)
  window:SetWidth(WIDTH)
  window:SetHeight(440)
  window:SetFrameStrata("DIALOG")
  window:SetClampedToScreen(true)
  window:SetMovable(true)
  window:EnableMouse(true)
  window:RegisterForDrag("LeftButton")
  window:SetScript("OnDragStart", window.StartMoving)
  window:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    SavePosition()
  end)
  local pos = SmartFlightDB.settings.window
  if pos then
    window:SetPoint(pos.point, UIParent, pos.relativePoint, pos.x, pos.y)
  else
    window:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
  end
  window:Hide()
  -- Close with Escape.
  if UISpecialFrames then
    table.insert(UISpecialFrames, "SmartFlightWindow")
  end

  local logo = window:CreateTexture(nil, "ARTWORK")
  logo:SetWidth(24)
  logo:SetHeight(24)
  logo:SetPoint("TOPLEFT", window, "TOPLEFT", 12, -10)
  logo:SetTexture("Interface\\AddOns\\SmartFlight\\logo")
  local title = window:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("LEFT", logo, "RIGHT", 6, 0)
  title:SetText("|cff00ff00SmartFlight|r")

  local close = ns.CreateButton(window, 24, "X", function()
    window:Hide()
  end)
  close:SetPoint("TOPRIGHT", window, "TOPRIGHT", -8, -8)

  SectionTitle("Trip", -44)
  tripText = SmallText(-62)
  dropButton = ns.CreateButton(window, 120, "Not continuing", function()
    ns.DropJourney()
    ns.RefreshUI()
  end)
  dropButton:SetPoint("TOPLEFT", window, "TOPLEFT", 14, -92)

  SectionTitle("Flights", -122)
  filterButtons = {}
  local x = 70
  for _, f in ipairs(FILTERS) do
    local b = ns.CreateButton(window, f.width, f.label, function()
      SmartFlightDB.settings.listFilter = f.key
      ns.RefreshWindow()
    end)
    b:SetPoint("TOPLEFT", window, "TOPLEFT", x, -118)
    b.filterKey, b.label = f.key, f.label
    filterButtons[#filterButtons + 1] = b
    x = x + f.width + 4
  end
  totalsText = SmallText(-146)

  recentLines = {}
  for i = 1, RECENT_ENTRIES do
    local y = -186 - (i - 1) * ENTRY_HEIGHT
    local route, details = SmallText(y), SmallText(y - 12, 28)
    route:SetWordWrap(false)
    details:SetWordWrap(false)
    details:SetWidth(WIDTH - 44)
    recentLines[i] = { route = route, details = details }
  end
  noTripsText = SmallText(-186)

  SectionTitle("Settings", -342)
  modeButton = ns.CreateButton(window, 130, "", function()
    local cfg = SmartFlightDB.settings
    cfg.optimizeFor = (cfg.optimizeFor == "fastest") and "cheapest" or "fastest"
    ns.RefreshUI()
  end)
  modeButton:SetPoint("TOPLEFT", window, "TOPLEFT", 14, -360)
  splitCheck = ns.CreateCheck(window, "Split-ticket suggestions", function(checked)
    SmartFlightDB.settings.showSplitSuggestions = checked
    ns.RefreshUI()
  end)
  splitCheck:SetPoint("TOPLEFT", window, "TOPLEFT", 160, -361)
  debugCheck = ns.CreateCheck(window, "Debug info", function(checked)
    SmartFlightDB.settings.debugMode = checked
    ns.RefreshUI()
  end)
  debugCheck:SetPoint("TOPLEFT", window, "TOPLEFT", 160, -385)
  minimapCheck = ns.CreateCheck(window, "Minimap button", function(checked)
    ns.SetMinimapButtonShown(checked)
  end)
  minimapCheck:SetPoint("TOPLEFT", window, "TOPLEFT", 160, -409)

  window:SetScript("OnShow", function()
    ns.RefreshWindow()
  end)
end

function ns.RefreshWindow()
  if not window or not window:IsShown() then
    return
  end
  local cfg = SmartFlightDB.settings

  local status, pending, ticking = ns.TripStatus()
  tripText:SetText(status)
  if ticking and not countdownRunning then
    countdownRunning = true
    C_Timer.After(1, Countdown)
  end
  if pending then
    dropButton:Show()
  else
    dropButton:Hide()
  end

  local filter = cfg.listFilter or "all"
  for _, b in ipairs(filterButtons) do
    if b.filterKey == filter then
      b:SetText("|cffffffff" .. b.label .. "|r")
      b:LockHighlight()
    else
      b:SetText(b.label)
      b:UnlockHighlight()
    end
  end

  totalsText:SetText(ns.TotalsText(SmartFlightDB.stats, filter))
  local entries = ns.ListEntries(SmartFlightDB.recentFlights, SmartFlightDB.recentTrips, filter, RECENT_ENTRIES)
  for i = 1, RECENT_ENTRIES do
    local route, details = "", ""
    if entries[i] then
      route, details = ns.EntryText(entries[i])
    end
    recentLines[i].route:SetText(route)
    recentLines[i].details:SetText(details)
  end
  local empty = {
    all = "No flights yet.",
    split = "None yet. Hover a destination on the flight map to see suggestions.",
    direct = "No direct flights yet.",
  }
  noTripsText:SetText(#entries == 0 and ("|cffaaaaaa" .. empty[filter] .. "|r") or "")

  modeButton:SetText(cfg.optimizeFor == "fastest" and "Mode: Fastest" or "Mode: Cheapest")
  splitCheck:SetChecked(cfg.showSplitSuggestions ~= false)
  debugCheck:SetChecked(cfg.debugMode and true or false)
  -- Only when LibDBIcon is loaded (it comes with the packaged release).
  if ns.HasMinimapButton and ns.HasMinimapButton() then
    minimapCheck:SetChecked(not cfg.minimap.hide)
    minimapCheck:Show()
  else
    minimapCheck:Hide()
  end
end

function ns.GetWindow()
  if not window then
    CreateWindow()
  end
  return window
end

function ns.ToggleWindow()
  local w = ns.GetWindow()
  if w:IsShown() then
    w:Hide()
  else
    w:Show()
  end
end
