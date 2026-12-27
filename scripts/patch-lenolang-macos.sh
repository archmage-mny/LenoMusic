#!/usr/bin/env bash
# Apply macOS-only fallbacks to the LenoLang modules used by LenoMusic.
set -euo pipefail

: "${LENOLANG_ROOT:?Set LENOLANG_ROOT to a LenoLang checkout}"

IMAGE_REF="319b38851148475f0502cc14a71fb91373a7b542"
CRYPTO_REF="39123057409c41a853b4007c77372d346eeff56d"

git -C "$LENOLANG_ROOT" fetch origin "$IMAGE_REF"
git -C "$LENOLANG_ROOT" archive FETCH_HEAD \
  build/leno_module/LenoImage/lib/image_scale.leno \
  build/leno_module/LenoImage/lib/image_geom.leno | tar -x -C "$LENOLANG_ROOT"

IMAGE_LIB="$LENOLANG_ROOT/build/leno_module/LenoImage/lib"
cp "$IMAGE_LIB/image_scale.leno" "$IMAGE_LIB/image_scale_macos.leno"
cp "$IMAGE_LIB/image_geom.leno" "$IMAGE_LIB/image_geom_macos.leno"

git -C "$LENOLANG_ROOT" fetch origin "$CRYPTO_REF"
git -C "$LENOLANG_ROOT" archive FETCH_HEAD build/leno_module/LenoCrypto/lib | tar -x -C "$LENOLANG_ROOT"

python3 - "$LENOLANG_ROOT" <<'PY'
import pathlib, sys

root = pathlib.Path(sys.argv[1])
mods = root / "build/leno_module"

# LenoImage: keep the current Image type and public API, but route the operations
# used by SDL image scaling through the old pure-Leno algorithms on macOS.
image = mods / "LenoImage/lib/Image.leno"
s = image.read_text()
needle = 'import "image_native.leno" as nv'
if needle not in s:
    raise SystemExit("LenoImage Image.leno: native import anchor not found")
if 'image_scale_macos.leno' not in s:
    s = s.replace(needle, needle + '\nimport "image_scale_macos.leno" as scaleMac\nimport "image_geom_macos.leno" as geomMac', 1)

needle = '''    if mode != MODE_BOX and mode != MODE_BILINEAR and mode != MODE_NEAREST {
        throw "resize: 未知采样方式 mode=" + _str(mode) + "（0=BOX / 1=BILINEAR / 2=NEAREST）"
    }'''
replace = needle + '''
    if _os() == "macos" { return scaleMac.resize(src, dw, dh, mode) }'''
if needle not in s:
    raise SystemExit("LenoImage Image.leno: resize anchor not found")
s = s.replace(needle, replace, 1)

needle = '''    if w <= 0 or h <= 0 { throw "crop: 宽高必须 > 0" }
    return _img(w, h, nv.crop(src.px, src.w, src.h, x, y, w, h))'''
replace = '''    if w <= 0 or h <= 0 { throw "crop: 宽高必须 > 0" }
    if _os() == "macos" { return geomMac.crop(src, x, y, w, h) }
    return _img(w, h, nv.crop(src.px, src.w, src.h, x, y, w, h))'''
if needle not in s:
    raise SystemExit("LenoImage Image.leno: crop anchor not found")
s = s.replace(needle, replace, 1)

replacements = {
'''export func flipH(Image src): Image { return _img(src.w, src.h, nv.flip_h(src.px, src.w, src.h)) }''':
'''export func flipH(Image src): Image {
    if _os() == "macos" { return geomMac.flipH(src) }
    return _img(src.w, src.h, nv.flip_h(src.px, src.w, src.h))
}''',
'''export func flipV(Image src): Image { return _img(src.w, src.h, nv.flip_v(src.px, src.w, src.h)) }''':
'''export func flipV(Image src): Image {
    if _os() == "macos" { return geomMac.flipV(src) }
    return _img(src.w, src.h, nv.flip_v(src.px, src.w, src.h))
}''',
'''export func rotate90(Image src): Image { return _img(src.h, src.w, nv.rot90(src.px, src.w, src.h)) }''':
'''export func rotate90(Image src): Image {
    if _os() == "macos" { return geomMac.rotate90(src) }
    return _img(src.h, src.w, nv.rot90(src.px, src.w, src.h))
}''',
'''export func rotate180(Image src): Image { return _img(src.w, src.h, nv.rot180(src.px, src.w, src.h)) }''':
'''export func rotate180(Image src): Image {
    if _os() == "macos" { return geomMac.rotate180(src) }
    return _img(src.w, src.h, nv.rot180(src.px, src.w, src.h))
}''',
'''export func rotate270(Image src): Image { return _img(src.h, src.w, nv.rot270(src.px, src.w, src.h)) }''':
'''export func rotate270(Image src): Image {
    if _os() == "macos" { return geomMac.rotate270(src) }
    return _img(src.h, src.w, nv.rot270(src.px, src.w, src.h))
}'''
}
for old, new in replacements.items():
    if old not in s:
        raise SystemExit("LenoImage Image.leno: geometry anchor not found: " + old.splitlines()[0])
    s = s.replace(old, new, 1)
