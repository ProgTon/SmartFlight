-- Based on ../wow-addon-kit/config/luacheckrc.template
std = "lua51"
max_line_length = 120
codes = true

ignore = {
  "112", -- mutating an undefined global (e.g. SlashCmdList["X"] = ...)
  "113", -- accessing an undefined global (left to LuaLS + ForeverAPI)
  "212/self", -- unused self argument
}

-- Globals SmartFlight defines on purpose.
globals = {
  "SmartFlightDB",
  "SmartFlightCharDB",
  "SmartFlight_DefaultData",
  "SmartFlight_InitDB",
  "SmartFlight_ApplyDefaultWaitTimes",
  "SmartFlight_FindOptimalPath",
  "SLASH_SMARTFLIGHT1",
  "SLASH_SMARTFLIGHT2",
  -- Known issue: replaced Blizzard globals; remove when switched to hooksecurefunc.
  "TaxiNodeOnButtonEnter",
  "TakeTaxiNode",
}

files["tests/"] = {
  globals = { "SmartFlightDB" },
}
