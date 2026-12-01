//! Codec de áudio no PC: negociação por sessão + autoteste do decoder.
//!
//! O wire format já previa `codec = 1` (Opus), mas um frame Opus sem decoder
//! no pipeline vira o buraco negro que a negociação removeu na v0.5: áudio
//! mudo sem erro nenhum. Aqui o Opus só é concedido depois de o libopus
//! embutido provar, neste binário e nesta execução, que decodifica um pacote
//! de 10 ms mono com energia real.

use std::collections::HashMap;
use std::net::IpAddr;
use std::sync::Arc;
use std::sync::Mutex;
use std::sync::atomic::{AtomicU64, Ordering};

use opus::{Application, Bitrate, Channels, Decoder, Encoder};

use crate::protocol::AudioCodec;
use crate::protocol::ctrl::{CODEC_OPUS, CODEC_PCM16};

use super::{FRAME_SAMPLES, SAMPLE_RATE};

/// Alvo de bitrate do Opus no protocolo (24 kbit/s, `docs/arquitetura.md` §3.4).
pub const OPUS_BITRATE: i32 = 24_000;

/// Complexidade do encoder (5 = compromisso entre CPU e qualidade no VoIP).
pub const OPUS_COMPLEXITY: i32 = 5;

/// Maior pacote Opus que o libopus produz (RFC 6716: 1275 B + folga).
pub const MAX_OPUS_PACKET: usize = 1276;

/// Máximo de frames de uma sessão aceitos com o codec antigo durante a troca.
///
/// O celular troca de codec no frame seguinte a receber `codec`, então um
/// datagrama do codec velho pode estar em voo. Além disso, codec errado é
/// buraco negro confirmado e a sessão cai para PCM.
pub const CODEC_TRANSITION_FRAMES: u32 = 5;

/// Frames errados seguidos que forçam a volta para PCM.
pub const WRONG_CODEC_LIMIT: u32 = 100;

/// Erros de decode seguidos que recriam o decoder.
pub const DECODE_ERROR_LIMIT: u32 = 5;

/// Nome de texto do codec (o do protocolo de controle).
#[must_use]
pub const fn codec_to_str(codec: AudioCodec) -> &'static str {
    match codec {
        AudioCodec::Pcm16 => CODEC_PCM16,
        AudioCodec::Opus => CODEC_OPUS,
    }
}

/// Converte o nome do protocolo em codec; nada reconhecido vira PCM.
#[must_use]
pub fn codec_from_str(name: &str) -> AudioCodec {
    match name {
        CODEC_OPUS => AudioCodec::Opus,
        _ => AudioCodec::Pcm16,
    }
}

/// Pilha de sessões vivas de um IP: `(codec concedido, geração)`.
type Sessoes = HashMap<IpAddr, Vec<(AudioCodec, u64)>>;

/// Codec liberado por IP, com refcount de sessões — espelho de
/// [`super::AllowedSources`], mais um `generation` que muda a cada sessão nova
/// para o ingest reconstruir o decoder sem depender do `flush()`.
#[derive(Debug, Default, Clone)]
pub struct SessionCodecs {
    /// IP → pilha de codecs (uma entrada por sessão de controle viva).
    sessions: Arc<Mutex<Sessoes>>,
    generation: Arc<AtomicU64>,
    /// IPs derrubados para PCM pelo ingest, aguardando o aviso no WS.
    pending: Arc<Mutex<Vec<IpAddr>>>,
}

impl SessionCodecs {
    /// Registra uma sessão com o codec concedido. Retorna a geração dela.
    pub fn allow(&self, ip: IpAddr, codec: AudioCodec) -> u64 {
        let generation = self.generation.fetch_add(1, Ordering::Relaxed) + 1;
        if let Ok(mut sessions) = self.sessions.lock() {
            sessions.entry(ip).or_default().push((codec, generation));
        }
        generation
    }

