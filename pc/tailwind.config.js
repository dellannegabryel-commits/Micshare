/** @type {import('tailwindcss').Config} */
export default {
  content: [
    './index.html',
    './src/**/*.{js,ts,jsx,tsx}',
  ],
  theme: {
    extend: {
      colors: {
        // Cores vindas do design system (packages/tokens/dist/tokens.css).
        // A fonte é `packages/tokens/tokens.json` — não edite aqui.
        ms: {
          bg: 'var(--ms-bg)',
          deep: 'var(--ms-bg-deep)',
          surface: 'var(--ms-surface)',
          raised: 'var(--ms-surface-raised)',
          sunken: 'var(--ms-surface-sunken)',
          line: 'var(--ms-border)',
          'line-strong': 'var(--ms-border-strong)',
          text: 'var(--ms-text)',
          dim: 'var(--ms-text-dim)',
          faint: 'var(--ms-text-faint)',
          copper: 'var(--ms-copper)',
          'copper-ink': 'var(--ms-copper-ink)',
          sage: 'var(--ms-sage)',
          'sage-ink': 'var(--ms-sage-ink)',
          alert: 'var(--ms-red)',
          'alert-ink': 'var(--ms-red-ink)',
          scrim: 'var(--ms-scrim)',
        },
      },
      fontFamily: {
        sans: ['var(--ms-font-sans)'],
        mono: ['var(--ms-font-mono)'],
      },
      borderRadius: {
        hair: '3px',
        control: '6px',
        panel: '10px',
        sheet: '14px',
      },
      transitionTimingFunction: {
        studio: 'cubic-bezier(0.2, 0, 0, 1)',
      },
    },
  },
  plugins: [],
}
