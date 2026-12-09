# dango native app

Flutter client for Dango. Talks to the Dango server (Node.js backend); the
desktop builds bundle a managed copy of that server.

## Supported platforms

| Platform        | Release artifact                                                      | Notes                                                                                                                                                               |
| :-------------- | :-------------------------------------------------------------------- | :------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| **Windows** x64 | `dango-native-windows-x64-<version>.zip`                              | Extract, run `dango.exe` from `dango-windows/`. Keep bundled `server_runtime/` and `server_bundle/` next to the exe.                                                |
| **Linux** x64   | `dango-native-linux-x64-<version>.tar.gz`                             | `tar -xzf ... && cd bundle && chmod +x dango server_runtime/linux/x64/bin/node && ./dango`. Keep `lib/`, `data/`, `server_runtime/`, `server_bundle/` in `bundle/`. |
| **Android**     | `dango-native-android+<version>+arm64-v8a.apk`, `...+armeabi-v7a.apk` | Install the APK matching your device ABI. Connects to your Dango server.                                                                                            |

No macOS build.

## Build from source

```bash
cd native-app
flutter pub get

# Windows (desktop, bundled managed server)
flutter build windows --release --dart-define=DANGO_MANAGED_SERVER=true --dart-define=DANGO_SERVER_MODE=prod

# Linux (run on Linux/WSL; desktop, bundled managed server)
flutter build linux --release --dart-define=DANGO_MANAGED_SERVER=true --dart-define=DANGO_SERVER_MODE=prod

# Android APKs
flutter build apk --release --flavor arm64 -Ptarget-platform=android-arm64
flutter build apk --release --flavor armv7 -Ptarget-platform=android-arm
```

For packaged local builds (server bundle + runtime copied into the output),
use `build-native.bat` / `build-native.sh` at the repo root. Use
`create-release.ps1` at the repo root to build and collect all release
artifacts (Windows, Linux, Android) into `releases/`.
