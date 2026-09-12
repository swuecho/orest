/** Locale-aware date and time, e.g. "9/12/2026, 3:04:22 PM". */
export function formatDateTime(value: string): string {
  return new Date(value).toLocaleString();
}
