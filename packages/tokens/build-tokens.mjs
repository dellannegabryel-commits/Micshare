#!/usr/bin/env node
/**
 * Gera os artefatos do design system a partir de `tokens.json`.
 *
 *   node packages/tokens/build-tokens.mjs           # escreve os arquivos
 *   node packages/tokens/build-tokens.mjs --check   # falha se estiver desatualizado
 *
 * Saídas:
 *   packages/tokens/dist/tokens.css                        → PC (Tauri) e GitHub Pages
 *   mobile/app/src/main/java/com/micshare/ui/theme/Tokens.kt → Android (Compose)
 *   ios/Sources/Micshare/UI/Tokens.swift                    → iOS (SwiftUI)
 *
 * Sem dependências: só o runtime do Node.
 */

import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = resolve(HERE, '..', '..');
const tokens = JSON.parse(readFileSync(resolve(HERE, 'tokens.json'), 'utf8'));

const BANNER_LINES = (source) => [
  'GERADO POR packages/tokens/build-tokens.mjs — NÃO EDITE À MÃO.',
  `Fonte: packages/tokens/tokens.json (${source}).`,
  'Regere com: node packages/tokens/build-tokens.mjs',
];

/* ---------------------------------------------------------------- cores --- */

function parseColor(value) {
  const hex = /^#([0-9a-f]{6})$/i.exec(value);
  if (hex) {
    const n = parseInt(hex[1], 16);
    return {
      r: ((n >> 16) & 0xff) / 255,
      g: ((n >> 8) & 0xff) / 255,
      b: (n & 0xff) / 255,
      a: 1,
      argb: (0xff000000 | n) >>> 0,
    };
  }
  const rgba = /^rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*(?:,\s*([\d.]+)\s*)?\)$/i.exec(value);
  if (rgba) {
    const r = Number(rgba[1]);
    const g = Number(rgba[2]);
    const b = Number(rgba[3]);
    const a = rgba[4] === undefined ? 1 : Number(rgba[4]);
    return {
      r: r / 255,
      g: g / 255,
      b: b / 255,
      a,
      argb: ((Math.round(a * 255) << 24) | (r << 16) | (g << 8) | b) >>> 0,
    };
  }
  throw new Error(`cor não reconhecida: ${value}`);
}

const css = (value) => value;
const hex8 = (argb) => `#${argb.toString(16).padStart(8, '0').toUpperCase()}`;
const swiftColor = (value) => {
  const c = parseColor(value);
  const f = (n) => n.toFixed(4).replace(/0+$/, '').replace(/\.$/, '.0');
  return `Color(.sRGB, red: ${f(c.r)}, green: ${f(c.g)}, blue: ${f(c.b)}, opacity: ${f(c.a)})`;
};

/* ------------------------------------------------------------------ css --- */

function buildCss() {
  const c = tokens.color;
  const t = tokens.type;
  const lines = [];
  lines.push('/*');
  lines.push(' * Micshare — variáveis do design system.');
  for (const line of BANNER_LINES('tokens.json')) lines.push(` * ${line}`);
  lines.push(' */');
  lines.push(':root {');
  lines.push(`  --ms-bg: ${css(c.bg)};`);
  lines.push(`  --ms-bg-deep: ${css(c.bgDeep)};`);
  lines.push(`  --ms-surface: ${css(c.surface)};`);
  lines.push(`  --ms-surface-raised: ${css(c.surfaceRaised)};`);
  lines.push(`  --ms-surface-sunken: ${css(c.surfaceSunken)};`);
  lines.push(`  --ms-border: ${css(c.border)};`);
  lines.push(`  --ms-border-strong: ${css(c.borderStrong)};`);
  lines.push(`  --ms-text: ${css(c.text)};`);
  lines.push(`  --ms-text-dim: ${css(c.textDim)};`);
  lines.push(`  --ms-text-faint: ${css(c.textFaint)};`);
  lines.push(`  --ms-copper: ${css(c.copper)};`);
  lines.push(`  --ms-copper-ink: ${css(c.copperInk)};`);
  lines.push(`  --ms-sage: ${css(c.sage)};`);
  lines.push(`  --ms-sage-ink: ${css(c.sageInk)};`);
  lines.push(`  --ms-red: ${css(c.red)};`);
  lines.push(`  --ms-red-ink: ${css(c.redInk)};`);
  lines.push(`  --ms-scrim: ${css(c.scrim)};`);
  for (const [key, value] of Object.entries(tokens.space)) {
    lines.push(`  --ms-space-${key}: ${value}px;`);
  }
  for (const [key, value] of Object.entries(tokens.radius)) {
    lines.push(`  --ms-radius-${key}: ${value}px;`);
  }
  lines.push(`  --ms-font-sans: ${t.sans};`);
  lines.push(`  --ms-font-mono: ${t.mono};`);
  for (const [key, value] of Object.entries(t.size)) {
    lines.push(`  --ms-size-${key}: ${value}px;`);
  }
  for (const [key, value] of Object.entries(t.weight)) {
    lines.push(`  --ms-weight-${key}: ${value};`);
  }
  for (const [key, value] of Object.entries(t.tracking)) {
    lines.push(`  --ms-tracking-${key}: ${value};`);
  }
  lines.push(`  --ms-motion-fast: ${tokens.motion.fast};`);
  lines.push(`  --ms-motion-base: ${tokens.motion.base};`);
  lines.push(`  --ms-motion-ease: ${tokens.motion.ease};`);
  lines.push(`  --ms-meter-floor-db: ${tokens.meter.dbFloor};`);
  lines.push(`  --ms-meter-ceiling-db: ${tokens.meter.dbCeiling};`);
  lines.push('}');
  lines.push('');
  lines.push('/* Números que precisam alinhamento vertical: ms, jitter, sequência, portas. */');
  lines.push('.ms-data {');
  lines.push('  font-family: var(--ms-font-mono);');
  lines.push('  font-variant-numeric: tabular-nums;');
  lines.push('  font-feature-settings: "tnum" 1, "zero" 1;');
  lines.push('}');
  lines.push('');
  return lines.join('\n');
}

