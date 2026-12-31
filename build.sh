#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"
mkdir -p dist

SDK=$(xcrun --sdk iphoneos --show-sdk-path)
CC="xcrun --sdk iphoneos clang"
CFLAGS=(-arch arm64 -isysroot "$SDK" -miphoneos-version-min=15.0 -O2 -fobjc-arc -fvisibility=hidden -Wall -Wno-unused-parameter)

for spec in "1:FanqieAdBlock-safe" "2:FanqieAdBlock-full"; do
  level="${spec%%:*}"
  name="${spec##*:}"
  out="dist/${name}.dylib"
  echo "=== building ${name}.dylib (default level ${level}) ==="
  "$CC" "${CFLAGS[@]}" -DFANQIE_ADBLOCK_DEFAULT_LEVEL="${level}" \
    -dynamiclib -framework Foundation -framework UIKit \
    -o "$out" Sources/FanqieAdBlock.m
  if command -v ldid >/dev/null 2>&1; then
    ldid -S "$out"
  else
    echo "ldid not found, skipping ad-hoc pseudo-sign (install ldid for TrollStore/LiveContainer)"
  fi
  ls -lh "$out"
  file "$out"
done

echo "=== done ==="
ls -lh dist/
