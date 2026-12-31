//! Medidor de nível do áudio que entra no PC (VU/PPM).
//!
//! O console de mesa mostra um medidor horizontal com peak hold. O número tem
//! que vir das amostras de verdade: um medidor desenhado no frontend sem áudio
//! seria decoração — e pior, seria mentira.
//!
//! O medidor é alimentado no **ingest** (depois do ganho remoto), então o que
//! aparece na tela é o que sai no cabo virtual, não o que o celular mandou.

use std::sync::atomic::{AtomicBool, AtomicI32, AtomicU64, Ordering};

/// Piso da escala em dBFS (silêncio).
pub const FLOOR_DB: f64 = -60.0;

/// Amplitude de full scale do PCM s16.
const FULL_SCALE: f64 = 32768.0;

/// Estado publicado pelo medidor.
#[derive(Debug, Clone, Copy, PartialEq, serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub struct LevelSnapshot {
    /// Pico instantâneo em dBFS (piso em -60).
    pub peak_dbfs: f64,
    /// RMS da janela em dBFS (piso em -60).
    pub rms_dbfs: f64,
    /// Pico retido (peak hold) em dBFS (piso em -60).
    pub hold_dbfs: f64,
    /// `true` se algum frame tocou 0 dBFS desde a última leitura.
    pub clipped: bool,
}

impl Default for LevelSnapshot {
    fn default() -> Self {
        Self::silent()
    }
}

impl LevelSnapshot {
    /// Snapshot de silêncio (sem pipeline de áudio, ou nada tocando).
    #[must_use]
    pub fn silent() -> Self {
        Self {
            peak_dbfs: FLOOR_DB,
            rms_dbfs: FLOOR_DB,
            hold_dbfs: FLOOR_DB,
            clipped: false,
        }
    }
}

/// Converte uma amplitude linear (0..1) em dBFS, com piso em [`FLOOR_DB`].
#[must_use]
pub fn to_dbfs(amplitude: f64) -> f64 {
    if amplitude <= 0.0 {
        return FLOOR_DB;
    }
    (20.0 * amplitude.log10()).max(FLOOR_DB)
}

/// Medidor de nível alimentado pelo ingest de áudio.
///
/// Acumula pico e energia por frame; a leitura (`take`) consome a janela e
/// aplica o decaimento do peak hold. Os campos são átomos porque o ingest
/// (thread do Tokio) escreve e o emissor de UI (outra task) lê.
#[derive(Debug, Default)]
pub struct LevelMeter {
    /// Pico absoluto (amplitude i16) desde a última leitura.
    peak: AtomicI32,
    /// Soma dos quadrados desde a última leitura.
    sum_squares: AtomicU64,
    /// Amostras contadas desde a última leitura.
    count: AtomicU64,
    /// Pico retido: decai a cada leitura.
    hold: AtomicI32,
    /// `true` se algum frame tocou full scale desde a última leitura.
    clipped: AtomicBool,
}

impl LevelMeter {
    /// Cria um medidor zerado.
    #[must_use]
    pub fn new() -> Self {
        Self::default()
    }

    /// Registra as amostras de um frame (10 ms).
    ///
    /// Chamado no ingest, depois do ganho remoto: o medidor mostra o que
    /// realmente sai no cabo virtual.
    pub fn observe(&self, samples: &[i16]) {
        let mut peak: i32 = 0;
        let mut sum: u64 = 0;

        for sample in samples {
            let magnitude = i32::from(*sample).unsigned_abs();
            if magnitude > peak as u32 {
                peak = magnitude as i32;
            }
            sum += u64::from(magnitude) * u64::from(magnitude);
        }

        if peak == 0 {
            return;
        }

        self.peak.fetch_max(peak, Ordering::Relaxed);
        self.sum_squares.fetch_add(sum, Ordering::Relaxed);
        self.count
            .fetch_add(samples.len() as u64, Ordering::Relaxed);
        if peak >= 32767 {
            self.clipped.store(true, Ordering::Relaxed);
        }
    }

