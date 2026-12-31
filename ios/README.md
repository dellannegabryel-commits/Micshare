# Micshare iOS (xtool)

Cliente iOS do Micshare: telepone vira microfone do PC via Wi-Fi. Projeto SwiftPM
construído com [xtool](https://xtool.sh) — não precisa de Xcode nem macOS.

## Estrutura

- `MicshareWire/` — **pacote compartilhado** com o contrato do wire: header de
  16 bytes BE + PCM s16le, JSON de controle com `t`, beacon de descoberta e o
  gate de codec. Foundation-only, então compila no Linux. É a única cópia do
  código de wire — o app e os testes usam este mesmo módulo.
- `Sources/Micshare/Network/` — descoberta UDP (beacon + probe), controle
  WebSocket e envio UDP de áudio (Network.framework).
- `Sources/Micshare/Audio/` — captura AVAudioEngine 48 kHz mono, 10 ms/frame,
  `FrameAssembler` com carry (nunca zero-fill), `CaptureClock` monotônico.
- `Sources/Micshare/Session/` — orquestração descoberta → sessão → streaming
  (espelho do `MainViewModel` do Android).
- `Sources/Micshare/UI/` — SwiftUI (descoberta, sessão, mute/volume, stats).
- `Resources/Info.plist` — `NSMicrophoneUsageDescription` + background `audio`.
- `wire-tests/` — pacote separado com os testes do contrato do wire; roda no
  Linux sem macOS.
- `.bsp/xtool.json` — **gerado pelo xtool** (ver abaixo).

### `MicshareWire/` — o pacote do contrato

Antes havia duas cópias do mesmo código (`Sources/Micshare/Protocol/` e
`wire-tests/Sources/MicshareWire/`), mantidas em sincronia por
`scripts/check-ios-wire-sync.mjs`. Isso é frágil por construção: a guarda
só roda no CI, e o app de verdade nunca era o código testado.

Agora existe **um** módulo, em `ios/MicshareWire/`, consumido pelos dois lados:

```
ios/
├── MicshareWire/          # contrato do wire (Foundation-only)
│   └── Sources/MicshareWire/
│       ├── Protocol.swift        # constantes (portas, sample rate, codecs)
│       ├── AudioFrame.swift      # header binário de 16 bytes
│       ├── ControlMessage.swift  # JSON do canal de controle
│       ├── Discovery.swift       # beacon + probe
│       ├── FrameAssembler.swift  # carry de leituras parciais
│       └── OpusPacket.swift      # TOC do Opus + gate de codec
├── Package.swift          # app: depende de MicshareWire por caminho
└── wire-tests/            # testes: dependem de MicshareWire por caminho
```

Dois detalhes do desenho, ambos verificados no código do xtool:

- **O wire é um pacote separado, não um produto do app.** O `Planner` do xtool
  aborta com *"Multiple library products were found"* se o pacote raiz expuser
  mais de um produto de biblioteca (`Sources/PackLib/Planner.swift`). Por isso
  `MicshareWire` é um `Package.swift` próprio, e o app segue com um único
  produto.
- **O módulo se chama `MicshareWire`, e não `MicshareProtocol`.** Já existe um
  tipo chamado `MicshareProtocol` (o enum de constantes) — um módulo com esse
  nome colidiria com ele.

### `.bsp/xtool.json`

Arquivo **gerado pelo xtool**, não escrito à mão: é a configuração de
*Build Server Protocol* que aponta o editor para o servidor de LSP do Swift
(`xtool dev build-server`). O xtool cria o arquivo se ele não existir
(`Sources/XToolSupport/LSPConfig.swift`) e o conteúdo deste repositório é
idêntico ao template dele.

Ele é versionado de propósito: assim o LSP funciona para quem clona o repo,
sem precisar rodar `xtool dev build` antes. Para desligar a criação
automática, acrescente `skipLSP: true` no `xtool.yml`.


## Comandos

```bash
cd ios
xtool dev build                       # .app (debug)
xtool dev build -c release --ipa      # IPA sem assinatura
xtool dev build -c release --sign --ipa  # IPA assinado (exige dispositivo registrado no time Apple)
xtool install --usb xtool/Micshare.ipa  # instalar no iPhone via USB
xtool launch --usb com.micshare.ios
```

Se o `--sign` falhar com `There are no current IOS devices on this team`,
registre o UDID do iPhone no time (ou conecte o aparelho e rode `xtool dev`)
antes de gerar o IPA assinado. O `.ipa` sem assinatura serve apenas para
distribuição/ad-hoc com perfil próprio.

```bash
cd wire-tests && swift test           # testes do contrato de protocolo
```

## Notas

- Bundle ID: `com.micshare.ios` (distinto do Android `com.micshare`).
- Ícone gerado a partir de `assets/icon-source.png`.
- Versão exibida na UI: 0.6.0 (sincronizada com `package.json`).
- O PC deve estar na mesma Wi-Fi com o servidor Micshare ativo.

## Codec

O cliente iOS codifica Opus com o encoder **nativo da Apple** (`kAudioFormatOpus`
via `AVAudioConverter`), não com libopus vendorizado — por isso o
`Package.swift` não tem target C nem dependência, e o build por xtool continua
como sempre. PCM é o padrão; Opus só é oferecido depois do probe
(`Audio/CodecProbe.swift`) criar o conversor, codificar 50 frames de 10 ms e
reconhecer cada pacote pelo TOC.

### O que está verificado e o que não está

Verificado em Linux (sem Mac): o contrato de wire — o módulo `MicshareWire`
(header, JSON de controle, beacon, TOC do Opus e o plano de codec) compila e
passa em `swift test` a partir de `ios/wire-tests`. Como o app iOS consome
esse mesmo módulo, **o que os testes verificam é exatamente o que roda no
iPhone** — não há mais uma cópia para divergir.

**Não verificado** sem Mac/iPhone: o type-check do target do app (AVFoundation e
Network não existem em Linux), a resolução da dependência local
`MicshareWire` pelo xtool, que o encoder da Apple aceite `mFramesPerPacket =
480` (10 ms) no iOS alvo, o comportamento real com `AVAudioSession` em
segundo plano e o áudio fim a fim com o PC. Enquanto o probe não rodar num
aparelho ≥ iOS 17 e aprovar, **Opus não aparece no seletor do iOS** — o caminho
existe, o gate mantém ele apagado. Rodar o probe no aparelho e registrar a
linha de log é o que libera o codec aqui.
