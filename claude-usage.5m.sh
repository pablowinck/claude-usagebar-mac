#!/usr/bin/env bash
# <xbar.title>Claude UsageBar</xbar.title>
# <xbar.desc>Consumo do plano Claude na menu bar via ai-usagebar</xbar.desc>
# <xbar.author>Pablo Winter</xbar.author>
# <swiftbar.hideRunInTerminal>true</swiftbar.hideRunInTerminal>
# <swiftbar.hideAbout>true</swiftbar.hideAbout>
set -uo pipefail

# SwiftBar roda com o PATH mínimo do launchd; garante acesso ao motor (cargo) e brew bins.
export PATH="$HOME/.cargo/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"

YELLOW_AT=50
RED_AT=80
: "${AI_USAGEBAR_BIN:=ai-usagebar}"
: "${AI_USAGEBAR_TUI_BIN:=ai-usagebar-tui}"
: "${JQ_BIN:=jq}"
FORMAT='{session_pct};{weekly_pct};{sonnet_pct};{session_reset};{weekly_reset};{sonnet_reset};{extra_spent};{extra_limit}'

# --- deps ---
emit_setup() {
  echo "⚪ setup"
  echo "---"
  echo "Dependências faltando (ai-usagebar / jq)"
  echo "Rode o install.sh do projeto para instalar"
  exit 0
}

command -v "$JQ_BIN" >/dev/null 2>&1 || emit_setup
if [[ -z "${CLAUDE_USAGE_FIXTURE:-}" ]]; then
  command -v "$AI_USAGEBAR_BIN" >/dev/null 2>&1 || emit_setup
fi

# --- fetch (fixture nos testes, motor real em produção) ---
if [[ -n "${CLAUDE_USAGE_FIXTURE:-}" ]]; then
  json="$(cat "$CLAUDE_USAGE_FIXTURE" 2>/dev/null || true)"
else
  json="$("$AI_USAGEBAR_BIN" --vendor anthropic --json --format "$FORMAT" 2>/dev/null || true)"
fi

text="$(printf '%s' "$json" | "$JQ_BIN" -r '.text // empty' 2>/dev/null || true)"

# O motor envelopa o campo text em markup Pango (<span foreground=...>...</span>);
# removemos as tags antes de parsear os campos.
# shellcheck disable=SC2001
text="$(printf '%s' "$text" | sed 's/<[^>]*>//g')"

if [[ -z "$text" ]]; then
  echo "⚪ –"
  echo "---"
  echo "Sem dados de uso"
  echo "Faça login no Claude Code (rode: claude) e tente de novo"
  echo "---"
  echo "Refresh agora | refresh=true"
  exit 0
fi

# --- parse ---
IFS=';' read -r s_pct w_pct so_pct s_res w_res so_res e_spent e_limit <<<"$text"

is_int() { [[ "${1:-}" =~ ^[0-9]+$ ]]; }
is_int "$s_pct"  || s_pct=0
is_int "$w_pct"  || w_pct=0
is_int "$so_pct" || so_pct=0

# --- janela mais crítica ---
crit_label="5h"; crit_pct=$s_pct
if (( w_pct  > crit_pct )); then crit_label="7d";     crit_pct=$w_pct;  fi
if (( so_pct > crit_pct )); then crit_label="Sonnet"; crit_pct=$so_pct; fi

if   (( crit_pct >= RED_AT ));    then emoji="🔴"
elif (( crit_pct >= YELLOW_AT )); then emoji="🟡"
else emoji="🟢"; fi

tui="$(command -v "$AI_USAGEBAR_TUI_BIN" 2>/dev/null || echo "$AI_USAGEBAR_TUI_BIN")"

# --- render SwiftBar ---
echo "${emoji} ${crit_label} ${crit_pct}%"
echo "---"
echo "Sessão (5h)   ${s_pct}%   reset ${s_res:-—}"
echo "Semana (7d)   ${w_pct}%   reset ${w_res:-—}"
if (( so_pct > 0 )) || [[ "${so_res:-—}" != "—" ]]; then
  echo "Sonnet (7d)   ${so_pct}%   reset ${so_res:-—}"
fi
# e_spent/e_limit já vêm com o símbolo de moeda do motor (ex.: $2206.91)
echo "Extra usage   ${e_spent:-—} / ${e_limit:-—}"
echo "---"
echo "Abrir TUI completa | bash=${tui} terminal=true"
echo "Refresh agora | refresh=true"
