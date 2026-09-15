import { fileURLToPath } from 'node:url';
import react from '@vitejs/plugin-react';
import { defineConfig } from 'vite';

// The app consumes the single generated client in `client/src/generated`.
// In development, `/api` and `/health` are proxied to the local API so the
// browser sees one origin; in production set VITE_API_BASE_URL instead.
export default defineConfig({
  plugins: [react()],
  // The CodeMirror editor is code-split into its own on-demand chunk, which is
  // intentionally larger than the default warning threshold.
  build: {
    chunkSizeWarningLimit: 800,
  },
  resolve: {
    alias: [
      {
        find: '@api/client',
        replacement: fileURLToPath(
          new URL('../client/src/generated/client.gen.ts', import.meta.url),
        ),
      },
      {
        find: '@api/query',
        replacement: fileURLToPath(
          new URL('../client/src/generated/@tanstack/react-query.gen.ts', import.meta.url),
        ),
      },
      {
        find: '@api/zod',
        replacement: fileURLToPath(
          new URL('../client/src/generated/zod.gen.ts', import.meta.url),
        ),
      },
      {
        find: '@api/routes',
        replacement: fileURLToPath(
          new URL('../client/src/generated/routes.gen.ts', import.meta.url),
        ),
      },
      {
        find: '@api',
        replacement: fileURLToPath(new URL('../client/src/generated/index.ts', import.meta.url)),
      },
    ],
  },
  server: {
    port: 5173,
    fs: { allow: ['..'] },
    proxy: {
      '/api': 'http://localhost:8080',
      '/health': 'http://localhost:8080',
    },
  },
});
