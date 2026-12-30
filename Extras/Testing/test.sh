#!/bin/sh
# Builds Balcony and runs it on a simulated iPhone of its own that has no window.
# use: test.sh build | test.sh run <name> <device type> <part> <seconds> | test.sh clean
cd /Users/yezir/Developer/Balcony || exit 1
S="$PWD/DerivedData/Sims"; mkdir -p "$S"
sc() { xcrun simctl --set "$S" "$@"; }
case "$1" in
build)
  xcodebuild -project Balcony.xcodeproj -scheme Balcony -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath DerivedData ARCHS=arm64 ONLY_ACTIVE_ARCH=YES -quiet build > shots/build.log 2>&1
  echo "exit $?" >> shots/build.log; tail -c 60 shots/build.log ;;
run)
  O="$PWD/shots/$2-$4"; mkdir -p "$O"; rm -f "$O/want" "$O/finished" "$O/log.txt"
  D=$(sc list devices | grep "$2 (" | grep -oE "[0-9A-F]{8}-[0-9A-F-]{27}" | head -1)
  [ -z "$D" ] && D=$(sc create "$2" "com.apple.CoreSimulator.SimDeviceType.$3" com.apple.CoreSimulator.SimRuntime.iOS-26-5)
  sc bootstatus "$D" -b > "$O/boot.txt" 2>&1
  sc ui "$D" appearance dark; sc status_bar "$D" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
  sc install "$D" DerivedData/Build/Products/Debug-iphonesimulator/Balcony.app || exit 1
  P=$(SIMCTL_CHILD_TOUR="$4" SIMCTL_CHILD_TOUR_OUT="$O" sc launch --terminate-running-process "$D" com.yezirworks.balcony | grep -oE "[0-9]+$")
  end=$(( $(date +%s) + $5 ))
  while [ "$(date +%s)" -lt "$end" ]; do
    if [ -f "$O/want" ]; then n=$(cat "$O/want"); sc io "$D" screenshot --type=jpeg "$O/$n.jpg" >/dev/null 2>&1; rm -f "$O/want"; fi
    [ -f "$O/finished" ] && break
    kill -0 "$P" 2>/dev/null || { echo "the app stopped by itself"; ls -t ~/Library/Logs/DiagnosticReports/Balcony* 2>/dev/null | head -1 | xargs -I{} cp {} "$O/crash.ips"; break; }
    sleep 0.1
  done
  sc spawn "$D" log show --last 6m --style compact --predicate 'process == "Balcony" AND messageType >= 16' 2>/dev/null | grep -v "^Timestamp" | cut -c1-700 > "$O/faults.txt"
  tail -2 "$O/log.txt" ;;
clean) sc shutdown all; sc delete all; echo cleaned ;;
esac
