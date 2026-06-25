# AGENTS.md — contexto para agentes de IA

Contexto mínimo para um LLM contribuir com segurança neste repositório. Leia isto antes de editar.

## O que é

Camada de menu bar do macOS (SwiftBar) sobre o binário `ai-usagebar` (AkitaOnRails, Rust, MIT).
**Não há build, não há servidor, não há código de aplicação.** O motor faz o trabalho pesado
(lê o token OAuth do Keychain, fala com a API da Anthropic, calcula o uso por janela); este
repo só formata a saída dele para a menu bar.

## Mapa de arquivos

| Arquivo | Papel |
|---|---|
| `claude-usage.5m.sh` | O plugin SwiftBar — **toda a lógica vive aqui**. `5m` no nome = refresh de 5 min. |
| `install.sh` | Instalador idempotente (Rust + motor + jq + SwiftBar + copia o plugin). |
| `tests/run.sh` | Harness de testes de caixa-preta (sem rede). |
| `tests/fixtures/*.json` | Entradas de exemplo injetadas nos testes. |

## Contrato do motor (o ponto que mais derruba contribuição)

Invocação usada pelo plugin:

```
ai-usagebar --vendor anthropic --json \
  --format "{session_pct};{weekly_pct};{sonnet_pct};{session_reset};{weekly_reset};{sonnet_reset};{extra_spent};{extra_limit}"
```

Saída — JSON do Waybar, **uma linha**:

```json
{"text":"<span foreground='#e5c07b'>44;57;7;2h 08m;4h 28m;4h 28m;$2206.91;$3000.00</span>","tooltip":"<pango...>","class":"mid"}
```

Fatos não-óbvios (todos descobertos validando com dados reais — respeite-os):

1. **O campo `text` vem ENVELOPADO em markup Pango** (`<span foreground='...'>...</span>`).
   É obrigatório remover as tags antes de parsear (`sed 's/<[^>]*>//g'`). Esquecer disso faz o
   primeiro campo virar `<span ...>44` e o `session_pct` ser lido como 0.
2. Os 8 campos vêm separados por `;`. Percentuais são **inteiros puros** (`44`), `0` quando a
   janela não existe. Resets são **countdown relativo** (`2h 08m`), `—` quando ausente.
3. `extra_spent` / `extra_limit` **já vêm com o símbolo `$`** — não adicione outro.
4. `class` ∈ `low|mid|high|critical` (severidade do motor; hoje usamos a cor derivada do
   percentual, não esse campo).
5. O endpoint de uso da Anthropic é rate-limitado (429). O motor tem cache próprio; **não**
   faça o plugin chamar o motor em loop apertado.

## Como o plugin trata as variáveis (para testar sem rede)

- `CLAUDE_USAGE_FIXTURE=<arquivo.json>` → o plugin lê esse arquivo em vez de chamar o motor.
- `AI_USAGEBAR_BIN` / `AI_USAGEBAR_TUI_BIN` / `JQ_BIN` → caminhos dos binários (default: nomes no PATH).
  Apontar `AI_USAGEBAR_BIN` para um caminho inexistente simula "motor ausente" (estado `⚪ setup`).
- O plugin prepende `~/.cargo/bin:/opt/homebrew/bin:/usr/local/bin` ao `PATH` porque o SwiftBar
  roda com o PATH mínimo do launchd e não acharia o motor (instalado pelo cargo). Não remova isso.

## Estados (não quebre)

- Normal: `🟢/🟡/🔴 <janela> <pct>%` na barra + dropdown com todas as janelas, extra-usage e ações.
- `⚪ –` — sem dados (text vazio após limpar markup; ex.: sem token no Keychain).
- `⚪ setup` — falta `ai-usagebar` ou `jq`.

## Regras para mudanças

1. **TDD obrigatório:** fixture + assert em `tests/run.sh` ANTES da implementação. Veja falhar, então corrija.
2. `bash tests/run.sh` deve terminar com `0 fail` e `shellcheck claude-usage.5m.sh install.sh tests/run.sh` deve sair limpo.
3. Sem dependências novas (só `bash`/`jq`/`sed`/coreutils). Funções curtas; constantes no topo.
4. Mudanças no **cálculo/obtenção** do uso não vão aqui — vão no repo do motor (`ai-usagebar`).
5. Commit: `<tipo>: <descrição>` (`feat`/`fix`/`test`/`docs`/`chore`/`style`).

## Comandos rápidos

```bash
bash tests/run.sh                                                   # testes (offline)
shellcheck claude-usage.5m.sh install.sh tests/run.sh              # lint
PATH="$HOME/.cargo/bin:$PATH" bash claude-usage.5m.sh              # rodada real
```
