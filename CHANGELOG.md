# Release Notes

## [Unreleased]

## [0.7.0] - 2026-12-31

### Added

- **Página do GitHub Pages** (`web/`, Vite + TypeScript sem framework): ficha técnica com hero assimétrico e downloads, simulador de latência/jitter buffer e header de 16 bytes, diagrama de 4 etapas, comparativo LAN vs. nuvem/Bluetooth (ordem de grandeza, marcado como estimativa) e "Estado Real" com matriz de drivers e firewall em 3 passos. Deploy em `.github/workflows/pages.yml` (push na `main`), com os tokens do design system
- **Design system "Estúdio Acústico Analógico-Digital"** (`packages/tokens/`): uma fonte de verdade (`tokens.json`) com cor, tipografia, espaçamento e raio, e um gerador sem dependências que emite CSS (PC e página), Kotlin (Compose) e Swift (SwiftUI). Os artefatos são versionados — o build mobile não depende do Node — e o CI roda `npm run tokens:check` para barrar drift
- **Console de Mesa** (PC): top bar de 44 px (host LAN, IP, seletor do sink virtual, beacon `:41234`, bandeja e mini-strip), medidor horizontal de pico/RMS com peak hold e marcas em dBFS, faixa única de telemetria (RTT, jitter buffer, perda, formato do PCM) e coluna de entorno com dispositivos conectados, autoteste de loopback e cópia do diagnóstico
- **Medidor de nível real no PC** (`audio/level.rs`): pico, RMS e peak hold em dBFS, medidos no ingest depois do ganho remoto, publicados no evento `meter-level` a 25 Hz. O medidor mostra o que sai no cabo virtual, não o que o celular mandou
- **Comandos novos do Tauri**: `get_host_info` (nome, IP e as três portas), `get_level`, `kick_session` (expulsa a sessão e barra o IP de reconectar até o PC reiniciar) e `run_loopback_test` (autoteste header → PCM → ganho → medidor, sem depender de hardware)
- **Ícone de bandeja** (`tray.rs`): o console continua acessível — e parável — com a janela fechada
- **Relatório de diagnóstico com redaction**: nome e IP do PC e IPs dos celulares ficam ocultos por padrão; `pc/scripts/diagnostics-check.mjs` faz o check da redaction no CI
- **`capabilities/default.json`**: o console passa a ter `core:default`, que é o que permite ao frontend ouvir os eventos do backend
- **LICENSE (MIT) na raiz** e `THIRD_PARTY_NOTICES.md` com o aviso BSD-3-Clause do libopus 1.6.1 vendorizado e as licenças das dependências diretas de Rust/npm/Android/iOS. O repositório não tinha licença declarada em nenhum manifesto
- **`SECURITY.md`**: política de reporte (GitHub Security Advisories), versão suportada e o modelo de ameaça do Micshare — o que o app garante (allowlist de IP, validação estrita do pacote, limite de 1 KB no WebSocket) e o que ele explicitamente não garante (sem criptografia, sem PIN, sem login na UI do PC)
- **`docs/operacao-segredos.md`**: runbook de rotação e de limpeza de histórico com `git-filter-repo`, com os comandos exatos para os quatro casos (valor literal em todo o histórico, arquivo específico, commit específico, remoção de vendorizado grande)
- **Job `secrets` no CI**: varredura de segredos com gitleaks sobre o histórico inteiro, a cada push e pull_request
- **`dependabot.yml`** para os quatro ecossistemas (npm, cargo, gradle, github-actions) e template de pull request

### Changed

