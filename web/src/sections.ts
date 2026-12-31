/**
 * Render das tabelas e listas que vem de `data.ts`.
 *
 * O texto vive em um lugar so (o modulo de dados) para nao duplicar conteudo
 * entre o HTML e o TypeScript.
 */

import { COMPARE_ROWS, DRIVER_ROWS, FIREWALL_STEPS } from './data';

function requireEl(id: string): HTMLElement {
  const el = document.getElementById(id);
  if (el === null) {
    throw new Error(`elemento #${id} nao encontrado`);
  }
  return el;
}

function renderCompare(): void {
  const body = requireEl('cmp-body');
  body.innerHTML = COMPARE_ROWS.map(
    (row) => `
      <tr>
        <th scope="row">${row.label}</th>
        <td class="cmp__hl">${row.lan}</td>
        <td>${row.cloud}</td>
        <td>${row.bluetooth}</td>
      </tr>
    `,
  ).join('');
}

function renderMatrix(): void {
  const body = requireEl('matrix-body');
  body.innerHTML = DRIVER_ROWS.map(
    (row) => `
      <tr>
        <th scope="row">${row.os}</th>
        <td>${row.driver}</td>
        <td class="ms-data">${row.writeTo}</td>
        <td class="ms-data">${row.readFrom}</td>
      </tr>
      <tr class="matrix__note-row">
        <td colspan="4">
          <span class="status ${row.verified ? 'status--ok' : 'status--unknown'}">
            ${row.verified ? 'verificado neste ambiente' : 'não verificado neste ambiente'}
          </span>
          <span class="matrix__note">${row.note}</span>
        </td>
      </tr>
    `,
  ).join('');

  const foot = requireEl('matrix-foot');
  const unverified = DRIVER_ROWS.filter((row) => !row.verified).length;
  foot.textContent =
    unverified > 0
      ? `${unverified} de ${DRIVER_ROWS.length} combinações estão marcadas como não verificadas neste ambiente — o código do caminho de áudio existe, mas não foi exercitado aqui. O VB-Cable é donationware: o instalador só detecta e instrui, não embute o driver.`
      : 'Todas as combinações listadas foram verificadas neste ambiente.';
}

function renderFirewall(): void {
  const list = requireEl('fw-list');
  list.innerHTML = FIREWALL_STEPS.map(
    (step) => `
      <li class="fw__step">
        <p class="fw__index ms-data">${step.index}</p>
        <div class="fw__body">
          <p class="fw__title">${step.title}</p>
          <p class="fw__platform ms-data">${step.platform}</p>
          <p class="fw__text">${step.body}</p>
          ${
            step.command === undefined
              ? ''
              : `<pre class="fw__command ms-data">${step.command}</pre>`
          }
        </div>
      </li>
    `,
  ).join('');
}

export function initSections(): void {
  renderCompare();
  renderMatrix();
  renderFirewall();
}
