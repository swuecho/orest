import { apiErrorMessage } from './errors';

/** The shape returned by every generated-client operation. */
export type ApiResult<T> = { data?: T; error?: unknown };

/** A successful result whose data is present, so callers keep using `result.data`. */
export type Ok<T> = { data: T };

/** A failed API call, carrying the server-provided message. */
export class ApiError extends Error {
  constructor(readonly payload?: unknown) {
    super(apiErrorMessage(payload));
    this.name = 'ApiError';
  }
}

/** Unwraps the data of a generated-client result, or throws an [ApiError]. */
export function unwrap<T>(result: ApiResult<T>): T {
  if (result.data !== undefined) return result.data;
  throw new ApiError(result.error);
}

/** Narrows a result to a successful one, or `undefined` without side effects. */
export function ok<T>(result: ApiResult<T>): Ok<T> | undefined {
  return result.data !== undefined ? { data: result.data } : undefined;
}
