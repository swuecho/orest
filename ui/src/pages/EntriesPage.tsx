import { useEffect, useState, type FormEvent } from 'react';
import { Link, useNavigate, useParams } from 'react-router-dom';
import {
  createProjectRegistryEntry,
  listProjectRegistryEntries,
  type RegistryEntry,
} from '@api';
import { apiErrorMessage } from '../api/errors';
import { EntryEditor } from '../components/editors';
import { InboxIcon, PlusIcon, RefreshIcon } from '../components/icons';
import { KindBadge } from '../components/KindBadge';
import {
  Alert,
  Button,
  Card,
  CardBody,
  CardHeader,
  Cluster,
  EmptyState,
  Grid,
  SelectField,
  Spinner,
  Stack,
  Table,
  TextField,
  PageHeader,
} from '../design-system';
import { canEdit } from '../workspace/roles';
import { useWorkspace } from '../workspace/WorkspaceContext';

export const KINDS = ['config', 'template', 'prompt'];
export const FORMATS = ['text', 'json', 'yaml', 'markdown'];

function formatDate(value: string): string {
  return new Date(value).toLocaleString();
}

export function EntriesPage() {
  const { project } = useParams();
  const projectId = Number(project);
  const navigate = useNavigate();
  const { project: findProject } = useWorkspace();
  const role = findProject(projectId)?.role ?? null;
  const editable = canEdit(role);

  const [entries, setEntries] = useState<RegistryEntry[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [kindFilter, setKindFilter] = useState('');
  const [tagFilter, setTagFilter] = useState('');
  const [statusFilter, setStatusFilter] = useState('active');
  const [starredOnly, setStarredOnly] = useState(false);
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
    void listProjectRegistryEntries({
      path: { project: projectId },
      query: {
        kind: kindFilter || undefined,
        tag: tagFilter || undefined,
        status: statusFilter || undefined,
        starred: starredOnly ? 'true' : undefined,
      },
    }).then((result) => {
      if (cancelled) return;
      if (result.data) setEntries(result.data.entries);
      else setError(apiErrorMessage(result.error));
      setLoading(false);
    });
    return () => {
      cancelled = true;
    };
  }, [projectId, kindFilter, tagFilter, statusFilter, starredOnly, reload]);

  async function onCreate(event: FormEvent) {
    event.preventDefault();
    setCreating(true);
    setCreateError(null);
    const result = await createProjectRegistryEntry({
      path: { project: projectId },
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
      navigate(`/projects/${projectId}/entries/${result.data.entry.id}`);
    } else {
      setCreateError(apiErrorMessage(result.error));
    }
  }

  return (
    <Stack gap={6}>
      <PageHeader
        title="Entries"
        description="Config, template, and prompt documents with immutable version history."
        actions={
          editable ? (
            <Button onClick={() => setShowCreate((open) => !open)}>
              <PlusIcon size={16} />
              {showCreate ? 'Close' : 'New entry'}
            </Button>
          ) : null
        }
      />

      {showCreate && editable ? (
        <Card>
          <CardHeader
            title="New entry"
            description="Creating an entry also creates its first version."
          />
          <CardBody>
            <form onSubmit={onCreate}>
              <Stack gap={4}>
                <Grid min="11rem" gap={4}>
                  <SelectField
                    label="Kind"
                    value={newKind}
                    onChange={(event) => setNewKind(event.target.value)}
                  >
                    {KINDS.map((kind) => (
                      <option key={kind} value={kind}>
                        {kind}
                      </option>
                    ))}
                  </SelectField>
                  <TextField
                    label="Name"
                    value={newName}
                    onChange={(event) => setNewName(event.target.value)}
                    placeholder="support-reply"
                    required
                  />
                  <SelectField
                    label="Format"
                    value={newFormat}
                    onChange={(event) => setNewFormat(event.target.value)}
                  >
                    {FORMATS.map((format) => (
                      <option key={format} value={format}>
                        {format}
                      </option>
                    ))}
                  </SelectField>
                </Grid>
                <TextField
                  label="Description"
                  value={newDescription}
                  onChange={(event) => setNewDescription(event.target.value)}
                  placeholder="Optional"
                />
                <div className="ds-field">
                  <span className="ds-field__label">Content</span>
                  <EntryEditor
                    value={newContent}
                    onChange={setNewContent}
                    format={newFormat}
                    minHeight="14rem"
                  />
                </div>
                {createError ? <Alert tone="danger">{createError}</Alert> : null}
                <Cluster justify="flex-end">
                  <Button variant="secondary" onClick={() => setShowCreate(false)}>
                    Cancel
                  </Button>
                  <Button type="submit" loading={creating}>
                    Create entry
                  </Button>
                </Cluster>
              </Stack>
            </form>
          </CardBody>
        </Card>
      ) : null}

      <Card>
        <CardHeader
          title="All entries"
          description={loading ? 'Loading…' : `${entries.length} shown`}
          actions={
            <Button variant="secondary" size="sm" onClick={() => setReload((value) => value + 1)}>
              <RefreshIcon size={15} />
              Refresh
            </Button>
          }
        />
        <div className="app-toolbar">
          <div className="app-toolbar__field">
            <SelectField
              label="Kind"
              value={kindFilter}
              onChange={(event) => setKindFilter(event.target.value)}
            >
              <option value="">All kinds</option>
              {KINDS.map((kind) => (
                <option key={kind} value={kind}>
                  {kind}
                </option>
              ))}
            </SelectField>
          </div>
          <div className="app-toolbar__field">
            <SelectField
              label="Status"
              value={statusFilter}
              onChange={(event) => setStatusFilter(event.target.value)}
            >
              <option value="active">Active</option>
              <option value="archived">Archived</option>
              <option value="">All</option>
            </SelectField>
          </div>
          <div className="app-toolbar__field">
            <TextField
              label="Tag"
              value={tagFilter}
              onChange={(event) => setTagFilter(event.target.value)}
              placeholder="prod"
            />
          </div>
          <label className="ds-check app-toolbar__check">
            <input
              type="checkbox"
              checked={starredOnly}
              onChange={(event) => setStarredOnly(event.target.checked)}
            />
            <span>Starred only</span>
          </label>
        </div>

        {loading ? (
          <CardBody>
            <Cluster justify="center">
              <Spinner />
            </Cluster>
          </CardBody>
        ) : error ? (
          <CardBody>
            <Alert tone="danger">{error}</Alert>
          </CardBody>
        ) : entries.length === 0 ? (
          <EmptyState
            icon={<InboxIcon size={20} />}
            title="No entries"
            description="Nothing matches these filters yet."
            action={
              editable ? (
                <Button onClick={() => setShowCreate(true)}>
                  <PlusIcon size={16} />
                  New entry
                </Button>
              ) : undefined
            }
          />
        ) : (
          <Table>
            <thead>
              <tr>
                <th>Kind</th>
                <th>Name</th>
                <th>Description</th>
                <th>Status</th>
                <th>Updated</th>
              </tr>
            </thead>
            <tbody>
              {entries.map((entry) => (
                <tr key={entry.id}>
                  <td>
                    <KindBadge kind={entry.kind} />
                  </td>
                  <td>
                    <Link to={`/projects/${projectId}/entries/${entry.id}`}>{entry.name}</Link>
                  </td>
                  <td className="ds-muted">{entry.description ?? '—'}</td>
                  <td className="ds-muted ds-small">{entry.status}</td>
                  <td className="ds-muted ds-small">{formatDate(entry.updatedAt)}</td>
                </tr>
              ))}
            </tbody>
          </Table>
        )}
      </Card>
    </Stack>
  );
}
