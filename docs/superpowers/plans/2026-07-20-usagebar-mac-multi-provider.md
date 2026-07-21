# usagebar-mac multi-provider — Plano de implementação

> **Para agentes de implementação:** execute as tarefas na ordem indicada. Cada tarefa
> começa pelo teste que deve falhar antes da implementação. Não crie commits durante a
> execução deste plano sem autorização explícita.

**Objetivo:** migrar o plugin SwiftBar de Claude para `usagebar-mac`, mantendo Bash e
SwiftBar, e adicionar uma arquitetura de agregador com adaptadores independentes para
Claude e OpenAI/Codex experimental.

**Arquitetura:** `usagebar-core.sh` será o núcleo compartilhado, chamado por uma wrapper
`.5m.sh` específica de cada provider. Cada wrapper passará `--provider` ao core, que
produzirá somente a seleção solicitada como objeto JSON normalizado; não haverá chamadas
duplicadas a outros providers.
Claude continuará chamando `ai-usagebar`. OpenAI/Codex chamará `ai-usagebar --vendor
openai` para usar o OAuth local do Codex. O plugin não armazenará nem receberá cookies,
tokens ou credenciais.

**Stack:** Bash 3.2+ do macOS, `jq`, `sed`, `shellcheck`, SwiftBar e `ai-usagebar` via
Cargo, fixado em uma versão compatível, além de PNGs locais monocromáticos e transparentes como
assets opcionais, sem promessa de logo no cabeçalho.

---

## Regras de implementação

- A execução normal e todos os testes devem continuar sem servidor local e sem rede feita
  pelo plugin.
- O percentual em todos os campos se chama `percent_used` e significa consumo já usado,
  de 0 a 100; nunca percentual restante.
- Um provider habilitado que falhar deve continuar presente na saída renderizada como estado de
  erro textual; a falha não cancela providers saudáveis.
- OpenAI/Codex é experimental e só pode usar `ai-usagebar --vendor openai` com OAuth
  local Codex. Não ler cookies, perfis de navegador ou arquivos de sessão do navegador.
  Não gravar OAuth,
  tokens ou qualquer credencial em `config.json`, fixtures, logs ou JSON normalizado.
- Antigravity não tem adaptador executável nesta implementação. Se escolhido, persiste
  `enabled: false`, emite aviso seguro e não consulta nem imprime item; qualquer provider
  futuro deverá ser uma extensão independente.
- Os scripts devem manter funções curtas, `set -uo pipefail`, `shellcheck` limpo e
  mensagens de erro seguras.
- Não remover o identificador operacional `ai-usagebar`; ele é o motor legado preservado
  para Claude.

## Contrato JSON normalizado

O agregador emitirá exatamente um objeto JSON por execução. A lista conterá somente o
provider selecionado e habilitado. Os valores de `order` são determinísticos (Claude `1`,
OpenAI/Codex `2`, Antigravity `3`); a posição visual vem do filename da wrapper, não de
uma pergunta interativa. Para uma execução bem-sucedida de Claude, o objeto será:

```json
{
  "providers": [
    {
      "id": "claude",
      "name": "Claude",
      "enabled": true,
      "status": "ok",
      "icon": "assets/icons/claude.png",
      "windows": [
        {
          "id": "session",
          "label": "5h",
          "percent_used": 10,
          "reset": "1h 30m",
          "source": "ai-usagebar"
        }
      ],
      "critical": {
        "window_id": "session",
        "percent_used": 10
      },
      "error": null
    }
  ]
}
```

Regras de tipo e estado:

- `providers` é um array JSON.
- `id`, `name`, `enabled`, `status`, `icon`, `windows`, `critical` e `error` são
  obrigatórios em cada objeto de provider.
- `id`, `name`, `icon`, `status`, `window_id`, `label`, `reset` e `source` são strings.
- `enabled` é booleano; no JSON agregado será sempre `true`, pois providers desabilitados
  não são executados nem incluídos.
- `status` é a string `ok` ou `error`.
- `windows` é um array; `percent_used` é inteiro entre 0 e 100, inclusive.
- `reset` é uma contagem regressiva textual, ou `—` quando a janela não fornece reset.
- `critical` é objeto com `window_id` e `percent_used`, ou `null` quando não há janela
  válida. Empates preservam a primeira janela na ordem do adaptador.
- `error` é `null` em `ok`; em `error`, é uma mensagem segura sem token, cookie,
  cabeçalho, URL privada, caminho de credencial ou payload externo.
- O JSON normalizado nunca conterá credenciais, cookies, tokens, URLs privadas ou
  telemetria.

### Interface dos adaptadores

