#!/usr/bin/env bash

set -uo pipefail
# shellcheck disable=SC1091
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

CLAUDE_USAGE_ERROR='Claude sem dados; faça login no Claude Code'
CLAUDE_USAGE_FORMAT='{session_pct};{weekly_pct};{sonnet_pct};{session_reset};{weekly_reset};{sonnet_reset};{extra_spent};{extra_limit}'

claude_usage_raw_json() {
  if [[ -n "${CLAUDE_USAGE_FIXTURE:-}" ]]; then
    cat -- "$CLAUDE_USAGE_FIXTURE" 2>/dev/null
    return $?
  fi
  : "${AI_USAGEBAR_BIN:=ai-usagebar}"
  "$AI_USAGEBAR_BIN" --vendor anthropic --json --format "$CLAUDE_USAGE_FORMAT" 2>/dev/null
}

claude_usage_error_json() {
  jq -n --arg message "$CLAUDE_USAGE_ERROR" \
    '{id:"claude",name:"Claude",enabled:true,status:"error",icon:"assets/icons/claude.png",windows:[],critical:null,extra:null,error:$message}'
}

claude_usage_parse_fields() {
  local cleaned="$1" field_count fields
  field_count="$(jq -nr --arg value "$cleaned" '$value | split(";") | length')"
  IFS=';' read -r CLAUDE_SESSION_PCT CLAUDE_WEEKLY_PCT CLAUDE_SONNET_PCT \
    CLAUDE_SESSION_RESET CLAUDE_WEEKLY_RESET CLAUDE_SONNET_RESET \
    CLAUDE_EXTRA_SPENT CLAUDE_EXTRA_LIMIT <<<"$cleaned"
  fields="$CLAUDE_SESSION_PCT;$CLAUDE_WEEKLY_PCT;$CLAUDE_SONNET_PCT;$CLAUDE_SESSION_RESET;$CLAUDE_WEEKLY_RESET;$CLAUDE_SONNET_RESET;$CLAUDE_EXTRA_SPENT;$CLAUDE_EXTRA_LIMIT"
  [[ "$field_count" == 8 && "$fields" == "$cleaned" ]] || return 1
  provider_valid_percent "$CLAUDE_SESSION_PCT" || return 1
  provider_valid_percent "$CLAUDE_WEEKLY_PCT" || return 1
  provider_valid_percent "$CLAUDE_SONNET_PCT" || return 1
  provider_valid_reset "$CLAUDE_SESSION_RESET" || return 1
  provider_valid_reset "$CLAUDE_WEEKLY_RESET" || return 1
  provider_valid_reset "$CLAUDE_SONNET_RESET" || return 1
  if [[ -n "$CLAUDE_EXTRA_SPENT" || -n "$CLAUDE_EXTRA_LIMIT" ]]; then
    provider_valid_money "$CLAUDE_EXTRA_SPENT" || return 1
    provider_valid_money "$CLAUDE_EXTRA_LIMIT" || return 1
  fi
}

claude_usage_normalize_resets() {
  [[ -n "$CLAUDE_SESSION_RESET" ]] || CLAUDE_SESSION_RESET='—'
  [[ -n "$CLAUDE_WEEKLY_RESET" ]] || CLAUDE_WEEKLY_RESET='—'
  [[ -n "$CLAUDE_SONNET_RESET" ]] || CLAUDE_SONNET_RESET='—'
}

claude_usage_choose_critical() {
  CLAUDE_CRITICAL_ID=session
  CLAUDE_CRITICAL_PCT="$CLAUDE_SESSION_PCT"
  if (( CLAUDE_WEEKLY_PCT > CLAUDE_CRITICAL_PCT )); then
    CLAUDE_CRITICAL_ID=weekly
    CLAUDE_CRITICAL_PCT="$CLAUDE_WEEKLY_PCT"
  fi
  if (( CLAUDE_SONNET_PCT > CLAUDE_CRITICAL_PCT )); then
    CLAUDE_CRITICAL_ID=sonnet
    CLAUDE_CRITICAL_PCT="$CLAUDE_SONNET_PCT"
  fi
}

claude_usage_build_object() {
  local extra='null'
  if [[ -n "$CLAUDE_EXTRA_SPENT" || -n "$CLAUDE_EXTRA_LIMIT" ]]; then
    extra="$(jq -cn --arg spent "$CLAUDE_EXTRA_SPENT" --arg limit "$CLAUDE_EXTRA_LIMIT" '{spent:$spent,limit:$limit}')"
  fi
  jq -n --arg sp "$CLAUDE_SESSION_PCT" --arg wp "$CLAUDE_WEEKLY_PCT" \
    --arg sop "$CLAUDE_SONNET_PCT" --arg sr "$CLAUDE_SESSION_RESET" \
    --arg wr "$CLAUDE_WEEKLY_RESET" --arg sor "$CLAUDE_SONNET_RESET" \
    --arg critical_id "$CLAUDE_CRITICAL_ID" --argjson critical_pct "$CLAUDE_CRITICAL_PCT" \
    --argjson extra "$extra" \
    '{id:"claude",name:"Claude",enabled:true,status:"ok",icon:"assets/icons/claude.png",
      windows:[
        {id:"session",label:"5h",percent_used:($sp|tonumber),reset:$sr,source:"ai-usagebar"},
        {id:"weekly",label:"7d",percent_used:($wp|tonumber),reset:$wr,source:"ai-usagebar"},
        {id:"sonnet",label:"Sonnet",percent_used:($sop|tonumber),reset:$sor,source:"ai-usagebar"}],
      extra:$extra,
      critical:{window_id:$critical_id,percent_used:$critical_pct},error:null}'
}

provider_claude_json() {
  local raw raw_status text cleaned
  raw="$(claude_usage_raw_json 2>/dev/null)"
  raw_status=$?
  if [[ $raw_status -ne 0 ]] || [[ -z "$raw" ]]; then
    claude_usage_error_json
    return 1
  fi
  if ! text="$(provider_read_waybar_text "$raw")" || [[ -z "$text" ]]; then
    claude_usage_error_json
    return 1
  fi
  if ! cleaned="$(provider_extract_pango_payload "$text")"; then
    claude_usage_error_json
    return 1
  fi
  if ! claude_usage_parse_fields "$cleaned"; then
    claude_usage_error_json
    return 1
  fi
  claude_usage_normalize_resets
  claude_usage_choose_critical
  claude_usage_build_object
}
