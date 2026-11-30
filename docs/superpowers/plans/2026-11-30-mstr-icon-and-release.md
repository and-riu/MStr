# MStr Icon and First Release Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Rename the app to MStr, give it its icon, and publish v0.1.0 (arm64, ad hoc, DMG) on GitHub as `and-riu/MStr`.

**Architecture:** SwiftPM executable packaged by `build.sh`; the icon is generated once by a Python script into `Resources/AppIcon.icns`; a `--release` mode of `build.sh` makes the DMG; a small `Migration.swift` moves the old data folder and settings on first launch.

**Tech Stack:** Swift 6 toolchain (Swift 5 mode), SwiftPM, Pillow (venv `~/.venvs/galera-planos`), `iconutil`, `hdiutil`, `codesign`, `gh`.

**Spec:** `docs/superpowers/specs/2026-11-30-icon-and-release-design.md`

## Global Constraints
- Name `MStr`; bundle id `io.github.and-riu.MStr`; version `0.1.0` (build 1); data folder `~/Library/Application Support/MStr`.
- Release: arm64 only, ad hoc signature (`codesign --sign -`), file `MStr-0.1.0.dmg`.
- Local build (`./build.sh`, `--install`) keeps the Apple Development signature.
- No personal email anywhere in the published repo or binary: commits use the GitHub noreply address.
- Repo creation, push and release only after Andrés's explicit "yes".

## Review Focus
- First launch with old data present: runs.json from `Maple EXP` must appear in MStr's log, nothing lost (Task 1 test).
- First launch with both folders present: never overwrite MStr's data (Task 1 test).
- Release DMG opened on a Mac: app is arm64, ad hoc, contains the icon (Task 3 verification).
- History rewrite: no commit keeps the iCloud address (Task 4 verification).
- `/Applications/Maple EXP.app` removed on `--install` so two copies don't fight for the hotkeys (Task 1 verification).

---

### Task 1: Rename to MStr + migrate old data

**Files:** Modify `Package.swift` (product/target `MStr`, path `Sources/MStr`), move `Sources/MapleEXP` → `Sources/MStr`, `Info.plist`, `build.sh`, `Sources/MStr/RunLog.swift` (folder name), `README.md`; Create `Sources/MStr/Migration.swift`.

**Interfaces:** Produces `enum Migration { static func run(fileManager: FileManager = .default, appSupport: URL, oldDefaults: UserDefaults?, newDefaults: UserDefaults) }` called first thing in `applicationDidFinishLaunching`; `RunLog` folder `"MStr"`.

- [ ] Self-test `migration moves the old folder when MStr's is missing` (temp dir with `Maple EXP/runs.json` → after run, `MStr/runs.json` exists, old gone) and `migration never overwrites MStr's data` (both exist → both unchanged); old defaults keys `showDetails`, `keepAcrossMaps`, `menuBarMode`, `NSWindow Frame MapleEXPPanel` copied only when absent in new.
- [ ] Run `./build.sh` → FAIL (Migration undefined).
- [ ] Implement; old defaults domain `local.maple-exp.overlay`.
- [ ] `./build.sh --install` → "All good.", `/Applications/MStr.app` present, `/Applications/Maple EXP.app` gone.
- [ ] Commit.

### Task 2: Icon

**Files:** Create `tools/make_icon.py`, `Resources/AppIcon.icns`, `Resources/icon_source.png` (copy of MST.png); Modify `Info.plist` (`CFBundleIconFile` = `AppIcon`).

- [ ] `make_icon.py <src> <out.icns>`: sample block centres (10 px) → 32×32 sprite; for each iconset size draw a dark grey (#2b2b2e → #1c1c1e) rounded square at the macOS grid (824/1024 body, radius 185/1024), sprite scaled with nearest neighbour to an integer multiple filling ~70 % of the body, centred; `iconutil -c icns`.
- [ ] Verify: `iconutil` exits 0; `sips -g pixelWidth Resources/AppIcon.icns` → 1024; look at the 1024 PNG.
- [ ] `./build.sh --install`; Finder/Dock show the icon.
- [ ] Commit.

### Task 3: Release build, license, README

**Files:** Modify `build.sh` (`--release`), `README.md`; Create `LICENSE`.

- [ ] `./build.sh --release`: `swift build -c release --arch arm64`, self-test, ad hoc sign, `hdiutil create` from a folder holding `MStr.app` + `Applications` symlink → `dist/MStr-0.1.0.dmg`; `dist/` in `.gitignore`.
- [ ] Verify: `codesign -dv` shows `Signature=adhoc`; `lipo -archs` → `arm64`; `strings` of the binary has no `icloud`.
- [ ] LICENSE: MIT, `Copyright (c) 2026 and-riu`, plus the original's notice (`Resources/LICENSE-Maple-Classic-Exp-Overlay.txt`) referenced.
- [ ] README: name MStr, install from the DMG, first open (System Settings → Privacy & Security → Open Anyway), Screen Recording permission, build from source.
- [ ] Commit.

### Task 4: Noreply history + publish (after "yes")

- [ ] `git config user.email <id>+and-riu@users.noreply.github.com` (id from `gh api user --jq .id`), `user.name and-riu`; rewrite all commits' author and committer (`git rebase --root --exec 'git commit --amend --no-edit --reset-author'`).
- [ ] Verify: `git log --format='%ae %ce' | sort -u` shows only the noreply address.
- [ ] Ask Andrés for the final "yes".
- [ ] `gh repo create and-riu/MStr --public --source . --push`; `gh release create v0.1.0 dist/MStr-0.1.0.dmg`.
- [ ] Verify: `gh release view v0.1.0` lists the DMG.
