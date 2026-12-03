#!/usr/bin/env bash
set -euo pipefail

if [[ $# -gt 1 || ${1:-} == --help || ${1:-} == -h ]]; then
    printf '%s\n' 'Usage: scripts/build-unsigned-ipa.sh [BUNDLE_ID]'
    if [[ $# -gt 1 ]]; then exit 64; fi
    exit 0
fi

bundle_id="${1:-com.iwallet.local}"
if [[ ! "$bundle_id" =~ ^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$ ]]; then
    printf '%s\n' 'Enter a reverse-DNS bundle identifier.' >&2
    exit 64
fi

if [[ $(uname -s) != Darwin ]] || ! xcodebuild -version >/dev/null 2>&1; then
    printf '%s\n' 'Apple Xcode 26 or later on macOS is required for an iOS device build.' >&2
    exit 69
fi

repo_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_dir"

build_dir="$repo_dir/build"
mkdir -p "$build_dir/export"
work_dir="$(mktemp -d "$build_dir/unsigned-ipa.XXXXXX")"
trap 'rm -rf "$work_dir"' EXIT

archive="$work_dir/iWallet.xcarchive"
xcodebuild -project iWallet.xcodeproj -scheme iWallet -configuration Release \
    -destination 'generic/platform=iOS' -derivedDataPath "$work_dir/DerivedData" \
    -archivePath "$archive" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
    CODE_SIGN_IDENTITY= CODE_SIGN_ENTITLEMENTS= DEVELOPMENT_TEAM= \
    "IWALLET_BUNDLE_ID=$bundle_id" "IWALLET_NFC_ENABLED=${IWALLET_NFC_ENABLED:-YES}" archive

payload="$work_dir/Payload"
mkdir -p "$payload"
app="$payload/iWallet.app"
ditto "$archive/Products/Applications/iWallet.app" "$app"
widget="$app/PlugIns/iWalletWidget.appex"

for product in "$widget" "$app"; do
    executable="$(plutil -extract CFBundleExecutable raw -o - "$product/Info.plist")"
    binary="$product/$executable"
    xcrun lipo "$binary" -verify_arch arm64
    if ! xcrun vtool -show-build "$binary" | awk '$1 == "platform" && $2 == "IOS" { ios = 1 } END { exit !ios }'; then
        printf 'Expected an iOS device binary at %s\n' "$binary" >&2
        exit 1
    fi
    if codesign -d "$product" >/dev/null 2>&1; then
        codesign --remove-signature "$product"
    fi
    if codesign -d "$product" >/dev/null 2>&1 || [[ -e "$product/embedded.mobileprovision" || -e "$product/_CodeSignature" ]]; then
        printf 'Unexpected signature or provisioning profile in %s\n' "$product" >&2
        exit 1
    fi
done

ipa="$work_dir/iWallet-unsigned.ipa"
ditto -c -k --norsrc --keepParent "$payload" "$ipa"
unzip -tq "$ipa"
unzip -Z1 "$ipa" 'Payload/iWallet.app/Info.plist' >/dev/null
unzip -Z1 "$ipa" 'Payload/iWallet.app/PlugIns/iWalletWidget.appex/Info.plist' >/dev/null

output="$build_dir/export/iWallet-unsigned.ipa"
mv -f "$ipa" "$output"
printf 'Unsigned iOS device IPA written to %s\n' "$output"
