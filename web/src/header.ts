/**
 * Visualizador interativo do header de 16 bytes.
 *
 * O encoder e o hex dump sao gerados localmente a partir das mesmas regras de
 * `pc/src-tauri/src/protocol/audio.rs` (Big-Endian, 16 bytes fixos), e o
 * payload PCM e a mesma senoide de 1 kHz a -6 dBFS usada pelo `lossy_client`
 * do repo — entao o que aparece na tela e o que o celular realmente manda.
 */

import { HEADER_FIELDS, PROTOCOL } from './data';
import type { HeaderField } from './data';

const EXAMPLE_SEQ = 42;
const EXAMPLE_CAPTURE_TS = 1_700_000_000;
const EXAMPLE_CODEC = 0;
const EXAMPLE_FLAGS = 0;

/** Header de 16 bytes, Big-Endian — espelha `AudioFrameHeader::encode`. */
export function encodeHeader(
  seq: number,
  captureTs: number,
  payloadLen: number,
  codec: number,
  flags: number,
): Uint8Array {
  const buf = new Uint8Array(PROTOCOL.headerLen);
  const view = new DataView(buf.buffer);
  view.setUint16(0, PROTOCOL.magic, false);
  buf[2] = PROTOCOL.version;
  buf[3] = flags;
  view.setUint32(4, seq >>> 0, false);
  view.setUint32(8, captureTs >>> 0, false);
  view.setUint16(12, payloadLen, false);
  buf[14] = PROTOCOL.channels;
  buf[15] = codec;
  return buf;
}

/** Payload PCM s16le: senoide de 1 kHz a -6 dBFS, 480 amostras. */
export function buildPcmPayload(): Int16Array {
  const pcm = new Int16Array(PROTOCOL.frameSamples);
  const amplitude = 0.5 * 32767;
  const step = (2 * Math.PI * 1000) / PROTOCOL.sampleRate;
  let phase = 0;
  for (let i = 0; i < pcm.length; i += 1) {
    pcm[i] = Math.round(Math.sin(phase) * amplitude);
    phase += step;
  }
  return pcm;
}

function toBytes(pcm: Int16Array): Uint8Array {
  const out = new Uint8Array(pcm.length * 2);
  const view = new DataView(out.buffer);
  for (let i = 0; i < pcm.length; i += 1) {
    view.setInt16(i * 2, pcm[i], true);
  }
  return out;
}

function hex(byte: number): string {
  return byte.toString(16).toUpperCase().padStart(2, '0');
}

function ascii(byte: number): string {
  return byte >= 0x20 && byte <= 0x7e ? String.fromCharCode(byte) : '.';
}

/** Dump hexadecimal no formato `hexdump -C`, com coluna ASCII. */
function hexDump(datagram: Uint8Array, lines: number): string {
  const out: string[] = [];
  for (let offset = 0; offset < Math.min(datagram.length, lines * 16); offset += 16) {
    const slice = datagram.subarray(offset, offset + 16);
    const hexPart = Array.from(slice, hex).join(' ');
    const gap = 16 - slice.length > 0 ? ' '.repeat((16 - slice.length) * 3 - 1) : '';
    const text = Array.from(slice, ascii).join('');
    out.push(`${offset.toString(16).padStart(8, '0')}  ${hexPart}${gap}  |${text}|`);
  }
  return out.join('\n');
}

/** Onda do payload: 2 ms desamples a 1 kHz. */
function waveformPath(pcm: Int16Array, width: number, height: number, samples: number): string {
  const points: string[] = [];
  for (let i = 0; i < samples; i += 1) {
    const x = (i / (samples - 1)) * width;
    const value = (pcm[i] ?? 0) / 32768;
    const y = height / 2 - value * (height / 2 - 2);
    points.push(`${x.toFixed(1)},${y.toFixed(1)}`);
  }
  return `M ${points.join(' L ')}`;
}

function fieldForOffset(offset: number): HeaderField {
  const found = HEADER_FIELDS.find((field) => offset >= field.offset && offset < field.offset + field.size);
  if (found === undefined) {
    throw new Error(`campo sem dono para o offset ${offset}`);
  }
  return found;
}

