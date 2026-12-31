# Arquitetura — Micshare (microfone P2P em rede local)

Versão 0.5 · complementa `docs/briefing-original.md` (briefing original), ao qual corrige nos pontos marcados com **Δ**.

## 1. Objetivo

Transformar um celular em microfone de entrada do PC, via Wi-Fi local, com latência de ponta a ponta **< 150 ms**, descoberta automática e controles de mute/volume. O PC continua enxergando um microfone normal (via cabo virtual), então funciona em Discord, OBS, jogos e reuniões sem plugin.

### Não-objetivos do MVP
- Áudio pela internet (fora da LAN), multi-sala, N clientes simultâneos.
- Criptografia em trânsito (TLS/DTLS). Ver §10.
- Driver próprio de áudio no kernel.

### Processamento do áudio no celular
O cancelamento de eco, a supressão de ruído e o AGC **não são garantidos pelo
SO** na fonte `MIC` — o `AudioRecord` entrega o sinal cru. Desde a v0.5.0 o app
aplica os efeitos de `android.media.audiofx` (AEC/NS) quando a fonte é `MIC` e
o aparelho expõe o efeito; o AGC é opt-in (briga com o slider de volume do
app). Em `VOICE_COMMUNICATION` o HAL já faz o processamento e o app **não**
aplica efeitos (evita processamento duplo); em `UNPROCESSED` não se aplica
nada. O usuário escolhe a fonte, o microfone e o AGC no app — ver
`mobile/app/src/main/java/com/micshare/audio/AudioSourcePlan.kt`.

## 2. Topologia

```
┌────────────┐                                ┌──────────────────────────────┐
│  Celular   │  1) beacon UDP broadcast :41234 │  PC (Rust + Tauri 2)         │
│  (Kotlin)  │ <──────────────────────────────│  beacon + descoberta         │
│            │                                │                              │
│ captura    │  2) WebSocket :41236 (controle) │  servidor controle           │
│ PCM 10 ms  │ <─────────────────────────────>│                              │
│            │                                │                              │
│            │  3) UDP :41235 (áudio, 1 via)   │  jitter buffer               │
│            │ ──────────────────────────────>│  → sink de áudio (cpal/WASAPI)│
└────────────┘                                │  → "CABLE Input (VB-Audio)"  │
                                              └───────────────┬──────────────┘
                                                              │ CABLE Output (device de gravação)
                                                              ▼
                                              Discord / OBS / jogo / reunião
```

Três canais independentes, cada um com o transporte que a sua garantia exige:

| Canal | Transporte | Porta | Garantia | Consequência de falha |
|---|---|---|---|---|
| Descoberta | UDP broadcast | 41234 | eventual (1 Hz) | usuário digita IP / lê QR |
| Controle | WebSocket (TCP) | 41236 | entrega ordenada | mute/volume não chegam, estado divergente |
| Áudio | UDP unicast | 41235 | nenhuma, seq + ts no header | 1 frame perdido, mascarado por PLC |

**Δ correção do briefing:** o briefing sugere que o app mobile anuncie via mDNS e o PC escute; invertemos — **é o PC que anuncia** (ele é o servidor, tem IP estável e é um só) e o app escuta. Também trocamos mDNS por **UDP broadcast como mecanismo primário**: mDNS em React Native exige biblioteca nativa + `MulticastLock` no Android e é a maior fonte de bugs de descoberta em LAN. O beacon é ~40 linhas de JS puro sobre `react-native-udp` e funciona em iOS e Android. mDNS fica como camada opcional de compatibilidade (Fase 2.5).

## 3. Protocolo de áudio

### 3.1 Formato no PoC
PCM 16-bit little-endian, mono, 48 kHz, blocos de **10 ms** (480 amostras = 960 B).

