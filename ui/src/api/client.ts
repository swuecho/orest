import { client } from '@api/client';

const TOKEN_KEY = 'orest.token';

// The server's security scheme is a non-standard `apiKey` in the Authorization
// header whose value is the complete `Token <jwt>`, not a bearer token. The
// generated client passes an `apiKey` auth value through unchanged, so the raw
// JWT must be prefixed here.
const AUTH_SCHEME = 'Token';

export const tokenStore = {
  get: (): string | undefined => localStorage.getItem(TOKEN_KEY) ?? undefined,
  set: (token: string) => localStorage.setItem(TOKEN_KEY, token),
  clear: () => localStorage.removeItem(TOKEN_KEY),
};

// In development Vite proxies `/api` to the local server, so an empty base URL
// keeps every request same-origin. For a deployed build set VITE_API_BASE_URL.
client.setConfig({
  baseUrl: import.meta.env.VITE_API_BASE_URL ?? '',
  auth: () => {
    const token = tokenStore.get();
    return token ? `${AUTH_SCHEME} ${token}` : undefined;
  },
});