- **PC: a UI saiu do glassmorphism de SaaS** (cards soltos, azul-claro, gradientes) para o layout de bancada — superfícies dark quentes, borda hairline de 1 px, tipografia densa e números monoespaçados com `tabular-nums` em `ms`, jitter, sequência e portas
- **iOS: o contrato do wire virou um pacote compartilhado** (`ios/MicshareWire/`). Havia duas cópias idênticas do código, mantidas em sincronia por `scripts/check-ios-wire-sync.mjs`; agora o app e os testes consomem o mesmo módulo, e o script saiu. O que o `swift test` verifica no Linux é literalmente o que roda no iPhone
- **CI**: `ci.yml` passa a usar as mesmas versões das actions que o `release.yml` já usava — todas em Node 24 (`checkout@v7`, `setup-node@v7`, `setup-java@v6`, `cache@v6`, `setup-android@v4`, `gitleaks-action@v3`). A versão anterior rodava em Node 20, que o GitHub já descontinuou nos runners
- **`.gitattributes`**: `* text=auto eol=lf` em vez de só o `gradlew`. O índice já era 100% LF, mas um checkout no Windows (core.autocrlf) reintroduzia CRLF nos scripts
- **`docs/`**: nomes em ASCII/kebab-case (`briefing-original.md`) e documentos já concluídos movidos para `docs/archive/` (resultado da sprint 1, plano de correções do painel de controle)
- **Lockfiles**: `pnpm-lock.yaml` e `pnpm-workspace.yaml` removidos. O npm é o package manager oficial (README, CI, `set-version.mjs`) e os dois lockfiles já divergiam
- **Dependências atualizadas** (PRs do Dependabot revisados): `tauri` 2.12.5 → 2.13.1 (crate e CLI juntos, para não deixar a CLI defasada em relação ao crate), `@tauri-apps/plugin-store` 2.5.0 → 2.5.1, `@tauri-apps/cli` 2.12.4 → 2.13.1, `lucide-react` 0.447 → 1.96.0, `tailwind-merge` 2.6.1 → 3.7.3, `serde` 1.0.229 → 1.0.230, `serde_json` 1.0.154 → 1.0.157, `if-addrs` 0.15 → 0.16

### Fixed

- **`scripts/set-version.mjs` não conhecia a página**: `web/package.json`, `web/package-lock.json` e o `Micshare v…` do `web/index.html` ficavam presos na versão anterior. Agora entram na mesma verificação (`--check 0.7.0` cobre os três)
- **`scripts/set-version.mjs`** sincronizava só duas das três versões do `package-lock.json` (a do topo e a de `packages[""]`), deixando `packages.pc` para trás — o lockfile ficava com a versão antiga do workspace. O `--check` também não pegava a divergência. Agora os três têm de concordar
- **O job Node do CI não buildava o frontend**: rodava só `tsc --noEmit`, que não vê CSS. O PR do Tailwind v4 passou no CI e quebrou o `vite build` — a quebra só apareceria no release. O job agora roda `npm --prefix pc run build` também

### Removed

- `scripts/check-ios-wire-sync.mjs` (o step do CI que o chamava também saiu): não há mais duas cópias para comparar
- Ícones órfãos em `pc/src-tauri/` (`32x32.png`, `128x128.png`, `128x128@2x.png`, `icon.ico`): cópias do scaffold inicial — o `tauri.conf.json` aponta só para `icons/` e o `generate-icons.py` só escreve em `icons/`
- `ios/ContentView.swift` e `ios/MicshareApp.swift`: scaffold "Hello, world!" do xtool, fora de `Sources/` e portanto nunca compilados

## [0.6.0]

### Added

