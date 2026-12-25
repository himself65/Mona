#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
opts=(-swift-version 5 -warnings-as-errors -target "$(uname -m)-apple-macosx14.0")
echo "macOS $(sw_vers -productVersion) ($(uname -m)), SDK $(xcrun --sdk macosx --show-sdk-version)"
xcrun swiftc --version
xcrun swift Tests/Localization.swift

# Always compile these suites. Only exit 77 from an explicit capability
# check is a skip. Shader errors, crashes and assertion failures stay fatal.
skipped=""
run_native() {
    local status
    if "$tmp/$1"; then return 0; else status=$?; fi
    if [[ $status -ne 77 ]]; then return "$status"; fi
    skipped="$skipped $1"
    if [[ "$1" == rig ]]; then
        if xcrun --sdk macosx metal --version >/dev/null 2>&1; then
            xcrun --sdk macosx metal -c Renderer/Cat.metal -o "$tmp/Cat.air"
            echo "PASS offline Metal shader compilation"
        else
            echo "SKIP offline shader compilation: Metal compiler unavailable"
        fi
    fi
}
xcrun swiftc "${opts[@]}" Sources/Motion.swift Tests/MotionTests.swift -o "$tmp/motion"
"$tmp/motion"
xcrun swiftc "${opts[@]}" Sources/Motion.swift Tests/Pursuit.swift -o "$tmp/pursuit"
"$tmp/pursuit"
xcrun swiftc "${opts[@]}" Sources/{Motion,SpriteBank}.swift Tests/FrameBorder.swift Tests/Frames.swift -o "$tmp/frames"
"$tmp/frames"
xcrun swiftc "${opts[@]}" -O Sources/Motion.swift Tests/Replay.swift -o "$tmp/replay"
"$tmp/replay"
xcrun swiftc "${opts[@]}" Sources/{Motion,SpriteBank,KittenGPU,LiveCat}.swift Tests/FrameBorder.swift Tests/RigTests.swift -o "$tmp/rig"
run_native rig
xcrun swiftc "${opts[@]}" Sources/CursorSense.swift Tests/CursorTests.swift -o "$tmp/cursors"
run_native cursors
xcrun swiftc "${opts[@]}" Sources/ElementSense.swift Tests/ElementTests.swift -o "$tmp/elements"
"$tmp/elements"
xcrun swiftc "${opts[@]}" Sources/CompanionSpace.swift Tests/SpaceTests.swift -o "$tmp/space"
"$tmp/space"
xcrun swiftc "${opts[@]}" Sources/{Motion,CompanionSpace}.swift Tests/AttentionTests.swift -o "$tmp/attention"
"$tmp/attention"
xcrun swiftc "${opts[@]}" Sources/{Motion,CursorSense,ElementSense,PointerContext}.swift Tests/ContextTests.swift -o "$tmp/context"
"$tmp/context"
xcrun swiftc "${opts[@]}" Sources/{Motion,CompanionSpace}.swift Tests/HuntTests.swift -o "$tmp/hunt"
"$tmp/hunt"
xcrun swiftc "${opts[@]}" Sources/{Motion,CompanionSpace}.swift Tests/BedTests.swift -o "$tmp/bed"
"$tmp/bed"
xcrun swiftc "${opts[@]}" Sources/Motion.swift Tests/TrickTests.swift -o "$tmp/tricks"
"$tmp/tricks"
xcrun swiftc "${opts[@]}" Sources/{Motion,ScreenCrossing,RelayRoute}.swift Tests/RelayRouteTests.swift -o "$tmp/route"
"$tmp/route"
xcrun swiftc "${opts[@]}" Sources/RelayLink.swift Tests/RelayLinkTests.swift -o "$tmp/link"
"$tmp/link"
xcrun swiftc "${opts[@]}" Sources/{Motion,ScreenCrossing,RelayLink,RelayRoute,RelayModel}.swift Tests/RelayModelTests.swift -o "$tmp/model"
"$tmp/model"
xcrun swiftc "${opts[@]}" Sources/{Motion,ScreenCrossing,RelayRoute}.swift Tests/ScreenCrossingTests.swift -o "$tmp/crossings"
"$tmp/crossings"
xcrun swiftc "${opts[@]}" Sources/{Motion,SpriteBank,KittenGPU,LiveCat}.swift Tests/FrameBorder.swift Tests/EdgeRigTests.swift -o "$tmp/edge-rig"
run_native edge-rig
if [[ -n "$skipped" ]]; then
    echo "Native suites skipped:$skipped. Run ./test.sh on a Mac with a GUI session and Metal for full coverage."
    if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
        echo "::notice::Native suites skipped:$skipped. See the capability checks in the test log."
    fi
fi
