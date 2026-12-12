#!/usr/bin/env bash
set -euo pipefail

PSP_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NOMAD_ADDR="${NOMAD_ADDR:-http://127.0.0.1:4646}"
NOMAD_DATA_DIR="${PSP_NOMAD_DATA_DIR:-$HOME/nomad-data}"
NOMAD_PID_FILE="$NOMAD_DATA_DIR/nomad.pid"
NOMAD_OWNER_FILE="$NOMAD_DATA_DIR/nomad.owner"
NOMAD_LOG_FILE="$NOMAD_DATA_DIR/nomad.log"
NOMAD_STATE_FILE="$NOMAD_DATA_DIR/payment-service.state"
LIFECYCLE_LOCK_DIR="$NOMAD_DATA_DIR/.payment-service-lifecycle.lock"
LIFECYCLE_LOCK_HELD=false
JOB_NAME="payment-service"
TASK_GROUP="api"
TASK_NAME="payment-api"
IMAGE_NAME="payment-service:1.0.0"
EXPECTED_ALLOCATIONS=3
DOCKER_TIMEOUT="${DOCKER_TIMEOUT:-120}"
NOMAD_TIMEOUT="${NOMAD_TIMEOUT:-90}"
DEPLOY_TIMEOUT="${DEPLOY_TIMEOUT:-180}"
HEALTH_TIMEOUT="${HEALTH_TIMEOUT:-60}"
STOP_TIMEOUT="${STOP_TIMEOUT:-60}"
RETRY_INTERVAL="${RETRY_INTERVAL:-2}"
LIFECYCLE_LOCK_TIMEOUT="${LIFECYCLE_LOCK_TIMEOUT:-90}"

log() { printf '%s\n' "$*"; }
error() { printf '[ERROR] %s\n' "$*" >&2; }
die() { error "$*"; exit 1; }

require_command() {
  command -v "$1" >/dev/null 2>&1 || die "Required command '$1' was not found. Install it and retry."
}

validate_timeout() {
  local name="$1" value="$2"
  [[ "$value" =~ ^[1-9][0-9]*$ ]] || die "$name must be a positive whole number of seconds (got '$value')."
}

validate_common_timeouts() {
  validate_timeout DOCKER_TIMEOUT "$DOCKER_TIMEOUT"
  validate_timeout NOMAD_TIMEOUT "$NOMAD_TIMEOUT"
  validate_timeout DEPLOY_TIMEOUT "$DEPLOY_TIMEOUT"
  validate_timeout HEALTH_TIMEOUT "$HEALTH_TIMEOUT"
  validate_timeout STOP_TIMEOUT "$STOP_TIMEOUT"
  validate_timeout RETRY_INTERVAL "$RETRY_INTERVAL"
  validate_timeout LIFECYCLE_LOCK_TIMEOUT "$LIFECYCLE_LOCK_TIMEOUT"
}

acquire_lifecycle_lock() {
  local start=$SECONDS owner
  mkdir -p "$NOMAD_DATA_DIR"
  while ! mkdir "$LIFECYCLE_LOCK_DIR" 2>/dev/null; do
    owner="$(cat "$LIFECYCLE_LOCK_DIR/pid" 2>/dev/null || true)"
    if [[ "$owner" =~ ^[1-9][0-9]*$ ]] && ! kill -0 "$owner" 2>/dev/null; then
      rm -f "$LIFECYCLE_LOCK_DIR/pid"
      rmdir "$LIFECYCLE_LOCK_DIR" 2>/dev/null || true
      continue
    fi
    (( SECONDS - start < LIFECYCLE_LOCK_TIMEOUT )) || die "Another lifecycle operation holds $LIFECYCLE_LOCK_DIR (PID ${owner:-unknown}). Wait for it or remove a stale lock after verifying its owner is gone."
    sleep "$RETRY_INTERVAL"
  done
  printf '%s\n' "$$" >"$LIFECYCLE_LOCK_DIR/pid"
  LIFECYCLE_LOCK_HELD=true
}

release_lifecycle_lock() {
  if [[ "$LIFECYCLE_LOCK_HELD" == true && "$(cat "$LIFECYCLE_LOCK_DIR/pid" 2>/dev/null || true)" == "$$" ]]; then
    rm -f "$LIFECYCLE_LOCK_DIR/pid"
    rmdir "$LIFECYCLE_LOCK_DIR" 2>/dev/null || true
  fi
  LIFECYCLE_LOCK_HELD=false
}

