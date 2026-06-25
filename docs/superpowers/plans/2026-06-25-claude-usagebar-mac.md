# Claude UsageBar para macOS — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Um plugin SwiftBar que mostra na menu bar do macOS a janela mais crítica do plano Claude (sessão 5h / semana 7d / Sonnet), reusando o binário `ai-usagebar` do Akita como motor.

**Architecture:** Um único script bash (`claude-usage.5m.sh`) chama `ai-usagebar --vendor anthropic --json --format "<custom>"`, lê o campo `.text` (percentuais inteiros + resets separados por `;`), escolhe a maior %, e renderiza barra + dropdown no formato SwiftBar. Um `install.sh` idempotente instala o motor (cargo), as deps (jq, SwiftBar) e o plugin. Tudo testável offline injetando JSON via `CLAUDE_USAGE_FIXTURE` e binários via `AI_USAGEBAR_BIN`/`JQ_BIN`.

**Tech Stack:** Bash, `jq`, SwiftBar (menu bar host), `ai-usagebar` (Rust, dep externa via `cargo install --git`).

---

## Contrato do motor (referência para todas as tasks)

Invocação:
```
ai-usagebar --vendor anthropic --json --format "{session_pct};{weekly_pct};{sonnet_pct};{session_reset};{weekly_reset};{sonnet_reset};{extra_spent};{extra_limit}"
```
Saída (uma linha JSON do Waybar):
```json
{"text":"62;18;0;1h 30m;3d 4h;—;0.00;0.00","tooltip":"<pango>","class":"mid"}
```
- Campos do `text` em ordem, separados por `;`: `session_pct weekly_pct sonnet_pct session_reset weekly_reset sonnet_reset extra_spent extra_limit`.
- Percentuais: inteiros puros (`"62"`), `"0"` se a janela não existe.
- Resets: countdown relativo (`"1h 30m"`), `"—"` se ausente.
- Extra: dólares.

## File Structure

- Create: `claude-usage.5m.sh` — o plugin SwiftBar (host + render). Responsabilidade única: transformar o JSON do motor em saída SwiftBar.
- Create: `install.sh` — instalador idempotente (motor + deps + linka plugin).
- Create: `tests/run.sh` — harness de testes de caixa-preta.
- Create: `tests/fixtures/*.json` — entradas determinísticas (normal, weekly-green, critical, nodata).
- Create: `README.md` — uso, pré-requisitos, troubleshooting.

---

### Task 1: Test harness + caso normal (RED)

**Files:**
- Create: `tests/run.sh`
- Create: `tests/fixtures/normal.json`

- [ ] **Step 1: Criar o fixture do caso normal**

Create `tests/fixtures/normal.json`:
```json
{"text":"62;18;0;1h 30m;3d 4h;—;0.00;0.00","class":"mid"}
```

- [ ] **Step 2: Escrever o harness com os asserts do caso normal**

Create `tests/run.sh`:
```bash
#!/usr/bin/env bash
# Harness de caixa-preta: roda o plugin com fixtures e checa substrings na saída.
set -uo pipefail
cd "$(dirname "$0")/.."
PLUGIN="./claude-usage.5m.sh"

pass=0
fail=0

assert_contains() { # $1 desc, $2 substring esperada, $3 saída
  if grep -qF -- "$2" <<<"$3"; then
    echo "  ok: $1"
    pass=$((pass + 1))
  else
    echo "  FAIL: $1"
    echo "    esperado conter: [$2]"
    echo "    saída:"; sed 's/^/      /' <<<"$3"
    fail=$((fail + 1))
  fi
}

assert_absent() { # $1 desc, $2 substring proibida, $3 saída
  if grep -qF -- "$2" <<<"$3"; then
    echo "  FAIL: $1"
    echo "    não deveria conter: [$2]"
    echo "    saída:"; sed 's/^/      /' <<<"$3"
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
assert_contains "dropdown reset sessao" "1h 30m" "$out"
assert_contains "acao TUI"     "Abrir TUI completa" "$out"
assert_contains "acao refresh" "Refresh agora"      "$out"

echo
echo "Resultado: $pass ok, $fail fail"
[[ $fail -eq 0 ]]
```

