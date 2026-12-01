//! Diagnóstico: sobe o servidor PC (descoberta + controle + áudio) sem a UI.
//!
//! Uso: `cargo run --example serve` ou `cargo run --example serve -- --codec opus`
//! (o flag existe para auditar o gate de codec num aparelho sem abrir o Tauri).

use std::sync::Arc;
use std::time::Duration;

use micshare_pc_ui_lib::config::ServerConfig;
use micshare_pc_ui_lib::protocol::ctrl::{CODEC_OPUS, CODEC_PCM16};
use micshare_pc_ui_lib::server::Server;

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    let mut config = ServerConfig::default();
    let mut args = std::env::args().skip(1);
    while let Some(flag) = args.next() {
        if flag == "--codec" {
            config.codec = args.next().unwrap_or_else(|| CODEC_PCM16.to_owned());
        }
    }
    if config.codec != CODEC_PCM16 && config.codec != CODEC_OPUS {
        eprintln!("codec desconhecido: {} (use pcm16 ou opus)", config.codec);
        std::process::exit(2);
    }

    let server = Arc::new(Server::start(config).await?);

    println!(
        "servidor PC no ar (beacon 41234, áudio 41235, controle 41236, codec={})",
        server.stats().await.codec_configured
    );

    loop {
        tokio::time::sleep(Duration::from_secs(2)).await;

        let stats = server.stats().await;
        let sessions = server.sessions().await;

        println!(
            "sessões={} fps={:.1} perda={:.2}% buffer={}ms gaps={} | codec[{}] config={} ({}) \
             | malformado={} codecErrado={} decode={}",
            sessions.len(),
            stats.fps,
            stats.loss_pct,
            stats.jitter.buffer_ms,
            stats.jitter.gaps,
            sessions
                .iter()
                .map(|s| s.codec.as_str())
                .collect::<Vec<_>>()
                .join(","),
            stats.codec_configured,
            stats.codec_reason,
            stats.jitter.malformed,
            stats.jitter.wrong_codec,
            stats.jitter.decode_errors,
        );
    }
}
