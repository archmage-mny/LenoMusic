#!/usr/bin/env python3
"""Patch the checked-out LenoWeb module to use macOS's system libcurl.

LenoLang currently selects the Linux .so for every non-Windows/non-Android
platform. macOS ships libcurl as a system dylib, so the CLI can use it without
bundling a third-party native library.
"""
from pathlib import Path
import sys

if len(sys.argv) != 2:
    raise SystemExit("usage: patch_lenoweb.py <path-to-web_curl_core.leno>")

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")

case = '            case "macos" {'
if case in source:
    if 'ffi.load("/usr/lib/libcurl.4.dylib")' not in source:
        raise SystemExit("LenoWeb already has a macOS branch, but it does not use the expected system libcurl path")
    print("LenoWeb macOS system-libcurl branch already present")
    raise SystemExit(0)

marker = '            default {\n                try { g_lib = ffi.load("linux/libcurl.so") }'
if marker not in source:
    raise SystemExit("Could not find the expected LenoWeb lib() platform switch; refusing to patch an unknown version")

replacement = '''            case "macos" {
                // macOS provides libcurl in the system dyld shared cache.
                // No Homebrew dependency or bundled dylib is required.
                try { g_lib = ffi.load("/usr/lib/libcurl.4.dylib") }
                catch e1 {
                    try { g_lib = ffi.load("libcurl.4.dylib") }
                    catch e2 { g_lib = ffi.load("libcurl.dylib") }
                }
            }
            default {
                try { g_lib = ffi.load("linux/libcurl.so") }'''

path.write_text(source.replace(marker, replacement, 1), encoding="utf-8")
print(f"Patched {path}: macOS now loads the system libcurl dylib")
