/**
 * Check do relatório de diagnóstico (redação).
 *
 *   node pc/scripts/diagnostics-check.mjs
 *
 * O relatório de diagnóstico vai para canal público. A regra que protege a
 * máquina do usuário é a redaction — então ela tem check próprio, sem
 * framework: `node:assert` e pronto.
 */

import assert from 'node:assert/strict';
import { buildDiagnosticReport, redactDeviceName } from '../src/diagnostics.ts';

const base = {
  version: '0.6.0',
  running: true,
  hostName: 'NOTEBOOK-DO-JOAO',
  hostIp: '192.168.0.42',
  discoveryPort: 41234,
  audioPort: 41235,
  controlPort: 41236,
  deviceName: 'CABLE Input (VB-Audio Virtual Cable)',
  deviceIsVirtualCable: true,
  codecConfigured: 'pcm16',
  codecReason: 'libopus 1.6.1',
  sessions: [{ ip: '192.168.0.77', codec: 'pcm16' }],
  stats: {
    latencyMs: 24.4,
    latencyP95Ms: 41.2,
    bufferMs: 20,
    lossPct: 0.12,
    receivedFps: 99.2,
    gaps: 2,
    underruns: 0,
    fastForwards: 0,
    flushes: 0,
    received: 1234,
    rejected: 0,
    malformed: 0,
    peakDbfs: -12.3,
    rmsDbfs: -18.1,
    clipped: false,
  },
  includeIdentifiers: false,
};

const anon = buildDiagnosticReport(base);

assert.ok(!anon.includes('NOTEBOOK-DO-JOAO'), 'o nome do PC vazou no relatório');
assert.ok(!anon.includes('192.168.0.42'), 'o IP do PC vazou no relatório');
assert.ok(!anon.includes('192.168.0.77'), 'o IP do celular vazou no relatório');
assert.ok(anon.includes('<host>'), 'o placeholder do host sumiu');
assert.ok(anon.includes('celular 1'), 'a contagem de celulares sumiu');
assert.ok(anon.includes('41235'), 'a porta de áudio sumiu');
assert.ok(anon.includes('-12.3 dBFS'), 'o nível medido sumiu');

// A opção explícita revela o host — e só o host.
const identified = buildDiagnosticReport({ ...base, includeIdentifiers: true });
assert.ok(identified.includes('NOTEBOOK-DO-JOAO'), 'o toggle de identificadores não funciona');
assert.ok(!identified.includes('192.168.0.77'), 'o IP do celular vazou mesmo com identificadores');

// O nome do dispositivo é cortado no rótulo do host.
assert.equal(redactDeviceName('CABLE Input (VB-Audio Virtual Cable)'), 'CABLE Input (…)');
assert.equal(redactDeviceName('CABLE Input'), 'CABLE Input');

console.log('diagnóstico: redaction ok');
