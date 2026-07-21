# usagebar-mac — especificação multi-provider

- **Data:** 2026-07-20
- **Status:** aprovado para implementação
- **Projeto/repositório:** `usagebar-mac`
- **Idioma da interface e da documentação:** português

## Objetivo

Evoluir o indicador de uso do Claude para um produto macOS chamado **usagebar-mac**,
mantendo o SwiftBar e o Bash como base, mas permitindo acompanhar vários providers por
meio de adaptadores independentes. A barra deve mostrar, de forma compacta, o provider e
a janela de uso mais crítica; o menu deve oferecer o detalhe das janelas, resets e fonte
dos dados.

A migração deve renomear o produto e o repositório de `claude-usagebar-mac` para
`usagebar-mac`, preservar a integração existente com o plugin SwiftBar e manter o
comportamento já aprovado para Claude.

## Não objetivos

- Reescrever o SwiftBar em um aplicativo nativo de menu bar.
- Substituir Bash por Swift, Rust ou outro runtime no plugin.
- Reimplementar no plugin o cálculo ou a autenticação de qualquer provider.
- Coletar cookies, fazer scraping de navegador ou armazenar credenciais em configuração.
- Adicionar telemetria, analytics, histórico, gráficos ou servidor local.
- Tornar o suporte OpenAI/Codex estável antes da validação do OAuth local existente.
- Implementar Antigravity nesta etapa; ele será um adaptador futuro separado.
- Alterar o contrato ou o comportamento do motor `ai-usagebar` para Claude.

## Decisões preservadas e nomenclatura

- O produto e o repositório usam o nome `usagebar-mac`.
- A camada de integração continua sendo um plugin SwiftBar executado por Bash.
- Claude continua usando o binário e o contrato do `ai-usagebar`.
- O nome legado `ai-usagebar` é preservado para a integração Claude, inclusive em
  documentação, comandos e compatibilidade do plugin migrado.
- Cada provider é implementado atrás de um adaptador independente; a falha de um
  adaptador não pode impedir a renderização dos demais.
- O agregador conhece somente o contrato JSON normalizado, a configuração e as regras
  de seleção/renderização. Não conhece endpoints, tokens ou formatos específicos.

## Arquitetura

### Componentes

1. **Wrappers SwiftBar em Bash**

   O plugin root mantém launchers mínimos e estáveis por provider:
   `usagebar-claude.5m.sh` e `usagebar-openai-codex.5m.sh`. Cada launcher chama a wrapper
   versionada `usagebar-mac/current/usagebar-<provider>.5m.sh`, que então chama o core com
   `--provider`, imprime somente seu provider, preservando o intervalo de
   atualização de cinco minutos.

2. **Agregador**

   Orquestra o provider solicitado pela wrapper, valida a resposta, normaliza os dados e
   produz a visão de um único provider. A seleção não chama outros providers; um erro
   vira um estado de falha daquele provider sem produzir itens de outros providers.

3. **Adaptadores de provider**

   Cada adaptador encapsula descoberta de credenciais, chamada ao motor local,
   parsing e conversão para o contrato normalizado. Os adaptadores são independentes e
   não compartilham estado de autenticação.

4. **Instalador interativo**

   Instala ou verifica SwiftBar, `jq`, o motor `ai-usagebar` quando necessário, copia o
   releases imutáveis contendo core, módulos, assets e wrappers versionadas, além dos
   launchers estáveis no plugin root, e cria/edita a configuração inicial perguntando
   somente quais providers habilitar.

5. **Ícones locais**

   O repositório fornece PNGs locais, monocromáticos e transparentes como assets opcionais,
   sem carregamento remoto. Eles não são promessa de logo no cabeçalho nem são enviados como
   `templateImage`; podem permanecer disponíveis para o menu ou uso futuro. Os caminhos de contrato
   são `assets/icons/claude.png`, `assets/icons/openai-codex.png` e
   `assets/icons/antigravity.png`.

### Fluxo de dados

```text
SwiftBar (atualização de 5 min)
  -> wrapper Bash de um provider
  -> usagebar-core.sh --provider <id>
  -> configuração config.json
  -> agregador
       -> somente o adaptador selecionado
  -> JSON normalizado de um provider
  -> emoji colorido, janela mais crítica e percentual usado
  -> barra e menu SwiftBar daquele provider
```

O ciclo deve ser tolerante a falhas, não fazer chamadas em loop e respeitar o cache
existente do `ai-usagebar` para Claude.

## Contrato JSON normalizado

O agregador produz um objeto com a lista de providers na ordem configurada. A forma
canônica é:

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