    /// Lista de codecs que o PC pode oferecer (PCM sempre; Opus comprovado).
    #[must_use]
    pub fn allowed(&self, probe: &CodecProbeState) -> Vec<&'static str> {
        probe.allowed()
    }

    /// Consome os IPs que precisam ouvir `codec: pcm16` (downgrade do ingest).
    pub fn take_pending(&self) -> Vec<IpAddr> {
        self.pending
            .lock()
            .ok()
            .map(|mut pending| std::mem::take(&mut *pending))
            .unwrap_or_default()
    }

    /// Remove a sessão mais recente do IP (emparelhado com [`Self::allow`]).
    pub fn revoke(&self, ip: IpAddr) {
        if let Ok(mut sessions) = self.sessions.lock() {
            if let Some(stack) = sessions.get_mut(&ip) {
                stack.pop();
                if stack.is_empty() {
                    sessions.remove(&ip);
                }
            }
        }
    }

    /// Downgrade de uma sessão viva para PCM (fallback depois de falha).
    ///
    /// Só a entrada mais recente do IP é tocada: é a sessão que está falando
    /// agora, e a pilha é LIFO igual ao `revoke`.
    pub fn downgrade(&self, ip: IpAddr) -> Option<u64> {
        let mut guard = self.sessions.lock().ok()?;
        let generation = {
            let stack = guard.get_mut(&ip)?;
            let (_, generation) = *stack.last()?;
            *stack.last_mut()? = (AudioCodec::Pcm16, generation);
            generation
        };
        drop(guard);
        // O aviso no canal de controle é feito pelo loop de stats (1 Hz): o
        // ingest não tem acesso ao WebSocket, e enfileirar aqui evita um canal
        // novo entre as duas camadas.
        if let Ok(mut pending) = self.pending.lock() {
            pending.push(ip);
        }
        Some(generation)
    }

    /// Codec em vigor para o IP, com a geração correspondente.
    #[must_use]
    pub fn codec_for(&self, ip: IpAddr) -> Option<(AudioCodec, u64)> {
        self.sessions
            .lock()
            .ok()
            .and_then(|sessions| sessions.get(&ip).and_then(|stack| stack.last().copied()))
    }

    /// Quantas sessões ativas ainda têm o codec informado no topo da pilha.
    #[must_use]
    pub fn count_with(&self, codec: AudioCodec) -> usize {
        self.sessions
            .lock()
            .map(|sessions| {
                sessions
                    .values()
                    .filter(|stack| stack.iter().any(|(c, _)| *c == codec))
                    .count()
            })
            .unwrap_or(0)
    }
}

/// Estado do autoteste do codec neste binário.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum CodecProbeState {
    /// Opus comprovado; carrega a versão do libopus usado.
    Proven(String),
    /// Opus indisponível; carrega o motivo legível para a UI e o log.
    Failed(String),
}

impl CodecProbeState {
    /// Codecs que o PC pode oferecer: PCM sempre, Opus só se comprovado.
    #[must_use]
    pub fn allowed(&self) -> Vec<&'static str> {
        let mut codecs = vec![CODEC_PCM16];
        if matches!(self, Self::Proven(_)) {
            codecs.push(CODEC_OPUS);
        }
        codecs
    }

    /// `true` se o codec pode ser concedido a uma sessão.
    #[must_use]
    pub fn allows(&self, codec: &str) -> bool {
        self.allowed().contains(&codec)
    }

    /// Motivo legível (versão quando provado, erro quando não).
    #[must_use]
    pub fn reason(&self) -> &str {
        match self {
            Self::Proven(version) => version,
            Self::Failed(reason) => reason,
        }
    }
}

/// Executa o autoteste do Opus: codifica, decodifica e exige áudio de verdade.
///
/// Roda uma vez por `Server::start`, fora da thread do pipeline. Linkar o
/// libopus não prova nada: o build `bundled` pode achar um libopus do sistema
/// por pkg-config, vir sem SIMD ou ser um stub de 0 bytes. O que vale é o
/// round-trip com energia.
#[must_use]
pub fn self_test() -> CodecProbeState {
    match run_self_test() {
        Ok(version) => CodecProbeState::Proven(version),
        Err(reason) => {
            eprintln!("[codec] opus indisponível: {reason}");
            CodecProbeState::Failed(reason)
        }
    }
}

