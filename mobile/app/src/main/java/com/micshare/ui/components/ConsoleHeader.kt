package com.micshare.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.micshare.protocol.Protocol
import com.micshare.ui.theme.MsColor
import com.micshare.ui.theme.MsRadius
import com.micshare.ui.theme.MsSpace
import com.micshare.ui.theme.MsType
import com.micshare.viewmodel.Phase
import com.micshare.viewmodel.UiState

/**
 * Cabeçalho do console: descoberta, latência e o estado dos DOIS links.
 *
 * O cabeçalho é o único lugar onde o operador olha para saber o que está de
 * pé: o beacon (`:41234`), o controle (`:41236`) e o áudio (`:41235`).
 */
@Composable
fun ConsoleHeader(
    state: UiState,
    onRefresh: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val controlStatus = when {
        state.controlUp -> LinkStatus.Up
        state.phase == Phase.ControlLost -> LinkStatus.Degraded
        else -> LinkStatus.Down
    }

    // O celular sabe que **emite**; só o PC sabe que **recebe**. Sem o
    // controle de pé, o estado do áudio é "enviando sem confirmação".
    val audioStatus = when {
        !state.audio.active -> LinkStatus.Down
        state.controlUp -> LinkStatus.Up
        else -> LinkStatus.Unconfirmed
    }

    Column(modifier = modifier.fillMaxWidth()) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(
                modifier = Modifier
                    .size(9.dp)
                    .background(MsColor.copper, RoundedCornerShape(MsRadius.xs)),
            )
            Spacer(Modifier.width(MsSpace.s2))
            Text(
                text = "MICSHARE",
                style = MsType.label,
                color = MsColor.text,
            )
            Spacer(Modifier.width(MsSpace.s2))
            Text(
                text = state.server?.name ?: "SEM SESSÃO",
                style = MsType.small,
                color = MsColor.textDim,
                modifier = Modifier.weight(1f),
            )

            BeaconCell(state = state, onRefresh = onRefresh)
        }

        Hairline(modifier = Modifier.padding(vertical = MsSpace.s2))

        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            LinkCell("CTRL", Protocol.CONTROL_PORT, controlStatus)
            LinkCell("ÁUDIO", Protocol.AUDIO_PORT, audioStatus)
            LatencyCell(state)
        }
    }
}

/**
 * Célula da descoberta: beacon e quantos PCs foram encontrados.
 *
 * Tocar nela reinicia a varredura do beacon.
 */
@Composable
private fun BeaconCell(
    state: UiState,
    onRefresh: () -> Unit,
) {
    val found = state.servers.size
    val color = when {
        found > 0 -> MsColor.sage
        state.scanning -> MsColor.textDim
        else -> MsColor.textFaint
    }

    Row(
        modifier = Modifier.clickable(onClick = onRefresh),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        StatusDot(
            status = if (found > 0) LinkStatus.Up else LinkStatus.Down,
            size = 6.dp,
        )
        Spacer(Modifier.width(MsSpace.s1))
        MonoValue(
            text = "${Protocol.DISCOVERY_PORT} · $found PC",
            color = color,
        )
    }
}

/**
 * Célula de um link: porta, estado e a cor semântica.
 */
@Composable
private fun LinkCell(label: String, port: Int, status: LinkStatus) {
    Column {
        MonoValue(
            text = "$label :$port",
            color = MsColor.textDim,
        )
        Row(verticalAlignment = Alignment.CenterVertically) {
            StatusDot(status = status, filled = status != LinkStatus.Unconfirmed)
            Spacer(Modifier.width(MsSpace.s1))
            Text(
                text = status.label(),
                style = MsType.micro,
                color = status.color(),
            )
        }
    }
}

/**
 * Célula de latência: RTT medido pelo celular e latência medida pelo PC.
 */
@Composable
private fun LatencyCell(state: UiState) {
    val rtt = state.rttMs
    val pcLatency = state.stats?.latencyMs

    Column(horizontalAlignment = Alignment.End) {
        MonoValue(
            text = if (rtt != null) "RTT ${rtt.toInt()} ms" else "RTT —",
            color = if (rtt != null) MsColor.text else MsColor.textFaint,
        )
        MonoValue(
            text = if (pcLatency != null) "LAT ${pcLatency.toInt()} ms" else "LAT —",
            color = MsColor.textFaint,
        )
    }
}
