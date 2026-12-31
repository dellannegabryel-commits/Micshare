package com.micshare.ui.components

import android.view.HapticFeedbackConstants
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.micshare.ui.theme.MsColor
import com.micshare.ui.theme.MsSpace
import com.micshare.ui.theme.MsType
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.ln
import kotlin.math.sin

/**
 * Botão grande do console: `GO LIVE` / `MUTED`.
 *
 * O toque é deliberadamente diferente nos dois sentidos: entrar em live dá um
 * toque curto (`VIRTUAL_KEY`); mutar dá um toque forte e longo
 * (`LONG_PRESS`). A mão reconhece o estado sem olhar a tela.
 *
 * @param label rótulo principal.
 * @param sublabel linha de apoio (o que o botão faz agora).
 * @param live `true` quando está transmitindo (o rótulo vira `MUTED`).
 * @param enabled `false` quando não há nada para acionar.
 * @param onClick ação.
 */
@Composable
fun LiveButton(
    label: String,
    sublabel: String,
    live: Boolean,
    enabled: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val view = LocalView.current
    val haptics = LocalHapticFeedback.current

    // A flag de haptic feedback do `View` é o que libera os toques curtos
    // (`VIRTUAL_KEY`): sem ela a plataforma ignora o pedido.
    LaunchedEffect(view) {
        view.isHapticFeedbackEnabled = true
    }

    val container = when {
        !enabled -> MsColor.surface
        live -> MsColor.copperInk
        else -> MsColor.surfaceRaised
    }
    val accent = when {
        !enabled -> MsColor.textFaint
        live -> MsColor.copper
        else -> MsColor.text
    }

    Surface(
        onClick = {
            if (live) {
                // Mutar: toque forte e longo.
                haptics.performHapticFeedback(HapticFeedbackType.LongPress)
            } else {
                // Subir: toque curto.
                view.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
            }
            onClick()
        },
        modifier = modifier,
        enabled = enabled,
        shape = SquircleShape(),
        color = container,
        contentColor = accent,
        border = BorderStroke(1.dp, if (enabled) accent.copy(alpha = 0.45f) else MsColor.border),
    ) {
        Column(
            modifier = Modifier.padding(horizontal = MsSpace.s5, vertical = MsSpace.s4),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Text(
                text = label,
                style = MsType.hero,
                color = accent,
            )
            Text(
                text = sublabel,
                style = MsType.micro,
                color = MsColor.textDim,
            )
        }
    }
}

/**
 * Squircle (superelipse) — a assinatura do console.
 *
 * @param exponent n da superelipse (4 = "squircle" clássico).
 */
class SquircleShape(private val exponent: Float = 4f) : Shape {

    override fun createOutline(
        size: Size,
        layoutDirection: LayoutDirection,
        density: Density,
    ): Outline {
        val path = Path()
        if (size.minDimension <= 0f) return Outline.Generic(path)

        val radiusX = size.width / 2f
        val radiusY = size.height / 2f
        val power = 2.0 / exponent.toDouble()
        val steps = 128

        for (step in 0..steps) {
            val angle = step.toFloat() / steps * TWO_PI
            val x = radiusX + radiusX * superellipse(cos(angle.toDouble()), power)
            val y = radiusY + radiusY * superellipse(sin(angle.toDouble()), power)
            if (step == 0) path.moveTo(x, y) else path.lineTo(x, y)
        }
        path.close()
        return Outline.Generic(path)
    }
}

/** Valor da superelipse: `sign(v) * |v|^p`. */
private fun superellipse(value: Double, power: Double): Float {
    val magnitude = abs(value)
    val scaled = if (magnitude == 0.0) 0.0 else exp(ln(magnitude) * power)
    val signed = if (value < 0.0) -scaled else scaled
    return signed.toFloat()
}

private const val TWO_PI = (2.0 * Math.PI).toFloat()
