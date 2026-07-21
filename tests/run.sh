#!/usr/bin/env bash
# Harness de caixa-preta: roda o plugin com fixtures e checa substrings na saída.
# shellcheck disable=SC2016
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
CREDENTIAL_SENTINEL="tdd-sentinel-do-not-print-7f3a"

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

assert_status() { # $1 desc, $2 status observado, $3 status esperado
  if [[ "$2" -eq "$3" ]]; then
    echo "  ok: $1"
    pass=$((pass + 1))
  else
    echo "  FAIL: $1"
    echo "    esperado exit: [$3]"
    echo "    observado exit: [$2]"
    fail=$((fail + 1))
  fi
}

assert_line() { # $1 desc, $2 linha esperada, $3 saída
  if grep -qxF -- "$2" <<<"$3"; then
    echo "  ok: $1"
    pass=$((pass + 1))
  else
    echo "  FAIL: $1"
    echo "    esperado linha: [$2]"
    echo "    saída:"; _dump "$3"
    fail=$((fail + 1))
  fi
}

assert_equals() { # $1 desc, $2 esperado, $3 saída
  if [[ "$2" == "$3" ]]; then
    echo "  ok: $1"
    pass=$((pass + 1))
  else
    echo "  FAIL: $1"
    echo "    esperado: [$2]"
    echo "    saída: [$3]"
    fail=$((fail + 1))
  fi
}

assert_not_equals() {
  if [[ "$2" != "$3" ]]; then
    echo "  ok: $1"
    pass=$((pass + 1))
  else
    echo "  FAIL: $1"
    fail=$((fail + 1))
  fi
}

assert_path_exists() {
  local description="$1" path="$2"
  if [[ -e "$path" ]]; then
    echo "  ok: $description"
    pass=$((pass + 1))
  else
    echo "  FAIL: $description"
    fail=$((fail + 1))
  fi
}

assert_path_absent() {
  local description="$1" path="$2"
  if [[ ! -e "$path" ]]; then
    echo "  ok: $description"
    pass=$((pass + 1))
  else
    echo "  FAIL: $description"
    fail=$((fail + 1))
  fi
}

assert_same_line() { # $1 desc, $2 e $3 substrings na mesma linha, $4 saída
  found=1
  while IFS= read -r line; do
    if [[ "$line" == *"$2"* && "$line" == *"$3"* ]]; then
      found=0
      break
    fi
  done <<<"$4"
  if [[ "$found" -eq 0 ]]; then
    echo "  ok: $1"
    pass=$((pass + 1))
  else
    echo "  FAIL: $1"
    echo "    esperava na mesma linha: [$2] e [$3]"
    echo "    saída:"; _dump "$4"
    fail=$((fail + 1))
  fi
}

run_claude_provider() {
  provider_out="$(CLAUDE_USAGE_FIXTURE="$1" bash -c 'source ./lib/providers/claude.sh; provider_claude_json')"
  provider_status=$?
}

run_openai_provider() {
  provider_out="$(OPENAI_CODEX_FIXTURE="$1" bash -c 'source ./lib/providers/openai-codex.sh; provider_openai_codex_json')"
  provider_status=$?
}

assert_jq() { # $1 desc, $2 jq expression, $3 objeto
  if jq -e "$2" >/dev/null 2>&1 <<<"$3"; then
    echo "  ok: $1"
    pass=$((pass + 1))
  else
    echo "  FAIL: $1"
    echo "    expressão: [$2]"
    echo "    objeto: $3"
    fail=$((fail + 1))
  fi
}

doc_section() {
  local file="$1" heading="$2"
  [[ "$heading" == \#* ]] || heading="## $heading"
  awk -v heading="$heading" '$0 == heading {capture=1; next} capture && ($0 ~ /^## /) {exit} capture {print}' "$file"
}

assert_doc_phrase() { # $1 arquivo, $2 seção, $3 descrição, $4 frase exata
  local file="$1" section="$2" description="$3" phrase="$4" normalized
  normalized="$(doc_section "$file" "$section" | tr '\n' ' ' | tr -s '[:space:]' ' ' | sed 's/[[:space:]]*$//')"
  phrase="$(tr -s '[:space:]' ' ' <<<"$phrase" | sed 's/[[:space:]]*$//')"
  assert_contains "$file [$section] documenta $description" "$phrase" "$normalized"
}

assert_doc_clean() {
  local file="$1" stale content
  content="$(<"$file")"
  for stale in 'claude-usage.5m.sh' 'Claude UsageBar' 'openai-codex-usage' \
    'OPENAI_CODEX_CONNECTOR_BIN' 'lib/parse.sh' 'usagebar.5m.sh'; do
    assert_absent "$file não mantém stale $stale" "$stale" "$content"
  done
}

assert_documented_path() { # $1 arquivo, $2 seção, $3 caminho
  local file="$1" section="$2" path="$3" section_text
  section_text="$(doc_section "$file" "$section")"
  assert_contains "$file [$section] documenta caminho $path" "$path" "$section_text"
  assert_path_exists "$file documenta caminho existente $path" "$path"
}

echo "== documentação multi-provider =="
assert_doc_phrase README.md 'Instalação' seleção 'Por exemplo, responder `s/s/n` para habilitar Claude e OpenAI/Codex e manter Antigravity desabilitado.'
assert_doc_phrase README.md 'Desenvolvimento' motor 'Se o motor estiver ausente, o instalador o instala na revisão SHA pinada; se já estiver instalado, reutiliza-o sem verificar a versão.'
assert_doc_phrase README.md 'Providers e segurança' adapter 'O adaptador OpenAI/Codex valida estritamente o campo `.text`; tooltip, `class` e stderr não são dados.'
assert_doc_phrase README.md 'Providers e segurança' segurança 'O plugin não lê cookies, não faz scraping e não grava credenciais em `config.json`.'
assert_doc_phrase README.md 'Runtime e assets' thresholds 'Thresholds exatos: verde <50%; amarelo 50–79%; vermelho >=80%.'
assert_doc_phrase README.md 'Runtime e assets' header 'eles não são usados como logo/templateImage no cabeçalho SwiftBar.'
assert_doc_phrase README.md 'Runtime e assets' termos 'O **plugin root** é a pasta que o SwiftBar observa. Um **launcher estável** é o script mínimo gerado ali pelo instalador; ele chama a **wrapper versionada** dentro de `current`.'
assert_doc_phrase README.md 'Runtime e assets' nomenclatura 'Os arquivos `usagebar-claude.5m.sh` e `usagebar-openai-codex.5m.sh` no repositório são fontes de wrappers versionadas; o instalador gera launchers estáveis no plugin root, que chamam as wrappers da release ativa em `usagebar-mac/current/`.'
assert_doc_phrase README.md 'Desenvolvimento' pin 'Se o motor estiver ausente, o instalador o instala na revisão SHA pinada; se já estiver instalado, reutiliza-o sem verificar a versão.'
assert_doc_phrase CONTRIBUTING.md 'Arquitetura' seleção 'O core e o renderizador recebem um provider isolado, não um array de providers.'
assert_doc_phrase CONTRIBUTING.md 'Arquitetura' termos 'Um **provider** é Claude, OpenAI/Codex ou Antigravity. O **filename** define a posição da barra.'
assert_doc_phrase CONTRIBUTING.md 'Arquitetura' nomenclatura 'Os `usagebar-*.5m.sh` do repositório são fontes de wrappers versionadas; o instalador gera launchers estáveis no plugin root.'
assert_doc_phrase CONTRIBUTING.md 'Contrato JSON normalizado' Claude 'Claude aceita reset de duração ou `—`; `now` é inválido para Claude.'
assert_doc_phrase CONTRIBUTING.md 'Fixtures, fakes e TDD' injections 'Pontos de injeção: `CLAUDE_USAGE_FIXTURE`, `OPENAI_CODEX_FIXTURE`, `AI_USAGEBAR_OPENAI_BIN`, `USAGEBAR_CONFIG` e `SWIFTBAR_PLUGIN_DIR`.'
assert_doc_phrase CONTRIBUTING.md 'Fixtures, fakes e TDD' OpenAI 'OpenAI/Codex é experimental; Antigravity é futuro e permanece desabilitado.'
assert_doc_phrase CONTRIBUTING.md 'Fixtures, fakes e TDD' pin 'Se o motor estiver ausente, o instalador o instala na revisão SHA pinada; se já estiver instalado, reutiliza-o sem verificar a versão.'
assert_doc_phrase AGENTS.md 'Contratos, parsing e segurança' motor 'Se o motor estiver ausente, o instalador o instala na revisão SHA pinada; se já estiver instalado, reutiliza-o sem verificar a versão.'
assert_doc_phrase AGENTS.md 'Contratos, parsing e segurança' Pango 'O texto vem envolvido em markup Pango; remova as tags antes de separar por `;`.'
assert_doc_phrase AGENTS.md 'Contratos, parsing e segurança' segurança 'Nunca registre tokens, cookies, URLs privadas, telemetria ou credenciais.'
assert_doc_phrase AGENTS.md 'Mapa atual' runtime 'O plugin root mantém launchers mínimos; releases ficam em `usagebar-mac/releases/<id>` e o symlink `current` aponta para a release ativa.'
assert_doc_phrase AGENTS.md 'Mapa atual' SHA 'SHA pinado só é usado quando o motor está ausente.'
assert_doc_phrase AGENTS.md 'Mapa atual' paths '`usagebar-core.sh`, `usagebar-claude.5m.sh`, `usagebar-openai-codex.5m.sh`, `lib/providers/common.sh`, `lib/aggregate.sh`, `lib/render.sh` e `install.sh`'
assert_doc_phrase AGENTS.md 'Mapa atual' nomenclatura 'Os `usagebar-*.5m.sh` do repositório são fontes de wrappers versionadas; launchers estáveis são gerados pelo instalador no plugin root.'
assert_doc_phrase AGENTS.md 'Regras e comandos' respostas '`s/s/n` é apenas um exemplo de respostas independentes para Claude, OpenAI/Codex e Antigravity; não é uma sequência fixa.'
assert_doc_phrase AGENTS.md 'Regras e comandos' thresholds 'Thresholds: verde <50%; amarelo 50–79%; vermelho >=80%.'
assert_doc_phrase AGENTS.md 'Regras e comandos' header 'O cabeçalho mostra emoji colorido, janela crítica e percentual usado, sem logo ou `templateImage`; por exemplo `🟢 7d 39%`, `🟡 5h 63%` e `🔴 5h 85%`.'
assert_doc_phrase README.md 'Providers e segurança' antigravity 'Escolher Antigravity persiste `enabled: false` e gera aviso sem criar consulta ou item SwiftBar.'
assert_doc_phrase README.md 'Providers e segurança' OpenAI 'OpenAI/Codex usa exatamente `oai_session_pct`, `oai_weekly_pct`, `oai_session_reset`, `oai_weekly_reset` e `oai_credit_balance`.'
assert_doc_phrase CONTRIBUTING.md 'Fixtures, fakes e TDD' antigravity 'Escolher Antigravity persiste `enabled: false` e gera aviso sem criar consulta ou item SwiftBar.'
assert_doc_phrase CONTRIBUTING.md 'Contrato JSON normalizado' OpenAI 'OpenAI/Codex usa exatamente `oai_session_pct`, `oai_weekly_pct`, `oai_session_reset`, `oai_weekly_reset` e `oai_credit_balance`.'
assert_doc_phrase AGENTS.md 'Contratos, parsing e segurança' OpenAI 'OpenAI/Codex usa exatamente `oai_session_pct`, `oai_weekly_pct`, `oai_session_reset`, `oai_weekly_reset` e `oai_credit_balance`.'
assert_doc_phrase AGENTS.md 'Regras e comandos' antigravity 'Escolher Antigravity persiste `enabled: false` e gera aviso sem criar consulta ou item SwiftBar.'
assert_doc_phrase CONTRIBUTING.md 'Arquitetura' header 'O cabeçalho não usa logo nem `templateImage`: mostra emoji colorido, janela crítica e percentual usado, como `🟢 7d 39%`, `🟡 5h 63%` e `🔴 5h 85%`.'
spec_header_text="$(doc_section docs/superpowers/specs/2026-07-20-usagebar-mac-multi-provider.md '### Cabeçalho da barra')"
assert_contains "spec exige emoji verde" '🟢 7d 39%' "$spec_header_text"
assert_contains "spec exige emoji amarelo" '🟡 5h 63%' "$spec_header_text"
assert_contains "spec exige emoji vermelho" '🔴 5h 85%' "$spec_header_text"
assert_contains "spec rejeita logo no cabeçalho" 'sem logo' "$spec_header_text"
assert_contains "spec rejeita templateImage no cabeçalho" 'sem `templateImage`' "$spec_header_text"
assert_absent "spec não prescreve templateImage como atributo de header" 'templateImage=' "$spec_header_text"
assert_doc_phrase README.md 'Providers e segurança' extras 'Extras Claude ausentes resultam em `extra: null` ou item omitido no menu.'
assert_doc_phrase README.md 'Providers e segurança' crédito 'OpenAI/Codex converte `n/a` em `null`; moeda formatada é preservada e número não-negativo bruto, como `0`, permanece `0` sem inventar símbolo.'
assert_doc_phrase CONTRIBUTING.md 'Contrato JSON normalizado' extras 'Extras Claude podem estar ausentes e viram `null` ou são omitidos no menu.'
assert_doc_phrase CONTRIBUTING.md 'Contrato JSON normalizado' crédito 'OpenAI/Codex converte `n/a` em `null`; moeda formatada é preservada e número não-negativo bruto, como `0`, permanece `0` sem inventar símbolo.'
assert_doc_phrase AGENTS.md 'Contratos, parsing e segurança' extras 'Extras Claude podem estar ausentes e viram `null` ou são omitidos no menu.'
assert_doc_phrase AGENTS.md 'Contratos, parsing e segurança' crédito 'OpenAI/Codex converte `n/a` em `null`; moeda formatada é preservada e número não-negativo bruto, como `0`, permanece `0` sem inventar símbolo.'
assert_doc_phrase README.md 'Providers e segurança' 'crédito canônico' 'OpenAI/Codex aceita `null` para `n/a`, string monetária válida ou número decimal não-negativo limitado a 15 dígitos inteiros e 4 casas; `0` permanece `0` sem símbolo inventado.'
assert_doc_phrase CONTRIBUTING.md 'Contrato JSON normalizado' 'crédito canônico' 'OpenAI/Codex aceita `null` para `n/a`, string monetária válida ou número decimal não-negativo limitado a 15 dígitos inteiros e 4 casas; `0` permanece `0` sem símbolo inventado.'
assert_doc_phrase AGENTS.md 'Contratos, parsing e segurança' 'crédito canônico' 'OpenAI/Codex aceita `null` para `n/a`, string monetária válida ou número decimal não-negativo limitado a 15 dígitos inteiros e 4 casas; `0` permanece `0` sem símbolo inventado.'
assert_doc_phrase 'docs/superpowers/specs/2026-07-20-usagebar-mac-multi-provider.md' '### OpenAI/Codex' 'crédito canônico' 'O crédito aceita `null`, string monetária válida ou número decimal não-negativo limitado a 15 dígitos inteiros e 4 casas.'
assert_doc_phrase 'docs/superpowers/plans/2026-07-20-usagebar-mac-multi-provider.md' '### Tarefa 4 — Implementar o adaptador OpenAI/Codex experimental via ai-usagebar (RED → GREEN)' 'crédito canônico' 'validar `oai_credit_balance` como `null`, string monetária válida ou número decimal não-negativo com no máximo 15 dígitos inteiros e 4 casas'
for documentation_file in README.md CONTRIBUTING.md AGENTS.md; do
  assert_doc_clean "$documentation_file"
done
readme_config="$(awk '/^```json$/{capture=1; next} capture && /^```$/{exit} capture{print}' README.md)"
assert_jq "README contém JSON válido e semântica enabled/order" \
  '.providers.claude.enabled == true and .providers["openai-codex"].enabled == false and .providers.antigravity.enabled == false and (.providers | to_entries | map(.value.order) == [1,2,3])' "$readme_config"
assert_equals "README usa exatamente config.example.json" "$(jq -cS . config.example.json)" "$(jq -cS . <<<"$readme_config")"
contributing_schema="$(awk '/^```json$/{capture=1; next} capture && /^```$/{exit} capture{print}' CONTRIBUTING.md)"
assert_jq "CONTRIBUTING contém schema provider válido" \
  '(.id == "claude" and (.providers | not) and ([.windows[].id] == ["session","weekly","sonnet"]) and ([.windows[].reset] == ["2h 08m","2d","—"]) and .critical == {window_id:"session",percent_used:10} and .extra == {spent:"$1.50",limit:"$5.00"})' "$contributing_schema"
bash -c 'source ./lib/aggregate.sh; aggregate_valid_provider "$1" "$2"' _ claude "$contributing_schema" >/dev/null 2>&1
assert_status "CONTRIBUTING schema passa aggregate_valid_provider" "$?" 0
assert_documented_path README.md 'Desenvolvimento' 'usagebar-core.sh'
assert_documented_path README.md 'Desenvolvimento' 'usagebar-claude.5m.sh'
assert_documented_path README.md 'Desenvolvimento' 'usagebar-openai-codex.5m.sh'
assert_documented_path README.md 'Desenvolvimento' 'install.sh'
assert_documented_path CONTRIBUTING.md 'Arquitetura' 'lib/providers/common.sh'
assert_documented_path CONTRIBUTING.md 'Arquitetura' 'lib/providers/claude.sh'
assert_documented_path CONTRIBUTING.md 'Arquitetura' 'lib/providers/openai-codex.sh'
assert_documented_path CONTRIBUTING.md 'Arquitetura' 'lib/aggregate.sh'
assert_documented_path CONTRIBUTING.md 'Arquitetura' 'lib/render.sh'
assert_documented_path CONTRIBUTING.md 'Fixtures, fakes e TDD' 'tests/fakes/ai-usagebar-openai-ok'
assert_documented_path CONTRIBUTING.md 'Fixtures, fakes e TDD' 'tests/fakes/ai-usagebar-openai-warning'
assert_documented_path CONTRIBUTING.md 'Fixtures, fakes e TDD' 'tests/fakes/ai-usagebar-openai-missing'
assert_documented_path CONTRIBUTING.md 'Fixtures, fakes e TDD' 'tests/fakes/ai-usagebar-counting'
assert_documented_path AGENTS.md 'Mapa atual' 'usagebar-core.sh'
assert_documented_path AGENTS.md 'Mapa atual' 'usagebar-claude.5m.sh'
assert_documented_path AGENTS.md 'Mapa atual' 'usagebar-openai-codex.5m.sh'
assert_documented_path AGENTS.md 'Mapa atual' 'lib/providers/common.sh'
assert_documented_path AGENTS.md 'Mapa atual' 'lib/aggregate.sh'
assert_documented_path AGENTS.md 'Mapa atual' 'lib/render.sh'
assert_documented_path AGENTS.md 'Mapa atual' 'install.sh'

echo "== ADRs e contrato OpenAI documental =="
assert_path_exists "ADR 0002 existe" docs/adr/0002-usar-ai-usagebar-para-limites-openai-codex.md
assert_path_exists "ADR 0003 existe" docs/adr/0003-uma-barra-swiftbar-por-provedor.md
assert_path_exists "ADR 0004 existe" docs/adr/0004-corrigir-contrato-openai-codex.md
assert_path_exists "índice ADR existe" docs/adr/INDEX.md
adr2_text="$(<docs/adr/0002-usar-ai-usagebar-para-limites-openai-codex.md)"
adr4_text="$(<docs/adr/0004-corrigir-contrato-openai-codex.md)"
assert_contains "ADR 0002 é Substituída" $'status: Substituída' "$adr2_text"
assert_contains "ADR 0002 referencia 0004" $'superseded_by: 0004' "$adr2_text"
assert_contains "ADR 0004 é Aceita" $'status: Aceita' "$adr4_text"
assert_contains "ADR 0004 substitui 0002" $'supersedes: [0002]' "$adr4_text"
assert_contains "ADR 0004 data correta" $'data: 2026-07-20' "$adr4_text"
assert_contains "ADR 0004 tags corretas" $'tags: [infra]' "$adr4_text"
assert_contains "ADR 0004 vendor correto" 'ai-usagebar v0.7.2' "$adr4_text"
assert_contains "ADR 0004 contrato de cinco campos" '{oai_session_pct};{oai_weekly_pct};{oai_session_reset};{oai_weekly_reset};{oai_credit_balance}' "$adr4_text"
assert_absent "ADR 0004 não usa formato fictício de oito campos" '{session_pct};{weekly_pct};{sonnet_pct}' "$adr4_text"
for adr_id in 0001 0002 0003 0004; do
  assert_equals "índice tem uma linha para ADR $adr_id" "1" "$(grep -cF "[$adr_id]" docs/adr/INDEX.md)"
done
assert_equals "índice não duplica ADR 0003" "1" "$(grep -cF '[0003]' docs/adr/INDEX.md)"

record_icon_check() {
  if [[ "$2" -eq 0 ]]; then
    echo "  ok: $1"
    pass=$((pass + 1))
  else
    echo "  FAIL: $1"
    fail=$((fail + 1))
  fi
}

icon_dimensions_ok() {
  local info
  info="$(sips -g pixelWidth -g pixelHeight "$1" 2>/dev/null)"
  grep -q 'pixelWidth: 18$' <<<"$info" && grep -q 'pixelHeight: 18$' <<<"$info"
}

icon_rgba_ok() {
  local info
  info="$(file -b "$1" 2>/dev/null)"
  [[ "$info" == *"PNG image data, 18 x 18, 8-bit/color RGBA"* ]] || return 1
  grep -q 'hasAlpha: yes' <<<"$(sips -g hasAlpha "$1" 2>/dev/null)"
}

scan_icon_pixels() {
  local bmp="$1" x y offset pixel alpha rgb
  ICON_HAS_TRANSPARENT=0 ICON_RGB='' ICON_MIN_X=18 ICON_MAX_X=-1
  ICON_MIN_Y=18 ICON_MAX_Y=-1 ICON_MONOCHROME=1
  for y in 0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17; do
    for x in 0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17; do
      offset=$((138 + ((y * 18 + x) * 4)))
      pixel="$(xxd -p -s "$offset" -l 4 "$bmp")"
      alpha="${pixel:6:2}"
      if (( 0x$alpha == 0 )); then ICON_HAS_TRANSPARENT=1; continue; fi
      rgb="${pixel:0:6}"
      [[ -n "$ICON_RGB" && "$ICON_RGB" != "$rgb" ]] && ICON_MONOCHROME=0
      [[ -n "$ICON_RGB" ]] || ICON_RGB="$rgb"
      (( x < ICON_MIN_X )) && ICON_MIN_X=$x; (( x > ICON_MAX_X )) && ICON_MAX_X=$x
      (( y < ICON_MIN_Y )) && ICON_MIN_Y=$y; (( y > ICON_MAX_Y )) && ICON_MAX_Y=$y
    done
  done
}

icon_pixel_rule_ok() {
  local source="$1" rule="$2" tmp
  tmp="$(mktemp "${TMPDIR:-/tmp}/usagebar-icon.XXXXXX")" || return 1
  sips -s format bmp "$source" --out "$tmp" >/dev/null 2>&1 || { rm -f "$tmp"; return 1; }
  scan_icon_pixels "$tmp"
  rm -f "$tmp"
  case "$rule" in
    transparent) [[ "$ICON_HAS_TRANSPARENT" -eq 1 ]] ;;
    monochrome) [[ "$ICON_MONOCHROME" -eq 1 ]] ;;
    padding) (( ICON_MAX_X - ICON_MIN_X + 1 >= 12 && ICON_MAX_X - ICON_MIN_X + 1 <= 16 &&
      ICON_MAX_Y - ICON_MIN_Y + 1 >= 12 && ICON_MAX_Y - ICON_MIN_Y + 1 <= 16 )) ;;
  esac
}

