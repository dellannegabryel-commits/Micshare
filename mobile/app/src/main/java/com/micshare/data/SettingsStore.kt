package com.micshare.data

import android.content.Context
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.booleanPreferencesKey
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.intPreferencesKey
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import com.micshare.audio.AudioSourcePlanner
import com.micshare.audio.MicDevices
import com.micshare.protocol.Protocol
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map

/** DataStore de preferências do app. */
private val Context.dataStore: DataStore<Preferences> by preferencesDataStore(name = "micshare_settings")

/**
 * Preferências persistidas do app.
 *
 * Só a entrada de áudio é persistida. O ganho e o mute **não**: quem manda é
 * o PC (é o mixer), e o `welcome` devolve os valores em vigor — o celular
 * ressincroniza o slider depois de reconectar.
 *
 * @property audioSource fonte de áudio (`MediaRecorder.AudioSource.*`).
 * @property micDeviceId microfone escolhido (`NO_DEVICE` = padrão do sistema).
 * @property agcEnabled ganho automático ligado pelo usuário.
 * @property codec codec preferido (`pcm16`/`opus`); só vira pedido se o probe
 *             tiver comprovado Opus neste aparelho/build.
 */
data class AppSettings(
    val audioSource: Int = AudioSourcePlanner.SOURCE_MIC,
    val micDeviceId: Int = MicDevices.NO_DEVICE,
    val agcEnabled: Boolean = false,
    val codec: String = Protocol.CODEC_PCM16,
)

/**
 * Persistência das preferências do app via `DataStore`.
 */
class SettingsStore(private val context: Context) {

    /** Preferências atuais, observáveis. */
    val settings: Flow<AppSettings> = context.dataStore.data.map { preferences ->
        AppSettings(
            audioSource = preferences[KEY_AUDIO_SOURCE] ?: AudioSourcePlanner.SOURCE_MIC,
            micDeviceId = preferences[KEY_MIC_DEVICE_ID] ?: MicDevices.NO_DEVICE,
            agcEnabled = preferences[KEY_AGC_ENABLED] ?: false,
            codec = preferences[KEY_CODEC] ?: Protocol.CODEC_PCM16,
        )
    }

    /** Guarda a fonte de áudio, o microfone, o AGC e o codec escolhidos. */
    suspend fun setAudioInput(source: Int, deviceId: Int, agc: Boolean, codec: String) {
        context.dataStore.edit { preferences ->
            preferences[KEY_AUDIO_SOURCE] = source
            preferences[KEY_MIC_DEVICE_ID] = deviceId
            preferences[KEY_AGC_ENABLED] = agc
            preferences[KEY_CODEC] = codec
        }
    }

    /**
     * Cache do probe de codec.
     *
     * O probe custa ~1,5 s de CPU; repetí-lo a cada abertura do app seria bobo.
     * A chave guarda `(sdkInt, versão do libopus, versionName)`: qualquer
     * mudança nela (OTA, novo build) invalida o resultado sozinho.
     *
     * @return o detalhe do probe quando ele passou, ou `null` quando não há
     *         cache válido.
     */
    suspend fun codecProbe(cacheKey: String): String? {
        val preferences = context.dataStore.data.first()
        if (preferences[KEY_PROBE_KEY] != cacheKey) return null
        return if (preferences[KEY_PROBE_PROVEN] == true) preferences[KEY_PROBE_DETAIL] else null
    }

    /** Grava o resultado do probe (com o motivo, quando falha). */
    suspend fun setCodecProbe(cacheKey: String, proven: Boolean, detail: String) {
        context.dataStore.edit { preferences ->
            preferences[KEY_PROBE_KEY] = cacheKey
            preferences[KEY_PROBE_PROVEN] = proven
            preferences[KEY_PROBE_DETAIL] = detail
        }
    }

    private companion object {
        val KEY_AUDIO_SOURCE = intPreferencesKey("audio_source")
        val KEY_MIC_DEVICE_ID = intPreferencesKey("mic_device_id")
        val KEY_AGC_ENABLED = booleanPreferencesKey("agc_enabled")
        val KEY_CODEC = stringPreferencesKey("codec")
        val KEY_PROBE_KEY = stringPreferencesKey("opus_probe_key")
        val KEY_PROBE_PROVEN = booleanPreferencesKey("opus_probe_proven")
        val KEY_PROBE_DETAIL = stringPreferencesKey("opus_probe_detail")
    }
}
