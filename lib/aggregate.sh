#!/usr/bin/env bash

set -uo pipefail
# shellcheck disable=SC1091
AGGREGATE_ROOT="$(dirname "${BASH_SOURCE[0]}")"
# shellcheck disable=SC1091
source "$AGGREGATE_ROOT/config.sh"
# shellcheck disable=SC1091
source "$AGGREGATE_ROOT/providers/claude.sh"
# shellcheck disable=SC1091
source "$AGGREGATE_ROOT/providers/openai-codex.sh"

aggregate_expected_name() {
  [[ "$1" == claude ]] && printf '%s' 'Claude' || printf '%s' 'OpenAI/Codex'
}

aggregate_expected_icon() {
  [[ "$1" == claude ]] && printf '%s' 'assets/icons/claude.png' || printf '%s' 'assets/icons/openai-codex.png'
}

aggregate_error_message() {
  [[ "$1" == claude ]] && printf '%s' "$CLAUDE_USAGE_ERROR" || printf '%s' "$OPENAI_CODEX_ERROR"
}

aggregate_error_json() {
  local provider_id="$1" name icon message
  name="$(aggregate_expected_name "$provider_id")"
  icon="$(aggregate_expected_icon "$provider_id")"
  message="$(aggregate_error_message "$provider_id")"
  jq -cn --arg id "$provider_id" --arg name "$name" --arg icon "$icon" --arg error "$message" \
    '{id:$id,name:$name,enabled:true,status:"error",icon:$icon,windows:[],critical:null,extra:null,error:$error}'
}

aggregate_normalize_provider() {
  jq -ecs 'if length == 1 and (.[0] | type) == "object" then .[0] else empty end' \
    <<<"$1" 2>/dev/null
}

aggregate_valid_provider() {
  local provider_id="$1" provider_json="$2" normalized validation_json name icon error
  name="$(aggregate_expected_name "$provider_id")"
  icon="$(aggregate_expected_icon "$provider_id")"
  error="$(aggregate_error_message "$provider_id")"
  normalized="$(aggregate_normalize_provider "$provider_json")" || return 1
  [[ -n "$normalized" ]] || return 1
  if [[ "$provider_id" == openai-codex ]] &&
    ! provider_valid_credit "$(jq -r '.extra.credit_balance // "n/a"' <<<"$normalized")"; then
    return 1
  fi
  if [[ "$provider_id" == openai-codex ]] &&
    jq -e '.extra.credit_balance | type == "number"' >/dev/null 2>&1 <<<"$normalized"; then
    jq -e '.extra | type == "object" and (keys | sort) == ["credit_balance"]' >/dev/null 2>&1 <<<"$normalized" || return 1
    validation_json="$(jq -c '.extra.credit_balance = "$0.00"' <<<"$normalized")" || return 1
    aggregate_valid_provider "$provider_id" "$validation_json"
    return $?
  fi
  jq -e --arg id "$provider_id" --arg name "$name" --arg icon "$icon" --arg error "$error" '
    type == "object" and
    ((keys | sort) == ["critical","enabled","error","extra","icon","id","name","status","windows"] or
     (keys | sort) == ["critical","enabled","error","icon","id","name","status","windows"]) and
    .id == $id and .name == $name and .enabled == true and .icon == $icon and
    (.status == "ok" or .status == "error") and
    (all(..; (type != "string") or (test("tdd-sentinel|cookie|token|authorization|telemetry"; "i") | not))) and
    if .status == "error" then
      .error == $error and .windows == [] and .critical == null and
      ((has("extra") | not) or .extra == null)
    else
      .error == null and
      (.windows | type == "array" and all(.[];
        type == "object" and (keys | sort) == ["id","label","percent_used","reset","source"] and
        (.percent_used | type == "number" and isfinite and floor == . and . >= 0 and . <= 100) and
        (.reset | type == "string" and test(if $id == "claude" then "^(—|[0-9]+[dhm]( [0-9]+[dhm])*)$" else "^(now|—|[0-9]+[dhm]( [0-9]+[dhm])*)$" end)) and
        .source == "ai-usagebar")) and
      ([.windows[].id] == (if $id == "claude" then ["session","weekly","sonnet"] else ["session","weekly"] end)) and
      (all(.windows[]; ((.id == "session" and .label == "5h") or
        (.id == "weekly" and .label == "7d") or (.id == "sonnet" and .label == "Sonnet")))) and
      (if has("extra") then (.extra == null or
        (if $id == "claude" then (.extra | type == "object" and (keys | sort) == ["limit","spent"] and
          (.spent | type == "string" and test("^\\$[0-9]+\\.[0-9]{2}$")) and
          (.limit | type == "string" and test("^\\$[0-9]+\\.[0-9]{2}$")))
        else (.extra | type == "object" and (keys | sort) == ["credit_balance"] and
          (.credit_balance == null or (.credit_balance | type == "string" and test("^\\$[0-9]+\\.[0-9]{2}$")))) end)) else true end) and
      (.critical | type == "object" and (keys | sort) == ["percent_used","window_id"] and
        (.window_id | type == "string") and (.percent_used | type == "number" and isfinite and floor == . and . >= 0 and . <= 100)) and
      (.critical.window_id as $cid | ([.windows[].id] | index($cid)) != null) and
      (.critical.window_id as $cid | ([.windows[] | select(.id == $cid)][0].percent_used == .critical.percent_used)) and
      (([.windows[].percent_used] | max) as $max |
        .critical.percent_used == $max and .critical.window_id == ([.windows[] | select(.percent_used == $max)][0].id))
    end' \
    >/dev/null 2>&1 <<<"$normalized"
}

