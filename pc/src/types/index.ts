export interface ServerConfig {
  audioPort: number;
  ctrlPort: number;
  deviceSubstring: string | null;
  name: string | null;
  /** Codec preferido nas sessões novas: `pcm16` (padrão) ou `opus`. */
  codec: 'pcm16' | 'opus';
}

export interface ServerStats {
  running: boolean;
  sessions: number;
  jitter: JitterMetrics;
  fps: number;
  lossPct: number;
  deviceName: string;
  muted: boolean;
  /** Volume fixed-point do backend: 1000 = 100%, 4000 = 400%. */
  volume: number;
  /** Reconexões (novos `hello` de IPs que já se conectaram). */
  reconnects: number;
  /** Latência de rede mediana (capture → chegada no PC), em ms. */
  latencyMs: number;
  /** Latência de rede p95, em ms. */
  latencyP95Ms: number;
  /** Codecs que o PC pode oferecer (PCM sempre; Opus só se comprovado). */
  codecAllowed: string[];
  /** Codec que o operador permite nas sessões novas. */
  codecConfigured: string;
  /** Motivo do autoteste: versão do libopus quando passou, erro quando não. */
  codecReason: string;
  /** Codecs em vigor nas sessões conectadas agora. */
  codecSessions: string[];
}

export interface JitterMetrics {
  received: number;
  lost: number;
  gaps: number;
  bufferMs: number;
  underruns: number;
  fastForwards: number;
  flushes: number;
  /** Reancoragens após quebra de sequência (o celular reiniciou a contagem). */
  resyncs: number;
  /** Frames recebidos por segundo (janela de 1 s). */
  receivedFps: number;
  /** Datagramas descartados por virem de um IP sem sessão de controle. */
  rejected: number;
  /** Datagramas descartados por header inválido ou codec não aceito. */
  malformed: number;
  /** Frames com codec diferente do negociado na sessão. */
  wrongCodec: number;
  /** Pacotes recusados pelo decoder Opus. */
  decodeErrors: number;
  /** Frames aceitos dentro da janela de troca de codec. */
  codecTransitions: number;
}

export interface AudioDevice {
  name: string;
  isDefault: boolean;
  /**
   * `true` se o dispositivo é um cabo virtual de áudio (VB-Cable, VoiceMeeter).
   * É nele que o áudio deve ser direcionado para ser capturado como
   * microfone pelo Discord/OBS/Zoom.
   */
  isVirtualCable: boolean;
}

export interface LogEntry {
  id: number;
  timestamp: Date;
  level: 'info' | 'warn' | 'error';
  message: string;
}

export interface DiscoveryStatus {
  sent: number;
  probesAnswered: number;
  enabled: boolean;
  /** `true` quando o anúncio está pausado por haver sessão de controle ativa. */
  suspended: boolean;
}

export interface CommandError {
  code: string;
  message: string;
}

export interface StatusEvent {
  running: boolean;
  error: CommandError | null;
}

/** Nível do áudio que entra no PC (dBFS), publicado a 25 Hz. */
export interface LevelSnapshot {
  /** Pico instantâneo (dBFS, piso em -60). */
  peakDbfs: number;
  /** RMS da janela (dBFS, piso em -60). */
  rmsDbfs: number;
  /** Pico retido — peak hold (dBFS, piso em -60). */
  holdDbfs: number;
  /** `true` quando algum frame tocou 0 dBFS. */
  clipped: boolean;
}

/** Identidade do host na LAN — o topo do console mostra isso. */
export interface HostInfo {
  /** Nome anunciado no beacon (hostname do PC). */
  name: string;
  /** IP IPv4 do host na LAN (`null` se só houver loopback). */
  ip: string | null;
  discoveryPort: number;
  audioPort: number;
  controlPort: number;
  /** `true` quando o ícone de bandeja existe (senão o botão fica desabilitado). */
  tray: boolean;
}

/** Sessão de controle ativa (um celular conectado). */
export interface SessionInfo {
  id: string;
  /** IP do celular. */
  ip: string;
  /** Codec negociado na sessão. */
  codec: string;
  /** Instante da conexão (serializado pelo `SystemTime` do Rust). */
  connectedAt: { secs_since_epoch: number; nanos_since_epoch: number };
}

/** Resultado do autoteste do caminho interno do PC. */
export interface LoopbackReport {
  ok: boolean;
  expectedDbfs: number;
  measuredDbfs: number;
  toleranceDb: number;
  detail: string;
}