require_json_tools() {
  require_command curl
  require_command jq
  require_command nomad
}

nomad_api_get() {
  curl --silent --show-error --fail --connect-timeout 2 --max-time 5 "$NOMAD_ADDR$1"
}

nomad_api_ready() {
  nomad_api_get /v1/agent/self >/dev/null 2>&1
}

nomad_agent_compatible() {
  local self data_dir dev_mode alloc_dir state_dir
  self="$(nomad_api_get /v1/agent/self 2>/dev/null)" || return 1
  data_dir="$(jq -r '.config.DataDir // .Config.DataDir // empty' <<<"$self")"
  dev_mode="$(jq -r '.config.DevMode // .Config.DevMode // false' <<<"$self")"
  alloc_dir="$(jq -r '.config.Client.AllocDir // .Config.Client.AllocDir // .config.AllocDir // .Config.AllocDir // empty' <<<"$self")"
  state_dir="$(jq -r '.config.Client.StateDir // .Config.Client.StateDir // .config.StateDir // .Config.StateDir // empty' <<<"$self")"
  [[ "$dev_mode" == true && "$data_dir" == "$NOMAD_DATA_DIR" ]] || return 1
  [[ -z "$alloc_dir" || "$alloc_dir" == "$NOMAD_DATA_DIR/alloc" ]] || return 1
  [[ -z "$state_dir" || "$state_dir" == "$NOMAD_DATA_DIR/state" ]] || return 1
}

nomad_process_matches_owned_agent() {
  local pid="$1" command_line owner_start process_start
  [[ "$pid" =~ ^[1-9][0-9]*$ ]] || return 1
  kill -0 "$pid" 2>/dev/null || return 1
  owner_start="$(cat "$NOMAD_OWNER_FILE" 2>/dev/null || true)"
  [[ -n "$owner_start" ]] || return 1
  command_line="$(ps -p "$pid" -o command= 2>/dev/null || true)"
  [[ "$command_line" == *nomad* && "$command_line" == *agent* && "$command_line" == *-dev* && "$command_line" == *"$NOMAD_DATA_DIR"* && "$command_line" == *"$NOMAD_DATA_DIR/alloc"* && "$command_line" == *"$NOMAD_DATA_DIR/state"* ]] || return 1
  process_start="$(ps -p "$pid" -o lstart= 2>/dev/null | awk '{$1=$1;print}')"
  [[ -n "$process_start" && "$process_start" == "$owner_start" ]]
}

port_4646_is_open() {
  nc -z -w 1 127.0.0.1 4646 >/dev/null 2>&1
}

docker_engine_ready() {
  docker info --format '{{.ServerVersion}}' >/dev/null 2>&1
}

ensure_docker_engine() {
  require_command docker
  if docker_engine_ready; then
    log '[OK] Docker Desktop running'
    return
  fi
  command -v open >/dev/null 2>&1 || die "Docker engine is unavailable and macOS 'open' is not available. Start Docker Desktop manually."
  log 'Docker Desktop is not ready; opening Docker Desktop...'
  open -a Docker >/dev/null 2>&1 || die "Could not start Docker Desktop. Open it manually, then rerun start.sh."
  local start=$SECONDS
  until docker_engine_ready; do
    (( SECONDS - start < DOCKER_TIMEOUT )) || die "Docker engine did not become available within ${DOCKER_TIMEOUT}s. Check Docker Desktop and retry."
    sleep "$RETRY_INTERVAL"
  done
  log '[OK] Docker Desktop running'
}

image_exists() { docker image inspect "$IMAGE_NAME" >/dev/null 2>&1; }

build_image() {
  log "Building $IMAGE_NAME for linux/arm64..."
  docker build --platform linux/arm64 -t "$IMAGE_NAME" "$PSP_ROOT" || die "Docker image build failed. Review the build output above."
  log '[OK] Docker image built'
}

image_id() {
  docker image inspect --format '{{.Id}}' "$IMAGE_NAME"
}

