import { QueryClient } from '@tanstack/react-query';
import { apiErrorCode } from './errors';

/**
 * The shared TanStack Query client for every generated hook.
 *
 * The generated SDK is configured with `throwOnError`, so a failed request rejects with
 * the parsed JSON error body for an HTTP error status, and with an `Error` for a
 * transport failure. A documented error carries a stable `code`; only transport failures
 * (no code) and `unavailable` (503) are retried, because retrying a 4xx only delays the
 * error UI.
 */
export const queryClient = new QueryClient({
  defaultOptions: {
    queries: {
      retry: (failureCount, error) => {
        const code = apiErrorCode(error);
        const retryable = code === undefined || code === 'unavailable';
        return retryable && failureCount < 2;
      },
      staleTime: 30_000,
      refetchOnWindowFocus: false,
    },
  },
});
