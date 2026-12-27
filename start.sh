#!/usr/bin/env bash
set -euo pipefail

run() { /usr/bin/time -p "$@"; }
PROJECT_DIR="$(run pwd)"
BUILD_DIR="$PROJECT_DIR/dist"
PORT="${PORT:-3000}"
[[ "$PORT" =~ ^[0-9]+$ ]] || { echo "PORT must be numeric: $PORT" >&2; exit 1; }

# This game is dependency-free static HTML. If package metadata is added later,
# honor its standard install/build scripts before staging the static output.
if [[ -f "$PROJECT_DIR/package.json" ]]; then
  if [[ -f "$PROJECT_DIR/package-lock.json" ]]; then
    run npm ci --prefix "$PROJECT_DIR"
  else
    run npm install --prefix "$PROJECT_DIR"
  fi
  if run node -e "const p=require(process.argv[1]); process.exit(p.scripts&&p.scripts.build?0:1)" "$PROJECT_DIR/package.json"; then
    run npm run --prefix "$PROJECT_DIR" build
  fi
fi

run mkdir -p "$BUILD_DIR"
run cp "$PROJECT_DIR/app/index.html" "$BUILD_DIR/index.html"
run cp "$PROJECT_DIR/app/favicon.svg" "$BUILD_DIR/favicon.svg"
run mkdir -p /home/runner/work/_temp/omgithub-web
run node -e 'const fs=require("node:fs"); const [project,directory]=process.argv.slice(1); fs.writeFileSync("/home/runner/work/_temp/omgithub-web/deployment-output.json", JSON.stringify({project,directory})+"\n")' "$PROJECT_DIR" "$BUILD_DIR"
# Use a small Python static server; it stays in the foreground for the controller.
run python3 -m http.server "$PORT" --bind 0.0.0.0 --directory "$BUILD_DIR"