Regras do contrato:

- `id`, `name`, `enabled`, `status`, `icon`, `windows`, `critical` e `error` têm
  significado estável e são obrigatórios no objeto de provider.
- `status` é `ok` ou `error`.
- `percent_used` é o percentual de consumo já usado da janela, representado por um
  inteiro de 0 a 100, inclusive; não representa o percentual restante.
- `reset` é texto de contagem regressiva fornecido pelo adaptador; quando inexistente,
  vale `—`.
- `source` identifica o motor que forneceu o dado e aparece no menu.
- `critical` é nulo quando não há janela válida; caso contrário, aponta para a maior
  porcentagem do provider. Empates usam a primeira janela na ordem do adaptador.
- Em erro, `windows` fica vazio, `critical` fica nulo e `error` contém uma mensagem
  segura para o usuário sem token, cookie, cabeçalho ou conteúdo sensível.
- OpenAI/Codex pode acrescentar `extra.credit_balance` como `null` para `n/a`, string
  monetária válida ou número decimal não-negativo limitado a 15 dígitos inteiros e 4 casas;
  nenhum campo `extra_spent`, `extra_limit`, `message` ou `status` é extraído do motor.
- O contrato não permite credenciais, cookies, tokens, URLs privadas ou telemetria.

### Claude

O adaptador Claude preserva `ai-usagebar` como caixa-preta e mantém a invocação existente:

```text
ai-usagebar --vendor anthropic --json --format "{session_pct};{weekly_pct};{sonnet_pct};{session_reset};{weekly_reset};{sonnet_reset};{extra_spent};{extra_limit}"
```

Ele remove o markup Pango de `text`, interpreta os oito campos separados por `;` e os
converte em janelas `5h`, `7d` e `Sonnet`. `extra_spent` e `extra_limit` permanecem
informativos no menu e não participam da escolha da janela crítica. O token OAuth
continua sendo lido pelo motor a partir do Keychain e o plugin não acessa a credencial.

### OpenAI/Codex

O adaptador OpenAI/Codex é experimental e invoca o motor local já instalado com
`ai-usagebar --vendor openai`. O motor suporta OAuth local do Codex, cache e janelas de
5h e 7d com seus resets. Sua chamada usa exatamente este formato, com cinco campos:

```text
ai-usagebar --vendor openai --json --format "{oai_session_pct};{oai_weekly_pct};{oai_session_reset};{oai_weekly_reset};{oai_credit_balance}"
```

O adaptador converte os cinco campos de `text` para o mesmo contrato e indica
`ai-usagebar` no campo `source`. Os percentuais alimentam as janelas 5h e 7d; `reset`
aceita texto de contagem regressiva ou `now`; e o crédito `$...` é exposto como
`extra.credit_balance`. O valor `n/a` vira `null`.

O crédito aceita `null`, string monetária válida ou número decimal não-negativo limitado a
15 dígitos inteiros e 4 casas.

A resposta deve ser validada estritamente a partir de `.text`: `tooltip`, `class` e
`stderr` não são confiáveis e nunca participam do parsing. O adaptador remove markup
Pango, exige exatamente cinco campos e rejeita texto vazio, `⚠`, `Loading`, campos extras
ou percentuais fora de 0 a 100. Como o motor pode retornar exit 0 em caso de erro,
qualquer um desses textos inválidos também vira `status: "error"` com mensagem segura que
orienta `codex login`.

O adaptador não lê cookies, tokens, perfis de navegador ou endpoints, não envia
telemetria e não grava credenciais no `config.json`. OpenAI/Codex permanece desabilitado
por padrão.

### Antigravity

Antigravity ainda não está implementado e é reservado para um novo adaptador independente.
Se o usuário escolher habilitá-lo, o instalador persiste `enabled: false`, emite aviso
seguro e não cria consulta nem item SwiftBar. Sua inclusão futura deverá usar o mesmo
contrato JSON, tratamento de falha e política de segurança, sem modificar os adaptadores
Claude ou OpenAI/Codex.

## Configuração

O arquivo editável é `config.json`, instalado na configuração do usagebar-mac. A estrutura
mínima é:

```json
{
  "providers": {
    "claude": { "enabled": true, "order": 1 },
    "openai-codex": { "enabled": false, "order": 2 },
    "antigravity": { "enabled": false, "order": 3 }
  }
}
```

Regras:

- `enabled` controla se o adaptador é executado.
- O instalador mantém as wrappers de todos os providers conhecidos instaladas; quando
  `enabled` é `false`, a wrapper correspondente não consulta o provider e imprime saída
  vazia.
