-- The SmartFlight window (/sf), styled like the game's Achievements > Statistics window (the same
-- look as Countless): tabs as bronze category buttons on parchment on the left, with the flight or
-- trip under way below them; on the right, the open tab:
--   Overview  all-time totals, this month, most flown routes and flight masters, characters
--   History   every flight in the log (History.lua) by month, with filters and search
--   Settings  one row per setting with a line on what it does
-- The Overview and History lists draw a fixed set of reused rows (LIST_ROWS) over however many
-- entries there are; scrolling only changes which entries the rows show.
local _, ns = ...

local FormatMoney, FormatTime = ns.FormatMoney, ns.FormatTime

local WIDTH, HEIGHT = 660, 480
local INSET = 24 -- inside the wood border
local TOP = 66 -- below the title banner
local LEFT_WIDTH = 170
local RIGHT_X = INSET + LEFT_WIDTH + 6 -- where the right side starts
local RIGHT_WIDTH = WIDTH - RIGHT_X - INSET
local ROW_HEIGHT = 22
local SCROLL_WIDTH = 14
local TOOLBAR_HEIGHT = 58 -- History: filter buttons, then the totals line
local GREY = "|cff888888"
local LIGHT = "|cffd0d0d0" -- descriptions on dark bands
local DARK = "|cff2e1f0e" -- text straight on parchment
local BAND_ALPHA = 0.6 -- dark bands behind text on parchment
local WHITE = "|cffffffff"
local GREEN = "|cff33ff66"
local ORANGE = "|cffffaa00"

local ART = "Interface\\AchievementFrame\\UI-Achievement-"
local STAT_BUTTONS = ART .. "Stat-Buttons" -- header banner and the two row stripes
local PLUS_MINUS = ART .. "PlusMinus"
local BACKGROUND_ATLAS = "UI-Background-Rock-Brown"

local TABS = {
  { key = "overview", label = "Overview" },
  { key = "history", label = "History" },
  { key = "settings", label = "Settings" },
}

-- History filter buttons, in this order; the setting is SmartFlightDB.settings.listFilter.
local FILTERS = {
  { key = "all", label = "All", width = 40 },
  { key = "split", label = "Split tickets", width = 90 },
  { key = "direct", label = "Direct", width = 58 },
}