ensure_nomad_agent() {
  local pid='' start owner_start
  mkdir -p "$NOMAD_DATA_DIR/alloc" "$NOMAD_DATA_DIR/state"

  if [[ -f "$NOMAD_PID_FILE" ]]; then
    pid="$(cat "$NOMAD_PID_FILE" 2>/dev/null || true)"
    if nomad_process_matches_owned_agent "$pid"; then
      if ! nomad_agent_compatible; then
        start=$SECONDS
        until nomad_agent_compatible; do
          (( SECONDS - start < NOMAD_TIMEOUT )) || die "The Nomad process recorded in $NOMAD_PID_FILE is running, but its API configuration is not compatible with this project. It was left untouched."
          sleep "$RETRY_INTERVAL"
        done
      fi
      NOMAD_OWNED_BY_SCRIPT=true
      log '[OK] Nomad agent running (owned by this script)'
      return
    fi
    rm -f "$NOMAD_PID_FILE" "$NOMAD_OWNER_FILE"
  fi

  if nomad_api_ready; then
    if ! nomad_agent_compatible; then
      die "A Nomad API is already responding at $NOMAD_ADDR, but it is not the expected dev agent using data directory '$NOMAD_DATA_DIR'. It was left untouched; stop or reconfigure it yourself."
    fi
    NOMAD_OWNED_BY_SCRIPT=false
    log '[OK] Compatible Nomad agent already running (not owned by this script)'
    return
  fi

  if port_4646_is_open; then
    die "Port 4646 is occupied, but the listener is not a compatible Nomad API. The process was left untouched."
  fi

  log 'Starting Nomad dev agent...'
  nohup nomad agent -dev \
    -data-dir="$NOMAD_DATA_DIR" \
    -alloc-dir="$NOMAD_DATA_DIR/alloc" \
    -state-dir="$NOMAD_DATA_DIR/state" \
    >>"$NOMAD_LOG_FILE" 2>&1 </dev/null &
  pid=$!
  printf '%s\n' "$pid" >"$NOMAD_PID_FILE"
  owner_start="$(ps -p "$pid" -o lstart= 2>/dev/null | awk '{$1=$1;print}')"
  [[ -n "$owner_start" ]] || die "Could not record the Nomad process start time. The process was not marked as owned."
  printf '%s\n' "$owner_start" >"$NOMAD_OWNER_FILE"
  NOMAD_OWNED_BY_SCRIPT=true

  start=$SECONDS
  until nomad_agent_compatible; do
    if ! kill -0 "$pid" 2>/dev/null; then
      die "Nomad exited during startup. Check $NOMAD_LOG_FILE for details."
    fi
    (( SECONDS - start < NOMAD_TIMEOUT )) || die "Nomad API did not become ready within ${NOMAD_TIMEOUT}s. Check $NOMAD_LOG_FILE."
    sleep "$RETRY_INTERVAL"
  done
  log "[OK] Nomad agent running (PID $pid)"
}

wait_for_nomad_node() {
  local start=$SECONDS nodes
  until nodes="$(nomad_api_get /v1/nodes 2>/dev/null)" && jq -e 'any(.[]; .Status == "ready")' <<<"$nodes" >/dev/null; do
    (( SECONDS - start < NOMAD_TIMEOUT )) || die "Nomad API is responding, but no local node became ready within ${NOMAD_TIMEOUT}s. Check $NOMAD_LOG_FILE."
    sleep "$RETRY_INTERVAL"
  done
  log '[OK] Nomad node ready'
}

job_allocations_json() {
  nomad_api_get "/v1/job/$JOB_NAME/allocations?all=true"
}

active_allocations_json() {
  local allocations
  allocations="$(job_allocations_json 2>/dev/null)" || { printf '[]'; return; }
  jq -c --arg group "$TASK_GROUP" '[.[] | select(.TaskGroup == $group and .DesiredStatus == "run" and .ClientStatus != "complete" and .ClientStatus != "failed" and .ClientStatus != "lost")] | sort_by(.CreateTime) | reverse' <<<"$allocations"
}

running_allocations_json() {
  active_allocations_json | jq -c '[.[] | select(.ClientStatus == "running")]'
}

allocation_detail_json() {
  nomad_api_get "/v1/allocation/$1"
}

