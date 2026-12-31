/**
 * Fatos do protocolo e do produto.
 *
 * Fonte única desta página: os números vêm do código do repo
 * (`pc/src-tauri/src/protocol/audio.rs`, `pc/src-tauri/src/audio/jitter.rs`,
 * `pc/src-tauri/src/audio/mod.rs`) e da documentação (`docs/arquitetura.md`).
 * Nada aqui é chute: se um número não está no código, ele não entra.
 */

export const PROTOCOL = {
  magic: 0x4d53,
  version: 1,
  headerLen: 16,
  sampleRate: 48000,
  frameMs: 10,
  frameSamples: 480,
  pcmPayloadBytes: 960,
  channels: 1,
  pcmBitrateKbps: 784.0,
  opusBitrateKbps: 38.6,
  ports: {
    discovery: 41234,
    audio: 41235,
    control: 41236,
  },
  targetMinFrames: 2,
  targetMaxFrames: 8,
  maxPlcFrames: 3,
  /** `FADE` do jitter buffer: amostras da rampa de fade-out/fade-in. */
  fadeSamples: 64,
  /** `JitterBuffer::new(FRAME_SAMPLES, FRAME_MS, 30, 100)`. */
  initialTargetMs: 30,
  maxDepthMs: 100,
} as const;

/** Campo do header binário de 16 bytes. */
export interface HeaderField {
  readonly id: string;
  readonly offset: number;
  readonly size: number;
  readonly name: string;
  readonly type: string;
  readonly endianness: string;
  readonly rule: string;
  readonly example: string;
}

export const HEADER_FIELDS: readonly HeaderField[] = [
  {
    id: 'magic',
    offset: 0,
    size: 2,
    name: 'magic',
    type: 'u16',
    endianness: 'Big-Endian',
    rule: 'Constante 0x4D53 ("MS"). Datagrama de outra app é descartado antes de qualquer decode.',
    example: '0x4D53 → 4D 53',
  },
  {
    id: 'version',
    offset: 2,
    size: 1,
    name: 'version',
    type: 'u8',
    endianness: '—',
    rule: 'Versão do formato do header. Qualquer valor diferente de 1 é descartado.',
    example: '1 → 01',
  },
  {
    id: 'flags',
    offset: 3,
    size: 1,
    name: 'flags',
    type: 'bitfield u8',
    endianness: '—',
    rule: 'bit0 = SILENCE (frame de preenchimento), bit1 = MUTED (celular mutado). Os outros bits são ignorados.',
    example: '0b0000_0000 → 00',
  },
  {
    id: 'seq',
    offset: 4,
    size: 4,
    name: 'seq',
    type: 'u32',
    endianness: 'Big-Endian',
    rule: 'Sequência monotônica por sessão, +1 por frame. É a chave do BTreeMap do jitter buffer.',
    example: '42 → 00 00 00 2A',
  },
  {
    id: 'capture_ts',
    offset: 8,
    size: 4,
    name: 'capture_ts',
    type: 'u32',
    endianness: 'Big-Endian',
    rule: 'ms do relógio monotônico do celular. Base do p95 dos deltas que define a profundidade alvo do buffer.',
    example: '1 700 000 000 → 65 53 F1 00',
  },
  {
    id: 'payload_len',
    offset: 12,
    size: 2,
    name: 'payload_len',
    type: 'u16',
    endianness: 'Big-Endian',
    rule: 'Tamanho do payload em bytes. Precisa estar entre 1 e 1472 e bater com o datagrama: len === 16 + payload_len.',
    example: '960 → 03 C0',
  },
  {
    id: 'channels',
    offset: 14,
    size: 1,
    name: 'channels',
    type: 'u8',
    endianness: '—',
    rule: 'Sempre 1 (mono). Outro valor descarta o frame — o protocolo não faz downmix.',
    example: '1 → 01',
  },
  {
    id: 'codec',
    offset: 15,
    size: 1,
    name: 'codec',
    type: 'u8',
    endianness: '—',
    rule: '0 = PCM s16le, 1 = Opus. Codec desconhecido é erro: nunca cai silenciosamente para PCM.',
    example: '0 → 00',
  },
];

/** Presets de rede do simulador. */
export interface SimPreset {
  readonly id: string;
  readonly label: string;
  readonly note: string;
  readonly jitterMs: number;
  readonly lossPct: number;
  readonly fps: number;
}