image.write_text(s)

# LenoWeb: use the system libcurl on macOS, with Homebrew locations as fallbacks.
web = mods / "LenoWeb/lib/web_curl_core.leno"
s = web.read_text()
needle = '    switch _os() {'
mac_case = '''    switch _os() {
        case "macos" {
            try { g_lib = ffi.load("/usr/lib/libcurl.4.dylib") }
            catch e1 {
                try { g_lib = ffi.load("/opt/homebrew/opt/curl/lib/libcurl.dylib") }
                catch e2 { g_lib = ffi.load("/usr/local/opt/curl/lib/libcurl.dylib") }
            }
        }'''
if '"/usr/lib/libcurl.4.dylib"' not in s:
    if needle not in s:
        raise SystemExit("LenoWeb web_curl_core.leno: OS switch anchor not found")
    s = s.replace(needle, mac_case, 1)
web.write_text(s)

# SDL3 core: add SDL_SaveBMP to the FFI surface API.
core = mods / "LenoSDL3/lib/sdl_core.leno"
s = core.read_text()
needle = '    void SDL_DestroySurface(Ptr[u8] surface)'
if 'SDL_SaveBMP(Ptr[u8] surface' not in s:
    if needle not in s:
        raise SystemExit("LenoSDL3 sdl_core.leno: SDL_DestroySurface declaration not found")
    s = s.replace(needle, needle + '\n    bool SDL_SaveBMP(Ptr[u8] surface, str8 file)', 1)
core.write_text(s)

# SDL3_image bindings are used only on macOS. Windows/Linux keep their existing LenoImage path.
image_mod = mods / "LenoSDL3/lib/sdl_image.leno"
s = image_mod.read_text()
anchor = 'use core.(sdl3, ScaleMode, BlendMode)'
bindings = '''use core.(sdl3, ScaleMode, BlendMode)

clib sdl3_image {
    Ptr[u8] IMG_Load(str8 file)
    Ptr[u8] IMG_LoadTexture(Ptr[u8] renderer, str8 file)
    bool IMG_SavePNG(Ptr[u8] surface, str8 file)
    bool IMG_SaveJPG(Ptr[u8] surface, str8 file, i32 quality)
    Ptr[u8] IMG_LoadAnimation(str8 file)
    void IMG_FreeAnimation(Ptr[u8] animation)
}

thread_local sdl3_image g_imglib = null
func _imageLib(): sdl3_image {
    if g_imglib == null { g_imglib = ffi.load(core.libPath("SDL3_image")) }
    return g_imglib
}

export func loadAnimation(string path): Ptr[u8] {
    if _os() != "macos" { return null }
    return _imageLib().IMG_LoadAnimation(path)
}
export func freeAnimation(Ptr[u8] animation) {
    if animation != null and _os() == "macos" { _imageLib().IMG_FreeAnimation(animation) }
}'''
if 'clib sdl3_image' not in s:
    if anchor not in s:
        raise SystemExit("LenoSDL3 sdl_image.leno: import anchor not found")
    s = s.replace(anchor, bindings, 1)
if 'use limg.Image' not in s:
    s = s.replace('import "Image" as limg', 'import "Image" as limg\nuse limg.Image', 1)
if 'import dirs' not in s:
    s = s.replace('import ffi', 'import ffi\nimport dirs', 1)

