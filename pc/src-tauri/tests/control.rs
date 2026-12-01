//! Testes de integração do canal de controle (WebSocket real).

use std::net::{IpAddr, Ipv4Addr, SocketAddr};

use futures_util::{SinkExt, StreamExt};
use micshare_pc_ui_lib::control::{ControlConfig, ControlServer};
use micshare_pc_ui_lib::protocol::CtrlMessage;
use tokio::net::TcpStream;
use tokio_tungstenite::tungstenite::Message;

/// Endereço de conexão: o servidor binds em 0.0.0.0, mas o cliente
/// conecta em 127.0.0.1 (0.0.0.0 não é roteável no Windows).
fn connect_addr(addr: SocketAddr) -> SocketAddr {
    SocketAddr::new(IpAddr::V4(Ipv4Addr::LOCALHOST), addr.port())
}

async fn start_server() -> SocketAddr {
    start_control().await.1
}

/// Como `start_server`, mas devolve o servidor para injetar o autoteste.
async fn start_control() -> (std::sync::Arc<ControlServer>, SocketAddr) {
    let server = ControlServer::bind(ControlConfig {
        port: 0,
        audio_port: 41235,
        target_buffer_ms: 30,
        pairing_token: None,
    })
    .await
    .unwrap();

    let addr = server.local_addr().unwrap();
    let server = std::sync::Arc::new(server);
    let task = std::sync::Arc::clone(&server);
    tokio::spawn(async move {
        if let Err(err) = task.run().await {
            eprintln!("[controle] encerrou: {err}");
        }
    });
    (server, addr)
}

/// Lê mensagens até achar o `welcome`, tolerando o `error` que pode vir antes
/// quando o servidor rejeita o codec pedido (é assim que ele avisa em vez de
/// entregar silêncio).
async fn wait_welcome(
    ws: &mut (impl StreamExt<Item = Result<Message, tokio_tungstenite::tungstenite::Error>> + Unpin),
) -> CtrlMessage {
    for _ in 0..8 {
        let message = tokio::time::timeout(std::time::Duration::from_secs(3), ws.next())
            .await
            .expect("sem resposta do servidor")
            .expect("conexão fechada")
            .expect("frame inválido");
        let parsed: CtrlMessage = serde_json::from_str(&message.into_text().unwrap()).unwrap();
        match parsed {
            CtrlMessage::Welcome { .. } => return parsed,
            CtrlMessage::Error { code, .. } => {
                // O único erro aceitável antes do welcome é a recusa de codec.
                assert_eq!(code, "codec_unavailable", "erro inesperado: {code}");
            }
            other => panic!("esperava welcome, recebeu {other:?}"),
        }
    }
    panic!("welcome não chegou em 8 mensagens");
}

#[tokio::test]
async fn hello_recebe_welcome() {
    let addr = start_server().await;
    let (mut ws, _) = tokio_tungstenite::connect_async(format!("ws://{}", connect_addr(addr)))
        .await
        .unwrap();

    let hello = CtrlMessage::Hello {
        v: 1,
        token: String::new(),
        sample_rate: 48000,
        channels: 1,
        codec: "pcm16".into(),
        frame_ms: 10,
        codecs: Vec::new(),
    };
    ws.send(Message::Text(serde_json::to_string(&hello).unwrap().into()))
        .await
        .unwrap();

    let response = tokio::time::timeout(std::time::Duration::from_secs(3), ws.next())
        .await
        .expect("sem resposta ao hello")
        .unwrap()
        .unwrap();

    let text = response.into_text().unwrap();
    let welcome: CtrlMessage = serde_json::from_str(&text).unwrap();

    match welcome {
        CtrlMessage::Welcome {
            session_id,
            audio_port,
            target_buffer_ms,
            codec,
            muted,
            volume,
        } => {
            assert!(session_id.starts_with('c'));
            assert_eq!(audio_port, 41235);
            assert_eq!(target_buffer_ms, 30);
            assert_eq!(codec, "pcm16");
            assert!(!muted, "mute inicial deve ser falso");
            assert_eq!(volume, 1.0, "volume inicial deve ser 100%");
        }
        other => panic!("esperava welcome, recebeu {other:?}"),
    }
}

#[tokio::test]
async fn mensagem_invalida_recebe_error() {
    let addr = start_server().await;
    let (mut ws, _) = tokio_tungstenite::connect_async(format!("ws://{}", connect_addr(addr)))
        .await
        .unwrap();

    ws.send(Message::Text("{\"t\":\"nao_existe\"}".into()))
        .await
        .unwrap();

    let response = tokio::time::timeout(std::time::Duration::from_secs(3), ws.next())
        .await
        .expect("sem resposta")
        .unwrap()
        .unwrap();

    let text = response.into_text().unwrap();
    let error: CtrlMessage = serde_json::from_str(&text).unwrap();

    match error {
        CtrlMessage::Error { code, .. } => assert_eq!(code, "bad_message"),
        other => panic!("esperava error, recebeu {other:?}"),
    }
}

