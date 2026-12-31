//! Estado compartilhado entre o backend Rust e a UI (Tauri `State`).

use std::sync::Arc;

use tokio::sync::RwLock;

use crate::audio::LevelSnapshot;
use crate::config::ServerConfig;
use crate::control::SessionInfo;
use crate::discovery::BeaconStatus;
use crate::error::CommandError;
use crate::server::{Server, ServerStats};

/// Estado gerenciado pela aplicação Tauri.
pub struct AppState {
    config: RwLock<ServerConfig>,
    server: RwLock<Option<Arc<Server>>>,
    /// Último erro de inicialização, para a UI exibir com código.
    last_error: RwLock<Option<CommandError>>,
    /// Task emissoa de `server-stats` (garante um único emitter por app).
    ///
    /// Usa o `JoinHandle` do runtime do Tauri (o `spawn` de
    /// `tauri::async_runtime` retorna esse tipo, não o do tokio).
    stats_emitter: RwLock<Option<tauri::async_runtime::JoinHandle<()>>>,
    /// Task emissoa de `meter-level` (mesma política do de stats).
    level_emitter: RwLock<Option<tauri::async_runtime::JoinHandle<()>>>,
    /// `true` quando o ícone de bandeja foi criado com sucesso.
    tray_ready: std::sync::atomic::AtomicBool,
}

// `AppState::new()` e `Default` precisam dos mesmos campos; o `AtomicBool`
// não deriva `Default` no Rust 2024, então o `#[derive(Default)]` foi
// removido e as duas implementações são manuais.
impl Default for AppState {
    fn default() -> Self {
        Self {
            config: RwLock::new(ServerConfig::default()),
            server: RwLock::new(None),
            last_error: RwLock::new(None),
            stats_emitter: RwLock::new(None),
            level_emitter: RwLock::new(None),
            tray_ready: std::sync::atomic::AtomicBool::new(false),
        }
    }
}

impl AppState {
    /// Cria o estado com a configuração padrão.
    #[must_use]
    pub fn new() -> Self {
        Self {
            config: RwLock::new(ServerConfig::default()),
            server: RwLock::new(None),
            last_error: RwLock::new(None),
            stats_emitter: RwLock::new(None),
            level_emitter: RwLock::new(None),
            tray_ready: std::sync::atomic::AtomicBool::new(false),
        }
    }

    /// Configuração atual.
    pub async fn config(&self) -> ServerConfig {
        self.config.read().await.clone()
    }

    /// Substitui a configuração atual.
    pub async fn set_config(&self, config: ServerConfig) {
        *self.config.write().await = config;
    }

    /// Muda o codec permitido e guarda a escolha na config em memória, para o
    /// restart do servidor manter o que o operador escolheu na UI.
    pub async fn set_codec(&self, codec: String) -> Result<String, CommandError> {
        let server =
            self.server.read().await.clone().ok_or_else(|| {
                CommandError::new("serverNotRunning", "servidor não está rodando")
            })?;

        server
            .set_codec(&codec)
            .await
            .map_err(|err| CommandError::new("codecUnavailable", format!("{err}")))?;

        let mut config = self.config().await;
        config.codec = codec.clone();
        self.set_config(config).await;
        Ok(codec)
    }

    /// Inicia o servidor (descoberta + controle + áudio).
    ///
    /// Retorna `Err(CommandError)` com código estável em caso de falha.
    pub async fn start_server(&self, config: Option<ServerConfig>) -> Result<(), CommandError> {
        // Aplica a configuração fornecida (se houver) antes de iniciar.
        if let Some(config) = config {
            self.set_config(config).await;
        }

        // Derruba o servidor anterior antes de bindar as portas de novo.
        // Solta o write-lock antes do await para não bloquear leituras.
        let previous = self.server.write().await.take();
        if let Some(previous) = previous {
            previous.stop().await;
        }

        let config = self.config().await;
        let audio_port = config.audio_port;
        let ctrl_port = config.ctrl_port;

        let server = Server::start(config)
            .await
            .map_err(|err| classify_start_error(err, audio_port, ctrl_port))?;

        *self.server.write().await = Some(server);
        *self.last_error.write().await = None;
        Ok(())
    }

