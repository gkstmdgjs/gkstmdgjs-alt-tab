#!/usr/bin/env bash
#
# Xcode 없이(Command Line Tools만으로) swift-testing을 실행하기 위한 래퍼.
#
# CLT에도 Testing.framework가 포함되어 있지만 SwiftPM이 검색 경로에 넣어주지 않아
# `swift test`가 "no such module 'Testing'"으로 실패한다. 컴파일용 -F, 링크용 -F,
# 그리고 런타임 dylib 탐색용 rpath 2개(Testing.framework + lib_TestingInterop.dylib)가
# 모두 필요하다. XCTest는 Xcode 전용이라 이 환경에서는 아예 쓸 수 없다.
#
set -euo pipefail

DEVELOPER_DIR="$(xcode-select -p)"
FRAMEWORKS="$DEVELOPER_DIR/Library/Developer/Frameworks"
INTEROP_LIB="$DEVELOPER_DIR/Library/Developer/usr/lib"

# Xcode가 설치된 환경에서는 SwiftPM이 스스로 경로를 잡으므로 그대로 위임한다.
if [ ! -d "$FRAMEWORKS/Testing.framework" ]; then
    exec swift test "$@"
fi

exec swift test \
    -Xswiftc -F -Xswiftc "$FRAMEWORKS" \
    -Xlinker -F -Xlinker "$FRAMEWORKS" \
    -Xlinker -rpath -Xlinker "$FRAMEWORKS" \
    -Xlinker -rpath -Xlinker "$INTEROP_LIB" \
    "$@"
