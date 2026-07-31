#!/bin/zsh

set -euo pipefail

project_root="${0:A:h:h}"
configuration="${1:-release}"
case "$configuration" in
    release) xcode_configuration="Release" ;;
    debug) xcode_configuration="Debug" ;;
    *)
        echo "Unsupported configuration: $configuration (expected release or debug)" >&2
        exit 2
        ;;
esac

derived_data="$project_root/.build/XcodeDerivedData"
build_root="$derived_data/Build/Products/$xcode_configuration"
app_root="$project_root/.build/Klarzeile.app"

cd "$project_root"

if ! xcrun --find metallib >/dev/null 2>&1; then
    echo "The Xcode Metal Toolchain is required for Klarzeile's local Gemma model." >&2
    echo "Install it once with: xcodebuild -downloadComponent MetalToolchain" >&2
    exit 1
fi

# MLX's Metal shaders are only produced by Xcode, not by the swift build CLI.
xcodebuild build \
    -scheme Klarzeile \
    -destination "platform=macOS,arch=arm64" \
    -configuration "$xcode_configuration" \
    -derivedDataPath "$derived_data" \
    -disableAutomaticPackageResolution \
    -skipPackagePluginValidation \
    -skipMacroValidation \
    CODE_SIGNING_ALLOWED=NO \
    -quiet

metal_library="$build_root/mlx-swift_Cmlx.bundle/Contents/Resources/default.metallib"
if [[ ! -f "$metal_library" ]]; then
    echo "Build failed to produce the MLX Metal shader library: $metal_library" >&2
    exit 1
fi

/bin/rm -rf "$app_root"
/bin/mkdir -p "$app_root/Contents/MacOS" "$app_root/Contents/Resources"
/bin/cp "$build_root/Klarzeile" "$app_root/Contents/MacOS/Klarzeile"
/bin/cp "$project_root/Configuration/Info.plist" "$app_root/Contents/Info.plist"
/bin/cp "$project_root/Configuration/AppIcon.icns" "$app_root/Contents/Resources/AppIcon.icns"

for bundle in "$build_root"/*.bundle(N); do
    /bin/cp -R "$bundle" "$app_root/Contents/Resources/"
done

licenses_root="$app_root/Contents/Resources/ThirdPartyLicenses"
/bin/mkdir -p "$licenses_root"
for checkout in "$project_root"/.build/checkouts/*(/N); do
    checkout_name="${checkout:t}"
    for notice in "$checkout"/LICENSE*(N) "$checkout"/NOTICE*(N) "$checkout"/COPYING*(N); do
        /bin/cp "$notice" "$licenses_root/$checkout_name-${notice:t}"
    done
done

signing_identity="${KLARZEILE_SIGNING_IDENTITY:-}"
if [[ -z "$signing_identity" ]]; then
    signing_identity="$(
        /usr/bin/security find-identity -v -p codesigning \
            | /usr/bin/sed -n 's/.*"\(Apple Development:.*\)"/\1/p' \
            | /usr/bin/head -n 1
    )"
fi

if [[ -z "$signing_identity" ]]; then
    signing_identity="-"
    echo "No Apple Development identity found; using an ad-hoc signature." >&2
    echo "Accessibility must be granted again after every rebuilt binary." >&2
else
    echo "Signing Klarzeile with: $signing_identity" >&2
fi

codesign_arguments=(--force --deep --sign "$signing_identity")
if [[ "$signing_identity" == "Developer ID Application:"* ]]; then
    codesign_arguments+=(--options runtime --timestamp)
fi

/usr/bin/codesign "${codesign_arguments[@]}" "$app_root"
echo "$app_root"
