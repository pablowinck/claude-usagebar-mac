# Contribuindo

`usagebar-mac` é uma camada Bash/SwiftBar sobre `ai-usagebar`. O cálculo e a autenticação
pertencem ao motor; este repositório integra, normaliza e renderiza dois providers
independentes.

## Arquitetura

- `usagebar-core.sh` recebe `--provider` e coordena uma única seleção.
- `usagebar-claude.5m.sh` e `usagebar-openai-codex.5m.sh` são fontes de wrappers versionadas;
  o instalador gera launchers estáveis no plugin root.
- `lib/providers/common.sh` contém primitivas compartilhadas de parsing.
- `lib/providers/claude.sh` e `lib/providers/openai-codex.sh` são adaptadores específicos.
- `lib/aggregate.sh` valida o contrato e isola falhas; `lib/render.sh` renderiza uma barra.
- `install.sh` cria releases imutáveis, `current` e promove o runtime transacionalmente.
- O core e o renderizador recebem um provider isolado, não um array de providers.
- O cabeçalho não usa logo nem `templateImage`: mostra emoji colorido, janela crítica e percentual usado, como `🟢 7d 39%`, `🟡 5h 63%` e `🔴 5h 85%`.

Os `usagebar-*.5m.sh` do repositório são fontes de wrappers versionadas; o instalador gera
launchers estáveis no plugin root.

Um **provider** é Claude, OpenAI/Codex ou Antigravity. O **filename** define a posição da
barra. O **plugin root** é a pasta observada pelo SwiftBar; o **launcher estável** fica ali
e chama a **wrapper versionada** na release ativa. O **manifest** lista hashes e permissões;
promover por **rename atômico** troca `current` sem editar launchers.

## Contrato JSON normalizado

Este contrato JSON normalizado é a fronteira entre adaptadores e renderização.

Cada execução retorna um objeto provider isolado, sem array `providers`:

```json
{
  "id": "claude",
  "name": "Claude",
  "enabled": true,
  "status": "ok",
  "icon": "assets/icons/claude.png",
  "windows": [
    { "id": "session", "label": "5h", "percent_used": 10, "reset": "2h 08m", "source": "ai-usagebar" },
    { "id": "weekly", "label": "7d", "percent_used": 5, "reset": "2d", "source": "ai-usagebar" },
    { "id": "sonnet", "label": "Sonnet", "percent_used": 0, "reset": "—", "source": "ai-usagebar" }
  ],
  "critical": { "window_id": "session", "percent_used": 10 },
  "extra": { "spent": "$1.50", "limit": "$5.00" },
  "error": null
}
```

`percent_used` é consumo de 0 a 100; erro tem `windows: []`, `critical: null` e mensagem
segura. OpenAI/Codex é experimental, usa cinco campos próprios, OAuth local e
`extra.credit_balance`. Antigravity é futuro e permanece desabilitado. Claude aceita reset
de duração ou `—`; `now` é inválido para Claude.
OpenAI/Codex usa exatamente `oai_session_pct`, `oai_weekly_pct`, `oai_session_reset`,
`oai_weekly_reset` e `oai_credit_balance`.
Extras Claude podem estar ausentes e viram `null` ou são omitidos no menu. OpenAI/Codex
converte `n/a` em `null`; moeda formatada é preservada e número não-negativo bruto, como
`0`, permanece `0` sem inventar símbolo.
OpenAI/Codex aceita `null` para `n/a`, string monetária válida ou número decimal não-negativo
limitado a 15 dígitos inteiros e 4 casas; `0` permanece `0` sem símbolo inventado.
Nenhum contrato contém cookies, tokens, credenciais ou telemetria.

## Fixtures, fakes e TDD

Fixtures vivem em `tests/fixtures/`; fakes nomeados vivem em `tests/fakes/`. Antes de
implementar uma mudança:

1. escreva fixture e assert em `tests/run.sh`;
2. execute `bash tests/run.sh` e confirme RED;
3. implemente o mínimo e confirme GREEN;
4. execute shellcheck e o teste completo.

Pontos de injeção: `CLAUDE_USAGE_FIXTURE`, `OPENAI_CODEX_FIXTURE`,
`AI_USAGEBAR_OPENAI_BIN`, `USAGEBAR_CONFIG` e `SWIFTBAR_PLUGIN_DIR`.

OpenAI/Codex é experimental; Antigravity é futuro e permanece desabilitado. O arquivo de
configuração é `config.json`. Escolher Antigravity persiste `enabled: false` e gera aviso
sem criar consulta ou item SwiftBar.

Comandos obrigatórios:

```bash
bash tests/run.sh
shellcheck usagebar-core.sh usagebar-claude.5m.sh usagebar-openai-codex.5m.sh install.sh \
  lib/config.sh lib/aggregate.sh lib/render.sh lib/providers/common.sh \
  lib/providers/claude.sh lib/providers/openai-codex.sh tests/run.sh \
  tests/fakes/ai-usagebar-openai-ok tests/fakes/ai-usagebar-openai-warning \
  tests/fakes/ai-usagebar-openai-missing tests/fakes/ai-usagebar-counting
```

Os `usagebar-*.5m.sh` do repositório são fontes de wrappers versionadas; o instalador gera
launchers estáveis no plugin root. Os testes não usam rede, Keychain ou OAuth real. Preserve parsing Pango, mensagens seguras,
assets PNG locais e a promoção atômica de releases. O cabeçalho não usa logo nem `templateImage`:
mostra emoji colorido, janela crítica e percentual usado, como `🟢 7d 39%`, `🟡 5h 63%` e
`🔴 5h 85%`. Thresholds: verde <50%; amarelo 50–79%; vermelho >=80%.

Se o motor estiver ausente, o instalador o instala na revisão SHA pinada; se já estiver
instalado, reutiliza-o sem verificar a versão.
