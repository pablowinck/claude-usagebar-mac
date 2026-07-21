#!/usr/bin/env bash

set -uo pipefail
# shellcheck disable=SC1091
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

OPENAI_CODEX_ERROR='OpenAI/Codex sem OAuth local válido; execute codex login'
OPENAI_CODEX_FORMAT='{oai_session_pct};{oai_weekly_pct};{oai_session_reset};{oai_weekly_reset};{oai_credit_balance}'

openai_codex_engine_command() {
  local engine="${AI_USAGEBAR_OPENAI_BIN:-${AI_USAGEBAR_BIN:-ai-usagebar}}"
  command -v "$engine" >/dev/null 2>&1 || return 127
  "$engine" --vendor openai --json --format "$OPENAI_CODEX_FORMAT" 2>/dev/null
}

openai_codex_raw_json() {
  if [[ -n "${OPENAI_CODEX_FIXTURE:-}" ]]; then
    cat -- "$OPENAI_CODEX_FIXTURE" 2>/dev/null
    return $?
  fi
  openai_codex_engine_command
}

openai_codex_error_json() {
  jq -n --arg message "$OPENAI_CODEX_ERROR" \
    '{id:"openai-codex",name:"OpenAI/Codex",enabled:true,status:"error",icon:"assets/icons/openai-codex.png",windows:[],critical:null,extra:null,error:$message}'
}

openai_codex_parse_fields() {
  local cleaned="$1" field_count fields
  field_count="$(jq -nr --arg value "$cleaned" '$value | split(";") | length')"
  IFS=';' read -r OPENAI_SESSION_PCT OPENAI_WEEKLY_PCT OPENAI_SESSION_RESET \
    OPENAI_WEEKLY_RESET OPENAI_CREDIT_BALANCE <<<"$cleaned"
  fields="$OPENAI_SESSION_PCT;$OPENAI_WEEKLY_PCT;$OPENAI_SESSION_RESET;$OPENAI_WEEKLY_RESET;$OPENAI_CREDIT_BALANCE"
  [[ "$field_count" == 5 && "$fields" == "$cleaned" ]] || return 1
  provider_valid_percent "$OPENAI_SESSION_PCT" && provider_valid_percent "$OPENAI_WEEKLY_PCT" || return 1
  provider_valid_reset "$OPENAI_SESSION_RESET" && provider_valid_reset "$OPENAI_WEEKLY_RESET" || return 1
  provider_valid_credit "$OPENAI_CREDIT_BALANCE"
}

openai_codex_choose_critical() {
  OPENAI_CRITICAL_ID=session
  OPENAI_CRITICAL_PCT="$OPENAI_SESSION_PCT"
  if (( OPENAI_WEEKLY_PCT > OPENAI_CRITICAL_PCT )); then
    OPENAI_CRITICAL_ID=weekly
    OPENAI_CRITICAL_PCT="$OPENAI_WEEKLY_PCT"
  fi
}

openai_codex_build_object() {
  local credit=null
  if [[ "$OPENAI_CREDIT_BALANCE" != n/a && "$OPENAI_CREDIT_BALANCE" != null ]]; then
    if provider_valid_money "$OPENAI_CREDIT_BALANCE"; then
      credit="\"$OPENAI_CREDIT_BALANCE\""
    else
      credit="$OPENAI_CREDIT_BALANCE"
    fi
  fi
  jq -n --arg sp "$OPENAI_SESSION_PCT" --arg wp "$OPENAI_WEEKLY_PCT" \
    --arg sr "$OPENAI_SESSION_RESET" --arg wr "$OPENAI_WEEKLY_RESET" \
    --argjson credit "$credit" --arg critical_id "$OPENAI_CRITICAL_ID" \
    --argjson critical_pct "$OPENAI_CRITICAL_PCT" \
    '{id:"openai-codex",name:"OpenAI/Codex",enabled:true,status:"ok",icon:"assets/icons/openai-codex.png",
      windows:[
        {id:"session",label:"5h",percent_used:($sp|tonumber),reset:$sr,source:"ai-usagebar"},
        {id:"weekly",label:"7d",percent_used:($wp|tonumber),reset:$wr,source:"ai-usagebar"}],
      extra:{credit_balance:$credit},critical:{window_id:$critical_id,percent_used:$critical_pct},error:null}'
}

provider_openai_codex_json() {
  local raw raw_status text cleaned
  raw="$(openai_codex_raw_json 2>/dev/null)"
  raw_status=$?
  if [[ $raw_status -ne 0 ]] || [[ -z "$raw" ]]; then
    openai_codex_error_json
    return 1
  fi
  if ! text="$(provider_read_waybar_text "$raw")" || [[ -z "$text" ]]; then
    openai_codex_error_json
    return 1
  fi
  if ! cleaned="$(provider_extract_pango_payload "$text")" || [[ -z "$cleaned" ]] ||
    ! openai_codex_parse_fields "$cleaned"; then
    openai_codex_error_json
    return 1
  fi
  openai_codex_choose_critical
  openai_codex_build_object
}
