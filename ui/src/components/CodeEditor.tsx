import { useEffect, useMemo, useRef } from 'react';
import { basicSetup } from 'codemirror';
import { Compartment, EditorState, RangeSetBuilder, type Extension } from '@codemirror/state';
import {
  Decoration,
  EditorView,
  ViewPlugin,
  keymap,
  type DecorationSet,
  type ViewUpdate,
} from '@codemirror/view';
import { indentWithTab } from '@codemirror/commands';
import { HighlightStyle, syntaxHighlighting } from '@codemirror/language';
import { linter, lintGutter, type Diagnostic } from '@codemirror/lint';
import { tags as highlightTags } from '@lezer/highlight';
import { json, jsonParseLinter } from '@codemirror/lang-json';
import { yaml } from '@codemirror/lang-yaml';
import { markdown } from '@codemirror/lang-markdown';
import { parseDocument } from 'yaml';

/** CodeMirror theme built entirely from design-system tokens. */
const editorTheme = EditorView.theme({
  '&': {
    color: 'var(--color-text)',
    backgroundColor: 'var(--color-surface)',
    fontSize: 'var(--text-sm)',
  },
  '&.cm-focused': { outline: 'none' },
  '.cm-scroller': {
    fontFamily: 'var(--font-mono)',
    lineHeight: 'var(--leading-normal)',
  },
  '.cm-content': { padding: 'var(--space-3) 0' },
  '.cm-gutters': {
    backgroundColor: 'var(--color-surface-muted)',
    color: 'var(--color-text-subtle)',
    border: 'none',
  },
  '.cm-activeLine': {
    backgroundColor: 'color-mix(in srgb, var(--color-accent) 6%, transparent)',
  },
  '.cm-activeLineGutter': {
    backgroundColor: 'color-mix(in srgb, var(--color-accent) 9%, transparent)',
  },
  '.cm-cursor, .cm-dropCursor': { borderLeftColor: 'var(--color-accent)' },
  '&.cm-focused .cm-selectionBackground, .cm-selectionBackground, .cm-content ::selection':
    { backgroundColor: 'var(--color-accent-soft)' },
  '.cm-selectionMatch': {
    backgroundColor: 'color-mix(in srgb, var(--color-accent) 14%, transparent)',
  },
  '.cm-panels': {
    backgroundColor: 'var(--color-surface-muted)',
    color: 'var(--color-text)',
  },
  '.cm-tooltip': {
    border: '1px solid var(--color-border)',
    backgroundColor: 'var(--color-surface)',
  },
  '.cm-tooltip-autocomplete > ul > li[aria-selected]': {
    backgroundColor: 'var(--color-accent-soft)',
    color: 'var(--color-accent-soft-text)',
  },
  '.cm-diagnostic-error': { borderLeftColor: 'var(--color-danger)' },
  '.cm-lintRange-error': {
    backgroundImage: 'none',
    borderBottom: '1px wavy var(--color-danger)',
  },
});

const highlightStyle = HighlightStyle.define([
  { tag: highlightTags.comment, color: 'var(--syntax-comment)', fontStyle: 'italic' },
  { tag: highlightTags.keyword, color: 'var(--syntax-keyword)' },
  { tag: [highlightTags.string, highlightTags.special(highlightTags.string)], color: 'var(--syntax-string)' },
  { tag: [highlightTags.number, highlightTags.bool, highlightTags.null], color: 'var(--syntax-number)' },
  { tag: [highlightTags.propertyName, highlightTags.attributeName], color: 'var(--syntax-property)' },
  { tag: [highlightTags.typeName, highlightTags.className], color: 'var(--syntax-type)' },
  {
    tag: [highlightTags.punctuation, highlightTags.bracket, highlightTags.separator],
    color: 'var(--syntax-punctuation)',
  },
  { tag: highlightTags.heading, color: 'var(--syntax-property)', fontWeight: '600' },
  { tag: highlightTags.strong, fontWeight: '700' },
  { tag: highlightTags.emphasis, fontStyle: 'italic' },
  { tag: highlightTags.link, color: 'var(--color-accent)', textDecoration: 'underline' },
  { tag: highlightTags.invalid, color: 'var(--syntax-invalid)' },
]);

const placeholderMark = Decoration.mark({ class: 'cm-template-placeholder' });
const placeholderPattern = /\{\{\s*[A-Za-z0-9_.-]+\s*\}\}|\{\s*[A-Za-z0-9_.-]+\s*\}/g;

