#!/usr/bin/env bash
set -euo pipefail
if [[ "$OSTYPE" == msys* ]]; then export PATH="/usr/bin:$PATH"; fi
root=$(cd "$(dirname "$0")" && pwd)
project="$root/godot-hunter-lab"

fail() { echo "Play: $*" >&2; exit 1; }
compatible() {
    local version
    version=$("$1" --version 2>/dev/null) || return 1
    [[ "$version" == 4.8.stable* || "$version" == 4.8.*.stable* ]]
}

# Published by godotengine/godot-builds (4.8-stable/SHA512-SUMS.txt).
# Keep binaries outside the checkout and unpack only a verified release.
fetch_engine() (
    local url archive expected actual stage
    url=https://github.com/godotengine/godot-builds/releases/download/4.8-stable
    archive="Godot_v4.8-stable_$platform.zip"
    expected=$(awk -v name="$archive" '$2 == name {print $1}' "$root/tools/godot-4.8.sha512")
    [[ ${#expected} == 128 ]] || fail "Missing checksum: $archive"
    mkdir -p "$cache"
    stage=$(mktemp -d "$cache/download.XXXXXXXX")
    trap 'rm -rf "$stage"' EXIT
    echo "Downloading $archive from Godot's official GitHub releases..."
    curl -fL --proto '=https' --connect-timeout 15 --retry 2 -o "$stage/engine.zip" "$url/$archive" ||
        fail "Download failed. Set GODOT_BIN to an installed Godot 4.8 executable."
    if command -v sha512sum >/dev/null; then
        actual=$(sha512sum < "$stage/engine.zip")
    else
        actual=$(shasum -a 512 < "$stage/engine.zip")
    fi
    [[ "${actual%% *}" == "$expected" ]] || fail "Invalid SHA-512 for $archive. Not starting."
    mkdir "$stage/engine"
    case "$platform" in
        macos*) ditto -x -k "$stage/engine.zip" "$stage/engine" ;;
        win*) (cd "$stage/engine" && tar.exe -xf ../engine.zip) ;;
        *) unzip -q "$stage/engine.zip" -d "$stage/engine" ;;
    esac
    [[ -f "$stage/engine/$executable" ]] || fail "Missing $executable in $archive"
    mv "$stage/engine" "$install"
)

engine=${GODOT_BIN:-}
if [[ -z "$engine" ]]; then
    for candidate in godot4 godot /Applications/Godot.app/Contents/MacOS/Godot \
        "$HOME/Applications/Godot.app/Contents/MacOS/Godot" "$HOME/Documents/games/Godot.app/Contents/MacOS/Godot"; do
        if compatible "$candidate"; then
            engine=$candidate
            break
        fi
    done
fi
if [[ -z "$engine" ]]; then
    case "$(uname -s):$(uname -m)" in
        Darwin:arm64) platform=macos.arm64 ;;
        Darwin:x86_64) platform=macos.x86_64 ;;
        Linux:x86_64) platform=linux.x86_64 ;;
        Linux:aarch64|Linux:arm64) platform=linux.arm64 ;;
        MINGW*:x86_64|MSYS*:x86_64) platform=win64.exe ;;
        MINGW*:aarch64|MSYS*:aarch64) platform=windows_arm64.exe ;;
        *) fail "No automatic download for this platform. Set GODOT_BIN to Godot 4.8." ;;
    esac
    case "$platform" in
        macos*) executable=Godot.app/Contents/MacOS/Godot ;;
        win*) executable="Godot_v4.8-stable_${platform%.exe}_console.exe" ;;
        *) executable="Godot_v4.8-stable_$platform" ;;
    esac
    cache="${XDG_CACHE_HOME:-$HOME/.cache}/mh-hunter-lab"
    install="$cache/4.8-stable-$platform"
    engine="$install/$executable"
    if [[ ! -d "$install" ]]; then fetch_engine; fi
fi
compatible "$engine" || fail "Cannot run Godot 4.8 at $engine. See README.md."

# --import also refreshes the class cache after pulling new scripts. Godot
# can report a script error with exit code 0, so inspect its output as well.
echo "Preparing training field..."
log=$(mktemp)
trap 'rm -f "$log"' EXIT
if ! "$engine" --headless --path "$project" --import >"$log" 2>&1 || grep -q 'ERROR:' "$log"; then
    cat "$log" >&2
    fail "Godot import failed."
fi
[[ -s "$project/.godot/global_script_class_cache.cfg" ]] || fail "Godot did not import the project."
echo "Q: draw   Hold J: charge   R: reset   Esc: menu"
"$engine" --path "$project" "$@"
