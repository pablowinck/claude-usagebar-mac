---
adr: 0001
titulo: Registrar decisões de arquitetura
status: Proposta
data: 2026-07-20
tags: [processo]
---

# Registrar decisões de arquitetura

## Contexto

Decisões técnicas relevantes precisam permanecer rastreáveis e separadas da
documentação operacional do projeto.

## Decisão

Registrar decisões relevantes em ADRs numerados, imutáveis e indexados em
`docs/adr/`, usando o formato enxuto com frontmatter de identificação, status,
data e tags.

## Consequências

As decisões passam a ter histórico consultável. Mudanças de rumo exigem um novo
ADR que substitua o anterior, evitando reescrever decisões já registradas.