fn run_self_test() -> Result<String, String> {
    let mut encoder = Encoder::new(SAMPLE_RATE, Channels::Mono, Application::Voip)
        .map_err(|err| format!("não criou o encoder: {err}"))?;
    encoder
        .set_bitrate(Bitrate::Bits(OPUS_BITRATE))
        .map_err(|err| format!("bitrate rejeitado: {err}"))?;
    encoder
        .set_complexity(OPUS_COMPLEXITY)
        .map_err(|err| format!("complexidade rejeitada: {err}"))?;
    encoder
        .set_force_channels(Some(Channels::Mono))
        .map_err(|err| format!("mono forçado rejeitado: {err}"))?;

    let mut decoder = Decoder::new(SAMPLE_RATE, Channels::Mono)
        .map_err(|err| format!("não criou o decoder: {err}"))?;

    let mut packet = [0_u8; MAX_OPUS_PACKET];
    let mut decoded = [0_i16; FRAME_SAMPLES + 64];
    let mut energy = 0_u64;

    // 1 kHz, 10 frames de 10 ms: o suficiente para o PLC interno do libopus
    // estabilizar e para a energia média não ser ruído de um frame só.
    for frame in 0..10_u32 {
        let pcm = sine_frame(frame);
        let written = encoder
            .encode(&pcm, &mut packet)
            .map_err(|err| format!("encode falhou no frame {frame}: {err}"))?;
        if written == 0 || written > 1275 {
            return Err(format!("pacote com tamanho impossível: {written} B"));
        }
        let packet = &packet[..written];

        let esperado = decoder
            .get_nb_samples(packet)
            .map_err(|err| format!("pacote inválido: {err}"))?;
        if esperado != FRAME_SAMPLES {
            return Err(format!(
                "o encoder não está emitindo 10 ms: {esperado} amostras"
            ));
        }

        let lidas = decoder
            .decode(packet, &mut decoded, false)
            .map_err(|err| format!("decode falhou no frame {frame}: {err}"))?;
        if lidas != FRAME_SAMPLES {
            return Err(format!(
                "decode devolveu {lidas} amostras, esperadas {FRAME_SAMPLES}"
            ));
        }
        energy += decoded[..lidas]
            .iter()
            .map(|sample| u64::from((i32::from(*sample)).unsigned_abs()))
            .sum::<u64>();
    }

    // Um decoder que devolve silêncio é pior que um decoder ausente: a sessão
    // parece viva e ninguém ouve nada.
    let media = energy / (10 * FRAME_SAMPLES as u64);
    if media < 500 {
        return Err(format!(
            "decode produzindo silêncio (|amostra| médio {media})"
        ));
    }

    let version = opus::version();
    eprintln!("[codec] opus comprovado (libopus {version}, 24 kbit/s, 10 ms)");
    Ok(version.to_owned())
}

/// Um frame de 10 ms de seno 1 kHz, sem tabela nem dependência extra.
fn sine_frame(frame: u32) -> [i16; FRAME_SAMPLES] {
    let mut pcm = [0_i16; FRAME_SAMPLES];
    for (index, sample) in pcm.iter_mut().enumerate() {
        let t = f64::from(frame * FRAME_SAMPLES as u32 + index as u32) / f64::from(SAMPLE_RATE);
        *sample = (4_000.0 * (std::f64::consts::TAU * 1_000.0 * t).sin()) as i16;
    }
    pcm
}

