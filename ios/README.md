# Micshare iOS (xtool)

Cliente iOS do Micshare: telepone vira microfone do PC via Wi-Fi. Projeto SwiftPM
construído com [xtool](https://xtool.sh) — não precisa de Xcode nem macOS.

## Estrutura

- `Sources/Micshare/Protocol/` — wire format idêntico ao do PC e do Android
  (header de 16 bytes BE + PCM s16le, JSON de controle com `t`).
- `Sources/Micshare/Network/` — descoberta UDP (beacon + probe), controle
  WebSocket e envio UDP de áudio (Network.framework).
- `Sources/Micshare/Audio/` — captura AVAudioEngine 48 kHz mono, 10 ms/frame,
  `FrameAssembler` com carry (nunca zero-fill), `CaptureClock` monotônico.
- `Sources/Micshare/Session/` — orquestração descoberta → sessão → streaming
  (espelho do `MainViewModel` do Android).
- `Sources/Micshare/UI/` — SwiftUI (descoberta, sessão, mute/volume, stats).
- `Resources/Info.plist` — `NSMicrophoneUsageDescription` + background `audio`.
- `wire-tests/` — pacote separado com testes do protocolo que rodam no Linux.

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
cd wire-tests && swift test           # 5 testes do contrato de protocolo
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

Verificado em Linux (sem Mac): o contrato de wire — `ios/wire-tests`, com
`OpusPacket`, `AudioFrame.encodePayload/decode` e o plano de codec — roda com
`swift test`, e `scripts/check-ios-wire-sync.mjs` garante que as duas cópias do
código de wire não divirjam.

**Não verificado** sem Mac/iPhone: o type-check do target do app (AVFoundation e
Network não existem em Linux), que o encoder da Apple aceite `mFramesPerPacket =
480` (10 ms) no iOS alvo, o comportamento real com `AVAudioSession` em
segundo plano e o áudio fim a fim com o PC. Enquanto o probe não rodar num
aparelho ≥ iOS 17 e aprovar, **Opus não aparece no seletor do iOS** — o caminho
existe, o gate mantém ele apagado. Rodar o probe no aparelho e registrar a
linha de log é o que libera o codec aqui.
