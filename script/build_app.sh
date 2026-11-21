#!/bin/bash
set -euo pipefail

swift build -c release

rm -rf build/FaceUnlock.app

mkdir -p build/FaceUnlock.app/Contents/MacOS build/FaceUnlock.app/Contents/Resources

cp .build/release/FaceUnlock build/FaceUnlock.app/Contents/MacOS/FaceUnlock

cp AppBundle/Info.plist build/FaceUnlock.app/Contents/Info.plist

# app icon
cp AppBundle/FaceUnlock.icns build/FaceUnlock.app/Contents/Resources/FaceUnlock.icns

codesign --force --sign "${CODESIGN_IDENTITY:-Apple Development}" build/FaceUnlock.app

codesign --verify --verbose build/FaceUnlock.app

pkill -x FaceUnlock || true

# รอให้ตัวเก่าปิดจริง ไม่งั้น open ทันทีจะได้ error -600 แล้วไม่เปิดตัวใหม่
while pgrep -x FaceUnlock > /dev/null; do sleep 0.2; done

rm -rf /Applications/FaceUnlock.app

cp -R build/FaceUnlock.app /Applications/FaceUnlock.app