icon_base64_round_trip_ok() {
  local source="$1" tmp encoded
  tmp="$(mktemp "${TMPDIR:-/tmp}/usagebar-icon-b64.XXXXXX")" || return 1
  encoded="$(base64 <"$source")" || { rm -f "$tmp"; return 1; }
  printf '%s' "$encoded" | base64 -D >"$tmp" 2>/dev/null || { rm -f "$tmp"; return 1; }
  cmp -s "$source" "$tmp"
  local status=$?
  rm -f "$tmp"
  return "$status"
}

assert_icon_asset() {
  local icon_id="$1" icon_path="assets/icons/$2.png"
  if [[ ! -f "$icon_path" ]]; then
    record_icon_check "$icon_id existe como PNG local" 1
    return
  fi
  icon_dimensions_ok "$icon_path"; record_icon_check "$icon_id mede exatamente 18x18" "$?"
  icon_rgba_ok "$icon_path"; record_icon_check "$icon_id é PNG RGBA" "$?"
  icon_pixel_rule_ok "$icon_path" transparent; record_icon_check "$icon_id tem pixel transparente" "$?"
  icon_pixel_rule_ok "$icon_path" monochrome; record_icon_check "$icon_id é monocromático nos pixels opacos" "$?"
  icon_pixel_rule_ok "$icon_path" padding; record_icon_check "$icon_id tem bounding box sem padding excessivo" "$?"
  icon_base64_round_trip_ok "$icon_path"; record_icon_check "$icon_id mantém bytes no round-trip Base64" "$?"
}

assert_icon_contract() {
  local description="$1" source_file="$2" icon_path="$3"
  grep -qF -- "$icon_path" "$source_file"
  record_icon_check "$description contém $icon_path" "$?"
}

assert_local_icon_references() {
  local source_file="$1"
  if grep -Eq 'https?://|data:image|\.svg' "$source_file" ||
    ! grep -qF 'assets/icons/' "$source_file"; then
    echo "  FAIL: referências de ícone remotas ou SVG em $source_file"
    fail=$((fail + 1))
  else
    echo "  ok: ícones de $source_file são locais e PNG"
    pass=$((pass + 1))
  fi
}

echo "== assets de ícone locais =="
assert_icon_asset "Claude" claude
assert_icon_asset "OpenAI/Codex" openai-codex
assert_icon_asset "Antigravity reservado" antigravity
assert_icon_contract "contrato Claude" lib/providers/claude.sh assets/icons/claude.png
assert_icon_contract "contrato OpenAI/Codex" lib/providers/openai-codex.sh assets/icons/openai-codex.png
assert_icon_contract "agregador para Claude" lib/aggregate.sh assets/icons/claude.png
assert_icon_contract "agregador para OpenAI/Codex" lib/aggregate.sh assets/icons/openai-codex.png
assert_local_icon_references lib/providers/claude.sh
assert_local_icon_references lib/providers/openai-codex.sh
assert_local_icon_references lib/aggregate.sh

assert_openai_error() {
  assert_status "$1 retorna não-zero" "$provider_status" 1
  assert_equals "$1 mensagem segura exata" '{"id":"openai-codex","name":"OpenAI/Codex","enabled":true,"status":"error","icon":"assets/icons/openai-codex.png","windows":[],"critical":null,"extra":null,"error":"OpenAI/Codex sem OAuth local válido; execute codex login"}' "$(jq -c . <<<"$provider_out")"
  for secret in cookie token authorization telemetry tdd-sentinel "$CREDENTIAL_SENTINEL"; do
    assert_absent "$1 não vaza resposta" "$secret" "$provider_out"
  done
}

assert_claude_error() {
  assert_status "$1 retorna não-zero" "$provider_status" 1
  assert_jq "$1 retorna objeto seguro" '(.status == "error" and .windows == [] and .critical == null and .error == "Claude sem dados; faça login no Claude Code")' "$provider_out"
  assert_absent "$1 não vaza payload" "$CREDENTIAL_SENTINEL" "$provider_out"
}

echo "== provider Claude normalizado =="
provider_tmp_dir="$(mktemp -d "${TMPDIR:-/tmp}/usagebar-claude.XXXXXX")"
run_claude_provider tests/fixtures/claude-100.json
assert_status "provider Claude retorna sucesso" "$provider_status" 0
assert_jq "contrato Claude usa PNG local" '.icon == "assets/icons/claude.png"' "$provider_out"
assert_jq "percent_used é consumo usado" '.windows[0].percent_used == 100' "$provider_out"
assert_jq "contrato canônico das janelas" '([.windows[].id] == ["session","weekly","sonnet"] and [.windows[].label] == ["5h","7d","Sonnet"] and all(.windows[]; (.percent_used|type) == "number" and (.reset|type) == "string" and .source == "ai-usagebar"))' "$provider_out"
assert_jq "critical referencia id existente" '(.critical.window_id as $id | [.windows[].id] | index($id)) != null' "$provider_out"
assert_jq "limiar 80 permanece no dado normalizado" '.windows[1].percent_used == 80' "$provider_out"
assert_jq "limiar 79 permanece no dado normalizado" '.windows[2].percent_used == 79' "$provider_out"
# shellcheck disable=SC2016
assert_jq "Pango é removido" '([.windows[], .extra] | tostring | contains("<span>") | not)' "$provider_out"
assert_jq "janelas sessão semana Sonnet e resets" '([.windows[].id] == ["session","weekly","sonnet"] and .windows[0].reset == "5m" and .windows[1].reset == "2d" and .windows[2].reset == "1d")' "$provider_out"
# shellcheck disable=SC2016
assert_jq "extra usage é preservado sem ser critical" '(.extra.spent == "$1.50" and .extra.limit == "$5.00" and .critical.window_id == "session")' "$provider_out"

run_claude_provider tests/fixtures/claude-zero.json
assert_jq "limiar 0 permanece verde no dado normalizado" '.windows[0].percent_used == 0' "$provider_out"
assert_jq "empate preserva a ordem e escolhe sessão" '.critical.window_id == "session" and .critical.percent_used == 0' "$provider_out"
run_claude_provider tests/fixtures/claude-real-empty-extra.json
assert_status "Claude real com extras vazios retorna sucesso" "$provider_status" 0
assert_jq "Claude real preserva janelas e extra nulo" \
  '(.status == "ok" and [.windows[].percent_used] == [62,33,0] and [.windows[].reset] == ["0h 11m","3d 4h","—"] and .extra == null)' "$provider_out"

printf '%s\n' '{"text":"10;80;20;—;—;—;$0.00;$0.00"}' >"$provider_tmp_dir/weekly-critical.json"
run_claude_provider "$provider_tmp_dir/weekly-critical.json"
assert_jq "weekly pode ser critical" '.critical.window_id == "weekly" and .critical.percent_used == 80' "$provider_out"

for boundary in 0 49 50 79 80 100; do
  boundary_fixture="$provider_tmp_dir/boundary-$boundary.json"
  printf '%s\n' "{\"text\":\"$boundary;$boundary;$boundary;—;—;—;\$0.00;\$0.00\"}" >"$boundary_fixture"
  run_claude_provider "$boundary_fixture"
  assert_status "percentual $boundary é aceito" "$provider_status" 0
  assert_jq "percentual $boundary é preservado" ".windows | all(.[]; .percent_used == $boundary)" "$provider_out"
done

printf '%s\n' '{"text":""}' >"$provider_tmp_dir/empty.json"
run_claude_provider "$provider_tmp_dir/empty.json"
assert_claude_error "resposta vazia"

printf '%s\n' '{"text":"0;0;0;—;—;—;$0.00;$0.00"}{"text":"0;0;0;—;—;—;$0.00;$0.00"}' >"$provider_tmp_dir/two-documents.json"
run_claude_provider "$provider_tmp_dir/two-documents.json"
assert_claude_error "JSON com dois documentos"

for delimiter_case in '0;0;0;—;—;—;$0.00' '0;0;0;—;—;—;$0.00;$0.00;extra'; do
  printf '%s\n' "{\"text\":\"$delimiter_case\"}" >"$provider_tmp_dir/delimiter.json"
  run_claude_provider "$provider_tmp_dir/delimiter.json"
  assert_claude_error "delimitador inválido"
done

printf '%s\n' '{"text":' >"$provider_tmp_dir/invalid-json.json"
run_claude_provider "$provider_tmp_dir/invalid-json.json"
assert_claude_error "JSON inválido"

for invalid_percent in -1 101 999999999999999999999999999999999999; do
  printf '%s\n' "{\"text\":\"$invalid_percent;0;0;—;—;—;\$0.00;\$0.00\"}" >"$provider_tmp_dir/invalid-percent.json"
  run_claude_provider "$provider_tmp_dir/invalid-percent.json"
  assert_claude_error "percentual inválido $invalid_percent"
done

for invalid_text in 'bad reset' '<sentinel>' '1h\n2h'; do
  printf '%s\n' "{\"text\":\"0;0;0;$invalid_text;—;—;\$0.00;\$0.00\"}" >"$provider_tmp_dir/invalid-text.json"
  run_claude_provider "$provider_tmp_dir/invalid-text.json"
  assert_claude_error "campo textual inválido"
done

for control_reset in $'1h\t2m' $'1h\v2m' $'1h\f2m' $'1h\n2m' $'1h\r2m'; do
  control_json="$(jq -n --arg text "0;0;0;$control_reset;—;—;\$0.00;\$0.00" '{text:$text}')"
  printf '%s\n' "$control_json" >"$provider_tmp_dir/control-reset.json"
  run_claude_provider "$provider_tmp_dir/control-reset.json"
  assert_claude_error "reset com controle rejeitado"
done

markup_payload="<foo $CREDENTIAL_SENTINEL>0</foo>;0;0;—;—;—;\$0.00;\$0.00"
legacy_markup_fields="$(printf '%s' "$markup_payload" | sed 's/<[^>]*>//g' | jq -R 'split(";") | length')"
assert_equals "markup arbitrário teria oito campos após sed legado" "8" "$legacy_markup_fields"
markup_json="$(jq -n --arg text "$markup_payload" '{text:$text}')"
printf '%s\n' "$markup_json" >"$provider_tmp_dir/arbitrary-markup.json"
run_claude_provider "$provider_tmp_dir/arbitrary-markup.json"
assert_claude_error "markup arbitrário rejeitado sem vazamento"

