package com.micshare.ui.theme

import android.app.Activity
import android.os.Build
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.dynamicDarkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.SideEffect
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.core.view.WindowCompat

/**
 * Paleta do console: o Material3 é alimentado pelos tokens do design system
 * (`MsColor`/`MsType`), então qualquer widget nativo (slider, sheet, menu)
 * nasce com a mesma pele do resto da tela.
 *
 * O console tem **uma** paleta (a escura do estúdio): a luz do aparelho não
 * muda nada aqui — o `darkTheme` existe só para não quebrar quem chama.
 */
private val ConsoleColorScheme = darkColorScheme(
    primary = MsColor.copper,
    onPrimary = MsColor.bgDeep,
    primaryContainer = MsColor.copperInk,
    onPrimaryContainer = MsColor.copper,

    secondary = MsColor.sage,
    onSecondary = MsColor.bgDeep,
    secondaryContainer = MsColor.sageInk,
    onSecondaryContainer = MsColor.sage,

    tertiary = MsColor.textDim,
    onTertiary = MsColor.bgDeep,
    tertiaryContainer = MsColor.surfaceRaised,
    onTertiaryContainer = MsColor.text,

    background = MsColor.bg,
    onBackground = MsColor.text,
    surface = MsColor.surface,
    onSurface = MsColor.text,
    surfaceVariant = MsColor.surfaceRaised,
    onSurfaceVariant = MsColor.textDim,
    surfaceContainer = MsColor.surface,
    surfaceContainerHigh = MsColor.surfaceRaised,
    surfaceContainerHighest = MsColor.surfaceRaised,
    surfaceContainerLow = MsColor.surface,
    surfaceContainerLowest = MsColor.surfaceSunken,
    surfaceTint = MsColor.copper,

    outline = MsColor.borderStrong,
    outlineVariant = MsColor.border,

    error = MsColor.red,
    onError = MsColor.bgDeep,
    errorContainer = MsColor.redInk,
    onErrorContainer = MsColor.red,

    inverseSurface = MsColor.text,
    inverseOnSurface = MsColor.bg,
    inversePrimary = MsColor.bgDeep,

    scrim = MsColor.scrim,
)

/**
 * Tipografia do console: a escala densa do design system entra no
 * `Typography` do Material3 (o `body` é sans; os números são pedidos
 * explicitamente em `MsType.small`, que é mono).
 */
private val ConsoleTypography = Typography(
    displayLarge = MsType.hero,
    displayMedium = MsType.display,
    displaySmall = MsType.display,
    headlineLarge = MsType.display,
    headlineMedium = MsType.title,
    headlineSmall = MsType.title,
    titleLarge = MsType.title,
    titleMedium = MsType.title,
    titleSmall = MsType.body,
    bodyLarge = MsType.body,
    bodyMedium = MsType.body,
    bodySmall = MsType.body,
    labelLarge = MsType.label,
    labelMedium = MsType.label,
    labelSmall = MsType.micro,
)

/**
 * Tema do Micshare — "Estúdio Acústico Analógico-Digital".
 *
 * Tudo sai dos tokens (`MsColor`, `MsType`, `MsSpace`, `MsRadius`); a UI não
 * tem literal de cor.
 *
 * @param dynamicColor usa a cor do papel de parede do Android 12+ nos
 *   componentes do Material. **Os containers ficam neutros de qualquer jeito**:
 *   medidor, badge e leitura de nível vivem em superfície neutra, porque a cor
 *   do papel de parede mudaria a leitura do instrumento. Desligado por
 *   padrão — a identidade do produto é a paleta do estúdio.
 */
@Composable
fun MicshareTheme(
    @Suppress("UNUSED_PARAMETER") darkTheme: Boolean = true,
    dynamicColor: Boolean = false,
    content: @Composable () -> Unit,
) {
    val view = LocalView.current
    val context = LocalContext.current

    val colorScheme = if (dynamicColor && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        dynamicDarkColorScheme(context).copy(
            background = MsColor.bg,
            surface = MsColor.surface,
            surfaceContainerLowest = MsColor.surfaceSunken,
            surfaceContainerLow = MsColor.surface,
            surfaceContainer = MsColor.surface,
            surfaceContainerHigh = MsColor.surfaceRaised,
            surfaceContainerHighest = MsColor.surfaceRaised,
        )
    } else {
        ConsoleColorScheme
    }

    if (!view.isInEditMode) {
        SideEffect {
            // App edge-to-edge: as barras do sistema ficam transparentes e o
            // fundo do Compose aparece por baixo. O console é escuro, então
            // os ícones das barras são claros.
            val window = (view.context as Activity).window
            WindowCompat.getInsetsController(window, view).isAppearanceLightStatusBars = false
        }
    }

    MaterialTheme(
        colorScheme = colorScheme,
        typography = ConsoleTypography,
        content = content,
    )
}
