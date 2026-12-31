//! Canal de controle via WebSocket (JSON) — `docs/arquitetura.md` §5.
//!
//! O celular abre a sessão com `hello`; o PC responde `welcome` com o
//! `sessionId` e a porta de áudio. Depois, o celular envia `mute`/`volume`
//! e recebe `stats` a 1 Hz.

use std::collections::{HashMap, HashSet};
use std::net::{IpAddr, SocketAddr};
use std::sync::Arc;
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{Duration, SystemTime};

use futures_util::{SinkExt, StreamExt};
use tokio::net::TcpListener;
use tokio::sync::{RwLock, mpsc};
use tokio_tungstenite::tungstenite::Message;

use crate::protocol::{CODEC_OPUS, CODEC_PCM16, CtrlMessage, ERR_CODEC_UNAVAILABLE};

/// Tamanho máximo de uma mensagem de controle (docs §10: 1 KB).
pub const MAX_MESSAGE_LEN: usize = 1024;

/// Intervalo de envio das métricas (`stats`).
pub const STATS_INTERVAL: Duration = Duration::from_secs(1);

type DynError = Box<dyn std::error::Error + Send + Sync>;

/// Configuração do servidor de controle.
#[derive(Debug, Clone)]
pub struct ControlConfig {
    /// Porta WebSocket.
    pub port: u16,
    /// Porta UDP de áudio anunciada no `welcome`.
    pub audio_port: u16,
    /// Profundidade alvo do jitter buffer (ms).
    pub target_buffer_ms: u16,
    /// Token de pareamento exigido; `None` = sem pareamento (MVP).
    pub pairing_token: Option<String>,
}

/// Dados de uma sessão ativa.
#[derive(Debug, Clone, PartialEq, Eq, serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SessionInfo {
    /// Identificador da sessão.
    pub id: String,
    /// IP do celular.
    pub ip: String,
    /// Codec negociado.
    pub codec: String,
    /// Momento da conexão.
    pub connected_at: SystemTime,
}

/// Métricas enviadas ao celular via `stats`.
#[derive(Debug, Clone, Copy, Default, PartialEq)]
pub struct ControlStats {
    /// Percentual de frames perdidos.
    pub loss_pct: f32,
    /// Profundidade do jitter buffer (ms).
    pub buffer_ms: u32,
    /// Lacunas de sequência detectadas.
    pub seq_gaps: u32,
    /// Reconexões.
    pub reconnects: u32,
    /// Latência de rede mediana (ms).
    pub latency_ms: f64,
    /// Latência de rede p95 (ms).
    pub latency_p95_ms: f64,
}

/// Estado compartilhado do canal de controle.
#[derive(Debug)]
pub struct ControlState {
    /// Métricas atuais do pipeline de áudio.
    pub stats: ControlStats,
    /// Estado de mute aplicado pelo celular.
    pub muted: bool,
    /// Ganho de volume aplicado pelo celular.
    pub volume: f32,
}

impl Default for ControlState {
    fn default() -> Self {
        Self {
            stats: ControlStats::default(),
            muted: false,
            volume: 1.0,
        }
    }
}

/// Sessão ativa: dados públicos + canal de envio assíncrono.
#[derive(Debug, Clone)]
struct SessionEntry {
    info: SessionInfo,
    /// Endereço do celular (usado na allowlist de áudio).
    addr: IpAddr,
    /// Codecs que o cliente declarou no `hello` (vazio = cliente antigo).
    declared: Vec<String>,
    tx: mpsc::UnboundedSender<CtrlMessage>,
}

/// Concede o codec de uma sessão.
///
/// Três condições precisam valer, ou a sessão abre em PCM: o PC tem de permitir
/// o codec pedido (config do operador), o libopus embutido tem de ter passado no
/// autoteste, e o cliente tem de ter **comprovado** o codec no `hello.codecs`.
/// Cliente antigo declara lista vazia: nunca recebe Opus, e por isso nunca
/// acontece o "celular codifica Opus, PC decodifica PCM".
#[must_use]
pub fn grant_codec(
    requested: &str,
    declared: &[String],
    configured: &str,
    probe: Option<&crate::audio::CodecProbeState>,
) -> &'static str {
    if requested != crate::protocol::ctrl::CODEC_OPUS
        || configured != crate::protocol::ctrl::CODEC_OPUS
    {
        return crate::protocol::ctrl::CODEC_PCM16;
    }
    let comprovado = declared
        .iter()
        .any(|codec| codec == crate::protocol::ctrl::CODEC_OPUS);
    let provado_no_pc = probe.is_some_and(|probe| probe.allows(crate::protocol::ctrl::CODEC_OPUS));
    if comprovado && provado_no_pc {
        crate::protocol::ctrl::CODEC_OPUS
    } else {
        crate::protocol::ctrl::CODEC_PCM16
    }
}

