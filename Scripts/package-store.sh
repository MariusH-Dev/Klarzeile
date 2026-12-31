#!/bin/zsh

set -euo pipefail

project_root="${0:A:h:h}"
store_root="$project_root/.build/store"
profile="${KLARZEILE_STORE_PROFILE:?Set KLARZEILE_STORE_PROFILE to a Mac App Store distribution profile}"
app_identity="${KLARZEILE_STORE_IDENTITY:?Set KLARZEILE_STORE_IDENTITY to your Apple Distribution identity}"
installer_identity="${KLARZEILE_INSTALLER_IDENTITY:?Set KLARZEILE_INSTALLER_IDENTITY to your Mac Installer Distribution identity}"

if [[ ! -r "$profile" || "$app_identity" != "Apple Distribution:"* || "$installer_identity" != "3rd Party Mac Developer Installer:"* ]]; then
    echo "Expected a readable provisioning profile and both distribution certificate names. See STORE.md." >&2
    exit 2
fi

/bin/mkdir -p "$store_root"
staging="$(/usr/bin/mktemp -d "$store_root/signing.XXXXXXXX")"
trap '/bin/rm -rf "$staging"' EXIT

# TestFlight requires a provisioned build. Reject development or Developer ID
# profiles and never import private keys into the build directory.
app="$staging/Klarzeile.app"
plist="$staging/profile.plist"
entitlements="$staging/Store.entitlements"
bundle_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$project_root/Configuration/Info.plist")"
/usr/bin/security cms -D -i "$profile" -o "$plist"
team="$(/usr/libexec/PlistBuddy -c 'Print :TeamIdentifier:0' "$plist")"
app_id="$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:com.apple.application-identifier' "$plist")"
if [[ "$app_id" != "$team.$bundle_id" || "$app_identity" != *"($team)" || "$installer_identity" != *"($team)" ]] ||
   /usr/libexec/PlistBuddy -c 'Print :ProvisionedDevices' "$plist" &>/dev/null ||
   /usr/libexec/PlistBuddy -c 'Print :ProvisionsAllDevices' "$plist" &>/dev/null; then
    echo "Use a Mac App Store profile for $bundle_id and matching distribution certificates." >&2
    exit 1
fi

KLARZEILE_SIGNING_IDENTITY=- "$project_root/Scripts/build-app.sh" release store
/usr/bin/ditto "$store_root/Klarzeile.app" "$app"
/bin/cp "$profile" "$app/Contents/embedded.provisionprofile"
/bin/cp "$project_root/Configuration/Store.entitlements" "$entitlements"
/usr/libexec/PlistBuddy -c "Add :com.apple.application-identifier string $app_id" "$entitlements"
/usr/libexec/PlistBuddy -c "Add :com.apple.developer.team-identifier string $team" "$entitlements"
for library in "$app/Contents/Frameworks"/*.dylib(N); do
    /usr/bin/codesign --force --sign "$app_identity" "$library"
done
/usr/bin/codesign --force --options runtime --sign "$app_identity" --entitlements "$entitlements" "$app"
/usr/bin/codesign --verify --strict --deep "$app"

version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")"
build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$app/Contents/Info.plist")"
package="$store_root/Klarzeile-$version-$build.pkg"
/usr/bin/productbuild --sign "$installer_identity" --component "$app" /Applications "$staging/Klarzeile.pkg"
/usr/sbin/pkgutil --check-signature "$staging/Klarzeile.pkg"
/bin/mv "$staging/Klarzeile.pkg" "$package"
echo "$package"
