#!/bin/bash
# Build, install and preview the Core War macOS screensaver.
# Usage: ./build.sh [--help | --install | --verify | --render | --proto-render | --clean]

set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
SRC="$ROOT/src"
BUILD="$ROOT/build"
BUNDLE="$BUILD/CoreWar.saver"

help() {
cat <<'EOF'
Core War macOS screensaver builder

Usage:
  ./build.sh              Build CoreWar.saver into build/
  ./build.sh --install    Build and install into ~/Library/Screen Savers/
  ./build.sh --render     Render wide (1440x900) and narrow (420x800) previews
                          and generate thumbnail.png / thumbnail@2x.png / icon.icns
  ./build.sh --proto-render
                          A/B regression: render base / xray / crt / both
                          same-seed comparison shots into build/proto/
  ./build.sh --run        Build and launch live preview (pass --fullscreen / --seconds N)
  ./build.sh --verify     Load installed .saver and verify principal class
  ./build.sh --clean      Remove build artifacts
  ./build.sh --help       Show this help

Requirements:
  macOS with Xcode Command Line Tools (clang, ScreenSaver.framework)

Then enable in: System Settings -> Wallpaper -> Screen Saver -> Core War
Defaults: 24 cycles/s, phosphor decay 1800, run-through with key-point freezes
(3.2s hold, 4.5s minimum live gap; kill > scan hit > split > bomb),
CRT scanlines + vignette, folded step digest (repeats merged as xN),
bilingual tactical key-point commentary. Optional principle pause is off by default.
Configuration: click Options to choose warrior set, speed (4-480 cycles/s),
phosphor decay, automatic principle pauses. Press Space to pause / resume.
EOF
}

clean() { rm -rf "$BUILD"; }

build() {
    mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources"
    clang -std=gnu11 -O2 -Wall -Wextra \
        -fobjc-arc -fmodules -bundle \
        -arch arm64 \
        -isysroot "$(xcrun --show-sdk-path)" \
        -framework Cocoa -framework ScreenSaver -framework CoreGraphics -framework Metal \
        "$SRC/mars.c" "$SRC/CoreWarView.m" "$SRC/crt_pass.m" \
        -o "$BUNDLE/Contents/MacOS/Core War"
    cp "$SRC/Info.plist" "$BUNDLE/Contents/Info.plist"
    codesign --force --deep -s - "$BUNDLE" >/dev/null 2>&1 || true
    echo "Built: $BUNDLE"
}

render_preview_only() {
    clang -std=gnu11 -O2 -fobjc-arc -fmodules \
        -isysroot "$(xcrun --show-sdk-path)" \
        -framework Cocoa -framework ScreenSaver -framework CoreGraphics -framework Metal \
        "$SRC/mars.c" "$SRC/CoreWarView.m" "$SRC/crt_pass.m" "$SRC/render_test.m" \
        -o "$BUILD/render_test"
    "$BUILD/render_test" "$BUILD"
}

# System Settings uses Contents/Resources/thumbnail.png as the screensaver
# cover image; without it macOS 26/27 shows a default blue spiral. Also build
# an .icns so Finder shows the same artwork for the .saver file.
make_assets() {
    if [ ! -f "$BUILD/preview.png" ]; then
        render_preview_only
    fi
    local res="$BUNDLE/Contents/Resources"
    local tmp="$BUILD/.thumb-tmp.png"
    mkdir -p "$res"

    sips --resampleWidth 534 "$BUILD/preview.png" --out "$tmp" >/dev/null
    sips -c 324 534 "$tmp" --out "$res/thumbnail@2x.png" >/dev/null
    sips --resampleWidth 267 "$res/thumbnail@2x.png" --out "$res/thumbnail.png" >/dev/null

    local iconset="$BUILD/icon.iconset"
    rm -rf "$iconset"
    mkdir -p "$iconset"
    sips --resampleWidth 1024 "$BUILD/preview.png" --out "$tmp" >/dev/null
    sips -p 1024 1024 --padColor 0C1012 "$tmp" --out "$BUILD/icon-src.png" >/dev/null 2>&1
    local s d
    for s in 16 32 128 256 512; do
        d=$((s * 2))
        sips -z "$s" "$s" "$BUILD/icon-src.png" --out "$iconset/icon_${s}x${s}.png" >/dev/null
        sips -z "$d" "$d" "$BUILD/icon-src.png" --out "$iconset/icon_${s}x${s}@2x.png" >/dev/null
    done
    iconutil -c icns "$iconset" -o "$res/icon.icns"
    rm -f "$tmp"
    codesign --force --deep -s - "$BUNDLE" >/dev/null 2>&1 || true
    echo "Assets: thumbnail.png, thumbnail@2x.png, icon.icns"
}