/// Evento do ciclo de vida de uma sessão de controle.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SessionEvent {
    /// Uma sessão foi criada. Payload: total de sessões ativas.
    Started(usize),
    /// Uma sessão foi encerrada. Payload: total de sessões ativas.
    Ended(usize),
}

/// Notificado a cada mudança no número de sessões de controle.
pub type SessionListener = Arc<dyn Fn(SessionEvent) + Send + Sync>;

/// Servidor de controle WebSocket.
pub struct ControlServer {
    listener: TcpListener,
    config: ControlConfig,
    sessions: Arc<RwLock<HashMap<String, SessionEntry>>>,
    state: Arc<RwLock<ControlState>>,
    session_seq: AtomicU64,
    reconnects: AtomicU64,
    /// IPs que já enviaram `hello` nesta execução (para contar reconexões).
    seen_ips: RwLock<HashSet<String>>,
    /// Notificado sobre criação/encerramento de sessões.
    session_listener: RwLock<Option<SessionListener>>,
    /// Ganho commanded pelo celular (mute/volume) — aplicado no ingest.
    remote_gain: Arc<crate::audio::RemoteGain>,
    /// IPs autorizados a enviar áudio (preenchido no `hello`).
    allowed: Arc<crate::audio::AllowedSources>,
    /// Codec negociado por IP (preenchido no `hello`), lido pelo ingest.
    codecs: Arc<crate::audio::SessionCodecs>,
    /// Codec que o operador permite nas sessões novas (`pcm16`/`opus`).
    configured: RwLock<String>,
    /// Resultado do autoteste do libopus neste binário; `None` = ainda rodando.
    probe: RwLock<Option<crate::audio::CodecProbeState>>,
    /// Offset entre o relógio do celular e o do PC (publicado no `ping`).
    offset: Arc<crate::audio::ClockOffset>,
    /// IPs expulsos pelo operador (não voltam sem ação do usuário).
    blocked: RwLock<HashSet<String>>,
}

impl ControlServer {
    /// Faz bind no socket TCP de controle.
    pub async fn bind(config: ControlConfig) -> std::io::Result<Self> {
        let listener = TcpListener::bind((crate::protocol::BIND_ADDR, config.port)).await?;
        Ok(Self {
            listener,
            config,
            sessions: Arc::new(RwLock::new(HashMap::new())),
            state: Arc::new(RwLock::new(ControlState::default())),
            session_seq: AtomicU64::new(0),
            reconnects: AtomicU64::new(0),
            seen_ips: RwLock::new(HashSet::new()),
            session_listener: RwLock::new(None),
            remote_gain: Arc::new(crate::audio::RemoteGain::new()),
            allowed: Arc::new(crate::audio::AllowedSources::default()),
            codecs: Arc::new(crate::audio::SessionCodecs::default()),
            configured: RwLock::new(crate::protocol::ctrl::CODEC_PCM16.to_owned()),
            probe: RwLock::new(None),
            offset: Arc::new(crate::audio::ClockOffset::default()),
            blocked: RwLock::new(HashSet::new()),
        })
    }

    /// Ganho remoto (mute/volume do celular), compartilhado com o pipeline.
    #[must_use]
    pub fn remote_gain(&self) -> Arc<crate::audio::RemoteGain> {
        Arc::clone(&self.remote_gain)
    }

    /// Allowlist de IPs autorizados a enviar áudio, compartilhada com o pipeline.
    #[must_use]
    pub fn allowed_sources(&self) -> Arc<crate::audio::AllowedSources> {
        Arc::clone(&self.allowed)
    }

    /// Codec vigente por sessão, compartilhado com o pipeline de ingest.
    #[must_use]
    pub fn codec_cell(&self) -> Arc<crate::audio::SessionCodecs> {
        Arc::clone(&self.codecs)
    }

