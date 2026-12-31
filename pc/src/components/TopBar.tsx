import { useState } from 'react';
import { getCurrentWindow } from '@tauri-apps/api/window';
import {
  CircleDot,
  Download,
  Menu,
  PanelBottomClose,
  RefreshCw,
  Square,
} from 'lucide-react';
import type { AudioDevice, DiscoveryStatus, HostInfo } from '../types';

interface TopBarProps {
  host: HostInfo | null;
  devices: AudioDevice[];
  activeDevice: string;
  running: boolean;
  loading: boolean;
  discovery: DiscoveryStatus | null;
  mini: boolean;
  onToggleMini: () => void;
  onStart: () => void;
  onStop: () => void;
  onSelectDevice: (name: string | null) => void;
  onRefreshDevices: () => void;
  onInstallVBCable: () => void;
}

/**
 * Barra superior do console (44 px).
 *
 * Identidade do host na LAN, para onde o áudio está indo, o estado do beacon
 * de descoberta e os dois gestos de janela: mini-strip e bandeja.
 */
export function TopBar({
  host,
  devices,
  activeDevice,
  running,
  loading,
  discovery,
  mini,
  onToggleMini,
  onStart,
  onStop,
  onSelectDevice,
  onRefreshDevices,
  onInstallVBCable,
}: TopBarProps) {
  const [trayError, setTrayError] = useState<string | null>(null);

  /** Esconde a janela: o ícone de bandeja (Rust) vira o caminho de volta. */
  const hideToTray = async () => {
    try {
      await getCurrentWindow().hide();
    } catch (e) {
      setTrayError(e instanceof Error ? e.message : 'não foi possível ir para a bandeja');
    }
  };

  const hasCable = devices.some((d) => d.isVirtualCable);
  const beaconOn = discovery?.enabled ?? false;
  const beaconSuspended = discovery?.suspended ?? false;

  return (
    <header className="flex h-11 shrink-0 items-center gap-3 border-b border-ms-line bg-ms-surface px-3">
      {/* Marca + estado do servidor */}
      <div className="flex items-center gap-2">
        <span
          className="h-2 w-2 rounded-full"
          style={{ background: running ? 'var(--ms-sage)' : 'var(--ms-text-faint)' }}
          aria-hidden="true"
        />
        <span className="text-[13px] font-semibold tracking-wide">MICS</span>
        <span className="ms-label">console de mesa</span>
      </div>

      <span className="h-4 w-px bg-ms-line" aria-hidden="true" />

      {/* Host LAN */}
      <div className="flex min-w-0 items-center gap-2">
        <span className="ms-label">Host</span>
        <span className="truncate text-[12px] text-ms-text">{host?.name ?? '—'}</span>
        <span className="ms-data text-[12px] text-ms-dim">{host?.ip ?? 'sem IP'}</span>
      </div>

      <span className="h-4 w-px bg-ms-line" aria-hidden="true" />

      {/* Sink virtual */}
      <label className="flex min-w-0 items-center gap-2">
        <span className="ms-label">Saída</span>
        <select
          className="ms-control max-w-[220px]"
          value={devices.some((d) => d.name === activeDevice) ? activeDevice : ''}
          onChange={(e) => onSelectDevice(e.target.value || null)}
          aria-label="Dispositivo de saída"
        >
          <option value="">Automático</option>
          {devices.map((device) => (
            <option key={device.name} value={device.name}>
              {device.name}
              {device.isVirtualCable ? ' · cabo virtual' : ''}
            </option>
          ))}
        </select>
      </label>

      {!hasCable && (
        <button
          type="button"
          className="ms-btn"
          onClick={onInstallVBCable}
          title="Sem cabo virtual o áudio não aparece como microfone no Discord/OBS"
        >
          <Download className="h-3.5 w-3.5" />
          VB-Cable
        </button>
      )}

      <div className="flex-1" />

      {/* Beacon de descoberta */}
      <div className="flex items-center gap-2" title={`Beacon UDP :${host?.discoveryPort ?? 41234}`}>
        <span
          className="h-1.5 w-1.5 rounded-full"
          style={{
            background: beaconSuspended
              ? 'var(--ms-text-faint)'
              : beaconOn
                ? 'var(--ms-sage)'
                : 'var(--ms-text-faint)',
          }}
          aria-hidden="true"
        />
        <span className="ms-label">Beacon</span>
        <span className="ms-data text-[11px] text-ms-dim">:{host?.discoveryPort ?? 41234}</span>
      </div>

      {/* Ações de janela */}
      <button
        type="button"
        className="ms-btn px-2"
        onClick={onRefreshDevices}
        title="Recarregar dispositivos de saída"
        aria-label="Recarregar dispositivos"
      >
        <RefreshCw className="h-3.5 w-3.5" />
      </button>

      <button
        type="button"
        className="ms-btn px-2"
        onClick={onToggleMini}
        title={mini ? 'Sair do mini-strip' : 'Mini-strip: uma faixa só'}
        aria-label={mini ? 'Sair do mini-strip' : 'Entrar no mini-strip'}
      >
        {mini ? <CircleDot className="h-3.5 w-3.5" /> : <PanelBottomClose className="h-3.5 w-3.5" />}
      </button>

      <button
        type="button"
        className="ms-btn px-2"
        onClick={hideToTray}
        disabled={!host?.tray}
        title={
          host?.tray
            ? 'Enviar para a bandeja do sistema'
            : 'Bandeja indisponível — o ícone não pôde ser criado'
        }
        aria-label="Enviar para a bandeja"
      >
        <Menu className="h-3.5 w-3.5" />
      </button>

      {running ? (
        <button type="button" className="ms-btn ms-btn-alert" onClick={onStop} disabled={loading}>
          <Square className="h-3.5 w-3.5" />
          Parar
        </button>
      ) : (
        <button type="button" className="ms-btn ms-btn-copper" onClick={onStart} disabled={loading}>
          Iniciar
        </button>
      )}

      {trayError && (
        <span className="ms-data text-[10px]" style={{ color: 'var(--ms-red)' }}>
          {trayError}
        </span>
      )}
    </header>
  );
}
