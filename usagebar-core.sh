#!/usr/bin/env bash
# <xbar.title>UsageBar core</xbar.title>
# <xbar.desc>Core compartilhado dos indicadores por provider</xbar.desc>
# <xbar.author>Pablo Winter</xbar.author>
# <swiftbar.hideRunInTerminal>true</swiftbar.hideRunInTerminal>
# <swiftbar.hideAbout>true</swiftbar.hideAbout>
set -uo pipefail

# SwiftBar roda com o PATH mínimo do launchd; garante acesso ao motor (cargo) e brew bins.
export PATH="$HOME/.cargo/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"

CORE_DIR="$(cd "$(dirname -- "$0")" && pwd)"
# shellcheck source=lib/aggregate.sh
source "$CORE_DIR/lib/aggregate.sh"
# shellcheck source=lib/render.sh
source "$CORE_DIR/lib/render.sh"

usagebar_core_provider() {
  [[ "$#" -eq 2 && "$1" == --provider ]] || return 2
  case "$2" in
    claude|openai-codex) printf '%s\n' "$2" ;;
    *) return 2 ;;
  esac
}

main() {
  local provider_id provider_json
  provider_id="$(usagebar_core_provider "$@")" || return $?
  provider_json="$(aggregate_provider_json "$provider_id")" || return $?
  [[ -n "$provider_json" ]] || return 0
  render_swiftbar "$provider_json" "$CORE_DIR"
}

main "$@"
