import type { ServerStats } from '../types';

interface TelemetryStripProps {
  stats: ServerStats;
  running: boolean;
}

/**
 * Faixa única de telemetria.
 *
 * Uma linha só, quatro leituras: o que o operador precisa para saber se a
 * sessão está saudável, sem virar painel de gráficos.
 */
export function TelemetryStrip({ stats, running }: TelemetryStripProps) {
  const loss = stats.lossPct;

  return (
    <section
      className="ms-panel grid grid-cols-4 divide-x divide-ms-line"
      aria-label="Telemetria da sessão"
    >
      <Cell
        label="RTT"
        value={running ? stats.latencyMs.toFixed(0) : '—'}
        unit="ms"
        hint={running ? `p95 ${stats.latencyP95Ms.toFixed(0)} ms` : undefined}
      />
      <Cell
        label="Jitter Buffer"
        value={running ? String(stats.jitter.bufferMs) : '—'}
        unit="ms"
        hint={running ? `${stats.jitter.receivedFps.toFixed(0)} frames/s` : undefined}
      />
      <Cell
        label="Packet Loss"
        value={running ? loss.toFixed(2) : '—'}
        unit="%"
        accent={running && loss > 1 ? 'var(--ms-red)' : undefined}
        hint={running ? `${stats.jitter.gaps} lacunas` : undefined}
      />
      <div className="flex flex-col justify-center gap-1 px-4 py-3">
        <span className="ms-label">Formato</span>
        <span className="ms-data text-[12px] text-ms-text">PCM s16le · 48 kHz · 10 ms</span>
        <span className="ms-data text-[10px] text-ms-faint">header 16 B · seq +1/frame</span>
      </div>
    </section>
  );
}

interface CellProps {
  label: string;
  value: string;
  unit: string;
  hint?: string;
  accent?: string;
}

function Cell({ label, value, unit, hint, accent }: CellProps) {
  return (
    <div className="flex flex-col justify-center gap-1 px-4 py-3">
      <span className="ms-label">{label}</span>
      <span className="flex items-baseline gap-1">
        <span className="ms-data text-[20px] leading-none" style={accent ? { color: accent } : undefined}>
          {value}
        </span>
        <span className="ms-data text-[11px] text-ms-faint">{unit}</span>
      </span>
      <span className="ms-data text-[10px] text-ms-faint">{hint ?? ' '}</span>
    </div>
  );
}
