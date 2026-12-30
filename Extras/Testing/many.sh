#!/bin/sh
# many.sh <name> <type> <part:seconds> ...   runs several parts one after another on one simulated iPhone
cd /Users/yezir/Developer/Balcony; N=$1; T=$2; shift 2
for p in "$@"; do sh shots/test.sh run "$N" "$T" "${p%%:*}" "${p##*:}" >/dev/null 2>&1; done
