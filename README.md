# Claude UsageBar (macOS)

Indicador na menu bar do macOS com o consumo do plano Claude — janela mais crítica
(sessão 5h / semana 7d / Sonnet) com cor de severidade. Detalhe completo no dropdown.

![Claude UsageBar na menu bar do macOS, mostrando a janela mais crítica e o dropdown com todas as janelas](docs/screenshot.png)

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

## Contribuindo

PRs são bem-vindos. Veja [`CONTRIBUTING.md`](CONTRIBUTING.md) para o fluxo (TDD + shellcheck) e
[`AGENTS.md`](AGENTS.md) para o contexto técnico mínimo que um agente de IA precisa antes de editar.

## Créditos e licença

Este projeto é só a camada de menu bar (SwiftBar) sobre o
[`ai-usagebar`](https://github.com/akitaonrails/ai-usagebar) de
[AkitaOnRails](https://github.com/akitaonrails) — é ele que faz o trabalho pesado: lê o token
OAuth do Keychain, fala com a API de uso da Anthropic e calcula a utilização por janela.
Todo o crédito do motor é dele. O `ai-usagebar` é MIT.

Este repositório (plugin + instalador) é distribuído sob a licença MIT — veja [`LICENSE`](LICENSE).
