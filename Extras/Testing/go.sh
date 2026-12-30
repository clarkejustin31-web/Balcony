#!/bin/sh
# build, then the first part of the test
cd /Users/yezir/Developer/Balcony
sh shots/test.sh build | tail -1
grep -q "^exit 0" shots/build.log && sh shots/test.sh run "$@"
