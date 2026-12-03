#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat <<'USAGE'
Usage
  scripts/build-ios.sh simulator
  scripts/build-ios.sh test 'platform=iOS Simulator,name=iPhone 16'
  scripts/build-ios.sh ipa [TEAM_ID] [BUNDLE_ID] [debugging|release-testing|app-store-connect]

IPA signing settings can also be set in Config/LocalSigning.xcconfig.
The IPA is exported to build/export/iWallet.ipa.
USAGE
}

if [[ $# -eq 0 || ${1:-} == --help || ${1:-} == -h ]]; then
    usage
    exit 0
fi

operation="$1"
shift

case "$operation" in
    simulator) [[ $# -eq 0 ]] || { usage >&2; exit 64; } ;;
    test) [[ $# -eq 1 ]] || { usage >&2; exit 64; } ;;
    ipa) [[ $# -le 3 ]] || { usage >&2; exit 64; } ;;
    *) usage >&2; exit 64 ;;
esac

if [[ $(uname -s) != Darwin ]] || ! xcodebuild -version >/dev/null 2>&1; then
    printf '%s\n' 'Apple Xcode 26 or later on macOS is required for iOS builds.' >&2
    exit 69
fi

repo_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_dir"

project_options=(-project iWallet.xcodeproj -scheme iWallet)
build_dir="$repo_dir/build"

case "$operation" in
    simulator)
        xcodebuild "${project_options[@]}" -configuration Debug \
            -destination 'generic/platform=iOS Simulator' -derivedDataPath "$build_dir/DerivedData" \
            CODE_SIGNING_ALLOWED=NO build
        ;;
    test)
        xcodebuild "${project_options[@]}" -configuration Debug \
            -destination "$1" -derivedDataPath "$build_dir/DerivedData" test
        ;;
    ipa)
        team_id="${1:-}"
        bundle_id="${2:-}"
        export_method="${3:-debugging}"

        if [[ -n "$team_id" && ! "$team_id" =~ ^[A-Z0-9]{10}$ ]]; then
            printf '%s\n' 'Team ID must be a 10-character Apple Developer team identifier.' >&2
            exit 64
        fi
        if [[ -n "$bundle_id" && ! "$bundle_id" =~ ^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$ ]]; then
            printf '%s\n' 'Enter a registered reverse-DNS bundle identifier.' >&2
            exit 64
        fi
        case "$export_method" in
            debugging|release-testing|app-store-connect) ;;
            *) usage >&2; exit 64 ;;
        esac

        signing_options=()
        if [[ -n "$team_id" ]]; then
            signing_options+=("DEVELOPMENT_TEAM=$team_id")
        fi
        if [[ -n "$bundle_id" ]]; then
            signing_options+=("IWALLET_BUNDLE_ID=$bundle_id")
        fi

        mkdir -p "$build_dir"
        archive="$build_dir/iWallet.xcarchive"
        # A temporary export directory prevents reporting an IPA left by a previous run.
        export_work_dir="$(mktemp -d "$build_dir/ipa-export.XXXXXX")"
        trap 'rm -rf "$export_work_dir"' EXIT
        export_options="$export_work_dir/ExportOptions.plist"

        {
            cat <<'XML'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>destination</key>
    <string>export</string>
    <key>signingStyle</key>
    <string>automatic</string>
    <key>manageAppVersionAndBuildNumber</key>
    <false/>
XML
            printf '    <key>method</key>\n    <string>%s</string>\n' "$export_method"
            if [[ -n "$team_id" ]]; then
                printf '    <key>teamID</key>\n    <string>%s</string>\n' "$team_id"
            fi
            printf '</dict>\n</plist>\n'
        } > "$export_options"

        xcodebuild "${project_options[@]}" -configuration Release \
            -destination 'generic/platform=iOS' -derivedDataPath "$build_dir/DerivedData" \
            -archivePath "$archive" -allowProvisioningUpdates ${signing_options[@]+"${signing_options[@]}"} archive
        codesign --verify --deep --strict "$archive/Products/Applications/iWallet.app"
        xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist "$export_options" \
            -exportPath "$export_work_dir/output" -allowProvisioningUpdates

        ipa="$export_work_dir/output/iWallet.ipa"
        unzip -tq "$ipa"
        unzip -Z1 "$ipa" 'Payload/iWallet.app/Info.plist' >/dev/null
        unzip -Z1 "$ipa" 'Payload/iWallet.app/PlugIns/iWalletWidget.appex/Info.plist' >/dev/null
        mkdir -p "$build_dir/export"
        mv "$ipa" "$build_dir/export/iWallet.ipa"
        printf 'IPA written to %s\n' "$build_dir/export/iWallet.ipa"
        ;;
esac
