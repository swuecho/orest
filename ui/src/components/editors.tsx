import { Suspense, lazy } from 'react';
import { Spinner } from '../design-system';
import type { EntryEditorProps } from './EntryEditor';

/*
 * The editor stack (CodeMirror plus the JSON, YAML, and Markdown languages) is
 * the largest dependency in the app. It is loaded on demand so the entries list
 * and auth screens stay small; only a page that renders an editor pulls it in.
 */

const EntryEditorImpl = lazy(() =>
  import('./EntryEditor').then((module) => ({ default: module.EntryEditor })),
);

const ContentViewImpl = lazy(() =>
  import('./ContentView').then((module) => ({ default: module.ContentView })),
);

function Loading({ minHeight }: { minHeight: string }) {
  return (
    <div className="editor-loading editor-loading--skeleton" style={{ minHeight }} role="status" aria-live="polite">
      <Spinner />
      <span>Loading editor…</span>
    </div>
  );
}

export function EntryEditor({ minHeight, ...props }: EntryEditorProps) {
  return (
    <Suspense fallback={<Loading minHeight={minHeight ?? '18rem'} />}>
      <EntryEditorImpl minHeight={minHeight} {...props} />
    </Suspense>
  );
}

export function ContentView(props: { content: string; format: string }) {
  return (
    <Suspense fallback={<Loading minHeight="6rem" />}>
      <ContentViewImpl {...props} />
    </Suspense>
  );
}
