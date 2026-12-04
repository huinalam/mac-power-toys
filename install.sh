#!/bin/bash
# Install the current main branch for the current macOS user.
set -euo pipefail

fail() {
    echo "Mac Power Toys: $*" >&2
    exit 1
}

install_app() {
    [[ $(uname -s) == Darwin ]] || fail "macOS 14 or later is required."
    [[ $EUID != 0 ]] || fail "Run as your own account without sudo."
    local version
    version=$(sw_vers -productVersion)
    (( ${version%%.*} >= 14 )) || fail "macOS 14 or later is required."

    work=$(mktemp -d "${TMPDIR:-/tmp}/mac-power-toys.XXXXXXXX")
    trap 'rm -rf "$work"' EXIT
    trap 'exit 1' HUP INT TERM
    echo "Downloading Mac Power Toys from GitHub…"
    git clone --depth 1 --branch main https://github.com/huinalam/mac-power-toys.git "$work/source" </dev/null
    (
        cd "$work/source"
        source scripts/xcode-env.sh
        swift --version | awk '/Swift version/ {sub(/^.*Swift version /,""); split($1,v,"."); ok=(v[1]>6 || (v[1]==6 && v[2]>=2))} END {exit !ok}' ||
            fail "Install full Xcode with Swift 6.2 or later and open it once."
        ./scripts/build-app.sh
    ) </dev/null

    local directory="$HOME/Applications"
    mkdir -p "$directory"
    directory=$(cd "$directory" && pwd -P)
    app="$directory/Mac Power Toys.app"
    lock="$directory/.mac-power-toys-install"
    mkdir "$lock" || fail "Another installation or removal may be in progress. Check $lock."
    trap cleanup EXIT
    ditto "$work/source/dist/Mac Power Toys.app" "$lock/new.app"
    codesign --verify --deep --strict "$lock/new.app"

    if [[ -e "$app" || -L "$app" ]]; then
        validate_app
        stop_app
        mv "$app" "$lock/previous.app"
    fi
    mv "$lock/new.app" "$app"
    if ! open "$app"; then
        mv "$app" "$lock/new.app"
        fail "Could not open the installed app."
    fi
    rm -rf "$lock/previous.app"
    echo "Installed $app"
    echo "For window switching, Chrome profiles, keyboard remapping and automatic paste, allow Mac Power Toys in System Settings → Privacy & Security → Accessibility."
}

cleanup() {
    if [[ -d "$lock/previous.app" && ! -e "$app" && ! -L "$app" ]]; then
        mv "$lock/previous.app" "$app"
        open "$app" || true
    fi
    rm -rf "$lock/new.app" "$work"
    rmdir "$lock" || echo "Check the previous installation in $lock." >&2
}

validate_app() {
    [[ -d "$app" && ! -L "$app" && -x "$app/Contents/MacOS/MacPowerToys" ]] &&
        [[ $(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist") == dev.macpowertoys.app ]] ||
        fail "Unexpected file at $app. Please check it manually."
}

stop_app() {
    local executable="$app/Contents/MacOS/MacPowerToys" pid
    for pid in $(pgrep -x MacPowerToys || true); do
        [[ $(ps -ww -p "$pid" -o comm=) == "$executable" ]] || continue
        kill -TERM "$pid" || fail "Please quit Mac Power Toys and try again."
        for _ in {1..50}; do
            kill -0 "$pid" 2>/dev/null || break
            sleep 0.1
        done
        if kill -0 "$pid" 2>/dev/null; then
            fail "Please quit Mac Power Toys and try again."
        fi
    done
}

install_app
