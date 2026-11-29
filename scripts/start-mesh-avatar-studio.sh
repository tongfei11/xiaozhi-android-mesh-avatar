#!/bin/sh
set -eu
project_dir="$(CDPATH='' cd -- "$(dirname -- "$0")/../.local/mesh-avatar-studio" && pwd)"
cd "$project_dir"
exec npm run dev -- --port 5173 --strictPort