**Δ correção do briefing:** blocos de 20 ms em PCM 48 kHz mono dariam 1920 B de payload; com header, o datagrama passa de 1900 B e **estoura o MTU de 1472 B útil**, gerando fragmentação IP — exatamente o pior caso em Wi-Fi (basta 1 fragmento perdido para descartar o frame inteiro, e a latência de reordenação explode). Com 10 ms o datagrama fica em 976 B. Quando o consumo de banda importa, Opus resolve (~30 B/frame, ver §3.4).

### 3.2 Header (16 B, big-endian)

| offset | size | campo | notas |
|---|---|---|---|
| 0 | 2 | `magic` = `0x4D53` ("MS") | descarta pacote de outra aplicação |
| 2 | 1 | `version` = 1 | |
| 3 | 1 | `flags` | bit0 = `SILENCE` (PLC), bit1 = `MUTED` |
| 4 | 4 | `seq` u32 | incrementa 1 por frame; base da detecção de perda |
| 8 | 4 | `captureTs` u32 (ms, relógio do celular) | pacing do jitter buffer e estimativa de drift |
| 12 | 2 | `payloadLen` u16 | valida contra o tamanho real do datagrama |
| 14 | 1 | `channels` = 1 | |
| 15 | 1 | `codec` | 0 = PCM s16le, 1 = Opus |

Regra de validação no receptor, antes de qualquer decode: `len === 16 + payloadLen`, `magic` ok, `version === 1`, `payloadLen` entre 1 e 1472, `channels === 1` e `codec ∈ {0,1}`. Falha → incrementa contador e descarta. Sem isso um pacote arbitrário na porta entra no buffer de reprodução — e um codec desconhecido virando PCM entregaria bytes estrangeiros como áudio válido. Nenhum descarte injeta silêncio no buffer: silêncio no lugar de áudio perdido é o buraco negro que a negociação evitou na v0.5.

### 3.3 Janela de transmissão
O celular captura em blocos de 10 ms e envia **imediatamente**, sem agrupamento, sem retransmissão, sem retry. `seq` monotônico por sessão. Backpressure não existe (UDP); se o Wi-Fi estiver saturado, o kernel drops e o receptor vê gap — comportamento desejado.

### 3.4 Codec
- **Padrão:** PCM s16le 48 kHz mono, 10 ms, 768 kbit/s. Zero CPU, latência mínima, aceitável em LAN 5 GHz.
- **Opus (fase 8, implementado):** 48 kHz mono, **24 kbit/s**, **10 ms** por pacote, complexidade 5, `OPUS_APPLICATION_VOIP`, sem FEC (FEC custaria ~1 frame de latência extra). Banda medida no ar: **38,6 kbit/s** (24 kbit/s + 16 B de header a 100 frames/s + UDP/IP) contra 784 kbit/s do PCM.
- **Δ decisão: 10 ms em vez dos 20 ms do plano original.** Todo o pipeline do PC é geometria de 10 ms (`FRAME_SAMPLES = 480`, alvo adaptativo de 2–8 frames, `MAX_PLC_FRAMES = 3`, filtro de outlier em `4 × frame_ms`, `mono_buf` do sink). Com pacote de 10 ms o decoder devolve exatamente 480 amostras e **nada** disso muda; com 20 ms seria preciso tornar a geometria por sessão e re-tunar PLC/alvo, pagando +5 ms de latência algorítmica por ~15% de banda. O custo é ~1–3 kbit/s de overhead extra por frame, e ele é medido, não estimado.
- **Encoders por plataforma:** Android = libopus 1.6.1 vendorizado (`mobile/third_party/opus`) compilado pelo NDK, com wrapper JNI de quatro exports; iOS = `kAudioFormatOpus` do AudioToolbox via `AVAudioConverter`. O PC usa o mesmo libopus 1.6.1 pelo crate `opus`. O encoder da plataforma Android foi descartado: o `C2SoftOpusEnc` da AOSP fixa 20 ms (`DEFAULT_FRAME_DURATION_MS`, sem chave de frame-duration no `IntfImpl`), usa `OPUS_APPLICATION_AUDIO`, complexidade default 10 e emite buffers `BUFFER_FLAG_CODEC_CONFIG` (OpusHead/OpusTags) que precisam ser descartados.
- **Gate do seletor:** um codec só aparece como opção depois de **codificar/decodificar de verdade** naquele aparelho/build (probe). Declarar suporte não conta.

