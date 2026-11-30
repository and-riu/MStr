# MStr: icon and first public release (design)

Approved by the owner on 2026-11-30 (small change).

## Intent
Publish a first version (v0.1.0) of the Swift port on GitHub, with an app icon, under the name **MStr**.

## Decisions (owner)
- Name: **MStr** (repo `and-riu/MStr`, public).
- Icon: a pixel-art image (now `tools/icon_source.png`).
- Release build signed ad hoc (no certificate: no personal data in the signature).
- Commit history rewritten to the GitHub noreply email before the first push; noreply set in the repo's git config.
- Test screenshots are published as they are.
- Apple Silicon only (arm64).
- MIT license crediting the original (beanguri/Maple-Classic-Exp-Overlay); README explains the first-open Gatekeeper step.
- Publishing (repo creation, push, release) waits for an explicit final "yes".

## Calls made by Claude (correctable)
- The app is renamed too: `MStr.app`, executable `MStr`, bundle id `io.github.and-riu.MStr`, data in `~/Library/Application Support/MStr`. The old data folder ("Maple EXP") and the old settings are moved over on first launch; the old `/Applications/Maple EXP.app` is removed on install.
- Icon: the 32 x 32 sprite (the image is 10x pixel art) scaled with nearest neighbour onto a dark grey rounded square (macOS 26+ boxes icons without one), shadow kept; `.icns` via `iconutil`.
- Release: `./build.sh --release` → arm64, ad hoc, `MStr-0.1.0.dmg` with an Applications link (hdiutil). The local build keeps the Apple Development signature so the Screen Recording permission sticks.

## Approaches considered
- Zip vs DMG for the release: DMG (what the original ships and what Mac users expect).
- Sprite alone (transparent) vs on a rounded square: rounded square, because current macOS puts loose icons in a generic grey box.