- [ ] **Step 3: Rodar o harness e confirmar que falha**

Run: `bash tests/run.sh`
Expected: FAIL — o plugin `./claude-usage.5m.sh` ainda não existe (bash: No such file / asserts em vermelho, exit ≠ 0).

- [ ] **Step 4: Commit**

```bash
cd ~/projects/claude-usagebar-mac
git add tests/run.sh tests/fixtures/normal.json
git commit -m "test: harness e caso normal da usagebar (RED)"
```

---

### Task 2: Plugin — núcleo até passar o caso normal (GREEN)

**Files:**
- Create: `claude-usage.5m.sh`
- Test: `tests/run.sh`

- [ ] **Step 1: Escrever o plugin (v1: fetch + parse + janela crítica + dropdown completo)**

Create `claude-usage.5m.sh`:
```bash
#!/usr/bin/env bash
# <xbar.title>Claude UsageBar</xbar.title>
# <xbar.desc>Consumo do plano Claude na menu bar via ai-usagebar</xbar.desc>
# <xbar.author>Pablo Winter</xbar.author>
# <swiftbar.hideRunInTerminal>true</swiftbar.hideRunInTerminal>
# <swiftbar.hideAbout>true</swiftbar.hideAbout>
set -uo pipefail

YELLOW_AT=50
RED_AT=80
: "${AI_USAGEBAR_BIN:=ai-usagebar}"
: "${AI_USAGEBAR_TUI_BIN:=ai-usagebar-tui}"
: "${JQ_BIN:=jq}"
FORMAT='{session_pct};{weekly_pct};{sonnet_pct};{session_reset};{weekly_reset};{sonnet_reset};{extra_spent};{extra_limit}'

# --- fetch (fixture nos testes, motor real em produção) ---
if [[ -n "${CLAUDE_USAGE_FIXTURE:-}" ]]; then
  json="$(cat "$CLAUDE_USAGE_FIXTURE" 2>/dev/null || true)"
else
  json="$("$AI_USAGEBAR_BIN" --vendor anthropic --json --format "$FORMAT" 2>/dev/null || true)"
fi

text="$(printf '%s' "$json" | "$JQ_BIN" -r '.text // empty' 2>/dev/null || true)"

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
echo "Sonnet (7d)   ${so_pct}%   reset ${so_res:-—}"
echo "Extra usage   \$${e_spent:-0.00} / \$${e_limit:-0.00}"
echo "---"
echo "Abrir TUI completa | bash=${tui} terminal=true"
echo "Refresh agora | refresh=true"
```

- [ ] **Step 2: Tornar executável**

Run: `chmod +x claude-usage.5m.sh`

- [ ] **Step 3: Rodar o harness e confirmar que passa**

Run: `bash tests/run.sh`
Expected: PASS — `Resultado: 6 ok, 0 fail`, exit 0.

- [ ] **Step 4: Commit**

```bash
git add claude-usage.5m.sh
git commit -m "feat: plugin SwiftBar da usagebar (caso normal verde)"
```

---

### Task 3: Cobertura da seleção/cor entre janelas (weekly vence + extremo vermelho)

Estes casos exercitam a escolha da janela crítica e os três níveis de cor. Servem de guarda de regressão sobre a lógica já implementada na Task 2.

**Files:**
- Create: `tests/fixtures/weekly_green.json`
- Create: `tests/fixtures/critical.json`
- Modify: `tests/run.sh`

- [ ] **Step 1: Criar fixture weekly vence (verde)**

Create `tests/fixtures/weekly_green.json`:
```json
{"text":"30;45;12;2h;1d 5h;6h;0.00;0.00","class":"low"}
```

- [ ] **Step 2: Criar fixture extremo (vermelho, session 100)**

Create `tests/fixtures/critical.json`:
```json
{"text":"100;88;0;5m;2d;—;1.50;5.00","class":"critical"}
```

