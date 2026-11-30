# Maple EXP

A native macOS EXP tracker for MapleStory Classic World: EXP/hr (session and last 5 minutes), time to the
next level, EXP gained and active time, in a small panel that floats over the game.

It captures only the MapleStory window's status bar (ScreenCaptureKit) and reads it with Apple's Vision
text recognition. A reading is only trusted if the EXP and percent fit the Classic World EXP table, which
also gives the level. Nothing is sent anywhere.

Swift port of [beanguri/Maple-Classic-Exp-Overlay](https://github.com/beanguri/Maple-Classic-Exp-Overlay)
(MIT). The EXP table is from meowdb (via that project).

## Build

    ./build.sh            # build, self-test, sign (Apple Development certificate)
    ./build.sh --install  # ...and copy to /Applications

Self-test alone: `swift build -c release && .build/release/MapleEXP --selftest tests/images/*.png`.
Name a whole-window screenshot `…_expected-<exp>-<pct>.png` to have it checked.

## Status

Done: EXP/hr (session, last 5 min), time to level, auto-pause after 15 s without EXP; mesos/hr and net
mesos/hr (inventory read with Vision), potions used and their cost (quick-slot bar: icon fingerprints and
the game's count font, ported); map read from the minimap, a run logged per map (Log window: by map and
by run, in ~/Library/Application Support/Maple EXP/runs.json); details dropdown; menu bar mode;
hotkeys ⌥1 Start/Pause, ⌥2 Reset, ⌥3 details; party size from the party list (every 4 s, by the shape of
the members' HP-bar frames, never their names), logged per run (the size of most of its time) and in the log
by map and party.

Not yet: party size checked on a real party (tests use the original's party rows pasted on real screenshots,
`tools/make_party_tests.py`), the party panel's border lines (a row wholly hidden by a window is missed),
the controller quick-slot layout, fullscreen tested.