## 4. Jitter buffer e perda

O buffer é o que transforma UDP em áudio audível. Sem ele, jitter de Wi-Fi de 5–20 ms vira estalo; com buffer fixo grande, vira latência inútil.

Implementação: mapa de frames prontos indexado por `seq` (`BTreeMap<u32, Vec<i16>>` em `pc/src-tauri/src/audio/jitter.rs`), com um frame em reprodução (`current`) e posição de leitura (`current_offset`). O sink lê blocos do mesmo tamanho do frame (480 amostras = 10 ms).

Parâmetros:
- Profundidade alvo **adaptativa**: começa em 3 frames (30 ms). O alvo é ajustado pelo **p95** dos deltas de `captureTs` numa janela de 100 frames, entre 2 e 8 frames. Deltas acima de 4× `frameMs` são descartados como *outlier* — é o que impede que um único salto de relógio infle o alvo para 80 ms.
- Leitura com a fila vazia → escreve silêncio e **aumenta** o alvo (sinal de que o buffer está curto demais). Underrun não zera o alvo.
- Fila acima de `alvo + 3` → descarta o frame mais antigo (fast-forward), nunca acumula. Trava de segurança: profundidade > 250 ms → flush total + ressincronização por `seq`.
- Mudança de `seq` para trás (reordenação tardia) com frame mais velho que a posição de leitura → descarta.

### PLC (perda de pacote) — v0.5.0

> **Opus (v0.6.0):** nada aqui muda. Como cada pacote Opus decodifica em
> exatamente 480 amostras, o `plc_left = gap_frames × frame_samples`, o limite
> de 3 frames e a rampa de 64 amostras continuam valendo. O PLC segue sendo
> silêncio com fade, não a concealed-frame do libopus (`decode(None)`), que fica
> de fora até medir-se que o fade é audivelmente pior que o PLC nativo. Um frame
> **mutado** continua sendo decodificado e só depois zerado — pular o decode
> dessincronizaria o preditor do codec e o áudio seguinte sairia distorcido.

Uma lacuna de sequência não pode virar clique: o degrau entre o último sample
real e o silêncio do PLC é audível num microfone. O algoritmo real:

1. **Retenção da cauda.** Os últimos `FADE = 64` samples de cada frame ficam
   retidos até o próximo frame ser conhecido. Só então a cauda é liberada.
2. **Frame contíguo** → a cauda toca cheia (nada muda em relação ao áudio
   normal).
3. **Lacuna detectada** → o frame real disponível é retirado do mapa para
   `plc_next` (imune ao fast-forward) e `next_seq` avança **na detecção** (a
   mesma lacuna nunca é contada nem emitida duas vezes). A cauda retida toca
   com rampa 1→0 (fade-out, última amostra exatamente 0) e entra o silêncio do
   PLC.
4. **PLC limitado a `MAX_PLC_FRAMES = 3`** (30 ms). Acima disso o tempo é
   comprimido, mas o áudio **continua** — nunca silêncio permanente.
5. **Frame retomado** entra com rampa 0→1 (fade-in).

O resultado é uma descontinuidade suave: nenhum degrau, só uma curva. Um
clique por pacote perdido foi trocado por uma transição de 64 samples.

`docs/latencia.md` documenta a medição; `pc/src-tauri/examples/lossy_client.rs`
simula rede ruim (`--drop-pct`, `--jitter-ms`) para validar PLC, fade e
`lossPct` de forma determinística.

## 5. Canal de controle (WebSocket)

Mensagens JSON, uma por frame de texto. `t` é o discriminador.

