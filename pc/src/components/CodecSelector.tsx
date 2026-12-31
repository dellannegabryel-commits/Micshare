import { useState } from 'react';
import { AudioWaveform, ChevronDown, ChevronRight } from 'lucide-react';

interface CodecSelectorProps {
  /** Codecs comprovados pelo backend. O que não está aqui não é opção. */
  allowed: string[];
  configured: string;
  /** Motivo do autoteste: versão do libopus quando passou, erro quando não. */
  reason: string;
  /** Codecs em vigor nas sessões conectadas agora. */
  sessions: string[];
  onChange: (codec: string) => void;
}

const ROTULOS: Record<string, string> = {
  pcm16: 'PCM s16le — 768 kbit/s, zero CPU',
  opus: 'Opus — 24 kbit/s, 10 ms, VoIP',
};

/**
 * Codec em uma linha só.
 *
 * Lista apenas o que o backend provou neste binário (`codecAllowed`, vindo do
 * autoteste do libopus na subida). Codec sem prova não aparece nem como
 * opção desabilitada: oferecer o que não decodifica é exatamente o silêncio
 * que a negociação removeu na v0.5.
 */
export function CodecSelector({ allowed, configured, reason, sessions, onChange }: CodecSelectorProps) {
  const [open, setOpen] = useState(false);
  const opusProvado = allowed.includes('opus');
  const rotulo = (codec: string) => ROTULOS[codec] ?? codec;

  return (
    <section className="ms-panel p-4">
      <button
        type="button"
        className="flex w-full items-center gap-2 text-left"
        onClick={() => setOpen((v) => !v)}
        aria-expanded={open}
      >
        {open ? (
          <ChevronDown className="h-3.5 w-3.5 text-ms-faint" />
        ) : (
          <ChevronRight className="h-3.5 w-3.5 text-ms-faint" />
        )}
        <AudioWaveform className="h-3.5 w-3.5 text-ms-faint" />
        <span className="ms-label">Codec</span>
        <span className="ms-data text-[12px] text-ms-text">{configured}</span>
        <span
          className="ms-label ml-auto"
          style={{ color: opusProvado ? 'var(--ms-sage)' : 'var(--ms-copper)' }}
        >
          {opusProvado ? 'Opus comprovado' : 'Só PCM'}
        </span>
      </button>

      {open && (
        <div className="mt-3 flex flex-col gap-2">
          <select
            className="ms-control w-full"
            value={configured}
            onChange={(e) => onChange(e.target.value)}
            aria-label="Codec permitido"
          >
            {allowed.map((codec) => (
              <option key={codec} value={codec}>
                {rotulo(codec)}
              </option>
            ))}
          </select>

          <p className="ms-data text-[10px] leading-relaxed text-ms-faint">
            {reason || 'autoteste pendente'}
          </p>

          {sessions.length > 0 && (
            <p className="ms-data text-[10px] text-ms-faint">
              Em vigor nas sessões:{' '}
              <span className="text-ms-dim">{Array.from(new Set(sessions)).join(', ')}</span>
            </p>
          )}
        </div>
      )}
    </section>
  );
}
