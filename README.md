# usagebar-mac

`usagebar-mac` é um plugin macOS para SwiftBar, executado em Bash, com duas barras
independentes: Claude e OpenAI/Codex. Cada barra mostra emoji colorido, janela crítica e
percentual usado, por exemplo `🟢 7d 39%`, `🟡 5h 63%` ou `🔴 5h 85%`. Uma barra desabilitada
não imprime item.

## Instalação

```bash
./install.sh
```

O instalador pergunta somente a habilitação dos providers. Por exemplo, responder `s/s/n` para
habilitar Claude e OpenAI/Codex e manter Antigravity desabilitado. A ordem é determinística:
**order 1/2/3**; a posição vem do filename de cada launcher SwiftBar, não de uma pergunta.

O arquivo de configuração fica em:

`$HOME/Library/Application Support/usagebar-mac/config.json`

Exemplo:

```json
{
  "providers": {
    "claude": { "enabled": true, "order": 1 },
    "openai-codex": { "enabled": false, "order": 2 },
    "antigravity": { "enabled": false, "order": 3 }
  }
}
```

## Providers e segurança

- Claude usa `ai-usagebar`, que gerencia o OAuth local.
- OpenAI/Codex é experimental e usa OAuth local do Codex via
  `ai-usagebar --vendor openai`; faça `codex login` quando necessário.
- Antigravity é futuro e permanece desabilitado.
- O plugin não lê cookies, não faz scraping e não grava credenciais em `config.json`.

Escolher Antigravity persiste `enabled: false` e gera aviso sem criar consulta ou item SwiftBar.
OpenAI/Codex usa exatamente `oai_session_pct`, `oai_weekly_pct`, `oai_session_reset`,
`oai_weekly_reset` e `oai_credit_balance`.
Extras Claude ausentes resultam em `extra: null` ou item omitido no menu. OpenAI/Codex
converte `n/a` em `null`; moeda formatada é preservada e número não-negativo bruto, como
`0`, permanece `0` sem inventar símbolo.
OpenAI/Codex aceita `null` para `n/a`, string monetária válida ou número decimal não-negativo
limitado a 15 dígitos inteiros e 4 casas; `0` permanece `0` sem símbolo inventado.

O adaptador OpenAI/Codex valida estritamente o campo `.text`; tooltip, `class` e stderr não
são dados.
O campo contém cinco valores, com Pango removido. O motor pode retornar exit 0 em erro;
texto vazio, `⚠` ou `Loading` produz estado de erro seguro.

## Runtime e assets

Os PNGs locais são assets monocromáticos e transparentes, mantidos para uso futuro ou no menu;
eles não são usados como logo/templateImage no cabeçalho SwiftBar. Os arquivos `usagebar-claude.5m.sh` e
`usagebar-openai-codex.5m.sh` no repositório são fontes de wrappers versionadas; o instalador
gera launchers estáveis no plugin root, que chamam as wrappers da release ativa em
`usagebar-mac/current/`.

Cada release imutável contém core, `lib/`, assets e wrappers versionadas. O symlink
`current` muda por rename atômico; manifests determinísticos reutilizam releases
idênticas, e releases não-current antigas são removidas conforme a retenção. O instalador
preserva a release ativa e os launchers em caso de falha de promoção.

O **plugin root** é a pasta que o SwiftBar observa. Um **launcher estável** é o script
mínimo gerado ali pelo instalador; ele chama a **wrapper versionada** dentro de `current`.
O **manifest** lista hashes e permissões da release. Promover atomicamente significa criar a
release antes e trocar `current` por `rename`, sem alterar launchers existentes.

Thresholds exatos: verde <50%; amarelo 50–79%; vermelho >=80%.

## Desenvolvimento

```bash
bash tests/run.sh
shellcheck usagebar-core.sh usagebar-claude.5m.sh usagebar-openai-codex.5m.sh install.sh \
  lib/config.sh lib/aggregate.sh lib/render.sh lib/providers/common.sh \
  lib/providers/claude.sh lib/providers/openai-codex.sh tests/run.sh \
  tests/fakes/ai-usagebar-openai-ok tests/fakes/ai-usagebar-openai-warning \
  tests/fakes/ai-usagebar-openai-missing tests/fakes/ai-usagebar-counting
```

Se o motor estiver ausente, o instalador o instala na revisão SHA pinada; se já estiver
instalado, reutiliza-o sem verificar a versão. Os testes são offline, usam fixtures/fakes e
não acessam rede, Keychain ou OAuth real.
