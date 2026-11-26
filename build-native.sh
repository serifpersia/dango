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

cd "$ROOT/native-app"
flutter pub get
flutter analyze
case "$target" in
  windows) flutter build windows ;;
  linux) flutter build linux ;;
  android) flutter build apk ;;
esac
echo "Done."