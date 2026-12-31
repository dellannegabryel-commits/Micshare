# Third-Party Notices

O Micshare é distribuído sob a licença MIT (ver [`LICENSE`](LICENSE)). Este
arquivo lista o material de terceiros **redistribuído dentro do repositório ou
dentro dos binários liberados**, com os avisos exigidos por cada licença.

Dependências instaladas pelo gerenciador de pacotes **não** são listadas aqui:
elas são resolvidas em tempo de build e já vêm com o próprio arquivo de licença
em `node_modules/` e no crate-fonte do Cargo. A lista completa e versionada
dessas está em `package-lock.json`, `pnpm-lock.yaml` (removido) e
`pc/src-tauri/Cargo.lock`.

---

## 1. Código-fonte redistribuído no repositório

### libopus 1.6.1 — BSD-3-Clause

| Campo | Valor |
|---|---|
| Local | `mobile/third_party/opus/` |
| Projeto | libopus (Xiph.Org) |
| Versão | 1.6.1 |
| Origem | <https://github.com/xiph/opus/archive/refs/tags/v1.6.1.tar.gz> |
| SHA-256 do tarball | `bf0b97ec7a65890b8db90ef94c4d6c18de12584c3085031953a10986f5917745` |
| Licença | BSD-3-Clause (texto em `mobile/third_party/opus/COPYING`) |
| Detalhes do snapshot | `mobile/third_party/opus/UPSTREAM.md` |

O C é compilado pelo NDK dentro do APK Android (via
`mobile/app/src/main/cpp/opus_jni.c`).

O aviso BSD-3-Clause exige que o aviso de copyright e as condições de licença
sejam reproduzidos nas redistribuições do código-fonte **e** dos binários. No
APK, esse texto deve ir para o asset de licenças do app; enquanto isso não
existir, o texto abaixo e o `COPYING` no repositório atendem à exigência para a
redistribuição do fonte.

```
Copyright 2001-2023 Xiph.Org, Skype Limited, Octasic,
                    Jean-Marc Valin, Timothy B. Terriberry,
                    CSIRO, Gregory Maxwell, Mark Borgerding,
                    Erik de Castro Lopo, Mozilla, Amazon

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions
are met:

- Redistributions of source code must retain the above copyright
notice, this list of conditions and the following disclaimer.

- Redistributions in binary form must reproduce the above copyright
notice, this list of conditions and the following disclaimer in the
documentation and/or other materials provided with the distribution.

- Neither the name of Internet Society, IETF or IETF Trust, nor the
names of specific contributors, may be used to endorse or promote
products derived from this software without specific prior written
permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
``AS IS'' AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT OWNER OR
CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL,
EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO,
PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR
PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF
LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING
NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

A lista de autores está em `mobile/third_party/opus/AUTHORS` e as declarações
de patente dos contribuidores em
`mobile/third_party/opus/LICENSE_PLEASE_READ.txt`.

---

## 2. Dependências compiladas dentro dos binários liberados

Estas não são arquivos no repositório, mas o código delas **entra** no MSI/EXE
do PC e no APK do Android, e por isso os avisos-travel junto.

### 2.1 Rust (PC — `pc/src-tauri/Cargo.toml`)

| Crate | Versão | Licença |
|---|---|---|
| `tauri` | 2.12 | Apache-2.0 OR MIT |
| `tauri-build` | 2.7 | Apache-2.0 OR MIT |
| `tokio` | 1.54 | MIT |
| `cpal` | 0.18 | Apache-2.0 |
| `tokio-tungstenite` | 0.30 | MIT |
| `byteorder` | 1.5 | Unlicense OR MIT |
| `futures-util` | 0.3 | MIT OR Apache-2.0 |
| `serde` | 1.0 | MIT OR Apache-2.0 |
| `serde_json` | 1.0 | MIT OR Apache-2.0 |
| `hostname` | 0.4 | MIT |
| `if-addrs` | 0.15 | MIT OR BSD-3-Clause |
| `open` | 5.4 | MIT |
| `opus` | 0.4 | MIT OR Apache-2.0 |
| `opusic-sys` | 0.7 | **BSD-3-Clause** |

> `opusic-sys` compila o **mesmo libopus 1.6.1** que o Android vendoriza
> (`bundled` build). Ele traz a própria cópia da licença BSD-3-Clause dentro do
> crate-fonte do Cargo — o aviso do item 1 cobre o mesmo material.

Dependências transitivas: ver `pc/src-tauri/Cargo.lock` (versão pinada de cada
crate) e o `LICENSE`/`NOTICE` de cada crate no registro do Cargo.

### 2.2 Node / frontend (PC — `pc/package.json`)

| Pacote | Licença |
|---|---|
| `@tauri-apps/api` | Apache-2.0 OR MIT |
| `@tauri-apps/cli` | Apache-2.0 OR MIT |
| `@tauri-apps/plugin-shell` | MIT OR Apache-2.0 |
| `@tauri-apps/plugin-store` | MIT OR Apache-2.0 |
| `react`, `react-dom` | MIT |
| `lucide-react` | ISC |
| `clsx` | MIT |
| `tailwind-merge` | MIT |
| `tailwindcss` | MIT |
| `vite` | MIT |
| `typescript` | Apache-2.0 |
| `@vitejs/plugin-react` | MIT |
| `autoprefixer`, `postcss` | MIT |

### 2.3 Android (Kotlin/Compose — `mobile/app/build.gradle.kts`)

| Família | Licença |
|---|---|
| AndroidX (Core, Activity, Lifecycle, DataStore) | Apache-2.0 |
| Jetpack Compose (UI, Material 3, icons) | Apache-2.0 |
| Kotlin stdlib, kotlinx-coroutines, kotlinx-serialization | Apache-2.0 |
| Ktor 2.3 (client, CIO, websockets) | Apache-2.0 |

### 2.4 iOS (Swift — `ios/Package.swift`)

O cliente iOS **não** embute nenhum pacote de terceiros: o `Package.swift` não
tem dependências e o encoder Opus é o nativo do AudioToolbox
(`kAudioFormatOpus`). O `Package.swift` do `ios/wire-tests` também não tem
dependências externas (só `swift-testing`, fornecido pelo toolchain).

---

## 3. Ferramentas de terceiros

O Micshare não empacota estas ferramentas; elas aparecem só no ambiente de
build e nos artefatos de release, sem código-fonte redistribuído:

| Ferramenta | Licença | Papel |
|---|---|---|
| VB-CABLE (driver do cabo virtual) | ** proprietary** | Driver de áudio que faz o PC reconhecer o celular como microfone. **Não** é distribuído pelo Micshare — o app só abre a página oficial para download. |
| VB-Audio | proprietary | Mesma marca do item anterior. |

---

## 4. Como gerar uma lista completa e automática

Para um inventário exato e versionado de tudo que entra nos binários:

```bash
# Rust — dependências do PC (inclui as transitivas)
cargo install cargo-about
cd pc/src-tauri && cargo about generate about.hbs > THIRD_PARTY_RUST.md

# npm — grafo de dependências do frontend
npm --prefix pc ls --all --json > THIRD_PARTY_NPM.json
```

Ambos geram listas grandes e por build; este arquivo mantém o resumo legível
das dependências **diretas** e do material versionado no repositório.
