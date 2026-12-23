#!/usr/bin/env bash
# Builds the files of a release into build/release: the app for iPhone and iPad
# without a signature, and its checksum. See docs/release.md.
set -euo pipefail
cd "$(dirname "$0")/.."

fail() {
    echo "error: $*" >&2
    exit 1
}

version=$(python3 Tools/release.py)
name=Rainy-$version-iOS-unsigned.ipa
work=build/release-work
rm -rf build/release "$work"
mkdir -p build/release "$work/Payload"

xcodebuild archive -quiet -project Rainy.xcodeproj -scheme Rainy -configuration Release \
    -destination 'generic/platform=iOS' -derivedDataPath "$work/DerivedData" \
    -archivePath "$work/Rainy.xcarchive" CODE_SIGNING_ALLOWED=NO

app=$work/Rainy.xcarchive/Products/Applications/Rainy.app
[ -d "$app" ] || fail "the archive has no Rainy.app"
value() { /usr/libexec/PlistBuddy -c "Print :$1" "$app/Info.plist"; }
[ "$(value CFBundleShortVersionString)" = "$version" ] || fail "the app has another version than $version"
# Config/Local.xcconfig can set another one, which must not reach a release.
[ "$(value CFBundleIdentifier)" = com.yexca.rainy ] || fail "the app has another bundle identifier"
if codesign -dv "$app" 2> /dev/null; then fail "the app is signed"; fi

ditto "$app" "$work/Payload/Rainy.app"
(cd "$work" && zip -qry -X "../release/$name" Payload)
(cd build/release && shasum -a 256 "$name" > SHA256SUMS.txt)
ls -l build/release
