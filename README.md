# Micshare

O celular vira microfone do PC pela rede local: áudio entre aparelho e PC por
UDP unicast na sua própria LAN, sem nuvem, sem relay e sem conta. O PC escreve
num cabo virtual de áudio e o Discord, o OBS ou o jogo enxergam um microfone
comum.

![Fluxo do sinal: Mic 10 ms, UDP :41235, jitter buffer, sink virtual](docs/diagrama-fluxo.svg)

- **PC:** Rust + Tauri 2, frontend React 18 + Vite + Tailwind 3. Gera MSI e NSIS no Windows.
- **Android:** Kotlin + Jetpack Compose, captura por `AudioRecord`, envio por `DatagramSocket`, controle por WebSocket (Ktor).
- **iOS:** Swift/SwiftUI (build por [xtool](ios/README.md)), com o contrato do wire num pacote compartilhado (`ios/MicshareWire/`).
- **Áudio:** PCM s16le, 48 kHz mono, frames de 10 ms (480 amostras / 960 B), um datagrama UDP por frame. Opus de 10 ms é opcional e negociado.
- **Latência:** alvo < 150 ms ponta a ponta. Medida por software no PC (`ping`/`pong` → `capture → chegada`, mediana e p95) e por bipe de teste (`scripts/onset-diff.py`) para a medição acústica.