function placeholderDecorations(view: EditorView): DecorationSet {
  const builder = new RangeSetBuilder<Decoration>();
  for (const { from, to } of view.visibleRanges) {
    const text = view.state.doc.sliceString(from, to);
    for (const match of text.matchAll(placeholderPattern)) {
      const start = from + (match.index ?? 0);
      builder.add(start, start + match[0].length, placeholderMark);
    }
  }
  return builder.finish();
}

/** Highlights `{{name}}` and `{name}` placeholders in template content. */
const templateHighlighting = ViewPlugin.fromClass(
  class {
    decorations: DecorationSet;
    constructor(view: EditorView) {
      this.decorations = placeholderDecorations(view);
    }
    update(update: ViewUpdate) {
      if (update.docChanged || update.viewportChanged) {
        this.decorations = placeholderDecorations(update.view);
      }
    }
  },
  { decorations: (plugin) => plugin.decorations },
);

function yamlLinter(view: EditorView): Diagnostic[] {
  const document = parseDocument(view.state.doc.toString(), { prettyErrors: true });
  return document.errors.map((error) => {
    const [from, to] = error.pos;
    return { from, to: Math.max(to, from), severity: 'error', message: error.message };
  });
}

function languageExtension(format: string): Extension {
  switch (format) {
    case 'json':
      return [json(), linter(jsonParseLinter())];
    case 'yaml':
      return [yaml(), linter(yamlLinter)];
    case 'markdown':
      return markdown();
    case 'template':
    case 'text':
    default:
      return templateHighlighting;
  }
}

export type CodeEditorProps = {
  value: string;
  onChange?: (value: string) => void;
  format?: string;
  readOnly?: boolean;
  minHeight?: string;
  ariaLabel?: string;
};

/**
 * A CodeMirror 6 editor themed with the design system. The language, linter, and
 * read-only state live in compartments so they can change without rebuilding the
 * editor, and the value stays controlled from React.
 */
export function CodeEditor({
  value,
  onChange,
  format = 'text',
  readOnly = false,
  minHeight = '18rem',
  ariaLabel,
}: CodeEditorProps) {
  const host = useRef<HTMLDivElement>(null);
  const view = useRef<EditorView | null>(null);
  const onChangeRef = useRef(onChange);
  onChangeRef.current = onChange;

  const compartments = useMemo(
    () => ({ language: new Compartment(), readOnly: new Compartment() }),
    [],
  );

  useEffect(() => {
    if (!host.current) return;
    const state = EditorState.create({
      doc: value,
      extensions: [
        basicSetup,
        keymap.of([indentWithTab]),
        EditorView.lineWrapping,
        editorTheme,
        syntaxHighlighting(highlightStyle),
        lintGutter(),
        compartments.language.of(languageExtension(format)),
        compartments.readOnly.of([
          EditorState.readOnly.of(readOnly),
          EditorView.editable.of(!readOnly),
        ]),
        EditorView.contentAttributes.of(ariaLabel ? { 'aria-label': ariaLabel } : {}),
        EditorView.updateListener.of((update) => {
          if (update.docChanged) onChangeRef.current?.(update.state.doc.toString());
        }),
      ],
    });
    const instance = new EditorView({ state, parent: host.current });
    view.current = instance;
    return () => {
      instance.destroy();
      view.current = null;
    };
    // The editor is created once; value, format, and read-only are synced below.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  useEffect(() => {
    const instance = view.current;
    if (!instance) return;
    if (instance.state.doc.toString() !== value) {
      instance.dispatch({
        changes: { from: 0, to: instance.state.doc.length, insert: value },
      });
    }
  }, [value]);

  // The editor can be mounted inside a hidden tab, so remeasure whenever the host
  // regains a size; otherwise CodeMirror keeps the zero-size viewport it measured.
  useEffect(() => {
    const element = host.current;
    if (!element) return;
    const observer = new ResizeObserver(() => view.current?.requestMeasure());
    observer.observe(element);
    return () => observer.disconnect();
  }, []);

  useEffect(() => {
    view.current?.dispatch({
      effects: compartments.language.reconfigure(languageExtension(format)),
    });
  }, [format, compartments]);

  useEffect(() => {
    view.current?.dispatch({
      effects: compartments.readOnly.reconfigure([
        EditorState.readOnly.of(readOnly),
        EditorView.editable.of(!readOnly),
      ]),
    });
  }, [readOnly, compartments]);

  return <div ref={host} className="ds-editor" style={{ minHeight }} />;
}
