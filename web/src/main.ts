/**
 * Arranque da pagina: liga o simulador, o visualizador do header e o
 * diagrama de sinal.
 */

import './styles.css';

import { initDiagram } from './diagram';
import { initHeaderViewer } from './header';
import { initSections } from './sections';
import { SIM_PRESETS } from './data';
import { DEFAULT_SIM_CONFIG, simulate } from './simulator';
import type { SimConfig, SimResult } from './simulator';

function requireEl<T extends Element = HTMLElement>(id: string): T {
  const el = document.getElementById(id);
  if (el === null) {
    throw new Error(`elemento #${id} nao encontrado`);
  }
  return el as unknown as T;
}

function fmt(value: number, digits = 0): string {
  return value.toLocaleString('pt-BR', {
    minimumFractionDigits: digits,
    maximumFractionDigits: digits,
  });
}

/* ---------------------------------------------------------------- simulador */

interface SimDom {
  readonly jitter: HTMLInputElement;
  readonly loss: HTMLInputElement;
  readonly fps: HTMLInputElement;
  readonly jitterOut: HTMLOutputElement;
  readonly lossOut: HTMLOutputElement;
  readonly fpsOut: HTMLOutputElement;
  readonly tiles: Readonly<Record<string, HTMLElement>>;
  readonly timeline: HTMLElement;
  readonly note: HTMLElement;
  readonly status: HTMLElement;
  readonly presetsEl: HTMLElement;
  readonly presetNote: HTMLElement;
  readonly latencyHint: HTMLElement;
}

function tile(dom: SimDom, key: string, value: string, unit: string): void {
  const el = dom.tiles[key];
  if (el === undefined) {
    return;
  }
  el.innerHTML = `<span class="tile__value ms-data">${value}</span><span class="tile__unit ms-data">${unit}</span>`;
}

function renderTimeline(dom: SimDom, result: SimResult): void {
  const cells = result.timeline
    .map((cell) => `<span class="tl__cell tl__cell--${cell.fate}"></span>`)
    .join('');
  dom.timeline.innerHTML = `<div class="tl__row">${cells}</div>`;
  const label = `Últimos ${result.timeline.length} frames: ${result.timeline.filter((c) => c.fate === 'played').length} tocados, ${result.timeline.filter((c) => c.fate === 'plc').length} preenchidos por PLC, ${result.timeline.filter((c) => c.fate === 'lost').length} perdidos, ${result.timeline.filter((c) => c.fate === 'ff').length} descartados por fast-forward.`;
  dom.timeline.setAttribute('role', 'img');
  dom.timeline.setAttribute('aria-label', label);
}

function renderNote(dom: SimDom, result: SimResult): void {
  const parts: string[] = [];

  if (result.gaps > 0) {
    parts.push(
      `<strong>${fmt(result.gaps)} lacuna(s) de sequência.</strong> A cauda do frame anterior toca com fade-out de 64 amostras (1,3 ms) e entra o PLC: silêncio puro, no máximo 3 frames (30 ms). O frame real resgatado volta com fade-in. Sem a rampa, o degrau entre o último sample real e o silêncio seria um clique por pacote perdido — com a rampa, é uma curva.`,
    );
  } else {
    parts.push(
      'Nenhuma lacuna nesta simulação: todo frame chegou a tempo e a cauda retida tocou cheia, sem fade-out nem PLC.',
    );
  }

  if (result.clippedGaps > 0) {
    parts.push(
      `${fmt(result.clippedGaps)} lacuna(s) passou(aram) de 3 frames: o excedente foi comprimido — o áudio nunca vira silêncio permanente, mas houve um salto no tempo.`,
    );
  }
  if (result.underruns > 0) {
    parts.push(
      `<strong>${fmt(result.underruns)} underrun(s):</strong> o buffer secou antes de encher. O código trata isso aumentando o alvo em 1 frame, até o teto de 8 — reduzir para o mínimo só garantiria o próximo underrun.`,
    );
  }
  if (result.fastForwards > 0) {
    parts.push(
      `${fmt(result.fastForwards)} fast-forward(s): a fila passou do alvo + 3 frames e o mais antigo foi descartado. A fila nunca acumula.`,
    );
  }
  if (result.resyncs > 0) {
    parts.push(
      `${fmt(result.resyncs)} reancoragem(ns): o emissor reiniciou a contagem de sequência (o serviço de captura do Android é recriado). O buffer detecta o salto para trás e reancora no frame atual — a reprodução continua, sem desaquecer.`,
    );
  } else {
    parts.push(
      'Nenhuma reancoragem: o contador só dispara quando o emissor reinicia a contagem de sequência, e aqui a simulação mexe só na rede. A reancoragem da lacuna acontece a cada furo: o primeiro frame que chega depois do buraco é resgatado e toca logo após o PLC.',
    );
  }

  dom.note.innerHTML = parts.map((part) => `<p>${part}</p>`).join('');
}

function renderStatus(dom: SimDom, result: SimResult): void {
  let level: 'ok' | 'warn' | 'bad' = 'ok';
  let text = 'Estável: o buffer segura o stream sem lacuna.';
  if (result.underruns > 0) {
    level = 'bad';
    text = 'Buffer seco: houve underrun — o áudio saiu com corte.';
  } else if (result.gaps > 0 || result.fastForwards > 0) {
    level = 'warn';
    text = 'Tolerável: o PLC cobriu as lacunas, sem corte audível.';
  }
  dom.status.dataset.level = level;
  dom.status.textContent = text;
}