for invalid_money in '0.00' '$1.0' '$1.000' '$sentinel'; do
  printf '%s\n' "{\"text\":\"0;0;0;—;—;—;$invalid_money;\$0.00\"}" >"$provider_tmp_dir/invalid-money.json"
  run_claude_provider "$provider_tmp_dir/invalid-money.json"
  assert_claude_error "moeda inválida"
done

printf '%s\n' "{\"text\":\"0;0;0;$CREDENTIAL_SENTINEL;—;—;\$0.00;\$0.00\"}" >"$provider_tmp_dir/sentinel.json"
run_claude_provider "$provider_tmp_dir/sentinel.json"
assert_claude_error "fixture com sentinela"
rm -rf "$provider_tmp_dir"

run_claude_provider tests/fixtures/claude-empty.json
assert_claude_error "fixture vazia"
provider_out="$(AI_USAGEBAR_BIN=/nonexistent/ai-usagebar bash -c 'source ./lib/providers/claude.sh; provider_claude_json' 2>provider.stderr)"
provider_status=$?
assert_claude_error "falha do motor"
assert_equals "falha do motor não gera stderr" "" "$(<provider.stderr)"
rm -f provider.stderr

echo "== provider OpenAI/Codex normalizado =="
openai_tmp_dir="$(mktemp -d "${TMPDIR:-/tmp}/usagebar-openai.XXXXXX")"
openai_fake_format='{oai_session_pct};{oai_weekly_pct};{oai_session_reset};{oai_weekly_reset};{oai_credit_balance}'
fake_args=(--vendor openai --json --format "$openai_fake_format")
"./tests/fakes/ai-usagebar-openai-ok" "${fake_args[@]}" >/dev/null
assert_status "fake ok aceita cinco argumentos" "$?" 0
"./tests/fakes/ai-usagebar-openai-warning" "${fake_args[@]}" >/dev/null 2>/dev/null
assert_status "fake warning aceita cinco argumentos" "$?" 0
"./tests/fakes/ai-usagebar-openai-missing" "${fake_args[@]}" >/dev/null 2>/dev/null
assert_status "fake missing exato retorna 127" "$?" 127
"./tests/fakes/ai-usagebar-openai-ok" "${fake_args[@]}" extra >/dev/null 2>/dev/null
assert_status "fake ok rejeita argumento extra" "$?" 2
"./tests/fakes/ai-usagebar-openai-warning" "${fake_args[@]}" extra >/dev/null 2>/dev/null
assert_status "fake warning rejeita argumento extra" "$?" 2
"./tests/fakes/ai-usagebar-openai-missing" "${fake_args[@]}" extra >/dev/null 2>/dev/null
assert_status "fake missing rejeita argumento extra" "$?" 2
run_openai_provider tests/fixtures/openai-codex-pango.json
assert_status "provider OpenAI retorna sucesso" "$provider_status" 0
assert_jq "contrato OpenAI/Codex" '(.id == "openai-codex" and .name == "OpenAI/Codex" and .enabled == true and .status == "ok" and .icon == "assets/icons/openai-codex.png")' "$provider_out"
assert_jq "janelas OpenAI e fonte" '([.windows[].id] == ["session","weekly"] and [.windows[].label] == ["5h","7d"] and all(.windows[]; .source == "ai-usagebar"))' "$provider_out"
assert_jq "percentuais e resets OpenAI" '(.windows[0].percent_used == 32 and .windows[1].percent_used == 18 and .windows[0].reset == "2h 10m" and .windows[1].reset == "4d 2h")' "$provider_out"
assert_jq "session é critical em empate" '(.critical == {window_id:"session",percent_used:32} and .extra.credit_balance == "$2.50")' "$provider_out"
assert_absent "OpenAI ignora tooltip" "cookie" "$provider_out"
assert_absent "OpenAI ignora class" "class" "$provider_out"
assert_equals "sucesso imprime uma resposta" "1" "$(jq -s 'length' <<<"$provider_out")"
run_openai_provider tests/fixtures/openai-codex-real-zero.json
assert_status "OpenAI real com saldo numérico retorna sucesso" "$provider_status" 0
assert_jq "OpenAI real preserva saldo numérico seguro" \
  '(.status == "ok" and .windows[0].percent_used == 47 and .windows[1].percent_used == 0 and .extra.credit_balance == 0 and (.extra.credit_balance | type) == "number")' "$provider_out"
run_openai_provider tests/fixtures/openai-codex-real-decimal.json
assert_status "OpenAI decimal permitido retorna sucesso" "$provider_status" 0
assert_jq "OpenAI decimal preserva tipo e valor" \
  '(.extra.credit_balance == 12.3456 and (.extra.credit_balance | type) == "number")' "$provider_out"
run_openai_provider tests/fixtures/openai-codex-invalid-credit.json
assert_openai_error "OpenAI rejeita precisão excessiva"
for invalid_credit in '1e3' '-1' 'Infinity' 'cookie'; do
  printf '%s\n' "{\"text\":\"47;0;6d 14h;—;$invalid_credit\"}" >"$openai_tmp_dir/invalid-credit.json"
  run_openai_provider "$openai_tmp_dir/invalid-credit.json"
  assert_openai_error "OpenAI rejeita crédito hostil $invalid_credit"
done
aggregate_out="$(USAGEBAR_CONFIG=tests/fixtures/config-both.json \
  CLAUDE_USAGE_FIXTURE=tests/fixtures/claude-pango.json \
  OPENAI_CODEX_FIXTURE=tests/fixtures/openai-codex-real-zero.json \
  bash -c 'source ./lib/aggregate.sh; aggregate_enabled_providers')"
assert_jq "aggregate preserva crédito numérico zero" \
  '(.providers[1].extra.credit_balance == 0 and (.providers[1].extra.credit_balance | type) == "number")' "$aggregate_out"

provider_out="$(OPENAI_CODEX_FIXTURE='' AI_USAGEBAR_OPENAI_BIN=./tests/fakes/ai-usagebar-openai-ok bash -c 'source ./lib/providers/openai-codex.sh; provider_openai_codex_json')"
provider_status=$?
assert_status "fake OpenAI recebe contrato" "$provider_status" 0
assert_jq "fake OpenAI produz dados" '(.windows[0].percent_used == 32 and .extra.credit_balance == "$2.50")' "$provider_out"
provider_out="$(OPENAI_CODEX_FIXTURE='' AI_USAGEBAR_OPENAI_BIN=./tests/fakes/ai-usagebar-openai-missing bash -c 'source ./lib/providers/openai-codex.sh; provider_openai_codex_json')"
provider_status=$?
assert_openai_error "fake OpenAI falha sem segredo"

printf '%s\n' '{"text":"100;100;now;—;n/a"}' >"$openai_tmp_dir/boundary.json"
run_openai_provider "$openai_tmp_dir/boundary.json"
assert_status "limite 100 é aceito" "$provider_status" 0
assert_jq "empate 100 preserva sessão e now" '(.windows[0].percent_used == 100 and .windows[0].reset == "now" and .critical.window_id == "session" and .extra.credit_balance == null)' "$provider_out"
printf '%s\n' '{"text":"0;0;—;—;$0.00"}' >"$openai_tmp_dir/zero.json"
run_openai_provider "$openai_tmp_dir/zero.json"
assert_status "limite 0 é aceito" "$provider_status" 0
assert_jq "empate 0 preserva sessão" '.critical.window_id == "session" and .critical.percent_used == 0' "$provider_out"

for invalid_case in \
  '<span foreground="red">32;18;2h 10m;4d 2h;0;0;—;—</span>' \
  '32;18;2h 10m;4d 2h' \
  '32;18;2h 10m;4d 2h;0;extra' \
  '-1;18;2h 10m;4d 2h;n/a' \
  '101;18;2h 10m;4d 2h;$0.00' \
  '999999999999999999999999;18;2h 10m;4d 2h;$0.00' \
  '32;18;bad reset;4d 2h;$0.00' \
  '32;18;2h 10m;4d  2h;$0.00' \
  '32;18;2h 10m;4d 2h;USD' \
  '32;18;2h 10m;4d 2h;$1.000'; do
  printf '%s\n' "$(jq -cn --arg text "$invalid_case" '{text:$text,tooltip:"tdd-sentinel"}')" >"$openai_tmp_dir/invalid.json"
  run_openai_provider "$openai_tmp_dir/invalid.json"
  assert_openai_error "campo OpenAI inválido"
done

for invalid_json in '{"text":' '{"text":""}{"text":"32;18;2h 10m;4d 2h;0;0;—;—"}' '{"tooltip":"tdd-sentinel"}'; do
  printf '%s\n' "$invalid_json" >"$openai_tmp_dir/invalid-json.json"
  run_openai_provider "$openai_tmp_dir/invalid-json.json"
  assert_openai_error "JSON OpenAI inválido"
done

printf '%s\n' '{"text":"Loading…","tooltip":"tdd-sentinel"}' >"$openai_tmp_dir/loading.json"
run_openai_provider "$openai_tmp_dir/loading.json"
assert_openai_error "Loading não é dado OpenAI"

run_openai_provider tests/fixtures/openai-codex-invalid.json
assert_openai_error "OAuth expirado simulado"
provider_out="$(AI_USAGEBAR_BIN=/nonexistent/ai-usagebar bash -c 'source ./lib/providers/openai-codex.sh; provider_openai_codex_json' 2>"$openai_tmp_dir/stderr")"
provider_status=$?
assert_openai_error "motor OpenAI inexistente"
assert_equals "motor OpenAI não gera stderr" "" "$(<"$openai_tmp_dir/stderr")"
provider_out="$(AI_USAGEBAR_OPENAI_BIN=./tests/fakes/ai-usagebar-openai-warning bash -c 'source ./lib/providers/openai-codex.sh; provider_openai_codex_json' 2>"$openai_tmp_dir/warning.stderr")"
provider_status=$?
assert_openai_error "OAuth expirado pelo fake exit 0"
assert_equals "fake warning não gera stderr" "" "$(<"$openai_tmp_dir/warning.stderr")"
assert_equals "fake warning imprime uma resposta" "1" "$(jq -s 'length' <<<"$provider_out")"
rm -rf "$openai_tmp_dir"

echo "== configuração de providers =="
DEFAULT_EXPECTED='{"providers":{"claude":{"enabled":true,"order":1},"openai-codex":{"enabled":false,"order":2},"antigravity":{"enabled":false,"order":3}}}'
config_tmp_dir="$(mktemp -d "${TMPDIR:-/tmp}/usagebar-config.XXXXXX")"
trap 'rm -rf "$config_tmp_dir"' EXIT
config_lib_path="$PWD/lib/config.sh"

config_from_file() {
  USAGEBAR_CONFIG="$1" bash -c 'source ./lib/config.sh; load_config_json'
}

config_output="$(config_from_file tests/fixtures/config-claude-only.json 2>/dev/null)"
enabled_ids="$(printf '%s\n' "$config_output" | bash -c 'source ./lib/config.sh; enabled_provider_ids')"
assert_equals "enabled desabilita Claude" "" "$enabled_ids"

config_output="$(config_from_file tests/fixtures/config-both.json 2>/dev/null)"
enabled_ids="$(printf '%s\n' "$config_output" | bash -c 'source ./lib/config.sh; enabled_provider_ids')"
assert_equals "order ordena independentemente da ordem textual" $'claude\nopenai-codex' "$enabled_ids"

config_output="$(config_from_file tests/fixtures/config-invalid-order.json 2>/dev/null)"
assert_equals "ordem duplicada cai no default" "$DEFAULT_EXPECTED" "$config_output"
printf '%s\n' '{"providers":{"claude":{"enabled":true,"order":2},"openai-codex":{"enabled":true,"order":1},"antigravity":{"enabled":false,"order":3}}}' >"$config_tmp_dir/permuted-order.json"
config_output="$(config_from_file "$config_tmp_dir/permuted-order.json" 2>/dev/null)"
assert_equals "ordem permutada cai no default" "$DEFAULT_EXPECTED" "$config_output"

config_output="$(config_from_file tests/fixtures/config-unknown-provider.json 2>/dev/null)"
enabled_ids="$(printf '%s\n' "$config_output" | bash -c 'source ./lib/config.sh; enabled_provider_ids')"
assert_equals "unknown e antigravity resultam somente em Claude" "claude" "$enabled_ids"

unknown_warning="$(config_from_file tests/fixtures/config-unknown-provider.json 2>&1 >/dev/null)"
assert_contains "provider desconhecido gera aviso seguro" "provider desconhecido ignorado" "$unknown_warning"
assert_absent "aviso não expõe conteúdo da configuração" "secret-provider" "$unknown_warning"
unknown_stderr_file="$config_tmp_dir/unknown.stderr"
unknown_output="$(config_from_file tests/fixtures/config-unknown-provider.json 2>"$unknown_stderr_file")"
assert_equals "aviso desconhecido é genérico" "Aviso: provider desconhecido ignorado." "$(<"$unknown_stderr_file")"
unknown_expected='{"providers":{"claude":{"enabled":true,"order":1},"openai-codex":{"enabled":false,"order":2},"antigravity":{"enabled":false,"order":3}}}'
assert_equals "unknown mantém saída JSON única" "$unknown_expected" "$(printf '%s\n' "$unknown_output" | jq -c .)"

printf '%s\n' '{"providers":{"claude":{"enabled":"true","order":1}}}' > "$config_tmp_dir/invalid-enabled.json"
printf '%s\n' '{"providers":{"claude":{"enabled":true,"order":0}}}' > "$config_tmp_dir/invalid-zero.json"
printf '%s\n' '{"providers":{"claude":{"enabled":true,"order":-1}}}' > "$config_tmp_dir/invalid-negative.json"
printf '%s\n' '{"providers":{"claude":{"enabled":true,"order":1.5}}}' > "$config_tmp_dir/invalid-non-integer.json"
printf '%s\n%s\n' '{"providers":{"claude":{"enabled":true,"order":1}}}' '{"providers":{"claude":{"enabled":false,"order":1}}}' > "$config_tmp_dir/two-documents.json"
printf '%s\n' '{"providers":{"claude":{"enabled":false,"order":1}}}' > "$config_tmp_dir/-config.json"
printf '%s\n' '{' > "$config_tmp_dir/malformed.json"
for invalid_config in invalid-enabled invalid-zero invalid-negative invalid-non-integer two-documents; do
  config_output="$(config_from_file "$config_tmp_dir/$invalid_config.json" 2>/dev/null)"
  assert_equals "fallback exato para $invalid_config" "$DEFAULT_EXPECTED" "$config_output"
done
config_output="$(config_from_file "$config_tmp_dir/missing.json" 2>/dev/null)"
assert_equals "fallback exato para arquivo ausente" "$DEFAULT_EXPECTED" "$config_output"
invalid_stderr_file="$config_tmp_dir/invalid.stderr"
config_output="$(config_from_file "$config_tmp_dir/malformed.json" 2>"$invalid_stderr_file")"
assert_equals "fallback inválido não vaza stderr" "$DEFAULT_EXPECTED" "$config_output"
assert_equals "erro inválido não expõe diagnóstico" "" "$(<"$invalid_stderr_file")"
hyphen_expected='{"providers":{"claude":{"enabled":false,"order":1},"openai-codex":{"enabled":false,"order":2},"antigravity":{"enabled":false,"order":3}}}'
hyphen_stderr_file="$config_tmp_dir/hyphen.stderr"
config_output="$(cd "$config_tmp_dir" && USAGEBAR_CONFIG=-config.json bash -c 'source "$1"; load_config_json' _ "$config_lib_path" 2>"$hyphen_stderr_file")"
assert_equals "caminho iniciado por hífen é lido" "$hyphen_expected" "$config_output"
assert_equals "caminho iniciado por hífen não gera stderr" "" "$(<"$hyphen_stderr_file")"

echo "== agregação de providers =="
run_aggregate() {
  aggregate_out="$(USAGEBAR_CONFIG="$1" CLAUDE_USAGE_FIXTURE="$2" OPENAI_CODEX_FIXTURE="$3" \
    bash -c 'source ./lib/aggregate.sh; aggregate_enabled_providers' 2>"$config_tmp_dir/aggregate.stderr")"
  aggregate_status=$?
}

run_aggregate tests/fixtures/config-both.json tests/fixtures/claude-pango.json tests/fixtures/openai-codex-pango.json
assert_status "agregação retorna sucesso" "$aggregate_status" 0
assert_equals "ambos respeitam ordem de config" 'claude,openai-codex' "$(jq -r '[.providers[].id] | join(",")' <<<"$aggregate_out")"
assert_equals "agregação não gera stderr" "" "$(<"$config_tmp_dir/aggregate.stderr")"

aggregate_trace="$config_tmp_dir/aggregate.trace"
aggregate_out="$(USAGEBAR_CONFIG=tests/fixtures/config-claude-only.json CLAUDE_USAGE_FIXTURE=tests/fixtures/claude-pango.json \
  bash -c 'source ./lib/aggregate.sh; provider_openai_codex_json() { printf "%s" tdd-sentinel >&2; return 91; }; aggregate_enabled_providers' \
  2>"$aggregate_trace")"
assert_status "Claude-only agrega" "$?" 0
assert_absent "Claude-only nunca chama OpenAI" "tdd-sentinel" "$(<"$aggregate_trace")"