old_loader = '''thread_local sdl3_image g_imglib = null
func _imageLib(): sdl3_image {
    if g_imglib == null { g_imglib = ffi.load(core.libPath("SDL3_image")) }
    return g_imglib
}'''
new_loader = '''thread_local sdl3_image g_imglib = null
func _tryImageLib(string path): sdl3_image {
    try { return ffi.load(path) } catch e { return null }
}
func _needImageLib(): sdl3_image {
    if g_imglib != null { return g_imglib }
    string rel = core.libPath("SDL3_image")
    Array[string] cands = []
    cands.add(rel)
    cands.add(dirs.join("lib", rel))
    cands.add(dirs.join(dirs.join("build", "leno_module"), dirs.join("LenoSDL3", dirs.join("lib", rel))))
    cands.add(core.libBare("SDL3_image"))
    for cands to p {
        var lib = _tryImageLib(p)
        if lib != null { g_imglib = lib; return g_imglib }
    }
    throw "LenoSDL3：SDL3_image 未加载"
}'''
if old_loader not in s:
    raise SystemExit("SDL3_image loader patch anchor not found")
s = s.replace(old_loader, new_loader, 1)
s = s.replace('_imageLib().', '_needImageLib().')

old = '''export func load(string path): Ptr[u8] {
    var r = limg.decodeAutoFile(path)
    if r.isErr() { return null }
    var im = r.val
    return _surfaceFromPixels(im.w, im.h, im.px)
}'''
new = '''export func load(string path): Ptr[u8] {
    if _os() == "macos" { return _needImageLib().IMG_Load(path) }
    var r = limg.decodeAutoFile(path)
    if r.isErr() { return null }
    var im = r.val
    return _surfaceFromPixels(im.w, im.h, im.px)
}'''
if old not in s:
    raise SystemExit("LenoSDL3 sdl_image.leno: load() anchor not found")
s = s.replace(old, new, 1)

old = '''export func loadTextureAuto(Ptr[u8] renderer, string path): Ptr[u8] {
    var r = limg.decodeAutoFile(path)
    if r.isErr() { return null }
    var im = r.val
    return textureFromPixels(renderer, im.w, im.h, im.px)
}'''
new = '''export func loadTextureAuto(Ptr[u8] renderer, string path): Ptr[u8] {
    if _os() == "macos" {
        Ptr[u8] tex = _needImageLib().IMG_LoadTexture(renderer, path)
        if tex != null {
            core.lib().SDL_SetTextureScaleMode(tex, ScaleMode.LINEAR)
            core.lib().SDL_SetTextureBlendMode(tex, BlendMode.BLEND)
        }
        return tex
    }
    var r = limg.decodeAutoFile(path)
    if r.isErr() { return null }
    var im = r.val
    return textureFromPixels(renderer, im.w, im.h, im.px)
}'''
if old not in s:
    raise SystemExit("LenoSDL3 sdl_image.leno: loadTextureAuto() anchor not found")
s = s.replace(old, new, 1)

old = '''export func loadTextureScaled(Ptr[u8] renderer, string path, int tw, int th): Ptr[u8] {
    if tw <= 0 or th <= 0 { return null }
    var r = limg.decodeAutoFile(path)
    if r.isErr() { return null }
    var im = r.val
    if im.w != tw or im.h != th {
        im = limg.resize(im, tw, th, 0)   // 0 = MODE_BOX（面积平均）
    }
    return textureFromPixels(renderer, tw, th, im.px)
}'''
new = '''export func loadTextureScaled(Ptr[u8] renderer, string path, int tw, int th): Ptr[u8] {
    if tw <= 0 or th <= 0 { return null }
    if _os() == "macos" {
        Ptr[u8] surf = _needImageLib().IMG_Load(path)
        if surf == null { return null }
        var im = _imageFromSurface(surf)
        core.lib().SDL_DestroySurface(surf)
        if im.w != tw or im.h != th { im = limg.resize(im, tw, th, 0) }
        return textureFromPixels(renderer, tw, th, im.px)
    }
    var r = limg.decodeAutoFile(path)
    if r.isErr() { return null }
    var im = r.val
    if im.w != tw or im.h != th {
        im = limg.resize(im, tw, th, 0)   // 0 = MODE_BOX（面积平均）
    }
    return textureFromPixels(renderer, tw, th, im.px)
}'''
if old not in s:
    raise SystemExit("LenoSDL3 sdl_image.leno: loadTextureScaled() anchor not found")
s = s.replace(old, new, 1)

s = s.replace('''export func savePNG(Ptr[u8] surface, string path): bool {
    if surface == null { return false }
    var r = limg.encodePNGFile(_imageFromSurface(surface), path)''',
'''export func savePNG(Ptr[u8] surface, string path): bool {
    if surface == null { return false }
    if _os() == "macos" { return _needImageLib().IMG_SavePNG(surface, path) }
    var r = limg.encodePNGFile(_imageFromSurface(surface), path)''', 1)