- [ ] **Step 3: Adicionar os asserts ao harness**

In `tests/run.sh`, insert before the final `echo` / `echo "Resultado..."` block:
```bash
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
```

- [ ] **Step 4: Rodar o harness**

Run: `bash tests/run.sh`
Expected: PASS — `Resultado: 10 ok, 0 fail`.

- [ ] **Step 5: Commit**

```bash
git add tests/run.sh tests/fixtures/weekly_green.json tests/fixtures/critical.json
git commit -m "test: cobertura de selecao de janela e niveis de cor"
```

---

### Task 4: Omitir linha Sonnet quando a janela não existe (RED → GREEN)

**Files:**
- Modify: `tests/run.sh`
- Modify: `claude-usage.5m.sh`

- [ ] **Step 1: Adicionar assert de ausência no caso normal**

In `tests/run.sh`, dentro do bloco `== caso normal ==` (logo após o assert "dropdown semana"), adicionar:
```bash
assert_absent "sem linha Sonnet quando ausente" "Sonnet (7d)" "$out"
```

- [ ] **Step 2: Rodar e confirmar que falha**

Run: `bash tests/run.sh`
Expected: FAIL — o plugin v1 imprime `Sonnet (7d)   0%   reset —` mesmo ausente; o `assert_absent` acusa.

- [ ] **Step 3: Implementar a omissão**

In `claude-usage.5m.sh`, substituir a linha:
```bash
echo "Sonnet (7d)   ${so_pct}%   reset ${so_res:-—}"
```
por:
```bash
if (( so_pct > 0 )) || [[ "${so_res:-—}" != "—" ]]; then
  echo "Sonnet (7d)   ${so_pct}%   reset ${so_res:-—}"
fi
```

- [ ] **Step 4: Rodar o harness**

Run: `bash tests/run.sh`
Expected: PASS — caso normal sem linha Sonnet; caso weekly_green ainda mostra Sonnet (12 > 0). `Resultado: 11 ok, 0 fail`.

- [ ] **Step 5: Commit**

```bash
git add claude-usage.5m.sh tests/run.sh
git commit -m "feat: omitir linha Sonnet quando a janela nao existe"
```

---

### Task 5: Estado "sem dados" quando o motor não retorna texto (RED → GREEN)

**Files:**
- Create: `tests/fixtures/nodata.json`
- Modify: `tests/run.sh`
- Modify: `claude-usage.5m.sh`

- [ ] **Step 1: Criar fixture sem texto**

Create `tests/fixtures/nodata.json`:
```json
{"text":"","class":"low"}
```

- [ ] **Step 2: Adicionar o caso ao harness**

In `tests/run.sh`, antes do bloco final `Resultado`:
```bash
echo
echo "== caso sem dados (text vazio) =="
out="$(CLAUDE_USAGE_FIXTURE=tests/fixtures/nodata.json bash "$PLUGIN")"
assert_contains "barra estado neutro" "⚪ –" "$(bar_line "$out")"
assert_contains "dica de login" "Faça login no Claude Code" "$out"
```

- [ ] **Step 3: Rodar e confirmar que falha**

Run: `bash tests/run.sh`
Expected: FAIL — sem o guard, `text` vazio vira `s_pct=0` e a barra imprime `🟢 5h 0%`, não `⚪ –`.

- [ ] **Step 4: Implementar o guard de "sem dados"**

In `claude-usage.5m.sh`, logo após a linha que define `text="..."` (e antes do `IFS=';' read ...`), inserir:
```bash
if [[ -z "$text" ]]; then
  echo "⚪ –"
  echo "---"
  echo "Sem dados de uso"
  echo "Faça login no Claude Code (rode: claude) e tente de novo"
  echo "---"
  echo "Refresh agora | refresh=true"
  exit 0
fi
```

- [ ] **Step 5: Rodar o harness**

Run: `bash tests/run.sh`
Expected: PASS — `Resultado: 13 ok, 0 fail`.

- [ ] **Step 6: Commit**

