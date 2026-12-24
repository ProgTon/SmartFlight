-- Minimap button and display-addon support (Titan Panel, ChocolateBar, ...) through
-- LibDataBroker-1.1 and LibDBIcon-1.0. The libraries are fetched by the CurseForge packager
-- (.pkgmeta externals); without them (e.g. a plain copy of the repo) this file does nothing.
local _, ns = ...

local NAME = "SmartFlight"

local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
local DBIcon = LibStub and LibStub("LibDBIcon-1.0", true)
local dataObject

local function SwitchMode()
  local cfg = SmartFlightDB.settings
  cfg.optimizeFor = (cfg.optimizeFor == "fastest") and "cheapest" or "fastest"
  ns.RefreshUI()
end

local function CreateDataObject()
  return LDB:NewDataObject(NAME, {
    type = "data source",
    label = NAME,
    text = NAME,
    icon = "Interface\\AddOns\\SmartFlight\\logo",
    OnClick = function(_, button)
      if button == "RightButton" then
        SwitchMode()
      else
        ns.ToggleWindow()
      end
    end,
    OnTooltipShow = function(tooltip)
      local cfg, stats = SmartFlightDB.settings, SmartFlightDB.stats
      tooltip:AddLine("|cff00ff00SmartFlight|r")
      tooltip:AddLine("Saved: |cffffffff" .. ns.FormatMoney(stats.totalCopperSaved or 0) .. "|r" ..
                          ns.SavedPercent(stats) .. " on " ..
                          (stats.tripsCount or 0) .. " split-ticket trips")
      tooltip:AddLine("Mode: |cffffffff" .. (cfg.optimizeFor == "fastest" and "Fastest" or "Cheapest") .. "|r")
      local journey = ns.PendingJourney(time())
      if journey then
        tooltip:AddLine("Next ticket at " .. journey.at .. ": |cff00ff00" .. tostring(ns.NextStop(journey)) .. "|r")
      end
      tooltip:AddLine("Left-click: open window. Right-click: switch mode.", 0.7, 0.7, 0.7)
    end,
  })
end

-- Called once SavedVariables are loaded.
function ns.InitBroker()
  if not LDB or dataObject then
    return
  end
  dataObject = CreateDataObject()
  if DBIcon then
    DBIcon:Register(NAME, dataObject, SmartFlightDB.settings.minimap)
  end
  ns.RefreshBroker()
end

-- Text shown by display addons such as Titan Panel.
function ns.RefreshBroker()
  if dataObject then
    local stats = SmartFlightDB.stats
    dataObject.text = "Saved " .. ns.FormatMoney(stats.totalCopperSaved or 0) .. ns.SavedPercent(stats, true)
  end
end

function ns.HasMinimapButton()
  return DBIcon ~= nil and dataObject ~= nil
end

function ns.SetMinimapButtonShown(shown)
  local db = SmartFlightDB.settings.minimap
  db.hide = not shown
  if not ns.HasMinimapButton() then
    return
  end
  if shown then
    DBIcon:Show(NAME)
  else
    DBIcon:Hide(NAME)
  end
end
