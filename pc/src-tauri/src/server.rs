//! Orquestra as três portas do servidor: descoberta (UDP), controle (WS) e áudio.
//!
//! O `Server` é o dono do ciclo de vida: inicia os subsistemas, mantém as
//! métricas agregadas e encerra tudo de forma limpa.

use std::sync::Arc;
use std::time::Duration;

use serde::Serialize;
use tokio::task::JoinHandle;

use crate::audio::{
    AudioConfig, AudioControls, AudioPipeline, JitterMetrics, LatencyTracker, LevelSnapshot,
    VOLUME_UNITY,
};
use crate::config::ServerConfig;
use crate::control::{ControlConfig, ControlServer, ControlStats, SessionEvent, SessionInfo};
use crate::discovery::{BeaconConfig, Discovery};
use crate::state::default_host_name;

type DynError = Box<dyn std::error::Error + Send + Sync>;

/// Profundidade alvo do jitter buffer (ms). Baixa = latência primeiro.
pub const TARGET_BUFFER_MS: u16 = 20;

/// Intervalo de publicação das métricas no canal de controle.
const STATS_INTERVAL: Duration = Duration::from_secs(1);

/// Identidade do host na LAN — o que o topo do console mostra.
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct HostInfo {
    /// Nome anunciado no beacon (hostname do PC por padrão).
    pub name: String,
    /// IP IPv4 do host na LAN (`None` se só houver loopback).
    pub ip: Option<String>,
    /// Porta do beacon de descoberta (UDP broadcast).
    pub discovery_port: u16,
    /// Porta do áudio (UDP unicast).
    pub audio_port: u16,
    /// Porta do controle (WebSocket).
    pub control_port: u16,
    /// `true` quando o ícone de bandeja existe.
    ///
    /// A UI usa isso para não oferecer "enviar para a bandeja" quando não há
    /// bandeja: esconder a janela sem ícone para trazê-la de volta é o
    /// caminho para o usuário perder o console.
    pub tray: bool,
}

/// Monta a identidade do host a partir da configuração.
#[must_use]
pub fn host_info(config: &ServerConfig, tray: bool) -> HostInfo {
    HostInfo {
        name: config.name.clone().unwrap_or_else(default_host_name),
        ip: crate::discovery::targets::local_ipv4().map(|ip| ip.to_string()),
        discovery_port: crate::protocol::DISCOVERY_PORT,
        audio_port: config.audio_port,
        control_port: config.ctrl_port,
        tray,
    }
}

/// Estatísticas agregadas do servidor, espelhando `ServerStats` no frontend.
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ServerStats {
    /// Se o servidor está rodando.
    pub running: bool,
    /// Sessões de controle ativas.
    pub sessions: u32,
    /// Métricas do jitter buffer.
    pub jitter: JitterMetrics,
    /// Frames de áudio processados por segundo.
    pub fps: f32,
    /// Percentual de frames perdidos.
    pub loss_pct: f32,
    /// Dispositivo de saída em uso.
    pub device_name: String,
    /// `true` se a reprodução no PC está mutada.
    pub muted: bool,
    /// Volume da reprodução no PC (fixed-point: 1000 = 100%).
    pub volume: u32,
    /// Reconexões (novos `hello` de IPs que já se conectaram).
    pub reconnects: u32,
    /// Latência de rede mediana (capture → chegada no PC), em ms.
    pub latency_ms: f64,
    /// Latência de rede p95, em ms.
    pub latency_p95_ms: f64,
    /// Codecs que a UI pode listar (PCM sempre; Opus só se comprovado).
    pub codec_allowed: Vec<String>,
    /// Codec que o operador permite nas sessões novas.
    pub codec_configured: String,
    /// Motivo do autoteste: versão do libopus quando passou, erro quando não.
    pub codec_reason: String,
    /// Codecs em vigor nas sessões vivas (para o painel mostrar a verdade).
    pub codec_sessions: Vec<String>,
}

impl Default for ServerStats {
    fn default() -> Self {
        Self {
            running: false,
            sessions: 0,
            jitter: JitterMetrics::default(),
            fps: 0.0,
            loss_pct: 0.0,
            device_name: String::new(),
            muted: false,
            volume: VOLUME_UNITY,
            reconnects: 0,
            latency_ms: 0.0,
            latency_p95_ms: 0.0,
            codec_allowed: vec![crate::protocol::ctrl::CODEC_PCM16.to_owned()],
            codec_configured: crate::protocol::ctrl::CODEC_PCM16.to_owned(),
            codec_reason: String::new(),
            codec_sessions: Vec::new(),
        }
    }
}

