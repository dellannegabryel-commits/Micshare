import type { LevelSnapshot } from '../types';

/** Piso da escala (silêncio) e teto (clip). */
const FLOOR = -60;
const CEILING = 0;

/** Marcas gravadas no trilho, em dBFS. */
const MARKS = [-18, -12, -6, -3, 0];

/** Converte dBFS em posição percentual no trilho (escala linear em dB). */
function pct(db: number): number {
  const clamped = Math.min(CEILING, Math.max(FLOOR, db));
  return ((clamped - FLOOR) / (CEILING - FLOOR)) * 100;
}

/**
 * Cor da barra conforme a faixa: sinal estável (sálvia), zona de atenção
 * (cobre, a partir de -18 dBFS) e clip (vermelho seco, a partir de -6 dBFS).
 *
 * O acento não é decorativo: cada cor diz em que faixa o sinal está.
 */
function fillColor(db: number): string {
  if (db >= -6) return 'var(--ms-red)';
  if (db >= -18) return 'var(--ms-copper)';
  return 'var(--ms-sage)';
}

interface HeroMeterProps {
  level: LevelSnapshot;
  running: boolean;
  muted: boolean;
}

/**
 * Medidor horizontal de saída (VU/PPM).
 *
 * O número vem do backend (`meter-level`, 25 Hz) — medido no ingest, depois
 * do ganho remoto. Três camadas: barra de RMS, linha de pico e marcador de
 * peak hold, sobre as faixas coloridas do trilho.
 */
export function HeroMeter({ level, running, muted }: HeroMeterProps) {
  const peak = level.peakDbfs;
  const rms = level.rmsDbfs;
  const hold = level.holdDbfs;
  const silent = peak <= FLOOR;

  return (
    <section className="ms-panel p-5 flex flex-col gap-4" aria-label="Medidor de nível">
      <header className="flex items-end justify-between gap-4">
        <div>
          <h2 className="ms-label">Nível de saída</h2>
          <p className="mt-1 text-[12px] text-ms-faint">
            {muted
              ? 'Mute local ativo — o medidor mostra o que entraria no cabo.'
              : 'Medido no ingest, depois do ganho remoto.'}
          </p>
        </div>
        <div className="flex items-baseline gap-2">
          <span
            className="ms-data text-[28px] leading-none"
            style={{ color: silent ? 'var(--ms-text-faint)' : fillColor(peak) }}
          >
            {silent ? '−∞' : peak.toFixed(1)}
          </span>
          <span className="ms-label">dBFS</span>
        </div>
      </header>

      <div
        className="relative h-14 rounded-control overflow-hidden border border-ms-line bg-ms-sunken"
        role="img"
        aria-label={`Pico ${peak.toFixed(1)} dBFS, RMS ${rms.toFixed(1)} dBFS`}
      >
        {/* Faixas do trilho: estável → atenção → clip. */}
        <div className="absolute inset-y-0 left-0 bg-ms-sage-ink" style={{ width: `${pct(-18)}%` }} />
        <div
          className="absolute inset-y-0 bg-ms-copper-ink"
          style={{ left: `${pct(-18)}%`, width: `${pct(-6) - pct(-18)}%` }}
        />
        <div
          className="absolute inset-y-0 bg-ms-alert-ink"
          style={{ left: `${pct(-6)}%`, width: `${pct(0) - pct(-6)}%` }}
        />

        {/* Barra de RMS. */}
        <div
          className="absolute inset-y-0 left-0 transition-[width] duration-100 ease-studio"
          style={{ width: `${pct(rms)}%`, background: fillColor(rms) }}
        />

        {/* Linha de pico. */}
        <div
          className="absolute inset-y-0 w-[2px]"
          style={{
            left: `${pct(peak)}%`,
            background: level.clipped ? 'var(--ms-red)' : 'var(--ms-copper)',
          }}
        />

        {/* Peak hold: onde o pico ficou parado. */}
        <div
          className="absolute inset-y-0 w-px"
          style={{ left: `${pct(hold)}%`, background: 'var(--ms-copper)', opacity: 0.45 }}
        />

        {/* Marca de clip no fim do trilho. */}
        <div className="absolute inset-y-0 right-0 w-[2px]" style={{ background: 'var(--ms-red)', opacity: 0.8 }} />

        {!running && (
          <div className="absolute inset-0 flex items-center justify-center bg-ms-scrim">
            <span className="ms-label">Servidor parado</span>
          </div>
        )}
      </div>

      <div className="relative h-4" aria-hidden="true">
        {MARKS.map((mark) => (
          <div
            key={mark}
            className="absolute top-0 flex -translate-x-1/2 flex-col items-center"
            style={{ left: `${pct(mark)}%` }}
          >
            <span className="ms-data text-[10px] leading-none text-ms-faint">{mark}</span>
          </div>
        ))}
      </div>

      <footer className="flex items-center justify-between gap-3">
        <span className="ms-label">RMS {silent ? '−∞' : rms.toFixed(1)} dBFS</span>
        <span className="ms-label">Hold {silent ? '−∞' : hold.toFixed(1)} dBFS</span>
        {level.clipped && (
          <span
            className="ms-label"
            style={{ color: 'var(--ms-red)' }}
          >
            CLIP
          </span>
        )}
      </footer>
    </section>
  );
}
