import { client } from '@api/client';

const TOKEN_KEY = 'orest.token';

// RealWorld endpoints use a custom `Token <jwt>` scheme, documented as an
// apiKey in the Authorization header. Registry endpoints use the standard
// `Bearer <jwt>` scheme, documented as an HTTP bearer scheme. The generated
// client already wraps `bearer` values, so only the custom scheme needs the
// prefix here.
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
  auth: (auth) => {
    const token = tokenStore.get();
    if (!token) return undefined;
    return auth.scheme ? token : `${AUTH_SCHEME} ${token}`;
  },
});
