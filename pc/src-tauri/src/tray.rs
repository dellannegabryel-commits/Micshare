//! Ícone de bandeja do Micshare.
//!
//! O console é uma janela de uma tela só, mas o servidor precisa ficar
//! acessível: fechar a janela não pode derrubar o áudio que já está rodando
//! para o Discord/OBS. A bandeja é o caminho de volta — e o lugar natural
//! para parar o servidor.
//!
//! Falha de bandeja **não** derruba o app: o console continua na janela.

use tauri::menu::{MenuBuilder, MenuItemBuilder};
use tauri::{AppHandle, Emitter, Manager};
use tauri_plugin_tray::TrayIconBuilder;

/// Cria o ícone de bandeja com o menu do console.
///
/// Erros aqui são logged e ignorados: a bandeja é conveniência, não
/// pré-requisito para o áudio funcionar.
///
/// Retorna `true` quando o ícone existe — a UI usa isso para não oferecer
/// "enviar para a bandeja" quando não há para onde voltar.
pub fn build(app: &AppHandle) -> bool {
    let menu = match build_menu(app) {
        Ok(menu) => menu,
        Err(err) => {
            eprintln!("[tray] menu indisponível: {err}");
            return false;
        }
    };

    let mut builder = TrayIconBuilder::new().tooltip("Micshare").menu(&menu);

    if let Some(icon) = app.default_window_icon() {
        builder = builder.icon(icon.clone());
    }

    let builder = builder.on_menu_event(|app, event| match event.id.as_ref() {
        "abrir" => show_console(app),
        "parar" => {
            // Parar o servidor pelo menu é o gesto de "desligar o microfone".
            let _ = app.emit("tray-stop-server", ());
        }
        "sair" => app.exit(0),
        _ => {}
    });

    if let Err(err) = builder.build(app) {
        eprintln!("[tray] falha ao criar o ícone: {err}");
        return false;
    }

    true
}

/// Monta o menu da bandeja.
fn build_menu<R: tauri::Runtime>(app: &AppHandle<R>) -> tauri::Result<tauri::menu::Menu<R>> {
    let abrir = MenuItemBuilder::new("Abrir console")
        .id("abrir")
        .build(app)?;
    let parar = MenuItemBuilder::new("Parar servidor")
        .id("parar")
        .build(app)?;
    let sair = MenuItemBuilder::new("Sair").id("sair").build(app)?;

    MenuBuilder::new(app)
        .item(&abrir)
        .item(&parar)
        .item(&sair)
        .build()
}

/// Traz a janela do console para a frente.
fn show_console<R: tauri::Runtime>(app: &AppHandle<R>) {
    if let Some(window) = app.get_webview_window("main") {
        let _ = window.show();
        let _ = window.unminimize();
        let _ = window.set_focus();
    }
}
