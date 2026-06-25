# Contribuindo

Obrigado pelo interesse! Este projeto é pequeno e de propósito único: a camada de menu bar
(SwiftBar) sobre o [`ai-usagebar`](https://github.com/akitaonrails/ai-usagebar). Mantê-lo
simples é uma feature.

## Escopo — o que pertence aqui (e o que não)

- **Pertence:** o plugin SwiftBar (`claude-usage.5m.sh`), o instalador (`install.sh`), os testes
  e a documentação.
- **Não pertence:** mudanças em como o uso é obtido/calculado. Isso é trabalho do **motor**
  (`ai-usagebar`, em Rust). Se o ideal seria o motor expor os números de outro jeito
  (ex.: um JSON cru sem markup), abra um PR/issue **no repositório do Akita**, não aqui.

## Pré-requisitos de desenvolvimento

- `bash` e `jq` (já vêm no macOS / via Homebrew).
- `shellcheck` (`brew install shellcheck`) — o lint é obrigatório.
- Opcional, só para testar contra dados reais: Rust + `ai-usagebar`
  (`cargo install --git https://github.com/akitaonrails/ai-usagebar`).

## Rodando os testes

A suíte é de caixa-preta e **não acessa a rede** — ela injeta JSON de exemplo no plugin:

```bash
bash tests/run.sh
```

Cada cenário vive em `tests/fixtures/*.json` e é injetado via `CLAUDE_USAGE_FIXTURE`. Os
binários externos são resolvidos por `AI_USAGEBAR_BIN` / `JQ_BIN`, então dá para simular
"motor ausente" sem desinstalar nada.

Antes de abrir PR:

```bash
bash tests/run.sh                          # deve terminar com "0 fail"
shellcheck claude-usage.5m.sh install.sh tests/run.sh   # deve sair limpo
```

## Fluxo de mudança (TDD)

Toda mudança de comportamento começa por um teste:

1. Adicione/edite um fixture em `tests/fixtures/` representando a entrada real.
2. Adicione o `assert_contains` / `assert_absent` correspondente em `tests/run.sh`.
3. Rode `bash tests/run.sh` e **veja falhar** (RED).
4. Implemente o mínimo em `claude-usage.5m.sh` para passar (GREEN).
5. Rode os testes e o shellcheck.

Bug fix ganha teste de regressão. Se você descobriu o caso validando contra dados reais,
traduza-o num fixture — foi assim que pegamos o markup Pango e o cifrão duplicado.

## Testando contra dados reais

```bash
export PATH="$HOME/.cargo/bin:$PATH"
bash claude-usage.5m.sh            # roda o motor de verdade (precisa de login no Claude Code)
```

Sem token no Keychain a barra mostra `⚪ –`; sem o motor/jq, `⚪ setup`. Esses estados
degradados são intencionais — não os quebre.

## Estilo

- Bash com `set -uo pipefail`. Funções curtas e com um propósito.
- Sem novas dependências além de `bash`, `jq`, `sed` e coreutils — a graça é ser leve.
- Thresholds de cor e nomes de binário ficam em variáveis no topo do script; não espalhe.
- `shellcheck` limpo (use `# shellcheck disable=SCxxxx` só com justificativa em comentário).

## Commits e PR

- Título no formato `<tipo>: <descrição curta>` — `feat`, `fix`, `test`, `docs`, `chore`, `style`.
- Cada commit deve passar os testes e o shellcheck.
- No PR, descreva o cenário coberto e cole a saída de `tests/run.sh`.

Para o contexto técnico que um agente de IA precisa antes de editar, veja [`AGENTS.md`](AGENTS.md).