Cada adaptador será uma função Bash que escreve um objeto de provider em stdout e retorna
zero para dados válidos ou não zero para falha. O agregador capturará stdout, validará com
`jq -e` e converterá falhas em um objeto `status: "error"`; nenhum adaptador poderá
encerrar o processo inteiro do plugin.

As funções terão estas interfaces estáveis:

```bash
provider_claude_json()       # stdout: objeto normalizado de Claude
provider_openai_codex_json() # stdout: objeto normalizado OpenAI/Codex
aggregate_selected_provider  # stdout: {"providers":[...]} de um provider
render_swiftbar_single_provider # stdout: linhas SwiftBar de um provider
```

Fixtures de teste substituirão somente a origem externa:

- `CLAUDE_USAGE_FIXTURE` aponta para uma resposta JSON do `ai-usagebar`.
- `OPENAI_CODEX_FIXTURE` aponta para a resposta JSON do motor local.
- `AI_USAGEBAR_OPENAI_BIN` substitui `ai-usagebar` por um fake nomeado nos testes.
- `USAGEBAR_CONFIG` aponta para uma configuração de teste.
- `SWIFTBAR_PLUGIN_DIR` substitui a pasta SwiftBar durante testes do instalador.

## Mapa de arquivos

### Arquivos a criar

- `usagebar-core.sh` — núcleo; carrega módulos, configuração, seleção e renderização.
- `usagebar-claude.5m.sh` — fonte da wrapper versionada de Claude, incluída em cada release;
  o instalador gera o launcher estável correspondente no plugin root.
- `usagebar-openai-codex.5m.sh` — fonte da wrapper versionada de OpenAI/Codex, incluída em
  cada release; o instalador gera o launcher estável correspondente no plugin root.
- `lib/config.sh` — leitura, validação, defaults e ordenação de `config.json`.
- `lib/providers/claude.sh` — adaptador do contrato `ai-usagebar`.
- `lib/providers/openai-codex.sh` — adaptador experimental de `ai-usagebar --vendor openai`.
- `lib/providers/common.sh` — primitivas compartilhadas para extrair `.text`, remover Pango e
  separar campos com validação básica.
- `lib/aggregate.sh` — isolamento de falhas, validação e agregação JSON.
- `lib/render.sh` — seleção visual, cores, logos e menu SwiftBar.
- `assets/icons/claude.png` — logo Claude local monocromático e transparente.
- `assets/icons/openai-codex.png` — logo OpenAI/Codex local monocromático e transparente.
- `assets/icons/antigravity.png` — asset local reservado, monocromático e transparente, sem adaptador ativo.
- `config.example.json` — configuração inicial documentada, sem credenciais.
- `tests/fakes/ai-usagebar-openai-ok` — motor falso com resposta válida.
- `tests/fakes/ai-usagebar-openai-missing` — executável falso que retorna falha sem segredo.
- `tests/fixtures/claude-pango.json` — resposta Claude com markup Pango.
- `tests/fixtures/claude-sonnet-absent.json` — resposta sem janela Sonnet.
- `tests/fixtures/claude-empty.json` — resposta Claude sem dados.
- `tests/fixtures/openai-codex-pango.json` — resposta Pango do motor OpenAI/Codex.
- `tests/fixtures/openai-codex-invalid.json` — resposta inválida do motor.
- `tests/fixtures/config-claude-only.json` — somente Claude habilitado.
- `tests/fixtures/config-both.json` — Claude e OpenAI/Codex habilitados em ordem explícita.
- `tests/fixtures/config-invalid-order.json` — ordens repetidas.
- `tests/fixtures/config-unknown-provider.json` — provider desconhecido.

### Arquivos a renomear ou modificar durante a implementação

- Renomear `claude-usage.5m.sh` para `usagebar-core.sh`; criar as wrappers por provider e
  preservar a lógica Claude até o adaptador passar os testes de regressão.
- Modificar `install.sh` para instalar o novo plugin, migrar o plugin antigo, instalar
  dependências e conduzir a configuração interativa.
- Modificar `tests/run.sh` para ser o comando único de testes offline e cobrir todos os
  adaptadores, agregação, configuração, renderização e migração.
- Modificar `README.md` para o nome `usagebar-mac`, providers, configuração, segurança,
  instalação e comando de testes.
- Modificar `CONTRIBUTING.md` com a arquitetura de adaptadores, contrato e regra TDD.
- Modificar `AGENTS.md` com o mapa de arquivos e os novos comandos sem apagar as regras
  existentes sobre `ai-usagebar` e `shellcheck`.
- Modificar `.gitignore` somente se a implementação introduzir diretório de artefatos de
  teste; não ignorar assets, fixtures ou `config.example.json`.

## Tarefas de implementação

### Tarefa 1 — Congelar o harness e a regressão Claude (RED)

**Arquivos:**

