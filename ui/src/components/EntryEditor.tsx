import { useEffect, useMemo, useState } from 'react';
import { parseDocument } from 'yaml';
import { Badge, Button, Cluster, TextField, cx } from '../design-system';
import { CodeEditor } from './CodeEditor';

const placeholderPattern = /\{\{\s*([A-Za-z0-9_.-]+)\s*\}\}|\{\s*([A-Za-z0-9_.-]+)\s*\}/g;

/** Placeholder names used by both `{{name}}` and `{name}` syntax, in document order. */
export function placeholdersOf(content: string): string[] {
  const names = new Set<string>();
  for (const match of content.matchAll(placeholderPattern)) {
    const name = match[1] ?? match[2];
    if (name) names.add(name);
  }
  return [...names];
}

/** Substitutes provided values; unknown placeholders are left as written. */
export function renderTemplate(content: string, values: Record<string, string>): string {
  return content.replace(placeholderPattern, (whole, braced, single) => {
    const name: string = braced ?? single;
    const value = values[name];
    return value === undefined || value === '' ? whole : value;
  });
}

function sampleValue(name: string): string {
  const lower = name.toLowerCase();
  if (lower.includes('email')) return 'ada@example.com';
  if (lower.includes('name')) return 'Ada Lovelace';
  if (lower.includes('amount') || lower.includes('price')) return '$1,250.00';
  if (lower.includes('number') || lower.includes('id')) return 'INV-1042';
  if (lower.includes('due')) return '2026-10-01';
  if (lower.includes('date')) return '2026-09-12';
  if (lower.includes('url') || lower.includes('link')) return 'https://example.com/portal';
  if (lower.includes('customer') || lower.includes('company')) return 'Acme Corp';
  if (lower.includes('version')) return '1.4.0';
  if (lower.includes('highlight')) return 'Faster search';
  if (lower.includes('fix')) return 'Resolved a login redirect loop';
  return `‹${name}›`;
}

type Status = { tone: 'valid' | 'invalid' | 'plain'; message: string };

function analyze(content: string, format: string): Status {
  if (format === 'json') {
    try {
      JSON.parse(content);
      return { tone: 'valid', message: 'Valid JSON' };
    } catch {
      return { tone: 'invalid', message: 'Invalid JSON' };
    }
  }
  if (format === 'yaml') {
    const document = parseDocument(content, { prettyErrors: true });
    const count = document.errors.length;
    if (count === 0) return { tone: 'valid', message: 'Valid YAML' };
    return { tone: 'invalid', message: `${count} YAML error${count === 1 ? '' : 's'}` };
  }
  return { tone: 'plain', message: format === 'markdown' ? 'Markdown' : 'Plain text' };
}

function formatJson(content: string): string | null {
  try {
    return JSON.stringify(JSON.parse(content), null, 2);
  } catch {
    return null;
  }
}

export type EntryEditorProps = {
  value: string;
  onChange: (value: string) => void;
  format: string;
  minHeight?: string;
  readOnly?: boolean;
};

/**
 * The registry content editor. It adapts to the entry's format: JSON and YAML are
 * highlighted and validated, JSON can be formatted, and any content with
 * placeholders gets a variables panel with a live preview.
 */
export function EntryEditor({
  value,
  onChange,
  format,
  minHeight = '18rem',
  readOnly = false,
}: EntryEditorProps) {
  const [showPreview, setShowPreview] = useState(false);
  const [values, setValues] = useState<Record<string, string>>({});

  const status = useMemo(() => analyze(value, format), [value, format]);
  const names = useMemo(() => placeholdersOf(value), [value]);

  // Seed sample values for placeholders as they appear.
  useEffect(() => {
    setValues((current) => {
      let changed = false;
      const next = { ...current };
      for (const name of names) {
        if (!(name in next)) {
          next[name] = sampleValue(name);
          changed = true;
        }
      }
      return changed ? next : current;
    });
  }, [names]);

  const rendered = useMemo(() => renderTemplate(value, values), [value, values]);
  const lineCount = value.length === 0 ? 1 : value.split('\n').length;

  return (
    <div className="entry-editor">
      <CodeEditor
        value={value}
        onChange={onChange}
        format={format}
        readOnly={readOnly}
        minHeight={minHeight}
        ariaLabel="Content"
      />

      <div className="entry-editor__status">
        <Cluster gap={3}>
          <span className={cx('entry-editor__badge', `entry-editor__badge--${status.tone}`)}>
            {status.message}
          </span>
          <span className="ds-muted ds-small">
            {value.length} chars · {lineCount} lines
          </span>
        </Cluster>
        {format === 'json' && !readOnly ? (
          <Button
            size="sm"
            variant="secondary"
            disabled={status.tone !== 'valid'}
            onClick={() => {
              const formatted = formatJson(value);
              if (formatted !== null) onChange(formatted);
            }}
          >
            Format
          </Button>
        ) : null}
      </div>

      {names.length > 0 ? (
        <div className="entry-editor__template">
          <div className="entry-editor__template-bar">
            <Cluster gap={2}>
              <Badge tone="accent">Template</Badge>
              <span className="ds-muted ds-small">
                {names.length} placeholder{names.length === 1 ? '' : 's'}
              </span>
            </Cluster>
            <Button size="sm" variant="ghost" onClick={() => setShowPreview((open) => !open)}>
              {showPreview ? 'Hide preview' : 'Preview'}
            </Button>
          </div>
          {showPreview ? (
            <div className="entry-editor__preview">
              <div className="entry-editor__vars">
                {names.map((name) => (
                  <TextField
                    key={name}
                    label={name}
                    value={values[name] ?? ''}
                    onChange={(event) =>
                      setValues((current) => ({ ...current, [name]: event.target.value }))
                    }
                  />
                ))}
              </div>
              <pre className="ds-code entry-editor__rendered">{rendered}</pre>
            </div>
          ) : null}
        </div>
      ) : null}
    </div>
  );
}
