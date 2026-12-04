#!/bin/bash
# Remove only the user-local app bundle. Preferences and history stay on disk.
set -euo pipefail

fail() {
    echo "Mac Power Toys: $*" >&2
    exit 1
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

uninstall_app() {
    [[ $(uname -s) == Darwin ]] || fail "macOS is required."
    [[ $EUID != 0 ]] || fail "Run as your own account without sudo."
    local directory="$HOME/Applications"
    if [[ ! -d "$directory" ]]; then
        echo "Mac Power Toys is not installed in $directory."
        return
    fi
    directory=$(cd "$directory" && pwd -P)
    app="$directory/Mac Power Toys.app"
    lock="$directory/.mac-power-toys-install"
    mkdir "$lock" || fail "Another installation or removal may be in progress. Check $lock."
    trap 'rmdir "$lock"' EXIT
    if [[ ! -e "$app" && ! -L "$app" ]]; then
        echo "Mac Power Toys is not installed in $directory."
        return
    fi
    validate_app
    stop_app
    rm -rf "$app"
    echo "Removed $app. Settings and clipboard history were kept."
}

uninstall_app
