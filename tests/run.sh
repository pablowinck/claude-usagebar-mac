#!/usr/bin/env bash
# Harness de caixa-preta: roda o plugin com fixtures e checa substrings na saída.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
PLUGIN="./claude-usage.5m.sh"

pass=0
fail=0

_dump() { printf '%s\n' "      ${1//$'\n'/$'\n      '}"; }  # imprime indentado p/ debug

assert_contains() { # $1 desc, $2 substring esperada, $3 saída
  if grep -qF -- "$2" <<<"$3"; then
    echo "  ok: $1"
    pass=$((pass + 1))
  else
    echo "  FAIL: $1"
    echo "    esperado conter: [$2]"
    echo "    saída:"; _dump "$3"
    fail=$((fail + 1))
  fi
}

assert_absent() { # $1 desc, $2 substring proibida, $3 saída
  if grep -qF -- "$2" <<<"$3"; then
    echo "  FAIL: $1"
    echo "    não deveria conter: [$2]"
    echo "    saída:"; _dump "$3"
    fail=$((fail + 1))
  else
    echo "  ok: $1"
    pass=$((pass + 1))
  fi
}

bar_line() { head -n1 <<<"$1"; }  # primeira linha = texto da barra

echo "== caso normal (session 62 vence, amarelo) =="
out="$(CLAUDE_USAGE_FIXTURE=tests/fixtures/normal.json bash "$PLUGIN")"
assert_contains "barra mostra 5h 62% amarelo" "🟡 5h 62%" "$(bar_line "$out")"
assert_contains "dropdown sessao"  "Sessão (5h)   62%"  "$out"
assert_contains "dropdown semana"  "Semana (7d)   18%"  "$out"
assert_absent   "sem linha Sonnet quando ausente" "Sonnet (7d)" "$out"
assert_contains "dropdown reset sessao" "1h 30m" "$out"
assert_contains "extra usage sem cifrao duplicado" "Extra usage   \$0.00 / \$0.00" "$out"
assert_absent   "sem markup pango residual" "span" "$out"
assert_contains "acao TUI"     "Abrir TUI completa" "$out"
assert_contains "acao refresh" "Refresh agora"      "$out"

echo
echo "== caso weekly vence (45, verde) =="
out="$(CLAUDE_USAGE_FIXTURE=tests/fixtures/weekly_green.json bash "$PLUGIN")"
assert_contains "barra mostra 7d 45% verde" "🟢 7d 45%" "$(bar_line "$out")"
assert_contains "sonnet aparece" "Sonnet (7d)   12%" "$out"

echo
echo "== caso extremo (100, vermelho) =="
out="$(CLAUDE_USAGE_FIXTURE=tests/fixtures/critical.json bash "$PLUGIN")"
assert_contains "barra mostra 5h 100% vermelho" "🔴 5h 100%" "$(bar_line "$out")"
assert_contains "extra usage formatado" "\$1.50 / \$5.00" "$out"

echo
echo "== caso sem dados (text vazio) =="
out="$(CLAUDE_USAGE_FIXTURE=tests/fixtures/nodata.json bash "$PLUGIN")"
assert_contains "barra estado neutro" "⚪ –" "$(bar_line "$out")"
assert_contains "dica de login" "Faça login no Claude Code" "$out"

echo
echo "== caso deps ausentes (motor inexistente) =="
out="$(AI_USAGEBAR_BIN=/nonexistent/ai-usagebar bash "$PLUGIN")"
assert_contains "barra estado setup" "⚪ setup" "$(bar_line "$out")"
assert_contains "dica de install" "install.sh" "$out"

echo
echo "Resultado: $pass ok, $fail fail"
[[ $fail -eq 0 ]]
