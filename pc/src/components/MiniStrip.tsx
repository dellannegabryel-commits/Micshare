import { Mic, MicOff, Maximize2 } from 'lucide-react';
import type { LevelSnapshot } from '../types';

interface MiniStripProps {
  level: LevelSnapshot;
  muted: boolean;
  running: boolean;
  sessions: number;
  hostLabel: string;
  onToggleMute: () => void;
  onExpand: () => void;
}

const FLOOR = -60;

function pct(db: number): number {
  const clamped = Math.min(0, Math.max(FLOOR, db));
  return ((clamped - FLOOR) / (0 - FLOOR)) * 100;
}

/**
 * Mini-strip: a mesma informação numa faixa só.
 *
 * Para quando o console está no segundo monitor e o operador só precisa
 * saber se o sinal está chegando e se está mutado.
 */
export function MiniStrip({
  level,
  muted,
  running,
  sessions,
  hostLabel,
  onToggleMute,
  onExpand,
}: MiniStripProps) {
  const silent = level.peakDbfs <= FLOOR;

  return (
    <div className="flex h-14 items-center gap-4 border-b border-ms-line bg-ms-surface px-3">
      <span
        className="h-2 w-2 shrink-0 rounded-full"
        style={{ background: running ? 'var(--ms-sage)' : 'var(--ms-text-faint)' }}
        aria-hidden="true"
      />
      <span className="ms-label">MICS</span>
      <span className="ms-data text-[11px] text-ms-dim">{hostLabel}</span>

      {/* Medidor compacto */}
      <div className="relative h-2 min-w-0 flex-1 overflow-hidden rounded-pill bg-ms-sunken">
        <div
          className="absolute inset-y-0 left-0"
          style={{
            width: `${pct(level.rmsDbfs)}%`,
            background: level.peakDbfs >= -6 ? 'var(--ms-red)' : level.peakDbfs >= -18 ? 'var(--ms-copper)' : 'var(--ms-sage)',
          }}
        />
        <div
          className="absolute inset-y-0 w-[2px]"
          style={{
            left: `${pct(level.peakDbfs)}%`,
            background: level.clipped ? 'var(--ms-red)' : 'var(--ms-copper)',
          }}
        />
      </div>

      <span className="ms-data w-16 text-right text-[12px] text-ms-text">
        {silent ? '−∞' : level.peakDbfs.toFixed(1)}
      </span>
      <span className="ms-data w-8 text-[11px] text-ms-faint">dB</span>

      <span className="ms-data text-[11px] text-ms-dim">
        {sessions} {sessions === 1 ? 'celular' : 'celulares'}
      </span>

      <button
        type="button"
        className="ms-btn px-2"
        onClick={onToggleMute}
        aria-pressed={muted}
        title={muted ? 'Desmutar' : 'Mutar'}
      >
        {muted ? <MicOff className="h-3.5 w-3.5" /> : <Mic className="h-3.5 w-3.5" />}
      </button>

      <button type="button" className="ms-btn px-2" onClick={onExpand} title="Abrir o console">
        <Maximize2 className="h-3.5 w-3.5" />
      </button>
    </div>
  );
}
