/**
 * Diagrama de sinal — 4 etapas, SVG inline (sem lib externa).
 *
 * O SVG vive no `index.html`; este modulo so liga a etapa clicada ao painel
 * de detalhe e destaca o trecho correspondente do fluxo.
 */

import { PIPELINE_STAGES } from './data';

export interface DiagramOptions {
  readonly svgEl: SVGSVGElement;
  readonly panelEl: HTMLElement;
}

export function initDiagram(options: DiagramOptions): void {
  const groups = Array.from(options.svgEl.querySelectorAll<SVGGElement>('[data-stage]'));

  const select = (stageId: string): void => {
    for (const group of groups) {
      group.classList.toggle('is-active', group.dataset.stage === stageId);
      group.setAttribute('aria-pressed', group.dataset.stage === stageId ? 'true' : 'false');
    }
    const stage = PIPELINE_STAGES.find((item) => item.id === stageId);
    if (stage === undefined) {
      return;
    }
    const chips = stage.data
      .map((item) => `<li class="chip chip--mono ms-data">${item}</li>`)
      .join('');
    options.panelEl.innerHTML = `
      <div class="diagram__panel-head">
        <p class="diagram__panel-index ms-data">${stage.index}</p>
        <h3 class="diagram__panel-title">${stage.title}</h3>
        <p class="diagram__panel-where ms-data">${stage.where}</p>
      </div>
      <ul class="chip-row">${chips}</ul>
      <p class="diagram__panel-detail">${stage.detail}</p>
    `;
  };

  for (const group of groups) {
    const stageId = group.dataset.stage;
    if (stageId === undefined) {
      continue;
    }
    group.classList.add('stage');
    group.setAttribute('tabindex', '0');
    group.setAttribute('role', 'button');
    group.setAttribute('aria-pressed', 'false');
    group.addEventListener('click', () => {
      select(stageId);
    });
    group.addEventListener('keydown', (event: KeyboardEvent) => {
      if (event.key === 'Enter' || event.key === ' ') {
        event.preventDefault();
        select(stageId);
      }
    });
  }

  const first = PIPELINE_STAGES[0];
  if (first !== undefined) {
    select(first.id);
  }
}
