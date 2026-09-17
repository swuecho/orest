import { useMemo } from 'react';
import { diffLines } from '../lib/diff';

type VersionDiffProps = {
  /** Content of the version before the one being viewed; omitted for the first version. */
  before: string | undefined;
  after: string;
};

/**
 * A read-only line diff from the previous version to the selected one.
 *
 * Uses plain text, so it works for every format without a structured differ. Large
 * inputs are refused rather than rendered slowly.
 */
export function VersionDiff({ before, after }: VersionDiffProps) {
  const lines = useMemo(() => diffLines(before ?? '', after), [before, after]);

  if (!lines) {
    return <p className="ds-muted ds-small">This content is too large to diff inline.</p>;
  }
  if (!lines.some((line) => line.kind !== 'same')) {
    return <p className="ds-muted ds-small">No changes from the previous version.</p>;
  }

  return (
    <pre className="version-diff" aria-label="Changes from the previous version">
      {lines.map((line, index) => (
        <span key={index} className={`version-diff__line version-diff__line--${line.kind}`}>
          {line.kind === 'added' ? '+' : line.kind === 'removed' ? '-' : ' '}
          {line.text}
        </span>
      ))}
    </pre>
  );
}