Página do projeto (ficha técnica, simulador e estado real):
[**dellannegabryel-commits.github.io/Micshare**](https://dellannegabryel-commits.github.io/Micshare/)

## Quickstart

### 1. PC (Windows)

1. Instale o [VB-Cable](https://vb-audio.com/Cable/) (precisa de administrador e de reiniciar o Windows). Sem o cabo virtual o sistema não expõe o áudio como microfone.
2. Instale o `Micshare-<versão>_x64.msi` (ou o `setup.exe` NSIS) da [última release](https://github.com/dellannegabryel-commits/Micshare/releases/latest). O servidor sobe sozinho no launch — descoberta em `:41234`, controle em `:41236`, áudio em `:41235`.
3. No **Console de Mesa**, confira a saída: o app prefere o `CABLE Input` automaticamente. O medidor hero deve reagir quando o celular transmitir.
4. No Discord/OBS/Zoom, escolha **`CABLE Output`** como microfone.

Linux e macOS rodam a partir do código (`npm --prefix pc run tauri:dev`); o release do CI gera os instaladores Windows. No Linux o par do cabo virtual é um `module-null-sink` do PipeWire; no macOS, o BlackHole (não verificado neste ambiente — ver *Estado real*).

### 2. Android

1. Instale o `Micshare-<versão>.apk` da [última release](https://github.com/dellannegabryel-commits/Micshare/releases/latest) (minSdk 23 / Android 6.0+).
2. Abra o app — o **Transmissor de Bolso** escuta o beacon `:41234` e lista o PC na rede.
3. Toque em **CONECTAR** no PC e depois em **GO LIVE** / **MUTED**. A captura roda num serviço de foreground com notificação persistente; a gaveta inferior tem ganho, microfone, fonte (com AEC/NS em `MIC`) e keep-awake.
4. Se o controle `:41236` cair, o áudio `:41235` continua saindo e o app avisa — o celular só sabe que emite, não que o PC recebe.

### 3. iOS

Não há IPA assinado distribuído. O build é por [xtool](ios/README.md) e exige Mac/iPhone para o alvo do app; o contrato do wire roda em qualquer sistema:

```bash
cd ios/wire-tests && swift test
```

## Estado real & limitações

### Funciona hoje

- **Áudio P2P na LAN:** captura, frames de 10 ms, jitter buffer adaptativo (alvo pelo p95, 2–8 frames), PLC com fade limitado a 3 frames e saída por `cpal` (WASAPI no Windows).
- **Descoberta e controle:** beacon UDP 1 Hz em `:41234` com probe unicast de fallback; WebSocket JSON em `:41236` com `hello`/`welcome`, mute, volume, codec e `stats` a 1 Hz.
- **Console de Mesa (PC):** medidor de nível real (pico/RMS/peak hold em dBFS, evento a 25 Hz), telemetria, dispositivos conectados com expulsão, autoteste de loopback interno, diagnóstico com redação e bandeja do sistema.
- **Transmissor de Bolso (Android e iOS):** tela única com anel reativo de 10 ms, botão GO LIVE/MUTED com haptics distintos e gaveta com ganho, entrada e efeitos.
- **Design system:** `packages/tokens/tokens.json` gera CSS (PC e página), Kotlin e Swift; `npm run tokens:check` barra drift no CI.
- **CI:** Rust (fmt, clippy, test), Node (typecheck, tokens, build do PC e da página), Android (testes unitários) e iOS (contrato do wire) + gitleaks em todo o push e pull request. A versão do PC, do Android e da página sai de `scripts/set-version.mjs`.

### Depende de driver, assinatura ou hardware

| Item | Situação |
|---|---|
| VB-Cable no Windows | Exige instalar o driver e reiniciar; sem ele não há como o áudio virar microfone do sistema |
| PipeWire no Linux / BlackHole no macOS | O par `module-null-sink` / `pw-loopback` é o caminho esperado, mas **não foi exercitado** neste ambiente |
| Assinatura Android | O build de release usa a keystore de debug quando os segredos do CI não estão configurados — instala, mas não é distribuível |
| App iOS | O alvo do app não compila no Linux (AVFoundation/Network); só o wire é testado no CI. Sem IPA assinado |
| Medição acústica (Método A) | O bipe de teste e o `scripts/onset-diff.py` estão prontos, mas a execução é manual e exige hardware |
| Gate de hardware do Opus | Opus só aparece no seletor depois que o aparelho e o PC provam o codec — PCM é o piso |
| Firewall | O Windows pode pedir permissão para UDP `41234`/`41235` e TCP `41236`; AP isolation em rede corporativa/guest bloqueia descoberta e áudio |

### Limitações conhecidas

- **Sem criptografia.** O áudio trafega em claro na LAN — quem estiver na mesma rede com sniffing consegue ouvir (`docs/arquitetura.md` §10).
- **Sem pareamento real.** Não existe código de 6 dígitos: o controle de acesso é a **allowlist de IP** — o áudio UDP só é aceito do IP que tem sessão de controle ativa. Um celular expulso pelo console fica barrado até o PC reiniciar.
- **Depende do cabo virtual** instalado no PC para que o sistema enxergue um microfone.
- **Isolamento de cliente** em AP corporativo/guest impede a descoberta e costuma bloquear o áudio. O celular não tem entrada de IP manual — se o beacon e o probe unicast não passarem, a rede precisa liberar broadcast.
- **Tauri 2**, não 3: o reposicionamento do briefing para a linha 3.x não foi feito.

## Releases

Baixe os artefatos em [github.com/dellannegabryel-commits/Micshare/releases](https://github.com/dellannegabryel-commits/Micshare/releases).

| Artefato | Plataforma |
|---|---|
| `Micshare-<versão>.apk` | Android (minSdk 23 / Android 6.0+) |
| `Micshare-<versão>_x64-setup.exe` | Windows (NSIS) |
| `Micshare-<versão>_x64.msi` | Windows (MSI) |

O CI (`.github/workflows/release.yml`) compila APK, MSI e NSIS a cada tag `v*.*.*` e anexa os três artefatos na release. A versão atual é `0.7.0`; a última release publicada está em [releases/latest](https://github.com/dellannegabryel-commits/Micshare/releases/latest).

### Publicar uma release

1. Sincronize a versão em todos os manifests (uma fonte de verdade):

   ```bash
   node scripts/set-version.mjs 0.7.0
   node scripts/set-version.mjs --check 0.7.0   # só verifica
   ```

   O script atualiza `Cargo.toml` (somente a seção `[package]`), `Cargo.lock`,
   `tauri.conf.json`, `pc/package.json`, `package.json`, `package-lock.json`,
   `mobile/app/build.gradle.kts` (`versionName` + `versionCode`) e a página
   (`web/package.json`, `web/package-lock.json` e o `Micshare v…` do
   `web/index.html`).

2. Faça o merge para a `main` e crie a tag:

   ```bash
   git tag -a v0.7.0 -m "Micshare v0.7.0"
   git push origin main v0.7.0
   ```

   O CI só publica se a release da tag **ainda não existir** — se já existir,
   ele apenas gera os artefatos e não altera nada no GitHub. O push na `main`
   também dispara o deploy do GitHub Pages (`.github/workflows/pages.yml`).

3. Para testar o pipeline sem publicar nada: **Actions → Release → Run
   workflow**, com `publish` desmarcado (dry-run: gera os artefatos, não cria
   a release).

## Protocolo

Três canais independentes, cada um com a garantia que precisa:

| Canal | Porta | Formato | Uso |
|---|---|---|---|
| Descoberta | UDP 41234 | JSON (beacon ≤ 200 B) | PC anuncia a 1 Hz; celular escuta. Fallback: celular envia `{"t":"probe"}` e o PC responde em unicast |
| Áudio | UDP 41235 | header binário 16 B + PCM s16le | Um datagrama por frame de 10 ms. Só é aceito do IP com sessão de controle ativa (allowlist de IP) |
| Controle | WS 41236 | JSON | Handshake `hello` → `welcome` (traz `muted`/`volume` do PC), mute/volume, `bye`, `stats` a 1 Hz (com `latencyMs` e `latencyP95Ms`) |

**Header de áudio** — 16 bytes big-endian (`docs/arquitetura.md` §3.2):

| Offset | Tam. | Campo | Notas |
|---|---|---|---|
| 0 | 2 | `magic` | `0x4D53` ("MS") — descarta pacote de outra app |
| 2 | 1 | `version` | `1` |
| 3 | 1 | `flags` | bit0 = SILENCE, bit1 = MUTED |
| 4 | 4 | `seq` | u32, +1 por frame (o wrap de u32 é desenrolado no PC) |
| 8 | 4 | `capture_ts` | u32, ms do relógio **monotônico** do celular (`SystemClock.elapsedRealtime`) |
| 12 | 2 | `payload_len` | u16, validado contra o datagrama |
| 14 | 1 | `channels` | `1` (mono) |
| 15 | 1 | `codec` | `0` = PCM s16le, `1` = Opus (10 ms por pacote) |

**Codec** (PCM e Opus): `hello.codec` é a preferência do cliente, `hello.codecs` é a lista de codecs que ele **comprovou** neste aparelho/build, e `welcome.codec` é a palavra final do PC — o celular codifica o que veio de lá, nunca o que pediu. Opus só é concedido se os três portões passarem: probe do cliente, autoteste do libopus no PC e allowlist do operador. Medido: **38,6 kbit/s** no ar com Opus (24 kbit/s de áudio + header de 16 B a 100 frames/s) contra **784 kbit/s** do PCM, com o jitter buffer, o PLC e a geometria de frames intactos.

```bash
cd pc/src-tauri && cargo run --example lossy_client -- --codec opus --drop-pct 20 --jitter-ms 30 --count 600
```

**Jitter buffer** (PC): `BTreeMap` indexado pelo `seq` absoluto (`pc/src-tauri/src/audio/jitter.rs`), com alvo **adaptativo pelo p95** dos deltas de `capture_ts` numa janela de 100 frames (2–8 frames; deltas acima de 4× o frame são descartados como outlier), *fast-forward* quando a fila estoura e *flush* acima de 250 ms. É ele que transforma o jitter do Wi-Fi em áudio estável.

**PLC limitado com fade**: no máximo 3 frames (30 ms) de preenchimento por perda, com rampa linear de 64 amostras — fade-out 1→0 na cauda retida e fade-in 0→1 no frame retomado. Sem isso, cada pacote perdido virava um clique audível.

**Latência por software** (`pc/src-tauri/src/audio/latency.rs`): o celular mede o RTT com `ping`/`pong` e publica o offset entre os dois relógios; o PC mede `capture → chegada` de cada frame e publica mediana e p95 em `stats` (`latencyMs`, `latencyP95Ms`). Para a medição acústica (Método A) o app toca um bipe de teste e `scripts/onset-diff.py` compara o onset das duas trilhas.

## Desenvolvimento

Pré-requisitos: Node 24+ (é o que o CI usa), Rust 1.85+ (edition 2024), JDK 21, Android SDK 35, NDK r27 (`27.2.12479018`) e CMake 3.22.1 para o build nativo do Android (o app embute o libopus), e `cmake` para o build do PC (o crate `opus` compila o libopus junto).

### Raiz (monorepo)

```bash
npm ci
npm run typecheck            # tsc do PC
npm run tokens:check         # design system em dia (tokens.json -> CSS/Kotlin/Swift)
npm --prefix pc run test     # check da redação do relatório de diagnóstico
npm --prefix web ci          # dependências da página (Vite + TypeScript)
npm --prefix web run build   # bundle da página de GitHub Pages
```

### App do PC (Rust + Tauri 2)

```bash
npm --prefix pc install
npm --prefix pc run tauri:dev      # app completo em modo dev (frontend + Rust)
npm --prefix pc run build          # build do frontend (tsc + vite)
npm --prefix pc run tauri:build    # gera MSI + NSIS
```

Backend Rust isolado:

```bash
cd pc/src-tauri
cargo test                                    # unitários + integração
cargo run --example serve                     # servidor sem UI (beacon + controle + áudio)
cargo run --example devices                   # lista os dispositivos de saída
cargo run --example hot_swap                  # valida a troca de dispositivo + rollback
cargo run --example discovery_probe           # testa o probe unicast de descoberta
cargo run --example lossy_client -- --drop-pct 20 --jitter-ms 30 --count 200  # simula rede ruim (valida PLC/fade)
```

### App Android (Kotlin + Compose)

```bash
cd mobile
./gradlew :app:assembleDebug                  # APK de debug
./gradlew :app:installDebug                   # instala no dispositivo conectado
./gradlew :app:assembleRelease                # APK de release (assinado)
./gradlew :app:test                           # testes unitários (JVM)
./gradlew :app:externalNativeBuildDebug       # compila o libopus vendorizado (CMake/NDK)
```

### iOS (contrato do wire, roda no Linux)

```bash
cd ios && swift package describe              # resolve o manifesto do app
cd ios/wire-tests && swift test               # testes do contrato do wire
```

O build do app iOS exige Mac/iPhone — ver [`ios/README.md`](ios/README.md).

### Página de GitHub Pages

```bash
npm --prefix web run dev                      # preview local (Vite)
npm --prefix web run build                    # gera web/dist
```

O deploy é o `.github/workflows/pages.yml` (push na `main` ou `workflow_dispatch`).

## Stack

| Camada | Tecnologias |
|---|---|
| **PC — backend** | Rust 1.85 (edition 2024), Tauri 2.13, tokio, tokio-tungstenite, cpal 0.18, byteorder, serde, opus (libopus embutido) |
| **PC — frontend** | React 18, TypeScript, Vite 5, Tailwind 3, lucide-react, tauri-plugin-store (config persistida) |
| **Android** | Kotlin 1.9.24, Jetpack Compose (BOM 2024.08), Material 3, kotlinx-serialization, DataStore, Ktor 2.3 (WebSocket), Gradle 8.13, libopus 1.6.1 (NDK/JNI) |
| **iOS** | Swift 6, SwiftUI, AVAudioEngine, `kAudioFormatOpus`, MicshareWire (Foundation-only) |
| **Áudio (PC)** | cpal — WASAPI no Windows, CoreAudio no macOS, ALSA/PipeWire no Linux |
| **Áudio (Android)** | `AudioRecord` → frames PCM s16le de 10 ms; AEC/NS via `android.media.audiofx`; serviço de foreground tipo `microphone` |
| **Design system** | `packages/tokens/tokens.json` → CSS, Kotlin e Swift (gerador sem dependências) |

## Estrutura do repositório

```
Micshare/
├── packages/tokens/               # design system: tokens.json + gerador (CSS/Kotlin/Swift)
├── web/                           # página de GitHub Pages (Vite + TypeScript, sem framework)
├── pc/                            # Console de Mesa (Rust + Tauri 2)
│   ├── src/                       # React: TopBar, HeroMeter, TelemetryStrip, DeviceRail, DiagnosticsPanel...
│   └── src-tauri/
│       ├── src/
│       │   ├── audio/             # jitter.rs (BTreeMap + PLC/fade), sink.rs (cpal), latency.rs, level.rs (VU/PPM), resample.rs
│       │   ├── control/           # servidor WebSocket de controle (sessões, kick)
│       │   ├── discovery/         # beacon UDP (broadcast + probe unicast)
│       │   ├── protocol/          # header binário e mensagens de controle
│       │   ├── server.rs          # orquestração do MicshareServer
│       │   ├── commands.rs        # comandos Tauri expostos à UI
│       │   ├── tray.rs            # ícone de bandeja
│       │   └── state.rs           # AppState (ciclo de vida do servidor)
│       ├── capabilities/          # ACL do Tauri (core:default)
│       ├── examples/              # serve, devices, hot_swap, discovery_probe, lossy_client
│       ├── tauri.conf.json
│       └── Cargo.toml
├── mobile/                        # app cliente Android (Kotlin + Compose)
│   └── app/src/main/java/com/micshare/
│       ├── audio/                 # AudioCapture, AudioCaptureService, AudioEffects (AEC/NS), LevelMeter, OpusEncoder...
│       ├── network/               # AudioSender (UDP), ControlClient (WS), BeaconListener
│       ├── protocol/              # header e mensagens de controle (espelho do Rust)
│       ├── ui/                    # Compose: tela única "Transmissor de Bolso"
│       └── viewmodel/             # MainViewModel (descoberta → sessão → streaming)
├── ios/                           # app cliente iOS (Swift, build por xtool)
│   ├── MicshareWire/              # contrato do wire — módulo compartilhado, testável no Linux
│   ├── Sources/Micshare/          # Audio (AVAudioEngine + encoder Opus nativo), Network, Session, UI
│   └── wire-tests/                # testes do contrato do wire (rodam no Linux, sem Mac)
├── assets/
│   └── icon-source.png            # master do ícone (1024x1024) — fonte de todos os derivados
├── scripts/
│   ├── set-version.mjs            # sincroniza a versão em todos os manifests e na página
│   ├── generate-icons.py          # gera os ícones do Tauri e do Android a partir do master
│   ├── install-vbcable.ps1        # instala o driver do cabo virtual (Windows)
│   └── onset-diff.py              # mede o onset do bipe de teste (latência acústica)
├── docs/                          # arquitetura, roadmap, latência, runbooks, diagrama do fluxo
├── .github/workflows/ci.yml       # CI (rust + node + android + ios + gitleaks) em push e pull_request
├── .github/workflows/release.yml  # CI de release (APK + MSI + NSIS) por tag v*.*.*
├── .github/workflows/pages.yml    # deploy da página em push na main
├── LICENSE                        # MIT
├── SECURITY.md                    # política de reporte e modelo de ameaça
├── CONTRIBUTING.md                # como contribuir, rodar checks e abrir PR
└── package.json                   # workspace npm (pc)
```

## Documentação

| Documento | Conteúdo |
|---|---|
| [`docs/arquitetura.md`](docs/arquitetura.md) | topologia, protocolo de áudio (header binário), jitter buffer, controle via WebSocket, descoberta, sessão de controle (allowlist de IP), roteamento para VB-Cable/PipeWire/BlackHole, orçamento de latência, segurança, riscos |
| [`docs/roadmap.md`](docs/roadmap.md) | fases com gates verificáveis e as decisões de stack (Rust/Tauri no PC, Kotlin/Compose no mobile) |
| [`docs/latencia.md`](docs/latencia.md) | metodologia de medição de latência ponta a ponta (acústica e por software) e template de relatório |
| [`docs/decisoes-ux.md`](docs/decisoes-ux.md) | decisões de UX do lote do console de mesa e pendências de integração |
| [`docs/briefing-original.md`](docs/briefing-original.md) | briefing original |
| [`SECURITY.md`](SECURITY.md) | política de reporte de vulnerabilidade e modelo de ameaça do Micshare |
| [`CONTRIBUTING.md`](CONTRIBUTING.md) | fluxo de contribuição, checks locais e regras de PR |
| [`docs/operacao-segredos.md`](docs/operacao-segredos.md) | rotação de segredos e limpeza de histórico com `git-filter-repo` |
| [`ios/README.md`](ios/README.md) | build do app iOS com xtool e contrato do wire |
| [`docs/archive/`](docs/archive/) | documentos históricos: resultado da sprint 1 e plano de correções do painel de controle |

## Estado atual

Fases 0–6 e 8 do roadmap estão implementadas no código: PoC de áudio, descoberta
zero-config, controles, integração com cabo virtual, app nativo do PC, qualidade
de voz e codec Opus. A v0.7.0 soma o design system compartilhado, o Console de
Mesa, o Transmissor de Bolso (Android e iOS) e a página de GitHub Pages.

O que ainda depende de você (hardware, driver ou segredo de CI) está na seção
[*Estado real & limitações*](#estado-real--limitações).

## Licença e segurança

MIT — ver [`LICENSE`](LICENSE). Reporte vulnerabilidades conforme o
[`SECURITY.md`](SECURITY.md).
