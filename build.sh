#!/bin/bash
# 重新编译 video-shortcut.app，默认输出到本目录下的 build/video-shortcut.app
set -euo pipefail
cd "$(dirname "$0")"
OUT="${1:-build/video-shortcut.app}"
rm -rf "$OUT"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources/src" "$OUT/Contents/Resources/zh-Hans.lproj" "$OUT/Contents/Resources/zh_CN.lproj"
swiftc -O main.swift -o "$OUT/Contents/MacOS/video-shortcut"
cp Info.plist "$OUT/Contents/Info.plist"
printf 'APPL????' > "$OUT/Contents/PkgInfo"
cp AppIcon.icns "$OUT/Contents/Resources/"
cp core.swift gui.swift main.swift "$OUT/Contents/Resources/src/"
cp zh-Hans.lproj/InfoPlist.strings "$OUT/Contents/Resources/zh-Hans.lproj/"
cp zh_CN.lproj/InfoPlist.strings "$OUT/Contents/Resources/zh_CN.lproj/"
codesign --force --deep -s - "$OUT"
echo "已生成 $OUT"