- Criar `tests/fixtures/claude-pango.json`.
- Criar `tests/fixtures/claude-sonnet-absent.json`.
- Criar `tests/fixtures/claude-empty.json`.
- Modificar `tests/run.sh` para apontar inicialmente para `./usagebar-core.sh`.

- [ ] Criar `tests/fixtures/claude-pango.json` com esta resposta exata:

```json
{"text":"<span foreground='#e5c07b'>44;57;7;2h 08m;4h 28m;4h 28m;$2206.91;$3000.00</span>","tooltip":"<pango>uso</pango>","class":"mid"}
```

- [ ] Criar `tests/fixtures/claude-sonnet-absent.json`:

```json
{"text":"10;0;0;1h 30m;—;—;$0.00;$0.00","class":"low"}
```

- [ ] Criar `tests/fixtures/claude-empty.json`:

```json
{"text":"","class":"low"}
```

- [ ] Adicionar ao `tests/run.sh` asserts para `logo Claude 7d 57% USADO`, `Sessão 5h
  44%`, `Semana 7d 57%`, `Sonnet 7d 7%`, resets, fonte `ai-usagebar`, ausência de
  `span` e ausência de qualquer credencial simulada.

- [ ] Rodar o harness antes de criar o novo core:

```bash
bash tests/run.sh
```

Saída esperada: falha com `./usagebar-core.sh: No such file or directory` e resultado
diferente de `0 fail`, porque o novo ponto de entrada ainda não existe.

### Tarefa 2 — Criar o contrato e o carregamento da configuração (RED → GREEN)

**Arquivos:**

- Criar `config.example.json`.
- Criar `tests/fixtures/config-claude-only.json`.
- Criar `tests/fixtures/config-both.json`.
- Criar `tests/fixtures/config-invalid-order.json`.
- Criar `tests/fixtures/config-unknown-provider.json`.
- Criar `lib/config.sh`.
- Modificar `tests/run.sh`.

- [ ] Escrever primeiro os asserts de configuração: `enabled` desabilita execução,
  `order` permanece fixo em 1/2/3, a seleção interativa pergunta somente habilitação e
  provider desconhecido é ignorado com aviso seguro.

- [ ] Rodar:

```bash
bash tests/run.sh
```

Saída esperada: falha porque `lib/config.sh` e o agregador ainda não existem.

- [ ] Criar `config.example.json` exatamente com conteúdo sem segredo:

```json
{
  "providers": {
    "claude": { "enabled": true, "order": 1 },
    "openai-codex": { "enabled": false, "order": 2 },
    "antigravity": { "enabled": false, "order": 3 }
  }
}
```

- [ ] Implementar em `lib/config.sh`:

```bash
DEFAULT_CONFIG='{"providers":{"claude":{"enabled":true,"order":1},"openai-codex":{"enabled":false,"order":2},"antigravity":{"enabled":false,"order":3}}}'

config_path() {
  printf '%s\n' "${USAGEBAR_CONFIG:-$HOME/Library/Application Support/usagebar-mac/config.json}"
}

load_config_json() {
  local path
  path="$(config_path)"
  if [[ -r "$path" ]] && jq -e '.providers | type == "object"' "$path" >/dev/null 2>&1; then
    jq -c . "$path"
    return 0
  fi
  printf '%s\n' "$DEFAULT_CONFIG"
}
```

- [ ] Validar que cada provider conhecido tem booleano `enabled` e `order` fixo (Claude 1,
  OpenAI/Codex 2, Antigravity 3). Produzir a seleção do provider solicitado sem incluir
  Antigravity como executável.

- [ ] Rodar novamente:

```bash
bash tests/run.sh
```

Saída esperada: os asserts de configuração passam; os asserts de saída ainda falham até
que o agregador e o plugin sejam criados.

### Tarefa 3 — Migrar o entrypoint e preservar o adaptador Claude (RED → GREEN)

**Arquivos:**

- Renomear `claude-usage.5m.sh` para `usagebar-core.sh`.
- Criar `lib/providers/claude.sh`.
- Criar `tests/fixtures/claude-100.json`.
- Criar `tests/fixtures/claude-zero.json`.
- Modificar `tests/run.sh`.

- [ ] Antes da implementação do adaptador, adicionar asserts para os limites 0, 49, 50,
  79 e 80, com as cores verde, amarelo e vermelho, e para `percent_used` significar o
  consumo usado.

- [ ] Rodar:

```bash
bash tests/run.sh
```

Saída esperada: falha nas novas asserções porque `provider_claude_json` ainda não existe.

- [ ] Implementar `lib/providers/claude.sh` preservando a chamada:

```bash
claude_usage_raw_json() {
  local format='{session_pct};{weekly_pct};{sonnet_pct};{session_reset};{weekly_reset};{sonnet_reset};{extra_spent};{extra_limit}'
  if [[ -n "${CLAUDE_USAGE_FIXTURE:-}" ]]; then
    cat "$CLAUDE_USAGE_FIXTURE"
    return 0
  fi
  "$AI_USAGEBAR_BIN" --vendor anthropic --json --format "$format"
}
```

- [ ] Remover tags Pango de `.text`, separar os oito campos em `session`, `weekly`,
  `sonnet`, `session_reset`, `weekly_reset`, `sonnet_reset`, `extra_spent` e
  `extra_limit`, validar percentuais e construir o objeto normalizado com `jq -n`.

- [ ] Manter `source: "ai-usagebar"`, labels `5h`, `7d`, `Sonnet`, resets `—` quando
  ausentes e `extra_spent`/`extra_limit` somente no menu, fora da escolha crítica.

- [ ] Em resposta vazia ou exit code diferente de zero, retornar objeto de erro com
  `error: "Claude sem dados; faça login no Claude Code"`, sem repassar stderr do motor.

- [ ] Extrair para `lib/providers/common.sh` somente as primitivas compartilhadas de parsing: leitura
  estrita de `.text`, remoção de tags Pango, separação por `;`, contagem de campos e
  validação de inteiros percentuais. Manter no adaptador Claude os campos `Sonnet`,
  `extra_spent`/`extra_limit` e suas regras específicas; o adaptador OpenAI terá sua
  própria validação dos cinco campos e dos valores `now`, `$...` e `n/a`.

- [ ] Rodar:

```bash
bash tests/run.sh
```

Saída esperada: todos os asserts Claude passam e os asserts de OpenAI/agregação ainda
falham.

### Tarefa 4 — Implementar o adaptador OpenAI/Codex experimental via ai-usagebar (RED → GREEN)

O vendor OpenAI do ai-usagebar v0.7.2 usa exatamente cinco placeholders; não usar o
formato fictício de oito campos.

**Arquivos:**

- Criar `lib/providers/openai-codex.sh`.
- Criar `tests/fakes/ai-usagebar-openai-ok`.
- Criar `tests/fakes/ai-usagebar-openai-missing`.
- Criar `tests/fixtures/openai-codex-pango.json`.
- Criar `tests/fixtures/openai-codex-invalid.json`.
- Modificar `tests/run.sh`.

- [ ] Adicionar primeiro testes para resposta válida com Pango, motor ausente, OAuth
  expirado, exit 0 com `.text` inválido (`⚠`, `Loading` ou vazio), JSON inválido, `tooltip`,
  `class` e stderr enganosos, exatamente cinco campos e proibição de strings `cookie`,
  `token`, `authorization` e `telemetry` na saída normalizada.

- [ ] Rodar:

```bash
bash tests/run.sh
```

Saída esperada: falha porque `provider_openai_codex_json` ainda não existe.

- [ ] Criar `tests/fixtures/openai-codex-pango.json` com a resposta do motor:

```json
{"text":"<span foreground='#e5c07b'>32;18;2h 10m;now;$12.50</span>","tooltip":"⚠ Loading cookie token authorization telemetry","class":"error"}
```

- [ ] Criar o fake `tests/fakes/ai-usagebar-openai-ok` para exigir exatamente cinco
  argumentos (`oai_session_pct`, `oai_weekly_pct`, `oai_session_reset`,
  `oai_weekly_reset`, `oai_credit_balance`) e imprimir exatamente o fixture quando
  receber `--vendor openai --json`; criar `tests/fakes/ai-usagebar-openai-missing` para
  sair com status 1 sem imprimir credenciais. Adicionar fake/fixture de exit 0 com texto
  `⚠` ou vazio para provar que o erro não depende do status do processo.

- [ ] Implementar o comando de produção com override determinístico de teste:

```bash
openai_codex_engine_command() {
  if [[ -n "${OPENAI_CODEX_FIXTURE:-}" ]]; then
    cat "$OPENAI_CODEX_FIXTURE"
    return 0
  fi
  local engine="${AI_USAGEBAR_OPENAI_BIN:-${AI_USAGEBAR_BIN:-ai-usagebar}}"
  command -v "$engine" >/dev/null 2>&1 || return 127
  "$engine" --vendor openai --json --format \
    '{oai_session_pct};{oai_weekly_pct};{oai_session_reset};{oai_weekly_reset};{oai_credit_balance}'
}
```