aggregate_out="$(USAGEBAR_CONFIG=tests/fixtures/config-both.json CLAUDE_USAGE_FIXTURE=tests/fixtures/claude-pango.json \
  AI_USAGEBAR_OPENAI_BIN=/nonexistent/ai-usagebar bash -c 'source ./lib/aggregate.sh; aggregate_enabled_providers')"
assert_jq "erro OpenAI preserva Claude" '([.providers[].id] == ["claude","openai-codex"] and .providers[0].status == "ok" and .providers[1].status == "error")' "$aggregate_out"

aggregate_out="$(USAGEBAR_CONFIG=tests/fixtures/config-both.json CLAUDE_USAGE_FIXTURE=tests/fixtures/claude-pango.json \
  bash -c 'source ./lib/aggregate.sh; provider_openai_codex_json() { printf "%s%s" "{\"id\":\"openai-codex\"}" "{\"id\":\"openai-codex\"}"; return 1; }; aggregate_enabled_providers')"
assert_jq "múltiplos documentos viram erro estático" '.providers[1].status == "error" and .providers[1].windows == []' "$aggregate_out"

aggregate_out="$(USAGEBAR_CONFIG=tests/fixtures/config-unknown-provider.json CLAUDE_USAGE_FIXTURE=tests/fixtures/claude-pango.json \
  bash -c 'source ./lib/aggregate.sh; provider_openai_codex_json() { printf "%s" tdd-sentinel >&2; return 91; }; aggregate_enabled_providers' 2>/dev/null)"
assert_jq "Antigravity habilitado nunca é chamado" '([.providers[].id] == ["claude"])' "$aggregate_out"

aggregate_out="$(USAGEBAR_CONFIG="$config_tmp_dir/malformed.json" CLAUDE_USAGE_FIXTURE=tests/fixtures/claude-pango.json \
  bash -c 'source ./lib/aggregate.sh; provider_openai_codex_json() { printf "%s" tdd-sentinel >&2; return 91; }; aggregate_enabled_providers' 2>/dev/null)"
assert_jq "config inválida executa somente Claude" '([.providers[].id] == ["claude"])' "$aggregate_out"
for secret in cookie token authorization telemetry "$CREDENTIAL_SENTINEL"; do
  assert_absent "agregado não expõe $secret" "$secret" "$aggregate_out"
done
assert_equals "saída agregada é um JSON" "1" "$(jq -s 'length' <<<"$aggregate_out")"

good_claude="$(CLAUDE_USAGE_FIXTURE=tests/fixtures/claude-pango.json bash -c 'source ./lib/providers/claude.sh; provider_claude_json')"
good_openai="$(OPENAI_CODEX_FIXTURE=tests/fixtures/openai-codex-pango.json bash -c 'source ./lib/providers/openai-codex.sh; provider_openai_codex_json')"
aggregate_out="$(CLAUDE_OBJECT="$good_claude" OPENAI_OBJECT="$good_openai" bash -e -c '
  source ./lib/aggregate.sh
  provider_claude_json() { printf "%s" "$CLAUDE_OBJECT"; }
  provider_openai_codex_json() { printf "%s" "$OPENAI_OBJECT"; return 17; }
  USAGEBAR_CONFIG=tests/fixtures/config-both.json aggregate_enabled_providers
')"
assert_jq "set -e preserva Claude e converte OpenAI falho" '([.providers[].status] == ["ok","error"])' "$aggregate_out"

aggregate_out="$(CLAUDE_OBJECT="$good_claude" OPENAI_OBJECT="$good_openai" bash -e -c '
  source ./lib/aggregate.sh
  provider_claude_json() { printf "%s" "$CLAUDE_OBJECT"; return 19; }
  provider_openai_codex_json() { printf "%s" "$OPENAI_OBJECT"; }
  USAGEBAR_CONFIG=tests/fixtures/config-both.json aggregate_enabled_providers
')"
assert_jq "set -e preserva OpenAI e converte Claude falho" '([.providers[].status] == ["error","ok"])' "$aggregate_out"

aggregate_out="$(CLAUDE_OBJECT="$good_claude" OPENAI_OBJECT="$good_openai$good_openai" bash -e -c '
  source ./lib/aggregate.sh
  provider_claude_json() { printf "%s" "$CLAUDE_OBJECT"; }
  provider_openai_codex_json() { printf "%s" "$OPENAI_OBJECT"; return 0; }
  USAGEBAR_CONFIG=tests/fixtures/config-both.json aggregate_enabled_providers
')"
assert_jq "dois documentos completos viram erro estático" '([.providers[].status] == ["ok","error"] and .providers[1].windows == [])' "$aggregate_out"

assert_aggregate_rejected() {
  local description="$1" provider_id="$2" provider_json="$3"
  if jq -e --arg id "$provider_id" --argjson item "$provider_json" -n \
    '($item | type == "object")' >/dev/null 2>&1 &&
    bash -c 'source ./lib/aggregate.sh; aggregate_valid_provider "$1" "$2"' _ "$provider_id" "$provider_json" >/dev/null 2>&1; then
    echo "  FAIL: $description"
    fail=$((fail + 1))
  else
    echo "  ok: $description"
    pass=$((pass + 1))
  fi
}

bad_error="$(jq -c '.status="error" | .error="tdd-sentinel"' <<<"$good_claude")"
bad_extra="$(jq -c '.extra=false' <<<"$good_claude")"
bad_order="$(jq -c '.windows |= reverse' <<<"$good_claude")"
bad_reset="$(jq -c '.windows[0].reset="now"' <<<"$good_claude")"
bad_critical="$(jq -c '.critical={window_id:"session",percent_used:44}' <<<"$good_claude")"
bad_openai_windows="$(jq -c '.windows += [{id:"sonnet",label:"Sonnet",percent_used:1,reset:"now",source:"ai-usagebar"}]' <<<"$good_openai")"
bad_openai_extra="$(jq -c '.extra.credit_balance=false' <<<"$good_openai")"
bad_openai_extra_key="$(jq -c '.extra={credit_balance:0,unexpected:12345}' <<<"$good_openai")"
good_openai_numeric="$(jq -c '.extra={credit_balance:0}' <<<"$good_openai")"
assert_aggregate_rejected "erro não aceita sentinela" claude "$bad_error"
assert_aggregate_rejected "extra false é rejeitado" claude "$bad_extra"
assert_aggregate_rejected "ordem Claude é obrigatória" claude "$bad_order"
assert_aggregate_rejected "critical exige maior uso" claude "$bad_critical"
assert_aggregate_rejected "OpenAI rejeita janela Sonnet" openai-codex "$bad_openai_windows"
assert_aggregate_rejected "OpenAI rejeita credit inválido" openai-codex "$bad_openai_extra"
assert_aggregate_rejected "OpenAI rejeita chave extra inesperada" openai-codex "$bad_openai_extra_key"
if bash -c 'source ./lib/aggregate.sh; aggregate_valid_provider openai-codex "$1"' _ "$good_openai_numeric" >/dev/null 2>&1; then
  echo "  ok: OpenAI aceita e preserva credit numérico"
  pass=$((pass + 1))
else
  echo "  FAIL: OpenAI aceita e preserva credit numérico"
  fail=$((fail + 1))
fi
assert_aggregate_rejected "Claude rejeita reset now" claude "$bad_reset"
openai_now="$(jq -c '.windows[0].reset="now"' <<<"$good_openai")"
assert_jq "OpenAI aceita reset now" '.providers[1].windows[0].reset == "now"' \
  "$(CLAUDE_OBJECT="$good_claude" OPENAI_OBJECT="$openai_now" bash -c 'source ./lib/aggregate.sh; provider_claude_json(){ printf "%s" "$CLAUDE_OBJECT"; }; provider_openai_codex_json(){ printf "%s" "$OPENAI_OBJECT"; }; USAGEBAR_CONFIG=tests/fixtures/config-both.json aggregate_enabled_providers')"

assert_jq "reset Claude inválido vira erro estático" '.providers[0].status == "error"' \
  "$(CLAUDE_OBJECT="$bad_reset" OPENAI_OBJECT="$good_openai" bash -c 'source ./lib/aggregate.sh; provider_claude_json(){ printf "%s" "$CLAUDE_OBJECT"; }; provider_openai_codex_json(){ return 1; }; USAGEBAR_CONFIG=tests/fixtures/config-both.json aggregate_enabled_providers')"

for provider_id in claude openai-codex; do
  error_json="$(bash -c 'source ./lib/aggregate.sh; aggregate_error_json "$1"' _ "$provider_id")"
  if bash -c 'source ./lib/aggregate.sh; aggregate_valid_provider "$1" "$2"' _ "$provider_id" "$error_json" >/dev/null 2>&1; then
    echo "  ok: erro canônico válido para $provider_id"
    pass=$((pass + 1))
  else
    echo "  FAIL: erro canônico inválido para $provider_id"
    fail=$((fail + 1))
  fi
  assert_jq "schema erro canônico $provider_id" \
    "(.id == \"$provider_id\" and .enabled == true and .status == \"error\" and .windows == [] and .critical == null and .extra == null and (.error | type) == \"string\")" \
    "$error_json"
done

isolated_tmp="$config_tmp_dir/aggregate-tmp"
mkdir "$isolated_tmp"
aggregate_out="$(TMPDIR="$isolated_tmp" CLAUDE_USAGE_FIXTURE=tests/fixtures/claude-pango.json \
  USAGEBAR_CONFIG=tests/fixtures/config-both.json bash -c 'source ./lib/aggregate.sh; aggregate_enabled_providers')"
assert_jq "TMPDIR isolado mantém JSON" '.providers[0].id == "claude"' "$aggregate_out"
assert_equals "temporário removido após sucesso" "0" "$(find "$isolated_tmp" -type f | wc -l | tr -d ' ')"
rm -rf "$isolated_tmp"
failed_tmp="$config_tmp_dir/aggregate-failure-tmp"
aggregate_out="$(TMPDIR="$failed_tmp" bash -c 'source ./lib/aggregate.sh; aggregate_enabled_providers' 2>/dev/null)"
aggregate_status=$?
assert_status "falha ao criar temporário retorna erro" "$aggregate_status" 1
if [[ ! -e "$failed_tmp" ]]; then
  echo "  ok: falha não deixa temporário"
  pass=$((pass + 1))
else
  echo "  FAIL: falha não deixa temporário"
  fail=$((fail + 1))
fi

mode_tmp="$config_tmp_dir/aggregate-mode-tmp"
mode_bin="$config_tmp_dir/aggregate-mode-bin"
mkdir "$mode_tmp" "$mode_bin"
real_jq="$(command -v jq)"
mode_mktemp="$mode_bin/mktemp"
printf '%s\n' '#!/usr/bin/env bash' \
  'temporary="$TMPDIR/usagebar-aggregate.fake"' ': >"$temporary"' \
  'touch "$READY_FILE"' \
  'while [[ ! -e "$RELEASE_FILE" ]]; do sleep 0.01; done' \
  'printf "%s\n" "$temporary"' >"$mode_mktemp"
chmod 700 "$mode_mktemp"
(PATH="$mode_bin:$PATH" READY_FILE="$mode_tmp/ready" RELEASE_FILE="$mode_tmp/release" \
  JQ_MODE=hold TMPDIR="$mode_tmp" CLAUDE_USAGE_FIXTURE=tests/fixtures/claude-pango.json \
  USAGEBAR_CONFIG=tests/fixtures/config-both.json bash -c 'umask 022; source ./lib/aggregate.sh; aggregate_enabled_providers' >"$mode_tmp/out" 2>"$mode_tmp/err") &
mode_pid=$!
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
  [[ -e "$mode_tmp/ready" ]] && break
  sleep 0.05
done
assert_equals "temporário em execução é 0600" "600" "$(stat -f "%Lp" "$mode_tmp/usagebar-aggregate.fake" 2>/dev/null)"
touch "$mode_tmp/release"
wait "$mode_pid"
assert_jq "agregação sincronizada retorna JSON" '.providers[0].id == "claude"' "$(<"$mode_tmp/out")"
rm -rf "$mode_tmp"

failure_tmp="$config_tmp_dir/aggregate-trap-tmp"
failure_bin="$config_tmp_dir/aggregate-trap-bin"
mkdir "$failure_tmp" "$failure_bin"
failure_jq="$failure_bin/jq"
printf '%s\n' '#!/usr/bin/env bash' \
  'last=' 'for arg in "$@"; do last="$arg"; done' \
  'if [[ "$1" == -cs && "$last" == "$TMPDIR"/* ]]; then exit 42; fi' \
  'exec "$REAL_JQ" "$@"' >"$failure_jq"
chmod 700 "$failure_jq"
JQ_MODE=fail PATH="$failure_bin:$PATH" REAL_JQ="$real_jq" MODE_FILE="$failure_tmp/mode" RELEASE_FILE="$failure_tmp/release" \
  TMPDIR="$failure_tmp" CLAUDE_USAGE_FIXTURE=tests/fixtures/claude-pango.json \
  USAGEBAR_CONFIG=tests/fixtures/config-both.json bash -c 'source ./lib/aggregate.sh; aggregate_enabled_providers' >"$failure_tmp/out" 2>"$failure_tmp/err"
failure_status=$?
assert_status "falha após mktemp retorna erro" "$failure_status" 42
assert_equals "trap remove temporário após falha" "0" "$(find "$failure_tmp" -name 'usagebar-aggregate*' -type f | wc -l | tr -d ' ')"
rm -rf "$failure_tmp" "$failure_bin" "$mode_bin"

run_wrapper() {
  local wrapper="$1" config="$2" fixture="$3" tui_bin="${4:-}"
  out="$(USAGEBAR_CONFIG="$config" CLAUDE_USAGE_FIXTURE="$fixture" \
    OPENAI_CODEX_FIXTURE="$fixture" AI_USAGEBAR_TUI_BIN="$tui_bin" \
    ANTHROPIC_API_KEY="$CREDENTIAL_SENTINEL" bash "$wrapper")"
  plugin_status=$?
}

bar_line() { head -n1 <<<"$1"; }

assert_header_plain() {
  local description="$1" expected="$2" rendered="$3"
  assert_line "$description" "$expected" "$(bar_line "$rendered")"
  assert_absent "$description sem templateImage" "templateImage" "$(bar_line "$rendered")"
  assert_absent "$description sem image" "image=" "$(bar_line "$rendered")"
  assert_absent "$description sem USADO" "USADO" "$(bar_line "$rendered")"
}

assert_one_pipe_per_line() {
  local description="$1" rendered="$2" bad_lines
  bad_lines="$(awk 'index($0,"|") != 0 && gsub(/\|/,"|") != 1 {print}' <<<"$rendered")"
  assert_equals "$description" "" "$bad_lines"
}

assert_bash_parameter_path() {
  local description="$1" expected="$2" rendered="$3" line parameters observed
  line="$(grep 'Abrir TUI completa' <<<"$rendered")"
  parameters="${line#*| }"
  observed="${parameters#bash=}"
  observed="${observed%% *}"
  assert_equals "$description" "$expected" "$observed"
}

count_file_lines() {
  [[ -f "$1" ]] || { printf '0'; return; }
  wc -l <"$1" | tr -d ' '
}

echo "== seleção de um provider =="
CLAUDE_WRAPPER=./usagebar-claude.5m.sh
OPENAI_WRAPPER=./usagebar-openai-codex.5m.sh
selection_trace="$config_tmp_dir/selection.trace"
selection_out="$(USAGEBAR_CONFIG=tests/fixtures/config-both.json \
  CLAUDE_USAGE_FIXTURE=tests/fixtures/claude-pango.json \
  bash -c 'source ./lib/aggregate.sh; provider_openai_codex_json() { printf sentinel >&2; return 1; }; aggregate_provider_json claude' 2>"$selection_trace")"
assert_status "seleção Claude retorna sucesso" "$?" 0
assert_absent "seleção Claude não chama OpenAI" sentinel "$(<"$selection_trace")"
assert_jq "seleção Claude retorna somente Claude" '.id == "claude"' "$selection_out"

selection_out="$(USAGEBAR_CONFIG=tests/fixtures/config-both.json \
  OPENAI_CODEX_FIXTURE=tests/fixtures/openai-codex-pango.json \
  bash -c 'source ./lib/aggregate.sh; provider_claude_json() { printf sentinel >&2; return 1; }; aggregate_provider_json openai-codex' 2>"$selection_trace")"
assert_status "seleção OpenAI retorna sucesso" "$?" 0
assert_absent "seleção OpenAI não chama Claude" sentinel "$(<"$selection_trace")"
assert_jq "seleção OpenAI retorna somente OpenAI" '.id == "openai-codex"' "$selection_out"

echo "== chamadas externas isoladas =="
count_file="$config_tmp_dir/provider-calls.log"
counted_fake="$PWD/tests/fakes/ai-usagebar-counting"
COUNT_FILE="$count_file" CLAUDE_COUNT_FIXTURE=tests/fixtures/claude-pango.json \
  OPENAI_COUNT_FIXTURE=tests/fixtures/openai-codex-pango.json \
  AI_USAGEBAR_BIN="$counted_fake" AI_USAGEBAR_OPENAI_BIN="$counted_fake" \
  USAGEBAR_CONFIG=tests/fixtures/config-both.json bash "$CLAUDE_WRAPPER" >"$config_tmp_dir/count-claude.out"