- **Codec Opus fim a fim** (fase 8): 48 kHz mono, 10 ms por pacote, 24 kbit/s, `OPUS_APPLICATION_VOIP`, complexidade 5. Medido no `lossy_client`: 38,6 kbit/s no ar contra 784 kbit/s do PCM, com jitter buffer, PLC e geometria de frames intactos
- **PC**: decoder libopus no ingest (`pc/src-tauri/src/audio/codec.rs`), um decoder por IP, autoteste na subida do servidor (codifica, decodifica e exige 480 amostras com energia real), célula de codec por sessão com `generation`, comando `set_codec` e `CodecSelector` na UI que lista só o que foi provado
- **Android**: libopus 1.6.1 vendorizado em `mobile/third_party/opus` (com `UPSTREAM.md`, tag e sha256) compilado pelo NDK via `opus_jni.c` (quatro exports, zero alocação, zero referência global), `OpusPacket` (parser de TOC) e `CodecPlanner` puros e testados na JVM, `CodecProbe` que codifica 50 frames sintéticos antes de oferecer Opus, e seletor de codec no `AudioInputSection`
- **iOS**: encoder nativo da Apple via `AVAudioConverter`/`kAudioFormatOpus` (nenhum C vendorizado, `Package.swift` intacto), probe com round-trip e `Picker` de codec no `SessionView`
- **Negociação**: `hello.codecs` (lista comprovada, `#[serde(default)]`), mensagem `codec` para re-negociação a quente, códigos `codec_unavailable` e `decoder_failed`, e `welcome.codec` vinculante em todos os clientes
- **Métricas**: `malformed`, `wrongCodec`, `decodeErrors` e `codecTransitions` no `JitterMetrics`, visíveis em `ServerStats`, no `stats` do celular e na UI
- **CI**: `cmake` no job Rust, NDK + CMake e `:app:externalNativeBuildDebug` no job Android, job `ios` com os testes do wire e o guard de sincronia, prebuild do libopus no job Windows do release
- **Teste de interop**: `pc/src-tauri/tests/fixtures/opus-jni-10ms.bin`, pacote produzido pelo caminho JNI do Android e decodificado pelo PC (`opus_decodifica_o_fixture_vindo_do_jni_android`)

### Changed

- `cargo run --example lossy_client` ganhou `--codec pcm16|opus` (PCM continua o padrão) e passa a reportar kbit/s
- O seletor de codec não lista Opus como opção desabilitada quando ele falha no probe: a opção some, e o motivo aparece escrito

### Fixed

- Byte de codec fora de `{0,1}` caía silenciosamente em PCM — agora é `FrameError::BadCodec`, e o descarte é contabilizado
- Byte de canais nunca era validado no receptor — agora `channels == 1` é exigido no `decode`
- `nativeClose` duplo no JNI era double-free (o C recebe o ponteiro por valor); a idempotência passou a ser do Kotlin, que zera o handle antes de liberar

## [0.5.0]

### Added

- AEC/NS no celular com seletor de microfone (efeitos do app só na fonte `MIC`; `VOICE_COMMUNICATION` fica com o HAL, `UNPROCESSED` continua raw)
- Leitura de `AudioRecord` sem zero-fill: leitura parcial vira carry e o buffer é dimensionado pelo `getMinBufferSize` do dispositivo
- Mute/volume do celular aplicados no PC de verdade (`RemoteGain` no ingest) e `welcome` carregando `muted`/`volume` para o celular ressincronizar o slider
- Latência de rede instrumentada: `ping`/`pong` do celular publicam o offset de relógio e o PC mede `capture → chegada`, com mediana e p95 em `stats` (`latencyMs`, `latencyP95Ms`)
- Medição acústica com bipe de teste no app e `scripts/onset-diff.py` para comparar o onset das duas trilhas
- Simulador de rede ruim `pc/src-tauri/examples/lossy_client.rs` (`--drop-pct`, `--jitter-ms`, `--count`) para validar PLC/fade
- CI em push e pull_request (`.github/workflows/ci.yml`: rust, node e android)

### Changed

- Jitter buffer com alvo adaptativo pelo p95 dos deltas de `capture_ts` (janela de 100 frames, 2–8 frames; outliers acima de 4× o frame descartados)
- Áudio UDP restrito ao IP com sessão de controle ativa (allowlist de IP) no lugar do pareamento por código de 6 dígitos
- `capture_ts` do celular passou a ser monotônico (`SystemClock.elapsedRealtime`)
- Documentação e CHANGELOG sincronizados com o código (v0.5.0)

### Fixed

- PLC limitado com fade (máx. 3 frames, rampa de 64 amostras) — elimina os cliques audíveis de pacote perdido
- Sequência u32 sem overflow: o wrap de `seq` é desenrolado no PC e a sessão que recomeça a contagem não deixa o áudio mudo
- Relógio de captura sem salto: `capture_ts` monotônico e deltas acima de 4× o frame descartados como outlier

### Removed

- Pacote TypeScript `protocol/` — o protocolo vive só no Rust (`pc/src-tauri/src/protocol`)
