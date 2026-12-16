# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.2.3](https://github.com/dungle-scrubs/aerospace-invader/compare/v0.2.2...v0.2.3) (2026-12-16)


### Maintenance

* track project grants for new checkouts ([#26](https://github.com/dungle-scrubs/aerospace-invader/issues/26)) ([16cd48c](https://github.com/dungle-scrubs/aerospace-invader/commit/16cd48c0e0654f3b558d7b5e22bccc9cc5c6d422))

## [0.2.2](https://github.com/dungle-scrubs/aerospace-invader/compare/v0.2.1...v0.2.2) (2026-12-12)


### Added

* **core:** add deep modules for architecture review (candidates 01-05) ([715a1f2](https://github.com/dungle-scrubs/aerospace-invader/commit/715a1f2338455d1c8ea0d560b1e82c19dbe1dd7c))
* **formula:** add arm64_sonoma bottle ([4458759](https://github.com/dungle-scrubs/aerospace-invader/commit/445875913d9dd01e42867d2a801aa09a15dac5c5))


### Fixed

* **ci:** approve the release pull request's own runs ([#23](https://github.com/dungle-scrubs/aerospace-invader/issues/23)) ([12c66e8](https://github.com/dungle-scrubs/aerospace-invader/commit/12c66e8d4c5dce2a0464981ae6399711f5f43e02))
* **hotkey:** add debouncing and signal handlers ([c793cc1](https://github.com/dungle-scrubs/aerospace-invader/commit/c793cc1edf031329ed625c17e172856b2ca08580))
* **managers:** add thread safety, error logging, protocol conformance ([6e192f1](https://github.com/dungle-scrubs/aerospace-invader/commit/6e192f11102905708811058676388dc730ac9a69))
* preserve workspace order and keep navigation and overlays in sync ([#25](https://github.com/dungle-scrubs/aerospace-invader/issues/25)) ([244bf06](https://github.com/dungle-scrubs/aerospace-invader/commit/244bf06ae2ea8fa834198379d54e2ec25fb72109))
* resolve concurrency, lifecycle, and safety findings from codebase audit ([feddb90](https://github.com/dungle-scrubs/aerospace-invader/commit/feddb905258a1ea386fb3c972f6a09ce13dc7fb0))
* **ui:** remove IUOs, add deinit cleanup, fix force unwraps ([b9754dc](https://github.com/dungle-scrubs/aerospace-invader/commit/b9754dc3822def8ac5ebcb8356cd0fd01bf97e38))


### Changed

* **api:** dedup Process setup and output decoding ([d0c34be](https://github.com/dungle-scrubs/aerospace-invader/commit/d0c34be87b7912633632bdf4d046f895828f5d29))
* **cli:** replace stringly-typed mode with an AppMode enum ([c2c4b56](https://github.com/dungle-scrubs/aerospace-invader/commit/c2c4b562f80df8e458e091700af9069bea02d763))
* **config:** extract ConfigStore and unify modifiers into a Modifier enum ([5c77334](https://github.com/dungle-scrubs/aerospace-invader/commit/5c77334eefd760ac654d2649e180240dbcd82378))
* **core:** deepen 01+02 — navigator resolve seam + window presentation modules ([f0b6706](https://github.com/dungle-scrubs/aerospace-invader/commit/f0b6706ae647e27d8882db5b9fcaaeea6cb36e0d))
* **core:** deepen 01+02 — navigator resolve seam + window presentation modules ([0015464](https://github.com/dungle-scrubs/aerospace-invader/commit/0015464c68281dc8dc460b2e1a51985634695436))
* **core:** deepen architecture — five candidates (display, session, persistence, cli, overlay) ([08d939e](https://github.com/dungle-scrubs/aerospace-invader/commit/08d939e55da2b465b7b2daddf5bee25da7b28a33))
* **core:** extract DI protocols for testability ([74e54f0](https://github.com/dungle-scrubs/aerospace-invader/commit/74e54f04662b4bda25e68e0b507e32e759684750))
* **core:** wire consumers to deep modules, close five leaks ([7338df2](https://github.com/dungle-scrubs/aerospace-invader/commit/7338df2d8cde9e947640aa03f25007b8bf09060c))
* **hotkey:** table-drive registration with a HotkeyAction enum ([134e90b](https://github.com/dungle-scrubs/aerospace-invader/commit/134e90b03cb3ed3170ba9c42eba05ec18a0546a5))
* migrate to instance-based API with dependency injection ([2106205](https://github.com/dungle-scrubs/aerospace-invader/commit/2106205c4452ae555880c993c665bea0e11b1b6e))
* **order:** collapse merge+save into a single reconcile call ([79383cc](https://github.com/dungle-scrubs/aerospace-invader/commit/79383cc2fe3a231a323139b59850d3adc047d99e))


### Documentation

* document lefthook and trufflehog setup ([#15](https://github.com/dungle-scrubs/aerospace-invader/issues/15)) ([2578d6e](https://github.com/dungle-scrubs/aerospace-invader/commit/2578d6e315b4fb1a20f456a60f8f5f4878ad6f03))
* explain workspace navigation and fix release install ([#20](https://github.com/dungle-scrubs/aerospace-invader/issues/20)) ([a9dca68](https://github.com/dungle-scrubs/aerospace-invader/commit/a9dca687baa19d67d9372f83ff6060ae39a3b0e7))
* GitHub-only install and correct test toolchain requirement ([f0fa3b3](https://github.com/dungle-scrubs/aerospace-invader/commit/f0fa3b311335962184b0cc39e77962f34a6590c6))


### Maintenance

* add bottle/ to .gitignore ([a386e1c](https://github.com/dungle-scrubs/aerospace-invader/commit/a386e1cad4694d0e84b739610613ea5fa2488fdb))
* add mocks and 48 new tests for full audit coverage ([b51ab0a](https://github.com/dungle-scrubs/aerospace-invader/commit/b51ab0af5a88a363ec4ca4dbac71698dcbb4efd7))
* add release-please for automated versioning ([79c0e43](https://github.com/dungle-scrubs/aerospace-invader/commit/79c0e433abfb5dd953051a513b093f53d15fddac))
* harden public release readiness ([#14](https://github.com/dungle-scrubs/aerospace-invader/issues/14)) ([2944fb5](https://github.com/dungle-scrubs/aerospace-invader/commit/2944fb57790c62b43bc75dd7f01744ad31715392))
* pin hosted macOS CI and enforce visibility policy ([#21](https://github.com/dungle-scrubs/aerospace-invader/issues/21)) ([32ae097](https://github.com/dungle-scrubs/aerospace-invader/commit/32ae097d7a98e2cc180c9e4ace003b60f372e3c1))
* prepare public release ([#7](https://github.com/dungle-scrubs/aerospace-invader/issues/7)) ([750fe04](https://github.com/dungle-scrubs/aerospace-invader/commit/750fe040ea5e2063e0ac3d29d3013ca9aaa727f3))
* run the runner-policy guard on release pull requests ([#22](https://github.com/dungle-scrubs/aerospace-invader/issues/22)) ([3d25bd2](https://github.com/dungle-scrubs/aerospace-invader/commit/3d25bd2f0a0db7c8e3589b189508e186714ac611))

## [Unreleased]

## [0.2.1] - 2026-01-18

### Added

- Which-key window auto-closes when AeroSpace mode changes (no more `pkill` needed in config)

## [0.1.5] - 2026-01-16

### Fixed

- `⌥P` toggle now tracks manual workspace switches (via AeroSpace keybinds) correctly

## [0.1.4] - 2026-01-16

### Changed

- `⌥P` now handles workspace toggle internally instead of relying on AeroSpace's `workspace-back-and-forth`
- All navigation hotkeys (`⌥O`, `⌥I`, `⌥P`) now have identical cache-first performance

### Fixed

- `⌥P` shows tab bar instantly (previously waited for API call)

## [0.1.3] - 2026-01-16

### Fixed

- Reverted cache-first for refresh (caused stale data display)

## [0.1.2] - 2026-01-16

### Fixed

- WhichKey window now uses CGEventTap to detect Escape key, fixing the double-press issue

## [0.1.1] - 2026-01-16

### Fixed

- WhichKey window now closes on first Escape press
- Workspace bar no longer steals focus from apps

## [0.1.0] - 2026-01-16

### Added

- Initial release
- Workspace cycling with `⌥O` (back) and `⌥I` (forward)
- Show workspace bar with `⌥P`
- Expandable OSD with `⌥.`
- Drag-to-reorder workspaces in expanded view
- Persistent workspace ordering
- Which-key display for AeroSpace modes
- Auto-enable AeroSpace if not running
- Configurable hotkeys via `~/.config/aerospace-invader/config.json`
- Homebrew formula with service support
