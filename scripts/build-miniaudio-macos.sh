#!/usr/bin/env bash
# Restore and build LenoMusic's miniaudio backend for Apple Silicon.
set -euo pipefail

: "${LENOLANG_ROOT:?Set LENOLANG_ROOT to a LenoLang checkout}"
[[ "$(uname -s)" == "Darwin" ]] || { echo "This builder requires macOS" >&2; exit 1; }

SOURCE_REF="e2f2571d541a15fed4982f6e4a3022adb643b3d7"
git -C "$LENOLANG_ROOT" fetch --depth 1 origin "$SOURCE_REF"
git -C "$LENOLANG_ROOT" archive FETCH_HEAD build/leno_module/LenoMusic/src | tar -x -C "$LENOLANG_ROOT"

MODULE_DIR="$LENOLANG_ROOT/build/leno_module/LenoMusic"
SRC="$MODULE_DIR/src/miniaudio_dll.c"
OUT="$MODULE_DIR/lib/mac"
CORE="$MODULE_DIR/lib/music_core.leno"
MANIFEST="$MODULE_DIR/leno.toml"

[ -f "$SRC" ] || { echo "Missing historical miniaudio source: $SRC" >&2; exit 1; }
mkdir -p "$OUT"

MACOS_ARCHS="${MACOS_ARCHS:-$(uname -m)}"
IFS=';' read -r -a ARCHES <<< "$MACOS_ARCHS"
ARCH_FLAGS=()
for arch in "${ARCHES[@]}"; do ARCH_FLAGS+=(-arch "$arch"); done

clang -dynamiclib -O2 -fPIC -fvisibility=hidden -mmacosx-version-min=11.0 "${ARCH_FLAGS[@]}" \
  -o "$OUT/miniaudio.dylib" "$SRC" \
  -framework CoreAudio -framework AudioToolbox -framework AudioUnit -framework CoreFoundation \
  -lm -pthread

file "$OUT/miniaudio.dylib"

python3 - "$CORE" "$MANIFEST" <<'PY'
import pathlib, sys

core = pathlib.Path(sys.argv[1])
s = core.read_text()
old = '''    if _os() == "android" { return "android/" + abi_dir() + "/libminiaudio.so" }
    return "linux/miniaudio.so"'''
new = '''    if _os() == "android" { return "android/" + abi_dir() + "/libminiaudio.so" }
    if _os() == "macos" { return "mac/miniaudio.dylib" }
    return "linux/miniaudio.so"'''
if old not in s:
    raise SystemExit("Could not patch music_core.rel_path(): source pattern not found")
s = s.replace(old, new, 1)

old = '''    if _os() == "android" { return "libminiaudio.so" }
    return "miniaudio.so"'''
new = '''    if _os() == "android" { return "libminiaudio.so" }
    if _os() == "macos" { return "miniaudio.dylib" }
    return "miniaudio.so"'''
if old not in s:
    raise SystemExit("Could not patch music_core.bare_name(): source pattern not found")
core.write_text(s.replace(old, new, 1))

manifest = pathlib.Path(sys.argv[2])
m = manifest.read_text()
old = '''[native-libs.miniaudio]
win   = "lib/win/miniaudio.dll"
linux = "lib/linux/miniaudio.so"'''
new = '''[native-libs.miniaudio]
win   = "lib/win/miniaudio.dll"
linux = "lib/linux/miniaudio.so"
mac   = "lib/mac/miniaudio.dylib"'''
if old not in m:
    raise SystemExit("Could not patch LenoMusic native-libs manifest")
manifest.write_text(m.replace(old, new, 1))
PY

echo "Built macOS miniaudio backend: $OUT/miniaudio.dylib"
