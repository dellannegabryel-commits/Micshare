import { MicOff, Radio, UserMinus } from 'lucide-react';
import type { SessionInfo } from '../types';

interface DeviceRailProps {
  sessions: SessionInfo[];
  muted: boolean;
  /** Volume local do PC, fixed-point (1000 = 100%). */
  volume: number;
  running: boolean;
  onMute: (muted: boolean) => void;
  onVolume: (volume: number) => void;
  onKick: (ip: string) => void;
}

/** Segundos desde a conexão, arredondado. */
function connectedFor(session: SessionInfo): string {
  const seconds = Math.max(0, Math.floor(Date.now() / 1000 - session.connectedAt.secs_since_epoch));
  if (seconds < 60) return `${seconds}s`;
  const minutes = Math.floor(seconds / 60);
  if (minutes < 60) return `${minutes}m ${seconds % 60}s`;
  return `${Math.floor(minutes / 60)}h ${minutes % 60}m`;
}

/**
 * Coluna lateral: dispositivos conectados e controle do stream.
 *
 * O mute e o trim valem para o stream inteiro — o PC é o ponto de mixagem
 * único (ver `CLAUDE.md`), e fingir um botão por dispositivo que age sobre
 * todos seria mentira. O que é por dispositivo é a expulsão.
 */
export function DeviceRail({
  sessions,
  muted,
  volume,
  running,
  onMute,
  onVolume,
  onKick,
}: DeviceRailProps) {
  const percent = Math.round((volume / 1000) * 100);

  return (
    <div className="flex flex-col gap-3">
      <section className="ms-panel p-4">
        <header className="flex items-center justify-between">
          <h2 className="ms-label">Dispositivos conectados</h2>
          <span className="ms-data text-[12px] text-ms-dim">{sessions.length}</span>
        </header>

        {sessions.length === 0 ? (
          <p className="mt-3 text-[12px] leading-relaxed text-ms-faint">
            Nenhum celular em sessão. O beacon announce este PC na LAN — o
            celular conecta sozinho, sem pareamento.
          </p>
        ) : (
          <ul className="mt-3 flex flex-col gap-2">
            {sessions.map((session) => (
              <li
                key={session.id}
                className="flex items-center gap-2 rounded-control border border-ms-line bg-ms-sunken px-3 py-2"
              >
                <Radio className="h-3.5 w-3.5 shrink-0" style={{ color: 'var(--ms-sage)' }} />
                <span className="ms-data text-[12px] text-ms-text">{session.ip}</span>
                <span className="ms-data text-[10px] uppercase text-ms-faint">{session.codec}</span>
                <span className="ms-data text-[10px] text-ms-faint">{connectedFor(session)}</span>
                <button
                  type="button"
                  className="ms-btn ml-auto h-6 px-2 text-[11px]"
                  onClick={() => onKick(session.ip)}
                  title="Expulsar e bloquear a reconexão até o PC reiniciar"
                >
                  <UserMinus className="h-3 w-3" />
                  Expulsar
                </button>
              </li>
            ))}
          </ul>
        )}
      </section>

      <section className="ms-panel p-4">
        <h2 className="ms-label">Controle do stream</h2>

        <div className="mt-3 flex items-center gap-2">
          <button
            type="button"
            className="ms-btn"
            onClick={() => onMute(!muted)}
            disabled={!running}
            style={muted ? { background: 'var(--ms-red)', color: '#0E100F' } : undefined}
            aria-pressed={muted}
          >
            <MicOff className="h-3.5 w-3.5" />
            {muted ? 'Mutado' : 'Mute'}
          </button>

          <div className="flex min-w-0 flex-1 items-center gap-2">
            <input
              type="range"
              min={0}
              max={200}
              step={5}
              value={percent}
              onChange={(e) => onVolume(Math.round(Number(e.target.value) * 10))}
              disabled={!running}
              className="ms-slider h-1 w-full min-w-0 flex-1 cursor-pointer appearance-none rounded-pill bg-ms-line accent-[var(--ms-copper)]"
              aria-label="Trim de saída"
            />
            <span className="ms-data w-10 text-right text-[12px] text-ms-text">{percent}%</span>
          </div>
        </div>

        <p className="mt-2 text-[11px] leading-relaxed text-ms-faint">
          Trim aplicado no PC, depois do volume pedido pelo celular. Vale para
          todos os dispositivos conectados.
        </p>
      </section>
    </div>
  );
}