Cliente → servidor:
```json
{"t":"hello","v":1,"token":"","sampleRate":48000,"channels":1,"codec":"opus","frameMs":10,"codecs":["pcm16","opus"]}
{"t":"codec","codec":"pcm16"}
{"t":"mute","value":true}
{"t":"volume","value":1.2}
{"t":"ping","id":7,"t0Ms":1000.5,"offsetMs":-250.25}
{"t":"bye"}
```
Servidor → cliente:
```json
{"t":"welcome","sessionId":"c1f0","audioPort":41235,"targetBufferMs":30,"codec":"opus","muted":false,"volume":1.0}
{"t":"codec","codec":"pcm16"}
{"t":"stats","lossPct":0.4,"bufferMs":32,"seqGaps":12,"reconnects":0,"latencyMs":8.4,"latencyP95Ms":14.2}
{"t":"pong","id":7,"t0Ms":1000.5,"t1Ms":1008.9}
{"t":"error","code":"bad_message","message":"mensagem inválida"}
```

Regras:
- `hello` é aceito sem validação de token (sem pareamento no MVP); servidor responde com `welcome` contendo `sessionId`, `muted` e `volume` (o celular ressincroniza o slider depois de uma reconexão). O áudio UDP **só** é aceito do IP com sessão de controle aberta (§10).
- **Codec:** `hello.codec` é a preferência do cliente e `hello.codecs` é a lista de codecs que ele **comprovou neste aparelho/build** (o `CodecProbe` do Android/iOS codifica ~50 frames sintéticos e exige mono + exatamente 10 ms em cada um; o PC roda o autoteste do libopus na subida do servidor). O servidor só concede Opus se os três portões passarem — operador permitindo, probe do PC aprovado, codec declarado pelo cliente — e o `welcome.codec` é **vinculante**: o celular codifica o que o PC respondeu, nunca o que o usuário pediu. Recusa vem explícita como `error: codec_unavailable`, não como silêncio.
- **Re-negociação a quente:** a mensagem `codec` troca o codec com a sessão rodando — o PC quando o operador muda a configuração, o celular quando o encoder local falha no meio da stream. Só é enviada a pares que declararam `codecs` no `hello` (cliente antigo não conhece o `t`). No PC, cada troca incrementa a `generation` da sessão e o ingest recria o decoder; há uma janela curta (`CODEC_TRANSITION_FRAMES`) para aceitar os frames do codec anterior que ainda estão em voo, e depois disso frame com codec errado é descartado e contabilizado.
- Compatibilidade: `codecs` é `#[serde(default)]` e `welcome` não ganhou campo nenhum (o parse do iOS é estrito). Celular velho + PC novo = PCM; celular novo + PC velho = PCM, porque o celular obedece o `welcome`.
- `volume` é clampado em `[0, 4]` no servidor e aplicado como ganho fixo no **ingest** (`RemoteGain`), junto com o mute. O ganho local do PC é aplicado no callback do sink; os dois se multiplicam.
- `ping`/`pong` medem a latência de rede: o celular calcula `rtt` e o offset entre os relógios e devolve o offset no ping seguinte; o PC mede `capture → chegada` e publica mediana e p95 em `stats`. Ver `docs/latencia.md` (Método B).
- `stats` a 1 Hz, usado pelo app para mostrar perda/buffer/latência (diagnóstico visível para o usuário, não telemetria).
- Queda do WS: cliente reconecta com backoff 250 ms → 5 s; áudio UDP continua fluindo nesse intervalo (mute/volume ficam no último estado conhecido), o que mantém a experiência estável.

**Δ:** o briefing põe mute/volume só no WebSocket. Mantemos, mas o header de áudio carrega `flags.MUTED` como redundância barata.

## 6. Descoberta e pareamento

Beacon: 1 datagrama por segundo em `255.255.255.255:41234` (e no broadcast da sub-rede, para redes com broadcast filtrado), JSON ≤ 200 B:

```json
{"app":"micshare","v":1,"name":"DESKTOP-GABRY","audioPort":41235,"ctrlPort":41236,"pair":false,"code":""}
```