local window, tripText, dropButton, tabButtons, filterButtons, charButton, searchBox, totalsText
local historyBar, listFrame, slider, settingsPanel, emptyText
local modeButton, debugCheck, minimapCheck, autoFlyCheck, drawingsCheck
local lines = {} -- the reused list rows
local visibleRows = 1 -- how many rows fit in the list (set when it's laid out)
local rows = {} -- what the list shows: rows from ns.HistoryRows or OverviewRows
local offset = 0 -- index in `rows` of the row above the first one shown

-- History view state, for this session.
local view = { character = nil, search = "", months = {}, trips = {} }

local function Time(sec)
  return sec > 0 and FormatTime(sec) or "0s"
end

local function Count(n, singular, plural)
  return WHITE .. n .. "|r " .. (n == 1 and singular or plural)
end

-- The totals line above the History list, for the selected filter (all-time figures).
function ns.TotalsText(s, filter)
  if filter == "split" then
    local saved, extra = s.totalTimeSaved or 0, s.totalExtraTime or 0
    local net = saved >= extra and (Time(saved - extra) .. " saved") or (Time(extra - saved) .. " lost")
    local money = WHITE .. FormatMoney(s.totalCopperSaved or 0) .. "|r" .. ns.SavedPercent(s)
    return string.format("Saved %s on %s\nTime: %s saved, %s extra (net %s%s)", money,
        Count(s.tripsCount or 0, "split-ticket trip", "split-ticket trips"),
        Time(saved), Time(extra), net, ns.TimePercent(s))
  end
  local count, spent, air = s.flightsCount or 0, s.copperSpent or 0, s.airTime or 0
  local singular, plural = "flight", "flights"
  if filter == "direct" then
    count = count - (s.splitFlights or 0)
    spent = spent - (s.splitCopperSpent or 0)
    air = air - (s.splitAirTime or 0)
    singular, plural = "direct flight", "direct flights"
  end
  return string.format("%s, %s%s|r spent\n%s in the air", Count(count, singular, plural), WHITE, FormatMoney(spent),
      Time(air))
end

local function Price(copper)
  return copper and FormatMoney(copper) or (GREY .. "price unknown|r")
end

local function Duration(sec)
  return sec and FormatTime(sec) or (GREY .. "time unknown|r")
end

-- " (12%)", or "" when there is nothing to compare with.
local function Share(part, whole)
  local percent = ns.Percent(part, whole)
  return percent and (" (" .. percent .. ")") or ""
end

local function Saved(saved, directPrice)
  if saved >= 0 then
    return GREEN .. "saved " .. FormatMoney(saved) .. Share(saved, directPrice) .. "|r"
  end
  return ORANGE .. FormatMoney(-saved) .. " more" .. Share(saved, directPrice) .. "|r"
end

local function TimeDiffText(diff, directTime)
  if not diff then
    return GREY .. "time unknown|r"
  elseif diff < 0 then
    return FormatTime(-diff) .. " faster" .. Share(diff, directTime)
  elseif diff > 0 then
    return FormatTime(diff) .. " slower" .. Share(diff, directTime)
  end
  return "same time"
end

local function Route(names)
  local short = {}
  for i, name in ipairs(names) do
    short[i] = ns.ShortName(name)
  end
  return table.concat(short, " > ")
end

-- A list row's text: label (left) and value (right).
function ns.RowText(row)
  local item = row.item
  if row.kind == "month" then
    return row.label, string.format("%s  %s", Count(row.count, "flight", "flights"), FormatMoney(row.spent))
  elseif row.kind == "trip" then
    return date("%a %d  %H:%M", item.time) .. "   " .. Route(item.path), Saved(item.saved, (ns.TripDirect(item)))
  elseif row.kind == "leg" then
    return GREY .. date("%H:%M", item.time) .. "|r   " .. Route({ item.from, item.to }),
        Price(item.price) .. "   " .. Duration(item.duration)
  elseif row.kind == "flight" then
    return date("%a %d  %H:%M", item.time) .. "   " .. Route({ item.from, item.to }),
        Price(item.price) .. "   " .. Duration(item.duration)
  end
  return row.label or "", row.value or ""
end

-- The Overview as list rows: section headers and label/value rows.
function ns.OverviewRows(stats, summary)
  local out, light = {}, true
  local function Header(text)
    out[#out + 1] = { kind = "header", label = text }
    light = true
  end
  local function Line(label, value)
    out[#out + 1] = { kind = "line", label = label, value = value, light = light }
    light = not light
  end
  local saved, extra = stats.totalTimeSaved or 0, stats.totalExtraTime or 0

  Header("All time")
  Line("Flights", WHITE .. (stats.flightsCount or 0) .. "|r")
  Line("Gold spent on flights", FormatMoney(stats.copperSpent or 0))
  Line("Time in the air", Time(stats.airTime or 0))
  Line("Split-ticket trips", WHITE .. (stats.tripsCount or 0) .. "|r")
  Line("Saved with split tickets", FormatMoney(stats.totalCopperSaved or 0) .. ns.SavedPercent(stats))
  Line("Time won or lost on split trips",
      (saved >= extra and (Time(saved - extra) .. " won") or (Time(extra - saved) .. " lost")) ..
          ns.TimePercent(stats))

  for _, m in ipairs({ { "This month", summary.thisMonth }, { "Last month", summary.lastMonth } }) do
    Header(m[1])
    Line("Flights", WHITE .. m[2].flights .. "|r")
    Line("Gold spent", FormatMoney(m[2].spent))
    Line("Time in the air", Time(m[2].air))
  end

  if #summary.routes > 0 then
    Header("Most flown routes")
    for _, r in ipairs(summary.routes) do
      Line(r.name, Count(r.count, "flight", "flights"))
    end
    Header("Most visited flight masters")
    for _, p in ipairs(summary.places) do
      Line(p.name, Count(p.count, "landing", "landings"))
    end
  end
  if #summary.characters > 0 then
    Header("Characters")
    for _, c in ipairs(summary.characters) do
      Line(c.name, Count(c.flights, "flight", "flights") .. ", " .. FormatMoney(c.spent))
    end
  end
  if summary.first then
    Header("Flight log")
    Line("Logged since", date("%Y-%m-%d", summary.first))
  end
  return out
end

-- The Trip section: the flight or split-ticket trip under way. Returns text, whether the
-- "Not continuing" button applies, and whether the text is a countdown (changes every second).
function ns.TripStatus()
  local now = time()
  local pending = ns.PendingJourney(now)
  if pending then
    return string.format("Continuing to %s%s|r?\nNext ticket at %s: |cff00ff00%s|r (buy it within %s)", WHITE,
        pending.finalDestination, pending.at, tostring(ns.NextStop(pending)), FormatTime(ns.TRIP_WINDOW)), true
  end
  local j = SmartFlightCharDB and SmartFlightCharDB.journey
  local f = SmartFlightCharDB and SmartFlightCharDB.flight
  if f then
    local text
    if j and not j.at and j.to == f.to and j.finalDestination ~= f.to then
      text = string.format("Flying to %s%s|r, then on to %s%s|r.", WHITE, f.to, WHITE, j.finalDestination)
    else
      text = string.format("Flying from %s%s|r to %s%s|r.", WHITE, f.from, WHITE, f.to)
    end
    -- No landing time after logging in mid-air: the flight's clock includes the time offline.
    if f.expected and not f.interrupted then
      local landing = f.startTime + f.expected
      if f.expectedExact then
        local left = landing - time()
        if left > 0 then
          return text .. "\nLands in " .. WHITE .. FormatTime(left) .. "|r.", false, true
        end
        return text .. "\nLanding any moment.", false, true
      end
      text = text .. "\nLands around " .. WHITE .. date("%H:%M", landing) .. "|r."
    end
    return text, false
  end
  return LIGHT .. "Not flying.|r", false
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

-- The list ---------------------------------------------------------------------------------

local function HideTooltip()
  GameTooltip:Hide()
end

local function AddFlightLines(f)
  GameTooltip:AddDoubleLine(f.from, "", 1, 1, 1)
  GameTooltip:AddDoubleLine("to " .. f.to, "", 1, 1, 1)
  GameTooltip:AddDoubleLine("Paid", Price(f.price))
  GameTooltip:AddDoubleLine("In the air", Duration(f.duration))
end

-- Details of a flight or trip row; nothing for headers and overview lines.
local function ShowRowTooltip(line)
  local row = line.row
  if not row or not row.item then
    return
  end
  local item = row.item
  GameTooltip:SetOwner(line, "ANCHOR_RIGHT")
  if row.kind == "trip" then
    GameTooltip:AddLine("Split-ticket trip")
    GameTooltip:AddLine(table.concat(item.path, " > "), 1, 1, 1, true)
    local directPrice, directTime = ns.TripDirect(item)
    GameTooltip:AddDoubleLine("Money", Saved(item.saved, directPrice))
    GameTooltip:AddDoubleLine("Time", TimeDiffText(item.timeDiff, directTime))
    if #item.legs > 0 then
      GameTooltip:AddLine(GREY .. "Click to show or hide its " .. #item.legs .. " flights.|r")
    else
      GameTooltip:AddLine(GREY .. "Its flights were flown before SmartFlight kept every flight.|r", 1, 1, 1, true)
    end
  else
    GameTooltip:AddLine(row.kind == "leg" and "Flight of a split-ticket trip" or "Flight")
    AddFlightLines(item)
  end
  GameTooltip:AddDoubleLine("Landed", date("%Y-%m-%d %H:%M", item.time))
  if item.character then
    GameTooltip:AddDoubleLine("Character", item.character)
  end
  GameTooltip:Show()
end

local function OnRowClick(line)
  local row = line.row
  if not row then
    return
  end
  if row.kind == "month" then
    view.months[row.key] = not row.open
    ns.RefreshWindow()
  elseif row.kind == "trip" and #row.item.legs > 0 then
    view.trips[row.item.id] = not row.open or nil
    ns.RefreshWindow()
  end
end

local function StatButtonsTexture(line, left, right, top, bottom)
  local tex = line:CreateTexture(nil, "BACKGROUND")
  tex:SetTexture(STAT_BUTTONS)
  tex:SetTexCoord(left, right, top, bottom)
  return tex
end

-- A reused list row: a banner (section or month header), or a striped row with a label on the
-- left and a value on the right, and a +/- for what opens.
local function CreateLine(i)
  local line = CreateFrame("Button", nil, listFrame)
  line:SetHeight(ROW_HEIGHT)
  line:SetPoint("TOPLEFT", listFrame, "TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
  line:SetPoint("TOPRIGHT", listFrame, "TOPRIGHT", -SCROLL_WIDTH - 4, -(i - 1) * ROW_HEIGHT)
  line.bannerLeft = StatButtonsTexture(line, 0, 0.08984375, 0, 0.1796875)
  line.bannerLeft:SetSize(23, 23)
  line.bannerLeft:SetPoint("BOTTOMLEFT", line, "BOTTOMLEFT", 0, -1)
  line.bannerRight = StatButtonsTexture(line, 0.91015625, 1, 0, 0.1796875)
  line.bannerRight:SetSize(23, 23)
  line.bannerRight:SetPoint("BOTTOMRIGHT", line, "BOTTOMRIGHT", 0, -1)
  line.bannerMiddle = StatButtonsTexture(line, 0.08984375, 0.91015625, 0, 0.1796875)
  line.bannerMiddle:SetHeight(23)
  line.bannerMiddle:SetPoint("TOPLEFT", line.bannerLeft, "TOPRIGHT")
  line.bannerMiddle:SetPoint("TOPRIGHT", line.bannerRight, "TOPLEFT")
  line.title = line:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  line.title:SetPoint("CENTER", line, "CENTER", 0, 0)
  line.stripe = line:CreateTexture(nil, "BACKGROUND")
  line.stripe:SetTexture(STAT_BUTTONS)
  line.stripe:SetAllPoints(line)
  line.band = line:CreateTexture(nil, "BACKGROUND")
  line.band:SetAllPoints(line)
  line.band:SetColorTexture(0, 0, 0, 0.35)
  line.toggle = line:CreateTexture(nil, "ARTWORK")
  line.toggle:SetTexture(PLUS_MINUS)
  line.toggle:SetSize(15, 15)
  line.toggle:SetPoint("LEFT", line, "LEFT", 5, 0)
  line.value = line:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  line.value:SetPoint("RIGHT", line, "RIGHT", -8, 0)
  line.value:SetJustifyH("RIGHT")
  line.label = line:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  line.label:SetJustifyH("LEFT")
  line.label:SetWordWrap(false)
  line:SetScript("OnClick", OnRowClick)
  line:SetScript("OnEnter", ShowRowTooltip)
  line:SetScript("OnLeave", HideTooltip)
  return line
end

local function ShowBanner(line, shown)
  line.bannerLeft:SetShown(shown)
  line.bannerMiddle:SetShown(shown)
  line.bannerRight:SetShown(shown)
end

-- Every other row light, like the game's (UI-Achievement-Stat-Buttons stripes).
local function SetStripe(stripe, light)
  if light then
    stripe:SetTexCoord(0, 1, 0.1875, 0.3671875)
    stripe:SetBlendMode("BLEND")
    stripe:SetAlpha(1)
  else
    stripe:SetTexCoord(0, 1, 0.375, 0.5390625)
    stripe:SetBlendMode("ADD")
    stripe:SetAlpha(0.5)
  end
  stripe:Show()
end

local function SetToggle(line, open)
  if open then
    line.toggle:SetTexCoord(0.5, 1, 0, 0.25) -- minus
  else
    line.toggle:SetTexCoord(0, 0.5, 0, 0.25) -- plus
  end
  line.toggle:Show()
end

local function PlaceLabel(line, x, font)
  line.label:ClearAllPoints()
  line.label:SetPoint("LEFT", line, "LEFT", x, 0)
  line.label:SetPoint("RIGHT", line.value, "LEFT", -8, 0)
  line.label:SetFontObject(font or "GameFontHighlightSmall")
end

local function ShowRow(line, row)
  line.row = row
  local label, value = ns.RowText(row)
  line.title:SetText("")
  line.toggle:Hide()
  line.stripe:Hide()
  line.band:Hide()
  ShowBanner(line, row.kind == "header" or row.kind == "month")
  line.value:SetText(value)
  if row.kind == "header" then
    line.title:SetText(label)
    line.label:SetText("")
  elseif row.kind == "month" then
    SetToggle(line, row.open)
    PlaceLabel(line, 26, "GameFontNormal")
    line.label:SetText(label)
  else
    if row.kind == "leg" then
      line.band:Show()
      PlaceLabel(line, 44)
    elseif row.kind == "trip" then
      SetStripe(line.stripe, row.light)
      if #row.item.legs > 0 then
        SetToggle(line, row.open)
      end
      PlaceLabel(line, 26)
    else
      SetStripe(line.stripe, row.light)
      PlaceLabel(line, row.kind == "flight" and 26 or 10)
    end
    line.label:SetText(label)
  end
  line:Show()
end

local function MaxOffset()
  return math.max(0, #rows - visibleRows)
end

-- Draws the rows from `offset`, and keeps the scroll bar in step.
local function RenderList()
  offset = math.max(0, math.min(offset, MaxOffset()))
  for i = 1, visibleRows do
    local row = rows[offset + i]
    if row then
      ShowRow(lines[i], row)
    else
      lines[i].row = nil
      lines[i]:Hide()
    end
  end
  local max = MaxOffset()
  slider.updating = true
  slider:SetMinMaxValues(0, max)
  slider:SetValue(offset)
  slider.updating = false
  slider:SetShown(max > 0)
end

local function ScrollTo(value)
  local new = math.max(0, math.min(math.floor(value + 0.5), MaxOffset()))
  if new ~= offset then
    offset = new
    RenderList()
    if GameTooltip:IsShown() then
      HideTooltip()
    end
  end
end

-- Lays out the list from `top` (below the window's top edge) to the bottom.
local function PlaceList(top)
  listFrame:ClearAllPoints()
  listFrame:SetPoint("TOPLEFT", window, "TOPLEFT", RIGHT_X + 4, -top)
  listFrame:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -INSET - 4, INSET + 4)
  visibleRows = math.floor((HEIGHT - top - INSET - 4) / ROW_HEIGHT)
  for i = 1, visibleRows do
    lines[i] = lines[i] or CreateLine(i)
  end
  for i = visibleRows + 1, #lines do
    lines[i].row = nil
    lines[i]:Hide()
  end
end

local function CreateList()
  listFrame = CreateFrame("Frame", nil, window)
  listFrame:EnableMouseWheel(true)
  listFrame:SetScript("OnMouseWheel", function(_, delta)
    ScrollTo(offset - delta * 3)
  end)

  slider = CreateFrame("Slider", nil, listFrame)
  slider:SetOrientation("VERTICAL")
  slider:SetWidth(SCROLL_WIDTH)
  slider:SetPoint("TOPRIGHT", listFrame, "TOPRIGHT", 0, 0)
  slider:SetPoint("BOTTOMRIGHT", listFrame, "BOTTOMRIGHT", 0, 0)
  local track = slider:CreateTexture(nil, "BACKGROUND")
  track:SetAllPoints(slider)
  track:SetColorTexture(0, 0, 0, 0.4)
  slider:SetThumbTexture("Interface\\Buttons\\UI-ScrollBar-Knob")
  slider:SetValueStep(1)
  slider:SetObeyStepOnDrag(true)
  slider:SetScript("OnValueChanged", function(self, value)
    if not self.updating then
      ScrollTo(value)
    end
  end)

  emptyText = listFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  emptyText:SetPoint("TOP", listFrame, "TOP", 0, -40)
  emptyText:SetWidth(RIGHT_WIDTH - 40)
end

-- History bar: filters, character, search, totals ----------------------------------------

local function OnSearchTextChanged(box)
  local text = string.lower(strtrim(box:GetText() or ""))
  if text ~= view.search then
    view.search = text
    offset = 0
    ns.RefreshWindow()
  end
end

-- Cycles All characters > each character in the log > All characters (right-click: back).
local function OnCharacterClick(_, button)
  local list = ns.HistoryCharacters()
  local pos = 0
  for i, name in ipairs(list) do
    if name == view.character then
      pos = i
    end
  end
  pos = pos + (button == "RightButton" and -1 or 1)
  if pos < 0 then
    pos = #list
  elseif pos > #list then
    pos = 0
  end
  view.character = list[pos]
  offset = 0
  ns.RefreshWindow()
end

local function CreateSearchBox(parent)
  local template = ns.Template("SearchBoxTemplate")
  searchBox = CreateFrame("EditBox", "SmartFlightWindowSearchBox", parent, template)
  searchBox:SetSize(110, 20)
  searchBox:SetAutoFocus(false)
  searchBox:SetMaxLetters(40)
  local function Leave(self)
    self:ClearFocus()
  end
  if template then
    -- Keep the template's own handlers (clear button, hint): add to them.
    searchBox:HookScript("OnTextChanged", OnSearchTextChanged)
    searchBox:HookScript("OnEnterPressed", Leave)
    return
  end
  searchBox:SetFontObject("GameFontHighlightSmall")
  searchBox:SetTextInsets(6, 6, 0, 0)
  local background = searchBox:CreateTexture(nil, "BACKGROUND")
  background:SetAllPoints(searchBox)
  background:SetColorTexture(0, 0, 0, 0.5)
  local hint = searchBox:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  hint:SetPoint("LEFT", searchBox, "LEFT", 6, 0)
  hint:SetText(GREY .. "Search|r")
  local function UpdateHint(self)
    hint:SetShown((self:GetText() or "") == "" and not self:HasFocus())
  end
  searchBox:SetScript("OnTextChanged", function(self)
    UpdateHint(self)
    OnSearchTextChanged(self)
  end)
  searchBox:SetScript("OnEditFocusGained", UpdateHint)
  searchBox:SetScript("OnEditFocusLost", UpdateHint)
  searchBox:SetScript("OnEnterPressed", Leave)
  searchBox:SetScript("OnEscapePressed", Leave)
end

local function CreateHistoryBar()
  historyBar = CreateFrame("Frame", nil, window)
  historyBar:SetPoint("TOPLEFT", window, "TOPLEFT", RIGHT_X + 4, -TOP - 4)
  historyBar:SetSize(RIGHT_WIDTH - 8, TOOLBAR_HEIGHT)
  filterButtons = {}
  local x = 0
  for _, f in ipairs(FILTERS) do
    local b = ns.CreateButton(historyBar, f.width, f.label, function()
      SmartFlightDB.settings.listFilter = f.key
      offset = 0
      ns.RefreshWindow()
    end)
    b:SetPoint("TOPLEFT", historyBar, "TOPLEFT", x, 0)
    b.filterKey, b.label = f.key, f.label
    filterButtons[#filterButtons + 1] = b
    x = x + f.width + 2
  end
  charButton = ns.CreateButton(historyBar, 112, "", OnCharacterClick)
  charButton:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  charButton:SetPoint("TOPLEFT", historyBar, "TOPLEFT", x + 4, 0)
  charButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine("Character")
    GameTooltip:AddLine("Click for the next character, right-click for the previous.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  charButton:SetScript("OnLeave", HideTooltip)
  CreateSearchBox(historyBar)
  searchBox:SetPoint("TOPRIGHT", historyBar, "TOPRIGHT", -4, -1)
  totalsText = historyBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  totalsText:SetPoint("TOPLEFT", historyBar, "TOPLEFT", 4, -28)
  totalsText:SetWidth(RIGHT_WIDTH - 16)
  totalsText:SetJustifyH("LEFT")
  local totalsBand = historyBar:CreateTexture(nil, "BACKGROUND")
  totalsBand:SetColorTexture(0, 0, 0, BAND_ALPHA)
  totalsBand:SetPoint("TOPLEFT", totalsText, "TOPLEFT", -4, 4)
  totalsBand:SetSize(RIGHT_WIDTH - 8, 30)
end

-- Settings ---------------------------------------------------------------------------------

-- A setting's description under its control, on a dark band behind both (text on the bare
-- parchment was hard to read in game).
local function SettingNote(control, text, x)
  local note = settingsPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  note:SetPoint("TOPLEFT", control, "BOTTOMLEFT", x or 0, -4)
  note:SetWidth(RIGHT_WIDTH - 40 - (x or 0))
  note:SetJustifyH("LEFT")
  note:SetText(LIGHT .. text .. "|r")
  local band = settingsPanel:CreateTexture(nil, "BACKGROUND")
  band:SetColorTexture(0, 0, 0, BAND_ALPHA)
  band:SetPoint("TOPLEFT", control, "TOPLEFT", -6, 5)
  band:SetPoint("BOTTOMRIGHT", note, "BOTTOMRIGHT", 6, -6)
  return note
end

local function CreateSettings()
  settingsPanel = CreateFrame("Frame", nil, window)
  settingsPanel:SetPoint("TOPLEFT", window, "TOPLEFT", RIGHT_X + 12, -TOP - 12)
  settingsPanel:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -INSET - 8, INSET + 8)

  modeButton = ns.CreateButton(settingsPanel, 160, "", function()
    local cfg = SmartFlightDB.settings
    cfg.optimizeFor = (cfg.optimizeFor == "fastest") and "cheapest" or "fastest"
    ns.RefreshUI()
  end)
  modeButton:SetPoint("TOPLEFT", settingsPanel, "TOPLEFT", 0, 0)
  local modeNote = SettingNote(modeButton, ns.SETTING_NOTES.optimizeFor)

  autoFlyCheck = ns.CreateCheck(settingsPanel, "Fly On at stops", function(checked)
    SmartFlightDB.settings.autoFly = checked
    ns.RefreshUI()
  end)
  autoFlyCheck:SetPoint("TOPLEFT", modeNote, "BOTTOMLEFT", 0, -16)
  local autoFlyNote = SettingNote(autoFlyCheck, ns.SETTING_NOTES.autoFly, 24)

  drawingsCheck = ns.CreateCheck(settingsPanel, "Draw routes on the flight map", function(checked)
    SmartFlightDB.settings.mapDrawings = checked
    ns.RefreshUI()
  end)
  drawingsCheck:SetPoint("TOPLEFT", autoFlyNote, "BOTTOMLEFT", -24, -16)
  local drawingsNote = SettingNote(drawingsCheck, ns.SETTING_NOTES.mapDrawings, 24)

  minimapCheck = ns.CreateCheck(settingsPanel, "Minimap button", function(checked)
    ns.SetMinimapButtonShown(checked)
    ns.RefreshUI()
  end)
  minimapCheck:SetPoint("TOPLEFT", drawingsNote, "BOTTOMLEFT", -24, -16)
  minimapCheck.note = SettingNote(minimapCheck, ns.SETTING_NOTES.minimap, 24)

  debugCheck = ns.CreateCheck(settingsPanel, "Debug info", function(checked)
    SmartFlightDB.settings.debugMode = checked
    ns.RefreshUI()
  end)
  debugCheck:SetPoint("TOPLEFT", minimapCheck.note, "BOTTOMLEFT", -24, -16)
  SettingNote(debugCheck, ns.SETTING_NOTES.debugMode, 24)
end

-- The window -------------------------------------------------------------------------------

local function SavePosition()
  local point, _, relativePoint, x, y = window:GetPoint()
  SmartFlightDB.settings.window = { point = point, relativePoint = relativePoint, x = x, y = y }
end

-- A texture of the game's Achievements art. coords: { left, right, top, bottom } or nil.
local function Art(parent, layer, file, coords)
  local tex = parent:CreateTexture(nil, layer)
  tex:SetTexture(ART .. file)
  if coords then
    tex:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
  end
  return tex
end

-- The Achievements window's frame: wood border, rock background, metal inner border with
-- joints, carved wood corners, parchment on the left and the Statistics background on the right
-- (as in Countless; positions and coordinates from Blizzard_AchievementUI.xml).
local function DecorateWindow()
  if window.SetBackdrop then
    window:SetBackdrop({ edgeFile = ART .. "WoodBorder", edgeSize = 64, tileEdge = true })
  end
  local background = window:CreateTexture(nil, "BACKGROUND", nil, -1)
  background:SetPoint("TOPLEFT", window, "TOPLEFT", 16, -16)
  background:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -16, 16)
  if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(BACKGROUND_ATLAS) then
    background:SetAtlas(BACKGROUND_ATLAS)
  else
    background:SetColorTexture(0.12, 0.09, 0.06, 1)
  end

  local left = Art(window, "ARTWORK", "MetalBorder-Left", { 0, 1, 0, 0.87 })
  left:SetWidth(16)
  left:SetPoint("TOPLEFT", window, "TOPLEFT", 14, -28)
  left:SetPoint("BOTTOMLEFT", window, "BOTTOMLEFT", 14, 28)
  local right = Art(window, "ARTWORK", "MetalBorder-Left", { 1, 0, 0.87, 0 })
  right:SetWidth(16)
  right:SetPoint("TOPRIGHT", window, "TOPRIGHT", -13, -28)
  right:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -13, 28)
  local top = Art(window, "ARTWORK", "MetalBorder-Top", { 0.87, 0, 0, 1 })
  top:SetHeight(16)
  top:SetPoint("TOPLEFT", window, "TOPLEFT", 28, -12)
  top:SetPoint("TOPRIGHT", window, "TOPRIGHT", -28, -12)
  local bottom = Art(window, "ARTWORK", "MetalBorder-Top", { 0, 0.87, 1, 0 })
  bottom:SetHeight(16)
  bottom:SetPoint("BOTTOMLEFT", window, "BOTTOMLEFT", 28, 13)
  bottom:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -28, 13)

  local corners = {
    -- point, joint x, y, joint coords, wood x, y, wood coords
    { "TOPLEFT", 9, -7, { 1, 0, 1, 0 }, 4, -2, { 0, 1, 0, 1 } },
    { "TOPRIGHT", -8, -7, { 0, 1, 1, 0 }, -4, -2, { 1, 0, 0, 1 } },
    { "BOTTOMLEFT", 9, 8, { 1, 0, 0, 1 }, 4, 3, { 0, 1, 1, 0 } },
    { "BOTTOMRIGHT", -8, 8, { 0, 1, 0, 1 }, -4, 3, { 1, 0, 1, 0 } },
  }
  for _, c in ipairs(corners) do
    local joint = Art(window, "OVERLAY", "MetalBorder-Joint", c[4])
    joint:SetSize(32, 32)
    joint:SetPoint(c[1], window, c[1], c[2], c[3])
    local wood = Art(window, "OVERLAY", "WoodBorder-Corner", c[7])
    wood:SetSize(64, 64)
    wood:SetPoint(c[1], window, c[1], c[5], c[6])
  end

  local parchment = Art(window, "ARTWORK", "Parchment", { 0, 0.5, 0, 1 })
  parchment:SetWidth(LEFT_WIDTH)
  parchment:SetPoint("TOPLEFT", window, "TOPLEFT", INSET, -TOP)
  parchment:SetPoint("BOTTOMLEFT", window, "BOTTOMLEFT", INSET, INSET)
  -- The SmartFlight emblem at full strength under the trip box (logo-emblem.tga: the logo
  -- without its dark square, so the parchment shows around it).
  local logo = window:CreateTexture(nil, "ARTWORK", nil, 1)
  logo:SetTexture("Interface\\AddOns\\SmartFlight\\logo-emblem")
  logo:SetSize(140, 140)
  logo:SetPoint("BOTTOM", parchment, "BOTTOM", 0, 14)

  local stats = Art(window, "ARTWORK", "StatsBackground")
  stats:SetPoint("TOPLEFT", window, "TOPLEFT", RIGHT_X, -TOP)
  stats:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -INSET, INSET)
end

-- A tab, as the game's bronze-framed category button.
local function CreateTabButton(i, tab)
  local button = CreateFrame("Button", nil, window)
  button:SetSize(LEFT_WIDTH - 16, ROW_HEIGHT + 2)
  button:SetPoint("TOPLEFT", window, "TOPLEFT", INSET + 8, -TOP - 8 - (i - 1) * (ROW_HEIGHT + 6))
  local background = Art(button, "BACKGROUND", "Category-Background", { 0, 0.6640625, 0, 1 })
  background:SetHeight(32)
  background:SetPoint("TOPLEFT", button, "TOPLEFT")
  background:SetPoint("TOPRIGHT", button, "TOPRIGHT")
  button.selected = Art(button, "ARTWORK", "Category-Highlight", { 0, 0.6640625, 0, 1 })
  button.selected:SetBlendMode("ADD")
  button.selected:SetPoint("TOPLEFT", button, "TOPLEFT")
  button.selected:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, -7)
  local highlight = Art(button, "HIGHLIGHT", "Category-Highlight", { 0, 0.6640625, 0, 1 })
  highlight:SetBlendMode("ADD")
  highlight:SetPoint("TOPLEFT", button, "TOPLEFT")
  highlight:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, -7)
  local text = button:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  text:SetPoint("LEFT", button, "LEFT", 14, 1)
  text:SetText(tab.label)
  button.tabKey = tab.key
  button:SetScript("OnClick", function()
    SmartFlightDB.settings.windowTab = tab.key
    offset = 0
    ns.RefreshWindow()
  end)
  return button
