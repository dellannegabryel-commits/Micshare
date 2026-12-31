import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';
import path from 'path';

export default defineConfig({
  plugins: [react()],
  resolve: {
    alias: {
      '@': path.resolve(__dirname, './src'),
    },
  },
  build: {
    target: 'es2020',
    minify: 'esbuild',
  },
  server: {
    port: 1420,
    strictPort: true,
    fs: {
      // O CSS do design system vive em `packages/tokens/dist` — fora da raiz
      // do app. O build resolve; o dev server precisa da permissão.
      allow: ['..'],
    },
  },
});