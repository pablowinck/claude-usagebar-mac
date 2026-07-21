---
adr: 0002
titulo: Usar ai-usagebar para limites OpenAI Codex
status: Substituída
data: 2026-07-20
tags: [infra]
superseded_by: 0004
---

# Usar ai-usagebar para limites OpenAI Codex

## Contexto

O suporte experimental aos limites do OpenAI Codex precisava de uma origem local
para OAuth, cache e janelas de uso, sem criar um conector externo. O executável
`openai-codex-usage` não existe e não seria instalado.

## Decisão

Usar `ai-usagebar --vendor openai`. O motor já instalado suporta o OAuth local do
Codex, cache e as janelas de 5h e 7d com seus resets. O plugin não lê tokens ou
cookies e não chama endpoint.

A adaptação deve validar estritamente `.text`, removendo Pango e exigindo os oito
campos do formato; `tooltip` não é confiável e nunca será usado. O motor pode
retornar exit 0 em caso de erro, portanto texto inválido deve produzir erro seguro
com instrução `codex login`.

OpenAI permanece experimental e desabilitado por padrão. O instalador deve usar
uma versão compatível fixa do motor, nunca `HEAD` mutável.

## Consequências

Os testes usam fixture e fake nomeado de `ai-usagebar`, sem rede, credenciais ou
acesso a endpoints. A integração reutiliza o cache e o OAuth local do motor, mas
precisa manter validação rigorosa e mensagens seguras para distinguir sucesso de
um exit 0 com payload inválido.
