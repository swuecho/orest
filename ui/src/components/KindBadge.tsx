import { Badge } from '../design-system';

const tones: Record<string, 'success' | 'info' | 'warning' | 'neutral'> = {
  config: 'success',
  template: 'info',
  prompt: 'warning',
};

export function KindBadge({ kind }: { kind: string }) {
  return <Badge tone={tones[kind] ?? 'neutral'}>{kind}</Badge>;
}
