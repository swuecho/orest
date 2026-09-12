import { useCallback, useEffect, useState, type FormEvent } from 'react';
import { useNavigate, useParams } from 'react-router-dom';
import {
  assignRegistryTag,
  deleteRegistryEntry,
  getRegistryEntry,
  getRegistryVersion,
  listRegistryVersions,
  resolveRegistryEntry,
  saveRegistryVersion,
  unassignRegistryTag,
  updateRegistryEntry,
  type RegistryEntryDetail,
  type RegistryVersion,
  type RegistryVersionSummary,
} from '@api';
import { apiErrorMessage } from '../api/errors';
import { FORMATS, KINDS } from './EntriesPage';

function formatDate(value: string): string {
  return new Date(value).toLocaleString();
}

export function EntryPage() {
  const params = useParams();
  const id = Number(params.id);
  const navigate = useNavigate();

  const [detail, setDetail] = useState<RegistryEntryDetail | null>(null);
  const [versions, setVersions] = useState<RegistryVersionSummary[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  const [content, setContent] = useState('');
  const [originalContent, setOriginalContent] = useState('');
  const [format, setFormat] = useState('text');
  const [latestNumber, setLatestNumber] = useState<number | null>(null);
  const [message, setMessage] = useState('');
  const [saving, setSaving] = useState(false);
  const [notice, setNotice] = useState<string | null>(null);

  const [selected, setSelected] = useState<RegistryVersion | null>(null);

  const [tagInput, setTagInput] = useState('');
  const [versionInput, setVersionInput] = useState('');
  const [resolved, setResolved] = useState<{ tag: string; version: RegistryVersion } | null>(null);

  const [description, setDescription] = useState('');
  const [savingDescription, setSavingDescription] = useState(false);

  const load = useCallback(async () => {
    setLoading(true);
    setError(null);
    const [detailResult, versionsResult] = await Promise.all([
      getRegistryEntry({ path: { id } }),
      listRegistryVersions({ path: { id } }),
    ]);
    if (!detailResult.data) {
      setError(apiErrorMessage(detailResult.error));
      setLoading(false);
      return;
    }
    setDetail(detailResult.data);
    setDescription(detailResult.data.entry.description ?? '');
    setVersions(versionsResult.data?.versions ?? []);
    if (detailResult.data.latest) {
      const contentResult = await getRegistryVersion({
        path: { id, number: detailResult.data.latest.number },
      });
      if (contentResult.data) {
        setContent(contentResult.data.content);
        setOriginalContent(contentResult.data.content);
        setFormat(contentResult.data.format);
        setLatestNumber(contentResult.data.number);
      }
    }
    setLoading(false);
  }, [id]);

  useEffect(() => {
    void load();
  }, [load]);

  async function onSave(event: FormEvent) {
    event.preventDefault();
    setSaving(true);
    setNotice(null);
    setError(null);
    const result = await saveRegistryVersion({
      path: { id },
      body: {
        content,
        format,
        message: message || null,
        baseVersion: latestNumber,
      },
    });
    setSaving(false);
    if (!result.data) {
      setError(apiErrorMessage(result.error));
      return;
    }
    setNotice(
      result.data.created
        ? `Saved version ${result.data.version}.`
        : 'No changes — the content matches the newest version.',
    );
    setMessage('');
    await load();
  }

  async function onAssign(event: FormEvent) {
    event.preventDefault();
    setError(null);
    const tag = tagInput.trim();
    const version = Number(versionInput);
    if (!tag || !Number.isInteger(version) || version < 1) {
      setError('Enter a tag and a version number of 1 or greater.');
      return;
    }
    const result = await assignRegistryTag({ path: { id, tag }, body: { version } });
    if (result.data) {
      setTagInput('');
      setVersionInput('');
      setDetail(result.data);
    } else {
      setError(apiErrorMessage(result.error));
    }
  }

  async function onUnassign(tag: string) {
    const result = await unassignRegistryTag({ path: { id, tag } });
    if (result.data) setDetail(result.data);
    else setError(apiErrorMessage(result.error));
  }

  async function onResolve(tag: string) {
    setError(null);
    const result = await resolveRegistryEntry({ path: { id }, query: { tag } });
    if (result.data) setResolved({ tag, version: result.data });
    else setError(apiErrorMessage(result.error));
  }

  async function onViewVersion(number: number) {
    const result = await getRegistryVersion({ path: { id, number } });
    if (result.data) setSelected(result.data);
    else setError(apiErrorMessage(result.error));
  }

  async function onSaveDescription(event: FormEvent) {
    event.preventDefault();
    setSavingDescription(true);
    const result = await updateRegistryEntry({
      path: { id },
      body: { description: description || null },
    });
    setSavingDescription(false);
    if (result.data) setDetail({ ...(detail as RegistryEntryDetail), entry: result.data });
    else setError(apiErrorMessage(result.error));
  }

  async function onDelete() {
    if (!window.confirm('Delete this entry and its entire version history?')) return;
    const result = await deleteRegistryEntry({ path: { id } });
    if (result.error) setError(apiErrorMessage(result.error));
    else navigate('/entries', { replace: true });
  }

  if (loading) return <p className="muted">Loading…</p>;
  if (!detail) return <p className="error">{error ?? 'Entry not found.'}</p>;

  const entry = detail.entry;
  const changed = content !== originalContent;

  return (
    <div className="page">
      <div className="page-header">
        <div>
          <div className="breadcrumb">
            <span className={`badge kind-${entry.kind}`}>{entry.kind}</span>
            <h1>{entry.name}</h1>
          </div>
          <p className="muted">
            Created {formatDate(entry.createdAt)} · Updated {formatDate(entry.updatedAt)}
          </p>
        </div>
        <button type="button" className="danger" onClick={onDelete}>
          Delete entry
        </button>
      </div>

      <form className="description-form" onSubmit={onSaveDescription}>
        <input
          value={description}
          onChange={(event) => setDescription(event.target.value)}
          placeholder="Description"
        />
        <button type="submit" className="secondary" disabled={savingDescription}>
          Save description
        </button>
      </form>

      {error ? <p className="error">{error}</p> : null}

      <section className="card">
        <div className="card-header">
          <h2>Content</h2>
          <div className="version-chip">
            {latestNumber !== null ? `Latest: v${latestNumber}` : 'No versions yet'}
            {changed ? <span className="dirty">unsaved changes</span> : null}
          </div>
        </div>
        <form onSubmit={onSave}>
          <div className="row">
            <label>
              <span>Format</span>
              <select value={format} onChange={(event) => setFormat(event.target.value)}>
                {FORMATS.map((option) => (
                  <option key={option} value={option}>
                    {option}
                  </option>
                ))}
              </select>
            </label>
            <label className="grow">
              <span>Change note</span>
              <input
                value={message}
                onChange={(event) => setMessage(event.target.value)}
                placeholder="Why did this change?"
              />
            </label>
          </div>
          <textarea
            className="editor"
            rows={14}
            value={content}
            onChange={(event) => setContent(event.target.value)}
            required
          />
          <div className="actions">
            <button type="submit" disabled={saving}>
              {saving ? 'Saving…' : 'Save new version'}
            </button>
            <span className="muted">
              Saving identical content creates no version.
            </span>
          </div>
          {notice ? <p className="notice">{notice}</p> : null}
        </form>
      </section>

      <section className="card">
        <h2>Versions</h2>
        {versions.length === 0 ? (
          <p className="muted">No versions.</p>
        ) : (
          <ul className="version-list">
            {versions.map((version) => (
              <li key={version.number}>
                <button type="button" className="link" onClick={() => onViewVersion(version.number)}>
                  v{version.number}
                </button>
                <span className="muted">{formatDate(version.createdAt)}</span>
                <span className="muted mono">{version.contentHash.slice(0, 12)}</span>
                <span>{version.message ?? ''}</span>
              </li>
            ))}
          </ul>
        )}
        {selected ? (
          <div className="version-preview">
            <div className="card-header">
              <h3>v{selected.number}</h3>
              <button type="button" className="secondary" onClick={() => setSelected(null)}>
                Close
              </button>
            </div>
            <pre className="code">{selected.content}</pre>
          </div>
        ) : null}
      </section>

      <section className="card">
        <h2>Tags</h2>
        {detail.tags.length === 0 ? (
          <p className="muted">No tags assigned.</p>
        ) : (
          <table className="table">
            <thead>
              <tr>
                <th>Tag</th>
                <th>Version</th>
                <th>Assigned</th>
                <th />
              </tr>
            </thead>
            <tbody>
              {detail.tags.map((assignment) => (
                <tr key={assignment.tag}>
                  <td>
                    <span className="badge">{assignment.tag}</span>
                  </td>
                  <td>v{assignment.version}</td>
                  <td className="muted">{formatDate(assignment.assignedAt)}</td>
                  <td className="row-actions">
                    <button type="button" className="secondary" onClick={() => onResolve(assignment.tag)}>
                      Resolve
                    </button>
                    <button type="button" className="danger" onClick={() => onUnassign(assignment.tag)}>
                      Remove
                    </button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        )}

        <form className="assign-form" onSubmit={onAssign}>
          <label>
            <span>Tag</span>
            <input
              value={tagInput}
              onChange={(event) => setTagInput(event.target.value)}
              placeholder="prod"
            />
          </label>
          <label>
            <span>Version</span>
            <input
              type="number"
              min={1}
              value={versionInput}
              onChange={(event) => setVersionInput(event.target.value)}
              placeholder="1"
            />
          </label>
          <button type="submit">Assign tag</button>
        </form>

        {resolved ? (
          <div className="resolved">
            <h3>
              <span className="badge">{resolved.tag}</span> resolves to v{resolved.version.number}
            </h3>
            <pre className="code">{resolved.version.content}</pre>
          </div>
        ) : null}
      </section>

      <p className="muted small">
        Kinds use the server vocabulary: {KINDS.join(', ')}.
      </p>
    </div>
  );
}
