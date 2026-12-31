import { useState } from 'react';
import { PlugZap } from 'lucide-react';
import type { LoopbackReport } from '../types';

interface LoopbackTestProps {
  onRun: () => Promise<LoopbackReport | null>;
}

/**
 * Teste de loopback local.
 *
 * O que prova: o header de 16 bytes, o decode do PCM e a matemática do
 * ganho estão certos **dentro do PC** (sinal de 1 kHz a -18 dBFS entra pelo
 * mesmo caminho do ingest e a medição confere).
 *
 * O que não prova: nada sobre a rede, o Wi-Fi ou o cabo virtual. Para isso
 * é preciso hardware — e o texto da UI diz isso.
 */
export function LoopbackTest({ onRun }: LoopbackTestProps) {
  const [busy, setBusy] = useState(false);
  const [report, setReport] = useState<LoopbackReport | null>(null);

  const run = async () => {
    setBusy(true);
    try {
      setReport(await onRun());
    } finally {
      setBusy(false);
    }
  };

  return (
    <section className="ms-panel p-4">
      <h2 className="ms-label">Teste de loopback local</h2>

      <button type="button" className="ms-btn mt-3 w-full" onClick={run} disabled={busy}>
        <PlugZap className="h-3.5 w-3.5" />
        {busy ? 'Rodando…' : 'Rodar teste'}
      </button>

      {report && (
        <div className="mt-3 flex flex-col gap-1">
          <span
            className="ms-label"
            style={{ color: report.ok ? 'var(--ms-sage)' : 'var(--ms-red)' }}
          >
            {report.ok ? 'Caminho interno OK' : 'Caminho interno falhou'}
          </span>
          <span className="ms-data text-[11px] text-ms-dim">
            esperado {report.expectedDbfs.toFixed(1)} dBFS · medido{' '}
            {report.measuredDbfs.toFixed(1)} dBFS · tolerância ±{report.toleranceDb.toFixed(1)} dB
          </span>
          {report.detail && (
            <span className="ms-data text-[11px]" style={{ color: 'var(--ms-red)' }}>
              {report.detail}
            </span>
          )}
        </div>
      )}

      <p className="mt-2 text-[11px] leading-relaxed text-ms-faint">
        Header → PCM → ganho → medidor, dentro do PC. Não mede o Wi-Fi nem o
        cabo virtual: isso exige hardware.
      </p>
    </section>
  );
}
