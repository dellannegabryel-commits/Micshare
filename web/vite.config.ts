import { defineConfig } from 'vite';

// A pagina do GitHub Pages e servida em subpath (/Micshare/), entao o bundle
// referencia os assets com caminho relativo em vez de absoluto.
export default defineConfig({
  base: './',
  build: {
    outDir: 'dist',
    emptyOutDir: true,
    target: 'es2022',
  },
});
