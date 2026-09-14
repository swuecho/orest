import { useCallback } from 'react';
import { useToast } from '../design-system';
import { apiErrorMessage } from './errors';
import type { ApiResult, Ok } from './result';

/**
 * Runs a generated-client request and reports a failure as an error toast.
 *
 * Returns `{ data }` on success or `undefined` after toasting, so a caller keeps using
 * `result.data` and only needs `if (!result) return;` instead of repeating the
 * `if (!result.data) { toast.error(apiErrorMessage(result.error)); return; }` block.
 */
export function useApi() {
  const toast = useToast();
  return useCallback(
    async <T,>(action: Promise<ApiResult<T>>, title?: string): Promise<Ok<T> | undefined> => {
      const result = await action;
      if (result.data !== undefined) return { data: result.data };
      toast.error(apiErrorMessage(result.error), title);
      return undefined;
    },
    [toast],
  );
}