- [ ] Validar estritamente `.text`, remover tags Pango e aceitar exatamente cinco campos:
  `oai_session_pct`, `oai_weekly_pct`, `oai_session_reset`, `oai_weekly_reset` e
  `oai_credit_balance`. Ignorar completamente `tooltip`, `class` e stderr; rejeitar
  `⚠`, `Loading`, vazio e campos extras, mesmo com exit 0. Validar percentuais de 0 a 100,
  aceitar reset `now`, validar `oai_credit_balance` como `null`, string monetária válida ou
  número decimal não-negativo com no máximo 15 dígitos inteiros e 4 casas, converter `n/a`
  para `null`, calcular `critical` e nunca incluir a resposta bruta do motor no erro.

- [ ] Em ausência, expiração, incompatibilidade do OAuth ou texto inválido mesmo com exit
  0, emitir `status: "error"`, `error: "OpenAI/Codex sem OAuth local válido; execute
  codex login"` e `windows: []`, sem `extra` sensível, cookies ou conteúdo de navegador.

- [ ] Rodar:

```bash
bash tests/run.sh
```

Saída esperada: testes OpenAI passam; testes de agregação e renderização ainda falham.

### Tarefa 5 — Agregar um provider selecionado e isolar falhas (RED → GREEN)

**Arquivos:**

- Criar `lib/aggregate.sh`.
- Criar `tests/fixtures/config-both.json` se ainda não existir na Tarefa 2.
- Modificar `tests/run.sh`.

- [ ] Adicionar testes que selecionam Claude ou OpenAI/Codex, verificam que somente o
  adaptador selecionado é chamado, verificam que provider desabilitado não é executado e
  verificam que a seleção de um provider nunca consulta o outro.

- [ ] Rodar:

```bash
bash tests/run.sh
```

Saída esperada: falha porque `aggregate_selected_provider` ainda não existe.

- [ ] Implementar `aggregate_selected_provider` para:

  1. carregar a configuração e validar o ID solicitado;
  2. chamar somente o adaptador do ID solicitado;
  3. converter retorno inválido ou não zero em provider de erro;
  4. validar o objeto com `jq -e` contra os campos e tipos do contrato;
  5. montar `{"providers":[...]}` contendo somente o provider selecionado;
  6. nunca chamar o bloco reservado para `antigravity`.

- [ ] Usar arquivo temporário criado por `mktemp` somente para combinar JSON, remover o
  arquivo com trap e não escrever conteúdo de credencial em logs.

- [ ] Rodar:

```bash
bash tests/run.sh
```

Saída esperada: asserts de contrato, seleção e isolamento passam; renderização ainda pode
falhar até a Tarefa 7.

### Tarefa 6 — Empacotar PNGs locais monocromáticos e transparentes (RED → GREEN)

**Arquivos:**

- Criar `assets/icons/claude.png`.
- Criar `assets/icons/openai-codex.png`.
- Criar `assets/icons/antigravity.png`.
- Modificar `tests/run.sh`.

- [ ] Adicionar teste que verifica existência, leitura local, formato PNG válido, canal
  alpha transparente, paleta monocromática e ausência de carregamento remoto nos três
  assets.

- [ ] Rodar:

```bash
bash tests/run.sh
```

Saída esperada: falha porque os assets ainda não existem.

- [ ] Criar os três PNGs com transparência real e uma única cor monocromática. PNG foi
  escolhido por compatibilidade com o parâmetro `image` Base64 do SwiftBar; não depender
  de formato vetorial, fontes externas ou referência HTTP.

- [ ] Registrar no contrato os caminhos relativos exatos `assets/icons/claude.png`,
  `assets/icons/openai-codex.png` e `assets/icons/antigravity.png`.

- [ ] Rodar:

```bash
bash tests/run.sh
```

Saída esperada: teste de assets passa; a barra ainda não renderiza o cabeçalho final.

### Tarefa 7 — Criar core, wrappers e renderização single-provider (RED → GREEN)

**Arquivos:**

- Renomear `usagebar.5m.sh` para `usagebar-core.sh`.
- Criar `usagebar-claude.5m.sh` e `usagebar-openai-codex.5m.sh`.
- Criar `lib/render.sh` com renderização single-provider.
- Modificar `tests/run.sh`.

- [ ] Adicionar fixtures agregadas com Claude válido, OpenAI válido e erros isolados.
  Adicionar asserts para:

  - linha válida contendo `🟢 7d 39%`, `🟡 5h 63%` ou `🔴 5h 85%`;
  - limiar verde para 49%, amarelo para 50% e vermelho para 80%, sem logo ou `templateImage`;
  - erro textual sem promessa de logo no cabeçalho;
  - menu com cada janela, reset, `source`, janela crítica e `Atualizar agora`;
  - cada wrapper imprimir somente seu provider com emoji, janela crítica e percentual usado;
  - provider desabilitado deixar sua wrapper instalada, mas imprimir saída vazia;
  - seleção Claude não chamar OpenAI/Codex e seleção OpenAI/Codex não chamar Claude;
  - nenhuma saída contendo `cookie`, `token`, `authorization` ou telemetria.

