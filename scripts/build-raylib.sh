#!/usr/bin/env bash
# Builds raylib for the web (libraylib.web.a) with Emscripten.
# The raylib version must match the Odin vendor:raylib bindings (VERSION in raylib.odin).
set -euo pipefail
cd "$(dirname "$0")/.."

RAYLIB_VERSION="${RAYLIB_VERSION:-$(grep -m1 '^VERSION ::' "$(odin root)/vendor/raylib/raylib.odin" | sed -E 's/.*"(.*)".*/\1/')}"
SRC=".cache/raylib-$RAYLIB_VERSION"
OUT="build/lib/libraylib.web.a"
export EM_CACHE="${EM_CACHE:-$PWD/.cache/emscripten}"

if [[ -f "$OUT" && "$(cat build/lib/.raylib-version 2>/dev/null)" == "$RAYLIB_VERSION" ]]; then
  echo "raylib $RAYLIB_VERSION (web) already built"; exit 0
fi

if [[ ! -d "$SRC" ]]; then
  git clone --depth 1 --branch "$RAYLIB_VERSION" https://github.com/raysan5/raylib.git "$SRC"
fi

mkdir -p build/lib
make -C "$SRC/src" clean >/dev/null || true
make -C "$SRC/src" PLATFORM=PLATFORM_WEB GRAPHICS=GRAPHICS_API_OPENGL_ES3 -j"$(nproc)" \
  CC=emcc AR=emar RAYLIB_RELEASE_PATH="$PWD/build/lib"
echo "$RAYLIB_VERSION" > build/lib/.raylib-version
echo "built $OUT"