allocation_http_port() {
  jq -r '[.AllocatedResources.Shared.Networks[]?.DynamicPorts[]?, .Resources.Networks[]?.DynamicPorts[]?] | map(select((.Label // .Name // "") == "http")) | first | .Value // empty'
}

allocation_container_id() {
  jq -r --arg task "$TASK_NAME" '[.TaskStates[$task].Events[]? | select(.Type == "Started") | .Details.container_id // empty] | last // empty'
}

allocation_app_info() {
  local port="$1"
  curl --silent --show-error --fail --connect-timeout 1 --max-time 3 "http://127.0.0.1:$port/api/v1/info"
}

allocation_health() {
  local port="$1" health
  health="$(curl --silent --show-error --fail --connect-timeout 1 --max-time 3 "http://127.0.0.1:$port/actuator/health" 2>/dev/null)" || return 1
  [[ "$(jq -r '.status // empty' <<<"$health")" == UP ]]
}

wait_for_allocations() {
  local start=$SECONDS allocations running count
  while true; do
    allocations="$(active_allocations_json)"
    running="$(jq -c '[.[] | select(.ClientStatus == "running")]' <<<"$allocations")"
    count="$(jq 'length' <<<"$running")"
    if (( count >= EXPECTED_ALLOCATIONS )); then
      break
    fi
    (( SECONDS - start < DEPLOY_TIMEOUT )) || die "Only $count/$EXPECTED_ALLOCATIONS allocations are running after ${DEPLOY_TIMEOUT}s. Run ./status.sh and ./logs.sh to inspect the failure."
    sleep "$RETRY_INTERVAL"
  done
  log "[OK] $EXPECTED_ALLOCATIONS/$EXPECTED_ALLOCATIONS allocations running"

  start=$SECONDS
  while true; do
    running="$(running_allocations_json)"
    count="$(jq 'length' <<<"$running")"
    local healthy=0 id detail port
    while IFS= read -r id; do
      [[ -n "$id" ]] || continue
      detail="$(allocation_detail_json "$id" 2>/dev/null || printf '{}')"
      port="$(allocation_http_port <<<"$detail")"
      if [[ -n "$port" ]] && allocation_health "$port"; then
        ((healthy += 1))
      fi
    done < <(jq -r '.[].ID' <<<"$running")
    if (( count >= EXPECTED_ALLOCATIONS && healthy >= EXPECTED_ALLOCATIONS )); then
      log '[OK] All application health checks passed'
      return
    fi
    (( SECONDS - start < HEALTH_TIMEOUT )) || die "Only $healthy/$EXPECTED_ALLOCATIONS running allocations passed health checks within ${HEALTH_TIMEOUT}s. Run ./status.sh and ./logs.sh."
    sleep "$RETRY_INTERVAL"
  done
}

print_deployment_summary() {
  local allocations id detail port info instance version
  allocations="$(running_allocations_json)"
  printf '\n========================================\n     PSP - Local Nomad Environment\n========================================\n\n'
  printf 'INSTANCE\tPORT\tHEALTH\n'
  while IFS= read -r id; do
    [[ -n "$id" ]] || continue
    detail="$(allocation_detail_json "$id")"
    port="$(allocation_http_port <<<"$detail")"
    info="$(allocation_app_info "$port" 2>/dev/null || printf '{}')"
    instance="$(jq -r '.instanceId // "unknown"' <<<"$info")"
    version="$(jq -r '.version // "unknown"' <<<"$info")"
    printf '%s\t%s\t%s (version %s)\n' "$instance" "$port" UP "$version"
  done < <(jq -r '.[].ID' <<<"$allocations")
  printf '\nNomad Dashboard:\n%s/ui/jobs\n\nApplication endpoints:\n' "$NOMAD_ADDR"
  while IFS= read -r id; do
    [[ -n "$id" ]] || continue
    detail="$(allocation_detail_json "$id")"
    port="$(allocation_http_port <<<"$detail")"
    printf 'http://127.0.0.1:%s/api/v1/info\n' "$port"
  done < <(jq -r '.[].ID' <<<"$allocations")
  printf '\n========================================\n'
}

check_owned_pid_file() {
  local pid
  [[ -f "$NOMAD_PID_FILE" ]] || return 1
  pid="$(cat "$NOMAD_PID_FILE" 2>/dev/null || true)"
  nomad_process_matches_owned_agent "$pid"
}
