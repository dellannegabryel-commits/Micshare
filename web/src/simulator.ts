/**
 * Modelo do jitter buffer do PC.
 *
 * Porto direto de `pc/src-tauri/src/audio/jitter.rs`: o alvo adaptativo, o
 * fast-forward, o PLC com fade e o decaimento por estabilidade sao os mesmos
 * numeros do Rust — nao uma aproximacao "parecida".
 *
 * O que este arquivo NAO e: uma medicao. E uma simulacao deterministica da
 * rede (atraso uniforme + perda) contra o mesmo algoritmo do PC.
 */

import { PROTOCOL } from './data';

const FRAME_MS = PROTOCOL.frameMs;
const FRAME_SAMPLES = PROTOCOL.frameSamples;
const FADE = PROTOCOL.fadeSamples;
const MAX_PLC_FRAMES = PROTOCOL.maxPlcFrames;
const TARGET_MIN = PROTOCOL.targetMinFrames;
const TARGET_MAX = PROTOCOL.targetMaxFrames;
const TARGET_INITIAL = Math.ceil(PROTOCOL.initialTargetMs / FRAME_MS);
/** `JitterBuffer::new(.., max_ms = 100)` → 10 frames. */
const MAX_FRAMES = Math.ceil(PROTOCOL.maxDepthMs / FRAME_MS);
/** Janela deslizante dos deltas de `capture_ts`. */
const TS_WINDOW = 100;
/** Pop's estaveis antes de baixar 1 degrau do alvo (~2 s a 100 pops/s). */
const STABLE_POPS_TO_DECAY = 200;
/** Atraso de base da rede: uma LAN domestica entrega em poucos ms. */
const BASE_DELAY_MS = 3;

export interface SimConfig {
  /** Atraso extra uniforme por frame, em ms (0 = sem jitter). */
  readonly jitterMs: number;
  /** Percentual de datagramas descartados no caminho. */
  readonly lossPct: number;
  /** Frames capturados por segundo pelo celular (100 = 48 kHz em 10 ms). */
  readonly fps: number;
}

export type FrameFate = 'played' | 'plc' | 'lost' | 'ff';

export interface TimelineCell {
  readonly seq: number;
  readonly fate: FrameFate;
}

export interface SimResult {
  /** Profundidade alvo do buffer, em frames (2..8). */
  readonly targetFrames: number;
  /** Profundidade alvo em ms. */
  readonly targetMs: number;
  /** p95 dos deltas de `capture_ts` (janela de 100 frames), em ms. */
  readonly p95DeltaMs: number;
  /** `p95 - frame_ms`: o que o algoritmo chama de jitter. */
  readonly jitterMs: number;
  /** Profundidade media do buffer durante a simulacao, em ms. */
  readonly depthAvgMs: number;
  /** Profundidade maxima observada, em ms. */
  readonly depthMaxMs: number;
  /** Latencia que o buffer adiciona ao caminho (profundidade media). */
  readonly addedLatencyMs: number;
  /** Lacunas de sequencia detectadas. */
  readonly gaps: number;
  /** Lacunas maiores que 3 frames (o excedente e comprimido, nao emitido). */
  readonly clippedGaps: number;
  /** Frames de 10 ms preenchidos por PLC (silencio com fade). */
  readonly plcFrames: number;
  /** Percentual do tempo com PLC ativo. */
  readonly plcPercent: number;
  /** Frames perdidos na rede. */
  readonly lost: number;
  /** Frames descartados pelo fast-forward (buffer atrasado). */
  readonly fastForwards: number;
  /** Leituras com buffer vazio (silencio sem PLC). */
  readonly underruns: number;
  /** Reancoragens da linha do tempo. */
  readonly resyncs: number;
  /** Datagramas que chegaram no PC. */
  readonly received: number;
  /** Duracao simulada, em segundos. */
  readonly durationS: number;
  /** Ultimos frames, com o destino de cada um. */
  readonly timeline: readonly TimelineCell[];
}