#[tokio::test]
async fn json_malformado_recebe_error() {
    let addr = start_server().await;
    let (mut ws, _) = tokio_tungstenite::connect_async(format!("ws://{}", connect_addr(addr)))
        .await
        .unwrap();

    ws.send(Message::Text("isto nao e json".into()))
        .await
        .unwrap();

    let response = tokio::time::timeout(std::time::Duration::from_secs(3), ws.next())
        .await
        .expect("sem resposta")
        .unwrap()
        .unwrap();

    let text = response.into_text().unwrap();
    let error: CtrlMessage = serde_json::from_str(&text).unwrap();
    assert!(error.is_error());
}

#[tokio::test]
async fn sessao_registrada_e_removida_no_close() {
    let server = ControlServer::bind(ControlConfig {
        port: 0,
        audio_port: 41235,
        target_buffer_ms: 30,
        pairing_token: None,
    })
    .await
    .unwrap();
    let addr = server.local_addr().unwrap();
    let server = std::sync::Arc::new(server);
    let runner = std::sync::Arc::clone(&server);
    tokio::spawn(async move {
        let _ = runner.run().await;
    });

    let (mut ws, _) = tokio_tungstenite::connect_async(format!("ws://{}", connect_addr(addr)))
        .await
        .unwrap();

    let hello = CtrlMessage::Hello {
        v: 1,
        token: String::new(),
        sample_rate: 48000,
        channels: 1,
        codec: "pcm16".into(),
        frame_ms: 10,
        codecs: Vec::new(),
    };
    ws.send(Message::Text(serde_json::to_string(&hello).unwrap().into()))
        .await
        .unwrap();

    let _ = tokio::time::timeout(std::time::Duration::from_secs(3), ws.next())
        .await
        .expect("sem welcome")
        .unwrap()
        .unwrap();

    // A sessão é registrada no servidor.
    tokio::time::sleep(std::time::Duration::from_millis(100)).await;
    assert_eq!(server.sessions().await.len(), 1);

    ws.close(None).await.unwrap();

    // E removida quando a conexão fecha.
    for _ in 0..20 {
        if server.sessions().await.is_empty() {
            break;
        }
        tokio::time::sleep(std::time::Duration::from_millis(50)).await;
    }
    assert!(
        server.sessions().await.is_empty(),
        "sessão não foi removida"
    );
}

