#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
if (( $# > 1 )) || { (( $# == 1 )) && [[ "$1" != --build ]]; }; then
  printf 'Usage: %s [--build]\n' "$(basename "$0")" >&2
  exit 2
fi
"$ROOT/stop.sh"
if (( $# == 1 )); then
  "$ROOT/start.sh" --build
else
  "$ROOT/start.sh"
fi
