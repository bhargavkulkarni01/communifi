#!/usr/bin/env bash
# Starts Communifi on macOS/Linux: FastAPI backend, Vite web dev server, and React Native Metro.
# Logs from all services are interleaved in this terminal; Ctrl+C stops everything.
#
#   ./start.sh              backend + web + Metro
#   ./start.sh --android    ...and build/install the Android app
#   ./start.sh --ios        ...and build/run the iOS app (macOS only)
#   ./start.sh --no-mobile  backend + web only
#   ./start.sh --rebuild    reinstall dependencies and rebuild web/dist
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
BACKEND="$ROOT/backend"; WEB="$ROOT/web"; APP="$ROOT/app"
ANDROID=0; IOS=0; MOBILE=1; REBUILD=0
for a in "$@"; do
  case "$a" in
    --android) ANDROID=1 ;;
    --ios) IOS=1 ;;
    --no-mobile) MOBILE=0 ;;
    --rebuild) REBUILD=1 ;;
    *) echo "Unknown option: $a"; exit 1 ;;
  esac
done

step() { printf '\033[36m==> %s\033[0m\n' "$1"; }
fail() { printf '\033[31mERROR: %s\033[0m\n' "$1"; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || fail "'$1' not found. $2"; }

step "Checking prerequisites"
PY=$(command -v python3 || command -v python || true)
[ -n "$PY" ] || fail "Install Python 3.11+."
need node "Install Node.js 22.11+ from https://nodejs.org/."
need npm "npm ships with Node.js."

# --- Backend ---
if [ ! -f "$BACKEND/.env" ]; then
  cp "$BACKEND/.env.example" "$BACKEND/.env"
  fail "Created backend/.env from .env.example. Fill in your keys (see README), then re-run."
fi
if [ ! -x "$BACKEND/.venv/bin/python" ]; then
  step "Creating Python virtual environment"
  "$PY" -m venv "$BACKEND/.venv"; REBUILD=1
fi
if [ "$REBUILD" = 1 ] || ! "$BACKEND/.venv/bin/python" -c "import fastapi" 2>/dev/null; then
  step "Installing backend dependencies"
  "$BACKEND/.venv/bin/python" -m pip install -q -r "$BACKEND/requirements.txt"
fi

# --- Web --- (the backend mounts web/dist and will not start without it)
if [ "$REBUILD" = 1 ] || [ ! -d "$WEB/node_modules" ]; then step "Installing web dependencies"; (cd "$WEB" && npm install); fi
if [ "$REBUILD" = 1 ] || [ ! -f "$WEB/dist/index.html" ]; then step "Building web UI"; (cd "$WEB" && npm run build); fi

# --- Mobile ---
if [ "$MOBILE" = 1 ] && { [ "$REBUILD" = 1 ] || [ ! -d "$APP/node_modules" ]; }; then
  step "Installing mobile app dependencies"; (cd "$APP" && npm install)
fi
if [ "$IOS" = 1 ] && [ "$REBUILD" = 1 -o ! -d "$APP/ios/Pods" ]; then
  step "Installing CocoaPods"; (cd "$APP/ios" && pod install)
fi

# --- Launch ---
cleanup() { trap - EXIT INT TERM; echo; step "Stopping services"; kill 0 2>/dev/null || true; }
trap cleanup EXIT INT TERM

run() { # name dir cmd...   (prefixes each log line with the service name)
  local name=$1 dir=$2; shift 2
  ( cd "$dir" && "$@" 2>&1 | while IFS= read -r l; do printf '[%s] %s\n' "$name" "$l"; done ) &
}

step "Starting services"
run backend "$BACKEND" "$BACKEND/.venv/bin/python" -m uvicorn main:app --host 0.0.0.0 --port 8000 --reload
run web "$WEB" npm run dev

if [ "$MOBILE" = 1 ]; then
  if command -v adb >/dev/null 2>&1 && adb devices | grep -q $'\tdevice$'; then
    for p in 5173 8000 8081; do adb reverse tcp:$p tcp:$p >/dev/null; done
    echo "    adb reverse set for ports 5173, 8000, 8081"
  fi
  run metro "$APP" npm start
  sleep 3
  [ "$ANDROID" = 1 ] && run android "$APP" npm run android -- --no-packager
  [ "$IOS" = 1 ] && run ios "$APP" npm run ios -- --no-packager
fi

cat <<EOF

Communifi is starting:
  API + docs     http://localhost:8000/docs
  Web (built)    http://localhost:8000/
  Web (hot dev)  http://localhost:5173/app/
Press Ctrl+C to stop everything.
EOF
wait
