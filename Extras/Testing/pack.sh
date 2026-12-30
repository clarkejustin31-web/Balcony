#!/bin/bash
# pack.sh        -> the clean project
# pack.sh tour   -> the same with the test helper added (muted, so nothing plays out loud)
set -e
T=$(mktemp -d); cp -R /home/claude/balcony/app/. $T/; cd $T
rm -f Balcony/App/Tour.swift
if [ "$1" = tour ]; then cp /home/claude/balcony/tour/Tour.swift Balcony/App/Tour.swift
python3 - <<'P'
def add(p,a,b):
    s=open(p).read(); assert a in s,(p,a); open(p,'w').write(s.replace(a,b,1))
a='        .overlay(alignment: .top) { NoticeView() }\n'; add('Balcony/App/BalconyApp.swift',a,a+'        .task { await Tour.run() }\n')
a='        try? AVAudioSession.sharedInstance().setActive(true)\n'; add('Balcony/Player/PlayerModel.swift',a,a+'        if Tour.on { player.isMuted = true; Tour.model = self }\n')
add('Balcony/Player/PlayerScreen.swift','?autoplay=1&','?autoplay=1&\\(Tour.on ? "mute=1&" : "")')
P
fi
tar czf /mnt/user-data/outputs/balcony-src.tgz Balcony Balcony-Info.plist;   # the project file is already there: Xcode asks a question each time it is replaced
 ls -la /mnt/user-data/outputs/balcony-src.tgz
for f in $(find Balcony -name "*.swift"); do /home/claude/swift/usr/bin/swiftc -frontend -parse -swift-version 5 $f 2>&1 | grep -E "error" || true; done; echo parsed