```bash
git add claude-usage.5m.sh tests/run.sh tests/fixtures/nodata.json
git commit -m "feat: estado neutro quando o motor nao retorna uso"
```

---

### Task 6: Estado "setup" quando deps faltam (RED → GREEN)

**Files:**
- Modify: `tests/run.sh`
- Modify: `claude-usage.5m.sh`

- [ ] **Step 1: Adicionar o caso ao harness (motor inexistente, sem fixture)**

In `tests/run.sh`, antes do bloco final `Resultado`:
```bash
echo
echo "== caso deps ausentes (motor inexistente) =="
out="$(AI_USAGEBAR_BIN=/nonexistent/ai-usagebar bash "$PLUGIN")"
assert_contains "barra estado setup" "⚪ setup" "$(bar_line "$out")"
assert_contains "dica de install" "install.sh" "$out"
```

- [ ] **Step 2: Rodar e confirmar que falha**

Run: `bash tests/run.sh`
Expected: FAIL — sem o guard, com `AI_USAGEBAR_BIN` inválido o motor não roda, `text` fica vazio e cai no estado "⚪ –" (não "⚪ setup").

- [ ] **Step 3: Implementar o guard de deps**

In `claude-usage.5m.sh`, logo após a linha `FORMAT='...'` (e antes do bloco de fetch), inserir:
```bash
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
```

- [ ] **Step 4: Rodar o harness**

Run: `bash tests/run.sh`
Expected: PASS — `Resultado: 15 ok, 0 fail`.

- [ ] **Step 5: Commit**

```bash
git add claude-usage.5m.sh tests/run.sh
git commit -m "feat: estado setup quando ai-usagebar ou jq faltam"
```

---

### Task 7: Lint (shellcheck) de todos os scripts

**Files:**
- Modify: nenhum (apenas correções se o shellcheck apontar)

- [ ] **Step 1: Garantir o shellcheck**

Run: `command -v shellcheck >/dev/null 2>&1 || brew install shellcheck`
Expected: shellcheck disponível.

- [ ] **Step 2: Rodar o shellcheck nos scripts**

Run: `shellcheck claude-usage.5m.sh tests/run.sh`
Expected: sem erros. Avisos aceitáveis e esperados: SC2034 não deve ocorrer (todas as vars são usadas). Se aparecer algum warning de quoting, corrigir inline mantendo o comportamento (a saída do harness deve continuar `15 ok, 0 fail`).

- [ ] **Step 3: Re-rodar o harness após eventuais correções**

Run: `bash tests/run.sh`
Expected: PASS — `Resultado: 15 ok, 0 fail`.

- [ ] **Step 4: Commit (se houve correção)**

```bash
git add -A
git commit -m "style: ajustes do shellcheck nos scripts" || echo "nada a commitar"
```

---

### Task 8: `install.sh` + README

**Files:**
- Create: `install.sh`
- Create: `README.md`

- [ ] **Step 1: Escrever o instalador idempotente**

Create `install.sh`:
```bash
#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
PLUGIN_SRC="$PROJECT_DIR/claude-usage.5m.sh"

echo "==> Rust / cargo"
if ! command -v cargo >/dev/null 2>&1; then
  echo "    cargo não encontrado; instalando via rustup..."
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
  # shellcheck disable=SC1091
  source "$HOME/.cargo/env"
fi

echo "==> ai-usagebar (motor)"
cargo install --git https://github.com/akitaonrails/ai-usagebar

echo "==> Homebrew"
command -v brew >/dev/null 2>&1 || { echo "Homebrew necessário: https://brew.sh"; exit 1; }

echo "==> jq e SwiftBar"
command -v jq >/dev/null 2>&1 || brew install jq
brew list --cask swiftbar >/dev/null 2>&1 || brew install --cask swiftbar

echo "==> Linkando o plugin no SwiftBar"
PLUGIN_DIR="${SWIFTBAR_PLUGIN_DIR:-$HOME/Library/Application Support/SwiftBar/Plugins}"
mkdir -p "$PLUGIN_DIR"
cp "$PLUGIN_SRC" "$PLUGIN_DIR/claude-usage.5m.sh"
chmod +x "$PLUGIN_DIR/claude-usage.5m.sh"

echo
echo "Pronto."
echo "  Plugin instalado em: $PLUGIN_DIR/claude-usage.5m.sh"
echo "  Abra o SwiftBar e aponte a Plugin Folder para: $PLUGIN_DIR"
echo "  Primeiro uso: faça login no Claude Code antes (rode: claude)."
echo "  Após editar o plugin no projeto, rode este install.sh de novo para atualizar a cópia."
```

