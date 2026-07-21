---
adr: 0003
titulo: Uma barra SwiftBar por provedor
status: Aceita
data: 2026-07-20
tags: [frontend, infra]
---

# Uma barra SwiftBar por provedor

## Contexto

Um header SwiftBar só suporta uma imagem, mas o produto exige logos reais por
provider. Compor vários providers em um único header impediria representar cada
logo corretamente.

## Decisão

Instalar uma wrapper `.5m.sh` por provider. Cada wrapper chama o core com seu
provider, usa um único logo e exibe somente o uso crítico daquele provider.

## Consequências

Claude e OpenAI/Codex terão scripts separados. Providers desabilitados mantêm
suas wrappers instaladas, mas não imprimem item. Cada wrapper consulta somente
seu provider, evitando chamadas duplicadas a outros motores.
