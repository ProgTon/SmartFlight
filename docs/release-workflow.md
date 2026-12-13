# SmartFlight release workflow

Publishing is automatic and **triggered only by pushing a git tag**. Everything that leads to
a pushed tag needs the owner's explicit approval (see `../wow-addon-kit/AGENTS.md`).

## How publishing works

- A webhook connects this GitHub repo to the SmartFlight CurseForge project.
- Pushing a tag makes CurseForge build a ZIP from that commit. Pushes without a tag don't build.
- `.pkgmeta` packages the files as `SmartFlight/` and leaves out development files (docs, tests,
  agent and tool config, dotfiles).
- A plain version tag (`v0.8.0`) is expected to become a **release** file. Tags containing
  `alpha` or `beta` are expected to become alpha/beta files (not used so far; verify the file
  type on CurseForge after first use).

## Versioning

- Tags: `vMAJOR.MINOR.PATCH`, e.g. `v0.7.0` (the only existing tag).
- `## Version:` in `SmartFlight.toc` is updated by hand to match (without the `v`).
- Before 1.0: minor for new features or behavior changes, patch for fixes only.

## Release steps

An agent may prepare steps 1–3 and suggest the version; the owner does 4–6.

1. Move `## [Unreleased]` entries in `CHANGELOG.md` to `## [x.y.z] - YYYY-MM-DD`.
2. Set `## Version: x.y.z` in `SmartFlight.toc`.
3. Run `../wow-addon-kit/scripts/check.sh`; test the deployed build in game.
4. Commit: `chore: release vx.y.z`, merge to `main`.
5. Tag and push: `git tag vx.y.z && git push origin vx.y.z`. **This publishes.**
6. On CurseForge: check the new file (type, game version), download it, and confirm the ZIP
   holds one `SmartFlight/` folder with only `SmartFlight.toc`, `*.lua`, `logo.tga`,
   `CHANGELOG.md`, `LICENSE`.

## History notes

- Versions 0.1.0–0.6.0 appear in `CHANGELOG.md` but have no tags.
- `.pkgmeta` was added after v0.7.0; the first tag after that is the first ZIP to check.
