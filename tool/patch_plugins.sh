#!/usr/bin/env bash
# flutter_inappwebview_android 1.1.3 uses getDefaultProguardFile('proguard-android.txt'),
# which current Android Gradle Plugin rejects. Switch it to the -optimize variant.
# Remove this once a stable flutter_inappwebview_android release fixes it.
set -euo pipefail
cache="${PUB_CACHE:-$HOME/.pub-cache}"
for f in "$cache"/hosted/pub.dev/flutter_inappwebview_android-*/android/build.gradle; do
  [ -f "$f" ] || continue
  sed -i.bak "s/proguard-android\.txt/proguard-android-optimize.txt/g" "$f" && rm -f "$f.bak"
  echo "patched $f"
done