App: escuta 41234, monta lista de PCs (dedupe por `name` + IP, TTL 3 s), usuário toca no PC desejado, app abre WS e manda `hello` (sem token). Servidor responde com `welcome` contendo `sessionId`. O código de pareamento foi removido no MVP.

Fallback quando o beacon não passa (AP com isolamento de cliente, rede corporativa, VLAN): digitar IP:porta manualmente, ou QR code gerado no PC (Fase 2.5). Isolamento de cliente é o caso em que **nenhuma** descoberta funciona — a documentação precisa dizer isso explicitamente, porque o usuário vai culpar o app.

## 7. Saída para o SO (cabo virtual)

Nenhum sistema operacional deixa um app de usuário se registrar como microfone. O caminho é o cabo virtual: o app escreve em um dispositivo de **saída** e o SO expõe um dispositivo de **entrada** espelhado.

| OS | Cabo | App escreve em | Sistema lê de |
|---|---|---|---|
| Windows | VB-CABLE | `CABLE Input (VB-Audio Virtual Cable)` | `CABLE Output` |
| Linux | PipeWire | `micshare_sink` (null sink) | `micshare_sink.monitor` |
| macOS | BlackHole 2ch | `BlackHole 2ch` | `BlackHole 2ch` |

Detalhes que quebram na prática:
- VB-CABLE é donationware e **não pode ser redistribuído**; o instalador não deve embutir o driver — só detectar, instruir e validar presença (`naudiodon2` lista dispositivos por nome).
- Taxa de amostragem: 48 kHz nos dois lados, mono nos dois lados. Se o Windows estiver em 44,1 kHz, o VB-CABLE reamostra com latência extra e leve degradação — o app deve checar e avisar.
- Custo de latência do cabo: 10–30 ms adicionais, contados no orçamento de §8.
- Nome do dispositivo difere por idioma do Windows; seleção por `index` obtido do match parcial do nome, com fallback para o default do sistema.

## 8. Orçamento de latência

| Etapa | PCM | Opus |
|---|---|---|
| Captura (bloco de 10 ms) | 10 ms | 10 ms |
| Encode + envio UDP | 1–3 ms | ~0,3–1 ms (libopus 1.6.1, complexidade 5, mono 48 kHz) |
| Wi-Fi (5 GHz, RSSI > −60 dBm) | 3–15 ms | 3–15 ms (datagrama ~46 B em vez de 976 B) |
| Jitter buffer | 30–50 ms | 30–50 ms (geometria idêntica: cada pacote vira 480 amostras) |
| Decode + aplicação de volume | 0 (já é PCM) | ~0,2–1 ms |
| Buffer do sink (cpal) | 10–20 ms | 10–20 ms |
| VB-CABLE | 10–30 ms | 10–30 ms |
| **Total** | **65–130 ms** | **65–132 ms** |

A latência **algorítmica** não muda entre codecs porque o frame continua de 10 ms — é a razão pela qual Opus foi escolhido em 10 ms e não em 20 ms (§3.4). O que muda é banda: 784 kbit/s → 38,6 kbit/s medidos. O risco novo do Opus é de CPU/jitter de codificação no celular, não de lookahead.

Meta do MVP: **< 150 ms** medido pela metodologia da Sprint 1. Referência: AirPods ficam em ~150 ms e são considerados usáveis para fala.

## 9. Estrutura do repositório

