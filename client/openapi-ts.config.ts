import { defineConfig } from '@hey-api/openapi-ts';

export default defineConfig({
  input: '../openapi.json',
  output: './src/generated',
  plugins: [
    '@hey-api/typescript',
    '@hey-api/client-fetch',
    '@hey-api/sdk',
    // Runtime validators: the UI validates every response at the edge, so a
    // contract drift fails in development instead of surfacing as a blank page.
    'zod',
    // Typed query/mutation hooks over the same SDK, so pages stop hand-rolling
    // useEffect + useState loading/error plumbing.
    '@tanstack/react-query',
  ],
});