    /// Lê o estado **sem** consumir a janela (para polling sob demanda).
    #[must_use]
    pub fn peek(&self) -> LevelSnapshot {
        let peak = self.peak.load(Ordering::Relaxed);
        let hold = peak.max(self.hold.load(Ordering::Relaxed));
        Self::snapshot(
            peak,
            self.sum_squares.load(Ordering::Relaxed),
            self.count.load(Ordering::Relaxed),
            hold,
            self.clipped.load(Ordering::Relaxed),
        )
    }

    /// Consome a janela e devolve o estado (usado pelo emissor de UI).
    #[must_use]
    pub fn take(&self) -> LevelSnapshot {
        let peak = self.peak.swap(0, Ordering::Relaxed);
        let sum = self.sum_squares.swap(0, Ordering::Relaxed);
        let count = self.count.swap(0, Ordering::Relaxed);
        let clipped = self.clipped.swap(false, Ordering::Relaxed);

        // Peak hold: guarda o maior valor e decai ~20 dB/s a 25 Hz
        // (0.91 em amplitude ≈ -0,82 dB por leitura).
        let hold = peak.max(self.hold.load(Ordering::Relaxed));
        self.hold
            .store((f64::from(hold) * 0.91).round() as i32, Ordering::Relaxed);

        Self::snapshot(peak, sum, count, hold, clipped)
    }

    /// Monta o snapshot a partir das accumulações.
    fn snapshot(peak: i32, sum: u64, count: u64, hold: i32, clipped: bool) -> LevelSnapshot {
        let rms = if count == 0 {
            FLOOR_DB
        } else {
            to_dbfs((sum as f64 / count as f64).sqrt() / FULL_SCALE)
        };

        LevelSnapshot {
            peak_dbfs: to_dbfs(f64::from(peak) / FULL_SCALE),
            rms_dbfs: rms,
            hold_dbfs: to_dbfs(f64::from(hold) / FULL_SCALE),
            clipped,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn silencio_reporta_piso() {
        let meter = LevelMeter::new();
        meter.observe(&[0_i16; 480]);
        let snapshot = meter.take();

        assert_eq!(snapshot.peak_dbfs, FLOOR_DB);
        assert_eq!(snapshot.rms_dbfs, FLOOR_DB);
        assert!(!snapshot.clipped);
    }

    #[test]
    fn meia_escala_aproxima_menos_seis_db() {
        let meter = LevelMeter::new();
        meter.observe(&[16384_i16; 480]);
        let snapshot = meter.take();

        assert!(
            (snapshot.peak_dbfs + 6.02).abs() < 0.1,
            "pico fora do esperado: {}",
            snapshot.peak_dbfs
        );
        assert!(
            (snapshot.rms_dbfs + 6.02).abs() < 0.1,
            "rms fora do esperado: {}",
            snapshot.rms_dbfs
        );
    }

    #[test]
    fn full_scale_marca_clip() {
        let meter = LevelMeter::new();
        meter.observe(&[i16::MIN; 480]);
        let snapshot = meter.take();

        assert!(snapshot.clipped);
        assert!(snapshot.peak_dbfs >= -0.01);
    }

    #[test]
    fn take_consome_a_janela() {
        let meter = LevelMeter::new();
        meter.observe(&[16384_i16; 480]);
        assert!(meter.take().peak_dbfs > FLOOR_DB);

        let depois = meter.take();
        assert_eq!(depois.peak_dbfs, FLOOR_DB);
    }

    #[test]
    fn peak_hold_decai_devagar() {
        let meter = LevelMeter::new();
        meter.observe(&[i16::MIN; 480]);
        let primeiro = meter.take();

        // Sem sinal novo, o hold continua alto (decai ~0,8 dB por leitura).
        let segundo = meter.take();
        assert!(segundo.hold_dbfs < primeiro.hold_dbfs);
        assert!(segundo.hold_dbfs > primeiro.hold_dbfs - 2.0);
    }

    #[test]
    fn peek_nao_consome() {
        let meter = LevelMeter::new();
        meter.observe(&[16384_i16; 480]);

        assert!(meter.peek().peak_dbfs > FLOOR_DB);
        assert!(meter.peek().peak_dbfs > FLOOR_DB);
        assert!(meter.take().peak_dbfs > FLOOR_DB);
    }
}
