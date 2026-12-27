#!/usr/bin/env bash
# Restore the public SDL3 sources from LenoLang history and build Apple Silicon dylibs.
set -euo pipefail

: "${LENOLANG_ROOT:?Set LENOLANG_ROOT to a LenoLang checkout}"
[[ "$(uname -s)" == "Darwin" ]] || { echo "This builder requires macOS" >&2; exit 1; }
MACOS_ARCHS="${MACOS_ARCHS:-$(uname -m)}"
case ";$MACOS_ARCHS;" in
  *";arm64;"*) ;;
  *) echo "MACOS_ARCHS must include arm64 (got: $MACOS_ARCHS)" >&2; exit 1 ;;
esac

SOURCE_REF="e2f2571d541a15fed4982f6e4a3022adb643b3d7"
git -C "$LENOLANG_ROOT" fetch --depth 1 origin "$SOURCE_REF"
git -C "$LENOLANG_ROOT" archive FETCH_HEAD build/leno_module/LenoSDL3/src | tar -x -C "$LENOLANG_ROOT"

MODULE_DIR="$LENOLANG_ROOT/build/leno_module/LenoSDL3"
SRC="$MODULE_DIR/src"
BUILD_ROOT="${TMPDIR:-/tmp}/lenomusic-sdl3-universal"
PREFIX="$BUILD_ROOT/prefix"
OUT="$MODULE_DIR/lib/mac"
JOBS="$(sysctl -n hw.ncpu)"

mkdir -p "$BUILD_ROOT" "$PREFIX" "$OUT"

cmake -S "$SRC/sdl3" -B "$BUILD_ROOT/sdl3" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_OSX_ARCHITECTURES="$MACOS_ARCHS" \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=11.0 \
  -DCMAKE_INSTALL_PREFIX="$PREFIX" \
  -DCMAKE_INSTALL_RPATH="@loader_path" \
  -DCMAKE_BUILD_WITH_INSTALL_RPATH=ON \
  -DBUILD_SHARED_LIBS=ON \
  -DSDL_SHARED=ON -DSDL_STATIC=OFF -DSDL_FRAMEWORK=OFF \
  -DSDL_TESTS=OFF -DSDL_EXAMPLES=OFF -DSDL_INSTALL=ON
cmake --build "$BUILD_ROOT/sdl3" --config Release --parallel "$JOBS"
cmake --install "$BUILD_ROOT/sdl3" --prefix "$PREFIX"

cmake -S "$SRC/sdl3_image" -B "$BUILD_ROOT/sdl3_image" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_OSX_ARCHITECTURES="$MACOS_ARCHS" \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=11.0 \
  -DCMAKE_INSTALL_PREFIX="$PREFIX" \
  -DCMAKE_PREFIX_PATH="$PREFIX" \
  -DCMAKE_INSTALL_RPATH="@loader_path" \
  -DCMAKE_BUILD_WITH_INSTALL_RPATH=ON \
  -DBUILD_SHARED_LIBS=ON \
  -DSDL3IMAGE_VENDORED=ON \
  -DSDLIMAGE_AVIF=OFF -DSDLIMAGE_JXL=OFF -DSDLIMAGE_TIF=OFF -DSDLIMAGE_SVG=OFF \
  -DSDLIMAGE_SAMPLES=OFF -DSDLIMAGE_TESTS=OFF
cmake --build "$BUILD_ROOT/sdl3_image" --config Release --parallel "$JOBS"
cmake --install "$BUILD_ROOT/sdl3_image" --prefix "$PREFIX"

cmake -S "$SRC/sdl3_ttf" -B "$BUILD_ROOT/sdl3_ttf" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_OSX_ARCHITECTURES="$MACOS_ARCHS" \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=11.0 \
  -DCMAKE_INSTALL_PREFIX="$PREFIX" \
  -DCMAKE_PREFIX_PATH="$PREFIX" \
  -DCMAKE_INSTALL_RPATH="@loader_path" \
  -DCMAKE_BUILD_WITH_INSTALL_RPATH=ON \
  -DBUILD_SHARED_LIBS=ON \
  -DSDLTTF_VENDORED=ON \
  -DSDLTTF_PLUTOSVG=OFF \
  -DSDLTTF_SAMPLES=OFF -DSDLTTF_TESTS=OFF
cmake --build "$BUILD_ROOT/sdl3_ttf" --config Release --parallel "$JOBS"
cmake --install "$BUILD_ROOT/sdl3_ttf" --prefix "$PREFIX"

find "$PREFIX/lib" -maxdepth 1 -name 'libSDL3*.dylib' -exec cp -a {} "$OUT/" \;

for stem in SDL3 SDL3_image SDL3_ttf; do
  if [[ ! -e "$OUT/lib${stem}.dylib" ]]; then
    actual="$(find "$OUT" -maxdepth 1 -type f -name "lib${stem}*.dylib" | sort | head -n 1)"
    [[ -n "$actual" ]] || { echo "Missing lib${stem} dylib in $PREFIX/lib" >&2; exit 1; }
    ln -s "$(basename "$actual")" "$OUT/lib${stem}.dylib"
  fi
  ln -sfn "lib${stem}.dylib" "$OUT/${stem}.dylib"
done

for lib in SDL3.dylib SDL3_image.dylib SDL3_ttf.dylib; do
  [[ -e "$OUT/$lib" ]] || { echo "Missing $OUT/$lib" >&2; exit 1; }
  if ! otool -l "$OUT/$lib" | grep -q '@loader_path'; then
    install_name_tool -add_rpath '@loader_path' "$OUT/$lib"
  fi
  echo "=== $lib ==="
  file "$OUT/$lib"
  otool -L "$OUT/$lib"
done

python3 - "$MODULE_DIR/leno.toml" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1])
s = p.read_text()

def add_mac(section, line):
    global s
    start = s.find(section)
    if start < 0:
        s = s.rstrip() + "\n\n" + section + "\n" + line + "\n"
        return
    next_section = s.find("\n[", start + len(section))
    if next_section < 0:
        next_section = len(s)
    block = s[start:next_section]
    if "mac" not in [ln.split("=",1)[0].strip() for ln in block.splitlines() if "=" in ln]:
        block = block.rstrip() + "\n" + line + "\n"
        s = s[:start] + block + s[next_section:]

add_mac("[native-libs.sdl3]", 'mac   = "lib/mac/SDL3.dylib"')
add_mac("[native-libs.sdl3_ttf]", 'mac   = "lib/mac/SDL3_ttf.dylib"')
add_mac("[native-libs.sdl3_native]", 'mac   = "lib/mac/sdl3_native.dylib"')
add_mac("[native-libs.sdl3_image]", 'mac   = "lib/mac/SDL3_image.dylib"')
p.write_text(s)
PY

echo "Built SDL3, SDL3_image and SDL3_ttf for architectures $MACOS_ARCHS in $OUT"
