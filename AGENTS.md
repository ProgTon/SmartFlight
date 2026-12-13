# SmartFlight — agent notes

Follow the shared rules in `../wow-addon-kit/AGENTS.md` (clone
https://github.com/ProgTon/wow-addon-kit next to this repo if it's missing).

- **Target client:** WoW Forever (`## Interface: 16001`, Lua 5.1). Read
  `../wow-addon-kit/flavors/forever/README.md` before using any WoW API.
- **Architecture:** `docs/addon-architecture.md` — read it first, and update it in the same
  change when behavior, files, SavedVariables or hooks change. Its "Known issues" list is the
  backlog of sensitive areas.
- **Releases:** `docs/release-workflow.md`. A pushed tag publishes to CurseForge.

## Current focus

Finish the original feature: on hover, show the cheaper split-ticket route, money saved and
time lost.

Decided:
- **Flights only.** Boats, zeppelins, the Deeprun Tram and walking connections are to be
  removed (data, settings, toggles, `/sf` commands, panel checkboxes). Don't fix or extend them.
- **Fastest mode stays.**

Don't extend the other secondary features (stats, trip reminders, side panel) unless asked.

Before changing addon code, check whether the owner has unpushed local work (e.g. an updated
`Database.lua` with measured flight times) and build on it rather than replacing it.

## Checks

```sh
../wow-addon-kit/scripts/check.sh      # syntax, luacheck, LuaLS, plugin validator, tests
lua5.1 tests/test_router.lua           # route-search tests only
../wow-addon-kit/scripts/deploy.sh     # copy to the game for in-game testing
```

`Router.lua` is pure logic: change it with tests. `Core.lua` needs in-game testing.
