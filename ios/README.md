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
- Versão exibida na UI: 0.5.1 (sincronizada com `package.json`).
- O PC deve estar na mesma Wi-Fi com o servidor Micshare ativo.
