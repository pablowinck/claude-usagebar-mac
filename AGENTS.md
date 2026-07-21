# AGENTS.md — contexto para agentes de IA

`usagebar-mac` é uma integração Bash/SwiftBar sem build nem servidor. O motor
`ai-usagebar` lê OAuth local, consulta o provider e calcula o uso; este repositório não lê
tokens, cookies, perfis de navegador nem faz scraping.

## Mapa atual

| Arquivo | Papel |
|---|---|
| `usagebar-core.sh` | Core compartilhado, seleção `--provider` e runtime ativo. |
| `usagebar-claude.5m.sh` | Fonte da wrapper versionada de Claude. |
| `usagebar-openai-codex.5m.sh` | Fonte da wrapper versionada de OpenAI/Codex. |
| `lib/providers/common.sh` | Primitivas de parsing compartilhadas. |
| `lib/providers/claude.sh` | Adapter Claude e oito campos com Pango. |
| `lib/providers/openai-codex.sh` | Adapter OpenAI experimental e cinco campos. |
| `lib/aggregate.sh` | Contrato normalizado e isolamento de falhas. |
| `lib/render.sh` | Cabeçalho/menu de um provider, emoji de severidade e detalhes. |
| `install.sh` | Releases, manifests, `current`, promoção e retenção. |
| `tests/run.sh` | Harness offline, fixtures, fakes e asserts. |

O runtime documentado inclui `usagebar-core.sh`, `usagebar-claude.5m.sh`,
`usagebar-openai-codex.5m.sh`, `lib/providers/common.sh`, `lib/aggregate.sh`,
`lib/render.sh` e `install.sh`.

Os `usagebar-*.5m.sh` do repositório são fontes de wrappers versionadas; launchers estáveis
são gerados pelo instalador no plugin root.

O plugin root mantém launchers mínimos; releases ficam em `usagebar-mac/releases/<id>` e o
symlink `current` aponta para a release ativa. Os launchers chamam wrappers versionadas sob
`usagebar-mac/current`; o instalador troca somente `current` por rename atômico e fixa
`ai-usagebar` sem alterar os launchers; SHA pinado só é usado quando o motor está ausente.

## Contratos, parsing e segurança

Claude chama `ai-usagebar --vendor anthropic --json` e recebe oito campos em `.text`.
O texto vem envolvido em markup Pango; remova as tags antes de separar por `;`. Não use
`tooltip` para parsing. OpenAI/Codex usa `ai-usagebar --vendor openai`, OAuth local do
Codex e cinco campos; `tooltip`, `class` e stderr não são confiáveis. Exit 0 com texto
vazio, `⚠` ou `Loading` ainda é erro.
OpenAI/Codex usa exatamente `oai_session_pct`, `oai_weekly_pct`, `oai_session_reset`,
`oai_weekly_reset` e `oai_credit_balance`.
Extras Claude podem estar ausentes e viram `null` ou são omitidos no menu. OpenAI/Codex
converte `n/a` em `null`; moeda formatada é preservada e número não-negativo bruto, como
`0`, permanece `0` sem inventar símbolo.
OpenAI/Codex aceita `null` para `n/a`, string monetária válida ou número decimal não-negativo
limitado a 15 dígitos inteiros e 4 casas; `0` permanece `0` sem símbolo inventado.

O SwiftBar roda com PATH mínimo. Preserve o PATH que inclui:

`$HOME/.cargo/bin:/opt/homebrew/bin:/usr/local/bin`

PNG local é asset transparente e monocromático; não é enviado como `templateImage` nem usado
como logo no cabeçalho. Nunca
registre tokens, cookies, URLs privadas, telemetria ou credenciais.

Se o motor estiver ausente, o instalador o instala na revisão SHA pinada; se já estiver
instalado, reutiliza-o sem verificar a versão.

## Regras e comandos

Use TDD: fixture + assert antes da implementação, veja RED, depois GREEN. `s/s/n` é apenas
um exemplo de respostas independentes para Claude, OpenAI/Codex e Antigravity; não é uma
sequência fixa. `order` é determinística 1/2/3. Wrappers desabilitadas imprimem saída vazia.
Não altere o cálculo no plugin.

Escolher Antigravity persiste `enabled: false` e gera aviso sem criar consulta ou item SwiftBar.

Provider identifica o adaptador solicitado; filename define a posição. O cabeçalho mostra emoji
colorido, janela crítica e percentual usado, sem logo ou `templateImage`; por exemplo `🟢 7d 39%`,
`🟡 5h 63%` e `🔴 5h 85%`. Plugin root é a pasta
do SwiftBar, launcher estável é o script mínimo instalado ali e wrapper versionada é o script
dentro da release ativa. Manifest registra hashes/permissões; promover por rename atômico
troca `current`. Thresholds: verde <50%; amarelo 50–79%; vermelho >=80%.

```bash
bash tests/run.sh
shellcheck usagebar-core.sh usagebar-claude.5m.sh usagebar-openai-codex.5m.sh install.sh \
  lib/config.sh lib/aggregate.sh lib/render.sh lib/providers/common.sh \
  lib/providers/claude.sh lib/providers/openai-codex.sh tests/run.sh \
  tests/fakes/ai-usagebar-openai-ok tests/fakes/ai-usagebar-openai-warning \
  tests/fakes/ai-usagebar-openai-missing tests/fakes/ai-usagebar-counting
PATH="$HOME/.cargo/bin:$PATH" bash usagebar-claude.5m.sh
```

Instalações devem manter configuração `0600`, executáveis `0755`, demais arquivos `0644`,
manifest determinístico e rollback funcional quando uma promoção falhar.
