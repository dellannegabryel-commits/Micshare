//! Configuração do servidor, compartilhada entre Rust e a UI (React).

use serde::{Deserialize, Serialize};

/// Configuração serializável, espelhando `ServerConfig` no frontend.
///
/// `codec` é a **preferência do operador** para as sessões novas: o PC só a
/// concede se o libopus embutido passar no autoteste (`audio::codec::self_test`)
/// **e** o celular declarar o codec no `hello.codecs`. Caso contrário a sessão
/// abre em PCM, que é o piso do protocolo — ver `protocol::audio::AudioCodec`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ServerConfig {
    /// Porta UDP de áudio.
    pub audio_port: u16,
    /// Porta WebSocket de controle.
    pub ctrl_port: u16,
    /// Substring do dispositivo de saída (ex.: `CABLE Input`).
    pub device_substring: Option<String>,
    /// Nome anunciado no beacon; `None` = usa o hostname do PC.
    pub name: Option<String>,
    /// Codec preferido nas sessões novas (`pcm16` ou `opus`).
    #[serde(default = "default_codec")]
    pub codec: String,
}

fn default_codec() -> String {
    crate::protocol::ctrl::CODEC_PCM16.to_owned()
}

impl Default for ServerConfig {
    fn default() -> Self {
        Self {
            audio_port: crate::protocol::AUDIO_PORT,
            ctrl_port: crate::protocol::CONTROL_PORT,
            device_substring: None,
            name: None,
            codec: default_codec(),
        }
    }
}