```
Micshare/
├── docs/
│   ├── arquitetura.md        # este documento
│   ├── roadmap.md            # fases e gates
│   ├── latencia.md           # metodologia de medição de latência
│   ├── briefing-original.md  # briefing original
│   └── archive/              # documentos históricos
├── pc/                       # servidor PC principal (Rust + Tauri 2) — binário nativo
│   ├── src/                  # React 18 + TypeScript + Vite frontend
│   │   ├── components/
│   │   ├── hooks/
│   │   └── types/
│   └── src-tauri/            # Rust backend
│       ├── src/
│       │   ├── audio/            # jitter.rs, sink.rs, latency.rs, codec.rs (probe+célula), mod.rs
│       │   ├── control/mod.rs    # WebSocket control server
│       │   ├── discovery/mod.rs  # UDP beacon sender/listener
│       │   ├── protocol/mod.rs   # Binary protocol (AudioFrameHeader, CtrlMessage)
│       │   ├── server.rs         # MicshareServer orchestration
│       │   ├── commands.rs       # Tauri commands
│       │   ├── lib.rs            # Library entry point
│       │   └── main.rs           # App entry point
│       ├── examples/         # serve, devices, hot_swap, lossy_client (--codec opus)
│       ├── tests/              # audio/control/discovery + fixtures/opus-jni-10ms.bin
│       ├── tauri.conf.json       # Tauri config
│       └── Cargo.toml            # Rust dependencies (inclui `opus`, libopus embutido)
├── mobile/                   # cliente Android nativo (Kotlin + Jetpack Compose)
│   ├── third_party/opus/       # libopus 1.6.1 vendorizado (podado) + UPSTREAM.md
│   └── app/src/main/java/com/micshare/
│       ├── audio/                 # AudioRecord + AudioCaptureService, LevelMeter (dBFS), TestTone, OpusEncoder (JNI), OpusPacket, CodecProbe, CodecPlan
│       ├── network/               # AudioSender (UDP), ControlClient (WS), BeaconListener, LatencyProbe
│       ├── protocol/              # header e mensagens de controle (espelho do Rust)
│       ├── ui/                    # Compose: tela única "Transmissor de Bolso" (MainScreen, console, anel de nível)
│       └── viewmodel/             # MainViewModel (descoberta → sessão → streaming)
├── ios/                      # cliente iOS (Swift, build por xtool)
│   ├── MicshareWire/          # pacote Foundation-only: o contrato do wire (fonte única)
│   ├── Sources/Micshare/       # Audio (AVAudioEngine + OpusEncoder nativo), Network, Session, UI
│   └── wire-tests/             # testes do contrato do wire, testáveis no Linux
└── scripts/                  # set-version.mjs, generate-icons.py, onset-diff.py, install-vbcable.ps1
```

O wire format tem **três** implementações — Rust, Kotlin e Swift — e o contrato
entre elas é fixado por testes (`pc/src-tauri/src/protocol/audio.rs`,
`mobile/app/src/test/.../ProtocolContractTest.kt` e
`ios/wire-tests/Tests/MicshareWireTests/`). A quarta cópia em TypeScript foi
removida na v0.5.0: ela não era importada por ninguém e só testava a si mesma.
No iOS o código de wire é o módulo `MicshareWire`: o target do app e o pacote
de testes consomem o **mesmo** módulo, então o que os testes verificam no
Linux é literalmente o que roda no iPhone. O módulo é Foundation-only de
propósito (o resto do app depende de AVFoundation/Network e só compila no
macOS), e é um pacote separado — e não um produto do app — porque o xtool
rejeita pacotes com mais de um produto de biblioteca.

`pc/` é o servidor principal: `npm --prefix pc run tauri:dev` para desenvolvimento, `npm --prefix pc run tauri:build` gera instaladores MSI/NSIS.
Não começamos por UI: a UI de um app de áudio é uma tela com 3 controles, o risco está no áudio.

### Cliente Mobile (Fase 2+)

O cliente mobile será nativo **Kotlin (Android)** com Jetpack Compose, não React Native. Motivos:

| Motivo | Detalhe |
|---|---|
| **Áudio confiável** | `AudioRecord` / `AudioTrack` são APIs estáveis do Android; `react-native-live-audio-stream` exige Expo dev client + config plugin e tem bugs de JSI/threading. |
| **UDP nativo** | `DatagramSocket` / `NetworkCallback` funcionam sem dependências nativas extras; `react-native-udp` está abandonado. |
| **Tamanho do app** | APK ~5 MB vs ~30 MB RN + Hermes; instalação instantânea. |
| **Permissões** | `RECORD_AUDIO`, `ACCESS_WIFI_STATE` diretos no `AndroidManifest.xml`. |
| **Background** | `ForegroundService` tipo `microphone` permite captura com tela desligada (futuro). |

