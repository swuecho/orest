import type { ErrorMessage } from '@api';

/** Turns the API's `{ error, details? }` body into one readable message. */
export function apiErrorMessage(error: unknown): string {
  if (error && typeof error === 'object' && 'error' in error) {
    const candidate = error as ErrorMessage;
    if (typeof candidate.error === 'string') {
      const details = candidate.details ?? [];
      if (details.length > 0) {
        const fields = details.map((detail) => `${detail.field} ${detail.message}`);
        return [candidate.error, ...fields].join(': ');
      }
      return candidate.error;
    }
  }
  return 'Unexpected request error';
}
