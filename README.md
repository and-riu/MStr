<p align="center"><img src="docs/icon.png" width="128" alt="MStr icon"></p>

# MStr

A native macOS EXP tracker for **MapleStory Classic World**, in a small panel that floats over the game
(or in the menu bar):

- EXP/hr for the session and the last 5 minutes, time to the next level, EXP gained, active time
  (it pauses itself after 15 s without EXP)
- mesos/hr and net mesos/hr (the inventory is read while it's open), potions used and what they cost
- the map, read from the minimap, and a log of every run: by map and party size, or run by run
  (click a column's title to sort by it, highest first; again for lowest first)
- party size from the party list (by the shape of the members' HP bars, never their names)
- hotkeys: ⌥1 Start/Pause, ⌥2 Reset, ⌥3 Details

It captures only the MapleStory window (ScreenCaptureKit) and reads it with Apple's Vision text
recognition and pixel checks. A reading is only trusted if the EXP and percent fit the Classic World EXP
table, which also gives the level. **Nothing is sent anywhere**: no accounts, no network, no analytics.
Your runs stay in `~/Library/Application Support/MStr/runs.json`.

Swift port of [beanguri/Maple-Classic-Exp-Overlay](https://github.com/beanguri/Maple-Classic-Exp-Overlay)
(MIT), which runs on Windows and Mac with Python.

## Install

Needs a Mac with Apple Silicon (M1 or later) and macOS 14 or later.

1. Download `MStr-<version>.dmg` from [Releases](../../releases) and drag **MStr** to **Applications**.
2. Open it. MStr isn't notarized by Apple (that needs a paid developer account), so the first time macOS
   says it can't check it: open **System Settings → Privacy & Security**, scroll down and click
   **Open Anyway** next to MStr. Or, in Terminal: `xattr -dr com.apple.quarantine /Applications/MStr.app`
3. Allow **Screen Recording** when asked (System Settings → Privacy & Security → Screen & System Audio
   Recording), then quit and reopen MStr.
4. Start the game, then press **Start** (or ⌥1).

**Updating:** drag the new MStr over the old one. Each version has a new signature, so macOS doesn't
recognize the old permission: in Screen & System Audio Recording, remove MStr (**–**), open MStr, allow
it again, then quit and reopen it.

## Build from source

    ./build.sh            # build + self-test, signed with your Apple Development certificate
    ./build.sh --install  # ...and copy to /Applications
    ./build.sh --release  # Apple Silicon build signed ad hoc, packed as dist/MStr-<version>.dmg

Self-test alone: `swift build -c release && .build/release/MStr --selftest tests/images/*.png`.
Name a whole-window screenshot `…_expected-<exp>-<pct>.png` to have it checked (also `_mesos-<n>`,
`_<slot key>-<count>`, `_party-<n or x>`). `tools/make_icon.py` makes the icon, `tools/make_party_tests.py`
the party test pictures.

## Known limits

- Party size has only been tested on pictures made from real party rows, not yet on a live party; a row
  wholly hidden behind another window is missed.
- The controller quick-slot layout isn't read yet (only the keyboard bar).

## License

MIT, see [LICENSE](LICENSE). MapleStory is a trademark of NEXON; MStr is a fan-made tool, not affiliated
with or endorsed by NEXON.
