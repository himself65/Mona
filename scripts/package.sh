#!/bin/bash
# Usage: ./scripts/package.sh [output-directory]
# Set BOTH environment variables to submit a Developer ID build to Apple:
# TEEMO_SIGN_IDENTITY (Developer ID Application name or certificate hash)
# TEEMO_NOTARY_PROFILE (existing notarytool keychain profile name).
set -euo pipefail
unset CDPATH
fail() { echo "Teemo package: $*" >&2; exit 1; }
[[ $# -le 1 ]] || fail 'usage: ./scripts/package.sh [output-directory]'
root="$(cd "$(dirname "$0")/.." && pwd -P)"
out="${1:-$root/.build/release}"
[[ "$out" == /* ]] || out="$PWD/$out"
identity="${TEEMO_SIGN_IDENTITY:-}"
profile="${TEEMO_NOTARY_PROFILE:-}"
archive=Teemo-macOS.zip

if [[ -n "$identity" || -n "$profile" ]]; then
    [[ -n "$identity" && -n "$profile" ]] ||
        fail 'Set TEEMO_SIGN_IDENTITY and TEEMO_NOTARY_PROFILE together, or leave both unset.'
    [[ "$identity" == 'Developer ID Application: '?* || "$identity" =~ ^[[:xdigit:]]{40}$ ]] ||
        fail 'Use a Developer ID Application identity or its 40-digit certificate hash.'
    /usr/bin/xcrun --find notarytool >/dev/null || fail 'notarytool is required for Apple notarization.'
    /usr/bin/xcrun --find stapler >/dev/null || fail 'stapler is required for Apple notarization.'
else
    echo 'Ad-hoc signature only. This build is not signed with Developer ID or notarized by Apple.' >&2
fi

mkdir -p "$out"
out="$(cd "$out" && pwd -P)"
for path in "$out/$archive" "$out/SHA256SUMS"; do
    [[ ! -L "$path" && ( ! -e "$path" || -f "$path" ) ]] || fail "Unsafe output path: $path"
done
# Build, sign and test extraction outside folders managed by cloud sync.
# Copy only the final ZIP and checksum into the requested release directory.
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
app="$stage/Teemo.app"
TEEMO_UNIVERSAL=1 "$root/build.sh" "$app"
version="$(/usr/bin/plutil -extract CFBundleShortVersionString raw -o - "$app/Contents/Info.plist")"
minimum="$(/usr/bin/plutil -extract LSMinimumSystemVersion raw -o - "$app/Contents/Info.plist")"
echo "Teemo $version • macOS $minimum+ • arm64 + x86_64"

make_zip() {
    /usr/bin/ditto -c -k --keepParent --norsrc --noextattr --noacl "$app" "$1"
}
verify_app() {
    local arch
    for arch in arm64 x86_64; do
        /usr/bin/xcrun lipo "$1/Contents/MacOS/Teemo" -verify_arch "$arch" || fail "Missing $arch"
    done
    /usr/bin/codesign --verify --strict --all-architectures "$1"
}

if [[ -n "$identity" ]]; then
    /usr/bin/codesign --force --options runtime --timestamp --sign "$identity" "$app" ||
        fail 'Developer ID signing failed. Check your existing identity and keychain access.'
    verify_app "$app"
    details="$(/usr/bin/codesign --display --verbose=4 "$app" 2>&1)"
    [[ "$details" == *'Authority=Developer ID Application: '* ]] ||
        fail 'The signing certificate is not Developer ID Application.'
    make_zip "$stage/submission.zip"
    echo 'Submitting to Apple and waiting for notarization…'
    /usr/bin/xcrun notarytool submit "$stage/submission.zip" --keychain-profile "$profile" \
        --wait --output-format plist >"$stage/result.plist" ||
        fail 'Notarization failed. Check the existing keychain profile and Apple service response.'
    status="$(/usr/bin/plutil -extract status raw -o - "$stage/result.plist")"
    submission="$(/usr/bin/plutil -extract id raw -o - "$stage/result.plist")"
    [[ "$status" == Accepted ]] || fail "Apple returned $status for submission $submission."
    /usr/bin/xcrun stapler staple "$app" || fail 'Failed to staple the notarization ticket.'
    /usr/bin/xcrun stapler validate "$app" || fail 'The notarization ticket is invalid.'
    echo "Notarized by Apple ($submission)."
fi

# Rebuild from the stapled app, then check the exact bytes users will unpack.
make_zip "$stage/$archive"
/usr/bin/ditto -x -k "$stage/$archive" "$stage/check"
verify_app "$stage/check/Teemo.app"
if [[ -n "$identity" ]]; then
    /usr/bin/xcrun stapler validate "$stage/check/Teemo.app" ||
        fail 'The packaged application is missing its valid notarization ticket.'
fi
(
    cd "$stage"
    /usr/bin/shasum -a 256 "$archive" >SHA256SUMS
    /usr/bin/shasum -a 256 -c SHA256SUMS
)
mv -f "$stage/$archive" "$out/$archive"
mv -f "$stage/SHA256SUMS" "$out/SHA256SUMS"
printf 'Ready: %s\n       %s\n' "$out/$archive" "$out/SHA256SUMS"
