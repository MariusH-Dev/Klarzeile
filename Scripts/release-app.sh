#!/bin/zsh

set -euo pipefail

project_root="${0:A:h:h}"
app_root="$project_root/.build/Klarzeile.app"
artifact_root="$project_root/.build/release"
info_plist="$project_root/Configuration/Info.plist"
notary_profile="${KLARZEILE_NOTARY_PROFILE:-}"
signing_identity="${KLARZEILE_SIGNING_IDENTITY:-}"

if [[ -z "$signing_identity" ]]; then
    signing_identity="$(
        /usr/bin/security find-identity -v -p codesigning \
            | /usr/bin/sed -n 's/.*"\(Developer ID Application:.*\)"/\1/p' \
            | /usr/bin/head -n 1
    )"
fi

if [[ -z "$signing_identity" ]]; then
    echo "A Developer ID Application certificate is required." >&2
    exit 1
fi

if [[ -z "$notary_profile" ]]; then
    echo "Set KLARZEILE_NOTARY_PROFILE to a notarytool keychain profile." >&2
    echo "See RELEASING.md for the one-time setup." >&2
    exit 1
fi

version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$info_plist")"
archive_name="Klarzeile-$version-arm64.zip"
archive_path="$artifact_root/$archive_name"
checksum_path="$archive_path.sha256"

export KLARZEILE_SIGNING_IDENTITY="$signing_identity"
"$project_root/Scripts/build-app.sh" release

/usr/bin/codesign --verify --deep --strict --verbose=2 "$app_root"
signature_details="$(/usr/bin/codesign -dv --verbose=4 "$app_root" 2>&1)"
if [[ "$signature_details" != *"Authority=Developer ID Application:"* ]]; then
    echo "The app was not signed with a Developer ID Application certificate." >&2
    exit 1
fi

/bin/mkdir -p "$artifact_root"
/bin/rm -f "$archive_path" "$checksum_path"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$app_root" "$archive_path"

/usr/bin/xcrun notarytool submit "$archive_path" \
    --keychain-profile "$notary_profile" \
    --wait
/usr/bin/xcrun stapler staple "$app_root"
/usr/bin/xcrun stapler validate "$app_root"
/usr/sbin/spctl --assess --type execute --verbose=2 "$app_root"

# Recreate the archive so the distributed app contains the stapled ticket.
/bin/rm -f "$archive_path"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$app_root" "$archive_path"

checksum="$(/usr/bin/shasum -a 256 "$archive_path" | /usr/bin/awk '{print $1}')"
print -r -- "$checksum  $archive_name" > "$checksum_path"

echo "Notarized release ready:"
echo "$archive_path"
echo "$checksum_path"
