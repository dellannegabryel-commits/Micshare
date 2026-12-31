package com.micshare.ui.screens

import androidx.compose.ui.graphics.Color
import com.micshare.ui.theme.MsColor
import com.micshare.viewmodel.Phase

/**
 * Tom semântico de um estado do console.
 *
 * A cor carrega a função: sálvia é link estável, cobre é live/atenção e
 * vermelho seco é falha (clip/dropout).
 */
enum class Tone {
    /** Link estável. */
    Success,

    /** Neutro (sem sessão). */
    Neutral,

    /** Atenção (em curso). */
    Warning,

    /** Falha. */
    Error,

    /** Principal (live). */
    Primary,
}

/** Cor do tom semântico. */
fun Tone.color(): Color = when (this) {
    Tone.Success -> MsColor.sage
    Tone.Neutral -> MsColor.textDim
    Tone.Warning -> MsColor.copper
    Tone.Error -> MsColor.red
    Tone.Primary -> MsColor.copper
}

/** Rótulo legível da fase da sessão. */
internal fun Phase.label(): String = when (this) {
    Phase.Idle -> "Procurando"
    Phase.Connecting -> "Conectando"
    Phase.Connected -> "Conectado"
    Phase.Streaming -> "Transmitindo"
    Phase.ControlLost -> "Controle caiu"
}

/** Tom semântico da fase da sessão. */
internal fun Phase.tone(): Tone = when (this) {
    Phase.Idle -> Tone.Neutral
    Phase.Connecting -> Tone.Warning
    Phase.Connected -> Tone.Success
    Phase.Streaming -> Tone.Primary
    Phase.ControlLost -> Tone.Error
}
