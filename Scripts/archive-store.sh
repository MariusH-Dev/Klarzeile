#!/bin/zsh
# Package the existing Store build. Only an explicit --export invokes Xcode.
set -euo pipefail

root="${0:A:h:h}"
output="${KLARZEILE_ARCHIVE_DIR:-$root/.build/archives/macOS}"
archive="$output/Klarzeile.xcarchive"
options_path="$output/ExportOptions.plist"
app_path="Applications/Klarzeile.app"
dsym="$root/.build/XcodeDerivedData/Build/Products/Release/Klarzeile.dSYM"

fail() {
    echo "$*" >&2
    exit 1
}

if [[ -z "${DEVELOPER_DIR:-}" && "$(xcode-select -p)" == /Library/Developer/CommandLineTools && -d /Applications/Xcode.app ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

if [[ "${1:-}" == --export ]]; then
    shift
    flags=()
    if [[ "${1:-}" == --allow-provisioning-updates ]]; then
        flags+=(-allowProvisioningUpdates)
        shift
    fi
    (( $# == 0 )) || fail "Usage: $0 --export [--allow-provisioning-updates]"
    [[ -d "$archive" && -f "$options_path" ]] || fail "Create an archive first with $0"
    [[ ! -e "$output/Export" ]] || fail "Move the existing Export directory before exporting again."
    [[ "$(plutil -extract destination raw "$options_path")" == export ]] || fail "Only local export is supported."
    /usr/bin/codesign --verify --strict --deep "$archive/Products/$app_path"
    /usr/bin/xcodebuild -exportArchive -archivePath "$archive" \
        -exportOptionsPlist "$options_path" -exportPath "$output/Export" "${flags[@]}"
    packages=("$output/Export"/*.pkg(N))
    (( ${#packages} == 1 )) || fail "Expected one signed macOS installer in $output/Export."
    /usr/sbin/pkgutil --check-signature "$packages[1]" >/dev/null
    echo "$packages[1]"
    exit 0
fi
(( $# == 0 )) || fail "Usage: $0 [--export [--allow-provisioning-updates]]"
[[ ! -e "$archive" && ! -e "$options_path" && ! -e "$output/Export" ]] || \
    fail "Keep the previous archive and choose a new KLARZEILE_ARCHIVE_DIR."

source_app="$root/.build/store/Klarzeile.app"
[[ -d "$source_app" && -d "$dsym" ]] || fail "Run make store first (Release app and dSYM required)."
/bin/mkdir -p "$output"
stage="$(/usr/bin/mktemp -d "$output/.archive.XXXXXXXX")"
trap '/bin/rm -rf "$stage"' EXIT

bundle="$stage/Klarzeile.xcarchive"
app="$bundle/Products/$app_path"
symbols="$bundle/dSYMs/Klarzeile.app.dSYM"
/usr/bin/ditto "$source_app" "$app"
/usr/bin/ditto "$dsym" "$symbols"
info="$app/Contents/Info.plist"
resources="$app/Contents/Resources"
executable="$app/Contents/MacOS/Klarzeile"
/usr/bin/codesign --verify --strict --deep "$app"
/usr/bin/codesign -d --xml --entitlements - "$app" >"$stage/entitlements.plist" 2>/dev/null
[[ "$(/usr/libexec/PlistBuddy -c 'Print :com.apple.security.app-sandbox' "$stage/entitlements.plist")" == true ]] || \
    fail "The app is not sandboxed. Run make store."
if /usr/libexec/PlistBuddy -c 'Print :com.apple.security.network.client' "$stage/entitlements.plist" >/dev/null 2>&1; then
    fail "Unexpected outgoing network entitlement in the offline Store build."
fi
python3 "$root/Scripts/prepare-models.py" --mac --check-bundle "$resources/Models"
/usr/bin/cmp -s "$root/Configuration/Info.plist" "$info" || fail "Stale Info.plist. Run make store."
/usr/bin/cmp -s "$root/Configuration/PrivacyInfo.xcprivacy" "$resources/PrivacyInfo.xcprivacy" || \
    fail "Missing or stale privacy manifest. Run make store."
[[ -s "$resources/mlx-swift_Cmlx.bundle/Contents/Resources/default.metallib" && -s "$resources/AppIcon.icns" ]] || \
    fail "Missing MLX shader library or app icon."
[[ -s "$app/Contents/Frameworks/libswiftCompatibilitySpan.dylib" ]] || fail "Missing Swift compatibility library."

# The direct and store builds share DerivedData. Never export an unrelated dSYM.
arm64_uuid() {
    /usr/bin/dwarfdump --uuid "$1" | /usr/bin/awk '$3 == "(arm64)" { print $2 }'
}
uuid="$(arm64_uuid "$executable")"
[[ -n "$uuid" && "$uuid" == "$(arm64_uuid "$symbols")" ]] || fail "dSYM mismatch. Run make store again."

signature="$(/usr/bin/codesign -dv --verbose=2 "$app" 2>&1)"
identity="$(echo "$signature" | /usr/bin/awk -F'Authority=' '/^Authority=/ && !seen++ { print $2 }')"
signed_team="$(echo "$signature" | /usr/bin/awk -F= '/^TeamIdentifier=[A-Z0-9]+$/ { print $2 }')"
team="${KLARZEILE_STORE_TEAM:-${DEVELOPMENT_TEAM:-${TEAM:-$signed_team}}}"
if [[ -n "$team" ]]; then
    [[ "$team" =~ '^[A-Z0-9]{10}$' ]] || fail "Expected a ten-character Apple team ID."
    [[ -z "$signed_team" || "$team" == "$signed_team" ]] || fail "Team ID does not match app signature."
fi

metadata="$bundle/Info.plist"
plutil -create xml1 "$metadata"
plutil -insert ArchiveVersion -integer 2 "$metadata"
plutil -insert CreationDate -date "$(/bin/date -u +%Y-%m-%dT%H:%M:%SZ)" "$metadata"
plutil -insert Name -string Klarzeile "$metadata"
plutil -insert SchemeName -string Klarzeile "$metadata"
plutil -insert ApplicationProperties -dictionary "$metadata"
plutil -insert ApplicationProperties.ApplicationPath -string "$app_path" "$metadata"
plutil -insert ApplicationProperties.Architectures -json '["arm64"]' "$metadata"
for key in CFBundleIdentifier CFBundleShortVersionString CFBundleVersion; do
    plutil -insert "ApplicationProperties.$key" -string "$(plutil -extract "$key" raw "$info")" "$metadata"
done
if [[ -n "$identity" ]]; then
    plutil -insert ApplicationProperties.SigningIdentity -string "$identity" "$metadata"
fi

export_options="$stage/ExportOptions.plist"
plutil -create xml1 "$export_options"
plutil -insert method -string app-store-connect "$export_options"
plutil -insert destination -string export "$export_options"
plutil -insert signingStyle -string automatic "$export_options"
plutil -insert manageAppVersionAndBuildNumber -bool NO "$export_options"
if [[ -n "$team" ]]; then
    plutil -insert ApplicationProperties.Team -string "$team" "$metadata"
    plutil -insert teamID -string "$team" "$export_options"
fi
plutil -lint -s "$metadata" "$export_options"
/bin/mv "$bundle" "$archive"
/bin/mv "$export_options" "$options_path"
echo "$archive"
echo "$options_path"
