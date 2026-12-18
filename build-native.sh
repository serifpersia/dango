#!/usr/bin/env sh
set -eu
ROOT="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
export CI="${CI:-true}"

choice="${1:-}"
if [ -z "$choice" ]; then
  echo "Select build target:"
  echo "  1) windows"
  echo "  2) linux"
  echo "  3) android (apk)"
  printf "Choice [1-3]: "
  read -r choice
fi

case "$choice" in
  1|windows) target="windows" ;;
  2|linux) target="linux" ;;
  3|android) target="android" ;;
  *) echo "Invalid choice: $choice"; exit 1 ;;
esac

if [ "$target" = "windows" ]; then
  python3 "$ROOT/native-app/scripts/fetch-node-desktop.py" --platform windows --arch x64
fi
if [ "$target" = "linux" ]; then
  python3 "$ROOT/native-app/scripts/fetch-node-desktop.py" --platform linux --arch x64
fi

if [ "$target" != "android" ]; then
  (cd "$ROOT" && pnpm --filter dango-server run build)
  (cd "$ROOT" && pnpm --filter dango-client run build)
  mkdir -p "$ROOT/native-app/server_bundle"
  rm -rf "$ROOT/native-app/server_bundle/dist"
  cp -r "$ROOT/server/dist" "$ROOT/native-app/server_bundle/dist"
  cp "$ROOT/server/package.json" "$ROOT/native-app/server_bundle/package.json"
  cp "$ROOT/package.json" "$ROOT/native-app/server_bundle/root-package.json"
  echo "[native] installing server bundle prod deps..."
  (cd "$ROOT/native-app/server_bundle" && npm install --omit=dev --ignore-scripts --no-audit --no-fund)
fi

cd "$ROOT/native-app"
dart format .
flutter analyze
case "$target" in
  windows)
    flutter build windows --release --no-pub --dart-define=DANGO_MANAGED_SERVER=true --dart-define=DANGO_SERVER_MODE=prod
    BUNDLE="$ROOT/native-app/build/windows/x64/runner/Release"
    rm -rf "$BUNDLE/server_runtime" "$BUNDLE/server_bundle"
    mkdir -p "$BUNDLE/server_runtime" "$BUNDLE/server_bundle"
    cp -r "$ROOT/native-app/server_runtime/windows" "$BUNDLE/server_runtime/"
    cp -r "$ROOT/native-app/server_bundle/." "$BUNDLE/server_bundle/"
    [ -f "$ROOT/native-app/server_bundle/root-package.json" ] && cp "$ROOT/native-app/server_bundle/root-package.json" "$BUNDLE/package.json"
    rm -rf "$BUNDLE/client"
    mkdir -p "$BUNDLE/client"
    cp -r "$ROOT/client/dist" "$BUNDLE/client/dist"
    ;;
  linux)
    flutter build linux --release --no-pub --dart-define=DANGO_MANAGED_SERVER=true --dart-define=DANGO_SERVER_MODE=prod
    BUNDLE="$ROOT/native-app/build/linux/x64/release/bundle"
    rm -rf "$BUNDLE/server_runtime" "$BUNDLE/server_bundle"
    mkdir -p "$BUNDLE/server_runtime" "$BUNDLE/server_bundle"
    cp -r "$ROOT/native-app/server_runtime/linux" "$BUNDLE/server_runtime/"
    cp -r "$ROOT/native-app/server_bundle/." "$BUNDLE/server_bundle/"
    rm -rf "$BUNDLE/client"
    mkdir -p "$BUNDLE/client"
    cp -r "$ROOT/client/dist" "$BUNDLE/client/dist"
    tar -C "$ROOT/native-app/build/linux/x64/release" -czf "$ROOT/dango-native-linux-x64.tar.gz" bundle
    echo "Packaged: $ROOT/dango-native-linux-x64.tar.gz"
    ;;
  android)
    python3 "$ROOT/native-app/scripts/fetch-termux-node.py" --arch arm64-v8a,armeabi-v7a
    (cd "$ROOT" && pnpm --filter dango-server run build)
    mkdir -p "$ROOT/native-app/server_bundle"
    rm -rf "$ROOT/native-app/server_bundle/dist"
    cp -r "$ROOT/server/dist" "$ROOT/native-app/server_bundle/dist"
    cp "$ROOT/server/package.json" "$ROOT/native-app/server_bundle/package.json"
    cp "$ROOT/package.json" "$ROOT/native-app/server_bundle/root-package.json"
    echo "[native] installing server bundle prod deps..."
    (cd "$ROOT/native-app/server_bundle" && npm install --omit=dev --ignore-scripts --no-audit --no-fund)
    (cd "$ROOT" && pnpm --filter dango-client run build)
    flutter build apk --release --dart-define=DANGO_MANAGED_SERVER=false --dart-define=DANGO_SERVER_MODE=prod --flavor arm64 -Ptarget-platform=android-arm64
    flutter build apk --release --dart-define=DANGO_MANAGED_SERVER=false --dart-define=DANGO_SERVER_MODE=prod --flavor armv7 -Ptarget-platform=android-arm
    ;;
esac
echo "Done."