    /// Encerra o servidor e limpa o último erro.
    pub async fn stop_server(&self) {
        let server = self.server.write().await.take();
        if let Some(server) = server {
            server.stop().await;
        }
        *self.last_error.write().await = None;
    }

    /// Registra o último erro de inicialização (para auto-start na UI).
    pub async fn set_last_error(&self, error: CommandError) {
        *self.last_error.write().await = Some(error);
    }

    /// Último erro registrado, se houver.
    pub async fn last_error(&self) -> Option<CommandError> {
        self.last_error.read().await.clone()
    }

    /// `true` se o servidor está rodando.
    pub async fn is_running(&self) -> bool {
        self.server.read().await.is_some()
    }

    /// Servidor em execução, se houver.
    pub async fn server(&self) -> Option<Arc<Server>> {
        self.server.read().await.clone()
    }

    /// Estatísticas agregadas do servidor.
    pub async fn stats(&self) -> ServerStats {
        match self.server.read().await.as_ref() {
            Some(server) => server.stats().await,
            None => ServerStats::default(),
        }
    }

    /// Nível atual do áudio (pico/RMS/peak hold).
    ///
    /// Sem pipeline de áudio (nenhum dispositivo de saída), devolve silêncio.
    pub async fn level(&self) -> LevelSnapshot {
        match self.server.read().await.as_ref() {
            Some(server) => server.level(),
            None => LevelSnapshot::silent(),
        }
    }

    /// Identidade do host na LAN (nome, IP e as três portas).
    ///
    /// Funciona com o servidor parado: o topo do console mostra para onde
    /// o celular deve apontar mesmo antes de o servidor subir.
    pub async fn host_info(&self) -> crate::server::HostInfo {
        crate::server::host_info(
            &self.config().await,
            self.tray_ready.load(std::sync::atomic::Ordering::Relaxed),
        )
    }

    /// Registra que o ícone de bandeja foi criado.
    pub fn set_tray_ready(&self, ready: bool) {
        self.tray_ready
            .store(ready, std::sync::atomic::Ordering::Relaxed);
    }

    /// Expulsa a sessão de um IP (e barra o IP de voltar).
    pub async fn kick(&self, ip: &str) -> bool {
        match self.server.read().await.as_ref() {
            Some(server) => server.kick(ip).await,
            None => false,
        }
    }

    /// Sessões de controle ativas.
    pub async fn sessions(&self) -> Vec<SessionInfo> {
        match self.server.read().await.as_ref() {
            Some(server) => server.sessions().await,
            None => Vec::new(),
        }
    }

    /// Estado do beacon de descoberta, se estiver rodando.
    pub async fn discovery_status(&self) -> Option<BeaconStatus> {
        self.server
            .read()
            .await
            .as_ref()
            .map(|server| server.discovery().status())
    }

    /// Liga ou desliga o mute da reprodução no PC (no-op se parado).
    pub async fn set_mute(&self, muted: bool) {
        if let Some(server) = self.server.read().await.as_ref() {
            server.set_mute(muted);
        }
    }

    /// Define o volume da reprodução no PC (no-op se parado).
    pub async fn set_volume(&self, volume: u32) {
        if let Some(server) = self.server.read().await.as_ref() {
            server.set_volume(volume);
        }
    }