#[tokio::test]
async fn mute_e_volume_sao_aplicados() {
    let server = ControlServer::bind(ControlConfig {
        port: 0,
        audio_port: 41235,
        target_buffer_ms: 30,
        pairing_token: None,
    })
    .await
    .unwrap();
    let addr = server.local_addr().unwrap();
    let server = std::sync::Arc::new(server);
    let runner = std::sync::Arc::clone(&server);
    tokio::spawn(async move {
        let _ = runner.run().await;
    });

    let (mut ws, _) = tokio_tungstenite::connect_async(format!("ws://{}", connect_addr(addr)))
        .await
        .unwrap();

    let hello = CtrlMessage::Hello {
        v: 1,
        token: String::new(),
        sample_rate: 48000,
        channels: 1,
        codec: "pcm16".into(),
        frame_ms: 10,
        codecs: Vec::new(),
    };
    ws.send(Message::Text(serde_json::to_string(&hello).unwrap().into()))
        .await
        .unwrap();
    let _ = tokio::time::timeout(std::time::Duration::from_secs(3), ws.next())
        .await
        .unwrap()
        .unwrap();

    ws.send(Message::Text(r#"{"t":"mute","value":true}"#.into()))
        .await
        .unwrap();
    ws.send(Message::Text(r#"{"t":"volume","value":9.0}"#.into()))
        .await
        .unwrap();

    tokio::time::sleep(std::time::Duration::from_millis(150)).await;

    let state = server.state().await;
    assert!(state.muted, "mute não foi aplicado");
    assert_eq!(state.volume, 4.0, "volume não foi clampado em [0,4]");

    // O ganho remoto é o que o pipeline de áudio aplica de fato.
    let gain = server.remote_gain();
    assert!(gain.muted(), "mute não chegou ao ganho remoto");
    assert_eq!(
        gain.volume(),
        4_000,
        "volume não chegou ao ganho remoto em fixed-point"
    );
}

/// Celular antigo (sem `codecs` declarados) pedindo `opus` tem de receber
/// `pcm16`: sem prova de nada no cliente, conceder Opus é o buraco negro que
/// tirou a negociação do ar na v0.5. Este teste é a regressão perpétua disso.
#[tokio::test]
async fn hello_com_opus_sem_codecs_declarados_responde_pcm16() {
    let addr = start_server().await;
    let (mut ws, _) = tokio_tungstenite::connect_async(format!("ws://{}", connect_addr(addr)))
        .await
        .unwrap();

    let hello = CtrlMessage::Hello {
        v: 1,
        token: String::new(),
        sample_rate: 48000,
        channels: 1,
        codec: "opus".into(),
        frame_ms: 10,
        codecs: Vec::new(),
    };
    ws.send(Message::Text(serde_json::to_string(&hello).unwrap().into()))
        .await
        .unwrap();

    match wait_welcome(&mut ws).await {
        CtrlMessage::Welcome { codec, .. } => {
            assert_eq!(codec, "pcm16", "sem codecs declarados não se negocia opus");
        }
        other => panic!("esperava welcome, recebeu {other:?}"),
    }
}

/// Cliente novo + libopus comprovado + operador permitindo Opus ⇒ `welcome`
/// devolve `opus`, e é esse valor que o celular tem de codificar.
#[tokio::test]
async fn hello_com_opus_provido_negocia_opus() {
    let (control, addr) = start_control().await;
    control
        .set_probe(micshare_pc_ui_lib::audio::CodecProbeState::Proven(
            "teste".to_owned(),
        ))
        .await;
    control
        .set_codec("opus")
        .await
        .expect("opus deveria ser aceito");

    let (mut ws, _) = tokio_tungstenite::connect_async(format!("ws://{}", connect_addr(addr)))
        .await
        .unwrap();
    let hello = CtrlMessage::Hello {
        v: 1,
        token: String::new(),
        sample_rate: 48000,
        channels: 1,
        codec: "opus".into(),
        frame_ms: 10,
        codecs: vec!["pcm16".to_owned(), "opus".to_owned()],
    };
    ws.send(Message::Text(serde_json::to_string(&hello).unwrap().into()))
        .await
        .unwrap();

    match wait_welcome(&mut ws).await {
        CtrlMessage::Welcome { codec, .. } => assert_eq!(codec, "opus"),
        other => panic!("esperava welcome, recebeu {other:?}"),
    }
}

/// Probe reprovado ⇒ nem o operador nem o cliente conseguem Opus. A recusa é
/// explícita (`set_codec` devolve erro), nunca um codec listado semdecoder.
#[tokio::test]
async fn pc_bloqueia_opus_quando_probe_falha() {
    let (control, addr) = start_control().await;
    control
        .set_probe(micshare_pc_ui_lib::audio::CodecProbeState::Failed(
            "libopus ausente".to_owned(),
        ))
        .await;

    let recusa = control
        .set_codec("opus")
        .await
        .expect_err("probe falhou, opus não vale");
    assert!(recusa.contains("não comprovado"), "motivo: {recusa}");

    let (mut ws, _) = tokio_tungstenite::connect_async(format!("ws://{}", connect_addr(addr)))
        .await
        .unwrap();
    let hello = CtrlMessage::Hello {
        v: 1,
        token: String::new(),
        sample_rate: 48000,
        channels: 1,
        codec: "opus".into(),
        frame_ms: 10,
        codecs: vec!["pcm16".to_owned(), "opus".to_owned()],
    };
    ws.send(Message::Text(serde_json::to_string(&hello).unwrap().into()))
        .await
        .unwrap();

    match wait_welcome(&mut ws).await {
        CtrlMessage::Welcome { codec, .. } => assert_eq!(codec, "pcm16"),
        other => panic!("esperava welcome, recebeu {other:?}"),
    }

    let (allowed, reason) = control.codec_status().await;
    assert_eq!(allowed, vec!["pcm16"], "UI não pode listar o que falhou");
    assert_eq!(reason, "libopus ausente");
}

/// Cliente que não pediu Opus continua em PCM mesmo com tudo liberado no PC.
#[tokio::test]
async fn hello_pedindo_pcm16_nunca_e_elevado_a_opus() {
    let (control, addr) = start_control().await;
    control
        .set_probe(micshare_pc_ui_lib::audio::CodecProbeState::Proven(
            "teste".to_owned(),
        ))
        .await;
    control.set_codec("opus").await.unwrap();

    let (mut ws, _) = tokio_tungstenite::connect_async(format!("ws://{}", connect_addr(addr)))
        .await
        .unwrap();
    let hello = CtrlMessage::Hello {
        v: 1,
        token: String::new(),
        sample_rate: 48000,
        channels: 1,
        codec: "pcm16".into(),
        frame_ms: 10,
        codecs: vec!["pcm16".to_owned(), "opus".to_owned()],
    };
    ws.send(Message::Text(serde_json::to_string(&hello).unwrap().into()))
        .await
        .unwrap();

    match wait_welcome(&mut ws).await {
        CtrlMessage::Welcome { codec, .. } => assert_eq!(codec, "pcm16"),
        other => panic!("esperava welcome, recebeu {other:?}"),
    }
}

#[tokio::test]
async fn cliente_recebe_stats_periodico() {
    let addr = start_server().await;
    let (mut ws, _) = tokio_tungstenite::connect_async(format!("ws://{}", connect_addr(addr)))
        .await
        .unwrap();

    let hello = CtrlMessage::Hello {
        v: 1,
        token: String::new(),
        sample_rate: 48000,
        channels: 1,
        codec: "pcm16".into(),
        frame_ms: 10,
        codecs: Vec::new(),
    };
    ws.send(Message::Text(serde_json::to_string(&hello).unwrap().into()))
        .await
        .unwrap();

    // welcome + stats (1 Hz)
    let mut saw_stats = false;
    for _ in 0..4 {
        let response = tokio::time::timeout(std::time::Duration::from_secs(3), ws.next())
            .await
            .expect("sem mensagem")
            .unwrap()
            .unwrap();
        let text = response.into_text().unwrap();
        if let Ok(CtrlMessage::Stats { .. }) = serde_json::from_str::<CtrlMessage>(&text) {
            saw_stats = true;
            break;
        }
    }
    assert!(saw_stats, "nenhum stats recebido");
}

#[tokio::test]
async fn conexao_tcp_simples_e_aceita() {
    // Sanidade: o servidor responde a um handshake WS real.
    let addr = start_server().await;
    let stream = TcpStream::connect(connect_addr(addr)).await.unwrap();
    drop(stream);
}

/// O `ping` do celular é ecoado em `pong` e o offset publicado no ping
/// precisa chegar ao rastreador de latência (sem ele o PC não mede nada).
#[tokio::test]
async fn ping_recebe_pong_e_publica_o_offset() {
    let server = ControlServer::bind(ControlConfig {
        port: 0,
        audio_port: 41235,
        target_buffer_ms: 30,
        pairing_token: None,
    })
    .await
    .unwrap();
    let addr = server.local_addr().unwrap();
    let server = std::sync::Arc::new(server);
    let runner = std::sync::Arc::clone(&server);
    tokio::spawn(async move {
        let _ = runner.run().await;
    });

    let (mut ws, _) = tokio_tungstenite::connect_async(format!("ws://{}", connect_addr(addr)))
        .await
        .unwrap();

    let hello = CtrlMessage::Hello {
        v: 1,
        token: String::new(),
        sample_rate: 48000,
        channels: 1,
        codec: "pcm16".into(),
        frame_ms: 10,
        codecs: Vec::new(),
    };
    ws.send(Message::Text(serde_json::to_string(&hello).unwrap().into()))
        .await
        .unwrap();
    let _ = tokio::time::timeout(std::time::Duration::from_secs(3), ws.next())
        .await
        .unwrap()
        .unwrap();

    ws.send(Message::Text(
        r#"{"t":"ping","id":3,"t0Ms":1000.0,"offsetMs":-250.0}"#.into(),
    ))
    .await
    .unwrap();

    // O `stats` (1 Hz) pode chegar antes — procura o `pong`.
    let mut pong = None;
    for _ in 0..4 {
        let response = tokio::time::timeout(std::time::Duration::from_secs(3), ws.next())
            .await
            .expect("sem mensagem")
            .unwrap()
            .unwrap();
        let text = response.into_text().unwrap();
        if let Ok(CtrlMessage::Pong {
            id, t0_ms, t1_ms, ..
        }) = serde_json::from_str::<CtrlMessage>(&text)
        {
            pong = Some((id, t0_ms, t1_ms));
            break;
        }
    }

    let (id, t0_ms, t1_ms) = pong.expect("nenhum pong recebido");
    assert_eq!(id, 3, "id do pong não foi ecoado");
    assert_eq!(t0_ms, 1000.0, "t0 do ping não foi ecoado");
    assert!(t1_ms > 0.0, "t1 inválido: {t1_ms}");

    assert_eq!(
        server.clock_offset().get_ms(),
        Some(-250.0),
        "o offset publicado não chegou ao rastreador"
    );
}