assert_equals "Claude chama exatamente uma vez" 1 "$(count_file_lines "$count_file")"
assert_contains "Claude fake recebe anthropic" "anthropic" "$(<"$count_file")"
rm -f "$count_file"
COUNT_FILE="$count_file" CLAUDE_COUNT_FIXTURE=tests/fixtures/claude-pango.json \
  OPENAI_COUNT_FIXTURE=tests/fixtures/openai-codex-pango.json \
  AI_USAGEBAR_BIN="$counted_fake" AI_USAGEBAR_OPENAI_BIN="$counted_fake" \
  USAGEBAR_CONFIG=tests/fixtures/config-both.json bash "$OPENAI_WRAPPER" >"$config_tmp_dir/count-openai.out"
assert_equals "OpenAI chama exatamente uma vez" 1 "$(count_file_lines "$count_file")"
assert_contains "OpenAI fake recebe openai" "--vendor openai" "$(<"$count_file")"
rm -f "$count_file"
COUNT_FILE="$count_file" CLAUDE_COUNT_FIXTURE=tests/fixtures/claude-pango.json \
  OPENAI_COUNT_FIXTURE=tests/fixtures/openai-codex-pango.json \
  AI_USAGEBAR_BIN="$counted_fake" AI_USAGEBAR_OPENAI_BIN="$counted_fake" \
  USAGEBAR_CONFIG=tests/fixtures/config-claude-only.json bash "$OPENAI_WRAPPER" >"$config_tmp_dir/count-disabled.out"
assert_equals "provider desabilitado não chama motor" 0 "$(count_file_lines "$count_file")"

echo "== wrapper Claude =="

for boundary in 49 50 79 80 100; do
  boundary_fixture="$config_tmp_dir/claude-$boundary.json"
  printf '%s\n' "{\"text\":\"$boundary;10;0;—;—;—;\$0.00;\$0.00\"}" >"$boundary_fixture"
  run_wrapper "$CLAUDE_WRAPPER" tests/fixtures/config-both.json "$boundary_fixture"
  assert_status "Claude wrapper limite $boundary" "$plugin_status" 0
  expected_emoji=🟢
  [[ $boundary -ge 50 ]] && expected_emoji=🟡
  [[ $boundary -ge 80 ]] && expected_emoji=🔴
  assert_header_plain "Claude header simples $boundary" "$expected_emoji 5h $boundary%" "$out"
done

run_wrapper "$CLAUDE_WRAPPER" tests/fixtures/config-both.json tests/fixtures/claude-pango.json
assert_one_pipe_per_line "Claude tem no máximo uma pipe por linha" "$out"
assert_contains "Claude menu sessão" "Sessão (5h)   44%" "$out"
assert_contains "Claude menu reset e fonte" "Sessão (5h)   44% USADO — Reinicia em 2h 08m — Fonte: ai-usagebar" "$out"
assert_contains "Claude menu weekly" "Semana (7d)   57%" "$out"
assert_contains "Claude extra gasto limite" "Uso extra   \$2206.91 / \$3000.00" "$out"
assert_contains "Claude critical" "Janela crítica: 7d 57%" "$out"
assert_absent "Claude fonte não é parâmetro" "source=" "$out"
assert_contains "Claude refresh" "Atualizar agora | refresh=true" "$out"
assert_absent "Claude não vaza tooltip" "span" "$out"
assert_absent "Claude não vaza tokens" "token" "$out"

echo "== wrapper OpenAI/Codex =="
run_wrapper "$OPENAI_WRAPPER" tests/fixtures/config-both.json tests/fixtures/openai-codex-pango.json
assert_status "OpenAI wrapper retorna sucesso" "$plugin_status" 0
assert_one_pipe_per_line "OpenAI tem no máximo uma pipe por linha" "$out"
assert_header_plain "OpenAI header simples" "🟢 5h 32%" "$out"
assert_contains "OpenAI menu sessão" "Sessão (5h)   32%" "$out"
assert_contains "OpenAI menu crédito" "Crédito disponível   \$2.50" "$out"
assert_contains "OpenAI menu fonte" "Sessão (5h)   32% USADO — Reinicia em 2h 10m — Fonte: ai-usagebar" "$out"
assert_absent "OpenAI fonte não é parâmetro" "source=" "$out"
assert_contains "OpenAI refresh" "Atualizar agora | refresh=true" "$out"
assert_absent "OpenAI não vaza tooltip" "cookie" "$out"
assert_absent "OpenAI não vaza tokens" "token" "$out"
assert_absent "OpenAI não chama Claude" "Claude" "$out"

run_wrapper "$CLAUDE_WRAPPER" tests/fixtures/config-both.json tests/fixtures/claude-real-empty-extra.json
assert_status "Claude wrapper aceita resposta real sem extras" "$plugin_status" 0
assert_contains "Claude real wrapper preserva 62%" "🟡 5h 62%" "$(bar_line "$out")"
assert_absent "Claude sem extras não renderiza Uso extra" "Uso extra" "$out"
assert_absent "Claude sem extras não renderiza null" "null / null" "$out"
run_wrapper "$OPENAI_WRAPPER" tests/fixtures/config-both.json tests/fixtures/openai-codex-real-zero.json
assert_status "OpenAI wrapper aceita saldo numérico real" "$plugin_status" 0
assert_contains "OpenAI real wrapper preserva 47%" "🟢 5h 47%" "$(bar_line "$out")"
assert_contains "OpenAI real wrapper renderiza crédito zero" "Crédito disponível   0" "$out"
run_wrapper "$OPENAI_WRAPPER" tests/fixtures/config-both.json tests/fixtures/openai-codex-real-decimal.json
assert_status "OpenAI wrapper aceita decimal permitido" "$plugin_status" 0
assert_contains "OpenAI wrapper renderiza decimal sem mutação" "Crédito disponível   12.3456" "$out"
run_wrapper "$OPENAI_WRAPPER" tests/fixtures/config-both.json "$openai_tmp_dir/invalid-credit.json"
assert_status "OpenAI wrapper rejeita crédito hostil" "$plugin_status" 0
assert_contains "OpenAI wrapper converte crédito hostil em erro" "⚪ !" "$(bar_line "$out")"

for boundary in 49 50 79 80 100; do
  boundary_fixture="$config_tmp_dir/openai-$boundary.json"
  printf '%s\n' "{\"text\":\"$boundary;10;—;—;n/a\"}" >"$boundary_fixture"
  run_wrapper "$OPENAI_WRAPPER" tests/fixtures/config-both.json "$boundary_fixture"
  assert_status "OpenAI limite $boundary" "$plugin_status" 0
  expected_emoji=🟢
  [[ $boundary -ge 50 ]] && expected_emoji=🟡
  [[ $boundary -ge 80 ]] && expected_emoji=🔴
  assert_header_plain "OpenAI header simples $boundary" "$expected_emoji 5h $boundary%" "$out"
done

echo "== wrappers desabilitados e erros =="
run_wrapper "$OPENAI_WRAPPER" tests/fixtures/config-claude-only.json tests/fixtures/openai-codex-pango.json
assert_status "OpenAI desabilitado retorna sucesso" "$plugin_status" 0
assert_equals "OpenAI desabilitado não imprime" "" "$out"
run_wrapper "$CLAUDE_WRAPPER" tests/fixtures/config-claude-only.json tests/fixtures/claude-pango.json
assert_status "Claude desabilitado retorna sucesso" "$plugin_status" 0
assert_equals "Claude desabilitado não imprime" "" "$out"
run_wrapper "$OPENAI_WRAPPER" tests/fixtures/config-both.json tests/fixtures/openai-codex-invalid.json
assert_status "OpenAI erro retorna sucesso de render" "$plugin_status" 0
assert_one_pipe_per_line "OpenAI erro tem no máximo uma pipe por linha" "$out"
assert_line "OpenAI erro é textual e neutro" "⚪ !" "$(bar_line "$out")"
assert_absent "OpenAI erro não tem templateImage" "templateImage" "$(bar_line "$out")"
assert_absent "OpenAI erro não tem image" "image=" "$(bar_line "$out")"
assert_absent "OpenAI erro não chama Claude" "Claude" "$out"
assert_absent "OpenAI erro não vaza payload" "cookie" "$out"

tui_fixture="$config_tmp_dir/tui"
printf '#!/usr/bin/env bash\n' >"$tui_fixture"
chmod +x "$tui_fixture"
run_wrapper "$CLAUDE_WRAPPER" tests/fixtures/config-both.json tests/fixtures/claude-pango.json "$tui_fixture"
assert_contains "Claude mostra TUI quando binário existe" "Abrir TUI completa" "$out"
assert_bash_parameter_path "TUI segura recupera path sem quoting" "$tui_fixture" "$out"
assert_contains "TUI segura é acionável no terminal" "bash=$tui_fixture terminal=true" "$out"
run_wrapper "$CLAUDE_WRAPPER" tests/fixtures/config-both.json tests/fixtures/claude-pango.json /nonexistent/tui
assert_absent "Claude omite TUI quando binário não existe" "Abrir TUI completa" "$out"

default_tui_home="$config_tmp_dir/default-home"
default_tui_bin="$default_tui_home/.cargo/bin"
mkdir -p "$default_tui_bin"
printf '#!/usr/bin/env bash\n' >"$default_tui_bin/ai-usagebar-tui"
chmod +x "$default_tui_bin/ai-usagebar-tui"
default_tui_out="$(HOME="$default_tui_home" AI_USAGEBAR_TUI_BIN='' \
  USAGEBAR_CONFIG=tests/fixtures/config-both.json \
  CLAUDE_USAGE_FIXTURE=tests/fixtures/claude-pango.json bash "$CLAUDE_WRAPPER")"
assert_contains "TUI usa default ai-usagebar-tui" "bash=$default_tui_bin/ai-usagebar-tui terminal=true" "$default_tui_out"
assert_bash_parameter_path "TUI padrão recupera path seguro" "$default_tui_bin/ai-usagebar-tui" "$default_tui_out"

for hostile_tui_path in \
  "$config_tmp_dir/tui space/ai-usagebar-tui" \
  "$config_tmp_dir/tui'quote/ai-usagebar-tui" \
  "$config_tmp_dir/tui\"quote/ai-usagebar-tui" \
  "$config_tmp_dir/tui|pipe/ai-usagebar-tui" \
  "$config_tmp_dir/tui$'\n'control/ai-usagebar-tui"; do
  mkdir -p "$(dirname "$hostile_tui_path")"
  printf '#!/usr/bin/env bash\n' >"$hostile_tui_path"
  chmod +x "$hostile_tui_path"
  run_wrapper "$CLAUDE_WRAPPER" tests/fixtures/config-both.json \
    tests/fixtures/claude-pango.json "$hostile_tui_path"
  assert_absent "TUI hostil é omitido" "Abrir TUI completa" "$out"
  assert_one_pipe_per_line "TUI hostil não quebra linhas" "$out"
done

echo "== instalação offline e idempotente =="
repo_dir="$PWD"
install_tmp="$config_tmp_dir/install"
install_home="$install_tmp/home with spaces"
install_plugins="$install_tmp/swiftbar/Plugin's with spaces"
install_fake_bin="$install_tmp/fake-bin"
install_log="$install_tmp/commands.log"
network_log="$install_tmp/network.log"
mkdir -p "$install_home" "$install_plugins" "$install_fake_bin"
: >"$network_log"
printf '%s\n' '#!/usr/bin/env bash' \
  'expected="install --git https://github.com/akitaonrails/ai-usagebar --rev ad0dd54eaf16f8dceb780aa643505febafea635e"' \
  '[[ "$*" == "$expected" ]] || exit 64' \
  ': "${INSTALL_LOG:=/dev/null}"' \
  'printf "cargo %s\\n" "$*" >>"$INSTALL_LOG"' \
  '{ printf "#!/usr/bin/env bash\\n" >"$(dirname "$0")/ai-usagebar"; chmod +x "$(dirname "$0")/ai-usagebar"; exit 0; }' >"$install_fake_bin/cargo"
printf '%s\n' '#!/usr/bin/env bash' \
  ': "${INSTALL_LOG:=/dev/null}"' \
  'printf "brew %s\\n" "$*" >>"$INSTALL_LOG"' \
  'case "$*" in' \
  '  "list --cask swiftbar") exit 1 ;;' \
  '  "install jq"|"install --cask swiftbar") exit 0 ;;' \
  '  *) exit 64 ;;' \
  'esac' >"$install_fake_bin/brew"
chmod +x "$install_fake_bin/cargo" "$install_fake_bin/brew"
controlled_path="$install_fake_bin:/usr/bin:/bin:/usr/sbin:/sbin"
for network_fake in curl wget git; do
  printf '%s\n' '#!/usr/bin/env bash' \
    'printf "%s %s\\n" "$(basename "$0")" "$*" >>"$NETWORK_LOG"' \
    'exit 99' >"$install_fake_bin/$network_fake"
  chmod 755 "$install_fake_bin/$network_fake"
done
first_cancel_home="$install_tmp/first-cancel-home"
first_cancel_plugins="$install_tmp/first-cancel-plugins"
printf '' | HOME="$first_cancel_home" SWIFTBAR_PLUGIN_DIR="$first_cancel_plugins" \
  PATH="$controlled_path" ./install.sh >"$install_tmp/first-cancel.out" 2>&1
first_cancel_status=$?
assert_status "primeira instalação cancelada retorna erro" "$first_cancel_status" 2
assert_path_absent "cancelamento não cria config" "$first_cancel_home/Library/Application Support/usagebar-mac/config.json"
assert_path_absent "cancelamento não cria current" "$first_cancel_plugins/usagebar-mac/current"
assert_path_absent "cancelamento não cria launcher Claude" "$first_cancel_plugins/usagebar-claude.5m.sh"
assert_path_absent "cancelamento não cria launcher OpenAI" "$first_cancel_plugins/usagebar-openai-codex.5m.sh"

first_failure_bin="$install_tmp/first-failure-bin"
mkdir -p "$first_failure_bin"
printf '%s\n' '#!/usr/bin/env bash' \
  'count=0; [[ -f "$CP_COUNT_FILE" ]] && count="$(<"$CP_COUNT_FILE")"' \
  'count=$((count + 1)); printf "%s" "$count" >"$CP_COUNT_FILE"' \
  '[[ "$count" -eq 1 ]] && exit 77' \
  'exec /bin/cp "$@"' >"$first_failure_bin/cp"
chmod 755 "$first_failure_bin/cp"
first_copy_home="$install_tmp/first-copy-home"
first_copy_plugins="$install_tmp/first-copy-plugins"
printf 's\ns\ns\n' | CP_COUNT_FILE="$install_tmp/first-cp.count" HOME="$first_copy_home" \
  SWIFTBAR_PLUGIN_DIR="$first_copy_plugins" PATH="$first_failure_bin:$controlled_path" \
  ./install.sh >"$install_tmp/first-copy.out" 2>&1
first_copy_status=$?
assert_status "falha de cópia na primeira instalação retorna erro" "$first_copy_status" 1
assert_path_absent "falha de cópia não cria current" "$first_copy_plugins/usagebar-mac/current"
assert_path_absent "falha de cópia não cria config" "$first_copy_home/Library/Application Support/usagebar-mac/config.json"
assert_path_absent "falha de cópia não cria launcher Claude" "$first_copy_plugins/usagebar-claude.5m.sh"

first_promotion_home="$install_tmp/first-promotion-home"
first_promotion_plugins="$install_tmp/first-promotion-plugins"
printf 's\ns\ns\n' | INSTALL_MV_FAIL_AT=1 HOME="$first_promotion_home" \
  SWIFTBAR_PLUGIN_DIR="$first_promotion_plugins" PATH="$controlled_path" \
  ./install.sh >"$install_tmp/first-promotion.out" 2>&1
first_promotion_status=$?
assert_status "falha de promoção na primeira instalação retorna erro" "$first_promotion_status" 1
assert_path_absent "falha de promoção não cria current" "$first_promotion_plugins/usagebar-mac/current"
assert_path_absent "falha de promoção não cria config" "$first_promotion_home/Library/Application Support/usagebar-mac/config.json"
assert_path_absent "falha de promoção não cria launcher Claude" "$first_promotion_plugins/usagebar-claude.5m.sh"
late_rm_home="$install_tmp/late-rm-home"
late_rm_plugins="$install_tmp/late-rm-plugins"
mkdir -p "$late_rm_plugins"
printf '%s\n' legacy >"$late_rm_plugins/claude-usage.5m.sh"
printf 's\ns\nn\ns\n' | INSTALL_RM_FAIL=legacy HOME="$late_rm_home" \
  SWIFTBAR_PLUGIN_DIR="$late_rm_plugins" PATH="$controlled_path" \
  ./install.sh >"$install_tmp/late-rm.out" 2>&1
