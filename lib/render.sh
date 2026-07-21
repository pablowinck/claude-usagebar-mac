#!/usr/bin/env bash

set -uo pipefail

YELLOW_AT=50
RED_AT=80

render_header_indicator() {
  local percent="$1"
  if (( percent >= RED_AT )); then
    printf '%s' '🔴'
  elif (( percent >= YELLOW_AT )); then
    printf '%s' '🟡'
  else
    printf '%s' '🟢'
  fi
}

render_tui_action() {
  local configured="${AI_USAGEBAR_TUI_BIN:-ai-usagebar-tui}" resolved
  resolved="$(command -v "$configured" 2>/dev/null)" || return 0
  [[ -x "$resolved" ]] || return 0
  [[ "$resolved" =~ ^/[A-Za-z0-9._/-]+$ ]] || return 0
  printf 'Abrir TUI completa | bash=%s terminal=true\n' "$resolved"
}

render_provider_header() {
  local provider_json="$1" status percent label indicator
  status="$(jq -r '.status' <<<"$provider_json")"
  if [[ "$status" == error ]]; then
    printf '%s\n' '⚪ !'
    return
  fi
  percent="$(jq -r '.critical.percent_used' <<<"$provider_json")"
  label="$(jq -r '.critical.window_id' <<<"$provider_json")"
  [[ "$label" == session ]] && label=5h
  [[ "$label" == weekly ]] && label=7d
  [[ "$label" == sonnet ]] && label=Sonnet
  indicator="$(render_header_indicator "$percent")"
  printf '%s %s %s%%\n' "$indicator" "$label" "$percent"
}

render_window_lines() {
  local provider_json="$1" label percent reset source
  while IFS=$'\t' read -r label percent reset source; do
    case "$label" in
      5h) label='Sessão (5h)' ;;
      7d) label='Semana (7d)' ;;
      Sonnet) label='Sonnet (7d)' ;;
    esac
    printf '%s   %s%% USADO — Reinicia em %s — Fonte: %s\n' \
      "$label" "$percent" "$reset" "$source"
  done < <(jq -r '.windows[] | [.label,.percent_used,.reset,.source] | @tsv' <<<"$provider_json")
}

render_critical_label() {
  case "$1" in
    session) printf '%s' 5h ;;
    weekly) printf '%s' 7d ;;
    sonnet) printf '%s' 'Sonnet 7d' ;;
  esac
}

render_extra_line() {
  local provider_id="$1" provider_json="$2"
  if [[ "$provider_id" == claude ]]; then
    jq -e '.extra != null' >/dev/null 2>&1 <<<"$provider_json" || return 0
    printf 'Uso extra   %s / %s\n' \
      "$(jq -r '.extra.spent' <<<"$provider_json")" "$(jq -r '.extra.limit' <<<"$provider_json")"
  else
    printf 'Crédito disponível   %s\n' "$(jq -r '.extra.credit_balance // "n/a"' <<<"$provider_json")"
  fi
}

render_menu() {
  local provider_json="$1" provider_id name status
  provider_id="$(jq -r '.id' <<<"$provider_json")"
  name="$(jq -r '.name' <<<"$provider_json")"
  status="$(jq -r '.status' <<<"$provider_json")"
  printf '%s\n' '---' "$name"
  if [[ "$status" == error ]]; then
    printf 'Erro: %s\n' "$(jq -r '.error' <<<"$provider_json")"
  else
    render_window_lines "$provider_json"
    printf 'Janela crítica: %s %s%%\n' \
      "$(render_critical_label "$(jq -r '.critical.window_id' <<<"$provider_json")")" \
      "$(jq -r '.critical.percent_used' <<<"$provider_json")"
    render_extra_line "$provider_id" "$provider_json"
    [[ "$provider_id" == claude ]] && render_tui_action
  fi
  printf '%s\n' 'Atualizar agora | refresh=true'
}

render_swiftbar() {
  local provider_json="$1" icon_root="$2"
  render_provider_header "$provider_json" "$icon_root" || return 1
  render_menu "$provider_json"
}