/* --------------------------------------------------------------- kotlin --- */

function buildKotlin() {
  const c = tokens.color;
  const t = tokens.type;
  const lines = [];
  lines.push('package com.micshare.ui.theme');
  lines.push('');
  for (const line of BANNER_LINES('tokens.json')) lines.push(`// ${line}`);
  lines.push('');
  lines.push('import androidx.compose.ui.graphics.Color');
  lines.push('import androidx.compose.ui.text.TextStyle');
  lines.push('import androidx.compose.ui.text.font.FontFamily');
  lines.push('import androidx.compose.ui.text.font.FontWeight');
  lines.push('import androidx.compose.ui.unit.dp');
  lines.push('import androidx.compose.ui.unit.sp');
  lines.push('');
  lines.push('/** Cores do design system "Estúdio Acústico Analógico-Digital". */');
  lines.push('object MsColor {');
  for (const [key, value] of Object.entries(c)) {
    const { argb } = parseColor(value);
    lines.push(`    val ${key} = Color(0x${argb.toString(16).padStart(8, '0').toUpperCase()})`);
  }
  lines.push('}');
  lines.push('');
  lines.push('/** Escala de espaçamento (multiplos de 4). */');
  lines.push('object MsSpace {');
  for (const [key, value] of Object.entries(tokens.space)) {
    lines.push(`    val s${key} = ${value}.dp`);
  }
  lines.push('}');
  lines.push('');
  lines.push('/** Raios de canto. */');
  lines.push('object MsRadius {');
  for (const [key, value] of Object.entries(tokens.radius)) {
    lines.push(`    val ${key} = ${value}.dp`);
  }
  lines.push('}');
  lines.push('');
  lines.push('/** Escala do medidor de nível (espelha a medição do pacote de áudio). */');
  lines.push('object MsMeter {');
  lines.push(`    const val FLOOR_DB: Float = ${tokens.meter.dbFloor}f`);
  lines.push(`    const val CEILING_DB: Float = ${tokens.meter.dbCeiling}f`);
  lines.push(
    `    val MARKS_DB: List<Float> = listOf(${tokens.meter.markDb.map((db) => `${db}f`).join(', ')})`,
  );
  lines.push('}');
  lines.push('');
  lines.push('/** Tipografia: sans na UI, monoespaçada nos números. */');
  lines.push('object MsType {');
  lines.push('    val sans = FontFamily.Default');
  lines.push('    val mono = FontFamily.Monospace');  const styles = [
    ['micro', 'label', 'regular', '0.08em'],
    ['label', 'label', 'medium', '0.08em'],
    ['small', 'small', 'regular', '0.04em'],
    ['body', 'body', 'regular', '0em'],
    ['title', 'title', 'semibold', '0em'],
    ['display', 'display', 'semibold', '-0.01em'],
    ['hero', 'hero', 'semibold', '-0.02em'],
  ];
  for (const [name, size, weight, tracking] of styles) {
    const family = name === 'small' ? 'mono' : 'sans';
    // Compose: FontWeight.Regular / FontWeight.Medium / FontWeight.SemiBold
    // (semiBold, não semibold — o nome da propriedade é semiBold no Compose).
    // Compose: FontWeight.Normal (não Regular!), FontWeight.Medium,
    // FontWeight.SemiBold, FontWeight.Bold, FontWeight.Light, ...
    const weightName = weight === 'regular' ? 'Normal' : weight === 'semibold' ? 'SemiBold' : weight.charAt(0).toUpperCase() + weight.slice(1);
    lines.push(
      `    val ${name} = TextStyle(` +
        `fontFamily = ${family},` +
        `fontSize = ${t.size[size]}.sp,` +
        `fontWeight = FontWeight.${weightName},` +
        `letterSpacing = ${parseFloat(tracking).toFixed(2)}.sp` +
        `)`,
    );
  }
  lines.push('}');
  lines.push('');
  return lines.join('\n');
}