late_rm_status=$?
assert_status "falha rm tardia retorna erro" "$late_rm_status" 77
assert_path_absent "falha rm tardia remove config" "$late_rm_home/Library/Application Support/usagebar-mac/config.json"
assert_path_absent "falha rm tardia remove current" "$late_rm_plugins/usagebar-mac/current"
assert_path_absent "falha rm tardia remove launcher Claude" "$late_rm_plugins/usagebar-claude.5m.sh"
assert_path_absent "falha rm tardia remove launcher OpenAI" "$late_rm_plugins/usagebar-openai-codex.5m.sh"
assert_path_exists "falha rm tardia preserva legado" "$late_rm_plugins/claude-usage.5m.sh"
hybrid_config_home="$install_tmp/hybrid-config-home"
hybrid_config_plugins="$install_tmp/hybrid-config-plugins"
mkdir -p "$hybrid_config_home/Library/Application Support/usagebar-mac"
printf '%s\n' '{"providers":{"claude":{"enabled":true,"order":1},"openai-codex":{"enabled":false,"order":2},"antigravity":{"enabled":false,"order":3}}}' >"$hybrid_config_home/Library/Application Support/usagebar-mac/config.json"
printf 'n\n' | INSTALL_MV_FAIL_AT=1 HOME="$hybrid_config_home" \
  SWIFTBAR_PLUGIN_DIR="$hybrid_config_plugins" PATH="$controlled_path" ./install.sh >"$install_tmp/hybrid-config.out" 2>&1
assert_status "híbrido config sem runtime falha" "$?" 1
assert_path_exists "híbrido preserva config" "$hybrid_config_home/Library/Application Support/usagebar-mac/config.json"
assert_path_absent "híbrido não cria current" "$hybrid_config_plugins/usagebar-mac/current"
assert_path_absent "híbrido não cria launcher" "$hybrid_config_plugins/usagebar-claude.5m.sh"

hybrid_empty_plugins="$install_tmp/hybrid-empty-plugins"
mkdir -p "$hybrid_empty_plugins"
HOME="$install_tmp/hybrid-empty-home" SWIFTBAR_PLUGIN_DIR="$hybrid_empty_plugins" PATH="$controlled_path" \
  ./install.sh </dev/null >"$install_tmp/hybrid-empty.out" 2>&1
assert_status "plugin preexistente vazio cancela" "$?" 2
assert_path_exists "plugin preexistente vazio é preservado" "$hybrid_empty_plugins"
assert_path_absent "plugin vazio não cria suporte" "$hybrid_empty_plugins/usagebar-mac"
rm -f "$install_fake_bin/ai-usagebar"
: >"$install_log"

printf 's\ns\nn\n' | INSTALL_LOG="$install_log" NETWORK_LOG="$network_log" HOME="$install_home" \
  SWIFTBAR_PLUGIN_DIR="$install_plugins" PATH="$controlled_path" \
  ./install.sh >"$install_tmp/first.out"
assert_status "instalação offline retorna sucesso" "$?" 0
assert_equals "fakes de rede não foram chamados" "" "$(<"$network_log")"
assert_contains "cargo fake registra argv exato" "cargo install --git https://github.com/akitaonrails/ai-usagebar --rev ad0dd54eaf16f8dceb780aa643505febafea635e" "$(<"$install_log")"
for installed_file in usagebar-claude.5m.sh usagebar-openai-codex.5m.sh; do
  assert_path_exists "$installed_file foi instalado" "$install_plugins/$installed_file"
done
assert_path_exists "current foi instalado" "$install_plugins/usagebar-mac/current"
assert_path_exists "core foi instalado" "$install_plugins/usagebar-mac/current/usagebar-core.sh"
assert_path_exists "releases foi instalado" "$install_plugins/usagebar-mac/releases"
assert_path_exists "manifesto foi instalado" "$install_plugins/usagebar-mac/current/MANIFEST"
assert_path_exists "wrapper Claude versionada" "$install_plugins/usagebar-mac/current/usagebar-claude.5m.sh"
assert_path_exists "wrapper OpenAI versionada" "$install_plugins/usagebar-mac/current/usagebar-openai-codex.5m.sh"
assert_contains "launcher Claude aponta current" 'exec "$SCRIPT_DIR/usagebar-mac/current/usagebar-claude.5m.sh"' "$(<"$install_plugins/usagebar-claude.5m.sh")"
assert_contains "launcher OpenAI aponta current" 'exec "$SCRIPT_DIR/usagebar-mac/current/usagebar-openai-codex.5m.sh"' "$(<"$install_plugins/usagebar-openai-codex.5m.sh")"
for icon in claude.png openai-codex.png antigravity.png; do
  assert_path_exists "$icon foi instalado" "$install_plugins/usagebar-mac/current/assets/icons/$icon"
done
assert_equals "configuração interativa exata" \
  '{"providers":{"claude":{"enabled":true,"order":1},"openai-codex":{"enabled":true,"order":2},"antigravity":{"enabled":false,"order":3}}}' \
  "$(<"$install_home/Library/Application Support/usagebar-mac/config.json")"
assert_contains "saída informa plugins" "Plugins instalados em: $install_plugins" "$(<"$install_tmp/first.out")"
launcher_claude_hash="$(shasum -a 256 "$install_plugins/usagebar-claude.5m.sh" | cut -d' ' -f1)"
launcher_openai_hash="$(shasum -a 256 "$install_plugins/usagebar-openai-codex.5m.sh" | cut -d' ' -f1)"
release_count_before="$(find "$install_plugins/usagebar-mac/releases" -maxdepth 1 -type d -name 'release-*' | wc -l | tr -d ' ')"
anti_home="$install_tmp/antigravity-home"
anti_plugins="$install_tmp/antigravity-plugins"
printf 's\ns\ns\n' | HOME="$anti_home" SWIFTBAR_PLUGIN_DIR="$anti_plugins" \
  PATH="$controlled_path" ./install.sh >"$install_tmp/antigravity.out"
assert_status "Antigravity indisponível não falha instalação" "$?" 0
assert_equals "Antigravity s persiste false" \
  'false' "$(jq -r '.providers.antigravity.enabled' "$anti_home/Library/Application Support/usagebar-mac/config.json")"

printf 'n\n' | INSTALL_LOG="$install_log" HOME="$install_home" \
  SWIFTBAR_PLUGIN_DIR="$install_plugins" PATH="$controlled_path" \
  ./install.sh >"$install_tmp/second.out"
assert_status "reinstalação idempotente retorna sucesso" "$?" 0
assert_equals "launcher Claude não muda" "$launcher_claude_hash" "$(shasum -a 256 "$install_plugins/usagebar-claude.5m.sh" | cut -d' ' -f1)"
assert_equals "launcher OpenAI não muda" "$launcher_openai_hash" "$(shasum -a 256 "$install_plugins/usagebar-openai-codex.5m.sh" | cut -d' ' -f1)"
assert_equals "release idêntica é reutilizada" "$release_count_before" \
  "$(find "$install_plugins/usagebar-mac/releases" -maxdepth 1 -type d -name 'release-*' | wc -l | tr -d ' ')"
assert_equals "reinstalação não duplica wrapper Claude" "2" "$(find "$install_plugins" -name 'usagebar-claude.5m.sh' | wc -l | tr -d ' ')"
assert_equals "configuração existente não muda sem confirmação" \
  '{"providers":{"claude":{"enabled":true,"order":1},"openai-codex":{"enabled":true,"order":2},"antigravity":{"enabled":false,"order":3}}}' \
  "$(<"$install_home/Library/Application Support/usagebar-mac/config.json")"
