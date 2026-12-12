#!/usr/bin/env bash
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/nomad-common.sh"

validate_common_timeouts
require_command docker
require_json_tools
export NOMAD_ADDR

printf 'PSP - Local Nomad Status\n\n'
if docker_engine_ready; then
  printf 'Docker engine:     UP (%s)\n' "$(docker info --format '{{.ServerVersion}}')"
else
  printf 'Docker engine:     DOWN\n'
fi

if nomad_api_ready; then
  if nomad_agent_compatible; then
    printf 'Nomad agent:       UP (compatible dev agent)\n'
  else
    printf 'Nomad agent:       UP (incompatible configuration)\n'
  fi
  nodes="$(nomad_api_get /v1/nodes 2>/dev/null || printf '[]')"
  node_ready="$(jq '[.[] | select(.Status == "ready")] | length' <<<"$nodes")"
  printf 'Nomad ready nodes: %s\n' "$node_ready"
  summary="$(nomad_api_get "/v1/job/$JOB_NAME/summary" 2>/dev/null || printf '{}')"
  job_json="$(nomad_api_get "/v1/job/$JOB_NAME" 2>/dev/null || printf '{}')"
  desired="$(jq -r --arg group "$TASK_GROUP" '[.TaskGroups[]? | select(.Name == $group) | .Count] | first // 0' <<<"$job_json")"
  running="$(jq -r --arg group "$TASK_GROUP" '.Summary[$group].Running // 0' <<<"$summary")"
  printf 'Allocations:       %s desired / %s running\n' "$desired" "$running"
  printf '\nALLOCATION\tINSTANCE\tCONTAINER\tPORT\tHEALTH\tVERSION\n'
  allocations="$(active_allocations_json)"
  while IFS= read -r alloc_id; do
    [[ -n "$alloc_id" ]] || continue
    detail="$(allocation_detail_json "$alloc_id" 2>/dev/null || printf '{}')"
    container="$(allocation_container_id <<<"$detail")"
    if [[ -z "$container" ]] && docker_engine_ready; then
      container="$(docker ps --no-trunc --filter "label=com.hashicorp.nomad.alloc_id=$alloc_id" --format '{{.ID}}' | head -n 1)"
    fi
    [[ -n "$container" ]] || container='unknown'
    port="$(allocation_http_port <<<"$detail")"
    instance='unknown'
    version='unknown'
    health='PENDING'
    if [[ -n "$port" ]]; then
      info="$(allocation_app_info "$port" 2>/dev/null || printf '{}')"
      instance="$(jq -r '.instanceId // "unknown"' <<<"$info")"
      version="$(jq -r '.version // "unknown"' <<<"$info")"
      if allocation_health "$port"; then health='UP'; else health='DOWN'; fi
    fi
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$alloc_id" "$instance" "$container" "${port:-unknown}" "$health" "$version"
  done < <(jq -r '.[].ID' <<<"$allocations")
else
  printf 'Nomad agent:       DOWN\nNomad ready nodes: 0\nAllocations:       0 desired / 0 running\n'
fi

printf '\nNomad dashboard: %s/ui/jobs\n' "$NOMAD_ADDR"
