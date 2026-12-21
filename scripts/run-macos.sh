#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
app="$root/dist/macos/AirTools.app"
mode="${1:-}"
identity="${AIRTOOLS_MAC_SIGN_IDENTITY:--}"
manifest="Contents/Resources/build-id"

case "$mode" in
    ''|--build-only|--open-only|--test) ;;
    *) printf 'Usage: bash scripts/run-macos.sh [--build-only|--open-only|--test]\n' >&2; exit 2 ;;
esac

if [[ "$mode" == --open-only ]]; then
    if [[ ! -x "$app/Contents/MacOS/AirTools" ]]; then
        printf 'Build AirTools first with bash scripts/run-macos.sh.\n' >&2
        exit 1
    fi
    exec /usr/bin/open "$app" --args --show
fi

build_id="$(
    {
        printf '%s\n' "$identity" "$(uname -m)"
        /usr/bin/swiftc --version
        /usr/bin/shasum -a 256 "$root"/src/AirTools.Mac/*.swift "$root/src/AirTools.Mac/Info.plist" "$root/src/AirTools/Assets/AirTools-512.png" "$root/scripts/run-macos.sh"
    } | /usr/bin/shasum -a 256 | /usr/bin/cut -d ' ' -f 1
)"

if [[ "$mode" != --test && -f "$app/$manifest" && "$(cat "$app/$manifest")" == "$build_id" ]] && /usr/bin/codesign --verify --strict "$app"; then
    printf 'Reusing existing AirTools.app\n'
    if [[ "$mode" != --build-only ]]; then exec /usr/bin/open "$app" --args --show; fi
    exit 0
fi

staging="$(mktemp -d "${TMPDIR:-/tmp}/airtools.XXXXXX")"
trap 'rm -rf "$staging"' EXIT
bundle="$staging/AirTools.app"

mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources" "$(dirname "$app")"
/usr/bin/swiftc -O -target "$(uname -m)-apple-macos13.0" "$root"/src/AirTools.Mac/*.swift -o "$bundle/Contents/MacOS/AirTools"
cp "$root/src/AirTools.Mac/Info.plist" "$bundle/Contents/Info.plist"

iconset="$staging/AirTools.iconset"
icon="$root/src/AirTools/Assets/AirTools-512.png"
mkdir "$iconset"
for size in 16 32 128 256 512; do
    /usr/bin/sips -z "$size" "$size" "$icon" --out "$iconset/icon_${size}x${size}.png" >/dev/null
    /usr/bin/sips -z "$((size * 2))" "$((size * 2))" "$icon" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
/usr/bin/iconutil -c icns "$iconset" -o "$bundle/Contents/Resources/AirTools.icns"
printf '%s\n' "$build_id" > "$bundle/$manifest"
/usr/bin/codesign --force --sign "$identity" "$bundle"

case "$mode" in
    --test) "$bundle/Contents/MacOS/AirTools" --self-test ;;
    ''|--build-only)
        if [[ -d "$app" ]]; then
            mv "$app" "$staging/previous.app"
        fi
        if ! mv "$bundle" "$app"; then
            if [[ -d "$staging/previous.app" ]]; then
                mv "$staging/previous.app" "$app"
            fi
            exit 1
        fi
        if [[ "$mode" != --build-only ]]; then
            /usr/bin/open "$app" --args --show
        fi
        ;;
esac