export const SIM_PRESETS: readonly SimPreset[] = [
  {
    id: 'ideal',
    label: 'LAN 5 GHz (ideal)',
    note: 'RSSI forte, sem perda. O alvo adaptativo fica no piso de 3 frames (30 ms) e o PLC nunca entra.',
    jitterMs: 2,
    lossPct: 0,
    fps: 100,
  },
  {
    id: 'realista',
    label: '2.4 GHz (realista)',
    note: 'Jitter de poucos ms e perda esporádica. O p95 ainda não infla o alvo: o PLC cobre os furos e o áudio não corta.',
    jitterMs: 6,
    lossPct: 0.2,
    fps: 100,
  },
  {
    id: 'congestionado',
    label: 'Wi-Fi congestionado',
    note: 'Vários dispositivos disputando o canal: o p95 infla, o alvo sobe para vários frames e o PLC entra em centenas de lacunas.',
    jitterMs: 30,
    lossPct: 5,
    fps: 96,
  },
  {
    id: 'interferencia',
    label: '2.4 GHz com interferência',
    note: 'Micro-ondas e vizinho em canal sobreposto: reordenação forte, lacunas longas e o buffer passa a secar.',
    jitterMs: 60,
    lossPct: 8,
    fps: 92,
  },
];

/** Etapas do diagrama de sinal. */
export interface PipelineStage {
  readonly id: string;
  readonly index: string;
  readonly title: string;
  readonly where: string;
  readonly data: readonly string[];
  readonly detail: string;
}

export const PIPELINE_STAGES: readonly PipelineStage[] = [
  {
    id: 'mic',
    index: '01',
    title: 'Captura',
    where: 'Celular',
    data: ['10 ms/frame', '480 amostras', '48 kHz mono'],
    detail:
      'O celular captura em blocos de 10 ms (480 amostras a 48 kHz, mono) e envia na hora: sem agrupamento, sem retransmissão, sem retry. O capture_ts é o relógio monotônico do aparelho no instante do bloco.',
  },
  {
    id: 'udp',
    index: '02',
    title: 'Transporte',
    where: 'UDP unicast :41235',
    data: ['seq++', '16 B header', '976 B datagrama'],
    detail:
      'Um datagrama UDP por frame: 16 bytes de header + 960 bytes de PCM s16le (976 B). O emissor não espera confirmação — se o Wi-Fi saturar, o kernel descarta e o PC vê a lacuna.',
  },
  {
    id: 'jitter',
    index: '03',
    title: 'Jitter buffer',
    where: 'PC (Rust)',
    data: ['alvo 2–8 frames', 'p95 → alvo', 'PLC ≤ 3 frames'],
    detail:
      'Mapa de frames indexado por seq absoluta. O alvo de profundidade vem do p95 dos deltas de capture_ts (janela de 100 frames) e é limitado a 2–8 frames. Lacuna vira PLC: silêncio com fade de 64 amostras, no máximo 3 frames.',
  },
  {
    id: 'cable',
    index: '04',
    title: 'Saída',
    where: 'VB-Cable / PipeWire',
    data: ['48 kHz', 'CABLE Input', 'CABLE Output'],
    detail:
      'cpal/WASAPI escreve num cabo virtual. O PC escreve em CABLE Input; o par CABLE Output aparece como microfone para Discord, OBS e jogos. No Linux, o par equivalente é o null-sink do PipeWire.',
  },
];

/** Comparativo honesto: ordem de grandeza, não benchmark. */
export interface CompareRow {
  readonly label: string;
  readonly lan: string;
  readonly cloud: string;
  readonly bluetooth: string;
}

export const COMPARE_ROWS: readonly CompareRow[] = [
  {
    label: 'Latência típica',
    lan: '65–130 ms ponta a ponta (orçamento medido do projeto)',
    cloud: '80–250 ms — o áudio faz ida e volta ao servidor',
    bluetooth: '100–300 ms em HFP; 30–80 ms só com LE Audio e codec de banda larga',
  },
  {
    label: 'Jitter',
    lan: '1–20 ms na LAN, absorvido pelo buffer',
    cloud: '5–40 ms, varia com a rota e a carga do servidor',
    bluetooth: '10–60 ms conforme o codec e o agendamento da pilha',
  },
  {
    label: 'Privacidade',
    lan: 'O áudio não sai da sua rede. Nada é gravado no caminho.',
    cloud: 'O áudio trafega por servidores de terceiros — fora do seu controle',
    bluetooth: 'Fica no par sem servidor, mas o codec e a pilha são do fabricante',
  },
  {
    label: 'CPU',
    lan: 'PCM: zero encode. Opus: complexidade 5 no celular',
    cloud: 'Encode + decode + transcode em vários pontos',
    bluetooth: 'Codec da pilha (mSBC/LC3). Codecs de banda larga custam mais CPU',
  },
  {
    label: 'Dependências',
    lan: 'Um cabo virtual (VB-Cable / PipeWire / BlackHole)',
    cloud: 'App do serviço, conta, plano e credencial',
    bluetooth: 'Pareamento e o driver de áudio do sistema',
  },
  {
    label: 'Falha típica',
    lan: 'Firewall bloqueando o UDP — é o sintoma mais comum',
    cloud: 'Rede lenta derruba a sessão no meio da call',
    bluetooth: 'Troca de codec de banda larga corta ~20 ms de áudio',
  },
];