function renderDetail(field: HeaderField): string {
  const rows: readonly [string, string][] = [
    ['Offset', `${field.offset}…${field.offset + field.size - 1}`],
    ['Tamanho', `${field.size} byte${field.size > 1 ? 's' : ''}`],
    ['Tipo', field.type],
    ['Endianness', field.endianness],
    ['Exemplo', field.example],
  ];
  const items = rows
    .map(
      ([label, value]) =>
        `<div class="kv"><dt class="kv__k">${label}</dt><dd class="kv__v ms-data">${value}</dd></div>`,
    )
    .join('');
  return `
    <h3 class="hdr-detail__name ms-data">${field.name}</h3>
    <dl class="kv-list">${items}</dl>
    <p class="hdr-detail__rule">${field.rule}</p>
  `;
}

export interface HeaderViewerOptions {
  readonly bytesEl: HTMLElement;
  readonly fieldsEl: HTMLElement;
  readonly detailEl: HTMLElement;
  readonly dumpEl: HTMLElement;
  readonly waveEl: HTMLElement;
}

export function initHeaderViewer(options: HeaderViewerOptions): void {
  const header = encodeHeader(EXAMPLE_SEQ, EXAMPLE_CAPTURE_TS, PROTOCOL.pcmPayloadBytes, EXAMPLE_CODEC, EXAMPLE_FLAGS);
  const pcm = buildPcmPayload();
  const payload = toBytes(pcm);

  const datagram = new Uint8Array(header.length + payload.length);
  datagram.set(header, 0);
  datagram.set(payload, header.length);

  // Grade de 16 bytes clicaveis.
  const cells = Array.from(header, (byte, offset) => {
    const owner = fieldForOffset(offset);
    return `<button
      type="button"
      class="byte"
      data-field="${owner.id}"
      data-offset="${offset}"
      aria-label="Offset ${offset}: ${hex(byte)} — ${owner.name}"
    ><span class="byte__off ms-data">${offset.toString().padStart(2, '0')}</span><span class="byte__val ms-data">${hex(byte)}</span></button>`;
  }).join('');
  options.bytesEl.innerHTML = cells;

  // Nome de cada campo, alinhado com os bytes que ele ocupa.
  options.fieldsEl.innerHTML = HEADER_FIELDS.map(
    (field) =>
      `<span class="proto__field" style="grid-column: ${field.offset + 1} / span ${field.size}">${field.name}</span>`,
  ).join('');

  options.dumpEl.textContent = hexDump(datagram, 5);

  // Onda do payload (2 ms = 96 amostras).
  const width = 640;
  const height = 120;
  options.waveEl.innerHTML = `
    <svg viewBox="0 0 ${width} ${height}" role="img" aria-label="Onda do payload PCM de 10 ms: senoide de 1 kHz a -6 dBFS, mostrando os 2 primeiros milissegundos" preserveAspectRatio="none">
      <line class="wave__axis" x1="0" y1="${height / 2}" x2="${width}" y2="${height / 2}" />
      <path class="wave__path" d="${waveformPath(pcm, width, height, 96)}" />
    </svg>
  `;

  const buttons = Array.from(options.bytesEl.querySelectorAll<HTMLButtonElement>('.byte'));
  const select = (fieldId: string): void => {
    const field = HEADER_FIELDS.find((item) => item.id === fieldId);
    if (field === undefined) {
      return;
    }
    for (const button of buttons) {
      const active = button.dataset.field === fieldId;
      button.classList.toggle('is-active', active);
      button.setAttribute('aria-pressed', active ? 'true' : 'false');
    }
    options.detailEl.innerHTML = renderDetail(field);
  };

  for (const button of buttons) {
    button.addEventListener('click', () => {
      const fieldId = button.dataset.field;
      if (fieldId !== undefined) {
        select(fieldId);
      }
    });
  }

  // Estado inicial: o primeiro campo, ja marcado como selecionado.
  const first = HEADER_FIELDS[0];
  if (first !== undefined) {
    select(first.id);
  }
}
