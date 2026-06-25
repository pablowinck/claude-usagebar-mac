# Claude UsageBar para macOS — Design

- **Data:** 2026-06-25
- **Status:** aprovado (design) · pendente revisão do spec
- **Autor:** Pablo Winter
- **Projeto:** `~/projects/claude-usagebar-mac/` (repo próprio, ferramenta pessoal — não pertence ao codebase Movvia)

## Objetivo

Um indicador persistente na menu bar do macOS mostrando quanto do plano Claude já foi
consumido nas janelas de rate-limit (sessão 5h, semanal 7d, Sonnet 7d), atualizando sozinho.
É a tradução para Mac do `ai-usagebar` (Waybar/Linux) do AkitaOnRails, reusando o binário
dele como motor em vez de reimplementar o cálculo.

## Decisões do brainstorming (já batidas)

1. **Formato:** menu bar sempre visível, via **SwiftBar**.
2. **Engine de dados:** reusar o binário `ai-usagebar` do Akita (Rust, MIT), instalado via cargo.
   Ele já lê o token OAuth do Keychain, faz refresh, bate no endpoint privado da Anthropic
   (`/api/oauth/usage`) e tem cache anti-429 embutido.
3. **Display:** só a **janela mais crítica** na barra (com cor de severidade); o detalhe
   completo (todas as janelas, resets, extra-usage) aparece no dropdown ao clicar.

## Contrato do engine (confirmado nos fontes do repo)

Invocação canônica que o plugin usa:

```
ai-usagebar --vendor anthropic --json \
  --format "{session_pct};{weekly_pct};{sonnet_pct};{session_reset};{weekly_reset};{sonnet_reset};{extra_spent};{extra_limit}"
```

Saída (JSON do Waybar, uma linha):

```json
{"text":"62;18;0;1h 30m;3d 4h;—;0.00;0.00","tooltip":"<pango...>","class":"mid"}
```

Fatos que o design assume (verificados em `src/widget/cli.rs`, `src/widget/render.rs`,
`src/waybar.rs`, `src/anthropic/types.rs`):

- O `--format` é controlado por **flag de CLI** (não por `config.toml` — essa chave não existe).
- Os placeholders `{session_pct}`, `{weekly_pct}`, `{sonnet_pct}` (e `{extra_pct}`) estão
  **todos disponíveis simultaneamente** no mesmo format string — não é scroll-to-cycle.
- Percentuais saem como **inteiro puro sem símbolo** (`"62"`, não `"62%"`); janela ausente → `"0"`.
- Resets saem como **countdown relativo** (`"1h 30m"`); ausente → `"—"`. Não há placeholder de
  timestamp absoluto.
- `{extra_spent}`/`{extra_limit}` saem em dólar.
- `class` ∈ `low|mid|high|critical` (severidade agregada já calculada pelo engine).
- O delimitador `;` é seguro: os countdowns contêm espaço, então **não** se usa espaço como separador.
- Instalável via `cargo install --git https://github.com/akitaonrails/ai-usagebar` — instala os
  dois binários (`ai-usagebar` para o plugin e `ai-usagebar-tui` para a ação "Abrir TUI completa").
  Edition 2024, Rust ≥ 1.88; sem features default a configurar.

## Arquitetura — 3 componentes

### 1. Engine: `ai-usagebar` (dependência externa)

Instalado em `~/.cargo/bin/`. Único ponto que toca a rede e as credenciais. O plugin o trata
como caixa-preta com o contrato acima. O binário irmão `ai-usagebar-tui` é usado pela ação
"Abrir TUI completa" do dropdown.

### 2. Plugin SwiftBar: `claude-usage.5m.sh`

Script bash. Refresh a cada 5 min (codificado no nome do arquivo, padrão SwiftBar). O engine
tem cache próprio, então o intervalo de 5 min não martela o endpoint 429.

Fluxo:

