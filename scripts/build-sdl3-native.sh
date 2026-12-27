#!/usr/bin/env bash
# Build the platform-native CPU helpers consumed by LenoSDL3.
set -euo pipefail

: "${LENOLANG_ROOT:?Set LENOLANG_ROOT to a LenoLang checkout}"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
MODULE_DIR="$LENOLANG_ROOT/build/leno_module/LenoSDL3"
SRC="$SCRIPT_DIR/macos/sdl3_native.c"
CORE="$MODULE_DIR/lib/sdl_core.leno"

[ -f "$SRC" ] || { echo "Missing source: $SRC" >&2; exit 1; }
[ -f "$CORE" ] || { echo "Missing LenoSDL3 module: $MODULE_DIR" >&2; exit 1; }

OS="$(uname -s)"
case "$OS" in
  Darwin)
    mkdir -p "$MODULE_DIR/lib/mac"
    MACOS_ARCHS="${MACOS_ARCHS:-$(uname -m)}"
    IFS=';' read -r -a ARCHES <<< "$MACOS_ARCHS"
    ARCH_FLAGS=()
    for arch in "${ARCHES[@]}"; do ARCH_FLAGS+=(-arch "$arch"); done
    clang -dynamiclib -O2 -fPIC -mmacosx-version-min=11.0 "${ARCH_FLAGS[@]}" -o "$MODULE_DIR/lib/mac/sdl3_native.dylib" "$SRC" -lm
    python3 - "$CORE" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1])
s = p.read_text()
old = '''    if _os() == "android" { return "android/" + abiDir() + "/lib" + base + ".so" }
    return "linux/" + base + ".so"'''
new = '''    if _os() == "android" { return "android/" + abiDir() + "/lib" + base + ".so" }
    if _os() == "macos" { return "mac/" + base + ".dylib" }
    return "linux/" + base + ".so"'''
if old not in s:
    raise SystemExit("Could not patch sdl_core.libPath: expected source pattern not found")
s = s.replace(old, new, 1)
old = '''    if _os() == "android" { return "lib" + base + ".so" }
    return base + ".so"'''
new = '''    if _os() == "android" { return "lib" + base + ".so" }
    if _os() == "macos" { return base + ".dylib" }
    return base + ".so"'''
if old not in s:
    raise SystemExit("Could not patch sdl_core.libBare: expected source pattern not found")
s = s.replace(old, new, 1)
p.write_text(s)
PY
    echo "Built $MODULE_DIR/lib/mac/sdl3_native.dylib"
    ;;
  Linux)
    mkdir -p "$MODULE_DIR/lib/linux"
    cc -shared -fPIC -O2 -o "$MODULE_DIR/lib/linux/sdl3_native.so" "$SRC" -lm
    echo "Built $MODULE_DIR/lib/linux/sdl3_native.so"
    ;;
  *)
    echo "Unsupported build host: $OS" >&2
    exit 1
    ;;
esac
