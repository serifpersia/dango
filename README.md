<div align="center">

<img src="client/public/logo.png" alt="dango logo" width="420" height="192"/>

_A local-first anime web app focused on performance, privacy, and personal library tracking._

[![License: MIT](https://img.shields.io/badge/License-MIT-897cff?style=for-the-badge)](https://opensource.org/licenses/MIT)
![Github stars](https://img.shields.io/github/stars/serifpersia/dango.svg?style=for-the-badge&color=897cff)
[![App version](https://img.shields.io/badge/dango-4.2.0-897cff?style=for-the-badge)](https://github.com/serifpersia/dango)

[![Provider Status](https://dango-users-badge.ramiserifpersia.workers.dev/?provider=all)](https://dango-users-badge.ramiserifpersia.workers.dev/?view=status)

</div>

---

**dango** is a lightweight, self-hosted Node.js application built for querying anime metadata, managing personal watchlists, and logging viewing progress through a fast local interface.

## Highlights

- **Hardware Efficient:** Engineered with a minimal footprint to run effortlessly on low-spec hardware, SBCs, and mobile environments.
- **Metadata & Discovery:** Browse trending titles, search catalog entries, and view release schedules locally.
- **Multi-Provider Playback:** Switch seamlessly between multiple third-party streaming providers directly within the player interface.
- **Watch Along:** Create a room below a direct HLS anime, TV, or movie player and share the invite. Each viewer uses their own Dango; the host controls playback. No port forwarding needed. End the room when finished, or it expires after six hours.
- **Watchlist Tracking:** Categorize titles (Watching, Completed, Plan to Watch) with fine-grained progress states.
- **Library Insights:** Built-in dashboard tracking viewing habits, personal stats, and completion ratios.
- **Trackers & Sync:** Bi-directional AniList and MyAnimeList sync for anime and manga, plus username and XML list imports.
- **Expanded Media Hub:** Dedicated interfaces for Manga, ASMR, and TV/Movies.
- **LAN Security:** Optional LAN authentication with password enforcement for multi-device local network deployments.
- **[Profiles](docs/profiles.md):** Separate libraries, tracker/cloud connections and preferences, with optional profile passwords and custom images.

---

## Join the dango Discord server

Be part of the dango community where you can connect with fellow users, ask questions, and share your experiences:

[![Discord Server](https://discordapp.com/api/guilds/1559959149721288795/widget.png?style=banner2)](https://discord.gg/6yT3VwTqz9)

---

## Installation

### Prerequisites

| Requirement | Supported Version      | Notes                                                     |
| :---------- | :--------------------- | :-------------------------------------------------------- |
| **Node.js** | `>= 22.12.0`           | Required runtime ([Download](https://nodejs.org/))        |
| **npm**     | Bundled with Node      | Global install (`npm install -g @serifpersia/dango`)      |
| **pnpm**    | `11` (`npm i -g pnpm`) | Only needed for source development (`run.bat` / `run.sh`) |

---

### Quick Install (CLI)

Install the global CLI binary via npm:

```bash
npm install -g @serifpersia/dango
```

Launch the interface from anywhere:

```bash
dango
```

> [!IMPORTANT]
> Once the server initializes, navigate to `http://localhost:3000` in your browser (or whatever `PORT` you set, see [Manual Setup](#manual-setup-development)). The background process runs locally until terminated (`Ctrl + C or q key press as well as window X button closing action`).

---

### Release Zip (no install)

No `npm install` needed - dependencies ship inside the zip, client is prebuilt:

1. Download and extract `dango.zip` from [Releases](https://github.com/serifpersia/dango/releases).
2. Install Node.js 22.12+ (`node --version` to check).
3. Launch using `run.bat` (Windows) or `./run.sh` (Linux/macOS), then open `http://localhost:3000` (`http://localhost:$PORT` if you changed it).

---

### Android Installation

<details>
<summary><b>Option 1 (Recommended): Native Flutter App</b></summary>

<br>

Native Android Dango client. Best performance/UI; recommended over web-wrapper fallbacks.

1. From [Releases](https://github.com/serifpersia/dango/releases), download the APK matching your device: `dango-native-android+<version>+arm64-v8a.apk` for most modern phones, or `dango-native-android+<version>+armeabi-v7a.apk` for older 32-bit devices.
2. Install the APK (allow _Install from Unknown Sources_ when prompted).
3. Open the app and connect/use your Dango server as configured.

</details>

<details>
<summary><b>Option 2: Android Wrapper (fallback)</b></summary>

<br>

Standalone WebView wrapper bundling Node.js + Dango server. Fallback if native app doesn’t fit your device/use case.

1. From [Releases](https://github.com/serifpersia/dango/releases), download the wrapper APK matching your device: `-arm64-v8a.apk` or `-armeabi-v7a.apk`.
2. Install the APK (allow _Install from Unknown Sources_ when prompted).
3. Open the app. Core runtimes auto-provision on first launch.

</details>

<details>
<summary><b>Option 3: Termux (fallback to web-based Dango)</b></summary>

<br>

Run standard Dango server in Termux and use the web UI in browser.

1. Install **[Termux](https://termux.dev/)** (obtain via [F-Droid](https://f-droid.org/en/packages/com.termux/)).
2. Update/install Node.js:
   ```bash
   pkg update && pkg upgrade -y
   pkg install nodejs -y
   ```
3. Install and run Dango:
   ```bash
   npm install -g @serifpersia/dango
   dango
   ```
4. Open browser at `http://localhost:3000` (`http://localhost:$PORT` if changed).

</details>

---

## Native App (Flutter)

Native Dango client for Windows, Linux, and Android. Uses the Dango server/backend; desktop builds bundle the managed Node server.

| Platform    | Release artifact                                                                                 | Notes                                                                                                                                                  |
| :---------- | :----------------------------------------------------------------------------------------------- | :----------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Windows** | `dango-native-windows-x64-<version>.zip`                                                         | Extract the `dango-windows/` folder, run `dango.exe`. Keep bundled `server_runtime/` and `server_bundle/` next to the exe.                            |
| **Linux**   | `dango-native-linux-x64-<version>.tar.gz`                                                        | `tar -xzf ... && cd bundle && chmod +x dango server_runtime/linux/x64/bin/node && ./dango`. Keep `lib/`, `data/`, `server_runtime/`, `server_bundle/`. |
| **Android** | `dango-native-android+<version>+arm64-v8a.apk`, `dango-native-android+<version>+armeabi-v7a.apk` | Install the APK matching your device ABI.                                                                                                              |

`<version>` is the Flutter app version, currently `1.0.1` (`native-app/pubspec.yaml`, where `+2` is the Android `versionCode`). The web/server version in `package.json` (`4.2.0`) is separate.

**Run the packaged desktop builds:**

Windows: download `dango-native-windows-x64-<version>.zip` from [Releases](https://github.com/serifpersia/dango/releases), extract it, open the `dango-windows` folder, and double-click `dango.exe`. Keep `server_runtime/` and `server_bundle/` next to the exe.

Linux: download `dango-native-linux-x64-<version>.tar.gz` from [Releases](https://github.com/serifpersia/dango/releases), then in a terminal:

```bash
tar -xzf dango-native-linux-x64-<version>.tar.gz
cd bundle
chmod +x dango server_runtime/linux/x64/bin/node
./dango
```

Keep `lib/`, `data/`, `server_runtime/`, and `server_bundle/` inside `bundle/`.

**Versioning and updates:**

The native app checks the latest GitHub release on startup. It reads the native version from the release asset names (for example `dango-native-android+1.0.1+arm64-v8a.apk`) and compares it with the installed app version; the web/server version in `package.json` is not used. Windows and Linux show an "Update available" dialog with a **Open releases** link to GitHub and a Close/X button. Android shows the same dialog with an **Update** button instead: it downloads the APK for your device ABI, requests "Install unknown apps" permission if needed, and opens the installer. Closing the dialog remembers that version, and leftover APK downloads are deleted on the next launch.

Use `create-release.ps1` at the repo root to build and collect all artifacts into `releases/` (server build → Windows → both Android APKs → WSL Linux tar). It supports `-SkipServer`, `-SkipWindows`, `-SkipAndroid`, `-SkipLinux`, and `-CollectOnly` (copy existing builds into `releases/` without rebuilding).

**Build from source (native-app):**

```bash
cd native-app
flutter pub get

# Windows
flutter build windows --release

# Linux (run on Linux/WSL)
flutter build linux --release

# Android
flutter build apk --release --flavor arm64 -Ptarget-platform=android-arm64
flutter build apk --release --flavor armv7 -Ptarget-platform=android-arm
```

Use `build-native.bat` / `build-native.sh` for packaged local builds; they rebuild the server bundle and include runtime/server files where needed.

## Manual Setup (Development)

The project is structured as a **pnpm workspace** (`client` and `server`) managed by a unified lockfile. You need Node.js 22.12+ and pnpm 11 (`npm install -g pnpm`).

```bash
# Clone the repository
git clone https://github.com/serifpersia/dango.git
cd dango

# Install dependencies (root + workspaces)
pnpm install

# Compile workspaces (Vite frontend + tsc backend)
pnpm run build
```

Run via interactive environment scripts:

```bash
# Linux / macOS
chmod +x run.sh && ./run.sh

# Windows
run.bat
```

Set `PORT` to change the backend port (default: `3000`) and `DEV_PORT` to change the Vite
frontend port (default: `5173`). The dev proxy and the Google OAuth callback follow both
values automatically. They are read from the environment of the process you launch, not
from dango's `.env`, so export them in the shell before starting:

```bash
PORT=4000 DEV_PORT=5174 pnpm run dev
PORT=4000 pnpm start
```

You can also set ports as launch options. These override the corresponding
environment variables:

```bash
dango --port 4000
dango dev --port 4000 --dev-port 5174
# From a source checkout:
pnpm start --port 4000
pnpm run dev --port 4000 --dev-port 5174
```

OAuth callbacks follow the port, and redirect URIs are registered with the provider:

| Provider | Registered redirect URIs                                                                                    |
| :------- | :---------------------------------------------------------------------------------------------------------- |
| AniList  | `http://localhost:3000/api/tracker/anilist/callback`                                                        |
| Google   | `http://localhost:3000/api/auth/google/callback` and `http://localhost:5173/api/auth/google/callback` (dev) |

Sign-in breaks with `redirect_uri_mismatch` when the port you run on is not on that list, so
a custom port needs your own AniList client and your own Google OAuth client (see Settings).
GitHub uses the device flow and rclone needs no local port, so both keep working on any port.

### Command Reference

| Command                              | Action                                     |
| :----------------------------------- | :----------------------------------------- |
| `dango`                              | Start the installed client daemon          |
| `dango --version`                    | Display current installed version          |
| `pnpm run dev`                       | Start full dev stack via `orchestrator.js` |
| `pnpm --filter dango-client run dev` | Run Vite frontend independently            |
| `pnpm --filter dango-server run dev` | Run backend via `tsx watch`                |
| `pnpm -r run lint`                   | Run ESLint passes across all packages      |

---

## Storage & Persistence

dango stores SQLite databases, cached indices, and credentials in the OS application data registry rather than the global `node_modules` path:

| Platform    | Default Path                                     |
| :---------- | :----------------------------------------------- |
| **Windows** | `%APPDATA%\dango`                                |
| **macOS**   | `~/Library/Application Support/dango`            |
| **Linux**   | `$XDG_DATA_HOME/dango` or `~/.local/share/dango` |

> [!IMPORTANT]
> Legacy installs will automatically migrate `.env` variables and SQLite records from older `server/` structures into the proper user directory on launch.

---

## Data Synchronization

dango is **local-first**: primary application state lives in your local SQLite store. Cloud syncing creates point-in-time JSON snapshots to maintain seamless backups across multiple installations.

```
Sync Priority Engine:
[1] GitHub Sync ──(fallback)──> [2] Google Drive ──(fallback)──> [3] Rclone
```

### 1. GitHub Sync

1. Open **Settings → Synchronization**.
2. Click **Sign in with GitHub**.
3. Authorize via the OAuth device code flow.

dango creates a private repository named `dango-sync-data` to read/write JSON snapshots (`sync.json` for production, `sync.dev.json` for development).

### 2. Google Drive

1. Open **Settings → Synchronization**.
2. Click **Sign in with Google** and authorize permissions.

Data writes directly to a sandbox `appDataFolder` on your personal Drive. To clear backups, revoke app permissions under Google Drive's _Manage Apps_ menu.

> [!IMPORTANT]
> Advanced users can supply their own custom Github and Google OAuth Client ID & Secret in settings.

### 3. Rclone (Third-Party Remotes)

Used as a manual fallback for services like Mega, Dropbox, or custom WebDAV:

1. Ensure `rclone` is installed and mapped to your system `PATH`.
2. Configure your desired target via `rclone config`.
3. Pick your configured remote profile inside **Settings → Synchronization**.

---

## Tracker Integrations

### AniList

Bidirectional sync for anime and manga. Go to **Trackers**, connect, then **Sync Now** (anime) / **Start Sync** (manga). Progress and statuses merge both ways; remote-only entries import, local-only entries push. AniList requires no setup.

### MyAnimeList

Release builds use Dango's auth worker (no setup). For your own app, create one at [MAL API settings](https://myanimelist.net/apiconfig), register `your-origin/api/tracker/mal/callback`, and paste client ID/secret in **Trackers** (or set `MAL_CLIENT_ID`/`MAL_CLIENT_SECRET`). MAL needs the secret even with PKCE. `MAL_AUTH_WORKER_URL` points self-built releases at a worker.

**Sync Now** merges your authenticated list both ways. Remote-only entries import, local-only push, missing entries are never deleted. Unmatched titles are reported, not guessed. Username and XML imports work without login. Manga sync links by exact title first, then searches up to 25 unlinked titles per sync.

Progress is pushed on **Sync Now** (and on playback once an episode reaches 80% for the active tracker). MAL tokens refresh automatically; credentials stay on this server and are excluded from library exports. Disconnect removes local tokens. Server needs HTTPS access to `myanimelist.net`, `api.myanimelist.net`, and `graphql.anilist.co`.

---

## Disclaimer & Legal

dango is an open-source, local-first web app. It does not host or distribute unauthorized media or copyrighted video assets. Users are solely responsible for ensuring their usage aligns with relevant local laws and digital copyright regulations.

## License

Distributed under the terms of the [MIT License](LICENSE).
