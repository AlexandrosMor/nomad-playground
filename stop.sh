#!/usr/bin/env bash
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/nomad-common.sh"

validate_common_timeouts
require_command ps
require_command nc
require_json_tools
acquire_lifecycle_lock
trap release_lifecycle_lock EXIT
export NOMAD_ADDR

API_AVAILABLE=false
if nomad_api_ready; then
  if ! nomad_agent_compatible; then
    die "A Nomad API is responding at $NOMAD_ADDR but is not configured for this project's dev data directory. No job or process was stopped."
  fi
  API_AVAILABLE=true
fi

if [[ "$API_AVAILABLE" == true ]]; then
  if nomad_api_get "/v1/job/$JOB_NAME" >/dev/null 2>&1; then
    log "Stopping Nomad job $JOB_NAME..."
    nomad job stop -detach -yes "$JOB_NAME" || die "Nomad could not stop job '$JOB_NAME'. The agent was left running."
    start=$SECONDS
    while true; do
      allocations="$(job_allocations_json 2>/dev/null || printf '[]')"
      remaining="$(jq '[.[] | select(.ClientStatus == "pending" or .ClientStatus == "running" or .ClientStatus == "starting")] | length' <<<"$allocations")"
      (( remaining == 0 )) && break
      (( SECONDS - start < STOP_TIMEOUT )) || die "Timed out waiting for $remaining allocation(s) to stop. Nomad agent remains running."
      sleep "$RETRY_INTERVAL"
    done
    log '[OK] Payment-service allocations stopped'
    rm -f "$NOMAD_STATE_FILE"
  else
    log '[OK] Payment-service job is not registered'
    rm -f "$NOMAD_STATE_FILE"
  fi
else
  log '[OK] Nomad API is not running'
fi

if [[ -f "$NOMAD_PID_FILE" ]]; then
  pid="$(cat "$NOMAD_PID_FILE" 2>/dev/null || true)"
  if ! nomad_process_matches_owned_agent "$pid"; then
    rm -f "$NOMAD_PID_FILE" "$NOMAD_OWNER_FILE"
    log '[OK] Removed stale Nomad PID file'
  else
    if [[ "$API_AVAILABLE" != true ]]; then
      log '[WARN] Nomad API is unavailable; stopping only the recorded, command-line-verified agent. Its allocations will end with the dev agent.'
    else
      log 'Stopping Nomad agent started by this script...'
    fi
    kill -TERM "$pid" 2>/dev/null || true
    start=$SECONDS
    while nomad_process_matches_owned_agent "$pid"; do
      (( SECONDS - start < STOP_TIMEOUT )) || { error "Nomad did not exit within ${STOP_TIMEOUT}s; left the PID file in place."; exit 1; }
      sleep "$RETRY_INTERVAL"
    done
    rm -f "$NOMAD_PID_FILE" "$NOMAD_OWNER_FILE"
    log '[OK] Owned Nomad agent stopped'
  fi
else
  log '[OK] No Nomad agent owned by this script'
fi

log 'Docker Desktop remains running; image and Nomad data are preserved.'
