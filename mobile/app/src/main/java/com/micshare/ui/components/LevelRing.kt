package com.micshare.ui.components

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.micshare.audio.AudioLevel
import com.micshare.audio.LevelMeter
import com.micshare.ui.theme.MsColor
import com.micshare.ui.theme.MsSpace
import com.micshare.ui.theme.MsType
import kotlinx.coroutines.flow.StateFlow
import java.util.Locale
import kotlin.math.cos
import kotlin.math.sin

/**
 * Anel/onda reativa: o raio e a amplitude respondem ao **RMS real** do áudio
 * capturado (não é spinner — sem som, o anel não se move).
 *
 * O anel da base é o frame de 10 ms (10 marcas = 10 ms). O anel de cima é o
 * nível: ele cresce com o RMS e encolhe com o silêncio. O anel fino de fora é
 * o pico retido (peak hold).
 *
 * @param levelFlow nível publicado pelo serviço (20 Hz).
 * @param live `true` quando o microfone está aberto (o anel fica cobre).
 * @param muted `true` quando o microfone está mutado (o anel apaga).
 */
@Composable
fun LevelRing(
    levelFlow: StateFlow<AudioLevel>,
    live: Boolean,
    muted: Boolean,
    modifier: Modifier = Modifier,
) {
    val level by levelFlow.collectAsStateWithLifecycle()

    // Mutado é silêncio no fio: o PC aplica o mute na ingest, então o que
    // sai é zero. Mostrar o nível capturado com o microfone mutado
    // mentiria sobre o que está sendo transmitido.
    val measured = if (muted) AudioLevel.SILENCE else level
    val rms = measured.rmsDb
    val peak = measured.peakDb
    val clipping = peak >= CLIP_DB
    val ringColor = when {
        muted -> MsColor.textFaint
        clipping -> MsColor.red
        live -> MsColor.copper
        else -> MsColor.textDim
    }

    Box(modifier = modifier, contentAlignment = Alignment.Center) {
        Canvas(modifier = Modifier.fillMaxSize()) {
            val radius = size.minDimension / 2f
            val base = radius * 0.68f
            val grow = radius * 0.22f

            // Escala do medidor: -60 dBFS (piso) → 0 dBFS (clip).
            fun norm(db: Float): Float =
                ((db - LevelMeter.FLOOR_DB) / (LevelMeter.CEILING_DB - LevelMeter.FLOOR_DB))
                    .coerceIn(0f, 1f)

            // O frame de 10 ms: 10 marcas na circunferência.
            drawFrameMarks(base)

            // Anel do frame (referência fixa).
            drawCircle(
                color = MsColor.border,
                radius = base,
                style = Stroke(width = 1.dp.toPx()),
            )

            // Pico retido.
            drawCircle(
                color = MsColor.textFaint,
                radius = base + grow * norm(peak),
                style = Stroke(width = 1.dp.toPx()),
            )

            // Anel do nível (RMS).
            drawCircle(
                color = ringColor,
                radius = base + grow * norm(rms),
                style = Stroke(width = 2.5.dp.toPx(), cap = StrokeCap.Round),
            )
        }

        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            modifier = Modifier.padding(horizontal = MsSpace.s4),
        ) {
            MonoValue(
                text = if (muted) "MUTED" else formatDb(rms),
                style = DbDisplayStyle,
                color = if (muted) MsColor.textFaint else MsColor.text,
            )
            Text(
                text = if (muted) "SAÍDA EM SILÊNCIO" else "dBFS · RMS",
                style = MsType.micro,
                color = MsColor.textFaint,
            )
            if (!muted) {
                Text(
                    text = "PK ${formatDb(peak)}",
                    style = MsType.small,
                    color = if (clipping) MsColor.red else MsColor.textDim,
                )
                Text(
                    text = "10 ms",
                    style = MsType.micro,
                    color = MsColor.textFaint,
                )
            }
        }
    }
}

/**
 * Marca do frame de 10 ms: 10 traços na circunferência (1 por ms) e um
 * entalhe no topo marcando o início do frame.
 */
private fun DrawScope.drawFrameMarks(base: Float) {
    val long = 6.dp.toPx()
    val short = 3.dp.toPx()
    for (index in 0 until FRAME_MARKS) {
        val angle = (-Math.PI / 2.0 + index * 2.0 * Math.PI / FRAME_MARKS)
        val along = cos(angle).toFloat()
        val across = sin(angle).toFloat()
        val outer = base + long
        val inner = base + short
        drawLine(
            color = if (index == 0) MsColor.textDim else MsColor.border,
            start = Offset(size.width / 2f + along * inner, size.height / 2f + across * inner),
            end = Offset(size.width / 2f + along * outer, size.height / 2f + across * outer),
            strokeWidth = 1.dp.toPx(),
            cap = StrokeCap.Round,
        )
    }
}

/** Formata dBFS com uma casa decimal (sinal menos só para abaixo de zero). */
private fun formatDb(db: Float): String = String.format(Locale.US, "%.1f", db)

/** Leitura grande do medidor: mono na escala do `display`. */
private val DbDisplayStyle = MsType.small.copy(fontSize = MsType.display.fontSize)

/** Acima disto o sinal está no clip (0 dBFS). */
private const val CLIP_DB = -0.5f

/** Um traço por milissegundo do frame. */
private const val FRAME_MARKS = 10
