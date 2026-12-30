#!/bin/sh
# boot.sh <name> <type>: makes a windowless simulated iPhone ready
cd /Users/yezir/Developer/Balcony
S="$PWD/DerivedData/Sims"; mkdir -p "$S"
D=$(xcrun simctl --set "$S" list devices | grep "$1 (" | grep -oE "[0-9A-F]{8}-[0-9A-F-]{27}" | head -1)
[ -z "$D" ] && D=$(xcrun simctl --set "$S" create "$1" "com.apple.CoreSimulator.SimDeviceType.$2" com.apple.CoreSimulator.SimRuntime.iOS-26-5)
xcrun simctl --set "$S" boot "$D" 2>/dev/null
echo "$1 $D"
