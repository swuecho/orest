export type DiffLine = { kind: 'same' | 'added' | 'removed'; text: string };

// A longest-common-subsequence table costs (n+1)×(m+1) integers. Cap it so a huge
// registry entry cannot freeze the tab; callers fall back to a plain preview.
const MAX_CELLS = 1_000_000;

/**
 * A line diff between two texts.
 *
 * Returns `null` when the inputs are too large to diff cheaply. An empty side counts
 * as zero lines, so a first version reads as all additions rather than one empty line.
 */
export function diffLines(before: string, after: string): DiffLine[] | null {
  const a = before === '' ? [] : before.split('\n');
  const b = after === '' ? [] : after.split('\n');
  const n = a.length;
  const m = b.length;
  if ((n + 1) * (m + 1) > MAX_CELLS) return null;

  const lcs: number[][] = Array.from({ length: n + 1 }, () => new Array<number>(m + 1).fill(0));
  for (let i = n - 1; i >= 0; i--) {
    for (let j = m - 1; j >= 0; j--) {
      lcs[i][j] = a[i] === b[j] ? lcs[i + 1][j + 1] + 1 : Math.max(lcs[i + 1][j], lcs[i][j + 1]);
    }
  }

  const lines: DiffLine[] = [];
  let i = 0;
  let j = 0;
  while (i < n && j < m) {
    if (a[i] === b[j]) {
      lines.push({ kind: 'same', text: a[i] });
      i++;
      j++;
    } else if (lcs[i + 1][j] >= lcs[i][j + 1]) {
      lines.push({ kind: 'removed', text: a[i] });
      i++;
    } else {
      lines.push({ kind: 'added', text: b[j] });
      j++;
    }
  }
  while (i < n) lines.push({ kind: 'removed', text: a[i++] });
  while (j < m) lines.push({ kind: 'added', text: b[j++] });
  return lines;
}