/// Servidor PC: coordena descoberta, controle e áudio.
pub struct Server {
    config: ServerConfig,
    discovery: Arc<Discovery>,
    control: Arc<ControlServer>,
    audio: Option<Arc<AudioPipeline>>,
    tasks: Vec<JoinHandle<()>>,
    /// Mute/volume da reprodução no PC (compartilhado com o sink).
    controls: AudioControls,
    /// Latência de rede (capture → chegada no PC).
    latency: Arc<LatencyTracker>,
}

impl Server {
    /// Inicia os subsistemas e sobe as tasks de background.
    pub async fn start(config: ServerConfig) -> Result<Arc<Self>, DynError> {
        // Descoberta: beacon UDP em 41234.
        let discovery = Arc::new(
            Discovery::start(BeaconConfig {
                name: config.name.clone().unwrap_or_else(default_host_name),
                audio_port: config.audio_port,
                ctrl_port: config.ctrl_port,
                pairing_code: String::new(),
            })
            .await?,
        );

        // Controle: WebSocket em 41236.
        let control = Arc::new(
            ControlServer::bind(ControlConfig {
                port: config.ctrl_port,
                audio_port: config.audio_port,
                target_buffer_ms: TARGET_BUFFER_MS,
                pairing_token: None,
            })
            .await?,
        );

        let mut tasks = Vec::new();

        // Autoteste do libopus ANTES de aceitar sessões: um codec que não foi
        // provado neste binário não pode ser concedido nem aparecer no seletor.
        let probe = tokio::task::spawn_blocking(crate::audio::codec_self_test).await?;
        let opus_comprovado = matches!(probe, crate::audio::CodecProbeState::Proven(_));
        control.set_probe(probe).await;
        if let Err(err) = control.set_codec(&config.codec).await {
            eprintln!(
                "[codec] config {} recusado ({err}); servidor fica em PCM",
                config.codec
            );
        } else if config.codec != crate::protocol::ctrl::CODEC_PCM16 {
            eprintln!(
                "[codec] sessões novas preferem {} (libopus comprovado: {opus_comprovado})",
                config.codec
            );
        }

        // Controles de reprodução do PC (mute/volume). Criados aqui para
        // sobreviverem a falhas do pipeline de áudio (sem dispositivo, os
        // comandos continuam funcionando e o estado permanece visível).
        let controls = AudioControls::new();

        // Latência de rede: o offset é publicado pelo celular no `ping` e
        // compartilhado com o pipeline de áudio.
        let latency = Arc::new(LatencyTracker::new(control.clock_offset()));

        let control_task = {
            let control = Arc::clone(&control);
            tokio::spawn(async move {
                if let Err(err) = control.run().await {
                    eprintln!("[controle] servidor encerrado com erro: {err}");
                }
            })
        };
        tasks.push(control_task);

        // Áudio: recebe os frames do celular (UDP 41235) e reproduz no PC.
        let audio = match AudioPipeline::start(
            AudioConfig {
                port: config.audio_port,
                device_substring: config.device_substring.clone(),
                target_buffer_ms: TARGET_BUFFER_MS,
            },
            controls.clone(),
            control.remote_gain(),
            control.allowed_sources(),
            Some(Arc::clone(&latency)),
            control.codec_cell(),
        )
        .await
        {
            Ok(pipeline) => {
                eprintln!("[áudio] saída: {}", pipeline.device_name());
                Some(Arc::new(pipeline))
            }
            Err(err) => {
                // Sem dispositivo de saída o controle continua funcionando.
                eprintln!("[áudio] pipeline indisponível: {err}");
                None
            }
        };

        // Liga o ciclo de vida das sessões de controle a duas coisas:
        //
        // 1) O beacon de descoberta é **suspenso** enquanto há celular
        //    conectado. O beacon serve para descobrir o PC; com a sessão
        //    aberta ele é só ruído na rede (1 Hz de broadcast o tempo todo).
        // 2) O jitter buffer é **esvaziado** quando o celular conecta: ele
        //    reinicia a contagem de sequência dos frames ao começar a
        //    transmitir, e sem o flush todo frame novo seria descartado
        //    como "perdido" (o áudio ficaria mudo para sempre).
        {
            let discovery = Arc::clone(&discovery);
            let audio = audio.clone();
            control
                .set_session_listener(Arc::new(move |event| match event {
                    SessionEvent::Started(_) => {
                        if let Some(audio) = &audio {
                            audio.flush();
                        }
                        discovery.set_suspended(true);
                    }
                    SessionEvent::Ended(remaining) => {
                        if remaining == 0 {
                            discovery.set_suspended(false);
                        }
                    }
                }))
                .await;
        }

        // Publica as métricas do jitter no canal de controle (1 Hz).
        if let Some(audio) = audio.clone() {
            let control = Arc::clone(&control);
            let latency = Arc::clone(&latency);
            tasks.push(tokio::spawn(async move {
                let mut ticker = tokio::time::interval(STATS_INTERVAL);
                ticker.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Skip);

                loop {
                    ticker.tick().await;
                    let metrics = audio.metrics();
                    control
                        .set_stats(ControlStats {
                            loss_pct: audio.loss_pct(),
                            buffer_ms: metrics.buffer_ms,
                            seq_gaps: metrics.gaps as u32,
                            reconnects: control.reconnects(),
                            latency_ms: latency.median_ms(),
                            latency_p95_ms: latency.p95_ms(),
                        })
                        .await;
                }
            }));
        }