/** Matriz de drivers de cabo virtual por plataforma. */
export interface DriverRow {
  readonly os: string;
  readonly driver: string;
  readonly writeTo: string;
  readonly readFrom: string;
  readonly verified: boolean;
  readonly note: string;
}

export const DRIVER_ROWS: readonly DriverRow[] = [
  {
    os: 'Windows',
    driver: 'VB-Cable (VB-Audio)',
    writeTo: 'CABLE Input',
    readFrom: 'CABLE Output',
    verified: true,
    note: 'O Micshare prefere o cabo virtual por nome (CABLE Input / VB-Audio / Virtual Cable). O driver é donationware e não é redistribuído: o instalador só detecta e instrui.',
  },
  {
    os: 'Linux',
    driver: 'PipeWire — module-null-sink / pw-loopback',
    writeTo: 'micshare_sink (null sink)',
    readFrom: 'micshare_sink.monitor',
    verified: false,
    note: 'O cpal fala ALSA/PipeWire e o null-sink é o par correto, mas o caminho de áudio real não foi exercitado aqui.',
  },
  {
    os: 'macOS',
    driver: 'BlackHole 2ch',
    writeTo: 'BlackHole 2ch',
    readFrom: 'BlackHole 2ch',
    verified: false,
    note: 'Opção gratuita e open source; o app iOS ainda não tem build assinado distribuído.',
  },
  {
    os: 'macOS',
    driver: 'Loopback (Closed-Box)',
    writeTo: 'Loopback (dispositivo de saída)',
    readFrom: 'Loopback (dispositivo de entrada)',
    verified: false,
    note: 'Alternativa paga ao BlackHole, com mais controles de roteamento.',
  },
];

/** Passos de firewall. */
export interface FirewallStep {
  readonly index: string;
  readonly title: string;
  readonly platform: string;
  readonly body: string;
  readonly command?: string;
}

export const FIREWALL_STEPS: readonly FirewallStep[] = [
  {
    index: '01',
    title: 'Libere o executável no Firewall do Windows',
    platform: 'Windows',
    body: 'Configurações do Firewall do Windows > Permitir um aplicativo pelo Firewall > Alterar > marque o Micshare em Redes privadas. O app só abre a porta UDP; a interface de configuração do Windows é a forma confiável de criar a regra. O erro mais comum é mexer no perfil "Público" em vez do "Privado" — a rede doméstica normalmente é Privada.',
    command:
      'New-NetFirewallRule -DisplayName "Micshare" -Direction Inbound -Program "<caminho>\\micshare-pc-ui.exe" -Action Allow -Profile Private',
  },
  {
    index: '02',
    title: 'Libere as portas UDP no firewall do Linux',
    platform: 'Linux',
    body: 'A regra precisa existir para 41235/udp (áudio). A 41234/udp (beacon de descoberta) é broadcast: em algumas distros a entrada de broadcast já é liberada, mas vale conferir. O comando exato depende da distro.',
    command:
      'sudo ufw allow 41235/udp && sudo ufw allow 41234/udp\nsudo firewall-cmd --add-port=41235/udp --permanent && sudo firewall-cmd --reload',
  },
  {
    index: '03',
    title: 'Rede corporativa com isolamento de AP bloqueia tudo',
    platform: 'Rede',
    body: 'Client isolation / AP isolation existe para impedir que um dispositivo fale com outro na mesma rede. Nesses casos o celular não alcança o PC: nem o beacon de descoberta, nem o áudio UDP, nem o WebSocket de controle. Nenhuma configuração de firewall no PC resolve — o pacote nem chega. O caminho é informar o IP do PC manualmente, ou usar uma rede sem isolamento (casa, hotspot do celular).',
  },
];
