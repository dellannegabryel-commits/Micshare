# Como contribuir com o Micshare

O Micshare é pequeno de propósito: microfone P2P na LAN, sem nuvem e sem relay.
Contribuições são bem-vindas — issues com passos de reprodução, correções de
documentação, testes e mudanças no protocolo (com cuidado extra).

## Antes de abrir um PR

1. **Leia o contrato do protocolo.** O header de 16 bytes, as portas
   (`41234`, `41235`, `41236`) e a geometria de frames de 10 ms estão em
   [`docs/arquitetura.md`](docs/arquitetura.md) e têm espelho em três lugares:
   `pc/src-tauri/src/protocol/`, `mobile/app/src/main/java/com/micshare/protocol/`
   e `ios/MicshareWire/`. Mudança de protocolo exige atualizar os três e o
   `docs/arquitetura.md` no mesmo PR.
2. **Rode os checks do seu alvo** (ver abaixo). O CI roda todos em push e pull
   request; o que não passa no CI não entra.
3. **Commits pequenos e semânticos** (`fix(pc): …`, `feat(mobile): …`,
   `docs: …`). Sem reescrever histórico de branch publicado.

## Checks locais

| Alvo | Comando |
|---|---|
| PC — backend | `cd pc/src-tauri && cargo test` (e `cargo fmt --check` + `cargo clippy --all-targets -- -D warnings`) |
| PC — frontend | `npm run typecheck` · `npm --prefix pc run build` · `npm --prefix pc run test` |
| Design system | `npm run tokens:build` depois de editar `packages/tokens/tokens.json`; `npm run tokens:check` confere |
| Página (GitHub Pages) | `npm --prefix web ci` · `npm --prefix web run build` |
| Android | `cd mobile && ./gradlew :app:test` · `./gradlew :app:externalNativeBuildDebug` |
| iOS — contrato do wire | `cd ios && swift package describe` · `cd ios/wire-tests && swift test` |

**Regra do design system:** ninguém edita `packages/tokens/dist/tokens.css`,
`mobile/.../ui/theme/Tokens.kt` ou `ios/.../UI/Tokens.swift` à mão. Eles são
gerados por `packages/tokens/build-tokens.mjs` a partir de `tokens.json`.

## O que não entra

- **Segredos** (keystore, tokens, senhas): `SECURITY.md` e
  [`docs/operacao-segredos.md`](docs/operacao-segredos.md) explicam onde ficam.
  O CI varre o histórico inteiro com gitleaks a cada push.
- **Artefatos de build** (`target/`, `dist/`, APKs, `.gradle/`): o `.gitignore`
  cobre o que é regenerável. Exceção: os arquivos gerados do design system e o
  `web/package-lock.json`, que são versionados de propósito.
- **Mudança de protocolo sem atualizar os três clientes** e o `docs/arquitetura.md`.

## Encontrando um problema

- **Bug, dúvida de uso ou falha no aparelho:** abra uma issue pelo template de
  [bug report](.github/ISSUE_TEMPLATE/bug_report.yml). Inclua plataforma, versão
  e passos de reprodução. Se for um dispositivo de áudio, diga qual cabo virtual
  está instalado (VB-Cable, PipeWire, BlackHole).
- **Vulnerabilidade:** **não** abra issue pública. Use o
  [`SECURITY.md`](SECURITY.md) (GitHub Security Advisories, privado).
- **Latência / qualidade de áudio:** o roteiro de medição está em
  [`docs/latencia.md`](docs/latencia.md). Números sem método de medição são
  tratados como estimativa.

## Estrutura de um bom PR

O template de PR está em
[`.github/pull_request_template.md`](.github/pull_request_template.md). Em
resumo: o que muda, como foi validado de verdade (marque só o que rodou), se o
protocolo mudou, e o `CHANGELOG.md` atualizado quando a mudança é visível para
quem usa.

## Licença

Ao contribuir, você concorda que o código entra sob a licença [MIT](LICENSE).
