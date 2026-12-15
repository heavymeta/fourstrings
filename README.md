# Four Strings

A native Mac app (Swift, SwiftUI) for cello practice: sheet music playback, a tuner, and a coach that
listens through the microphone and watches through two cameras. Sibling of Five Strings.

This is the Phase 0 lab build:

- `FourStringsCore`: MusicXML import, score model, YIN pitch tracker, unit tests.
- `FourStrings`: test app with two camera panes (body-pose overlay), two microphone panes (live pitch),
  a shared-clock timing readout, test-clip recording and a score tab.

## Build

Double-click `build.command`, or run it from Terminal. It builds, runs the tests, bundles
`build/Four Strings.app` and launches it. Output goes to `logs/build.log`.

Requires macOS 14 or later and Xcode.

## Scores

`Scores/` holds Bach's Cello Suite No. 1 (BWV 1007) from tobis-notenarchiv.de, and the Prélude with
fingerings, bow marks and slurs after Hugo Becker's edition (Peters, c. 1911).
