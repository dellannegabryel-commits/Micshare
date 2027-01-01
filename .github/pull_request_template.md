## O que muda

<!-- Uma ou duas frases. -->

## Como foi validado

<!--
Marque só o que rodou de verdade. Os checks abaixo são os mesmos do CI
(.github/workflows/ci.yml) — ver CONTRIBUTING.md.
-->

- [ ] `npm run typecheck` (PC)
- [ ] `npm run tokens:check` (design system em dia)
- [ ] `npm --prefix pc run test` (redação do diagnóstico)
- [ ] `npm --prefix pc run build` (frontend do PC)
- [ ] `npm --prefix web ci && npm --prefix web run build` (página)
- [ ] `cd pc/src-tauri && cargo fmt --check && cargo clippy --all-targets -- -D warnings && cargo test`
- [ ] `cd mobile && ./gradlew :app:test`
- [ ] `cd mobile && ./gradlew :app:externalNativeBuildDebug` (CMake/NDK)
- [ ] `cd ios && swift package describe && cd wire-tests && swift test`
- [ ] Hardware: rodou no aparelho (Android/iOS) e no PC

## Impacto no protocolo

<!--
O header de 16 bytes, o JSON de controle, as portas 41234/41235/41236 ou a
geometria dos frames de 10 ms mudaram? Se sim, atualize `docs/arquitetura.md` §3,
os três clientes (Rust, Android, MicshareWire) e o `CHANGELOG.md`.
-->

## Checklist

- [ ] `CHANGELOG.md` atualizado em `[Unreleased]` (mudança visível para quem usa ou para quem builda)
- [ ] Docs atualizados (`README.md`, `docs/`, `ios/README.md`)
- [ ] Tokens gerados não foram editados à mão (rodou `npm run tokens:build` se `tokens.json` mudou)
- [ ] Sem segredo, path absoluto ou e-mail pessoal no diff