- `order` é determinística e fixa: Claude = `1`, OpenAI/Codex = `2` e Antigravity = `3`.
  Ela não é perguntada nem editada interativamente; a posição visual vem do filename da
  wrapper SwiftBar (`usagebar-claude.5m.sh`, `usagebar-openai-codex.5m.sh` ou wrapper
  futuro correspondente).
- Providers desconhecidos são ignorados com aviso no menu, sem interromper os conhecidos.
- Configuração ausente, inválida ou ilegível usa os valores seguros: Claude habilitado,
  OpenAI/Codex e Antigravity desabilitados, na ordem declarada acima.
- O instalador deve perguntar somente quais providers habilitar, usando a sequência
  `s/s/n` como exemplo independente de respostas para Claude, OpenAI/Codex e Antigravity,
  respectivamente. Deve salvar JSON
  válido sem perguntar `order` e não sobrescrever uma configuração existente sem
  confirmação explícita.
- A configuração é coletada e validada antes da primeira publicação do runtime. Cancelamento
  ou falha durante a coleta não publica `current`, launchers ou `config.json` parciais.
- A escrita de `config.json` é atômica: criar arquivo temporário no mesmo diretório,
  gravar conteúdo completo, aplicar modo `0600`, validar JSON e promover com rename
  atômico. Nunca deixar configuração parcial.
- O instalador permanece idempotente: executar novamente não duplica plugin, ícones ou
  entradas de configuração.

## Segurança e migração

- A migração renomeia referências de produto, repositório, plugin e documentação para
  `usagebar-mac`, preservando o identificador operacional `ai-usagebar` do motor Claude.
- O plugin antigo deve ser removido ou substituído na pasta do SwiftBar; as wrappers por
  provider permanecem instaladas mesmo quando desabilitadas, mas imprimem saída vazia.
  A migração deve preservar `config.json` quando ele existir.
- O runtime instalado usa releases imutáveis em `usagebar-mac/releases/<id>`, cada uma
  contendo `usagebar-core.sh`, `lib/`, `assets/` e wrappers versionadas
  `usagebar-claude.5m.sh` e `usagebar-openai-codex.5m.sh`. Os launchers mínimos do plugin
  root permanecem estáveis e chamam `usagebar-mac/current/usagebar-<provider>.5m.sh`.
  Core, wrappers, launchers, módulos e assets recebem permissões determinísticas:
  executáveis `0755`, demais arquivos `0644` e configuração `0600`.
- A promoção prepara uma release nova sem alterar `current`; um manifest determinístico
  ordena caminhos, modos e hashes. Se o manifest já corresponder a uma release existente,
  essa release é reutilizada sem duplicação. Caso contrário, somente o symlink
  `usagebar-mac/current` é trocado por rename atômico. Se qualquer `mv` falhar, `current`,
  os launchers e as wrappers da release anterior permanecem funcionais, e a release
  incompleta não é publicada.
- Após promoção bem-sucedida, a limpeza retém `current` e as duas releases não-current mais
  recentes, removendo explicitamente releases não-current mais antigas. A instalação deve
  verificar manifest, modos, hashes e inventário antes e depois da promoção. Releases
  preexistentes nunca são apagadas durante uma falha de promoção.
- Se a instalação usar o subdiretório `usagebar-mac` dentro do plugin dir do SwiftBar, as
  launchers devem apontar para `usagebar-mac/current/usagebar-<provider>.5m.sh`; o diretório
  `usagebar-mac/releases/<id>` e o symlink `current` devem ficar dentro desse suporte.
- Nenhum segredo pode ser escrito em arquivo de configuração, log, JSON normalizado ou
  saída SwiftBar.
- Claude e OpenAI/Codex usam `ai-usagebar` com credenciais locais; o plugin não lê
  tokens, cookies nem chama endpoint.
- Não há cookies, scraping, telemetria, chamadas a domínios de analytics ou credenciais
  embutidas em argumentos persistidos.
- Mensagens de erro devem identificar o provider e a ação segura necessária, sem expor
  detalhes de autenticação.
- Ícones são empacotados localmente e não são baixados durante a atualização do plugin.

## UX e renderização

### Cabeçalho da barra

Cada wrapper de provider habilitado com dados válidos mostra emoji colorido, janela crítica e
percentual usado, sem logo e sem `templateImage`, nos formatos equivalentes a:

```text
🟢 7d 39%
🟡 5h 63%
🔴 5h 85%
```

A cor da indicação de cada provider é derivada da sua janela crítica:

- verde para menos de 50%;
- amarelo para 50% a 79%;
- vermelho para 80% ou mais.

