import { useCallback, useRef } from 'react';
import {
  useBeforeUnload,
  useBlocker,
  type Blocker,
  type BlockerFunction,
} from 'react-router-dom';

/**
 * Guards against losing unsaved edits.
 *
 * `useBlocker` (in-app navigation) and `useBeforeUnload` (refresh/close) only
 * prevent leaving; the caller renders its own confirmation dialog from
 * `blocker.state === 'blocked'`. Call `allow()` immediately before a programmatic
 * navigation that should bypass the guard (for example, after deleting the
 * record the edits belonged to).
 */
export function useUnsavedChanges(when: boolean): {
  blocker: Blocker;
  allow: () => void;
} {
  const allowRef = useRef(false);

  const shouldBlock = useCallback<BlockerFunction>(
    () => when && !allowRef.current,
    [when],
  );

  const beforeUnload = useCallback(
    (event: BeforeUnloadEvent) => {
      if (!when || allowRef.current) return;
      event.preventDefault();
      event.returnValue = '';
    },
    [when],
  );

  const blocker = useBlocker(shouldBlock);
  useBeforeUnload(beforeUnload);

  const allow = useCallback(() => {
    allowRef.current = true;
  }, []);

  return { blocker, allow };
}
