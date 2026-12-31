package com.micshare.ui.components

import android.os.Build
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Slider
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.micshare.audio.AudioSourcePlanner
import com.micshare.audio.CodecPlanner
import com.micshare.audio.MicDevices
import com.micshare.audio.WakeLockPolicy
import com.micshare.network.DiscoveredServer
import com.micshare.ui.theme.MsColor
import com.micshare.ui.theme.MsRadius
import com.micshare.ui.theme.MsSpace
import com.micshare.ui.theme.MsType
import com.micshare.ui.screens.color
import com.micshare.ui.screens.label
import com.micshare.ui.screens.tone
import com.micshare.viewmodel.Phase
import com.micshare.viewmodel.UiState
import java.util.Locale
import kotlin.math.log10

/**
 * Painel retrátil do console: sessão, ganho, entrada de áudio, operação e
 * telemetria do PC.
 *
 * Superfície translúcida + scrim. Onde a API permitir (31+), a tela de fundo
 * fica desfocada — o `blur` é do framework (`Modifier.blur`), sem biblioteca
 * nova.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ConsoleSheet(
    state: UiState,
    onDismiss: () -> Unit,
    onConnect: (DiscoveredServer) -> Unit,
    onDisconnect: () -> Unit,
    onVolumeChange: (Float) -> Unit,
    onAudioSourceChange: (Int) -> Unit,
    onMicChange: (Int) -> Unit,
    onAgcChange: (Boolean) -> Unit,
    onCodecChange: (String) -> Unit,
) {
    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = MsColor.surface.copy(alpha = 0.94f),
        contentColor = MsColor.text,
        scrimColor = MsColor.scrim,
        shape = RoundedCornerShape(
            topStart = MsRadius.lg,
            topEnd = MsRadius.lg,
        ),
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = MsSpace.s5)
                .padding(bottom = MsSpace.s6)
                .navigationBarsPadding(),
            verticalArrangement = Arrangement.spacedBy(MsSpace.s4),
        ) {
            SessionSection(state = state, onConnect = onConnect, onDisconnect = onDisconnect)
            Hairline()
            GainSection(volume = state.volume, onVolumeChange = onVolumeChange)
            Hairline()
            InputSection(
                state = state,
                onAudioSourceChange = onAudioSourceChange,
                onMicChange = onMicChange,
                onAgcChange = onAgcChange,
                onCodecChange = onCodecChange,
            )
            Hairline()
            OperationSection(state = state)
            Hairline()
            TelemetrySection(state = state)
        }
    }
}

/**
 * Sessão: PCs descobertos, reconexão e encerramento.
 */
@Composable
private fun SessionSection(
    state: UiState,
    onConnect: (DiscoveredServer) -> Unit,
    onDisconnect: () -> Unit,
) {
    Column(verticalArrangement = Arrangement.spacedBy(MsSpace.s2)) {
        ConsoleLabel("SESSÃO")

        if (state.phase == Phase.ControlLost) {
            Text(
                text = "O controle caiu. O áudio pode continuar indo — " +
                    "reconecte escolhendo um PC abaixo.",
                style = MsType.body,
                color = MsColor.copper,
            )
        }

        if (state.servers.isEmpty()) {
            Text(
                text = if (state.scanning) {
                    "Procurando PCs no beacon…"
                } else {
                    "Nenhum PC encontrado. O Micshare precisa estar rodando no PC."
                },
                style = MsType.body,
                color = MsColor.textDim,
            )
        } else {
            state.servers.forEach { server ->
                ServerRow(
                    server = server,
                    connected = state.server?.host == server.host && state.controlUp,
                    onConnect = { onConnect(server) },
                )
            }
        }

        if (state.controlUp || state.audio.active) {
            ConsoleRow(
                label = "FASE",
                value = state.phase.label(),
                accent = state.phase.tone().color(),
                mono = false,
            )
            ConsoleRow("SESSÃO", state.sessionId ?: "—")
            ConsoleRow("CODEC", state.codec ?: "—")
            Spacer(Modifier.height(MsSpace.s1))
            ConsoleButton(
                text = "ENCERRAR",
                onClick = onDisconnect,
                tone = MsColor.red,
                modifier = Modifier.fillMaxWidth(),
            )
        }
    }
}

/**
 * Linha de um PC descoberto.
 */
@Composable
private fun ServerRow(
    server: DiscoveredServer,
    connected: Boolean,
    onConnect: () -> Unit,
) {
    Surface(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(MsRadius.sm),
        color = MsColor.surfaceRaised,
    ) {
        Row(
            modifier = Modifier.padding(horizontal = MsSpace.s3, vertical = MsSpace.s2),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = server.name,
                    style = MsType.body,
                    color = MsColor.text,
                )
                MonoValue(
                    text = "${server.host}:${server.ctrlPort}",
                    color = MsColor.textFaint,
                )
            }
            Spacer(Modifier.width(MsSpace.s2))
            if (connected) {
                StatusDot(status = LinkStatus.Up)
                Spacer(Modifier.width(MsSpace.s2))
            }
            ConsoleButton(
                text = if (connected) "ATIVO" else "CONECTAR",
                onClick = onConnect,
                tone = if (connected) MsColor.sage else MsColor.copper,
                enabled = !connected,
            )
        }
    }
}

/**
 * Ganho enviado ao PC (o PC é o mixer).
 */
