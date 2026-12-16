-- The SmartFlight window (/sf): trip in progress, totals, recent trips and settings.
local _, ns = ...

local FormatMoney, FormatTime = ns.FormatMoney, ns.FormatTime
local RECENT_LINES = 8
local WIDTH = 340

local window
local tripText, dropButton, totalsText, recentLines, noTripsText
local modeButton, splitCheck, debugCheck, minimapCheck

local function Signed(value, formatter)
  if value > 0 then
    return "+" .. formatter(value)
  elseif value < 0 then
    return "-" .. formatter(-value)
  end
  return "same"
end

local function TripStatus()
  local now = time()
  local pending = ns.PendingJourney(now)
  if pending then
    return string.format("Continuing to |cffffffff%s|r?\nNext ticket at %s: |cff00ff00%s|r (buy it within %s)",
        pending.finalDestination, pending.at, tostring(ns.NextStop(pending)), FormatTime(ns.TRIP_WINDOW)), true
  end
  local j = SmartFlightCharDB and SmartFlightCharDB.journey
  if j and not j.at then
    return string.format("On the way to |cffffffff%s|r, then |cffffffff%s|r.", j.to, j.finalDestination), false
  end
  return "|cffaaaaaaNo split-ticket trip under way.|r", false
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

  SectionTitle("Totals", -122)
  totalsText = SmallText(-140)

  SectionTitle("Recent split-ticket trips", -184)
  recentLines = {}
  for i = 1, RECENT_LINES do
    recentLines[i] = SmallText(-202 - (i - 1) * 16)
    recentLines[i]:SetWordWrap(false)
  end
  noTripsText = SmallText(-202)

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

  local status, pending = TripStatus()
  tripText:SetText(status)
  if pending then
    dropButton:Show()
  else
    dropButton:Hide()
  end

  local s = SmartFlightDB.stats
  local saved, extra = s.totalTimeSaved or 0, s.totalExtraTime or 0
  local function Time(sec)
    return sec > 0 and FormatTime(sec) or "0s"
  end
  local net = saved >= extra and (Time(saved - extra) .. " saved") or (Time(extra - saved) .. " lost")
  totalsText:SetText(string.format("Saved |cffffffff%s|r on |cffffffff%d|r split-ticket trips\n" ..
                                       "Time: %s saved, %s extra (net %s)", FormatMoney(s.totalCopperSaved or 0),
      s.tripsCount or 0, Time(saved), Time(extra), net))

  local trips = SmartFlightDB.recentTrips
  for i = 1, RECENT_LINES do
    local t = trips[i]
    if t then
      local savedText = t.saved >= 0 and ("|cff33ff66" .. Signed(t.saved, FormatMoney) .. "|r") or
                            ("|cffffaa00" .. Signed(t.saved, FormatMoney) .. "|r")
      local timeDiff = t.timeDiff and Signed(t.timeDiff, FormatTime) or "?"
      recentLines[i]:SetText(string.format("|cffaaaaaa%s %s|r  %s  %s, %s time", date("%m-%d", t.time),
          tostring(t.character or ""), table.concat(t.path, " > "), savedText, timeDiff))
    else
      recentLines[i]:SetText("")
    end
  end
  noTripsText:SetText(#trips == 0 and "|cffaaaaaaNone yet. Hover a destination on the flight map to see " ..
                          "suggestions.|r" or "")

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
