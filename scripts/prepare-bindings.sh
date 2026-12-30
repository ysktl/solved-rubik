#!/usr/bin/env bash
# Copies Odin's vendor:raylib bindings into build/vendor/raylib and makes sure
# the wasm targets import from RAYLIB_WASM_LIB. Some Odin packages (e.g. nixpkgs)
# patch raylib.odin to always link "system:raylib", which breaks wasm builds.
set -euo pipefail
cd "$(dirname "$0")/.."
SRC="$(odin root)/vendor/raylib"
DST=build/vendor/raylib
rm -rf "$DST"; mkdir -p "$DST"
cp -r "$SRC"/*.odin "$SRC"/rlgl "$DST"/
chmod -R u+w "$DST"
python3 - "$DST/raylib.odin" "$DST/raygui.odin" <<'PY'
import re, sys
for path in sys.argv[1:]:
    s = open(path).read()
    name = "raygui" if path.endswith("raygui.odin") else "raylib"
    const = "RAYGUI_WASM_LIB" if name == "raygui" else "RAYLIB_WASM_LIB"
    plain = f'foreign import lib "system:{name}"\n'
    if plain in s and "wasm32" not in s.split(plain)[0][-400:]:
        if const not in s:
            s = s.replace(plain, f'{const} :: #config({const}, "env.o")\n' + plain, 1)
        s = s.replace(plain,
            "when ODIN_ARCH == .wasm32 || ODIN_ARCH == .wasm64p32 {\n"
            f"\tforeign import lib {{ {const} }}\n"
            "} else {\n"
            f"\t{plain.strip()}\n"
            "}\n", 1)
    open(path, "w").write(s)
PY
echo "bindings ready in $DST"