/** PRNG deterministico (mulberry32): o mesmo preset da o mesmo resultado. */
function mulberry32(seed: number): () => number {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

interface PendingFrame {
  readonly seq: number;
  readonly captureTs: number;
}

/**
 * Buffer de jitter — mesma maquina de estados do Rust.
 *
 * O conteudo do frame e irrelevante para a contabilidade (todos os frames
 * valem 480 amostras), entao o modelo so carrega metadados.
 */
class JitterBufferModel {
  targetFrames = TARGET_INITIAL;
  readonly maxFrames = MAX_FRAMES;
  private tsDeltas: number[] = [];
  private lastCaptureTs: number | null = null;
  private lastPushSeq: number | null = null;
  private readonly pending = new Map<number, PendingFrame>();
  private nextSeq: number | null = null;
  private warm = false;
  private current: PendingFrame | null = null;
  private currentOffset = 0;
  private tailHold = 0;
  private fadeOutLeft = 0;
  private plcLeft = 0;
  private plcNext: PendingFrame | null = null;
  private fadeInLeft = 0;
  private stablePops = 0;

  received = 0;
  lost = 0;
  gaps = 0;
  underruns = 0;
  fastForwards = 0;
  resyncs = 0;
  plcSamples = 0;
  clippedGaps = 0;
  readonly fate = new Map<number, FrameFate>();

  /** `push_with_ts` — insere um frame recebido. */
  push(seq: number, captureTs: number): void {
    this.received += 1;

    const abs = seq;
    if (this.nextSeq !== null && abs < this.nextSeq) {
      this.lost += 1;
      if (this.nextSeq - abs > this.maxFrames) {
        // O emissor reiniciou a contagem: reancora em vez de descartar tudo.
        this.resync();
        this.nextSeq = abs;
      } else {
        this.fate.set(seq, 'lost');
        return;
      }
    }

    // O p95 so enxerga frames consecutivos em sequencia: perda e reordenacao
    // nao podem ser confundidas com jitter.
    const consecutive = this.lastPushSeq !== null && seq === this.lastPushSeq + 1;
    if (consecutive && this.lastCaptureTs !== null) {
      const delta = captureTs - this.lastCaptureTs;
      if (delta > 0 && delta <= FRAME_MS * 4) {
        this.tsDeltas.push(delta);
        if (this.tsDeltas.length > TS_WINDOW) {
          this.tsDeltas.shift();
        }
        this.adaptTarget();
      }
    }
    this.lastCaptureTs = captureTs;
    this.lastPushSeq = seq;

    this.pending.set(abs, { seq, captureTs });

    // Fast-forward: descarta o frame mais antigo quando a profundidade passa
    // do alvo + 3 (limitado por max_frames).
    const ffThreshold = Math.min(this.targetFrames + 3, this.maxFrames);
    while (this.pending.size > ffThreshold) {
      const oldest = this.firstKey();
      if (oldest === undefined) {
        break;
      }
      this.pending.delete(oldest);
      this.fastForwards += 1;
      this.fate.set(oldest, 'ff');
    }
  }

  /** `adapt_target` — p95 dos deltas, alvo em 2..8 frames. */
  private adaptTarget(): void {
    if (this.tsDeltas.length < 2) {
      return;
    }
    const sorted = [...this.tsDeltas].sort((a, b) => a - b);
    const rank = Math.ceil((sorted.length * 95) / 100) - 1;
    const p95 = sorted[Math.min(Math.max(rank, 0), sorted.length - 1)];
    const jitterMs = Math.max(0, p95 - FRAME_MS);
    const extra = Math.floor(jitterMs / FRAME_MS);
    const next = Math.min(TARGET_MAX, Math.max(TARGET_MIN, 3 + extra));
    this.targetFrames = Math.min(Math.max(next, 1), this.maxFrames);
  }

  /** `pop_into` — consome 480 amostras (10 ms) do buffer. */
  pop(): 'warmup' | 'data' | 'underrun' {
    let written = 0;
    let underrun = false;

    if (!this.warm) {
      if (this.pending.size < this.targetFrames) {
        return 'warmup';
      }
      this.warm = true;
      this.nextSeq = this.firstKey() ?? null;
    }

    while (written < FRAME_SAMPLES) {
      // 1) Fade-out da cauda retida: rampa 1→0 (termina em 0 exato).
      if (this.fadeOutLeft > 0) {
        const available = this.current ? FRAME_SAMPLES - this.currentOffset : 0;
        const take = Math.min(FRAME_SAMPLES - written, this.fadeOutLeft, available);
        written += take;
        this.currentOffset += take;
        this.fadeOutLeft -= take;
        continue;
      }

      // 2) PLC: silencio puro.
      if (this.plcLeft > 0) {
        const take = Math.min(FRAME_SAMPLES - written, this.plcLeft);
        written += take;
        this.plcLeft -= take;
        this.plcSamples += take;
        continue;
      }

      // 3) Reproducao do frame atual (fade-in na retomada).
      const playable = FRAME_SAMPLES - this.tailHold;
      if (this.current !== null && this.currentOffset < playable) {
        const take = Math.min(FRAME_SAMPLES - written, playable - this.currentOffset);
        written += take;
        this.currentOffset += take;
        if (this.fadeInLeft > 0) {
          this.fadeInLeft = Math.max(0, this.fadeInLeft - take);
        }
        continue;
      }

      // 4) Fim do frame: decide o que vem a seguir.
      if (this.tailHold > 0) {
        const available = this.firstKey();
        if (available === undefined) {
          this.tailHold = 0;
          continue;
        }
        const expected = this.nextSeq ?? available;
        if (available < expected) {
          this.pending.delete(available);
          this.lost += 1;
          this.fate.set(available, 'lost');
          continue;
        }
        const gap = available - expected;
        if (gap === 0) {
          this.tailHold = 0;
          continue;
        }
        // Lacuna real: conta a perda, resgata o frame disponivel e programa
        // o PLC limitado.
        this.gaps += gap;
        if (gap > MAX_PLC_FRAMES) {
          this.clippedGaps += 1;
        }
        const real = this.pending.get(available);
        this.pending.delete(available);
        this.nextSeq = available + 1;
        this.fadeOutLeft = this.tailHold;
        this.tailHold = 0;
        const plcFrames = Math.min(gap, MAX_PLC_FRAMES);
        this.plcLeft = plcFrames * FRAME_SAMPLES;
        this.plcNext = real ?? null;
        for (let s = expected; s < available; s += 1) {
          this.fate.set(s, s < expected + plcFrames ? 'plc' : 'lost');
        }
        continue;
      }

      // 5) Proximo frame: o resgatado do PLC (com fade-in) ou o primeiro pendente.
      if (this.plcNext !== null) {
        this.current = this.plcNext;
        this.plcNext = null;
        this.currentOffset = 0;
        this.tailHold = FADE;
        this.fadeInLeft = FADE;
        this.nextSeq = this.current.seq + 1;
        this.fate.set(this.current.seq, 'played');
        continue;
      }
      const available = this.firstKey();
      if (available === undefined) {
        underrun = true;
        this.underruns += 1;
        this.nextSeq = null;
        break;
      }
      const frame = this.pending.get(available);
      if (frame === undefined) {
        break;
      }
      this.pending.delete(available);
      this.current = frame;
      this.currentOffset = 0;
      this.tailHold = FADE;
      this.nextSeq = available + 1;
      this.fate.set(available, 'played');
    }

    if (underrun) {
      this.stablePops = 0;
      // Faltou folga: o alvo sobe 1 frame (ate o teto adaptativo).
      this.targetFrames = Math.min(TARGET_MAX, Math.max(TARGET_MIN, this.targetFrames + 1));
      return 'underrun';
    }

    // Backlog: o alvo so cai quando a leitura esta estavel.
    const stable =
      this.plcLeft === 0 &&
      this.plcNext === null &&
      this.fadeOutLeft === 0 &&
      this.pending.size <= this.targetFrames;
    if (stable) {
      this.stablePops += 1;
      if (this.stablePops >= STABLE_POPS_TO_DECAY && this.targetFrames > TARGET_MIN) {
        this.targetFrames -= 1;
        this.stablePops = 0;
      }
    } else {
      this.stablePops = 0;
    }
    return 'data';
  }

  /** Reancora a linha do tempo depois de uma quebra de sequencia. */
  private resync(): void {
    this.pending.clear();
    this.current = null;
    this.currentOffset = 0;
    this.tailHold = 0;
    this.fadeOutLeft = 0;
    this.plcLeft = 0;
    this.plcNext = null;
    this.fadeInLeft = 0;
    this.nextSeq = null;
    this.warm = false;
    this.tsDeltas = [];
    this.lastCaptureTs = null;
    this.lastPushSeq = null;
    this.stablePops = 0;
    this.resyncs += 1;
  }

  /**
   * Profundidade do buffer em frames: os frames que ainda vao tocar mais o
   * frame que o sink acabou de entregar ao dispositivo (sao 10 ms de audio
   * na frente do alto-falante).
   */
  depthFrames(): number {
    return this.pending.size + (this.current === null ? 0 : 1);
  }

  p95(): number {
    if (this.tsDeltas.length === 0) {
      return FRAME_MS;
    }
    const sorted = [...this.tsDeltas].sort((a, b) => a - b);
    const rank = Math.ceil((sorted.length * 95) / 100) - 1;
    return sorted[Math.min(Math.max(rank, 0), sorted.length - 1)];
  }

  private firstKey(): number | undefined {
    for (const key of this.pending.keys()) {
      return key;
    }
    return undefined;
  }
}

/** Roda a simulacao completa e devolve as metricas. */
export function simulate(config: SimConfig, durationS = 20): SimResult {
  const rng = mulberry32(0x5eed);
  const buffer = new JitterBufferModel();
  const period = 1000 / config.fps;

  interface Arrival {
    readonly time: number;
    readonly seq: number;
    readonly captureTs: number;
  }
  const arrivals: Arrival[] = [];

  const total = Math.floor(durationS * 1000);
  for (let i = 0; i * period < total; i += 1) {
    const nominal = i * period;
    // Atraso uniforme [0, jitterMs], como o `--jitter-ms` do `lossy_client`.
    const delay = BASE_DELAY_MS + Math.floor(rng() * (config.jitterMs + 1));
    const sendTime = nominal + delay;
    // A sequencia avanca mesmo com o frame perdido: o PC precisa ver a lacuna.
    if (rng() * 100 < config.lossPct) {
      continue;
    }
    arrivals.push({ time: sendTime, seq: i, captureTs: Math.round(sendTime) });
  }
  // Ordena por instante de chegada: a rede reordena (um frame mais novo pode
  // chegar antes de um mais velho) e o receptor precisa ver isso — o
  // `BTreeMap` do Rust ordena por `seq`, nao por hora de chegada.
  arrivals.sort((a, b) => a.time - b.time || a.seq - b.seq);

  let arrivalIdx = 0;
  let depthSum = 0;
  let depthMax = 0;
  let pops = 0;

  // Evento a evento: cada datagrama entra no buffer no instante exato em que
  // chega, e o sink le um frame a cada 10 ms. Sem isso a insercao ficaria
  // presa a uma grade de 10 ms e o buffer perderia frames por conta propria.
  for (;;) {
    const nextPop = pops * FRAME_MS;
    const nextArrival =
      arrivalIdx < arrivals.length ? arrivals[arrivalIdx].time : Number.POSITIVE_INFINITY;

    if (nextArrival <= nextPop) {
      const arrival = arrivals[arrivalIdx];
      arrivalIdx += 1;
      if (arrival !== undefined) {
        buffer.push(arrival.seq, arrival.captureTs);
      }
      continue;
    }

    if (nextPop >= total) {
      break;
    }

    // A profundidade e medida depois do pop, como o `buffer_ms` do Rust.
    buffer.pop();
    const depth = buffer.depthFrames();
    depthSum += depth;
    if (depth > depthMax) {
      depthMax = depth;
    }
    pops += 1;
  }

  const ticks = pops;

  const depthAvgMs = ticks > 0 ? Math.round((depthSum / ticks) * FRAME_MS) : 0;
  const p95DeltaMs = buffer.p95();
  const plcFrames = Math.round(buffer.plcSamples / FRAME_SAMPLES);

  const timeline: TimelineCell[] = [];
  const lastSeq = arrivals.length > 0 ? arrivals[arrivals.length - 1]?.seq ?? 0 : 0;
  const from = Math.max(0, lastSeq - 119);
  for (let seq = from; seq <= lastSeq; seq += 1) {
    const fate = buffer.fate.get(seq);
    if (fate !== undefined) {
      timeline.push({ seq, fate });
    }
  }

  return {
    targetFrames: buffer.targetFrames,
    targetMs: buffer.targetFrames * FRAME_MS,
    p95DeltaMs,
    jitterMs: Math.max(0, p95DeltaMs - FRAME_MS),
    depthAvgMs,
    depthMaxMs: depthMax * FRAME_MS,
    addedLatencyMs: depthAvgMs,
    gaps: buffer.gaps,
    clippedGaps: buffer.clippedGaps,
    plcFrames,
    plcPercent: ticks > 0 ? Math.round((buffer.plcSamples / (ticks * FRAME_SAMPLES)) * 1000) / 10 : 0,
    lost: buffer.lost,
    fastForwards: buffer.fastForwards,
    underruns: buffer.underruns,
    resyncs: buffer.resyncs,
    received: buffer.received,
    durationS,
    timeline,
  };
}

/** Estado inicial do simulador na pagina (o preset "2.4 GHz realista"). */
export const DEFAULT_SIM_CONFIG: SimConfig = {
  jitterMs: 6,
  lossPct: 0.2,
  fps: 100,
};