    /// Codec que o operador permite nas sessões novas.
    pub async fn configured_codec(&self) -> String {
        self.configured.read().await.clone()
    }

    /// Registra o resultado do autoteste do libopus (chamado pelo `Server`).
    pub async fn set_probe(&self, probe: crate::audio::CodecProbeState) {
        let reason = probe.reason().to_owned();
        *self.probe.write().await = Some(probe);
        eprintln!("[codec] autoteste: {reason}");
    }

    /// Codecs que a UI pode listar: PCM sempre; Opus apenas se comprovado.
    ///
    /// O `configured` não entra aqui — ele é a escolha do operador entre os que
    /// o binário provou, não um motivo para oferecer o que não foi provado.
    pub async fn codec_status(&self) -> (Vec<&'static str>, String) {
        let probe = self.probe.read().await.clone();
        let allowed = match probe.as_ref() {
            // Sem probe ainda: só PCM, para nunca prometer o que não foi testado.
            None => vec![CODEC_PCM16],
            Some(probe) if probe.allows(CODEC_OPUS) => vec![CODEC_PCM16, CODEC_OPUS],
            Some(_) => vec![CODEC_PCM16],
        };
        let reason = probe
            .as_ref()
            .map_or_else(|| "pendente".to_owned(), |probe| probe.reason().to_owned());
        (allowed, reason)
    }

    /// Muda o codec permitido nas sessões e re-negocia as que estão vivas.
    ///
    /// Retorna o código do erro quando o pedido é impossível, para o comando
    /// Tauri devolver a razão em vez de deixar a UI mostrando um codec que o
    /// servidor não aceita.
    pub async fn set_codec(&self, codec: &str) -> Result<(), String> {
        let probe = self.probe.read().await.clone();
        if codec != CODEC_PCM16 && codec != CODEC_OPUS {
            return Err(format!("codec desconhecido: {codec}"));
        }
        if codec == CODEC_OPUS && !probe.as_ref().is_some_and(|probe| probe.allows(CODEC_OPUS)) {
            return Err("libopus não comprovado neste binário".to_owned());
        }
        *self.configured.write().await = codec.to_owned();

        // Re-negocia quem está conectado: só para clientes que declararam
        // `codecs` (um cliente antigo não entende a mensagem `codec`).
        let entries: Vec<SessionEntry> = self.sessions.read().await.values().cloned().collect();
        for entry in entries {
            if entry.declared.is_empty() {
                continue;
            }
            let granted = grant_codec(codec, &entry.declared, codec, probe.as_ref());
            self.codecs
                .allow(entry.addr, crate::audio::codec_from_str(granted));
            let _ = entry.tx.send(CtrlMessage::Codec {
                codec: granted.to_owned(),
            });
        }
        Ok(())
    }

    /// Offset entre o relógio do celular e o do PC, compartilhado com o
    /// rastreador de latência do pipeline de áudio.
    #[must_use]
    pub fn clock_offset(&self) -> Arc<crate::audio::ClockOffset> {
        Arc::clone(&self.offset)
    }

    /// Registra o notificado de criação/encerramento de sessões.
    ///
    /// Usado pelo servidor para suspender o beacon de descoberta enquanto há
    /// celular conectado e para esvaziar o jitter buffer quando o celular
    /// começa a transmitir.
    pub async fn set_session_listener(&self, listener: SessionListener) {
        let mut slot = self.session_listener.write().await;
        *slot = Some(listener);
    }

    /// Avisa o listener sobre uma mudança no número de sessões.
    async fn notify_session_event(&self, event: SessionEvent) {
        let listener = self.session_listener.read().await.clone();
        if let Some(listener) = listener {
            listener(event);
        }
    }

    /// Porta efetivamente vinculada.
    pub fn local_addr(&self) -> std::io::Result<SocketAddr> {
        self.listener.local_addr()
    }

    /// Snapshot das sessões ativas.
    pub async fn sessions(&self) -> Vec<SessionInfo> {
        self.sessions
            .read()
            .await
            .values()
            .map(|entry| entry.info.clone())
            .collect()
    }

    /// Snapshot do estado de controle.
    pub async fn state(&self) -> ControlState {
        let state = self.state.read().await;
        ControlState {
            stats: state.stats,
            muted: state.muted,
            volume: state.volume,
        }
    }

