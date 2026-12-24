# SmartFlight release workflow

Publishing is automatic and **triggered only by pushing a git tag**. Everything that leads to
a pushed tag needs the owner's explicit approval (see `../wow-addon-kit/AGENTS.md`).

## How publishing works

- A webhook connects this GitHub repo to the SmartFlight CurseForge project.
- Pushing a tag makes CurseForge build a ZIP from that commit. Pushes without a tag don't build.
- `.pkgmeta` packages the files as `SmartFlight/` and leaves out development files (docs, tests,
  agent and tool config, dotfiles).
- The CurseForge changelog for each file is `RELEASE_NOTES.md` (`manual-changelog` in `.pkgmeta`):
  the notes for that version only. `CHANGELOG.md` keeps the full history.
- A plain version tag (`v0.8.0`) is expected to become a **release** file. Tags containing
  `alpha` or `beta` become alpha/beta files (beta confirmed with Countless `v1.0.0-beta.1`, 2026-12-24).

## Versioning

- Tags: `vMAJOR.MINOR.PATCH`, e.g. `v0.8.0`.
- `## Version:` in `SmartFlight.toc` is updated by hand to match (without the `v`).
- Before 1.0: minor for new features or behavior changes, patch for fixes only.

## Release steps

An agent may prepare steps 1–5 and suggest the version; the owner does 6–8.

1. Move `## [Unreleased]` entries in `CHANGELOG.md` to `## [x.y.z] - YYYY-MM-DD`.
2. Replace the contents of `RELEASE_NOTES.md` with that version's section, under the heading
   `# SmartFlight x.y.z`. If this is skipped, CurseForge shows the previous version's notes.
3. Set `## Version: x.y.z` in `SmartFlight.toc`.
4. Update the status in `docs/roadmap.md` ("x.y.z released YYYY-MM-DD") and the kit's
   `PLAN.md` phase row (kit PR), so nothing still says "not released".
5. Run `../wow-addon-kit/scripts/check.sh`; test the deployed build in game.
6. Commit: `chore: release vx.y.z`, merge to `main`.
7. Tag and push: `git tag vx.y.z && git push origin vx.y.z`. **This publishes.**
   Without a computer: create the release on GitHub (Releases > Draft a new release) with the new
   tag on `main` and an empty description. That creates the tag, and the GitHub Action fills in the
   notes.
8. On CurseForge: check the new file (type, game version, changelog), download it, and confirm
   the ZIP holds one `SmartFlight/` folder with only `SmartFlight.toc`, `*.lua`, `logo.tga`, `logo-emblem.tga`,
   `CHANGELOG.md`, `RELEASE_NOTES.md`, `LICENSE`, `THIRD-PARTY-NOTICES.md` and `libs/` (the four
   libraries from `.pkgmeta` externals).

## History notes

- Versions 0.1.0–0.6.0 appear in `CHANGELOG.md` but have no tags.
- `.pkgmeta` was added after v0.7.0, so v0.8.0 is the first version packaged with it.
