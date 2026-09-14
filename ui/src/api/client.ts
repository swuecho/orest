import { client } from '@api/client';

const TOKEN_KEY = 'orest.token';

export const tokenStore = {
  get: (): string | undefined => localStorage.getItem(TOKEN_KEY) ?? undefined,
  set: (token: string) => localStorage.setItem(TOKEN_KEY, token),
  clear: () => localStorage.removeItem(TOKEN_KEY),
};

// Every endpoint documents the standard `Authorization: Bearer <jwt>` scheme, so the
// generated client formats the header itself and only the raw token is returned here.
// In development Vite proxies `/api` to the local server, so an empty base URL keeps
// every request same-origin. For a deployed build set VITE_API_BASE_URL.
client.setConfig({
  baseUrl: import.meta.env.VITE_API_BASE_URL ?? '',
  auth: () => tokenStore.get(),
});