@Composable
private fun GainSection(
    volume: Float,
    onVolumeChange: (Float) -> Unit,
) {
    Column {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            ConsoleLabel("GANHO", modifier = Modifier.weight(1f))
            MonoValue(
                text = String.format(Locale.US, "×%.2f", volume),
                color = MsColor.text,
            )
            Spacer(Modifier.width(MsSpace.s2))
            MonoValue(
                text = if (volume > 0f) {
                    String.format(Locale.US, "%.1f dB", 20.0 * log10(volume.toDouble()))
                } else {
                    "-∞ dB"
                },
                color = MsColor.textDim,
            )
        }

        Slider(
            value = volume,
            onValueChange = onVolumeChange,
            valueRange = 0f..4f,
            steps = 39,
        )
    }
}

/**
 * Entrada de áudio: fonte, microfone, codec e AGC.
 *
 * Vale na próxima conexão: trocar a fonte no meio da stream exigiria
 * reiniciar a captura (corte + resync no PC).
 */
@Composable
private fun InputSection(
    state: UiState,
    onAudioSourceChange: (Int) -> Unit,
    onMicChange: (Int) -> Unit,
    onAgcChange: (Boolean) -> Unit,
    onCodecChange: (String) -> Unit,
) {
    Column(verticalArrangement = Arrangement.spacedBy(MsSpace.s3)) {
        ConsoleLabel("ENTRADA DE ÁUDIO")

        ConsoleSelect(
            label = "FONTE",
            value = AudioSourcePlanner.label(state.audioSource),
            options = AudioSourcePlanner.availableSources(Build.VERSION.SDK_INT).map { candidate ->
                AudioSourcePlanner.label(candidate) to { onAudioSourceChange(candidate) }
            },
        )

        ConsoleSelect(
            label = "MICROFONE",
            value = state.micDevices.firstOrNull { it.id == state.micDeviceId }?.name
                ?: "Padrão do sistema",
            options = listOf<Pair<String, () -> Unit>>(
                "Padrão do sistema" to { onMicChange(MicDevices.NO_DEVICE) },
            ) + state.micDevices.map { device ->
                device.name to { onMicChange(device.id) }
            },
        )

        ConsoleSelect(
            label = "CODEC",
            value = CodecPlanner.label(state.codecChoice),
            options = state.codecOptions.map { candidate ->
                CodecPlanner.label(candidate) to { onCodecChange(candidate) }
            },
        )

        state.codecUnavailableReason?.let { reason ->
            Text(
                text = "Opus indisponível: $reason",
                style = MsType.small,
                color = MsColor.textFaint,
            )
        }

        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = "Ganho automático (AGC)",
                    style = MsType.body,
                    color = MsColor.text,
                )
                Text(
                    text = "O AGC briga com o ganho acima — o app manda.",
                    style = MsType.micro,
                    color = MsColor.textFaint,
                )
            }
            Switch(checked = state.agcEnabled, onCheckedChange = onAgcChange)
        }
    }
}

/**
 * Operação: keep-awake e serviço de foreground.
 */
@Composable
private fun OperationSection(state: UiState) {
    Column(verticalArrangement = Arrangement.spacedBy(MsSpace.s1)) {
        ConsoleLabel("OPERAÇÃO")

        ConsoleRow(
            label = "Keep-awake",
            value = "PARCIAL ${WakeLockPolicy.LOCK_TIMEOUT_MS / 60000} min",
        )
        ConsoleRow(
            label = "Renovação do lock",
            value = "${WakeLockPolicy.RENEWAL_INTERVAL_MS / 60000} min",
            accent = MsColor.textDim,
        )
        ConsoleRow(
            label = "Serviço de foreground",
            value = if (state.audio.active) "ATIVO" else "PARADO",
            accent = if (state.audio.active) MsColor.sage else MsColor.textFaint,
        )
        ConsoleRow(
            label = "Quadros enviados",
            value = state.audio.framesSent.toString(),
            accent = MsColor.textDim,
        )
    }
}

/**
 * Telemetria do PC (o que ele mede de volta — 1 Hz).
 */
@Composable
private fun TelemetrySection(state: UiState) {
    val stats = state.stats

    Column(verticalArrangement = Arrangement.spacedBy(MsSpace.s1)) {
        ConsoleLabel("TELEMETRIA DO PC")

        if (stats == null) {
            Text(
                text = "Sem estatísticas: o PC só reporta com o controle de pé.",
                style = MsType.body,
                color = MsColor.textFaint,
            )
        } else {
            ConsoleRow(
                label = "Perda",
                value = String.format(Locale.US, "%.1f%%", stats.lossPct),
                accent = if (stats.lossPct > 5f) MsColor.red else MsColor.text,
            )
            ConsoleRow(
                label = "Buffer",
                value = "${stats.bufferMs} ms",
                accent = if (stats.bufferMs > 80) MsColor.copper else MsColor.text,
            )
            ConsoleRow(
                label = "Latência p95",
                value = String.format(Locale.US, "%.1f ms", stats.latencyP95Ms),
                accent = if (stats.latencyP95Ms > 50) MsColor.copper else MsColor.text,
            )
            ConsoleRow(
                label = "Gaps de sequência",
                value = stats.seqGaps.toString(),
                accent = if (stats.seqGaps > 0) MsColor.red else MsColor.text,
            )
            ConsoleRow(
                label = "Reconexões",
                value = stats.reconnects.toString(),
                accent = MsColor.textDim,
            )
        }
    }
}
