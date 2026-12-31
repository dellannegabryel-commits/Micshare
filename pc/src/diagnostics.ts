/**
 * Monta o relatório de diagnóstico do console.
 *
 * O relatório vai para um canal público (issue, fórum), então a regra é:
 * **o que identifica a máquina fica de fora por padrão**. O operador liga
 * `includeIdentifiers` quando precisa do host/IP para diagnosticar rede.
 *
 * Função pura, sem React e sem Tauri — por isso dá para testar em node.
 */

export interface DiagnosticSession {
  ip: string;
  codec: string;
}

export interface DiagnosticStats {
  latencyMs: number;
  latencyP95Ms: number;
  bufferMs: number;
  lossPct: number;
  receivedFps: number;
  gaps: number;
  underruns: number;
  fastForwards: number;
  flushes: number;
  received: number;
  rejected: number;
  malformed: number;
  peakDbfs: number;
  rmsDbfs: number;
  clipped: boolean;
}

export interface DiagnosticInput {
  version: string;
  running: boolean;
  hostName: string;
  hostIp: string | null;
  discoveryPort: number;
  audioPort: number;
  controlPort: number;
  deviceName: string;
  deviceIsVirtualCable: boolean;
  codecConfigured: string;
  codecReason: string;
  sessions: DiagnosticSession[];
  stats: DiagnosticStats;
  /** Quando `true`, o nome e o IP do PC entram no relatório. */
  includeIdentifiers: boolean;
}

/**
 * Reduz o nome do dispositivo de saída.
 *
 * No Windows o nome embute o rótulo do host ("Fones (Notebook do João)") — o
 * sufixo entre parênteses é o que costuma identificar a pessoa.
 */
export function redactDeviceName(name: string): string {
  const cut = name.indexOf('(');
  if (cut > 0) {
    return `${name.slice(0, cut).trim()} (…)`;
  }
  return name;
}

/** Relatório em texto puro, pronto para colar. */
export function buildDiagnosticReport(input: DiagnosticInput): string {
  const s = input.stats;
  const host = input.includeIdentifiers ? input.hostName : '<host>';
  const ip = input.includeIdentifiers ? (input.hostIp ?? 'sem IP') : '<oculto>';

  const sessions = input.sessions.length
    ? input.sessions
        .map((session, index) => `  - celular ${index + 1}: <IP oculto> · codec ${session.codec}`)
        .join('\n')
    : '  - nenhum celular em sessão';

  const lines = [
    'Micshare — diagnóstico do console',
    `versão do app: ${input.version || 'desconhecida'}`,
    `servidor: ${input.running ? 'rodando' : 'parado'}`,
    `host: ${host} (${ip})`,
    `portas: descoberta ${input.discoveryPort} · áudio ${input.audioPort} · controle ${input.controlPort}`,
    `saída: ${redactDeviceName(input.deviceName) || 'nenhuma'}` +
      ` · cabo virtual: ${input.deviceIsVirtualCable ? 'sim' : 'não'}`,
    `codec: ${input.codecConfigured}` +
      (input.codecReason ? ` (${input.codecReason})` : ''),
    `sessões: ${input.sessions.length}`,
    sessions,
    `nível: pico ${s.peakDbfs.toFixed(1)} dBFS · rms ${s.rmsDbfs.toFixed(1)} dBFS` +
      `${s.clipped ? ' · CLIP' : ''}`,
    `telemetria: RTT ${s.latencyMs.toFixed(0)} ms (p95 ${s.latencyP95Ms.toFixed(0)} ms)` +
      ` · jitter ${s.bufferMs} ms · perda ${s.lossPct.toFixed(2)}%` +
      ` · ${s.receivedFps.toFixed(0)} frames/s`,
    `jitter: recebidos ${s.received} · lacunas ${s.gaps} · underruns ${s.underruns}` +
      ` · fast-forward ${s.fastForwards} · flush ${s.flushes}`,
    `descartados: ${s.rejected} sem sessão · ${s.malformed} malformados`,
    '',
    'Relatório gerado localmente. Nenhum dado saiu do PC.',
    'Nome e IP do PC e IPs dos celulares ficam ocultos por padrão.',
  ];

  return lines.join('\n');
}