s = s.replace('''export func saveJPG(Ptr[u8] surface, string path, int quality): bool {
    if surface == null { return false }
    var img = _imageFromSurface(surface)''',
'''export func saveJPG(Ptr[u8] surface, string path, int quality): bool {
    if surface == null { return false }
    if _os() == "macos" { return _needImageLib().IMG_SaveJPG(surface, path, quality) }
    var img = _imageFromSurface(surface)''', 1)

s = s.replace('''export func saveBMP(Ptr[u8] surface, string path): bool {
    if surface == null { return false }
    var r = limg.encodeBMP(_imageFromSurface(surface))''',
'''export func saveBMP(Ptr[u8] surface, string path): bool {
    if surface == null { return false }
    if _os() == "macos" { return core.lib().SDL_SaveBMP(surface, path) }
    var r = limg.encodeBMP(_imageFromSurface(surface))''', 1)

image_mod.write_text(s)

# SDL animation: use SDL3_image's public IMG_Animation on macOS; keep the existing LenoImage GIF path elsewhere.
anim = mods / "LenoSDL3/lib/sdl_anim.leno"
s = anim.read_text()
if 'import ffi\n' not in s:
    s = s.replace('import "sdl_core.leno" as core', 'import ffi\nimport "sdl_core.leno" as core', 1)
start = s.find('    // 1) GIF 多帧：走 LenoImage 的 decodeGif')
end = s.find('    // 2) 非 GIF', start)
if start < 0 or end < 0:
    raise SystemExit("LenoSDL3 sdl_anim.leno: GIF decode block not found")
old = s[start:end]
new = '''    // macOS：GIF/APNG/WebP 动画由 SDL3_image 解码；逐帧上传纹理后释放原始帧 surface。
    if _os() == "macos" {
        Ptr[u8] raw = img.loadAnimation(path)
        if raw != null {
            a.w = _int(ffi.read_int(raw, 0))
            a.h = _int(ffi.read_int(raw, 4))
            int count = _int(ffi.read_int(raw, 8))
            Ptr[u8] frameArray = ffi.read_ptr(raw, 16)
            Ptr[u8] delayArray = ffi.read_ptr(raw, 24)
            if count > 0 and frameArray != null {
                for 0:count - 1 to i {
                    Ptr[u8] surf = ffi.read_ptr(frameArray, i * 8)
                    if surf == null { continue }
                    Ptr[u8] tex = core.lib().SDL_CreateTextureFromSurface(renderer, surf)
                    if tex != null {
                        img.setTextureScaleMode(tex, 1)
                        core.lib().SDL_SetTextureBlendMode(tex, 1)
                        a.frames.add(tex)
                        int delay = 100
                        if delayArray != null { delay = _int(ffi.read_int(delayArray, i * 4)) }
                        if delay <= 0 { delay = 100 }
                        a.delays.add(delay)
                        a.framePaths.add("")
                    }
                }
            }
            img.freeAnimation(raw)
            a.ok = a.frames.len() > 0
            if a.ok { return a }
        }
    } else {
''' + old + '''    }
'''
s = s[:start] + new + s[end:]
anim.write_text(s)


# SDL3_ttf: select real macOS CJK and emoji font files. Linux font scanning paths
# do not exist on macOS, and PingFang's on-disk location changed in recent releases.
font = mods / "LenoSDL3/lib/sdl_font.leno"
s = font.read_text()

old = '''            case "android" {
                cands = ["/system/fonts/NotoSansCJK-Regular.ttc", "/system/fonts/NotoColorEmoji.ttf"]
            }
            default {'''
new = '''            case "android" {
                cands = ["/system/fonts/NotoSansCJK-Regular.ttc", "/system/fonts/NotoColorEmoji.ttf"]
            }
            case "macos" {
                cands = ["/System/Library/Fonts/Hiragino Sans GB.ttc",
                         "/System/Library/Fonts/STHeiti Medium.ttc",
                         "/System/Library/Fonts/STHeiti Light.ttc",
                         "/System/Library/Fonts/Supplemental/Songti.ttc",
                         "/System/Library/Fonts/Apple Color Emoji.ttc",
                         "/System/Library/Fonts/Supplemental/AppleGothic.ttf"]
            }
            default {'''
