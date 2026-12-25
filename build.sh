#!/bin/bash
set -euo pipefail
unset CDPATH
cd "$(dirname "$0")"

fail() { echo "Teemo build: $*" >&2; exit 1; }
[[ $# -le 1 ]] || fail 'usage: ./build.sh [destination.app]'
dest="${1:-../Teemo.app}"
[[ "$dest" == /* ]] || dest="$PWD/$dest"
dest="${dest%/}"
parent="$(dirname "$dest")"
case "${TEEMO_UNIVERSAL:-0}" in
    0|1) ;;
    *) fail 'TEEMO_UNIVERSAL must be 0 or 1' ;;
esac
minimum="$(/usr/bin/plutil -extract LSMinimumSystemVersion raw -o - Info.plist)"

check_destination() {
    [[ ! -L "$dest" ]] || fail "Refusing to replace a symlink: $dest"
    if [[ -e "$dest" ]]; then
        local bundle
        bundle="$(/usr/bin/plutil -extract CFBundleIdentifier raw -o - "$dest/Contents/Info.plist" 2>/dev/null)" ||
            fail "Not a Teemo application: $dest"
        [[ "$bundle" == com.balbalnom.teemo ]] || fail "Refusing to replace another bundle: $dest"
    fi
}

# A synced Documents folder can add FinderInfo to a new bundle during
# compilation. Build and sign in the system temporary directory instead.
check_destination
mkdir -p "$parent"
build="$(mktemp -d)"
backup=
cleanup() {
    local rc=$?
    rm -rf "$build"
    if [[ -n "$backup" && $rc -ne 0 && -d "$backup/previous.app" ]]; then
        if [[ -e "$dest" || -L "$dest" ]] || ! mv "$backup/previous.app" "$dest"; then
            echo "Previous application preserved at $backup/previous.app" >&2
            exit "$rc"
        fi
    fi
    if [[ -n "$backup" ]]; then rm -rf "$backup"; fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

app="$build/Teemo.app"
contents="$app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
/bin/cp -X Info.plist "$contents/"
/bin/cp -X Renderer/Cat.metal Resources/*.png Resources/Meow.wav Resources/Teemo.icns "$contents/Resources/"
for locale in en zh-Hans; do
    strings="Resources/$locale.lproj"
    /usr/bin/plutil -lint -s "$strings/Localizable.strings" "$strings/InfoPlist.strings"
    mkdir -p "$contents/$strings"
    /bin/cp -X "$strings/Localizable.strings" "$strings/InfoPlist.strings" "$contents/$strings/"
done
compile_teemo() {
    /usr/bin/xcrun swiftc -swift-version 5 -O -whole-module-optimization \
        -target "$1-apple-macosx$minimum" Sources/*.swift -o "$2"
}
if [[ "${TEEMO_UNIVERSAL:-0}" == 1 ]]; then
    compile_teemo arm64 "$build/arm64" &
    arm=$!
    compile_teemo x86_64 "$build/x86_64" &
    intel=$!
    result=0
    wait "$arm" || result=$?
    wait "$intel" || result=$?
    if ((result)); then exit "$result"; fi
    /usr/bin/xcrun lipo -create "$build/arm64" "$build/x86_64" -output "$contents/MacOS/Teemo"
    for arch in arm64 x86_64; do
        /usr/bin/xcrun lipo "$contents/MacOS/Teemo" -verify_arch "$arch" || fail "Missing $arch"
    done
else
    compile_teemo "$(uname -m)" "$contents/MacOS/Teemo"
fi
/usr/bin/codesign --force --sign - "$app"
/usr/bin/codesign --verify --strict --all-architectures "$app"

check_destination
if [[ -e "$dest" ]]; then
    backup="$(mktemp -d "$parent/.teemo-backup.XXXXXXXX")"
    mv "$dest" "$backup/previous.app"
fi
mv "$app" "$dest"
echo "Built $dest (ad-hoc signed)"