1. Executa o engine com o `--format` canônico; captura stdout e exit code.
2. `jq -r '.text'` isola o campo `text` (o `tooltip` é Pango e é descartado).
3. Split por `;` → 8 campos: `session_pct weekly_pct sonnet_pct session_reset weekly_reset sonnet_reset extra_spent extra_limit`.
4. Janela crítica = `max(session_pct, weekly_pct, sonnet_pct)`; mapeia o índice vencedor → label
   (`5h` / `7d` / `Sonnet`).
5. Cor por threshold da maior %: 🟢 `<50` · 🟡 `50–79` · 🔴 `≥80` (thresholds em constantes no topo do script).
6. Linha da barra: `<emoji> <label> <pct>%` (ex.: `🟢 5h 62%`).
7. `---` e dropdown:
   - `Sessão (5h)   62%   reset 1h 30m`
   - `Semana (7d)   18%   reset 3d 4h`
   - `Sonnet (7d)   12%   reset —` (omitida se ausente)
   - `Extra usage   $0.00 / $0.00` (informativo)
   - `---`
   - `Abrir TUI completa | bash=ai-usagebar-tui terminal=true`
   - `Refresh agora | refresh=true`

**Testabilidade:** a variável de ambiente `CLAUDE_USAGE_FIXTURE=<arquivo.json>` faz o plugin ler
o JSON desse arquivo em vez de chamar o engine. Permite testar parse/seleção-crítica/severidade/
formatação sem rede e sem depender do uso real (F.I.R.S.T.).

### 3. `install.sh` (idempotente)

- Garante Rust (`rustup`); se ausente, instala via rustup ou orienta.
- `cargo install --git https://github.com/akitaonrails/ai-usagebar` (instala `ai-usagebar` + `-tui`).
- Garante SwiftBar (`brew install --cask swiftbar`) e `jq` (`brew install jq`).
- Descobre a Plugin Folder do SwiftBar (default `~/Library/Application Support/SwiftBar/Plugins`)
  e linka/copia `claude-usage.5m.sh` com `chmod +x`.
- Re-rodar não duplica nada.

## Data flow

```
SwiftBar (timer 5 min)
  └─ executa claude-usage.5m.sh
       └─ ai-usagebar --vendor anthropic --json --format "..."   (Keychain + endpoint, com cache)
            └─ {"text":"62;18;0;1h 30m;...","class":"mid"}
       └─ jq .text → split ";" → escolhe maior % → emoji+label
  └─ renderiza barra (🟢 5h 62%) + dropdown
```

## Error handling (estados degradados — a barra nunca quebra)

| Situação | Comportamento |
|---|---|
| Engine exit ≠ 0 ou `text` vazio | Barra `⚪ –`; dropdown: "Claude Code logado? rode `claude` e faça login". |
| Janela ausente (`pct=0`, `reset=—`) | Não concorre a crítica; linha do dropdown mostra `—`. |
| `ai-usagebar` ou `jq` não instalado | Barra `⚪ setup`; dropdown: "rode install.sh". |
| 429 / endpoint fora | Engine serve do cache; se cache vazio, cai no caso "exit ≠ 0". |

## Decisões declaradas

- **Extra-usage ($) é só informativo** no dropdown — não entra na escolha da "janela mais crítica"
  (é pay-as-you-go, não limite do plano).
- **Cor derivada da maior %** (não do `class` do engine), para bater exatamente com os thresholds
  combinados (🟢/🟡/🔴). O `class` fica como sinal secundário/futuro.
- **Resets como countdown relativo** — única forma exposta pelo engine.
- **Sem ADR** — projeto pessoal, trivial de reverter; a regra de ADR da Movvia não se aplica.

## Fora de escopo (YAGNI)

- Outros vendors (OpenAI/GLM/OpenRouter/DeepSeek) — só Anthropic. (O engine suporta, mas o
  plugin foca no plano Claude.)
- Histórico / gráficos — a TUI do Akita já cobre o detalhe sob demanda.
- Notificações nativas ao cruzar threshold — candidato a v2.

## Testing

- **Parser:** fixtures JSON cobrindo caso normal, janela Sonnet ausente, sem token (text vazio),
  e extremos (`100`/`0`). Verifica seleção da janela crítica, cor e a linha final.
- **Lint:** `shellcheck` no `claude-usage.5m.sh` e no `install.sh`.