Arquitetura Android (planejada):
```
mobile/
├── app/src/main/java/com/micshare/
│   ├── audio/          # AudioRecord capture → 10 ms PCM frames
│   ├── transport/      # DatagramSocket UDP sender + NetworkCallback
│   ├── control/        # OkHttp WebSocket (hello/mute/volume/bye/stats)
│   ├── discovery/      # BeaconListener (UDP 41234) + manual IP fallback
│   ├── ui/             # Compose: DiscoveryScreen → AudioScreen
│   └── di/             # Hilt/Koin modules
```

A integração com o protocolo compartilhado é feita por **reimplementação local**
do header (16 B) em Kotlin — são ~50 linhas, e o contrato é fixado por
`ProtocolContractTest.kt`, que valida os bytes contra o formato do Rust.

## 10. Segurança e limites de confiança

Modelo de ameaça realista: rede doméstica compartilhada, eventualmente Wi-Fi de escritório ou café.

No MVP:
- **Allowlist de IP**: o UDP de áudio só é aceito de um IP que abriu sessão de
  controle (`hello`). Sem sessão, o datagrama é descartado e contado em
  `JitterMetrics::rejected` — nenhum host da LAN consegue injetar áudio no
  microfone do usuário. O IP sai da lista quando a última sessão fecha.
- **Não existe pareamento por código de 6 dígitos.** O campo `token` do
  `hello` existe no protocolo, mas o servidor o aceita vazio: o controle real
  de acesso é a allowlist de IP + a validação estrita de pacote (§3.2) e de
  tamanho de mensagem WS (1 KB).
- Volume e mute clampados; nada vindo da rede é usado como caminho de arquivo ou comando.
- **Sem criptografia.** O áudio trafega em claro na LAN; quem estiver na mesma rede com sniffing consegue ouvir. Aceito para MVP, documentado no README como limitação conhecida.
- Escape: se isso virar requisito, migrar o transporte de áudio para WebRTC (SRTP/DTLS) é a única saída sã — daí a decisão de manter o protocolo de áudio pequeno e substituível.

## 11. Decisões e alternativas descartadas

| Decisão | Alternativa descartada | Motivo |
|---|---|---|
| Node 24 + TypeScript no PC | Rust/C++ | iteração rápida; CPU de PCM/Opus é irrelevante; a única parte nativa é o PortAudio, já estável |
| `naudiodon2` (PortAudio) para saída | `node-speaker` (sugerido no briefing) | `node-speaker` está sem manutenção e não tem prebuild para Node 24 → obriga toolchain MSVC. `naudiodon2` é fork mantido, com seleção de dispositivo por índice/nome |
| Escolha de dispositivo por nome parcial | assumir dispositivo padrão | sem escolher `CABLE Input` não existe integração com Discord |
| PCM s16le 10 ms no PoC | Opus desde o início | Opus exige lib nativa (addon no RN); no PoC queremos isolar variável. Header já prevê `codec` |
| libopus via NDK no Android | `MediaCodec` com `audio/opus` | o encoder da plataforma (AOSP `C2SoftOpusEnc`) fixa 20 ms sem chave de frame-duration, usa `OPUS_APPLICATION_AUDIO`, complexidade default 10 e emite buffers CSD (OpusHead/OpusTags) — nada configurável pela API. Com o C embutido o app controla 10 ms/VOIP/24 kbit/s e usa a mesma versão que o PC decodifica |
| iOS com `kAudioFormatOpus` do AudioToolbox | vendorizar libopus como target C | a Apple já expõe encoder Opus (`AVAudioConverter`, `mFramesPerPacket` configurável), então o caminho nativo custa ~120 linhas de Swift e nenhum risco de build/xtool. A duração de 10 ms não é documentada: por isso o probe valida, e sem prova Opus não aparece no seletor |
| Opus em 10 ms | 20 ms (como o plano original pedia) | 10 ms mantém intacta toda a geometria do jitter buffer, do PLC e do sink; 20 ms exigiria torná-la por sessão, custando +5 ms de latência algorítmica por ~15% de banda |
| Snapshot vendorizado de libopus | git submodule | os `actions/checkout` do CI rodam sem submodules; um clone sem inicialização buildaria uma árvore quebrada em silêncio |
| WebSocket JSON para controle | TCP cru com framing próprio | reconexão, ping/pong e browser-debugging de graça; tráfego é ~10 msg/s |
| Beacon UDP primário | mDNS | ver §2; menos dependência nativa no app |
| CLI antes de UI | Electron/Tauri desde já | ver §9 |
| Sem WebRTC no MVP | WebRTC | ICE/SDP/STUN para uma LAN com 2 pares fixos é complexidade que não paga; reavaliar junto com criptografia |

