#!/bin/bash
# Builds, tests, bundles and launches Four Strings. Output goes to logs/build.log.
cd "$(dirname "$0")" || exit 1
mkdir -p logs build
LOG=logs/build.log
{
  echo "=== $(date)"
  sw_vers 2>&1 | tr '\n' ' '; echo
  xcodebuild -version 2>&1 | tr '\n' ' '; echo
  swift --version 2>&1 | head -2
  echo "=== BUILD"
  swift build -c release 2>&1
  BUILD_EXIT=$?
  echo "BUILD_EXIT=$BUILD_EXIT"
  if [ $BUILD_EXIT -eq 0 ]; then
    echo "=== TEST"
    swift test 2>&1 | tail -60
    echo "TEST_EXIT=${PIPESTATUS[0]}"
    echo "=== BUNDLE"
    BIN=$(swift build -c release --show-bin-path)
    APP="build/Four Strings.app"
    rm -rf "$APP"
    mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/Scores"
    cp "$BIN/FourStrings" "$APP/Contents/MacOS/FourStrings"
    cp Support/Info.plist "$APP/Contents/Info.plist"
    cp Scores/*.musicxml "$APP/Contents/Resources/Scores/"
    codesign --force --sign - "$APP" 2>&1
    echo "BUNDLE_EXIT=$?"
  fi
  echo "=== DONE"
} > "$LOG" 2>&1
if grep -q "BUNDLE_EXIT=0" "$LOG" && [ "$1" != "--no-run" ]; then
  pkill -x FourStrings 2>/dev/null
  sleep 1
  open "build/Four Strings.app" --args --log-dir "$PWD/logs"
fi
tail -5 "$LOG"
