import { useEffect, useState, type FormEvent } from 'react';
import { Link, useNavigate } from 'react-router-dom';
import { createRegistryEntry, listRegistryEntries, type RegistryEntry } from '@api';
import { apiErrorMessage } from '../api/errors';

export const KINDS = ['config', 'template', 'prompt'];
export const FORMATS = ['text', 'json', 'yaml', 'markdown'];

function formatDate(value: string): string {
  return new Date(value).toLocaleString();
}

export function EntriesPage() {
  const navigate = useNavigate();
  const [entries, setEntries] = useState<RegistryEntry[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [kindFilter, setKindFilter] = useState('');
  const [tagFilter, setTagFilter] = useState('');
  const [reload, setReload] = useState(0);

  const [showCreate, setShowCreate] = useState(false);
  const [newKind, setNewKind] = useState('prompt');
  const [newName, setNewName] = useState('');
  const [newDescription, setNewDescription] = useState('');
  const [newContent, setNewContent] = useState('');
  const [newFormat, setNewFormat] = useState('text');
  const [creating, setCreating] = useState(false);
  const [createError, setCreateError] = useState<string | null>(null);

  useEffect(() => {
    let cancelled = false;
    setLoading(true);
    setError(null);
    void listRegistryEntries({
      query: { kind: kindFilter || undefined, tag: tagFilter || undefined },
    }).then((result) => {
      if (cancelled) return;
      if (result.data) setEntries(result.data.entries);
      else setError(apiErrorMessage(result.error));
      setLoading(false);
    });
    return () => {
      cancelled = true;
    };
  }, [kindFilter, tagFilter, reload]);

  async function onCreate(event: FormEvent) {
    event.preventDefault();
    setCreating(true);
    setCreateError(null);
    const result = await createRegistryEntry({
      body: {
        kind: newKind,
        name: newName,
        content: newContent,
        format: newFormat,
        description: newDescription || null,
      },
    });
    setCreating(false);
    if (result.data) {
      navigate(`/entries/${result.data.entry.id}`);
    } else {
      setCreateError(apiErrorMessage(result.error));
    }
  }

  return (
    <div className="page">
      <div className="page-header">
        <div>
          <h1>Entries</h1>
          <p className="muted">Config, template, and prompt documents with version history.</p>
        </div>
        <button type="button" onClick={() => setShowCreate((open) => !open)}>
          {showCreate ? 'Cancel' : 'New entry'}
        </button>
      </div>

      {showCreate ? (
        <form className="card create-form" onSubmit={onCreate}>
          <h2>New entry</h2>
          <div className="row">
            <label>
              <span>Kind</span>
              <select value={newKind} onChange={(event) => setNewKind(event.target.value)}>
                {KINDS.map((kind) => (
                  <option key={kind} value={kind}>
                    {kind}
                  </option>
                ))}
              </select>
            </label>
            <label className="grow">
              <span>Name</span>
              <input
                value={newName}
                onChange={(event) => setNewName(event.target.value)}
                placeholder="support-reply"
                required
              />
            </label>
            <label>
              <span>Format</span>
              <select value={newFormat} onChange={(event) => setNewFormat(event.target.value)}>
                {FORMATS.map((format) => (
                  <option key={format} value={format}>
                    {format}
                  </option>
                ))}
              </select>
            </label>
          </div>
          <label>
            <span>Description</span>
            <input
              value={newDescription}
              onChange={(event) => setNewDescription(event.target.value)}
              placeholder="Optional"
            />
          </label>
          <label>
            <span>Content</span>
            <textarea
              rows={8}
              value={newContent}
              onChange={(event) => setNewContent(event.target.value)}
              required
            />
          </label>
          {createError ? <p className="error">{createError}</p> : null}
          <button type="submit" disabled={creating}>
            {creating ? 'Creating…' : 'Create entry'}
          </button>
        </form>
      ) : null}

      <div className="filters">
        <label>
          <span>Kind</span>
          <select value={kindFilter} onChange={(event) => setKindFilter(event.target.value)}>
            <option value="">All</option>
            {KINDS.map((kind) => (
              <option key={kind} value={kind}>
                {kind}
              </option>
            ))}
          </select>
        </label>
        <label>
          <span>Tag</span>
          <input
            value={tagFilter}
            onChange={(event) => setTagFilter(event.target.value)}
            placeholder="prod"
          />
        </label>
        <button type="button" className="secondary" onClick={() => setReload((value) => value + 1)}>
          Refresh
        </button>
      </div>

      {loading ? <p className="muted">Loading…</p> : null}
      {error ? <p className="error">{error}</p> : null}

      {!loading && !error && entries.length === 0 ? (
        <p className="muted empty">No entries match these filters.</p>
      ) : null}

      {entries.length > 0 ? (
        <table className="table">
          <thead>
            <tr>
              <th>Kind</th>
              <th>Name</th>
              <th>Description</th>
              <th>Updated</th>
            </tr>
          </thead>
          <tbody>
            {entries.map((entry) => (
              <tr key={entry.id}>
                <td>
                  <span className={`badge kind-${entry.kind}`}>{entry.kind}</span>
                </td>
                <td>
                  <Link to={`/entries/${entry.id}`}>{entry.name}</Link>
                </td>
                <td className="muted">{entry.description ?? '—'}</td>
                <td className="muted">{formatDate(entry.updatedAt)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      ) : null}
    </div>
  );
}