- [ ] Rodar:

```bash
bash tests/run.sh
```

Saída esperada: falha porque o core, as wrappers e `render_swiftbar_single_provider` ainda
não existem.

- [ ] Implementar `lib/render.sh` com thresholds constantes:

```bash
YELLOW_AT=50
RED_AT=80

severity_for_percent() {
  local percent="$1"
  if (( percent >= RED_AT )); then
    printf '%s\n' 'vermelho'
  elif (( percent >= YELLOW_AT )); then
    printf '%s\n' 'amarelo'
  else
    printf '%s\n' 'verde'
  fi
}
```

- [ ] Implementar `render_swiftbar_single_provider` para renderizar somente o provider
  selecionado como emoji colorido, janela crítica e percentual usado (`🟢 7d 39%`, `🟡 5h 63%`
  ou `🔴 5h 85%`), sem `templateImage` ou logo no cabeçalho. Para erro, renderizar estado
  textual; para provider desabilitado,
  imprimir saída vazia e não inventar percentual.

- [ ] Renderizar o menu com provider, janelas, resets, fonte, janela crítica, mensagem
  segura de erro e `Atualizar agora | refresh=true`. Manter a ação Claude `Abrir TUI
  completa` somente quando o binário `ai-usagebar-tui` existir.

- [ ] Fazer `usagebar-core.sh` exportar o PATH mínimo existente, carregar os módulos por
  caminho absoluto relativo ao próprio script, aceitar `--provider <id>`, chamar
  `aggregate_selected_provider` que consulte somente esse provider e
  encaminhar o JSON para `render_swiftbar_single_provider`.
- [ ] Fazer cada wrapper passar seu ID ao core e não consultar motor ou adaptador
  diretamente; uma wrapper desabilitada deve terminar sem imprimir item.

- [ ] Rodar:

```bash
bash tests/run.sh
```

Saída esperada: todos os testes de agregação e renderização passam com `Resultado: N ok,
0 fail` e status 0.

### Tarefa 8 — Migrar o plugin no SwiftBar e tornar o instalador interativo (RED → GREEN)

**Arquivos:**

- Modificar `install.sh`.
- Modificar `tests/run.sh`.
- Criar `tests/fakes/brew` e `tests/fakes/cargo` quando o instalador precisar de comandos
  falsos.

- [ ] Adicionar testes offline para instalação em `tests/tmp/swiftbar/Plugins`: os
  launchers mínimos estáveis ficam no plugin root, cada release contém
  `usagebar-core.sh`, `lib/`, `assets/` e wrappers versionadas
  `usagebar-claude.5m.sh`/`usagebar-openai-codex.5m.sh`, e a configuração fica em
  `tests/tmp/usagebar-mac/config.json`. Uma execução repetida não cria duplicatas, reusa
  release de manifest idêntico e remove o plugin antigo `claude-usage.5m.sh`.

- [ ] Adicionar teste interativo com entrada fixa `s`, `s`, `n` para habilitar Claude e
  OpenAI/Codex, manter Antigravity desabilitado e salvar a ordem determinística 1, 2 e 3.
  A seleção não pergunta `order`; a posição vem dos filenames das wrappers. O teste deve
  validar exatamente o JSON salvo, modo `0600` e que nenhum segredo aparece no arquivo.

- [ ] Injetar falha em cada `mv` da promoção e verificar, para cada ponto de falha, os
  hashes dos arquivos, o inventário do manifest e o symlink `current` anterior; após cada
  falha, executar ambas as launchers estáveis. A falha deve fazer rollback sem publicar
  release incompleta;
  repetir o mesmo manifest deve reutilizar a release existente.

- [ ] Rodar:

```bash
SWIFTBAR_PLUGIN_DIR="tests/tmp/swiftbar/Plugins" bash tests/run.sh
```

Saída esperada: falha nos asserts de migração e configuração porque `install.sh` ainda
instala `claude-usage.5m.sh` e não cria `config.json`.