end

local function CreateWindow()
  window = CreateFrame("Frame", "SmartFlightWindow", UIParent, ns.Template("BackdropTemplate"))
  window:SetSize(WIDTH, HEIGHT)
  window:SetFrameStrata("DIALOG")
  window:SetToplevel(true)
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
  DecorateWindow()

  local banner = Art(window, "ARTWORK", "RecentHeader", { 0, 1, 0, 0.71875 })
  banner:SetDrawLayer("ARTWORK", 2)
  banner:SetSize(220, 24)
  banner:SetPoint("TOP", window, "TOP", 0, -34)
  local title = window:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("CENTER", banner, "CENTER", 0, 0)
  title:SetText("SmartFlight")

  local closeTemplate = ns.Template("UIPanelCloseButton")
  local close
  if closeTemplate then
    close = CreateFrame("Button", nil, window, closeTemplate)
    close:SetScript("OnClick", function()
      window:Hide()
    end)
  else
    close = ns.CreateButton(window, 24, "X", function()
      window:Hide()
    end)
  end
  close:SetPoint("TOPRIGHT", window, "TOPRIGHT", -6, -6)

  tabButtons = {}
  for i, tab in ipairs(TABS) do
    tabButtons[i] = CreateTabButton(i, tab)
  end

  -- The flight or trip under way, under the tabs.
  local tripTop = TOP + 8 + #TABS * (ROW_HEIGHT + 6) + 14
  local tripTitle = window:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  tripTitle:SetPoint("TOPLEFT", window, "TOPLEFT", INSET + 12, -tripTop)
  tripTitle:SetText("Trip")
  local tripBand = window:CreateTexture(nil, "ARTWORK", nil, 2)
  tripBand:SetColorTexture(0, 0, 0, BAND_ALPHA)
  tripBand:SetPoint("TOPLEFT", window, "TOPLEFT", INSET + 6, -tripTop + 6)
  tripBand:SetSize(LEFT_WIDTH - 12, 108)
  tripText = window:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  tripText:SetPoint("TOPLEFT", tripTitle, "BOTTOMLEFT", 0, -6)
  tripText:SetWidth(LEFT_WIDTH - 24)
  tripText:SetJustifyH("LEFT")
  dropButton = ns.CreateButton(window, 120, "Not continuing", function()
    ns.StopWaitingPurchase()
    ns.DropJourney()
    ns.RefreshUI()
  end)
  dropButton:SetPoint("TOPLEFT", tripText, "BOTTOMLEFT", 0, -8)

  CreateHistoryBar()
  CreateList()
  CreateSettings()

  window:SetScript("OnShow", function()
    ns.RefreshWindow()
  end)
