#!/usr/bin/env bash
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/nomad-common.sh"

FOLLOW=false
MODE='all'
ALLOC_ID=''
while (( $# > 0 )); do
  case "$1" in
    --follow|-f) FOLLOW=true; shift ;;
    agent|all) MODE="$1"; shift ;;
    alloc)
      MODE='alloc'; shift
      (( $# > 0 )) || { printf 'Usage: logs.sh alloc <allocation-id> [--follow]\n' >&2; exit 2; }
      ALLOC_ID="$1"; shift
      ;;
    -h|--help)
      printf 'Usage: logs.sh [agent|all|alloc <allocation-id>] [--follow]\n'
      exit 0
      ;;
    *) printf 'Unknown argument: %s\nUsage: logs.sh [agent|all|alloc <allocation-id>] [--follow]\n' "$1" >&2; exit 2 ;;
  esac
done

if [[ "$MODE" == agent ]]; then
  [[ -f "$NOMAD_LOG_FILE" ]] || die "Nomad log file not found: $NOMAD_LOG_FILE"
  if [[ "$FOLLOW" == true ]]; then tail -n 100 -f "$NOMAD_LOG_FILE"; else tail -n 100 "$NOMAD_LOG_FILE"; fi
  exit
fi

require_json_tools
export NOMAD_ADDR
nomad_api_ready || die "Nomad API is unavailable at $NOMAD_ADDR. Start the environment first."

stream_all() {
  local id detail port info instance
  while IFS= read -r id; do
    [[ -n "$id" ]] || continue
    detail="$(allocation_detail_json "$id" 2>/dev/null || printf '{}')"
    port="$(allocation_http_port <<<"$detail")"
    info='{}'
    [[ -n "$port" ]] && info="$(allocation_app_info "$port" 2>/dev/null || printf '{}')"
    instance="$(jq -r '.instanceId // empty' <<<"$info")"
    [[ -n "$instance" ]] || instance="${id:0:12}"
    if [[ "$FOLLOW" == true ]]; then
      nomad alloc logs -f -tail -n 100 "$id" "$TASK_NAME" 2>&1 | awk -v prefix="[$instance] " '{print prefix $0; fflush()}' &
    else
      nomad alloc logs -tail -n 100 "$id" "$TASK_NAME" 2>&1 | sed "s/^/[$instance] /"
    fi
  done < <(jq -r '.[].ID' <<<"$(active_allocations_json)")
  if [[ "$FOLLOW" == true ]]; then
    trap 'for child in $(jobs -pr); do kill "$child" 2>/dev/null || true; done' INT TERM EXIT
    wait
  fi
}

case "$MODE" in
  alloc)
    [[ -n "$ALLOC_ID" ]] || die 'An allocation ID is required.'
    if [[ "$FOLLOW" == true ]]; then
      nomad alloc logs -f -tail -n 100 "$ALLOC_ID" "$TASK_NAME"
    else
      nomad alloc logs -tail -n 100 "$ALLOC_ID" "$TASK_NAME"
    fi
    ;;
  all) stream_all ;;
esac
