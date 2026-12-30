#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="$PROJECT_DIR/dist"
PORT="${PORT:-3000}"
DEPLOYMENT_FILE="/home/runner/work/_temp/omgithub-web/deployment-output.json"

cd "$PROJECT_DIR"
/usr/bin/time -p test -f public/index.html
/usr/bin/time -p test -f public/game.js
/usr/bin/time -p node --check public/game.js
/usr/bin/time -p mkdir -p "$BUILD_DIR" "$(dirname "$DEPLOYMENT_FILE")"
/usr/bin/time -p cp -R public/. "$BUILD_DIR/"
/usr/bin/time -p node -e 'const fs=require("node:fs"); const p=process.argv[1]; const d=process.argv[2]; fs.writeFileSync(p, JSON.stringify({project:process.cwd(),directory:d}, null, 2)+"\n")' "$DEPLOYMENT_FILE" "$BUILD_DIR"

if ! [[ "$PORT" =~ ^[0-9]+$ ]] || (( PORT < 1 || PORT > 65535 )); then
  echo "PORT must be an integer from 1 to 65535." >&2
  exit 1
fi

# This is a dependency-free static project; copying public/ to dist/ is its build step.
exec /usr/bin/time -p python3 -m http.server "$PORT" --bind 0.0.0.0 --directory "$BUILD_DIR"
