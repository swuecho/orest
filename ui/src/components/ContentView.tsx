import { useMemo, useState } from 'react';
import { SegmentedControl } from '../design-system';
import { CodeEditor } from './CodeEditor';
import { JsonTree } from './JsonTree';

function parseJson(value: string): { ok: true; value: unknown } | { ok: false } {
  try {
    return { ok: true, value: JSON.parse(value) };
  } catch {
    return { ok: false };
  }
}

/**
 * Renders a version's content. Valid JSON gets a Tree/Source toggle; everything
 * else is a read-only, syntax-highlighted editor.
 */
export function ContentView({ content, format }: { content: string; format: string }) {
  const parsed = useMemo(() => (format === 'json' ? parseJson(content) : null), [content, format]);
  const [mode, setMode] = useState<'tree' | 'source'>('tree');

  if (!parsed || !parsed.ok) {
    return <CodeEditor value={content} format={format} readOnly minHeight="8rem" />;
  }

  return (
    <div className="content-view">
      <SegmentedControl
        value={mode}
        onChange={setMode}
        ariaLabel="Content view"
        options={[
          { value: 'tree', label: 'Tree' },
          { value: 'source', label: 'Source' },
        ]}
      />
      {mode === 'tree' ? (
        <JsonTree value={parsed.value} />
      ) : (
        <CodeEditor value={content} format={format} readOnly minHeight="8rem" />
      )}
    </div>
  );
}
