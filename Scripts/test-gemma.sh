#!/bin/zsh
set -euo pipefail

cd "${0:A:h:h}"
swift build --build-tests --disable-automatic-resolution

# MLX looks beside the binary when the Swift Testing host cannot see the
# SwiftPM resource bundle. Keep the link inside generated test products.
test_dir=".build/debug/KlarzeileTests.xctest/Contents/MacOS"
shader="mlx-swift_Cmlx.bundle/Contents/Resources/default.metallib"
library=".build/debug/$shader"
if [[ ! -s "$library" ]]; then
    library=".build/Klarzeile.app/Contents/Resources/$shader"
fi
if [[ ! -s "$library" || ! -d "$test_dir" ]]; then
    echo "Missing Metal shaders or test bundle. Run make app with full Xcode first." >&2
    exit 1
fi

link="$test_dir/mlx.metallib"
if [[ ! -e "$link" ]]; then
    ln -s "${library:A}" "$link"
    trap 'unlink "$link"' EXIT
fi
KLARZEILE_TEST_GEMMA=1 swift test --skip-build --filter LocalEnhancementServiceTests
