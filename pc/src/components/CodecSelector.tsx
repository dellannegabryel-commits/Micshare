import { AudioWaveform, ShieldCheck, TriangleAlert } from 'lucide-react';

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
  opus: 'Opus 24 kbit/s — 10 ms, VoIP',
};

/**
 * Seletor de codec do servidor.
 *
 * Lista apenas os codecs que o backend provou neste binário (`codecAllowed`,
 * vindo do autoteste do libopus na subida do servidor). Um codec sem prova não
 * aparece como opção desabilitada: ele não existe na UI, porque oferecer o que
 * não decodifica é exatamente o silêncio que a negociação removesse na v0.5.
 */
export function CodecSelector({
  allowed,
  configured,
  reason,
  sessions,
  onChange,
}: CodecSelectorProps) {
  const opusProvado = allowed.includes('opus');
  const rotulo = (codec: string) => ROTULOS[codec] ?? codec;

  return (
    <div className="glass-panel p-6">
      <div className="flex items-center gap-2 mb-4">
        <AudioWaveform className="w-5 h-5 text-neutral-600 dark:text-neutral-400" />
        <h2 className="text-lg font-semibold text-neutral-900 dark:text-neutral-50">Codec</h2>
      </div>

      <select
        value={configured}
        onChange={(e) => onChange(e.target.value)}
        className="input-select"
      >
        {allowed.map((codec) => (
          <option key={codec} value={codec}>
            {rotulo(codec)}
          </option>
        ))}
      </select>

      <div
        className={`mt-3 p-3 rounded-xl text-xs flex items-start gap-2 ${
          opusProvado
            ? 'bg-green-50 dark:bg-green-900/20 text-green-800 dark:text-green-200'
            : 'bg-yellow-50 dark:bg-yellow-900/20 text-yellow-800 dark:text-yellow-200'
        }`}
      >
        {opusProvado ? (
          <ShieldCheck className="w-4 h-4 mt-0.5 flex-shrink-0" />
        ) : (
          <TriangleAlert className="w-4 h-4 mt-0.5 flex-shrink-0" />
        )}
        <div className="min-w-0">
          <p className="font-medium">
            {opusProvado
              ? 'Opus disponível — o celular ainda precisa comprovar o codec ao conectar.'
              : 'Opus indisponível neste PC — só PCM é oferecido aos celulares.'}
          </p>
          <p className="mt-0.5 font-mono text-[10px] break-all opacity-80">
            {reason || 'autoteste pendente'}
          </p>
        </div>
      </div>

      {sessions.length > 0 && (
        <p className="mt-3 text-xs text-neutral-500 dark:text-neutral-400">
          Em vigor nas sessões:{' '}
          <span className="font-mono">{Array.from(new Set(sessions)).join(', ')}</span>
        </p>
      )}
    </div>
  );
}