- [ ] **Step 2: Tornar executável e validar com shellcheck**

Run: `chmod +x install.sh && shellcheck install.sh`
Expected: sem erros (o `source` traz a disable SC1091 inline).

- [ ] **Step 3: Escrever o README**

Create `README.md`:
```markdown
# Claude UsageBar (macOS)

Indicador na menu bar do macOS com o consumo do plano Claude — janela mais crítica
(sessão 5h / semana 7d / Sonnet) com cor de severidade. Detalhe completo no dropdown.

Reusa o binário [`ai-usagebar`](https://github.com/akitaonrails/ai-usagebar) (AkitaOnRails, MIT)
como motor: ele lê o token OAuth do Keychain, faz refresh e consulta o endpoint de uso da
Anthropic, com cache anti-429 embutido. Este projeto é só a camada de menu bar por cima.

## Instalação

    ./install.sh

Instala Rust (se faltar), o motor via `cargo install --git`, `jq` e o SwiftBar (Homebrew),
e copia o plugin para a Plugin Folder do SwiftBar. Requer login prévio no Claude Code
(rode `claude` uma vez) para haver token no Keychain.

## Barra

`🟢 5h 23%` — emoji por severidade (🟢 <50% · 🟡 50–79% · 🔴 ≥80%), label da janela mais
quente e o percentual. Clique para ver todas as janelas, resets e extra-usage, além de
"Abrir TUI completa" e "Refresh agora".

## Estados

- `⚪ –` — sem dados (faça login no Claude Code).
- `⚪ setup` — falta `ai-usagebar` ou `jq` (rode `./install.sh`).

## Testes

    bash tests/run.sh

Casos de caixa-preta via `CLAUDE_USAGE_FIXTURE` (sem rede): normal, weekly-vence,
extremo, sem-dados, deps-ausentes.

## Desenvolvimento

Depois de editar `claude-usage.5m.sh`, rode `./install.sh` de novo para atualizar a cópia
na Plugin Folder, ou edite direto lá. Ajuste os thresholds de cor (`YELLOW_AT`/`RED_AT`)
no topo do script.
```

- [ ] **Step 4: Commit**

```bash
git add install.sh README.md
git commit -m "feat: instalador idempotente e README"
```

---

## Self-Review (cobertura vs spec)

- Invocação/contrato do motor → Task 2 (e referência no topo). ✅
- Display "janela mais crítica" + cor 🟢/🟡/🔴 → Task 2 + Task 3. ✅
- Dropdown (janelas, resets, extra-usage, ações TUI/refresh) → Task 2. ✅
- Omissão de janela ausente → Task 4. ✅
- Extra-usage só informativo → Task 2 (linha no dropdown, fora da seleção crítica). ✅
- Error handling: sem dados → Task 5; deps ausentes/setup → Task 6; 429 (cache vazio) cai em "sem dados" → Task 5. ✅
- Refresh 5 min via nome do arquivo → nome `claude-usage.5m.sh` (Task 2) + cópia no install (Task 8). ✅
- Testing: fixtures determinísticos + shellcheck → Tasks 1–7. ✅
- install.sh idempotente (Rust, cargo, jq, SwiftBar, plugin) → Task 8. ✅

Sem placeholders; nomes de variável (`s_pct`/`w_pct`/`so_pct`, `crit_label`/`crit_pct`, `emit_setup`)
consistentes entre tasks.