aggregate_call_provider() {
  case "$1" in
    claude) provider_claude_json 2>/dev/null; return $? ;;
    openai-codex) provider_openai_codex_json 2>/dev/null; return $? ;;
  esac
  return 1
}

aggregate_provider_enabled() {
  local provider_id="$1" config_json="$2"
  jq -e --arg id "$provider_id" '.providers[$id].enabled == true' \
    >/dev/null 2>&1 <<<"$config_json"
}

aggregate_provider_json() {
  local provider_id="$1" config_json provider_json provider_status
  case "$provider_id" in
    claude|openai-codex) ;;
    *) return 2 ;;
  esac
  config_json="$(load_config_json 2>/dev/null)"
  aggregate_provider_enabled "$provider_id" "$config_json" || return 0
  if provider_json="$(aggregate_call_provider "$provider_id")"; then
    provider_status=0
  else
    provider_status=$?
  fi
  if [[ $provider_status -ne 0 ]] || ! aggregate_valid_provider "$provider_id" "$provider_json"; then
    provider_json="$(aggregate_error_json "$provider_id")"
  fi
  printf '%s\n' "$provider_json"
}

aggregate_enabled_providers() {
  (
    local config_json provider_id provider_json provider_status temporary_file
    umask 077
    temporary_file="$(mktemp "${TMPDIR:-/tmp}/usagebar-aggregate.XXXXXX")" || exit 1
    trap 'rm -f -- "$temporary_file"' EXIT HUP INT TERM
    config_json="$(load_config_json 2>/dev/null)"
    [[ -n "$config_json" ]] || config_json="$DEFAULT_CONFIG"
    while IFS= read -r provider_id; do
      [[ "$provider_id" == claude || "$provider_id" == openai-codex ]] || continue
      if provider_json="$(aggregate_call_provider "$provider_id")"; then
        provider_status=0
      else
        provider_status=$?
      fi
      if [[ $provider_status -ne 0 ]] || ! aggregate_valid_provider "$provider_id" "$provider_json"; then
        provider_json="$(aggregate_error_json "$provider_id")"
      fi
      printf '%s\n' "$provider_json" >>"$temporary_file" || exit 1
    done < <(enabled_provider_ids "$config_json")
    jq -cs '{providers:.}' "$temporary_file"
  )
}
