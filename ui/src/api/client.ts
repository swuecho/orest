import { client } from '@api/client';

const TOKEN_KEY = 'orest.token';

export const tokenStore = {
  get: (): string | undefined => localStorage.getItem(TOKEN_KEY) ?? undefined,
  set: (token: string) => localStorage.setItem(TOKEN_KEY, token),
  clear: () => localStorage.removeItem(TOKEN_KEY),
};

/**
 * Called when an authenticated request is rejected with 401. The auth provider
 * registers it, so this module stays framework-free; flipping to anonymous is enough
 * for `RequireAuth` to redirect to `/login`.
 */
let unauthorizedHandler: (() => void) | undefined;

export function setUnauthorizedHandler(handler: (() => void) | undefined): void {
  unauthorizedHandler = handler;
}

// Every endpoint documents the standard `Authorization: Bearer <jwt>` scheme, so the
// generated client formats the header itself and only the raw token is returned here.
// In development Vite proxies `/api` to the local server, so an empty base URL keeps
// every request same-origin. For a deployed build set VITE_API_BASE_URL.
client.setConfig({
  baseUrl: import.meta.env.VITE_API_BASE_URL ?? '',
  auth: () => tokenStore.get(),
});

// A token that expires mid-session must not leave the user on a broken page. Clear it
// and notify the auth provider; act only when a token was actually sent, so a failed
// sign-in is left to the login form's inline error.
client.interceptors.response.use((response) => {
  if (response.status === 401 && tokenStore.get()) {
    tokenStore.clear();
    unauthorizedHandler?.();
  }
  return response;
});