## 12. Riscos

| Risco | Impacto | Mitigação |
|---|---|---|
| `naudiodon2` sem prebuild para Node 24 no Windows | bloqueia a saída de áudio | validar na tarefa 1.5; fallback `ffplay -f s16le -flags low_delay -probesize 32 -i pipe:0` para o PoC (só dispositivo padrão) |
| Captura PCM no RN exige addon nativo (`react-native-audio-api`) | build mobile mais lento | spike isolado na tarefa 1.3; Expo prebuild + dev client, não Expo Go |
| Jitter de Wi-Fi doméstico (2.4 GHz, vizinhos) | estalos, latência variável | buffer adaptativo, métrica de perda visível no app, recomendação de 5 GHz na doc |
| Isolamento de cliente no AP | descoberta e até o áudio falham | fallback IP manual; documentar como limitação de rede, com teste |
| Atraso de 30–60 ms do caminho celular→PC aparecer como "microfone atrasado" em jogo | percepção de baixa qualidade | número publicado, não escondido; opção de reduzir buffer (trade-off exposto) |
| Nome de dispositivo traduzido no Windows | sink aponta para o dispositivo errado | match por substring + `--list-devices` para o usuário escolher |

## 13. Testes

- **Unitário (obrigatório):** `protocol` (Rust) — encode/decode round-trip, rejeição de magic/versão/len inválidos; `jitterBuffer` com relógio fake cobrindo reordenação, gap, burst de perda, underrun, PLC com fade e flush por profundidade; `latency` — mediana e p95 da janela.
- **Contrato cruzado:** `ProtocolContractTest.kt` valida os bytes do header e o JSON de controle contra o formato do Rust; `ios/wire-tests` faz o mesmo do lado Swift e roda no Linux (`swift test`) contra o mesmo módulo `MicshareWire` que o app iOS consome — não há cópia para divergir.
- **Integração local:** servidor UDP + cliente fake em `127.0.0.1` enviando 500 frames, assert de frames recebidos / gaps contados / buffer estabilizado.
- **Codec:** `audio::codec::tests` no PC (autoteste do libopus, célula por sessão, duração errada rejeitada); `OpusPacketTest.kt`/`CodecPlanTest.kt` na JVM (TOC de 10/20/2.5/5 ms, estéreo, code agregado, configs reservados) e os equivalentes em Swift. `opus_decodifica_o_fixture_vindo_do_jni_android` decodifica um pacote produzido pelo JNI do Android, provando a interop sem aparelho.
- **Simulação de rede ruim:** `pc/src-tauri/examples/lossy_client.rs` (`--drop-pct`, `--jitter-ms`, `--count`, `--codec pcm16|opus`) — sem depender de `tc/netem` (não existe no Windows).
- **Manual cross-device:** checklist em `docs/archive/sprint-01-resultado.md`, com evidência (log de stats, gravação do áudio no PC).