/// Valida um pacote recebido antes de entregar ao jitter buffer.
///
/// Separa a checagem de geometria do `receive_frames` para ser testável sem
/// rede: um pacote que não dura exatamente um frame do protocolo não pode
/// entrar no buffer, que conta `frame_samples` por entrada.
pub fn decode_frame(
    decoder: &mut Decoder,
    packet: &[u8],
    out: &mut [i16; FRAME_SAMPLES],
) -> Result<(), String> {
    let lidas = decoder
        .decode(packet, out, false)
        .map_err(|err| format!("decode: {err}"))?;
    if lidas != FRAME_SAMPLES {
        return Err(format!("duração {lidas} != {FRAME_SAMPLES}"));
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn self_test_prova_o_opus_do_binario() {
        let state = self_test();
        assert!(
            matches!(state, CodecProbeState::Proven(_)),
            "o autoteste deveria passar com o libopus embutido: {:?}",
            state.reason()
        );
        assert!(state.allows(CODEC_OPUS));
        assert!(state.allows(CODEC_PCM16));
        assert!(!state.reason().is_empty());
    }

    #[test]
    fn probe_permite_pcm_mesmo_sem_opus() {
        let falho = CodecProbeState::Failed("sem libopus".into());
        assert_eq!(falho.allowed(), vec![CODEC_PCM16]);
        assert!(!falho.allows(CODEC_OPUS));
        assert!(falho.allows(CODEC_PCM16));
    }

    #[test]
    fn codec_de_texto_sozerra_pcm_ou_opus() {
        assert_eq!(codec_from_str("opus"), AudioCodec::Opus);
        assert_eq!(codec_from_str("pcm16"), AudioCodec::Pcm16);
        // Desconhecido não pode virar Opus: PCM é o piso.
        assert_eq!(codec_from_str("g722"), AudioCodec::Pcm16);
        assert_eq!(codec_to_str(AudioCodec::Opus), CODEC_OPUS);
    }

    #[test]
    fn decode_recusa_pacote_que_nao_e_frame_de_10ms() {
        let mut decoder = Decoder::new(SAMPLE_RATE, Channels::Mono).unwrap();
        let mut out = [0_i16; FRAME_SAMPLES];
        // Pacote arbitrário: não é Opus válido.
        let erro = decode_frame(&mut decoder, &[0xFF, 0xFE, 0x01], &mut out).unwrap_err();
        assert!(erro.contains("decode"), "motivo inesperado: {erro}");
    }

    #[test]
    fn decode_de_um_pacote_real_devolve_quatrocentas_e_oitenta_amostras() {
        let mut encoder = Encoder::new(SAMPLE_RATE, Channels::Mono, Application::Voip).unwrap();
        encoder.set_bitrate(Bitrate::Bits(OPUS_BITRATE)).unwrap();
        let mut packet = [0_u8; MAX_OPUS_PACKET];
        let escrito = encoder.encode(&sine_frame(0), &mut packet).unwrap();

        let mut decoder = Decoder::new(SAMPLE_RATE, Channels::Mono).unwrap();
        let mut out = [0_i16; FRAME_SAMPLES];
        decode_frame(&mut decoder, &packet[..escrito], &mut out)
            .expect("pacote de 10 ms deveria decodificar inteiro");
        assert!(
            out.iter().any(|sample| *sample != 0),
            "decodificou silêncio"
        );
    }

    #[test]
    fn opus_decodifica_o_fixture_vindo_do_jni_android() {
        // Fixture gerado pelo MESMO caminho C que o app usa:
        // `mobile/app/src/main/cpp/opus_jni.c` (opus_encode 48k mono, 24 kbit/s,
        // complexidade 5, VoIP), rodado numa JVM. Formato: 5 × [u16 BE
        // len][pacote]. Prova a interoperabilidade entre as pontas sem aparelho.
        const FIXTURE: &[u8] = include_bytes!(concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/tests/fixtures/opus-jni-10ms.bin"
        ));
        let mut decoder = Decoder::new(SAMPLE_RATE, Channels::Mono).unwrap();
        let mut out = [0_i16; FRAME_SAMPLES];

        let mut rest = FIXTURE;
        let mut pacotes = 0;
        while rest.len() >= 2 {
            let len = u16::from_be_bytes([rest[0], rest[1]]) as usize;
            assert!(rest.len() >= 2 + len, "fixture truncado");
            let packet = &rest[2..2 + len];
            decode_frame(&mut decoder, packet, &mut out)
                .unwrap_or_else(|err| panic!("pacote {pacotes} inválido: {err}"));
            assert!(
                out.iter().any(|sample| *sample != 0),
                "pacote {pacotes} decodificou silêncio"
            );
            rest = &rest[2 + len..];
            pacotes += 1;
        }
        assert_eq!(pacotes, 5, "o fixture tem cinco pacotes de 10 ms");
    }

    #[test]
    fn sessoes_empilham_e_sao_revogadas_por_ip() {
        let ip = IpAddr::V4(std::net::Ipv4Addr::LOCALHOST);
        let codecs = SessionCodecs::default();
        let primeira = codecs.allow(ip, AudioCodec::Pcm16);
        let segunda = codecs.allow(ip, AudioCodec::Opus);
        assert!(
            segunda > primeira,
            "cada sessão precisa de uma geração nova"
        );

        assert_eq!(codecs.codec_for(ip), Some((AudioCodec::Opus, segunda)));
        codecs.revoke(ip);
        assert_eq!(codecs.codec_for(ip), Some((AudioCodec::Pcm16, primeira)));
        codecs.revoke(ip);
        assert_eq!(codecs.codec_for(ip), None);
    }

    #[test]
    fn downgrade_troca_o_codec_da_sessao_viva() {
        let ip = IpAddr::V4(std::net::Ipv4Addr::LOCALHOST);
        let codecs = SessionCodecs::default();
        codecs.allow(ip, AudioCodec::Opus);
        let geracao = codecs.downgrade(ip).expect("sessão viva");
        assert_eq!(
            codecs.codec_for(ip),
            Some((AudioCodec::Pcm16, geracao)),
            "o downgrade precisa manter a geração para o decoder ser recriado"
        );
        assert_eq!(codecs.count_with(AudioCodec::Opus), 0);
    }

    #[test]
    fn ip_sem_sessao_nao_tem_codec() {
        let codecs = SessionCodecs::default();
        let ip = IpAddr::V4(std::net::Ipv4Addr::new(192, 168, 1, 50));
        assert_eq!(codecs.codec_for(ip), None);
        codecs.revoke(ip); // sem sessão: não pode explodir
        assert_eq!(codecs.codec_for(ip), None);
    }
}
