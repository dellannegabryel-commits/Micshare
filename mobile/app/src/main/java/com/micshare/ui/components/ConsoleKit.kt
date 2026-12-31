package com.micshare.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.micshare.ui.theme.MsColor
import com.micshare.ui.theme.MsRadius
import com.micshare.ui.theme.MsSpace
import com.micshare.ui.theme.MsType

/**
 * Estado de um link do console (controle WS ou áudio UDP).
 *
 * A distinção entre [Up] e [Unconfirmed] é o ponto do console: o celular
 * sabe que está **emitindo**, mas só o PC sabe que está **recebendo**.
 */
enum class LinkStatus {
    /** De pé e confirmado. */
    Up,

    /** De pé, sem confirmação do outro lado. */
    Unconfirmed,

    /** Caiu (havia sessão e ela morreu). */
    Degraded,

    /** Desligado (nunca subiu). */
    Down,
}

/** Cor semântica do estado de um link. */
fun LinkStatus.color(): Color = when (this) {
    LinkStatus.Up -> MsColor.sage
    LinkStatus.Unconfirmed -> MsColor.copper
    LinkStatus.Degraded -> MsColor.red
    LinkStatus.Down -> MsColor.textFaint
}

/** Rótulo curto do estado de um link. */
fun LinkStatus.label(): String = when (this) {
    LinkStatus.Up -> "OK"
    LinkStatus.Unconfirmed -> "S/ CONF"
    LinkStatus.Degraded -> "CAIU"
    LinkStatus.Down -> "PARADO"
}

/**
 * Rótulo de seção do console (mono, miúdo, discreto).
 */
@Composable
fun ConsoleLabel(text: String, modifier: Modifier = Modifier) {
    Text(
        text = text,
        style = MsType.micro,
        color = MsColor.textFaint,
        modifier = modifier,
    )
}

/**
 * Texto monoespaçado — números, ms, jitter e portas.
 *
 * [style] recebe `MsType.small` por padrão (mono 12).
 */
@Composable
fun MonoValue(
    text: String,
    modifier: Modifier = Modifier,
    style: TextStyle = MsType.small,
    color: Color = MsColor.textDim,
    textAlign: TextAlign = TextAlign.Start,
) {
    Text(
        text = text,
        style = style,
        color = color,
        textAlign = textAlign,
        modifier = modifier,
    )
}

/** Divisor hairline (1 px, cor de borda). */
@Composable
fun Hairline(modifier: Modifier = Modifier) {
    Box(
        modifier = modifier
            .fillMaxWidth()
            .height(1.dp)
            .background(MsColor.border),
    )
}

/**
 * Ponto de estado.
 *
 * @param status estado do link (define a cor).
 * @param filled `true` preenche o ponto; `false` desenha só a borda (link de
 *   pé, mas sem confirmação do outro lado).
 */
@Composable
fun StatusDot(
    status: LinkStatus,
    modifier: Modifier = Modifier,
    size: Dp = 7.dp,
    filled: Boolean = true,
) {
    val color = status.color()
    Box(
        modifier = modifier
            .size(size)
            .then(
                if (filled) {
                    Modifier.background(color, CircleShape)
                } else {
                    Modifier.border(1.dp, color, CircleShape)
                },
            ),
    )
}

/**
 * Linha rótulo → valor (leitura).
 *
 * @param label rótulo do campo.
 * @param value valor exibido.
 * @param accent cor do valor (nulo = `MsColor.text`).
 * @param mono `true` mostra o valor em monoespaçado.
 */
@Composable
fun ConsoleRow(
    label: String,
    value: String,
    modifier: Modifier = Modifier,
    accent: Color? = null,
    mono: Boolean = true,
) {
    Row(
        modifier = modifier
            .fillMaxWidth()
            .padding(vertical = MsSpace.s1),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        Text(
            text = label,
            style = MsType.body,
            color = MsColor.textDim,
        )
        MonoValue(
            text = value,
            style = if (mono) MsType.small else MsType.body,
            color = accent ?: MsColor.text,
        )
    }
}

/**
 * Campo com lista suspensa — a entrada de áudio do console.
 *
 * @param label rótulo do campo.
 * @param value valor atual.
 * @param options opções (`texto` → ação).
 */
@Composable
fun ConsoleSelect(
    label: String,
    value: String,
    options: List<Pair<String, () -> Unit>>,
    modifier: Modifier = Modifier,
) {
    var expanded by remember { mutableStateOf(false) }

    Column(modifier = modifier.fillMaxWidth()) {
        Text(
            text = label,
            style = MsType.micro,
            color = MsColor.textFaint,
        )

        Box {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable { expanded = true }
                    .padding(vertical = MsSpace.s2),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = value,
                    style = MsType.body,
                    color = MsColor.text,
                    modifier = Modifier.weight(1f),
                )
                Icon(
                    imageVector = Icons.Filled.ExpandMore,
                    contentDescription = null,
                    tint = MsColor.textFaint,
                    modifier = Modifier.size(18.dp),
                )
            }

            DropdownMenu(
                expanded = expanded,
                onDismissRequest = { expanded = false },
            ) {
                options.forEach { (optionText, action) ->
                    DropdownMenuItem(
                        text = {
                            Text(
                                text = optionText,
                                style = MsType.body,
                                color = MsColor.text,
                            )
                        },
                        onClick = {
                            expanded = false
                            action()
                        },
                    )
                }
            }
        }
    }
}

/**
 * Botão de ação do console (superfície escura, borda hairline).
 *
 * @param text rótulo do botão.
 * @param onClick ação.
 * @param tone cor do texto.
 * @param enabled estado habilitado.
 */
@Composable
fun ConsoleButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    tone: Color = MsColor.text,
    enabled: Boolean = true,
) {
    Box(
        modifier = modifier
            .clip(RoundedCornerShape(MsRadius.sm))
            .background(MsColor.surface)
            .clickable(enabled = enabled) { onClick() }
            .padding(horizontal = MsSpace.s3, vertical = MsSpace.s2),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = text,
            style = MsType.label,
            color = if (enabled) tone else MsColor.textFaint,
        )
    }
}