    /// Troca o dispositivo de saída em quente.
    ///
    /// Retorna o nome do dispositivo aberto, ou `CommandError` estruturado.
    pub async fn set_output_device(
        &self,
        device_substring: Option<String>,
    ) -> Result<String, CommandError> {
        let server =
            self.server.read().await.clone().ok_or_else(|| {
                CommandError::new("serverNotRunning", "servidor não está rodando")
            })?;

        // O swap bloqueia brevemente (join da thread do stream antigo + abertura
        // do novo); roda em thread dedicada para não travar o runtime do Tauri.
        let name = device_substring.clone();
        tokio::task::spawn_blocking(move || server.set_output_device(name.as_deref()))
            .await
            .map_err(|err| CommandError::internal(format!("falha na troca de dispositivo: {err}")))?
            .map_err(CommandError::audio_device)
    }

    /// Registra a task emissoa de `server-stats`, abortando a anterior (se houver).
    ///
    /// Garante um único emitter por aplicação: o auto-start do `setup` e o
    /// `start_server` da UI podem ser chamados em sequência (restart) e, sem
    /// isso, duas tasks emitiriam stats em paralelo.
    pub async fn install_stats_emitter(&self, handle: tauri::async_runtime::JoinHandle<()>) {
        let mut slot = self.stats_emitter.write().await;
        if let Some(previous) = slot.take() {
            previous.abort();
        }
        *slot = Some(handle);
    }

    /// Registra a task emissoa de `meter-level`, abortando a anterior.
    ///
    /// Mesma política do emitter de stats: um emissor só por aplicação.
    pub async fn install_level_emitter(&self, handle: tauri::async_runtime::JoinHandle<()>) {
        let mut slot = self.level_emitter.write().await;
        if let Some(previous) = slot.take() {
            previous.abort();
        }
        *slot = Some(handle);
    }

    /// Habilita ou desabilita o anúncio do beacon.
    pub async fn set_discovery_enabled(&self, enabled: bool) {
        if let Some(server) = self.server.read().await.as_ref() {
            server.discovery().set_enabled(enabled);
        }
    }
}

/// Classifica um erro de `Server::start` em um `CommandError` com código.
///
/// O `Server::start` retorna um `Box<dyn Error>`; inspecionamos a causa raiz
/// para mapear `AddrInUse` → `portInUse`, preservando o código estável.
fn classify_start_error(
    err: Box<dyn std::error::Error + Send + Sync>,
    audio_port: u16,
    ctrl_port: u16,
) -> CommandError {
    // Percorre a cadeia de causas procurando um `io::Error` de bind.
    let mut source = Some(err.as_ref() as &(dyn std::error::Error + 'static));
    while let Some(current) = source {
        if let Some(io) = current.downcast_ref::<std::io::Error>() {
            use std::io::ErrorKind;
            match io.kind() {
                ErrorKind::AddrInUse => {
                    // Descobre qual porta colidiu inspecionando a mensagem.
                    let text = io.to_string();
                    let port = if text.contains(&ctrl_port.to_string()) {
                        ctrl_port
                    } else {
                        audio_port
                    };
                    return CommandError::port_in_use(port);
                }
                ErrorKind::PermissionDenied => return CommandError::permission_denied(io),
                _ => {}
            }
        }
        source = current.source();
    }

    CommandError::internal(err)
}

/// Hostname do PC, usado como nome padrão no beacon.
#[must_use]
pub fn default_host_name() -> String {
    hostname::get()
        .unwrap_or_default()
        .to_string_lossy()
        .into_owned()
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io;

    #[test]
    fn classify_addr_in_use_vira_port_in_use() {
        let io_err = io::Error::from(io::ErrorKind::AddrInUse);
        let boxed: Box<dyn std::error::Error + Send + Sync> = Box::new(io_err);
        let err = classify_start_error(boxed, 41235, 41236);
        assert_eq!(err.code, "portInUse");
    }

    #[test]
    fn classify_generico_vira_internal() {
        let boxed: Box<dyn std::error::Error + Send + Sync> = "boom".into();
        let err = classify_start_error(boxed, 41235, 41236);
        assert_eq!(err.code, "internal");
    }
}
