---
adr: 0004
titulo: Corrigir contrato OpenAI Codex
status: Aceita
data: 2026-07-20
tags: [infra]
supersedes: [0002]
---

# Corrigir contrato OpenAI Codex

## Contexto

O vendor OpenAI do ai-usagebar v0.7.2 não usa oito campos. O contrato correto
precisa refletir os placeholders reais do motor, sem campos fictícios.

## Decisão

Usar exatamente estes cinco placeholders:

```text
{oai_session_pct};{oai_weekly_pct};{oai_session_reset};{oai_weekly_reset};{oai_credit_balance}
```

O adaptador continua responsável por validar `.text`, Pango e erros de exit 0,
mantendo OAuth local do Codex, cache, segurança e as janelas 5h/7d.

## Consequências

Fixtures, fakes, documentação e validação devem rejeitar o formato fictício de oito
campos e aceitar somente o contrato de cinco placeholders do vendor OpenAI em
`ai-usagebar` v0.7.2.
