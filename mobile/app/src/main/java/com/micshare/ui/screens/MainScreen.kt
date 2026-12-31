package com.micshare.ui.screens

import android.os.Build
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ExpandLess
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import androidx.compose.ui.ExperimentalComposeUiApi
import com.micshare.audio.AudioLevel
import com.micshare.network.DiscoveredServer
import com.micshare.ui.components.ConsoleHeader
import com.micshare.ui.components.ConsoleSheet
import com.micshare.ui.components.LevelRing
import com.micshare.ui.components.LiveButton
import com.micshare.ui.theme.MsColor
import com.micshare.ui.theme.MsRadius
import com.micshare.ui.theme.MsSpace
import com.micshare.ui.theme.MsType
import com.micshare.viewmodel.Phase
import com.micshare.viewmodel.UiState
import kotlinx.coroutines.flow.StateFlow

/**
 * Tela única do "Transmissor de Bolso".
 *
 * Cabeçalho (descoberta, latência, os dois links) → anel reativo do nível →
 * botão grande de live/mute → painel retrátil com o resto. Tudo ao alcance
 * de uma mão.
 *
 * @param level nível do áudio capturado (20 Hz) — o anel é o único que lê.
 */
@OptIn(ExperimentalComposeUiApi::class)
@Composable
fun MainScreen(
    state: UiState,
    level: StateFlow<AudioLevel>,
    onConnect: (DiscoveredServer) -> Unit,
    onDisconnect: () -> Unit,
    onToggleMute: () -> Unit,
    onVolumeChange: (Float) -> Unit,
    onRefresh: () -> Unit,
    onAudioSourceChange: (Int) -> Unit,
    onMicChange: (Int) -> Unit,
    onAgcChange: (Boolean) -> Unit,
    onCodecChange: (String) -> Unit,
    modifier: Modifier = Modifier,
) {
    var sheetOpen by remember { mutableStateOf(false) }

    // O painel abre por cima do console: onde a API 31+ deixa, o fundo fica
    // desfocado (`Modifier.blur` do framework — sem biblioteca nova).
    val blurRadius = if (sheetOpen && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        20.dp
    } else {
        0.dp
    }

    val hasSession = state.controlUp || state.audio.active
    val transmitting = state.audio.active && !state.muted

    val (label, sublabel, enabled) = when {
        state.phase == Phase.Connecting -> Triple(
            "CONECTANDO",
            "handshake :41236",
            false,
        )

        hasSession && transmitting -> Triple("GO LIVE", "TOQUE PARA MUDAR", true)
        hasSession -> Triple("MUTED", "TOQUE PARA VOLTAR AO AR", true)
        state.servers.isNotEmpty() -> Triple(
            "CONECTAR",
            "TOCA PARA ABRIR SESSÃO",
            true,
        )

        else -> Triple("SEM PC", "ESPERANDO BEACON :41234", false)
    }

    Box(
        modifier = modifier
            .fillMaxSize()
            .background(MsColor.bg),
    ) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .statusBarsPadding()
                .padding(horizontal = MsSpace.s4)
                .blur(blurRadius),
        ) {
            ConsoleHeader(state = state, onRefresh = onRefresh)

            LinkBanner(state = state)

            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .weight(1f),
                contentAlignment = Alignment.Center,
            ) {
                LevelRing(
                    levelFlow = level,
                    live = transmitting,
                    muted = state.muted,
                    modifier = Modifier
                        .sizeIn(maxWidth = 320.dp, maxHeight = 320.dp)
                        .aspectRatio(1f),
                )
            }

            LiveButton(
                label = label,
                sublabel = sublabel,
                live = hasSession && transmitting,
                enabled = enabled,
                onClick = {
                    when {
                        hasSession -> onToggleMute()
                        else -> state.servers.firstOrNull()?.let(onConnect)
                    }
                },
                modifier = Modifier.fillMaxWidth(),
            )

            Spacer(Modifier.height(MsSpace.s3))

            PanelHandle(onClick = { sheetOpen = true })

            Spacer(Modifier.height(MsSpace.s4))
        }
    }

    if (sheetOpen) {
        ConsoleSheet(
            state = state,
            onDismiss = { sheetOpen = false },
            onConnect = onConnect,
            onDisconnect = onDisconnect,
            onVolumeChange = onVolumeChange,
            onAudioSourceChange = onAudioSourceChange,
            onMicChange = onMicChange,
            onAgcChange = onAgcChange,
            onCodecChange = onCodecChange,
        )
    }
}

/**
 * Aviso de estado parcial: o operador precisa saber **o que ainda funciona**.
 *
 * - Controle de pé + áudio parado: o `:41236` responde, o `:41235` não envia.
 * - Controle caído + áudio vivo: o `:41235` continua, o `:41236` não responde.
 */
@Composable
private fun LinkBanner(state: UiState) {
    val audioBroken = state.controlUp &&
        !state.audio.active &&
        (state.audio.error != null || state.audio.framesSent > 0)

    val banner: Pair<Color, String>? = when {
        !state.controlUp && state.audio.active -> MsColor.copper to
            "CONTROLE :41236 CAIU — o áudio :41235 continua sendo enviado, " +
            "mas o PC pode já ter revogado a sessão (a allowlist dele cai junto)."

        audioBroken -> MsColor.red to
            "CONTROLE DE PÉ, ÁUDIO PARADO — o UDP :41235 não está enviando frames." +
            (state.audio.error?.let { " $it" } ?: "")

        state.error != null -> MsColor.textDim to state.error.orEmpty()

        else -> null
    }

    if (banner != null) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(top = MsSpace.s3)
                .clip(RoundedCornerShape(MsRadius.sm))
                .background(MsColor.surface)
                .padding(horizontal = MsSpace.s3, vertical = MsSpace.s2),
            verticalAlignment = Alignment.Top,
            horizontalArrangement = Arrangement.spacedBy(MsSpace.s2),
        ) {
            Box(
                modifier = Modifier
                    .height(14.dp)
                    .width(2.dp)
                    .background(banner.first, RoundedCornerShape(MsRadius.xs)),
            )
            Text(
                text = banner.second,
                style = MsType.small,
                color = banner.first,
            )
        }
    }
}

/**
 * Alça que abre o painel retrátil (ganho, entrada, operação).
 */
@Composable
private fun PanelHandle(onClick: () -> Unit) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(MsRadius.sm))
            .clickable(onClick = onClick)
            .background(MsColor.surface)
            .padding(horizontal = MsSpace.s3, vertical = MsSpace.s2),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.Center,
    ) {
        Text(
            text = "PAINEL · GANHO · ENTRADA",
            style = MsType.label,
            color = MsColor.textDim,
        )
        Icon(
            imageVector = Icons.Filled.ExpandLess,
            contentDescription = "Abrir painel",
            tint = MsColor.textDim,
            modifier = Modifier.padding(start = MsSpace.s1),
        )
    }
}
