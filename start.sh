#!/usr/bin/env bash
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/nomad-common.sh"

usage() { printf 'Usage: %s [--build]\n' "$(basename "$0")"; }
FORCE_BUILD=false
if (( $# > 1 )); then usage >&2; exit 2; fi
if (( $# == 1 )); then
  [[ "$1" == --build ]] || { usage >&2; exit 2; }
  FORCE_BUILD=true
fi

NOMAD_OWNED_BY_SCRIPT=false
STARTUP_SUCCESS=false
cleanup_failed_start() {
  local result=$? pid='' n
  trap - EXIT
  if [[ "$STARTUP_SUCCESS" != true && "$NOMAD_OWNED_BY_SCRIPT" == true && -f "$NOMAD_PID_FILE" ]]; then
    pid="$(cat "$NOMAD_PID_FILE" 2>/dev/null || true)"
    if nomad_process_matches_owned_agent "$pid"; then
      error "Startup did not complete; stopping the Nomad agent started by this run."
      kill -TERM "$pid" 2>/dev/null || true
      for ((n=0; n<10; n++)); do
        kill -0 "$pid" 2>/dev/null || break
        sleep 1
      done
      if ! kill -0 "$pid" 2>/dev/null; then rm -f "$NOMAD_PID_FILE" "$NOMAD_OWNER_FILE"; fi
    else
      rm -f "$NOMAD_PID_FILE" "$NOMAD_OWNER_FILE"
    fi
  fi
  release_lifecycle_lock
  exit "$result"
}
validate_common_timeouts
require_command docker
require_json_tools
require_command ps
require_command nc
acquire_lifecycle_lock
trap cleanup_failed_start EXIT

export NOMAD_ADDR
ensure_docker_engine
if [[ "$FORCE_BUILD" == true ]]; then
  build_image
elif image_exists; then
  log '[OK] Docker image available'
else
  log 'Docker image is missing; building it now...'
  build_image
fi

mkdir -p "$NOMAD_DATA_DIR/alloc" "$NOMAD_DATA_DIR/state"
ensure_nomad_agent
wait_for_nomad_node

JOB_FILE="$PSP_ROOT/payment.nomad.hcl"
[[ -f "$JOB_FILE" ]] || die "Nomad job file was not found at $JOB_FILE."
IMAGE_ID="$(image_id)" || die "Could not inspect Docker image '$IMAGE_NAME'."
JOB_HASH="$(shasum -a 256 "$JOB_FILE" | awk '{print $1}')"
STATE_JOB_HASH=''
STATE_IMAGE_ID=''
if [[ -f "$NOMAD_STATE_FILE" ]]; then
  STATE_JOB_HASH="$(jq -r '.jobHash // empty' "$NOMAD_STATE_FILE" 2>/dev/null || true)"
  STATE_IMAGE_ID="$(jq -r '.imageId // empty' "$NOMAD_STATE_FILE" 2>/dev/null || true)"
fi

JOB_EXISTS=false
JOB_STOPPED=true
JOB_JSON="$(nomad_api_get "/v1/job/$JOB_NAME" 2>/dev/null || true)"
if [[ -n "$JOB_JSON" ]]; then
  JOB_EXISTS=true
  [[ "$(jq -r '.Stop // false' <<<"$JOB_JSON")" == true ]] || JOB_STOPPED=false
fi
SKIP_DEPLOY=false
if [[ "$JOB_EXISTS" == true && "$JOB_STOPPED" == false && "$JOB_HASH" == "$STATE_JOB_HASH" && ( "$FORCE_BUILD" == true || "$IMAGE_ID" == "$STATE_IMAGE_ID" ) ]]; then
  SKIP_DEPLOY=true
fi

log 'Validating payment.nomad.hcl...'
nomad job validate "$JOB_FILE" || die 'Nomad rejected payment.nomad.hcl. Fix the validation errors and retry.'
log '[OK] Nomad job file valid'

if [[ "$SKIP_DEPLOY" == true ]]; then
  log '[OK] Nomad job registration is unchanged; leaving it unchanged'
else
  log 'Deploying payment-service to Nomad...'
  nomad job run -detach "$JOB_FILE" || die 'Nomad could not submit the payment-service job. Check Nomad logs and status.'
fi

if [[ "$FORCE_BUILD" == true && "$JOB_EXISTS" == true && "$JOB_STOPPED" == false ]]; then
  log 'Refreshing all payment-service allocations with the rebuilt local image...'
  nomad job restart -reschedule -yes -batch-size=1 -on-error=fail "$JOB_NAME" || die 'Nomad could not reschedule the payment-service allocations after the image rebuild.'
fi

wait_for_allocations
tmp_state="$NOMAD_STATE_FILE.tmp.$$"
jq -n --arg jobHash "$JOB_HASH" --arg imageId "$IMAGE_ID" \
  '{jobHash:$jobHash,imageId:$imageId}' >"$tmp_state"
mv "$tmp_state" "$NOMAD_STATE_FILE"
print_deployment_summary
STARTUP_SUCCESS=true