/* --------------------------------------------------------------- swift --- */

function buildSwift() {
  const c = tokens.color;
  const t = tokens.type;
  const lines = [];
  lines.push('import SwiftUI');
  lines.push('');
  for (const line of BANNER_LINES('tokens.json')) lines.push(`// ${line}`);
  lines.push('');
  lines.push('/// Cores do design system "Estúdio Acústico Analógico-Digital".');
  lines.push('enum MsColor {');
  for (const [key, value] of Object.entries(c)) {
    lines.push(`    static let ${key} = ${swiftColor(value)}`);
  }
  lines.push('}');
  lines.push('');
  lines.push('/// Escala de espaçamento (multiplos de 4).');
  lines.push('enum MsSpace {');
  for (const [key, value] of Object.entries(tokens.space)) {
    lines.push(`    static let s${key}: CGFloat = ${value}`);
  }
  lines.push('}');
  lines.push('');
  lines.push('/// Raios de canto.');
  lines.push('enum MsRadius {');
  for (const [key, value] of Object.entries(tokens.radius)) {
    lines.push(`    static let ${key}: CGFloat = ${value}`);
  }
  lines.push('}');
  lines.push('');
  lines.push('/// Escala do medidor de nível (espelha a medição do pacote de áudio).');
  lines.push('enum MsMeter {');
  lines.push(`    static let floorDb: Float = ${tokens.meter.dbFloor}`);
  lines.push(`    static let ceilingDb: Float = ${tokens.meter.dbCeiling}`);
  lines.push(`    static let marksDb: [Float] = [${tokens.meter.markDb.join(', ')}]`);
  lines.push('}');
  lines.push('');
  lines.push('/// Tipografia: sans na UI, monoespaçada nos números.');
  lines.push('enum MsType {');
  lines.push('    static let sans = Font.system(size: 13)');
  lines.push('    static let mono = Font.system(size: 12, design: .monospaced)');
  const styles = [
    ['micro', 'label', 'regular', '0.08em'],
    ['label', 'label', 'medium', '0.08em'],
    ['small', 'small', 'regular', '0.04em'],
    ['body', 'body', 'regular', '0em'],
    ['title', 'title', 'semibold', '0em'],
    ['display', 'display', 'semibold', '-0.01em'],
    ['hero', 'hero', 'semibold', '-0.02em'],
  ];
  for (const [name, size, weight, tracking] of styles) {
    const family = name === 'small' ? 'mono' : 'sans';
    const weightValue = { regular: 'regular', medium: 'medium', semibold: 'semibold' }[weight];
    lines.push(
      `    static let ${name} = Font.system(size: ${t.size[size]}, weight: .${weightValue}, design: .${family === 'mono' ? 'monospaced' : 'default'})`,
    );
  }
  lines.push('}');
  lines.push('');
  lines.push('/// Números que precisam alinhamento vertical (ms, jitter, sequência, portas).');
  lines.push('extension View {');
  lines.push('    /// Alinha os dígitos como em instrumento de medição (tabular).');
  lines.push('    func msData() -> some View {');
  lines.push('        fontDesign(.monospaced)');
  lines.push('    }');
  lines.push('}');
  lines.push('');
  return lines.join('\n');
}

/* ---------------------------------------------------------------- main --- */

const targets = [
  { path: 'packages/tokens/dist/tokens.css', build: buildCss },
  { path: 'mobile/app/src/main/java/com/micshare/ui/theme/Tokens.kt', build: buildKotlin },
  { path: 'ios/Sources/Micshare/UI/Tokens.swift', build: buildSwift },
];

const check = process.argv.includes('--check');
const stale = [];

for (const target of targets) {
  const absolute = resolve(ROOT, target.path);
  const content = target.build();
  if (check) {
    let current = null;
    try {
      current = readFileSync(absolute, 'utf8');
    } catch {
      current = null;
    }
    if (current !== content) {
      stale.push(target.path);
    }
    continue;
  }
  mkdirSync(dirname(absolute), { recursive: true });
  writeFileSync(absolute, content, 'utf8');
  console.log(`gerado: ${target.path}`);
}

if (check) {
  if (stale.length > 0) {
    console.error('tokens desatualizados — rode: node packages/tokens/build-tokens.mjs');
    for (const path of stale) console.error(`  - ${path}`);
    process.exit(1);
  }
  console.log('tokens em dia');
}