end

local function RefreshHistoryBar(filter)
  for _, b in ipairs(filterButtons) do
    if b.filterKey == filter then
      b:SetText(WHITE .. b.label .. "|r")
      b:LockHighlight()
    else
      b:SetText(b.label)
      b:UnlockHighlight()
    end
  end
  charButton:SetText(view.character and ns.ShortName(view.character) or "All characters")
  totalsText:SetText(ns.TotalsText(SmartFlightDB.stats, filter))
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
  dropButton:SetShown(pending and true or false)

  local tab = cfg.windowTab
  for _, b in ipairs(tabButtons) do
    b.selected:SetShown(b.tabKey == tab)
  end
  historyBar:SetShown(tab == "history")
  listFrame:SetShown(tab ~= "settings")
  settingsPanel:SetShown(tab == "settings")

  local empty = ""
  if tab == "history" then
    local filter = cfg.listFilter or "all"
    RefreshHistoryBar(filter)
    PlaceList(TOP + 4 + TOOLBAR_HEIGHT)
    rows = ns.HistoryRows({ filter = filter, character = view.character, search = view.search,
      months = view.months, trips = view.trips })
    if #rows == 0 then
      if view.search ~= "" or view.character then
        empty = "Nothing matches."
      else
        empty = ({
          all = "No flights yet. Every flight you take is listed here.",
          split = "No split-ticket trips yet. Hover a destination on the flight map to see suggestions.",
          direct = "No direct flights yet.",
        })[filter]
      end
    end
  elseif tab == "overview" then
    PlaceList(TOP + 4)
    rows = ns.OverviewRows(SmartFlightDB.stats, ns.HistorySummary(time()))
  else
    rows = {}
  end
  if tab ~= "settings" then
    RenderList()
  end
  emptyText:SetText(empty ~= "" and (DARK .. empty .. "|r") or "")

  modeButton:SetText(cfg.optimizeFor == "fastest" and "Suggest: Fastest" or "Suggest: Cheapest")
  debugCheck:SetChecked(cfg.debugMode and true or false)
  autoFlyCheck:SetChecked(cfg.autoFly and true or false)
  drawingsCheck:SetChecked(cfg.mapDrawings and true or false)
  -- Only when LibDBIcon is loaded (it comes with the packaged release).
  local hasMinimap = ns.HasMinimapButton and ns.HasMinimapButton()
  minimapCheck:SetShown(hasMinimap and true or false)
  minimapCheck.note:SetShown(hasMinimap and true or false)
  if hasMinimap then
    minimapCheck:SetChecked(not cfg.minimap.hide)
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
