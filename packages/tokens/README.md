# Design system — "Estúdio Acústico Analógico-Digital"

Uma fonte de verdade (`tokens.json`) generate artefatos para as quatro pontas do
produto: PC (Tauri/React), Android (Compose), iOS (SwiftUI) e a página de
GitHub Pages.

```bash
node packages/tokens/build-tokens.mjs           # regenera
node packages/tokens/build-tokens.mjs --check   # falha se estiver desatualizado
```

## Saídas

| Arquivo | Consumidor |
|---|---|
| `dist/tokens.css` | `pc/src/index.css` (import) e `web/src/styles.css` (import) |
| `mobile/app/src/main/java/com/micshare/ui/theme/Tokens.kt` | `MsColor` / `MsSpace` / `MsRadius` / `MsType` |
| `ios/Sources/Micshare/UI/Tokens.swift` | `MsColor` / `MsSpace` / `MsRadius` / `MsType` |

Os arquivos gerados são versionados: o build do Android e do iOS não depende do
Node. O CI roda `tokens:check` para barrar drift.

## Regras da paleta

- **Superfícies** dark-first e quentes: `#0E100F` (fundo), `#161918` (superfície),
  borda hairline `rgba(235,232,224,0.09)`.
- **Texto**: `#EBE8E0` (primário), `#9A968C` (secundário).
- **Acento funcional único** — cobre/âmbar `#E07A38` (live, ganho, atenção),
  sálvia `#6FA385` (link UDP estável), vermelho seco `#C94A38` (clip, dropouts).
  Não existe azul, roxo nem gradiente: cor aqui carrega significado.
- **Tipografia**: sans geométrica na UI, monoespaçada com `tabular-nums` em
  `ms`, jitter, sequência e portas (`41234`, `41235`, `41236`).

## O que **não** vive aqui

As constantes do protocolo (`41234`/`41235`/`41236`, header de 16 bytes,
`0x4D53`) têm dono no código — `pc/src-tauri/src/protocol/`,
`mobile/app/src/main/java/com/micshare/protocol/` e `ios/MicshareWire/`.
Copiar número de porta para o design system é exatamente como as cópias
divergem e o console passa a mentir.
