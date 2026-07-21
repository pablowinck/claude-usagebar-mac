#!/usr/bin/env bash

provider_read_waybar_text() {
  jq -er -s 'if length == 1 and (.[0] | type) == "object" and
    (.[0].text | type) == "string" then .[0].text else error("invalid") end' \
    <<<"$1" 2>/dev/null
}

provider_has_controls() {
  [[ "$1" == *[[:cntrl:]]* ]]
}

provider_extract_pango_payload() {
  local text="$1" payload
  provider_has_controls "$text" && return 1
  if [[ "$text" =~ ^\<span\ [^\<\>]*\>[^\<\>]*\</span\>$ ]]; then
    payload="${text#*>}"
    printf '%s' "${payload%</span>}"
    return 0
  fi
  [[ "$text" != *'<'* && "$text" != *'>'* ]] || return 1
  printf '%s' "$text"
}

provider_valid_percent() {
  [[ "$1" =~ ^(0|[1-9][0-9]?|100)$ ]]
}

provider_valid_reset() {
  [[ "$1" == now || "$1" == '—' || "$1" =~ ^[0-9]+[dhm]( [0-9]+[dhm])*$ ]]
}

provider_valid_money() {
  [[ "$1" =~ ^\$[0-9]+\.[0-9]{2}$ ]]
}

provider_valid_credit() {
  local credit="$1"
  [[ "$credit" == n/a || "$credit" == null ]] && return 0
  provider_valid_money "$credit" && return 0
  [[ "$credit" =~ ^(0|[1-9][0-9]{0,14})(\.[0-9]{1,4})?$ ]]
}
