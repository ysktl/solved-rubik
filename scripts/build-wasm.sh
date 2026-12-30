#!/usr/bin/env bash
# Compiles the Odin game to a wasm object and links it with raylib via
# Emscripten. Output: web/public/engine/{rubik.js,rubik.wasm,odin.js}
set -euo pipefail
cd "$(dirname "$0")/.."
export EM_CACHE="${EM_CACHE:-$PWD/.cache/emscripten}"

./scripts/build-raylib.sh
./scripts/prepare-bindings.sh
OUT=web/public/engine
mkdir -p "$OUT" build

MODE="${1:-release}"
ODIN_FLAGS=(-target:js_wasm32 -build-mode:obj -vet -strict-style
  -collection:vendored=build/vendor -define:RAYLIB_WASM_LIB=env.o -define:RAYGUI_WASM_LIB=env.o)
EMCC_FLAGS=()
if [[ "$MODE" == "debug" ]]; then
  ODIN_FLAGS+=(-debug)
  EMCC_FLAGS+=(-g -sASSERTIONS=1)
else
  ODIN_FLAGS+=(-o:speed)
  EMCC_FLAGS+=(-O2)
fi

odin build src/main_web "${ODIN_FLAGS[@]}" -out:build/game.wasm.o
cp "$(odin root)/core/sys/wasm/js/odin.js" "$OUT/odin.js"

emcc -o "$OUT/rubik.js" build/game.wasm.o build/lib/libraylib.web.a \
  -sUSE_GLFW=3 -sWARN_ON_UNDEFINED_SYMBOLS=0 \
  -sMIN_WEBGL_VERSION=2 -sMAX_WEBGL_VERSION=2 \
  -sALLOW_MEMORY_GROWTH=1 -sSTACK_SIZE=1048576 \
  -sMODULARIZE=1 -sEXPORT_NAME=createRubikEngine -sENVIRONMENT=web \
  -sINVOKE_RUN=0 \
  "${EMCC_FLAGS[@]}"
echo "engine built in $OUT"