if old not in s:
    raise SystemExit("LenoSDL3 sdl_font.leno: fallback-font OS switch anchor not found")
s = s.replace(old, new, 1)

old = '''export func defaultCjkFont(): string {
    if _os() == "windows" { return win_font_dir() + "/msyh.ttc" }
    // ★ Android：系统字体全在 /system/fonts 这一层平铺，而且**没有** Linux 那套'''
new = '''export func defaultCjkFont(): string {
    if _os() == "windows" { return win_font_dir() + "/msyh.ttc" }
    if _os() == "macos" {
        Array[string] cands = ["/System/Library/Fonts/Hiragino Sans GB.ttc",
                               "/System/Library/Fonts/STHeiti Medium.ttc",
                               "/System/Library/Fonts/STHeiti Light.ttc",
                               "/System/Library/Fonts/Supplemental/Songti.ttc",
                               "/Library/Fonts/Arial Unicode.ttf"]
        var h = _env("HOME")
        if h is string => home {
            if home != "" { cands.add(dirs.join(home, "Library", "Fonts", "NotoSansCJK-Regular.ttc")) }
        }
        for cands to p { if files.exists(p) { return p } }
        return ""
    }
    // ★ Android：系统字体全在 /system/fonts 这一层平铺，而且**没有** Linux 那套'''
if old not in s:
    raise SystemExit("LenoSDL3 sdl_font.leno: defaultCjkFont anchor not found")
s = s.replace(old, new, 1)

old = '''export func defaultCjkFontLight(): string {
    if _os() == "windows" { return win_font_dir() + "/msyhl.ttc" }
    return ""
}'''
new = '''export func defaultCjkFontLight(): string {
    if _os() == "windows" { return win_font_dir() + "/msyhl.ttc" }
    if _os() == "macos" {
        Array[string] cands = ["/System/Library/Fonts/STHeiti Light.ttc",
                               "/System/Library/Fonts/Hiragino Sans GB.ttc"]
        for cands to p { if files.exists(p) { return p } }
    }
    return ""
}'''
if old not in s:
    raise SystemExit("LenoSDL3 sdl_font.leno: defaultCjkFontLight anchor not found")
s = s.replace(old, new, 1)

needle = '''    // ★ Android：系统字体全部平铺在 /system/fonts，**没有** Linux 那套 /usr/share/fonts 目录树。'''
mac_font_branch = '''    // macOS：不要沿用 Linux /usr/share/fonts 扫描路径。PingFang 在 macOS 15+
    // 可能是按需下载字体，且私有 UI 字体格式不一定能被 FreeType 解析；
    // Hiragino Sans GB / STHeiti 是可直接交给 SDL_ttf 的系统字体回退。
    if _os() == "macos" {
        Array[string] cands = ["/System/Library/Fonts/Hiragino Sans GB.ttc",
                               "/System/Library/Fonts/STHeiti Medium.ttc",
                               "/System/Library/Fonts/STHeiti Light.ttc",
                               "/System/Library/Fonts/Supplemental/Songti.ttc",
                               "/System/Library/Fonts/Supplemental/Arial Unicode.ttf",
                               "/Library/Fonts/Arial Unicode.ttf"]
        var h = _env("HOME")
        if h is string => home {
            if home != "" { cands.add(dirs.join(home, "Library", "Fonts", "NotoSansCJK-Regular.ttc")) }
        }
        for cands to p {
            if not files.exists(p) { continue }
            Font cachedMac = _findCachedFont(p, ptsize, style)
            if cachedMac.ok { return cachedMac }
            Font fm = createFont(p, ptsize, style)
            if fm.ok {
                if p != cands[0] { print("[font] macOS 默认字体回退：" + p) }
                return fm
            }
        }
        print("[font] macOS 没找到可用中文字体（已试 Hiragino / STHeiti / Songti）")
        return createFont(cands[0], ptsize, style)
    }
    // ★ Android：系统字体全部平铺在 /system/fonts，**没有** Linux 那套 /usr/share/fonts 目录树。'''
if needle not in s:
    raise SystemExit("LenoSDL3 sdl_font.leno: createFontAuto Android branch anchor not found")
s = s.replace(needle, mac_font_branch, 1)

font.write_text(s)
print("Applied macOS system-font fallback to LenoSDL3")

print("Applied macOS module fallbacks to LenoLang")
PY

echo "Applied macOS runtime patches in $LENOLANG_ROOT"
