# Decisões de UX e pendências de integração

Documento de trabalho do lote "Console de Mesa / Transmissor de Bolso / Ficha
Técnica". Ele separa o que **está pronto** do que **precisa de olho humano** —
e do que **depende de hardware** para ser julgado.

---

## 1. Decisões que precisam de revisão humana

### 1.1 Escala do medidor: linear em dB, não PPM de hardware

O medidor do PC usa escala **linear em dB** de −60 a 0 dBFS, com marcas em
−18, −12, −6, −3 e 0. Instrumento de hardware (PPM/VU) usa escala não-linear,
porque o ouvido percebe loudness de forma logarítmica.

**Por que assim:** a escala linear deixa a posição da agulha ser lida como
"quanto falta para o clip", que é a pergunta do operador durante uma live.

**O que revisar:** se a referência do projeto é um console de hardware, trocar
para escala não-linear é trabalho de uma tarde (a função de posição está
isolada no componente do medidor).

### 1.2 A sálvia significa duas coisas

A paleta define sálvia = "link UDP estável". No medidor, a barra saudável
*também* é sálvia. A cor passou a carregar dois significados: "o link está de
pé" e "o sinal está em faixa".

**Alternativa:** o medidor usar cobre (acento único de "atenção") para o sinal
e reservar a sálvia para o estado do link. Custa legibilidade do medidor.

**Decisão tomada:** manter. O medidor é local (não é o link) e o contexto
diferencia. Se a colisão incomodar, a troca é uma linha em `HeroMeter.tsx`.

### 1.3 Mute e trim são globais, não por dispositivo

O PC é o ponto de mixagem único (`CLAUDE.md`): o ganho remoto vive no ingest
e é global. A UI então mostra **um** mute e **um** trim, abaixo da lista de
dispositivos, com o texto "vale para todos os dispositivos conectados". Só a
expulsão é por sessão.

**O que revisar:** se a intenção era trim por dispositivo, isso exige
protocolo novo (o ganho é por stream, não por sessão) — não é uma mudança de
UI.

### 1.4 Expulsão bloqueia o IP até o PC reiniciar

"Kick" fecha a sessão **e** barra o IP: reconectar não desfaz. Sem isso, o
celular reconecta em segundos e a expulsão vira teatro.

**O que revisar:** se o gesto esperado era só "desconectar agora", o bloqueio
é agressivo demais. Alternativa: barra só até o próximo `hello` bem-sucedido
ou um botão "desbloquear" no console.

### 1.5 Mini-strip: o que cabe em 56 px

A faixa mínima mostra: status, host, medidor compacto, pico em dBFS, número
de celulares, mute e o botão de expandir. Ficou fora: beacon, codec, trim,
diagnóstico.

**O que revisar:** se o mini-strip precisa existir em hardware (um mixer
dedicado) ou se é um estado de "PC em segundo plano".

### 1.6 Diagnóstico com redaction por padrão

O relatório de diagnóstico sai com nome e IP do PC ocultos e IPs dos celulares
**sempre** ocultos. Há um toggle para incluir os identificadores da máquina.

**O que revisar:** numa comunidade pequena, o IP costuma ser útil e quase
ninguém publica o nome do host. Se o público do projeto for o issue tracker
do próprio repo, o padrão pode ser o oposto.

### 1.7 Comparativo LAN vs nuvem/Bluetooth na página

Os números são **ordem de grandeza** com base em rede local típica, e a
própria página diz que não é benchmark. Cloud é apresentado como
"não-aplicável/sem-referrer" — não como "lento".

**O que revisar:** o texto do comparativo e se vale medir de verdade (o
projeto já tem `scripts/onset-diff.py` para a medição acústica).

### 1.8 Haptics do botão GO LIVE

Toque curto no "live", toque mais forte no "mute". Números de haptics do
Android (`LONG_PRESS` vs `TEXT_HANDLE_MOVE`) são um palpite até alguém segurar
o aparelho.

### 1.9 Sheet inferior com blur

No Android, o blur usa `Modifier.blur` (API 31+) — abaixo disso a folha é
translúcida sem blur. Não há biblioteca nova de blur (Haze): a dependência
custa mais do que o recurso entrega aqui. No iOS, `UIVisualEffect` (nativo).

**O que revisar:** se a folha sem blur (Android < 12) fica legível.

---

## 2. Pendências de integração

### 2.1 Tauri: o repositório está em Tauri 2, o briefing pedia Tauri 3

`pc/src-tauri/Cargo.toml` continua em `tauri = "2.12"`. A migração para a
linha 3.x é maior que este lote e mexeria em `tauri.conf.json`, capabilities
e no plugin de bandeja. **O que falta:** decisão sobre a janela de migração.

### 2.2 Comandos Tauri novos — precisam de `cargo build` e hardware

`get_host_info`, `get_level`, `kick_session` e `run_loopback_test` foram
escritos e registrados no `invoke_handler`, mas **não havia toolchain Rust
neste ambiente**: o CI é quem valida a compilação. Depois de compilar:

- `cargo test` (o `LevelMeter` tem 6 testes unitários);
- `cargo clippy --all-targets -- -D warnings` (o CI trata warning como erro);
- `cargo run --example lossy_client` para ver o medidor em movimento.

### 2.3 `tauri-plugin-tray` é uma dependência nova

Adicionada ao `Cargo.toml` para a bandeja. É a única dependência nova do
lote. A API do plugin (`TrayIconBuilder`, `MenuBuilder`) precisa ser
confirmada contra a versão que o cargo resolver — se a assinatura de
`MenuItemBuilder` divergir, o ajuste é local (`pc/src-tauri/src/tray.rs`).

### 2.4 Events dependem de `core:default`

O frontend ouve `server-status`, `server-stats`, `meter-level` e
`tray-stop-server`. Isso exige a capability `core:default`
(`pc/src-tauri/capabilities/default.json`), que o repositório não tinha. Sem
ela, o `listen` é negado e a UI cai no polling de 2 s — o medidor a 25 Hz não
funciona.

### 2.5 Android: estado de link (WS vs UDP) e nível

O anel reativo precisa do nível **realmente capturado** (não de um spinner).
O `LevelMeter` foi acrescentado ao caminho de captura e publicado em
`StreamingStatus`. O mesmo para o estado parcial: controle WS (`:41236`)
caído com áudio UDP (`:41235`) vivo tem que aparecer na tela.

**O que falta:** validar em aparelho (o `AudioRecord` só roda em hardware) e
rodar `./gradlew :app:test` (sem JDK neste ambiente).

### 2.6 iOS: o alvo do app não compila no Linux

`ios/wire-tests` roda no CI; o target do app precisa de Mac. As mudanças de
UI do iOS precisam de `swift build` em máquina com Xcode.

### 2.7 Página: deploy

`web/` tem build próprio (`npm --prefix web ci && npm --prefix web run build`)
e o workflow de GitHub Pages é novo — `ci.yml` e `release.yml` seguem
intactos. **O que falta:** ligar o Pages em Settings → Pages → Source:
GitHub Actions e conferir o deploy no primeiro push.

### 2.8 Ordem de merge

Os commits são lineares e cada um compila sozinho (tokens → backend → UI).
O lote do Android e o do iOS entram depois; o `Cargo.lock` precisa ser
atualizado com `cargo update -p tauri-plugin-tray` (ou `cargo build`) antes do
merge, porque o ambiente sem Rust não o atualizou.
