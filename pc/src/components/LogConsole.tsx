import { useState } from 'react';
import { ChevronDown, ChevronRight, Trash2 } from 'lucide-react';
import type { LogEntry } from '../types';

interface LogConsoleProps {
  logs: LogEntry[];
  onClear: () => void;
}

/** Cor por nível: info neutro, aviso cobre, erro vermelho seco. */
function levelColor(level: LogEntry['level']): string {
  if (level === 'error') return 'var(--ms-red)';
  if (level === 'warn') return 'var(--ms-copper)';
  return 'var(--ms-text-dim)';
}

/** Log do servidor — recolhido por padrão, porque é para quando alguém procura. */
export function LogConsole({ logs, onClear }: LogConsoleProps) {
  const [open, setOpen] = useState(false);
  const recent = logs.slice(-60).reverse();

  return (
    <section className="ms-panel overflow-hidden">
      <button
        type="button"
        className="flex w-full items-center gap-2 px-4 py-2 text-left"
        onClick={() => setOpen((v) => !v)}
        aria-expanded={open}
      >
        {open ? (
          <ChevronDown className="h-3.5 w-3.5 text-ms-faint" />
        ) : (
          <ChevronRight className="h-3.5 w-3.5 text-ms-faint" />
        )}
        <span className="ms-label">Log do servidor</span>
        <span className="ms-data text-[11px] text-ms-faint">{logs.length}</span>
        <span
          className="ms-btn ms-btn-alert ml-auto h-6 px-2 text-[11px]"
          onClick={(e) => {
            e.stopPropagation();
            onClear();
          }}
        >
          <Trash2 className="h-3 w-3" />
          Limpar
        </span>
      </button>

      {open && (
        <div className="ms-scroll max-h-56 overflow-y-auto border-t border-ms-line bg-ms-sunken">
          {recent.length === 0 ? (
            <p className="px-4 py-3 text-[11px] text-ms-faint">Nada registrado ainda.</p>
          ) : (
            <ul className="flex flex-col">
              {recent.map((entry) => (
                <li
                  key={entry.id}
                  className="ms-data flex gap-3 border-b border-ms-line px-4 py-1 text-[11px] last:border-b-0"
                >
                  <span className="text-ms-faint">
                    {entry.timestamp.toLocaleTimeString('pt-BR', { hour12: false })}
                  </span>
                  <span className="uppercase" style={{ color: levelColor(entry.level) }}>
                    {entry.level}
                  </span>
                  <span className="min-w-0 flex-1 break-words text-ms-dim">{entry.message}</span>
                </li>
              ))}
            </ul>
          )}
        </div>
      )}
    </section>
  );
}
