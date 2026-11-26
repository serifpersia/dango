#!/usr/bin/env sh
set -eu
ROOT="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"

echo "Select build target:"
echo "  1) windows"
echo "  2) linux"
echo "  3) android (apk)"
printf "Choice [1-3]: "
read -r choice

case "$choice" in
  1|windows) target="windows" ;;
  2|linux) target="linux" ;;
  3|android) target="android" ;;
  *) echo "Invalid choice"; exit 1 ;;
esac

if [ "$target" = "windows" ]; then
  python3 "$ROOT/native-app/scripts/fetch-node-desktop.py" --platform windows --arch x64
fi
if [ "$target" = "linux" ]; then
  python3 "$ROOT/native-app/scripts/fetch-node-desktop.py" --platform linux --arch x64
fi

if [ "$target" != "android" ]; then
  (cd "$ROOT" && pnpm --filter dango-server run build)
  mkdir -p "$ROOT/native-app/server_bundle"
  rm -rf "$ROOT/native-app/server_bundle/dist"
  cp -r "$ROOT/server/dist" "$ROOT/native-app/server_bundle/dist"
  cp "$ROOT/server/package.json" "$ROOT/native-app/server_bundle/package.json"
fi

cd "$ROOT/native-app"
dart format --set-exit-if-changed .
flutter analyze
case "$target" in
  windows) flutter build windows --dart-define=DANGO_MANAGED_SERVER=true --dart-define=DANGO_SERVER_MODE=prod ;;
  linux) flutter build linux --dart-define=DANGO_MANAGED_SERVER=true --dart-define=DANGO_SERVER_MODE=prod ;;
  android)
    python3 "$ROOT/native-app/scripts/fetch-termux-node.py" --arch arm64-v8a,armeabi-v7a
    (cd "$ROOT" && pnpm --filter dango-server run build)
    mkdir -p "$ROOT/native-app/server_bundle"
    rm -rf "$ROOT/native-app/server_bundle/dist"
    cp -r "$ROOT/server/dist" "$ROOT/native-app/server_bundle/dist"
    cp "$ROOT/server/package.json" "$ROOT/native-app/server_bundle/package.json"
    flutter build apk --release --split-per-abi --dart-define=DANGO_MANAGED_SERVER=false --dart-define=DANGO_SERVER_MODE=prod --flavor arm64 -Ptarget-platform=android-arm64
    flutter build apk --release --split-per-abi --dart-define=DANGO_MANAGED_SERVER=false --dart-define=DANGO_SERVER_MODE=prod --flavor armv7 -Ptarget-platform=android-arm
    ;;
esac
echo "Done."

