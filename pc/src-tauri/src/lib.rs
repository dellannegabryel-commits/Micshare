pub mod audio;
pub mod commands;
pub mod config;
pub mod control;
pub mod discovery;
pub mod error;
pub mod protocol;
pub mod server;
pub mod state;
pub mod tray;

use state::AppState;
use tauri::Emitter;

pub fn run() {
    tauri::Builder::default()
        .manage(AppState::new())
        // A bandeja é feature do próprio Tauri 2 (feature `tray-icon`),
        // não plugin separado: o módulo `tray` monta o ícone no setup.
        .invoke_handler(tauri::generate_handler![
            commands::get_server_config,
            commands::save_server_config,
            commands::start_server,
            commands::stop_server,
            commands::get_server_stats,
            commands::get_sessions,
            commands::get_server_status,
            commands::get_discovery_status,
            commands::set_discovery_enabled,
            commands::set_mute,
            commands::set_volume,
            commands::set_active_sink,
            commands::set_codec,
            commands::list_output_devices,
            commands::start_discovery,
            commands::stop_discovery,
            commands::install_vbcable,
            commands::open_log_folder,
            commands::get_host_info,
            commands::get_level,
            commands::kick_session,
            commands::run_loopback_test,
        ])
        .setup(|app| {
            // Bandeja: o console volta a ser alcançável mesmo com a janela fechada.
            {
                use tauri::Manager;
                let ready = tray::build(app.handle());
                app.state::<AppState>().set_tray_ready(ready);
            }

            // Auto-start: inicia o servidor no launch e emite `server-status`.
            // Falhas ficam registradas em `AppState::last_error` para a UI exibir.
            let handle = app.handle().clone();
            tauri::async_runtime::spawn(async move {
                use tauri::Manager;
                let state = handle.state::<AppState>();
                if let Err(err) = state.start_server(None).await {
                    state.set_last_error(err.clone()).await;
                    let _ = handle.emit(
                        commands::EVENT_STATUS,
                        commands::StatusEvent {
                            running: false,
                            error: Some(err),
                        },
                    );
                } else {
                    // Reutiliza o emitter de stats a 1 Hz.
                    commands::spawn_stats_emitter(handle.clone());
                    // O medidor precisa de cadência alta: 25 Hz.
                    commands::spawn_level_emitter(handle.clone());
                    let _ = handle.emit(
                        commands::EVENT_STATUS,
                        commands::StatusEvent {
                            running: true,
                            error: None,
                        },
                    );
                }
            });
            Ok(())
        })
        .run(tauri::generate_context!())
        .expect("falha ao iniciar o Micshare");
}
