#!/usr/bin/env sh
set -eu
cd "$(dirname -- "$0")"
dart format --set-exit-if-changed .
flutter analyze
echo OK
