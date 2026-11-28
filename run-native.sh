#!/usr/bin/env sh
set -eu
ROOT="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
MODE="${1:-}"
SERVER_PID=""
if [ -z "$MODE" ]; then
  echo "Select mode:"
  echo "  1) dev  (fast debug, external Dango server)"
  echo "  2) prod (release app + bundled Node server)"
  printf "Choice [1-2]: "
  read -r choice
  case "$choice" in 1|dev) MODE=dev ;; 2|prod) MODE=prod ;; *) echo "Invalid"; exit 1 ;; esac
fi
case "$MODE" in dev|prod) ;; *) echo "Usage: ./run-native.sh [dev|prod]"; exit 1 ;; esac

cd "$ROOT/native-app"
if [ "$MODE" = "dev" ]; then
  echo "[native] dev: checking external server at http://localhost:3000 ..."
  cleanup_server() {
    [ -n "$SERVER_PID" ] || return 0
    curl -fsS -X POST http://localhost:3000/api/internal/shutdown >/dev/null 2>&1 || true
    for i in $(seq 1 40); do curl -fsS http://localhost:3000/api/health >/dev/null 2>&1 || break; sleep 0.25; done
    kill -TERM -"$SERVER_PID" >/dev/null 2>&1 || kill "$SERVER_PID" >/dev/null 2>&1 || true
  }
  if ! curl -fsS http://localhost:3000/api/health >/dev/null 2>&1; then
    echo "[native] server not running, starting pnpm --filter dango-server run dev..."
    setsid sh -c 'cd "$1" && pnpm --filter dango-server run dev' sh "$ROOT" >/tmp/dango-dev-server.log 2>&1 &
    SERVER_PID=$!
    trap cleanup_server EXIT INT TERM
    for i in $(seq 1 60); do
      if curl -fsS http://localhost:3000/api/health >/dev/null 2>&1; then break; fi
      sleep 1
    done
    if ! curl -fsS http://localhost:3000/api/health >/dev/null 2>&1; then
      echo "[native] server did not become healthy. See /tmp/dango-dev-server.log"
      exit 1
    fi
  fi
  echo "[native] server healthy, launching Flutter debug..."
  shift || true
  flutter run -d linux --debug --no-pub --dart-define=DANGO_MANAGED_SERVER=false --dart-define=DANGO_SERVER_MODE=dev "$@"
fi

echo "[native] prod: ensuring bundled Node+server..."
python3 "$ROOT/native-app/scripts/fetch-node-desktop.py" --platform linux --arch x64
(cd "$ROOT" && pnpm --filter dango-server run build)
mkdir -p "$ROOT/native-app/server_bundle"
rm -rf "$ROOT/native-app/server_bundle/dist"
cp -r "$ROOT/server/dist" "$ROOT/native-app/server_bundle/dist"
cp "$ROOT/server/package.json" "$ROOT/native-app/server_bundle/package.json"
if [ ! -d "$ROOT/native-app/server_bundle/node_modules" ]; then
  echo "[native] installing server bundle prod deps..."
  (cd "$ROOT/native-app/server_bundle" && npm install --omit=dev --ignore-scripts --no-audit --no-fund)
fi

EXE="$ROOT/native-app/build/linux/x64/release/bundle/dango"
if [ ! -f "$EXE" ]; then
  echo "[native] no release build found, building once..."
  flutter build linux --release --no-pub --dart-define=DANGO_MANAGED_SERVER=true --dart-define=DANGO_SERVER_MODE=prod
fi

BUNDLE_DIR="$ROOT/native-app/build/linux/x64/release/bundle"
mkdir -p "$BUNDLE_DIR/server_runtime" "$BUNDLE_DIR/server_bundle"
cp -r "$ROOT/native-app/server_runtime/." "$BUNDLE_DIR/server_runtime/"
cp -r "$ROOT/native-app/server_bundle/." "$BUNDLE_DIR/server_bundle/"
echo "[native] launching release build..."
"$EXE" &
