#!/bin/bash
set -euo pipefail

cd -- "$(dirname -- "$0")/.."

build_dir="$PWD/build"
app_bundle="$build_dir/CompBar.app"

export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-$PWD/.build/clang-cache}"
swift_build=(swift build --manifest-cache local "$@")
"${swift_build[@]}" --product CompBar
binary_dir="$("${swift_build[@]}" --show-bin-path)"

mkdir -p "$build_dir"
staging_dir="$(mktemp -d "$build_dir/.CompBar.XXXXXX")"
trap 'rm -rf -- "$staging_dir"' EXIT

staged_bundle="$staging_dir/CompBar.app"
mkdir -p "$staged_bundle/Contents/MacOS" "$staged_bundle/Contents/Resources"
install -m 755 "$binary_dir/CompBar" "$staged_bundle/Contents/MacOS/CompBar"
install -m 644 Resources/Info.plist "$staged_bundle/Contents/Info.plist"
install -m 644 LICENSE "$staged_bundle/Contents/Resources/LICENSE"
install -m 644 THIRD_PARTY_NOTICES "$staged_bundle/Contents/Resources/THIRD_PARTY_NOTICES"

# An ad hoc build needs a new privacy grant when its code hash changes.
codesign --force --sign "${COMPBAR_SIGNING_IDENTITY:--}" --timestamp=none "$staged_bundle"
codesign --verify --strict "$staged_bundle"

rm -rf -- "$app_bundle"
mv -- "$staged_bundle" "$app_bundle"
printf '%s\n' "$app_bundle"
