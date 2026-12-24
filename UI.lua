-- Shared UI helpers: formatting and frame building. Loaded before Core.lua and Window.lua.
local _, ns = ...

function ns.FormatMoney(copper)
  copper = math.floor(copper + 0.5)
  local sign = ""
  if copper < 0 then
    sign, copper = "-", -copper
  end
  local gold = math.floor(copper / 10000)
  local silver = math.floor((copper % 10000) / 100)
  local str = sign
  if gold > 0 then
    str = str .. gold .. "g "
  end
  if silver > 0 or gold > 0 then
    str = str .. silver .. "s "
  end
  return str .. (copper % 100) .. "c"
end

-- "12%": part as a share of whole, nil when there is nothing to compare with. The sign is left
-- to the text around it.
function ns.Percent(part, whole)
  if not part or not whole or whole <= 0 then
    return nil
  end
  local p = math.abs(part) * 100 / whole
  if p > 0 and p < 0.5 then
    return "<1%"
  end
  return math.floor(p + 0.5) .. "%"
end

-- "45s", "14m 5s", or "20h 34m" from an hour up (all-time totals).
function ns.FormatTime(sec)
  if not sec or sec <= 0 then
    return "unknown"
  end
  sec = math.floor(sec + 0.5)
  if sec >= 3600 then
    return math.floor(sec / 3600) .. "h " .. math.floor(sec % 3600 / 60) .. "m"
  end
  local m, s = math.floor(sec / 60), sec % 60
  if m > 0 then
    return m .. "m " .. s .. "s"
  end
  return s .. "s"
end

-- Time won or lost on split trips, all told: "14m 5s won" or "2m lost".
function ns.NetTimeText(stats)
  local net = (stats.totalTimeSaved or 0) - (stats.totalExtraTime or 0)
  local amount = math.abs(net)
  return (amount >= 0.5 and ns.FormatTime(amount) or "0s") .. (net >= 0 and " won" or " lost")
end

-- XML templates aren't in the ForeverAPI reference, so only use one the client says it has.
function ns.Template(name)
  if DoesTemplateExist and DoesTemplateExist(name) then
    return name
  end
  return nil
end

-- Tooltip-style background, if the frame supports backdrops.
function ns.ApplyBackdrop(frame)
  if not frame.SetBackdrop then
    return
  end
  frame:SetBackdrop({
    bgFile = "Interface/Tooltips/UI-Tooltip-Background",
    edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
    tile = true,
    tileSize = 16,
    edgeSize = 14,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  frame:SetBackdropColor(0.05, 0.05, 0.08, 0.92)
  frame:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
end

function ns.CreateBackdropFrame(name, parent)
  local frame = CreateFrame("Frame", name, parent, ns.Template("BackdropTemplate"))
  ns.ApplyBackdrop(frame)
  return frame
end

function ns.CreateButton(parent, width, text, onClick)
  local b = CreateFrame("Button", nil, parent, ns.Template("UIPanelButtonTemplate"))
  b:SetWidth(width)
  b:SetHeight(22)
  if not b:GetFontString() then
    -- No template: make a plain text button.
    b:SetNormalFontObject("GameFontNormalSmall")
    b:SetHighlightFontObject("GameFontHighlightSmall")
  end
  b:SetText(text)
  b:SetScript("OnClick", onClick)
  return b
end

-- A checkbox with a label. Without the template it falls back to a button showing [x] / [ ].
function ns.CreateCheck(parent, label, onClick)
  local template = ns.Template("UICheckButtonTemplate")
  local cb
  if template then
    cb = CreateFrame("CheckButton", nil, parent, template)
    cb:SetWidth(20)
    cb:SetHeight(20)
    local text = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("LEFT", cb, "RIGHT", 4, 0)
    text:SetText(label)
    -- The label is part of the button, so hovering or clicking it works like the box.
    local width = text.GetStringWidth and text:GetStringWidth()
    if cb.SetHitRectInsets and width then
      cb:SetHitRectInsets(0, -(width + 4), 0, 0)
    end
    cb:SetScript("OnClick", function(self)
      onClick(self:GetChecked() and true or false)
    end)
  else
    cb = CreateFrame("Button", nil, parent)
    cb:SetWidth(150)
    cb:SetHeight(20)
    cb:SetNormalFontObject("GameFontHighlightSmall")
    local checked = false
    cb.SetChecked = function(self, v)
      checked = v and true or false
      self:SetText((checked and "[x] " or "[  ] ") .. label)
    end
    cb:SetScript("OnClick", function(self)
      self:SetChecked(not checked)
      onClick(checked)
    end)
    cb:SetChecked(false)
  end
  return cb
end

-- What each setting does: shown under it in the window's Settings tab, and as the tooltip of
-- the same setting in the panel beside the flight map.
ns.SETTING_NOTES = {
  autoFly = "On a split-ticket trip started with Go or Shift-click, buy the next ticket as soon " ..
      "as you talk to the flight master at a stop. To talk without flying on, hold Shift while you talk.",
  mapDrawings = "The selected split route as a line with rings on its stops (cheapest green, fastest blue), " ..
      "and the rest of a trip under way. " ..
      "Off: only the tooltips and the panel beside the map.",
  minimap = "Open the SmartFlight window from the minimap.",
  debugMode = "Extra details in chat and in the flight map tooltips, for finding problems.",
}

-- Shows a setting's description as `frame`'s tooltip (title: the setting's name).
function ns.AddSettingTooltip(frame, title, key)
  frame:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(title)
    GameTooltip:AddLine(ns.SETTING_NOTES[key], 1, 1, 1, true)
    GameTooltip:Show()
  end)
  frame:HookScript("OnLeave", function()
    GameTooltip:Hide()
  end)
end
