import type { ErrorMessage } from '@api';

/**
 * The API's machine-readable [`code`] for an error, or `undefined` when the failure was
 * a transport error or an unexpected shape. Prefer switching on this over matching the
 * human-readable message.
 */
export function apiErrorCode(error: unknown): ErrorMessage['code'] | undefined {
  if (error && typeof error === 'object' && 'code' in error) {
    const code = (error as { code?: unknown }).code;
    if (typeof code === 'string') return code as ErrorMessage['code'];
  }
  return undefined;
}

/** Turns the API's `{ error, code, details? }` body into one readable message. */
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

/** A failed API call, carrying the server-provided message and machine-readable code. */
export class ApiError extends Error {
  /** The API's stable error code, absent for a transport failure. */
  readonly code: ErrorMessage['code'] | undefined;

  constructor(readonly payload?: unknown) {
    super(apiErrorMessage(payload));
    this.name = 'ApiError';
    this.code = apiErrorCode(payload);
  }
}