- [ ] Alterar `install.sh` para:

  1. determinar `PROJECT_DIR`, `CORE_SRC="$PROJECT_DIR/usagebar-core.sh"` e as duas
     fontes de wrapper;
  2. verificar Rust/cargo, `jq`, SwiftBar e `ai-usagebar` sem reinstalar dependências já
     disponíveis;
  3. criar `$HOME/Library/Application Support/usagebar-mac/config.json` a partir de
     `config.example.json` somente quando não houver configuração, mantendo `order` 1/2/3;
  4. perguntar, em português, somente quais providers habilitar; `s/s/n` é apenas um
     exemplo de respostas independentes para Claude, OpenAI/Codex e Antigravity, sem
     perguntar `order`;
  5. pedir confirmação antes de substituir configuração existente;
  6. coletar e validar a configuração antes da primeira publicação; cancelamento ou falha
     nessa etapa não deixa `current`, launcher ou `config.json` parcial;
  7. criar um manifest determinístico, ordenado por caminho, modo e hash, e derivar dele o
     `<id>` da release;
  8. reutilizar `usagebar-mac/releases/<id>` quando o manifest for idêntico; caso contrário,
     criar uma release imutável em `usagebar-mac/releases/<id>` com core, `lib/`,
     `assets/icons/*.png` e wrappers versionadas, aplicando permissões antes da publicação;
  9. validar manifest, modos, hashes e inventário e trocar somente o symlink `usagebar-mac/current` por
     rename atômico;
  10. manter os launchers mínimos do plugin root inalterados, apontando para
     `usagebar-mac/current/usagebar-<provider>.5m.sh`; nunca substituir launcher durante
     upgrade;
  11. se usar o subdiretório `usagebar-mac`, instalar ali `releases/<id>`, `current` e o
      runtime completo, mantendo os launchers no plugin root;
  12. remover a cópia antiga `claude-usage.5m.sh` da pasta SwiftBar após confirmação;
  13. manter os launchers instalados mesmo quando `enabled` for falso; nesse caso cada
      launcher alcança sua wrapper versionada, que produz saída vazia sem consultar seu
      motor;
  14. em qualquer falha de `mv`, preservar `current`, launchers, configuração e releases
      preexistentes, removendo somente staging/release incompleta e não publicando inventário parcial;
  15. após promoção bem-sucedida, reter `current` e as duas releases não-current mais
      recentes e remover explicitamente as demais;
  16. aplicar permissões determinísticas `0755` ao core/wrappers/launchers, `0644` aos demais
      arquivos e `0600` ao `config.json`, e imprimir caminhos concretos da instalação.

- [ ] Não fazer chamada de rede para buscar logos ou credenciais. A instalação do motor
  `ai-usagebar` deve usar uma versão compatível fixa, por exemplo `cargo install --git
  https://github.com/akitaonrails/ai-usagebar --rev <REV_COMPATIVEL>` (com o SHA definido
  antes da implementação); nunca usar `HEAD` mutável. A rede é usada somente para
  dependências explicitamente instaladas pelo instalador, não pelo plugin ou pelos testes.

- [ ] Rodar:

```bash
bash tests/run.sh
```

Saída esperada: testes de instalação passam e o resumo termina com `0 fail`.

### Tarefa 9 — Completar documentação e migração textual (RED → GREEN)

**Arquivos:**

- Modificar `README.md`.
- Modificar `CONTRIBUTING.md`.
- Modificar `AGENTS.md`.
- Modificar `.gitignore` somente se necessário para `tests/tmp/`.

- [ ] Adicionar teste textual ao `tests/run.sh` que confirme que README e CONTRIBUTING
  mencionam `usagebar-mac`, `config.json`, OpenAI/Codex experimental, OAuth local, ausência
  de cookies e Antigravity futuro.

- [ ] Rodar:

```bash
bash tests/run.sh
```

Saída esperada: falha enquanto a documentação ainda descreve somente Claude UsageBar.

- [ ] Atualizar `README.md` com instalação interativa, estrutura de configuração, formato
  `emoji janela percentual%`, limiares, estado de erro textual, fontes, provider Claude,
  OpenAI/Codex experimental e limites de segurança.

- [ ] Atualizar `CONTRIBUTING.md` com o contrato JSON, os pontos de injeção de fixtures,
  os nomes dos módulos e o comando único `bash tests/run.sh`.

- [ ] Atualizar `AGENTS.md` preservando o contexto de `ai-usagebar`, adicionando o mapa do
  agregador/adaptadores, os comandos de teste e a regra de não acessar credenciais.

- [ ] Se houver diretório de temporários persistente, adicionar somente `tests/tmp/` ao
  `.gitignore`; não ignorar `config.example.json`, fixtures ou PNGs.

- [ ] Rodar:

```bash
bash tests/run.sh
```

Saída esperada: documentação e migração textual passam.

### Tarefa 10 — Validação final offline e lint

**Arquivos:**

- Testar todos os arquivos criados e modificados nas tarefas anteriores.

- [ ] Executar o comando único de testes:

```bash
bash tests/run.sh
```

Saída esperada: `Resultado: N ok, 0 fail`, status 0, sem rede, Keychain, OAuth real ou
SwiftBar real.

- [ ] Executar lint:

```bash
shellcheck usagebar-core.sh usagebar-claude.5m.sh usagebar-openai-codex.5m.sh install.sh lib/config.sh lib/aggregate.sh lib/render.sh lib/providers/common.sh lib/providers/claude.sh lib/providers/openai-codex.sh tests/run.sh tests/fakes/ai-usagebar-openai-ok tests/fakes/ai-usagebar-openai-missing
```

Saída esperada: nenhum aviso ou erro do ShellCheck, status 0.

- [ ] Validar todos os JSON versionados:

```bash
for file in config.example.json tests/fixtures/*.json; do jq -e . "$file" >/dev/null || exit 1; done
```

Saída esperada: nenhuma saída e status 0.

- [ ] Validar os PNGs locais, incluindo formato, transparência e dimensões esperadas:

```bash
for file in assets/icons/*.png; do file "$file" | grep -q 'PNG image data' || exit 1; done
```

Saída esperada: nenhuma saída e status 0.

- [ ] Validar promoção do runtime e permissões determinísticas:

```bash
test "$(stat -f '%Lp' "$HOME/Library/Application Support/usagebar-mac/config.json")" = 600
test "$(stat -f '%Lp' "$SWIFTBAR_PLUGIN_DIR/usagebar-claude.5m.sh")" = 755
test "$(stat -f '%Lp' "$SWIFTBAR_PLUGIN_DIR/usagebar-openai-codex.5m.sh")" = 755
test -L "$SWIFTBAR_PLUGIN_DIR/usagebar-mac/current"
test -x "$SWIFTBAR_PLUGIN_DIR/usagebar-mac/current/usagebar-core.sh"
test -x "$SWIFTBAR_PLUGIN_DIR/usagebar-mac/current/usagebar-claude.5m.sh"
test -x "$SWIFTBAR_PLUGIN_DIR/usagebar-mac/current/usagebar-openai-codex.5m.sh"
find "$SWIFTBAR_PLUGIN_DIR/usagebar-mac/releases" -maxdepth 2 -type f -print | sort > tests/tmp/runtime-inventory.txt
shasum -a 256 "$SWIFTBAR_PLUGIN_DIR/usagebar-mac/current/usagebar-core.sh" > tests/tmp/current-core.sha256
```

Saída esperada: nenhuma saída e status 0; `current` aponta para uma release imutável,
o inventário e os hashes correspondem à release promovida e não há bibliotecas obsoletas.

- [ ] Executar a verificação de segredos sobre artefatos de teste:

```bash
if grep -RniE 'cookie|authorization|bearer|access_token|refresh_token|telemetry' config.example.json tests fixtures assets 2>/dev/null; then exit 1; fi
```

Saída esperada: nenhuma ocorrência e status 0. O comando deve ser executado a partir da
raiz do repositório; o caminho inexistente `fixtures` não deve produzir falha porque o
redirecionamento de erro está presente.

## Checklist de cobertura e auto-revisão do plano

O instalador remove as cópias legadas `claude-usage.5m.sh` e `usagebar.5m.sh` do
diretório de plugins.

- [ ] Migração `claude-usagebar-mac` → `usagebar-mac` coberta no plugin, instalador,
  documentação e nome instalado no SwiftBar.
- [ ] Contrato JSON contém campos, tipos, estados de erro, janela crítica e fonte.
- [ ] Percentual explicitamente definido como consumo usado.
- [ ] Claude preserva `ai-usagebar`, Keychain indireto, markup Pango, janelas 5h/7d/Sonnet
  e extra usage informativo.
- [ ] OpenAI/Codex está marcado experimental e limitado ao OAuth local, sem cookies,
  scraping, telemetria ou credenciais em configuração.
- [ ] PNGs locais monocromáticos, incluindo o asset reservado de Antigravity, têm caminho
  exato e teste de ausência de carregamento remoto, sem promessa de uso no cabeçalho.
- [ ] Configuração cobre habilitação, desabilitação, ordem determinística 1/2/3, defaults,
  provider desconhecido, confirmação, escrita atômica `0600`, staging/promote e
  idempotência.
- [ ] Agregação cobre provider saudável, desabilitado, inválido e falho sem bloquear os
  demais.
- [ ] Renderização cobre emoji, janela crítica, percentual usado, limiares verde/amarelo/vermelho,
  menu e fonte, rejeitando `templateImage`/logo no cabeçalho.
- [ ] Antigravity permanece desabilitado e sem adaptador nesta implementação.
- [ ] Todos os testes começam com uma etapa RED, usam fixtures/fakes offline e terminam
  com comandos concretos de GREEN/lint/JSON.
- [ ] O plano não contém marcadores de trabalho pendente nem instruções vagas; exemplos
  usam nomes e caminhos concretos.
- [ ] Não há comandos ou etapas de commit neste plano.
