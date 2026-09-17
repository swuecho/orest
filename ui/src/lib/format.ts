/** Unambiguous, locale-aware date and time with an explicit time zone. */
export function formatDateTime(value: string): string {
  return new Intl.DateTimeFormat(undefined, {
    day: '2-digit',
    month: 'short',
    year: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
    timeZoneName: 'short',
  }).format(new Date(value));
}

export function formatDate(value: string): string {
  return new Intl.DateTimeFormat(undefined, {
    day: '2-digit',
    month: 'short',
    year: 'numeric',
  }).format(new Date(value));
}

const relativeFormat = new Intl.RelativeTimeFormat(undefined, { numeric: 'auto' });

/**
 * Relative time for recent values ("3 hours ago"), falling back to the absolute date
 * beyond a week so long histories stay scannable. Pair with [formatDateTime] as a title.
 */
export function formatRelative(value: string, now: number = Date.now()): string {
  const time = new Date(value).getTime();
  if (Number.isNaN(time)) return '';
  const seconds = Math.round((time - now) / 1000);
  const magnitude = Math.abs(seconds);
  if (magnitude < 45) return relativeFormat.format(seconds, 'second');
  if (magnitude < 3600) return relativeFormat.format(Math.round(seconds / 60), 'minute');
  if (magnitude < 86400) return relativeFormat.format(Math.round(seconds / 3600), 'hour');
  if (magnitude < 604800) return relativeFormat.format(Math.round(seconds / 86400), 'day');
  return formatDate(value);
}
