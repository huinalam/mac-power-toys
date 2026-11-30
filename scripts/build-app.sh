#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/xcode-env.sh
configuration="${1:-release}"
# Persist the developer's choice outside the repository so routine builds use
# the same identity even when started from a fresh shell.
identity_file="$HOME/Library/Application Support/MacPowerToys/signing-identity"
identity="${MPT_SIGNING_IDENTITY:-}"
if [[ -z "$identity" && -f "$identity_file" ]]; then
    identity="$(cat "$identity_file")"
    if [[ -z "$identity" ]]; then
        echo "Empty signing identity in $identity_file" >&2
        exit 1
    fi
fi
if [[ -n "$identity" && "$identity" != "-" ]]; then
    if ! security find-identity -v -p codesigning | awk -v id="$identity" '$2 == id { found=1 } END { exit !found }'; then
        echo "Configured signing identity is unavailable. Check security find-identity -v -p codesigning." >&2
        exit 1
    fi
fi
swift build --build-system xcode -c "$configuration"
bin_path="$(swift build --build-system xcode -c "$configuration" --show-bin-path)"
app_path="$PWD/dist/Mac Power Toys.app"
mkdir -p "$app_path/Contents/MacOS" "$app_path/Contents/Resources"
cp "$bin_path/MacPowerToys" "$app_path/Contents/MacOS/"
cp Resources/Info.plist "$app_path/Contents/Info.plist"
# The Xcode build system's Bundle.module accessor uses the app Resources directory.
for resource in "$bin_path"/*.bundle; do
    [ -d "$resource" ] || continue
    cp -R "$resource" "$app_path/Contents/Resources/"
done
cp LICENSE "$app_path/Contents/Resources/"
cp THIRD_PARTY_NOTICES.md "$app_path/Contents/Resources/"
codesign --force --deep --sign "${identity:--}" "$app_path"
codesign --verify --deep --strict "$app_path"
printf 'Built: %s\n' "$app_path"