    /// Atualiza as métricas divulgadas em `stats`.
    pub async fn set_stats(&self, stats: ControlStats) {
        self.state.write().await.stats = stats;
    }

    /// Número de reconexões (novos `hello` de IPs que já se conectaram).
    #[must_use]
    pub fn reconnects(&self) -> u32 {
        self.reconnects.load(Ordering::Relaxed) as u32
    }

    /// Encerra todas as sessões.
    pub async fn disconnect_all(&self) {
        let entries: Vec<SessionEntry> = self.sessions.read().await.values().cloned().collect();
        for entry in entries {
            let _ = entry.tx.send(CtrlMessage::Bye);
            self.allowed.revoke(entry.addr);
            self.codecs.revoke(entry.addr);
        }
        self.sessions.write().await.clear();
    }

    /// Expulsa a sessão de um IP (e barra o IP de voltar).
    ///
    /// O `Bye` fecha o WebSocket; o IP entra na lista de barrados, então um
    /// `hello` novo é recusado com `kicked`. A limpeza da sessão (allowlist e
    /// célula de codec) acontece quando a conexão cai de fato — mas o áudio
    /// é revogado na hora, para o celular parar de injetar som imediatamente.
    ///
    /// Retorna `true` se havia sessão para esse IP.
    pub async fn kick(&self, ip: &str) -> bool {
        let entries: Vec<SessionEntry> = self.sessions.read().await.values().cloned().collect();
        let mut kicked = false;

        for entry in entries {
            if entry.info.ip != ip {
                continue;
            }
            kicked = true;
            let _ = entry.tx.send(CtrlMessage::Bye);
            self.allowed.revoke(entry.addr);
            self.codecs.revoke(entry.addr);
        }

        if kicked {
            self.blocked.write().await.insert(ip.to_owned());
            eprintln!("[controle] sessão de {ip} expulsa pelo operador");
        }

        kicked
    }

    /// Loop principal: aceita conexões e envia `stats` a 1 Hz.
    pub async fn run(self: Arc<Self>) -> std::io::Result<()> {
        let mut ticker = tokio::time::interval(STATS_INTERVAL);
        ticker.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Skip);

