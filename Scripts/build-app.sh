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
variant="${2:-direct}"
build_settings=()
case "$variant" in
    direct) ;;
    store)
        python3 "$project_root/Scripts/prepare-models.py" --mac
        app_root="$project_root/.build/store/Klarzeile.app"
        build_settings+=('SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) KLARZEILE_STORE')
        ;;
    *)
        echo "Unsupported variant: $variant (expected direct or store)" >&2
        exit 2
        ;;
esac

cd "$project_root"

if [[ -z "${DEVELOPER_DIR:-}" && "$(xcode-select -p)" == /Library/Developer/CommandLineTools && -d /Applications/Xcode.app ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

if ! xcrun --find metallib >/dev/null 2>&1; then
    echo "The Xcode Metal Toolchain is required for Klarzeile's local Gemma model." >&2
    echo "Install it once with: xcodebuild -downloadComponent MetalToolchain" >&2
    exit 1
fi

# Use the actual SDK and the deployment target separately. For SwiftPM
# executables the linker can otherwise record the deployment target as SDK.
sdk_version="$(xcrun --sdk macosx --show-sdk-version)"

# Build and package the Metal resource bundle alongside the app executable.
xcodebuild build \
    -scheme Klarzeile \
    -destination "platform=macOS,arch=arm64" \
    -configuration "$xcode_configuration" \
    -derivedDataPath "$derived_data" \
    -disableAutomaticPackageResolution \
    -skipPackagePluginValidation \
    -skipMacroValidation \
    "OTHER_LDFLAGS=\$(inherited) -Xlinker -platform_version -Xlinker macos -Xlinker \$(MACOSX_DEPLOYMENT_TARGET) -Xlinker $sdk_version" \
    CODE_SIGNING_ALLOWED=NO \
    'LD_RUNPATH_SEARCH_PATHS=$(inherited) @executable_path/../Frameworks' \
    "${build_settings[@]}" \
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
/bin/cp "$project_root/Configuration/PrivacyInfo.xcprivacy" "$app_root/Contents/Resources/"

for bundle in "$build_root"/*.bundle(N); do
    /usr/bin/ditto "$bundle" "$app_root/Contents/Resources/${bundle:t}"
done

if [[ "$variant" == store ]]; then
    resources="$app_root/Contents/Resources"
    for group in Shared Mac; do
        /usr/bin/ditto --noextattr --norsrc "$project_root/.build/BundledModels/$group/Models" "$resources/Models"
        /usr/bin/ditto "$project_root/Assets/ModelLicenses/$group" "$resources/ModelLicenses/$group"
    done
    # Ensure all users of the installed app can read its bundled weights.
    /bin/chmod -R a+rX "$resources/Models"
fi

licenses_root="$app_root/Contents/Resources/ThirdPartyLicenses"
/bin/mkdir -p "$licenses_root"
# Xcode and SwiftPM use different checkout roots. Prefer the packages Xcode built.
checkouts="$derived_data/SourcePackages/checkouts"
if [[ ! -d "$checkouts" ]]; then
    checkouts="$project_root/.build/checkouts"
fi
for checkout in "$checkouts"/*(/N); do
    checkout_name="${checkout:t}"
    for notice in "$checkout"/{LICENSE,NOTICE,COPYING,ACKNOWLEDGMENTS}*(.N); do
        /bin/cp "$notice" "$licenses_root/$checkout_name-${notice:t}"
    done
done
# Xcode can link the vendored grammar engine through MLXHuggingFace.
xgrammar="$checkouts/mlx-swift-lm/Libraries/MLXCXGrammar/xgrammar"
if [[ -d "$xgrammar" ]]; then
    /bin/cp "$xgrammar/LICENSE" "$licenses_root/xgrammar-LICENSE"
    /bin/cp "$xgrammar/NOTICE" "$licenses_root/xgrammar-NOTICE"
fi
if [[ ! -f "$licenses_root/mlx-swift-LICENSE" || ! -f "$licenses_root/argmax-oss-swift-LICENSE" ]]; then
    echo "Missing third-party license files in $checkouts" >&2
    exit 1
fi

signing_identity="${KLARZEILE_SIGNING_IDENTITY:-}"
if [[ -z "$signing_identity" ]]; then
    # Match the certificate by fingerprint. The name rendered by security
    # can use a different encoding for non-ASCII characters than codesign.
    signing_identity="$(
        /usr/bin/security find-identity -v -p codesigning \
            | /usr/bin/awk '/"Apple Development:/ && !seen++ { print $2 }'
    )"
fi

if [[ -z "$signing_identity" ]]; then
    signing_identity="-"
    echo "No Apple Development identity found; using an ad-hoc signature." >&2
    if [[ "$variant" == direct ]]; then
        echo "Accessibility must be granted again after every rebuilt binary." >&2
    fi
else
    echo "Signing Klarzeile ($variant)." >&2
fi

# SwiftPM builds an executable, so we must embed its back-deployment libraries.
# Sign nested code before the outer bundle, without the app's entitlements.
frameworks="$app_root/Contents/Frameworks"
/bin/mkdir -p "$frameworks"
xcrun swift-stdlib-tool --copy --platform macosx \
    --scan-executable "$app_root/Contents/MacOS/Klarzeile" --destination "$frameworks"
codesign_arguments=(--force --sign "$signing_identity")
if [[ "$signing_identity" == "Developer ID Application:"* ]]; then
    codesign_arguments+=(--timestamp)
fi
for library in "$frameworks"/*.dylib(N); do
    # The executable ships only on arm64. Swift's compatibility libraries
    # may also contain x86_64 and arm64e, which must not ship in this bundle.
    if [[ "$(lipo -archs "$library")" != arm64 ]]; then
        xcrun lipo "$library" -thin arm64 -output "$library.arm64"
        /bin/mv "$library.arm64" "$library"
    fi
    /usr/bin/codesign "${codesign_arguments[@]}" "$library"
done
if [[ "$variant" == store ]]; then
    codesign_arguments+=(--options runtime --entitlements "$project_root/Configuration/Store.entitlements")
elif [[ "$signing_identity" == "Developer ID Application:"* ]]; then
    codesign_arguments+=(--options runtime --entitlements "$project_root/Configuration/DeveloperID.entitlements")
fi

/usr/bin/codesign "${codesign_arguments[@]}" "$app_root"
/usr/bin/codesign --verify --deep --strict "$app_root"
echo "$app_root"