function renderSim(dom: SimDom, config: SimConfig): void {
  const result = simulate(config);

  tile(dom, 'target', fmt(result.targetFrames), 'frames');
  tile(dom, 'target-ms', fmt(result.targetMs), 'ms');
  tile(dom, 'p95', fmt(result.p95DeltaMs), 'ms');
  tile(dom, 'latency', fmt(result.addedLatencyMs), 'ms');
  dom.latencyHint.textContent = `ms · profundidade média (máx. ${fmt(result.depthMaxMs)})`;
  tile(dom, 'plc', fmt(result.plcFrames), 'frames');
  tile(dom, 'plc-pct', fmt(result.plcPercent, 1), '%');
  tile(dom, 'underrun', fmt(result.underruns), 'eventos');
  tile(dom, 'ff', fmt(result.fastForwards), 'eventos');
  tile(dom, 'gaps', fmt(result.gaps), 'lacunas');
  tile(dom, 'resync', fmt(result.resyncs), 'eventos');
  tile(dom, 'received', fmt(result.received), 'frames');
  tile(dom, 'lost', fmt(result.lost), 'frames');

  renderTimeline(dom, result);
  renderNote(dom, result);
  renderStatus(dom, result);
}

function initSimulator(): void {
  const dom: SimDom = {
    jitter: requireEl<HTMLInputElement>('sim-jitter'),
    loss: requireEl<HTMLInputElement>('sim-loss'),
    fps: requireEl<HTMLInputElement>('sim-fps'),
    jitterOut: requireEl<HTMLOutputElement>('sim-jitter-out'),
    lossOut: requireEl<HTMLOutputElement>('sim-loss-out'),
    fpsOut: requireEl<HTMLOutputElement>('sim-fps-out'),
    tiles: {
      target: requireEl('out-target'),
      'target-ms': requireEl('out-target-ms'),
      p95: requireEl('out-p95'),
      latency: requireEl('out-latency'),
      plc: requireEl('out-plc'),
      'plc-pct': requireEl('out-plc-pct'),
      underrun: requireEl('out-underrun'),
      ff: requireEl('out-ff'),
      gaps: requireEl('out-gaps'),
      resync: requireEl('out-resync'),
      received: requireEl('out-received'),
      lost: requireEl('out-lost'),
    },
    timeline: requireEl('sim-timeline'),
    note: requireEl('sim-note'),
    status: requireEl('sim-status'),
    presetsEl: requireEl('sim-presets'),
    presetNote: requireEl('sim-preset-note'),
    latencyHint: requireEl('latency-hint'),
  };

  const readConfig = (): SimConfig => ({
    jitterMs: Number(dom.jitter.value),
    lossPct: Number(dom.loss.value),
    fps: Number(dom.fps.value),
  });

  const syncOutputs = (config: SimConfig): void => {
    dom.jitterOut.textContent = `${fmt(config.jitterMs)} ms`;
    dom.lossOut.textContent = `${fmt(config.lossPct, 1)} %`;
    dom.fpsOut.textContent = `${fmt(config.fps)} fps`;
  };

  const update = (): void => {
    const config = readConfig();
    syncOutputs(config);
    renderSim(dom, config);
  };

  for (const input of [dom.jitter, dom.loss, dom.fps]) {
    input.addEventListener('input', update);
  }

  // Os presets sao renderizados aqui: o rotulo e a nota vem do mesmo lugar
  // que o resto dos dados da pagina.
  dom.presetsEl.innerHTML = SIM_PRESETS.map(
    (preset) =>
      `<button type="button" class="btn btn--ghost" data-preset="${preset.id}" aria-pressed="false">${preset.label}</button>`,
  ).join('');

  for (const button of Array.from(dom.presetsEl.querySelectorAll<HTMLButtonElement>('[data-preset]'))) {
    button.addEventListener('click', () => {
      const preset = SIM_PRESETS.find((item) => item.id === button.dataset.preset);
      if (preset === undefined) {
        return;
      }
      dom.jitter.value = String(preset.jitterMs);
      dom.loss.value = String(preset.lossPct);
      dom.fps.value = String(preset.fps);
      for (const other of Array.from(dom.presetsEl.querySelectorAll<HTMLButtonElement>('[data-preset]'))) {
        other.classList.toggle('is-active', other === button);
        other.setAttribute('aria-pressed', other === button ? 'true' : 'false');
      }
      dom.presetNote.textContent = preset.note;
      update();
    });
  }

  const initialPreset = SIM_PRESETS.find((item) => item.id === 'realista');
  if (initialPreset !== undefined) {
    dom.presetNote.textContent = initialPreset.note;
    const initialButton = dom.presetsEl.querySelector<HTMLButtonElement>('[data-preset="realista"]');
    initialButton?.classList.add('is-active');
    initialButton?.setAttribute('aria-pressed', 'true');
  }

  dom.jitter.value = String(DEFAULT_SIM_CONFIG.jitterMs);
  dom.loss.value = String(DEFAULT_SIM_CONFIG.lossPct);
  dom.fps.value = String(DEFAULT_SIM_CONFIG.fps);
  update();
}

/* ------------------------------------------------------------------- boot */

function boot(): void {
  initSections();
  initSimulator();
  initHeaderViewer({
    bytesEl: requireEl('hdr-bytes'),
    fieldsEl: requireEl('hdr-fields'),
    detailEl: requireEl('hdr-detail'),
    dumpEl: requireEl('hdr-dump'),
    waveEl: requireEl('hdr-wave'),
  });
  initDiagram({
    svgEl: requireEl<SVGSVGElement>('signal-diagram'),
    panelEl: requireEl('diagram-panel'),
  });
}

if (document.readyState === 'loading') {
  document.addEventListener('DOMContentLoaded', boot);
} else {
  boot();
}
