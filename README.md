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

Step 1 of 4 done: EXP/hr, last 5 min, time to level, auto-pause after 15 s without EXP.
Next: mesos/hr, map log with reset on map change, potions/net mesos, party, compact shapes, hotkeys.
