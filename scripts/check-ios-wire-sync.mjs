#!/usr/bin/env node
/**
 * Guarda de sincronia do wire format do iOS.
 *
 * `ios/Sources/Micshare/Protocol/*` (app) e `ios/wire-tests/Sources/MicshareWire/*`
 * (pacote testável no Linux) são cópias byte-idênticas por decisão do projeto:
 * o `wire-tests` não pode importar AVFoundation/Network. Nada no build garante
 * que elas continuem iguais — este script garante.
 *
 * Sai não-zero se qualquer arquivo compartilhado divergir (inclusive se uma
 * cópia for deletada). Roda no CI junto do `swift test`.
 */
import { readFileSync, existsSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';

const here = dirname(fileURLToPath(import.meta.url));
const repo = join(here, '..');
const app = join(repo, 'ios/Sources/Micshare/Protocol');
const wire = join(repo, 'ios/wire-tests/Sources/MicshareWire');

// Arquivos que DEVEM ser idênticos (mesmo byte, mesmo comentário).
const compartilhados = [
  'Protocol.swift',
  'AudioFrame.swift',
  'ControlMessage.swift',
  'Discovery.swift',
  'OpusPacket.swift',
];

/** O header do pacote difere só pelo nome do módulo/destinatário. */
function normaliza(texto) {
  return texto
    .replace(/^\/\/\/ Mensagens do canal de controle.*$/m, '')
    .replace(/MicshareWire/g, 'Micshare')
    .trimEnd();
}

let divergiu = 0;
for (const nome of compartilhados) {
  const a = join(app, nome);
  const b = join(wire, nome);
  if (!existsSync(a) || !existsSync(b)) {
    console.error(`faltando: ${existsSync(a) ? b : a}`);
    divergiu += 1;
    continue;
  }
  const [esq, dir] = [readFileSync(a, 'utf8'), readFileSync(b, 'utf8')].map(normaliza);
  if (esq !== dir) {
    console.error(`divergente: ${nome} — as duas cópias do wire format precisam mudar juntas`);
    divergiu += 1;
  } else {
    console.log(`ok: ${nome}`);
  }
}

if (divergiu > 0) {
  console.error(`${divergiu} arquivo(s) do wire iOS fora de sincronia`);
  process.exit(1);
}
