#!/bin/bash
set -euo pipefail

# ไม่มี Xcode: SwiftPM หา framework Testing ใน Command Line Tools ไม่เจอเอง
# ต้องบอก path ตอน compile (-F) และตอนรัน (-rpath) รวมถึง lib_TestingInterop.dylib
FRAMEWORKS=/Library/Developer/CommandLineTools/Library/Developer/Frameworks

INTEROP=/Library/Developer/CommandLineTools/Library/Developer/usr/lib

swift test \
    -Xswiftc -F -Xswiftc "$FRAMEWORKS" \
    -Xlinker -F -Xlinker "$FRAMEWORKS" \
    -Xlinker -rpath -Xlinker "$FRAMEWORKS" \
    -Xlinker -rpath -Xlinker "$INTEROP"