        Ok(Arc::new(Self {
            config,
            discovery,
            control,
            audio,
            tasks,
            controls,
            latency,
        }))
    }

    /// Configuração com que o servidor foi iniciado.
    #[must_use]
    pub fn config(&self) -> &ServerConfig {
        &self.config
    }

    /// Sessões de controle ativas.
    pub async fn sessions(&self) -> Vec<SessionInfo> {
        self.control.sessions().await
    }

    /// Estatísticas agregadas.
    pub async fn stats(&self) -> ServerStats {
        let (jitter, fps, loss_pct, device_name) = match &self.audio {
            Some(audio) => (
                audio.metrics(),
                audio.fps(),
                audio.loss_pct(),
                audio.device_name(),
            ),
            None => (JitterMetrics::default(), 0.0, 0.0, String::new()),
        };

        let sessions = self.control.sessions().await;
        let (codec_allowed, codec_reason) = self.control.codec_status().await;

        ServerStats {
            running: true,
            sessions: sessions.len() as u32,
            jitter,
            fps,
            loss_pct,
            device_name,
            muted: self.controls.muted(),
            volume: self.controls.volume(),
            reconnects: self.control.reconnects(),
            latency_ms: self.latency.median_ms(),
            latency_p95_ms: self.latency.p95_ms(),
            codec_allowed: codec_allowed.into_iter().map(str::to_owned).collect(),
            codec_configured: self.control.configured_codec().await,
            codec_reason,
            codec_sessions: sessions.iter().map(|s| s.codec.clone()).collect(),
        }
    }

    /// Muda o codec permitido e re-negocia as sessões vivas.
    pub async fn set_codec(&self, codec: &str) -> Result<(), DynError> {
        self.control
            .set_codec(codec)
            .await
            .map_err(|err| err.into())
    }

    /// Liga ou desliga o mute da reprodução no PC.
    pub fn set_mute(&self, muted: bool) {
        self.controls.set_mute(muted);
    }

    /// Define o volume da reprodução no PC (fixed-point, limitado a
    /// [`crate::audio::VOLUME_MAX`]).
    pub fn set_volume(&self, volume: u32) {
        self.controls.set_volume(volume);
    }

    /// Troca o dispositivo de saída em quente (sem reiniciar o servidor).
    ///
    /// Retorna o nome efetivamente aberto, ou `Err` com a causa (o dispositivo
    /// anterior continua ativo nesse caso).
    pub fn set_output_device(&self, device_substring: Option<&str>) -> Result<String, DynError> {
        let audio = self
            .audio
            .as_ref()
            .ok_or("pipeline de áudio indisponível (sem dispositivo de saída)")?;
        audio.set_output_device(device_substring)
    }

    /// Atualiza as métricas divulgadas ao celular.
    pub async fn set_control_stats(&self, stats: ControlStats) {
        self.control.set_stats(stats).await;
    }

    /// Estado do beacon de descoberta.
    #[must_use]
    pub fn discovery(&self) -> &Discovery {
        &self.discovery
    }

    /// Pipeline de áudio, se estiver disponível.
    #[must_use]
    pub fn audio(&self) -> Option<&Arc<AudioPipeline>> {
        self.audio.as_ref()
    }

    /// Nível atual do áudio que entra no PC (pico/RMS/peak hold).
    #[must_use]
    pub fn level(&self) -> LevelSnapshot {
        self.audio
            .as_ref()
            .map_or_else(LevelSnapshot::silent, |audio| audio.level_snapshot())
    }

    /// Expulsa a sessão de um IP (ver [`ControlServer::kick`]).
    pub async fn kick(&self, ip: &str) -> bool {
        self.control.kick(ip).await
    }

    /// Encerra todos os subsistemas.
    ///
    /// Torna-se `async` para aguardar o shutdown determinístico do pipeline de
    /// áudio (liberação do socket UDP) antes de retornar — ver `AudioPipeline::stop`.
    pub async fn stop(&self) {
        for task in &self.tasks {
            task.abort();
        }
        self.discovery.stop();
        if let Some(audio) = &self.audio {
            audio.stop().await;
        }
    }
}