legacy_wrapper_fixture="$install_tmp/legacy-wrapper-fixture"
mkdir -p "$legacy_wrapper_fixture"
cp -R "$install_plugins"/* "$legacy_wrapper_fixture/"
printf '%s\n' '#!/usr/bin/env bash' 'set -uo pipefail' 'SCRIPT_DIR="$(cd "$(dirname -- "$0")" && pwd)"' 'exec "$SCRIPT_DIR/usagebar-mac/usagebar-core.sh" --provider claude "$@"' >"$legacy_wrapper_fixture/usagebar-claude.5m.sh"
printf '%s\n' '#!/usr/bin/env bash' 'set -uo pipefail' 'SCRIPT_DIR="$(cd "$(dirname -- "$0")" && pwd)"' 'exec "$SCRIPT_DIR/usagebar-mac/usagebar-core.sh" --provider openai-codex "$@"' >"$legacy_wrapper_fixture/usagebar-openai-codex.5m.sh"
cp usagebar-core.sh "$legacy_wrapper_fixture/usagebar-core.sh"
cp -R lib assets "$legacy_wrapper_fixture/"
chmod 700 "$legacy_wrapper_fixture/usagebar-claude.5m.sh" "$legacy_wrapper_fixture/usagebar-openai-codex.5m.sh"
printf 'n\n' | HOME="$install_home" SWIFTBAR_PLUGIN_DIR="$legacy_wrapper_fixture" \
  PATH="$controlled_path" ./install.sh >"$install_tmp/legacy-wrapper-success.out"
assert_status "migração de wrapper antiga retorna sucesso" "$?" 0
assert_contains "launcher migrado tem marker" "usagebar-mac stable-launcher" "$(<"$legacy_wrapper_fixture/usagebar-claude.5m.sh")"
assert_contains "launcher migrado aponta current" 'exec "$SCRIPT_DIR/usagebar-mac/current/usagebar-claude.5m.sh"' "$(<"$legacy_wrapper_fixture/usagebar-claude.5m.sh")"
assert_path_absent "runtime root antigo removido após sucesso" "$legacy_wrapper_fixture/usagebar-core.sh"
assert_contains "wrapper antiga migrada executa Claude real" "🟡 7d 57%" \
  "$(HOME="$install_home" USAGEBAR_CONFIG="$install_home/Library/Application Support/usagebar-mac/config.json" CLAUDE_USAGE_FIXTURE="$repo_dir/tests/fixtures/claude-pango.json" "$legacy_wrapper_fixture/usagebar-claude.5m.sh")"
assert_contains "wrapper antiga migrada executa OpenAI real" "🟢 5h 32%" \
  "$(HOME="$install_home" USAGEBAR_CONFIG="$install_home/Library/Application Support/usagebar-mac/config.json" OPENAI_CODEX_FIXTURE="$repo_dir/tests/fixtures/openai-codex-pango.json" "$legacy_wrapper_fixture/usagebar-openai-codex.5m.sh")"

manifest_upgrade_plugins="$install_tmp/manifest-legacy-upgrade"
mkdir -p "$manifest_upgrade_plugins"
cp -R "$install_plugins"/* "$manifest_upgrade_plugins/"
manifest_upgrade_old="$(readlink "$manifest_upgrade_plugins/usagebar-mac/current")"
mv "$manifest_upgrade_plugins/usagebar-mac/$manifest_upgrade_old" "$manifest_upgrade_plugins/usagebar-mac/releases/release-legacy-0755"
rm "$manifest_upgrade_plugins/usagebar-mac/current"
ln -s releases/release-legacy-0755 "$manifest_upgrade_plugins/usagebar-mac/current"
manifest_upgrade_old='releases/release-legacy-0755'
printf '# legado compatível\n' >>"$manifest_upgrade_plugins/usagebar-mac/$manifest_upgrade_old/usagebar-core.sh"
printf '# wrapper legado compatível\n' >>"$manifest_upgrade_plugins/usagebar-mac/$manifest_upgrade_old/usagebar-claude.5m.sh"
chmod 755 "$manifest_upgrade_plugins/usagebar-mac/$manifest_upgrade_old/MANIFEST"
(cd "$manifest_upgrade_plugins/usagebar-mac/$manifest_upgrade_old" && find . -type f ! -name MANIFEST -print | sort | while IFS= read -r file; do file="${file#./}"; printf '%s %s %s\n' "$(stat -f '%Lp' "$file")" "$file" "$(shasum -a 256 "$file" | cut -d' ' -f1)"; done) >"$manifest_upgrade_plugins/usagebar-mac/$manifest_upgrade_old/MANIFEST"
chmod 755 "$manifest_upgrade_plugins/usagebar-claude.5m.sh" "$manifest_upgrade_plugins/usagebar-openai-codex.5m.sh"
find "$manifest_upgrade_plugins/usagebar-mac/$manifest_upgrade_old" -type f -exec chmod 755 {} +
printf '%s\n' '#!/usr/bin/env bash' 'set -uo pipefail' 'SCRIPT_DIR="$(cd "$(dirname -- "$0")" && pwd)"' 'exec "$SCRIPT_DIR/usagebar-mac/usagebar-core.sh" --provider claude "$@"' >"$manifest_upgrade_plugins/usagebar-claude.5m.sh"
printf '%s\n' '#!/usr/bin/env bash' 'set -uo pipefail' 'SCRIPT_DIR="$(cd "$(dirname -- "$0")" && pwd)"' 'exec "$SCRIPT_DIR/usagebar-mac/usagebar-core.sh" --provider openai-codex "$@"' >"$manifest_upgrade_plugins/usagebar-openai-codex.5m.sh"
printf 'n\n' | HOME="$install_home" SWIFTBAR_PLUGIN_DIR="$manifest_upgrade_plugins" PATH="$controlled_path" ./install.sh >"$install_tmp/manifest-legacy-upgrade.out" 2>&1
manifest_upgrade_status=$?
assert_status "manifesto legado 0755 permite upgrade" "$manifest_upgrade_status" 0
assert_not_equals "upgrade promove release nova" "$manifest_upgrade_old" "$(readlink "$manifest_upgrade_plugins/usagebar-mac/current")"
assert_equals "manifesto legado corrigido para 0644" 644 "$(stat -f '%Lp' "$manifest_upgrade_plugins/usagebar-mac/$manifest_upgrade_old/MANIFEST")"
assert_contains "upgrade migra Claude legado" "usagebar-mac stable-launcher" "$(<"$manifest_upgrade_plugins/usagebar-claude.5m.sh")"
assert_equals "todo manifesto publicado é 0644" 0 "$(find "$manifest_upgrade_plugins/usagebar-mac/releases" -name MANIFEST ! -perm 0644 | wc -l | tr -d ' ')"
assert_equals "upgrade reconcilia lib para 0644" 644 "$(stat -f '%Lp' "$manifest_upgrade_plugins/usagebar-mac/$manifest_upgrade_old/lib/config.sh")"
assert_equals "upgrade reconcilia asset para 0644" 644 "$(stat -f '%Lp' "$manifest_upgrade_plugins/usagebar-mac/$manifest_upgrade_old/assets/icons/claude.png")"
assert_equals "upgrade preserva script em 0755" 755 "$(stat -f '%Lp' "$manifest_upgrade_plugins/usagebar-mac/$manifest_upgrade_old/usagebar-core.sh")"

manifest_late_plugins="$install_tmp/manifest-legacy-late"
mkdir -p "$manifest_late_plugins"
cp -R "$manifest_upgrade_plugins"/* "$manifest_late_plugins/"
manifest_late_old="$(readlink "$manifest_late_plugins/usagebar-mac/current")"
chmod 755 "$manifest_late_plugins/usagebar-mac/$manifest_late_old/MANIFEST"
find "$manifest_late_plugins/usagebar-mac/$manifest_late_old" -type f -exec chmod 755 {} +
manifest_late_lib_mode=755
cp usagebar-core.sh "$manifest_late_plugins/usagebar-core.sh"
cp -R lib assets "$manifest_late_plugins/"
printf 'legacy\n' >"$manifest_late_plugins/claude-usage.5m.sh"
printf '%s\n' '#!/usr/bin/env bash' 'set -uo pipefail' 'SCRIPT_DIR="$(cd "$(dirname -- "$0")" && pwd)"' 'exec "$SCRIPT_DIR/usagebar-mac/usagebar-core.sh" --provider claude "$@"' >"$manifest_late_plugins/usagebar-claude.5m.sh"
printf '%s\n' '#!/usr/bin/env bash' 'set -uo pipefail' 'SCRIPT_DIR="$(cd "$(dirname -- "$0")" && pwd)"' 'exec "$SCRIPT_DIR/usagebar-mac/usagebar-core.sh" --provider openai-codex "$@"' >"$manifest_late_plugins/usagebar-openai-codex.5m.sh"
printf 'n\ns\n' | INSTALL_RM_FAIL=legacy HOME="$install_home" SWIFTBAR_PLUGIN_DIR="$manifest_late_plugins" PATH="$controlled_path" ./install.sh >"$install_tmp/manifest-legacy-late.out" 2>&1
assert_status "falha tardia restaura manifesto legado" "$?" 77
assert_equals "manifesto legado restaura modo 0755" 755 "$(stat -f '%Lp' "$manifest_late_plugins/usagebar-mac/$manifest_late_old/MANIFEST")"
assert_equals "falha tardia restaura modo original da lib" "$manifest_late_lib_mode" "$(stat -f '%Lp' "$manifest_late_plugins/usagebar-mac/$manifest_late_old/lib/config.sh")"
assert_equals "falha tardia restaura current" "$manifest_late_old" "$(readlink "$manifest_late_plugins/usagebar-mac/current")"
assert_path_exists "falha tardia restaura runtime root" "$manifest_late_plugins/usagebar-core.sh"

legacy_rollback_fixture="$install_tmp/legacy-wrapper-rollback"
mkdir -p "$legacy_rollback_fixture"
cp -R "$install_plugins"/* "$legacy_rollback_fixture/"
printf '%s\n' '#!/usr/bin/env bash' 'set -uo pipefail' 'SCRIPT_DIR="$(cd "$(dirname -- "$0")" && pwd)"' 'exec "$SCRIPT_DIR/usagebar-mac/usagebar-core.sh" --provider claude "$@"' >"$legacy_rollback_fixture/usagebar-claude.5m.sh"
printf '%s\n' '#!/usr/bin/env bash' 'set -uo pipefail' 'SCRIPT_DIR="$(cd "$(dirname -- "$0")" && pwd)"' 'exec "$SCRIPT_DIR/usagebar-mac/usagebar-core.sh" --provider openai-codex "$@"' >"$legacy_rollback_fixture/usagebar-openai-codex.5m.sh"
cp usagebar-core.sh "$legacy_rollback_fixture/usagebar-core.sh"
cp -R lib assets "$legacy_rollback_fixture/"
chmod 700 "$legacy_rollback_fixture/usagebar-claude.5m.sh" "$legacy_rollback_fixture/usagebar-openai-codex.5m.sh"
printf 'n\n' | INSTALL_LAUNCHER_FAIL=openai-codex HOME="$install_home" \
  SWIFTBAR_PLUGIN_DIR="$legacy_rollback_fixture" PATH="$controlled_path" \
  ./install.sh >"$install_tmp/legacy-wrapper-rollback.out" 2>&1
assert_status "falha migração wrapper restaura antigas" "$?" 1
assert_equals "wrapper antiga Claude restaurada" 'exec "$SCRIPT_DIR/usagebar-mac/usagebar-core.sh" --provider claude "$@"' \
  "$(sed -n '4p' "$legacy_rollback_fixture/usagebar-claude.5m.sh")"
assert_equals "modo wrapper antiga restaurado" 700 "$(stat -f '%Lp' "$legacy_rollback_fixture/usagebar-claude.5m.sh")"
assert_equals "wrapper antiga OpenAI restaurada" 'exec "$SCRIPT_DIR/usagebar-mac/usagebar-core.sh" --provider openai-codex "$@"' \
  "$(sed -n '4p' "$legacy_rollback_fixture/usagebar-openai-codex.5m.sh")"
assert_equals "modo wrapper antiga OpenAI restaurado" 700 "$(stat -f '%Lp' "$legacy_rollback_fixture/usagebar-openai-codex.5m.sh")"
assert_path_exists "runtime root antigo preservado no rollback" "$legacy_rollback_fixture/usagebar-core.sh"
assert_equals "backup wrapper removido no rollback" "" \
  "$(find "$legacy_rollback_fixture" -name '.usagebar-*.legacy-backup.*' -o -name '.usagebar-*.launcher.*')"

legacy_runtime_rollback="$install_tmp/legacy-runtime-rollback"
mkdir -p "$legacy_runtime_rollback"
cp -R "$install_plugins"/* "$legacy_runtime_rollback/"
printf '%s\n' '#!/usr/bin/env bash' 'set -uo pipefail' 'SCRIPT_DIR="$(cd "$(dirname -- "$0")" && pwd)"' 'exec "$SCRIPT_DIR/usagebar-mac/usagebar-core.sh" --provider claude "$@"' >"$legacy_runtime_rollback/usagebar-claude.5m.sh"
printf '%s\n' '#!/usr/bin/env bash' 'set -uo pipefail' 'SCRIPT_DIR="$(cd "$(dirname -- "$0")" && pwd)"' 'exec "$SCRIPT_DIR/usagebar-mac/usagebar-core.sh" --provider openai-codex "$@"' >"$legacy_runtime_rollback/usagebar-openai-codex.5m.sh"
cp usagebar-core.sh "$legacy_runtime_rollback/usagebar-core.sh"
cp -R lib assets "$legacy_runtime_rollback/"
printf 'legacy\n' >"$legacy_runtime_rollback/claude-usage.5m.sh"
chmod 700 "$legacy_runtime_rollback/usagebar-claude.5m.sh" "$legacy_runtime_rollback/usagebar-openai-codex.5m.sh" "$legacy_runtime_rollback/usagebar-core.sh"
runtime_core_before="$(shasum -a 256 "$legacy_runtime_rollback/usagebar-core.sh" | cut -d' ' -f1)"
runtime_core_mode="$(stat -f '%Lp' "$legacy_runtime_rollback/usagebar-core.sh")"
printf 'n\ns\n' | INSTALL_RM_FAIL=legacy HOME="$install_home" \
  SWIFTBAR_PLUGIN_DIR="$legacy_runtime_rollback" PATH="$controlled_path" \
  ./install.sh >"$install_tmp/legacy-runtime-rollback.out" 2>&1
assert_status "falha tardia restaura runtime legado" "$?" 77
assert_equals "runtime legado restaura conteúdo" "$runtime_core_before" \
  "$(shasum -a 256 "$legacy_runtime_rollback/usagebar-core.sh" | cut -d' ' -f1)"
assert_equals "runtime legado restaura modo" "$runtime_core_mode" "$(stat -f '%Lp' "$legacy_runtime_rollback/usagebar-core.sh")"
assert_path_exists "lib legado restaurada após falha tardia" "$legacy_runtime_rollback/lib/providers"
assert_path_exists "assets legado restaurado após falha tardia" "$legacy_runtime_rollback/assets/icons"
assert_equals "launcher Claude restaurado após falha tardia" 'exec "$SCRIPT_DIR/usagebar-mac/usagebar-core.sh" --provider claude "$@"' \
  "$(sed -n '4p' "$legacy_runtime_rollback/usagebar-claude.5m.sh")"
assert_equals "launcher OpenAI restaurado após falha tardia" 'exec "$SCRIPT_DIR/usagebar-mac/usagebar-core.sh" --provider openai-codex "$@"' \
  "$(sed -n '4p' "$legacy_runtime_rollback/usagebar-openai-codex.5m.sh")"
assert_equals "backup runtime removido após rollback" "" \
  "$(find "$legacy_runtime_rollback" -name '.usagebar-runtime-backup.*')"

hybrid_runtime_home="$install_tmp/hybrid-runtime-home"
hybrid_runtime_plugins="$install_tmp/hybrid-runtime-plugins"
mkdir -p "$hybrid_runtime_home"
cp -R "$install_plugins" "$hybrid_runtime_plugins"
rm -rf "$hybrid_runtime_home/Library"
hybrid_runtime_target="$(readlink "$hybrid_runtime_plugins/usagebar-mac/current")"
printf '%s\n' legacy >"$hybrid_runtime_plugins/claude-usage.5m.sh"
printf 's\ns\nn\ns\n' | INSTALL_RM_FAIL=legacy HOME="$hybrid_runtime_home" \
  SWIFTBAR_PLUGIN_DIR="$hybrid_runtime_plugins" PATH="$controlled_path" ./install.sh >"$install_tmp/hybrid-runtime.out" 2>&1
assert_status "híbrido runtime sem config falha" "$?" 77
assert_path_absent "híbrido runtime não cria config" "$hybrid_runtime_home/Library/Application Support/usagebar-mac/config.json"
assert_equals "híbrido preserva current" "$hybrid_runtime_target" "$(readlink "$hybrid_runtime_plugins/usagebar-mac/current")"
assert_path_exists "híbrido preserva launcher" "$hybrid_runtime_plugins/usagebar-claude.5m.sh"

hybrid_launcher_home="$install_tmp/hybrid-launcher-home"
hybrid_launcher_plugins="$install_tmp/hybrid-launcher-plugins"
cp -R "$install_plugins" "$hybrid_launcher_plugins"
mkdir -p "$hybrid_launcher_home/Library/Application Support/usagebar-mac"
printf '%s\n' '{"providers":{"claude":{"enabled":true,"order":1},"openai-codex":{"enabled":false,"order":2},"antigravity":{"enabled":false,"order":3}}}' >"$hybrid_launcher_home/Library/Application Support/usagebar-mac/config.json"
rm -f "$hybrid_launcher_plugins/usagebar-openai-codex.5m.sh"
printf '%s\n' legacy >"$hybrid_launcher_plugins/claude-usage.5m.sh"
printf 'n\ns\n' | INSTALL_RM_FAIL=legacy HOME="$hybrid_launcher_home" \
  SWIFTBAR_PLUGIN_DIR="$hybrid_launcher_plugins" PATH="$controlled_path" ./install.sh >"$install_tmp/hybrid-launcher.out" 2>&1
assert_status "híbrido launcher ausente falha" "$?" 77
assert_path_absent "híbrido remove launcher criado" "$hybrid_launcher_plugins/usagebar-openai-codex.5m.sh"
assert_path_exists "híbrido preserva launcher preexistente" "$hybrid_launcher_plugins/usagebar-claude.5m.sh"

printf '%s\n' 'legacy' >"$install_plugins/claude-usage.5m.sh"
printf 'n\ns\n' | INSTALL_LOG="$install_log" HOME="$install_home" \
  SWIFTBAR_PLUGIN_DIR="$install_plugins" PATH="$controlled_path" \
  ./install.sh >"$install_tmp/legacy.out"
assert_status "remoção confirmada retorna sucesso" "$?" 0
assert_contains "saída confirma remoção do legado" "Plugin legado removido" "$(<"$install_tmp/legacy.out")"
assert_path_absent "legado removido após confirmação" "$install_plugins/claude-usage.5m.sh"
assert_contains "cargo usa revisão fixa" "cargo install --git https://github.com/akitaonrails/ai-usagebar --rev ad0dd54eaf16f8dceb780aa643505febafea635e" "$(<install.sh)"
upgrade_home="$install_tmp/upgrade-home"
upgrade_config="$upgrade_home/Library/Application Support/usagebar-mac/config.json"
mkdir -p "$(dirname "$upgrade_config")"
printf '%s\n' '{"providers":{"claude":{"enabled":true,"order":1},"openai-codex":{"enabled":false,"order":2},"antigravity":{"enabled":false,"order":3}}}' >"$upgrade_config"
chmod 600 "$upgrade_config"
printf '%s\n' legacy >"$install_plugins/claude-usage.5m.sh"
printf 's\nn\ns\ns\ns\n' | INSTALL_RM_FAIL=legacy HOME="$upgrade_home" \
  SWIFTBAR_PLUGIN_DIR="$install_plugins" PATH="$controlled_path" \
  ./install.sh >"$install_tmp/upgrade-late-rm.out" 2>&1
upgrade_status=$?
assert_status "upgrade falha rm restaura config" "$upgrade_status" 77
assert_equals "upgrade restaura conteúdo original" \
  '{"providers":{"claude":{"enabled":true,"order":1},"openai-codex":{"enabled":false,"order":2},"antigravity":{"enabled":false,"order":3}}}' \
  "$(<"$upgrade_config")"
assert_equals "upgrade restaura modo original" 600 "$(stat -f '%Lp' "$upgrade_config")"
assert_contains "upgrade runtime Claude continua funcional" "🟡 7d 57%" \
  "$(HOME="$upgrade_home" USAGEBAR_CONFIG="$upgrade_config" CLAUDE_USAGE_FIXTURE="$repo_dir/tests/fixtures/claude-pango.json" "$install_plugins/usagebar-claude.5m.sh")"
assert_equals "upgrade OpenAI permanece desabilitado" "" \
  "$(HOME="$upgrade_home" USAGEBAR_CONFIG="$upgrade_config" OPENAI_CODEX_FIXTURE="$repo_dir/tests/fixtures/openai-codex-pango.json" "$install_plugins/usagebar-openai-codex.5m.sh")"
assert_path_exists "upgrade preserva launcher Claude" "$install_plugins/usagebar-claude.5m.sh"
assert_path_exists "upgrade preserva launcher OpenAI" "$install_plugins/usagebar-openai-codex.5m.sh"

upgrade_snapshot() {
  local plugin_root="$1"
  (cd "$plugin_root" && {
    readlink usagebar-mac/current
    find -L usagebar-mac/releases -print | sort | while IFS= read -r release_path; do
      if [[ -f "$release_path" ]]; then
        printf '%s ' "$(stat -f '%Lp' "$release_path")"
        shasum -a 256 "$release_path"
      else
        printf '%s %s\n' "$(stat -f '%Lp' "$release_path")" "$release_path"
      fi
    done
    shasum -a 256 usagebar-claude.5m.sh usagebar-openai-codex.5m.sh
  })
}

upgrade_before_target="$(readlink "$install_plugins/usagebar-mac/current")"
upgrade_before_snapshot="$(upgrade_snapshot "$install_plugins")"
cp usagebar-core.sh "$install_tmp/upgrade-core.backup"
printf '\n' >>usagebar-core.sh
printf '%s\n' legacy >"$install_plugins/claude-usage.5m.sh"
printf 's\nn\ns\ns\ns\n' | INSTALL_RM_FAIL=legacy HOME="$upgrade_home" \
  SWIFTBAR_PLUGIN_DIR="$install_plugins" PATH="$controlled_path" \
  ./install.sh >"$install_tmp/upgrade-different-late-rm.out" 2>&1
different_upgrade_status=$?
mv "$install_tmp/upgrade-core.backup" usagebar-core.sh
assert_status "upgrade release diferente falha rm" "$different_upgrade_status" 77
assert_equals "upgrade rollback restaura symlink imediatamente" "$upgrade_before_target" \
  "$(readlink "$install_plugins/usagebar-mac/current")"
assert_equals "upgrade rollback restaura inventário/hash/modos" "$upgrade_before_snapshot" \
  "$(upgrade_snapshot "$install_plugins")"
assert_contains "launcher Claude funciona após rollback" "🟡 7d 57%" \
  "$(HOME="$upgrade_home" USAGEBAR_CONFIG="$upgrade_config" CLAUDE_USAGE_FIXTURE="$repo_dir/tests/fixtures/claude-pango.json" "$install_plugins/usagebar-claude.5m.sh")"
assert_equals "launcher OpenAI continua desabilitado" "" \
  "$(HOME="$upgrade_home" USAGEBAR_CONFIG="$upgrade_config" OPENAI_CODEX_FIXTURE="$repo_dir/tests/fixtures/openai-codex-pango.json" "$install_plugins/usagebar-openai-codex.5m.sh")"
assert_equals "não há backups/temp de upgrade" "" \
  "$(find "$install_plugins" "$upgrade_home/Library/Application Support/usagebar-mac" -name '.config.json.*' -o -name '.usagebar-*' -o -name '.staging.*' 2>/dev/null)"
identical_before_target="$(readlink "$install_plugins/usagebar-mac/current")"
identical_before_snapshot="$(upgrade_snapshot "$install_plugins")"
printf '%s\n' legacy >"$install_plugins/claude-usage.5m.sh"
printf 'n\ns\n' | INSTALL_RM_FAIL=legacy HOME="$upgrade_home" \
  SWIFTBAR_PLUGIN_DIR="$install_plugins" PATH="$controlled_path" \
  ./install.sh >"$install_tmp/upgrade-identical-late-rm.out" 2>&1
identical_upgrade_status=$?
assert_status "upgrade release idêntica falha rm" "$identical_upgrade_status" 77
assert_equals "upgrade idêntico restaura symlink" "$identical_before_target" \
  "$(readlink "$install_plugins/usagebar-mac/current")"
assert_equals "upgrade idêntico preserva releases completas" "$identical_before_snapshot" \
  "$(upgrade_snapshot "$install_plugins")"
assert_equals "upgrade idêntico sem backups/temp" "" \
  "$(find "$install_plugins" "$upgrade_home/Library/Application Support/usagebar-mac" -name '.config.json.*' -o -name '.usagebar-*' -o -name '.staging.*' 2>/dev/null)"
post_move_before_snapshot="$(upgrade_snapshot "$install_plugins")"
post_move_legacy_mode=755
printf '%s\n' legacy-post-move >"$install_plugins/claude-usage.5m.sh"
chmod "$post_move_legacy_mode" "$install_plugins/claude-usage.5m.sh"
printf 'n\ns\n' | INSTALL_RM_FAIL_AFTER_MOVE=legacy HOME="$upgrade_home" \
  SWIFTBAR_PLUGIN_DIR="$install_plugins" PATH="$controlled_path" \
  ./install.sh >"$install_tmp/upgrade-post-move.out" 2>&1
post_move_status=$?
assert_status "falha após mover legado retorna erro" "$post_move_status" 77
assert_equals "legado original restaurado após falha tardia" legacy-post-move \
  "$(<"$install_plugins/claude-usage.5m.sh")"
assert_equals "modo legado restaurado após falha tardia" "$post_move_legacy_mode" \
  "$(stat -f '%Lp' "$install_plugins/claude-usage.5m.sh")"
assert_equals "estado completo preservado após mover legado" "$post_move_before_snapshot" \
  "$(upgrade_snapshot "$install_plugins")"
assert_equals "backup legado/temp removidos após rollback" "" \
  "$(find "$install_plugins" -name '.claude-usage.legacy.*' -o -name '.retention-backup.*' -o -name '.config.json.*' -o -name '.usagebar-*' -o -name '.staging.*' 2>/dev/null)"
chmod_before_legacy="$(upgrade_snapshot "$install_plugins")"
printf '%s\n' legacy-chmod >"$install_plugins/claude-usage.5m.sh"
chmod 744 "$install_plugins/claude-usage.5m.sh"
printf 'n\ns\n' | INSTALL_CHMOD_FAIL=legacy HOME="$upgrade_home" \
  SWIFTBAR_PLUGIN_DIR="$install_plugins" PATH="$controlled_path" \
  ./install.sh >"$install_tmp/upgrade-chmod-failure.out" 2>&1
chmod_failure_status=$?
assert_status "falha chmod do legado retorna erro" "$chmod_failure_status" 77
assert_equals "falha chmod restaura conteúdo legado" legacy-chmod "$(<"$install_plugins/claude-usage.5m.sh")"
assert_equals "falha chmod restaura modo legado" 744 "$(stat -f '%Lp' "$install_plugins/claude-usage.5m.sh")"
assert_equals "falha chmod preserva estado publicado" "$chmod_before_legacy" "$(upgrade_snapshot "$install_plugins")"
assert_equals "falha chmod não deixa temporários" "" \
  "$(find "$install_plugins" -name '.claude-usage.legacy.*' -o -name '.retention-backup.*' -o -name '.config.json.*' -o -name '.usagebar-*' -o -name '.staging.*' 2>/dev/null)"

printf 'n\n' | HOME="$upgrade_home" SWIFTBAR_PLUGIN_DIR="$install_plugins" \
  PATH="$controlled_path" ./install.sh >"$install_tmp/post-commit-sync.out" 2>&1
assert_status "sincronização antes do pós-commit retorna sucesso" "$?" 0
post_commit_before="$(upgrade_snapshot "$install_plugins")"
printf 'n\n' | INSTALL_FAIL_AFTER_COMMIT=1 HOME="$upgrade_home" \
  SWIFTBAR_PLUGIN_DIR="$install_plugins" PATH="$controlled_path" \
  ./install.sh >"$install_tmp/upgrade-post-commit.out" 2>&1
post_commit_status=$?
assert_status "falha pós-commit retorna erro" "$post_commit_status" 77
assert_equals "falha pós-commit preserva estado publicado" "$post_commit_before" "$(upgrade_snapshot "$install_plugins")"
assert_equals "falha pós-commit não deixa temporários" "" \
  "$(find "$install_plugins" "$upgrade_home/Library/Application Support/usagebar-mac" -name '.claude-usage.legacy.*' -o -name '.retention-backup.*' -o -name '.config.json.*' -o -name '.usagebar-*' -o -name '.staging.*' 2>/dev/null)"

empty_out="$(HOME="$install_home/empty" SWIFTBAR_PLUGIN_DIR="$install_tmp/empty-plugins" \
  PATH="$controlled_path" ./install.sh </dev/null 2>&1)"
empty_status=$?
assert_status "stdin vazio retorna erro" "$empty_status" 2
assert_contains "stdin vazio tem mensagem única" "Entrada encerrada; instalação cancelada." "$empty_out"
invalid_out="$(HOME="$install_home/invalid" SWIFTBAR_PLUGIN_DIR="$install_tmp/invalid-plugins" \
  PATH="$controlled_path" ./install.sh <<< 'x' 2>&1)"
invalid_status=$?
assert_status "resposta inválida seguida de EOF retorna erro" "$invalid_status" 2
assert_equals "resposta inválida e EOF emite uma mensagem" "1" "$(grep -c 'Entrada encerrada; instalação cancelada.' <<<"$invalid_out")"
for mode_path in "$install_plugins/usagebar-mac/current/lib/config.sh" "$install_plugins/usagebar-mac/current/assets/icons/claude.png" \
  "$install_plugins/usagebar-mac/current/usagebar-core.sh" "$install_plugins/usagebar-claude.5m.sh"; do
  expected_mode=644
  [[ "$mode_path" == *usagebar-core.sh || "$mode_path" == *.5m.sh ]] && expected_mode=755
  assert_equals "modo determinístico $mode_path" "$expected_mode" "$(stat -f '%Lp' "$mode_path")"
done
assert_equals "config modo 600" 600 "$(stat -f '%Lp' "$install_home/Library/Application Support/usagebar-mac/config.json")"
installed_wrapper_out="$(cd "$install_tmp" && HOME="$install_home" USAGEBAR_CONFIG="$install_home/Library/Application Support/usagebar-mac/config.json" \
  CLAUDE_USAGE_FIXTURE="$repo_dir/tests/fixtures/claude-pango.json" "$install_plugins/usagebar-claude.5m.sh")"
assert_contains "wrapper instalada funciona" "🟡 7d 57%" "$installed_wrapper_out"
assert_status "core instalado é idêntico" "$(cmp -s usagebar-core.sh "$install_plugins/usagebar-mac/current/usagebar-core.sh"; echo $?)" 0
assert_status "lib instalada sem stale" "$(diff -qr lib "$install_plugins/usagebar-mac/current/lib" >/dev/null; echo $?)" 0
assert_status "assets instalados sem stale" "$(diff -qr assets "$install_plugins/usagebar-mac/current/assets" >/dev/null; echo $?)" 0
mkdir -p "$install_plugins/usagebar-mac/releases/release-stale"
printf '%s\n' stale >"$install_plugins/usagebar-mac/releases/release-stale/stale.sh"
printf 'n\n' | HOME="$install_home" SWIFTBAR_PLUGIN_DIR="$install_plugins" \
  PATH="$controlled_path" ./install.sh >"$install_tmp/stale.out"
assert_status "substituição sem stale retorna sucesso" "$?" 0
assert_path_exists "release não-current dentro da retenção" "$install_plugins/usagebar-mac/releases/release-stale"
for retained_release in release-retain-1 release-retain-2 release-retain-3; do
  mkdir -p "$install_plugins/usagebar-mac/releases/$retained_release"
  printf '%s\n' "$retained_release" >"$install_plugins/usagebar-mac/releases/$retained_release/MANIFEST"
done
touch -t 201901010101 "$install_plugins/usagebar-mac/releases/release-stale"
touch -t 202001010101 "$install_plugins/usagebar-mac/releases/release-retain-1"
touch -t 202101010101 "$install_plugins/usagebar-mac/releases/release-retain-2"
touch -t 202201010101 "$install_plugins/usagebar-mac/releases/release-retain-3"
printf 'n\n' | HOME="$install_home" SWIFTBAR_PLUGIN_DIR="$install_plugins" \
  PATH="$controlled_path" ./install.sh >"$install_tmp/retention.out"
assert_status "retenção de releases retorna sucesso" "$?" 0
assert_path_absent "release stale mais antiga foi removida" "$install_plugins/usagebar-mac/releases/release-stale"
assert_path_absent "release mais antiga foi removida" "$install_plugins/usagebar-mac/releases/release-retain-1"
assert_path_exists "penúltima release foi preservada" "$install_plugins/usagebar-mac/releases/release-retain-2"
assert_path_exists "última release foi preservada" "$install_plugins/usagebar-mac/releases/release-retain-3"

manifest_target_link="$(readlink "$install_plugins/usagebar-mac/current")"
manifest_target="$install_plugins/usagebar-mac/$manifest_target_link"
cp -R "$manifest_target" "$install_plugins/usagebar-mac/releases/manifest-old-current"
rm -f "$install_plugins/usagebar-mac/current"
ln -s "releases/manifest-old-current" "$install_plugins/usagebar-mac/current"
assert_manifest_rejected() {
  local description="$1"
  printf 'n\n' | HOME="$install_home" SWIFTBAR_PLUGIN_DIR="$install_plugins" \
    PATH="$controlled_path" ./install.sh >"$install_tmp/manifest-$description.out" 2>&1
  assert_status "$description rejeita manifesto" "$?" 1
  assert_equals "$description preserva current" "releases/manifest-old-current" \
    "$(readlink "$install_plugins/usagebar-mac/current")"
  assert_path_exists "$description preserva release alvo" "$manifest_target"
}
cp "$manifest_target/MANIFEST" "$install_tmp/manifest.backup"
while IFS= read -r manifest_mode manifest_path manifest_hash; do
  if [[ "$manifest_path" == usagebar-core.sh ]]; then
    printf '%s %s %064d\n' "$manifest_mode" "$manifest_path" 0
  else
    printf '%s %s %s\n' "$manifest_mode" "$manifest_path" "$manifest_hash"
  fi
done <"$install_tmp/manifest.backup" >"$manifest_target/MANIFEST"
assert_manifest_rejected "hash-corrompido"
mv "$install_tmp/manifest.backup" "$manifest_target/MANIFEST"
chmod 600 "$manifest_target/lib/config.sh"
assert_manifest_rejected "modo-corrompido"
chmod 644 "$manifest_target/lib/config.sh"
mv "$manifest_target/lib/config.sh" "$manifest_target/lib/config.sh.missing"
assert_manifest_rejected "arquivo-ausente"
mv "$manifest_target/lib/config.sh.missing" "$manifest_target/lib/config.sh"
printf '%s\n' extra >"$manifest_target/lib/extra.sh"
assert_manifest_rejected "arquivo-extra"
rm -f "$manifest_target/lib/extra.sh"
mv "$manifest_target/MANIFEST" "$manifest_target/MANIFEST.missing"
assert_manifest_rejected "manifesto-ausente"
mv "$manifest_target/MANIFEST.missing" "$manifest_target/MANIFEST"
rm -f "$install_plugins/usagebar-mac/current"
ln -s "$manifest_target_link" "$install_plugins/usagebar-mac/current"
rm -rf "$install_plugins/usagebar-mac/releases/manifest-old-current"

current_release_link="$(readlink "$install_plugins/usagebar-mac/current")"
current_release_name="${current_release_link##*/}"
cp -R "$install_plugins/usagebar-mac/releases/$current_release_name" \
  "$install_plugins/usagebar-mac/releases/release-old-current"