        loop {
            tokio::select! {
                accepted = self.listener.accept() => {
                    let (stream, peer) = accepted?;
                    let server = Arc::clone(&self);
                    tokio::spawn(async move {
                        if let Err(err) = server.handle_connection(stream, peer).await {
                            eprintln!("[controle] conexão encerrada com erro: {err}");
                        }
                    });
                }
                _ = ticker.tick() => {
                    self.broadcast_stats().await;
                }
            }
        }
    }

    /// Envia `stats` para todas as sessões ativas.
    async fn broadcast_stats(&self) {
        let state = self.state.read().await;
        let message = CtrlMessage::Stats {
            loss_pct: state.stats.loss_pct,
            buffer_ms: state.stats.buffer_ms,
            seq_gaps: state.stats.seq_gaps,
            reconnects: self.reconnects(),
            latency_ms: state.stats.latency_ms,
            latency_p95_ms: state.stats.latency_p95_ms,
        };
        drop(state);
        self.broadcast(&message).await;

        // Downgrades decididos no ingest chegam aqui: o aviso pelo WS é do
        // canal de controle, e 1 Hz é curto o bastante para o usuário não
        // perceber o silêncio de uma troca de codec.
        let pendentes = self.codecs.take_pending();
        if !pendentes.is_empty() {
            let entries: Vec<SessionEntry> = self.sessions.read().await.values().cloned().collect();
            for entry in entries {
                if pendentes.contains(&entry.addr) && !entry.declared.is_empty() {
                    let _ = entry.tx.send(CtrlMessage::Codec {
                        codec: CODEC_PCM16.to_owned(),
                    });
                }
            }
        }
    }

    /// Envia uma mensagem para todas as sessões ativas.
    async fn broadcast(&self, message: &CtrlMessage) {
        let entries: Vec<SessionEntry> = self.sessions.read().await.values().cloned().collect();
        for entry in entries {
            let _ = entry.tx.send(message.clone());
        }
    }

    /// Trata uma conexão WebSocket.
    async fn handle_connection(
        &self,
        stream: tokio::net::TcpStream,
        peer: SocketAddr,
    ) -> Result<(), DynError> {
        let ws = tokio_tungstenite::accept_async(stream).await?;
        let (mut writer, mut reader) = ws.split();
        let (tx, mut rx) = mpsc::unbounded_channel::<CtrlMessage>();

        // Tarefa exclusiva de escrita: `stats` e `welcome` não disputam o socket.
        let writer_task = tokio::spawn(async move {
            while let Some(message) = rx.recv().await {
                let payload = serde_json::to_string(&message)?;
                if writer.send(Message::Text(payload.into())).await.is_err() {
                    break;
                }
            }
            let _ = writer.close().await;
            Ok::<(), serde_json::Error>(())
        });

        let ip = peer.ip().to_string();
        let peer_ip = peer.ip();
        let mut session_id: Option<String> = None;
        // Erro de leitura do socket. Antes, o `?` propagava o erro e pulava
        // a limpeza da sessão, deixando a entrada no mapa (e o canal mpsc
        // aberto) para sempre — um vazamento por desconexão abrupta.
        let mut read_error: Option<DynError> = None;

        while let Some(message) = reader.next().await {
            let message = match message {
                Ok(message) => message,
                Err(err) => {
                    read_error = Some(Box::new(err));
                    break;
                }
            };
            if message.is_close() {
                break;
            }
            if message.len() > MAX_MESSAGE_LEN {
                let _ = tx.send(CtrlMessage::Error {
                    code: "message_too_large".into(),
                    message: format!("mensagem excede {MAX_MESSAGE_LEN} bytes"),
                });
                continue;
            }

            let Ok(text) = message.into_text() else {
                continue;
            };

            match serde_json::from_str::<CtrlMessage>(&text) {
                Ok(CtrlMessage::Hello {
                    v: _,
                    token,
                    sample_rate,
                    channels,
                    frame_ms,
                    codec,
                    codecs,
                }) => {
                    // Uma conexão só pode abrir UMA sessão: um `hello`
                    // repetido criaria uma segunda entrada no mapa e a
                    // limpeza removeria só a última (vazando a primeira).
                    if session_id.is_some() {
                        let _ = tx.send(CtrlMessage::Error {
                            code: "already_connected".into(),
                            message: "hello já recebido nesta conexão".into(),
                        });
                        continue;
                    }

                    // IP expulso pelo operador: a sessão não abre. O barrado
                    // só sai quando o PC reinicia (ou quando o operador
                    // limpa a lista) — reconectar não desfaz a expulsão.
                    if self.blocked.read().await.contains(&ip) {
                        let _ = tx.send(CtrlMessage::Error {
                            code: "kicked".into(),
                            message: "sessão encerrada pelo operador do PC".into(),
                        });
                        eprintln!("[controle] {ip} recusado: sessão barrada");
                        break;
                    }

                    if let Some(expected) = &self.config.pairing_token {
                        if &token != expected {
                            let _ = tx.send(CtrlMessage::Error {
                                code: "unauthorized".into(),
                                message: "código de pareamento inválido".into(),
                            });
                            break;
                        }
                    }

                    let id = self.new_session_id();
                    // Concessão real: o pedido do cliente só vira verdade se o
                    // operador permitir, o libopus deste binário tiver passado
                    // no autoteste e o cliente tiver comprovado o codec. PCM é
                    // sempre o piso — sem buraco negro em nenhuma combinação.
                    let probe = self.probe.read().await.clone();
                    let configured = self.configured.read().await.clone();
                    let negociado = grant_codec(&codec, &codecs, &configured, probe.as_ref());
                    if negociado != codec {
                        eprintln!(
                            "[controle] {ip}: pedido {codec}, concedido {negociado} \
                             (config={configured}, probe={})",
                            probe.as_ref().map_or("pendente", |p| p.reason())
                        );
                        if codec != CODEC_PCM16 {
                            let _ = tx.send(CtrlMessage::Error {
                                code: ERR_CODEC_UNAVAILABLE.into(),
                                message: format!(
                                    "codec {codec} indisponível; sessão abre em {negociado}"
                                ),
                            });
                        }
                    }
                    let negotiated = negociado;

                    // Reconexão: mesmo IP conectando de novo nesta execução.
                    {
                        let mut seen = self.seen_ips.write().await;
                        if !seen.insert(ip.clone()) {
                            self.reconnects.fetch_add(1, Ordering::Relaxed);
                        }
                    }

                    self.sessions.write().await.insert(
                        id.clone(),
                        SessionEntry {
                            info: SessionInfo {
                                id: id.clone(),
                                ip: ip.clone(),
                                codec: negotiated.to_owned(),
                                connected_at: SystemTime::now(),
                            },
                            addr: peer_ip,
                            declared: codecs.clone(),
                            tx: tx.clone(),
                        },
                    );

                    // Só o IP com sessão de controle envia áudio: sem isso,
                    // qualquer host da LAN injeta ruído no microfone do usuário.
                    self.allowed.allow(peer_ip);
                    // A célula de codec tem a mesma lifecycle da allowlist: o
                    // ingest só aceita o codec concedido aqui.
                    self.codecs
                        .allow(peer_ip, crate::audio::codec_from_str(negotiated));

                    // Avisa ANTES do `welcome`: o celular só começa a
                    // transmitir depois de recebê-lo, e o listener esvazia o
                    // jitter buffer para a sequência recomeçar do zero.
                    let active = self.sessions.read().await.len();
                    self.notify_session_event(SessionEvent::Started(active))
                        .await;

                    let _ = tx.send(CtrlMessage::Welcome {
                        session_id: id.clone(),
                        audio_port: self.config.audio_port,
                        target_buffer_ms: self.config.target_buffer_ms,
                        codec: negotiated.to_owned(),
                        muted: self.remote_gain.muted(),
                        volume: self.remote_gain.volume() as f32
                            / crate::audio::VOLUME_UNITY as f32,
                    });

                    eprintln!(
                        "[controle] sessão {id} ({ip}) codec={negotiated} \
                         sample_rate={sample_rate} channels={channels} frame_ms={frame_ms}"
                    );
                    session_id = Some(id);
                }
                Ok(CtrlMessage::Mute { value }) => {
                    if session_id.is_some() {
                        self.state.write().await.muted = value;
                        self.remote_gain.set_mute(value);
                    }
                }
                Ok(CtrlMessage::Volume { value }) => {
                    if session_id.is_some() {
                        let clamped = value.clamp(0.0, 4.0);
                        self.state.write().await.volume = clamped;
                        // `f32` (0.0..=4.0) → fixed-point (0..=4000).
                        self.remote_gain
                            .set_volume((clamped * crate::audio::VOLUME_UNITY as f32) as u32);
                    }
                }
                Ok(CtrlMessage::Ping {
                    id,
                    t0_ms,
                    offset_ms,
                }) => {
                    if session_id.is_some() {
                        // O offset publicado no ping é a medição do ping
                        // anterior: o PC usa para traduzir o `capture_ts`
                        // (relógio do celular) para o seu próprio relógio.
                        if let Some(offset) = offset_ms {
                            self.offset.set_ms(offset);
                        }
                        let _ = tx.send(CtrlMessage::Pong {
                            id,
                            t0_ms,
                            t1_ms: crate::audio::latency::now_ms(),
                        });
                    }
                }
                Ok(CtrlMessage::Bye) => break,
                Ok(other) => {
                    let _ = tx.send(CtrlMessage::Error {
                        code: "unknown".into(),
                        message: format!("mensagem não esperada: {other:?}"),
                    });
                }
                Err(err) => {
                    let _ = tx.send(CtrlMessage::Error {
                        code: "bad_message".into(),
                        message: err.to_string(),
                    });
                }
            }
        }

        if let Some(id) = session_id {
            let removed = self.sessions.write().await.remove(&id);
            // O IP sai da allowlist quando a sessão fecha — outro host da LAN
            // passa a ser descartado no ingest.
            if let Some(entry) = removed {
                self.allowed.revoke(entry.addr);
                self.codecs.revoke(entry.addr);
            }
            eprintln!("[controle] sessão {id} encerrada");
            let remaining = self.sessions.read().await.len();
            self.notify_session_event(SessionEvent::Ended(remaining))
                .await;
        }

        drop(tx);
        let _ = writer_task.await;
        match read_error {
            Some(err) => Err(err),
            None => Ok(()),
        }
    }

    /// Gera o próximo identificador de sessão (`c0001`, `c0002`, ...).
    fn new_session_id(&self) -> String {
        let n = self.session_seq.fetch_add(1, Ordering::Relaxed) + 1;
        format!("c{n:04x}")
    }
}
