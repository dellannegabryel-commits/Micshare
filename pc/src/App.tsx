import { useState } from 'react';
import { XCircle } from 'lucide-react';

import { TopBar } from './components/TopBar';
import { HeroMeter } from './components/HeroMeter';
import { TelemetryStrip } from './components/TelemetryStrip';
import { DeviceRail } from './components/DeviceRail';
import { DiagnosticsPanel } from './components/DiagnosticsPanel';
import { LoopbackTest } from './components/LoopbackTest';
import { LogConsole } from './components/LogConsole';
import { MiniStrip } from './components/MiniStrip';
import { CodecSelector } from './components/CodecSelector';
import { useServer } from './hooks/useServer';

/**
 * Console de Mesa — a janela do PC.
 *
 * Duas colunas: 70% para o sinal (medidor + telemetria), 30% para o
 * entorno (dispositivos, loopback, diagnóstico). O mini-strip é a mesma
 * informação numa faixa só, para o console ficar no canto da tela.
 */
function App() {
  const {
    config,
    stats,
    devices,
    logs,
    loading,
    error,
    discovery,
    running,
    version,
    level,
    host,
    sessions,
    startServer,
    stopServer,
    updateConfig,
    installVBCable,
    refreshDevices,
    setMute,
    setVolume,
    setActiveSink,
    setCodec,
    kickSession,
    runLoopbackTest,
    clearLogs,
  } = useServer();

  const [mini, setMini] = useState(false);

  if (mini) {
    return (
      <div className="h-screen bg-ms-bg">
        <MiniStrip
          level={level}
          muted={stats.muted}
          running={running}
          sessions={sessions.length}
          hostLabel={host?.ip ?? host?.name ?? '—'}
          onToggleMute={() => setMute(!stats.muted)}
          onExpand={() => setMini(false)}
        />
      </div>
    );
  }

  return (
    <div className="flex h-screen flex-col bg-ms-bg">
      <TopBar
        host={host}
        devices={devices}
        activeDevice={stats.deviceName}
        running={running}
        loading={loading}
        discovery={discovery}
        mini={mini}
        onToggleMini={() => setMini(true)}
        onStart={() => {
          startServer().catch(() => {
            // Erro já registrado em `error`/logs pelo hook.
          });
        }}
        onStop={() => {
          stopServer().catch(() => {
            // Erro já registrado em `error`/logs pelo hook.
          });
        }}
        onSelectDevice={(name) => {
          updateConfig({ deviceSubstring: name || null });
          // Hot-swap: troca o stream ativo sem reiniciar o servidor.
          setActiveSink(name || null).catch(() => {
            // Erro já registrado em `error`/logs pelo hook.
          });
        }}
        onRefreshDevices={refreshDevices}
        onInstallVBCable={() => {
          installVBCable(true).catch(() => {
            // Erro já registrado em `error`/logs pelo hook.
          });
        }}
      />

      <div className="grid min-h-0 flex-1 grid-cols-[70fr_30fr]">
        {/* Coluna do sinal */}
        <main className="ms-scroll flex min-h-0 flex-col gap-3 overflow-y-auto p-4">
          {error && (
            <div
              className="flex items-start gap-3 rounded-panel border px-4 py-3"
              style={{ borderColor: 'var(--ms-red)', background: 'var(--ms-red-ink)' }}
              role="alert"
            >
              <XCircle className="mt-0.5 h-4 w-4 shrink-0" style={{ color: 'var(--ms-red)' }} />
              <div className="min-w-0 flex-1">
                <p className="text-[12px] font-medium" style={{ color: 'var(--ms-red)' }}>
                  Falha no servidor
                  <span className="ms-data ml-2 rounded-hair bg-ms-sunken px-1.5 py-0.5 text-[10px]">
                    {error.code}
                  </span>
                </p>
                <p className="mt-1 break-words text-[11px] text-ms-dim">{error.message}</p>
              </div>
            </div>
          )}

          <HeroMeter level={level} running={running} muted={stats.muted} />

          <TelemetryStrip stats={stats} running={running} />

          <CodecSelector
            allowed={stats.codecAllowed}
            configured={stats.codecConfigured}
            reason={stats.codecReason}
            sessions={stats.codecSessions}
            onChange={(codec) => {
              setCodec(codec).catch(() => {
                // Erro já registrado em `error`/logs pelo hook.
              });
            }}
          />

          <LogConsole logs={logs} onClear={clearLogs} />

          <footer className="mt-auto flex items-center justify-between pt-2 text-[10px] text-ms-faint">
            <span className="ms-data">Micshare v{version || '—'}</span>
            <span className="ms-data">
              áudio {config.audioPort} · controle {config.ctrlPort} · descoberta 41234
            </span>
          </footer>
        </main>

        {/* Coluna do entorno */}
        <aside className="ms-scroll flex min-h-0 flex-col gap-3 overflow-y-auto border-l border-ms-line bg-ms-sunken p-4">
          <DeviceRail
            sessions={sessions}
            muted={stats.muted}
            volume={stats.volume}
            running={running}
            onMute={setMute}
            onVolume={setVolume}
            onKick={(ip) => {
              kickSession(ip).catch(() => {
                // Erro já registrado em `error`/logs pelo hook.
              });
            }}
          />

          <LoopbackTest onRun={runLoopbackTest} />

          <DiagnosticsPanel
            version={version}
            running={running}
            host={host}
            stats={stats}
            level={level}
            sessions={sessions}
            devices={devices}
          />
        </aside>
      </div>
    </div>
  );
}

export default App;