rm -f "$install_plugins/usagebar-mac/current"
ln -s "releases/release-old-current" "$install_plugins/usagebar-mac/current"
printf 'n\n' | INSTALL_MV_FAIL_AT=1 HOME="$install_home" SWIFTBAR_PLUGIN_DIR="$install_plugins" \
  PATH="$controlled_path" ./install.sh >"$install_tmp/existing-release-failure.out" 2>&1
existing_release_status=$?
assert_status "falha com release alvo existente retorna erro" "$existing_release_status" 1
assert_path_exists "release alvo preexistente não foi apagada" "$install_plugins/usagebar-mac/releases/$current_release_name"
assert_equals "current antigo preservado após falha existente" "releases/release-old-current" \
  "$(readlink "$install_plugins/usagebar-mac/current")"

runtime_snapshot() {
  local plugin_root="$1"
  (cd "$plugin_root" && {
    readlink usagebar-mac/current
    find -L usagebar-mac/current -type f -print | sort | while IFS= read -r runtime_file; do
      printf '%s ' "$(stat -f '%Lp' "$runtime_file")"
      shasum -a 256 "$runtime_file"
    done
    shasum -a 256 usagebar-claude.5m.sh usagebar-openai-codex.5m.sh
  })
}

runtime_before_mv_failures="$(runtime_snapshot "$install_plugins")"
for mv_failure in 1 2; do
  cp usagebar-core.sh "$install_tmp/core-before-mv-$mv_failure.sh"
  printf '\n' >>usagebar-core.sh
  printf 'n\n' | INSTALL_MV_FAIL_AT="$mv_failure" HOME="$install_home" \
    SWIFTBAR_PLUGIN_DIR="$install_plugins" PATH="$controlled_path" \
    ./install.sh >"$install_tmp/mv-failure-$mv_failure.out" 2>&1
  mv_status=$?
  assert_status "falha mv $mv_failure retorna erro" "$mv_status" 1
  assert_equals "runtime preservado após falha mv $mv_failure" "$runtime_before_mv_failures" \
    "$(runtime_snapshot "$install_plugins")"
  failed_claude_out="$(HOME="$install_home" USAGEBAR_CONFIG="$install_home/Library/Application Support/usagebar-mac/config.json" \
    CLAUDE_USAGE_FIXTURE="$repo_dir/tests/fixtures/claude-pango.json" "$install_plugins/usagebar-claude.5m.sh")"
  failed_openai_out="$(HOME="$install_home" USAGEBAR_CONFIG="$install_home/Library/Application Support/usagebar-mac/config.json" \
    OPENAI_CODEX_FIXTURE="$repo_dir/tests/fixtures/openai-codex-pango.json" "$install_plugins/usagebar-openai-codex.5m.sh")"
  assert_contains "Claude antigo funcional após falha mv $mv_failure" "🟡 7d 57%" "$failed_claude_out"
  assert_contains "OpenAI antigo funcional após falha mv $mv_failure" "🟢 5h 32%" "$failed_openai_out"
  mv "$install_tmp/core-before-mv-$mv_failure.sh" usagebar-core.sh
done
old_current_out="$(HOME="$install_home" USAGEBAR_CONFIG="$install_home/Library/Application Support/usagebar-mac/config.json" \
  CLAUDE_USAGE_FIXTURE="$repo_dir/tests/fixtures/claude-pango.json" "$install_plugins/usagebar-claude.5m.sh")"
assert_contains "current antigo continua funcional" "🟡 7d 57%" "$old_current_out"
invalid_home="$install_tmp/invalid-config-home"
invalid_config="$invalid_home/Library/Application Support/usagebar-mac/config.json"
mkdir -p "$(dirname "$invalid_config")"
printf '%s\n' '{"providers":{"unknown":{"enabled":true,"order":"secret"}}}' >"$invalid_config"
printf 'n\n' | HOME="$invalid_home" SWIFTBAR_PLUGIN_DIR="$install_tmp/invalid-config-plugins" \
  PATH="$controlled_path" ./install.sh >"$install_tmp/invalid-config.out"
assert_status "config inválida preservada retorna sucesso" "$?" 0
assert_equals "config inválida preservada sem confirmação" \
  '{"providers":{"unknown":{"enabled":true,"order":"secret"}}}' "$(<"$invalid_config")"

printf '%s\n' legacy >"$install_plugins/claude-usage.5m.sh"
printf 'n\nn\n' | HOME="$install_home" SWIFTBAR_PLUGIN_DIR="$install_plugins" \
  PATH="$controlled_path" ./install.sh >"$install_tmp/legacy-preserved.out"
assert_status "legado preservado retorna sucesso" "$?" 0
assert_path_exists "legado preservado após n" "$install_plugins/claude-usage.5m.sh"
rm -f "$install_plugins/claude-usage.5m.sh"

failure_bin="$install_tmp/failure-bin"
mkdir -p "$failure_bin"
printf '%s\n' '#!/usr/bin/env bash' \
  'count_file="$CP_COUNT_FILE"' \
  'count=0; [[ -f "$count_file" ]] && count="$(<"$count_file")"' \
  'count=$((count + 1)); printf "%s" "$count" >"$count_file"' \
  '[[ "$count" -eq 2 ]] && exit 77' \
  'exec /bin/cp "$@"' >"$failure_bin/cp"
chmod 755 "$failure_bin/cp"
printf 'n\n' | CP_COUNT_FILE="$install_tmp/cp.count" HOME="$install_home" \
  SWIFTBAR_PLUGIN_DIR="$install_plugins" PATH="$failure_bin:$controlled_path" \
  ./install.sh >"$install_tmp/failure.out" 2>&1
failure_status=$?
assert_status "falha no meio da cópia retorna erro" "$failure_status" 1
assert_status "geração anterior preservada após falha" "$(cmp -s usagebar-core.sh "$install_plugins/usagebar-mac/current/usagebar-core.sh"; echo $?)" 0
assert_equals "config preservada após falha" \
  '{"providers":{"claude":{"enabled":true,"order":1},"openai-codex":{"enabled":true,"order":2},"antigravity":{"enabled":false,"order":3}}}' \
  "$(<"$install_home/Library/Application Support/usagebar-mac/config.json")"

root_dir="$PWD"
spaced_workdir="$config_tmp_dir/work dir"
mkdir -p "$spaced_workdir"
spaced_out="$(cd "$spaced_workdir" && USAGEBAR_CONFIG="$root_dir/tests/fixtures/config-both.json" \
  CLAUDE_USAGE_FIXTURE="$root_dir/tests/fixtures/claude-pango.json" \
  bash "$root_dir/usagebar-claude.5m.sh")"
assert_contains "wrapper resolve diretório com espaços" "🟡 7d 57%" "$spaced_out"

hostile_arg=$'--provider\ninvalid'
invalid_out="$(bash ./usagebar-core.sh --provider claude "$hostile_arg" 2>/dev/null)"
assert_status "core rejeita argumentos hostis" "$?" 2
assert_equals "core hostil não imprime dados" "" "$invalid_out"
invalid_out="$(bash ./usagebar-claude.5m.sh "$hostile_arg" 2>/dev/null)"
assert_status "wrapper rejeita argumentos hostis" "$?" 2
assert_equals "wrapper hostil não imprime dados" "" "$invalid_out"

invalid_out="$(bash ./usagebar-core.sh --provider inválido 2>/dev/null)"
assert_status "core rejeita provider inválido" "$?" 2
assert_equals "core inválido não imprime dados" "" "$invalid_out"

echo
echo "Resultado: $pass ok, $fail fail"
[[ $fail -eq 0 ]]