render() {
    build
    render_preview_only
    make_assets
}

proto_render() {
    clang -std=gnu11 -O2 -Wall -Wextra -fobjc-arc -fmodules \
        -isysroot "$(xcrun --show-sdk-path)" \
        -framework Cocoa -framework ScreenSaver -framework CoreGraphics -framework Metal \
        "$SRC/mars.c" "$SRC/CoreWarView.m" "$SRC/crt_pass.m" "$SRC/proto_render.m" \
        -o "$BUILD/proto_render"
    "$BUILD/proto_render" "$BUILD/proto"
}

# macOS 26/27 caches legacy saver thumbnails in a per-user temp cache and
# never refreshes an entry once created. If the cached tile is Apple's default
# blue spiral (from an install before thumbnail.png existed), replace only
# those stale entries with the real screenshot thumbnail.
refresh_host_thumbnail_cache() {
    local swirl="b175e3e2500707860fe6b5ccd827a88a4be17ddc1610907bc399499c0f770e39"
    local cache="${TMPDIR%/T}/C/com.apple.wallpaper.extension.legacy/com.apple.wallpaper.legacy.thumbnails"
    [ -d "$cache" ] || return 0
    local f h updated=0
    for f in "$cache"/*.png; do
        [ -f "$f" ] || continue
        h="$(shasum -a 256 "$f" | awk '{print $1}')"
        if [ "$h" = "$swirl" ]; then
            sips -z 130 214 "$HOME/Library/Screen Savers/CoreWar.saver/Contents/Resources/thumbnail.png" --out "$f" >/dev/null
            updated=$((updated + 1))
        fi
    done
    if [ "$updated" -gt 0 ]; then
        killall WallpaperLegacyExtension legacyScreenSaver 2>/dev/null || true
        echo "Refreshed $updated stale blue-spiral thumbnail cache entries"
    fi
}

verify() {
    clang -std=gnu11 -O2 -fobjc-arc -fmodules \
        -isysroot "$(xcrun --show-sdk-path)" \
        -framework Cocoa -framework ScreenSaver \
        "$SRC/verify.m" -o "$BUILD/verify"
    "$BUILD/verify" "$HOME/Library/Screen Savers/CoreWar.saver"
}

run_preview() {
    build
    clang -std=gnu11 -O2 -Wall -Wextra -fobjc-arc -fmodules \
        -isysroot "$(xcrun --show-sdk-path)" \
        -framework Cocoa -framework ScreenSaver -framework CoreGraphics -framework Metal \
        "$SRC/mars.c" "$SRC/CoreWarView.m" "$SRC/crt_pass.m" "$SRC/live_preview.m" \
        -o "$BUILD/live_preview"
    shift || true
    "$BUILD/live_preview" "$@"
}

case "${1:-}" in
    --help|-h) help ;;
    --verify)  verify ;;
    --clean)   clean ;;
    --install) build; make_assets; mkdir -p "$HOME/Library/Screen Savers"; rm -rf "$HOME/Library/Screen Savers/CoreWar.saver"; cp -R "$BUNDLE" "$HOME/Library/Screen Savers/CoreWar.saver"; codesign --force --deep -s - "$HOME/Library/Screen Savers/CoreWar.saver" >/dev/null 2>&1 || true; refresh_host_thumbnail_cache; echo "Installed: $HOME/Library/Screen Savers/CoreWar.saver" ;;
    --render)  render ;;
    --proto-render) proto_render ;;
    --run)     run_preview "$@" ;;
    "")        build ;;
    *)         echo "Unknown option: $1" >&2; help; exit 2 ;;
esac
