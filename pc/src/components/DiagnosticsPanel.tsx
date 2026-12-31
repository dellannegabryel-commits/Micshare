import { useMemo, useState } from 'react';
import { ClipboardCopy } from 'lucide-react';
import { buildDiagnosticReport } from '../diagnostics';
import type { DiagnosticStats } from '../diagnostics';
import type { AudioDevice, HostInfo, ServerStats, SessionInfo } from '../types';

interface DiagnosticsPanelProps {
  version: string;
  running: boolean;
  host: HostInfo | null;
  stats: ServerStats;
  level: { peakDbfs: number; rmsDbfs: number; clipped: boolean };
  sessions: SessionInfo[];
  devices: AudioDevice[];
}

/**
 * Copia o relatório de diagnóstico.
 *
 * A cópia usa a Clipboard API quando existe e cai para `execCommand` quando
 * não (WebView2 em contexto não seguro). Se as duas falharem, o texto fica
 * visível para copiar à mão — nunca "sem resultado" e sem texto.
 */
async function copyText(text: string): Promise<boolean> {
  try {
    if (navigator.clipboard?.writeText) {
      await navigator.clipboard.writeText(text);
      return true;
    }
  } catch {
    // Segue para o fallback.
  }

  try {
    const area = document.createElement('textarea');
    area.value = text;
    area.style.position = 'fixed';
    area.style.opacity = '0';
    document.body.appendChild(area);
    area.select();
    const copied = document.execCommand('copy');
    document.body.removeChild(area);
    return copied;
  } catch {
    return false;
  }
}

/**
 * Painel de diagnóstico.
 *
 * O relatório vai para canal público, então o padrão é ocultar o que
 * identifica a máquina. Os IPs dos celulares nunca entram.
 */
export function DiagnosticsPanel({
  version,
  running,
  host,
  stats,
  level,
  sessions,
  devices,
}: DiagnosticsPanelProps) {
  const [includeIdentifiers, setIncludeIdentifiers] = useState(false);
  const [status, setStatus] = useState<'idle' | 'copied' | 'failed'>('idle');

  const report = useMemo(() => {
    const device = devices.find((d) => d.name === stats.deviceName);
    const diagnosticStats: DiagnosticStats = {
      latencyMs: stats.latencyMs,
      latencyP95Ms: stats.latencyP95Ms,
      bufferMs: stats.jitter.bufferMs,
      lossPct: stats.lossPct,
      receivedFps: stats.jitter.receivedFps,
      gaps: stats.jitter.gaps,
      underruns: stats.jitter.underruns,
      fastForwards: stats.jitter.fastForwards,
      flushes: stats.jitter.flushes,
      received: stats.jitter.received,
      rejected: stats.jitter.rejected,
      malformed: stats.jitter.malformed,
      peakDbfs: level.peakDbfs,
      rmsDbfs: level.rmsDbfs,
      clipped: level.clipped,
    };

    return buildDiagnosticReport({
      version,
      running,
      hostName: host?.name ?? 'PC',
      hostIp: host?.ip ?? null,
      discoveryPort: host?.discoveryPort ?? 41234,
      audioPort: host?.audioPort ?? 41235,
      controlPort: host?.controlPort ?? 41236,
      deviceName: stats.deviceName,
      deviceIsVirtualCable: device?.isVirtualCable ?? false,
      codecConfigured: stats.codecConfigured,
      codecReason: stats.codecReason,
      sessions: sessions.map((s) => ({ ip: s.ip, codec: s.codec })),
      stats: diagnosticStats,
      includeIdentifiers,
    });
  }, [version, running, host, stats, level, sessions, devices, includeIdentifiers]);

  const copy = async () => {
    const ok = await copyText(report);
    setStatus(ok ? 'copied' : 'failed');
  };

  return (
    <section className="ms-panel p-4">
      <h2 className="ms-label">Diagnóstico</h2>

      <label className="mt-3 flex items-start gap-2 text-[11px] leading-relaxed text-ms-faint">
        <input
          type="checkbox"
          checked={includeIdentifiers}
          onChange={(e) => setIncludeIdentifiers(e.target.checked)}
          className="mt-0.5 accent-[var(--ms-copper)]"
        />
        Incluir nome e IP deste PC (os IPs dos celulares nunca entram).
      </label>

      <button type="button" className="ms-btn mt-3 w-full" onClick={copy}>
        <ClipboardCopy className="h-3.5 w-3.5" />
        Copiar diagnóstico
      </button>

      <p className="mt-2 text-[11px] leading-relaxed text-ms-faint">
        {status === 'copied' && 'Copiado. Cole no issue ou no fórum.'}
        {status === 'failed' &&
          'A área de transferência não respondeu — selecione o texto abaixo e copie à mão.'}
        {status === 'idle' &&
          'Relatório local: nenhum dado sai do PC.'}
      </p>

      <pre className="ms-data mt-2 max-h-48 overflow-auto rounded-control border border-ms-line bg-ms-sunken p-2 text-[10px] leading-relaxed text-ms-dim">
        {report}
      </pre>
    </section>
  );
}
