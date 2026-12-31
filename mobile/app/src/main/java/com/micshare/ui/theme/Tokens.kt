package com.micshare.ui.theme

// GERADO POR packages/tokens/build-tokens.mjs — NÃO EDITE À MÃO.
// Fonte: packages/tokens/tokens.json (tokens.json).
// Regere com: node packages/tokens/build-tokens.mjs

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/** Cores do design system "Estúdio Acústico Analógico-Digital". */
object MsColor {
    val bg = Color(0xFF0E100F)
    val bgDeep = Color(0xFF08090A)
    val surface = Color(0xFF161918)
    val surfaceRaised = Color(0xFF1E2220)
    val surfaceSunken = Color(0xFF0B0D0C)
    val border = Color(0x17EBE8E0)
    val borderStrong = Color(0x29EBE8E0)
    val text = Color(0xFFEBE8E0)
    val textDim = Color(0xFF9A968C)
    val textFaint = Color(0xFF6A665E)
    val copper = Color(0xFFE07A38)
    val copperInk = Color(0x24E07A38)
    val sage = Color(0xFF6FA385)
    val sageInk = Color(0x246FA385)
    val red = Color(0xFFC94A38)
    val redInk = Color(0x24C94A38)
    val scrim = Color(0xB8060707)
}

/** Escala de espaçamento (multiplos de 4). */
object MsSpace {
    val s1 = 4.dp
    val s2 = 8.dp
    val s3 = 12.dp
    val s4 = 16.dp
    val s5 = 20.dp
    val s6 = 24.dp
    val s8 = 32.dp
    val s10 = 40.dp
}

/** Raios de canto. */
object MsRadius {
    val xs = 3.dp
    val sm = 6.dp
    val md = 10.dp
    val lg = 14.dp
    val pill = 999.dp
}

/** Escala do medidor de nível (espelha a medição do pacote de áudio). */
object MsMeter {
    const val FLOOR_DB: Float = -60f
    const val CEILING_DB: Float = 0f
    val MARKS_DB: List<Float> = listOf(-18f, -12f, -6f, -3f, 0f)
}

/** Tipografia: sans na UI, monoespaçada nos números. */
object MsType {
    val sans = FontFamily.Default
    val mono = FontFamily.Monospace
    val micro = TextStyle(fontFamily = sans,fontSize = 11.sp,fontWeight = FontWeight.regular,letterSpacing = 0.08.em)
    val label = TextStyle(fontFamily = sans,fontSize = 11.sp,fontWeight = FontWeight.medium,letterSpacing = 0.08.em)
    val small = TextStyle(fontFamily = mono,fontSize = 12.sp,fontWeight = FontWeight.regular,letterSpacing = 0.04.em)
    val body = TextStyle(fontFamily = sans,fontSize = 13.sp,fontWeight = FontWeight.regular,letterSpacing = 0.00.em)
    val title = TextStyle(fontFamily = sans,fontSize = 15.sp,fontWeight = FontWeight.semibold,letterSpacing = 0.00.em)
    val display = TextStyle(fontFamily = sans,fontSize = 20.sp,fontWeight = FontWeight.semibold,letterSpacing = -0.01.em)
    val hero = TextStyle(fontFamily = sans,fontSize = 28.sp,fontWeight = FontWeight.semibold,letterSpacing = -0.02.em)
}