Um provider habilitado que falhar mostra estado de erro textual; um provider desabilitado não
imprime item. A wrapper nunca consulta outro provider para preencher sua saída.

### Menu

O menu da wrapper mostra somente seu provider e:

- todas as janelas normalizadas e seus percentuais;
- o reset de cada janela;
- a fonte (`ai-usagebar`);
- o estado e a mensagem segura quando houver falha;
- a indicação de qual janela é a crítica.

O menu também oferece `Atualizar agora` e acesso à configuração pelo instalador, sem
exibir ou alterar credenciais.

## Critérios de aceitação

1. O produto, o repositório, o plugin e a documentação pública usam `usagebar-mac`, sem
   quebrar a chamada ou a compatibilidade do motor `ai-usagebar`.
2. SwiftBar continua sendo o host e Bash continua sendo a implementação do plugin.
3. Cada wrapper solicita um único provider ao agregador, que não chama os demais e entrega
   o contrato JSON normalizado somente para essa seleção.
4. Claude mantém as janelas 5h, 7d e Sonnet, o cálculo da maior porcentagem e a leitura
   indireta do OAuth pelo `ai-usagebar`.
5. OpenAI/Codex usa `ai-usagebar --vendor openai` com exatamente os cinco campos
   `oai_session_pct`, `oai_weekly_pct`, `oai_session_reset`, `oai_weekly_reset` e
   `oai_credit_balance`; `.text` inválido, `⚠`, `Loading` ou vazio falha com instrução
   `codex login`, inclusive em exit 0.
6. Um erro de provider habilitado aparece como logo + `!`; provider desabilitado produz
   saída vazia e não realiza consulta.
7. Antigravity permanece não implementado; sua habilitação é persistida como `false`, com
   aviso seguro e sem consulta ou item SwiftBar.
8. A barra exibe emoji colorido, janela crítica e percentual usado, sem logo ou `templateImage`,
   nos exemplos `🟢 7d 39%`, `🟡 5h 63%` e `🔴 5h 85%`, com os limites definidos.
9. O menu detalha todas as janelas, resets, fonte e erros por provider.
10. `config.json` permite editar `enabled`, mantém `order` determinística 1/2/3 e o
   instalador pergunta somente habilitação; a instalação é atômica e idempotente,
   preservando configuração existente mediante confirmação.
11. Nenhum cookie, segredo, telemetria ou credencial aparece em configuração, logs,
    contrato JSON ou saída SwiftBar.

## Testes offline

Os testes devem rodar sem rede, sem Keychain real e sem OAuth real, usando fixtures JSON e
executáveis falsos nomeados. O conjunto obrigatório cobre:

- parsing do contrato Claude com markup Pango e seleção correta da maior janela;
- Claude com janela Sonnet ausente, reset `—`, percentuais 0 e 100;
- provider Claude sem dados e falha do `ai-usagebar`;
- OpenAI/Codex com resposta normal de cinco campos do `ai-usagebar` simulado, Pango,
  reset `now`, crédito e `n/a` como `null`;
- OpenAI/Codex sem motor, OAuth expirado, `tooltip`/`class`/stderr enganosos, texto `⚠`,
  `Loading` ou vazio em exit 0, campos extras e resposta inválida;
- contrato ADR/documentação OpenAI com exatamente cinco placeholders e rejeição de oito
  campos fictícios;
- agregação de dois providers, respeito à ordem configurada e isolamento de falha;
- provider desabilitado não executado;
- configuração válida, ausente, inválida, com `order` fixo 1/2/3 e provider desconhecido;
- renderização textual do cabeçalho com emoji colorido, janela crítica, percentual usado e os três
  limiares de cor;
- rejeição de `templateImage` e logo no cabeçalho;
- menu contendo janelas, resets, fontes, atualização e mensagens seguras;
- ausência de tokens, cookies e credenciais em todos os artefatos gerados;
- migração preservando `config.json` e não criando plugins duplicados;
- instalador repetido sem duplicação e com seleção interativa reproduzível;
- cancelamento/falha antes da primeira publicação sem `current`, launcher ou configuração
  parcial; Antigravity escolhido persistido como desabilitado com aviso;
- promoção transacional com falha injetada em cada `mv`, hashes e inventário da release,
  modos e rollback preservando `current`, releases preexistentes e launchers funcionais;
  após cada falha, executar ambas as launchers e verificar que continuam funcionais;
- lint de Bash com `shellcheck` e validação de JSON com `jq`.

Os testes devem ser determinísticos, independentes e executáveis por um único comando do
projeto, com fixtures versionadas no repositório.
