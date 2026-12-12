#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

export SPRING_PROFILES_ACTIVE="${SPRING_PROFILES_ACTIVE:-lab}"
exec "$ROOT/gradlew" bootRun "$@"
