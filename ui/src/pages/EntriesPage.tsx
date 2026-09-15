import { useEffect, useRef, useState, type FormEvent } from 'react';
import { Link, useNavigate, useParams, useSearchParams } from 'react-router-dom';
import {
  createProjectRegistryEntry,
  listProjectRegistryEntries,
  type RegistryEntry,
} from '@api';
import { apiErrorMessage } from '../api/errors';
import {
  FORMATS,
  KINDS,
  asEntryKind,
  asEntryStatus,
  type EntryFormat,
  type EntryKind,
  type EntryStatus,
} from '../api/vocab';
import { EntryEditor } from '../components/editors';
import { ChevronDownIcon, InboxIcon, PlusIcon, RefreshIcon } from '../components/icons';
import { KindBadge } from '../components/KindBadge';
import {
  Alert,
  Button,
  Card,
  CardBody,
  CardFooter,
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
import { formatDate } from '../lib/format';

const PAGE_SIZE = 25;

export function EntriesPage() {
  const { project } = useParams();
  const projectId = project ?? '';
  const navigate = useNavigate();
  const { project: findProject } = useWorkspace();
  const role = findProject(projectId)?.role ?? null;
  const editable = canEdit(role);

  const [searchParams, setSearchParams] = useSearchParams();
  const kindFilter: EntryKind | '' = asEntryKind(searchParams.get('kind')) ?? '';
  const tagFilter = searchParams.get('tag') ?? '';
  const statusParam = searchParams.get('status');
  const statusFilter: EntryStatus | 'all' =
    statusParam === 'all' ? 'all' : asEntryStatus(statusParam) ?? 'active';
  const starredOnly = searchParams.get('starred') === 'true';
  const qFilter = searchParams.get('q') ?? '';
  const page = Math.max(1, Number(searchParams.get('page')) || 1);

  const [entries, setEntries] = useState<RegistryEntry[]>([]);
  const [hasNext, setHasNext] = useState(false);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [reload, setReload] = useState(0);

  // Free-text fields are debounced before they reach the URL (and the request).
  const [searchInput, setSearchInput] = useState(qFilter);
  const [tagInput, setTagInput] = useState(tagFilter);
  const isFirstRender = useRef(true);

  const [showCreate, setShowCreate] = useState(false);
  const [filtersOpen, setFiltersOpen] = useState(false);
  const [newKind, setNewKind] = useState<EntryKind>('prompt');
  const [newName, setNewName] = useState('');
  const [newDescription, setNewDescription] = useState('');
  const [newContent, setNewContent] = useState('');
  const [newFormat, setNewFormat] = useState<EntryFormat>('text');
  const [creating, setCreating] = useState(false);
  const [createError, setCreateError] = useState<string | null>(null);

  function updateParams(
    updates: Record<string, string | null>,
    options?: { keepPage?: boolean },
  ) {
    setSearchParams(
      (current) => {
        const next = new URLSearchParams(current);
        for (const [key, value] of Object.entries(updates)) {
          if (value === null || value === '') next.delete(key);
          else next.set(key, value);
        }
        if (!options?.keepPage) next.delete('page');
        return next;
      },
      { replace: true },
    );
  }

  // Push debounced search/tag edits into the URL, resetting to the first page.
  useEffect(() => {
    if (isFirstRender.current) {
      isFirstRender.current = false;
      return;
    }
    const timer = setTimeout(() => {
      setSearchParams(
        (current) => {
          const next = new URLSearchParams(current);
          if (searchInput) next.set('q', searchInput);
          else next.delete('q');
          if (tagInput) next.set('tag', tagInput);
          else next.delete('tag');
          next.delete('page');
          return next;
        },
        { replace: true },
      );
    }, 300);
    return () => clearTimeout(timer);
  }, [searchInput, tagInput, setSearchParams]);

  useEffect(() => {
    let cancelled = false;
    setLoading(true);
    setError(null);
    void listProjectRegistryEntries({
      path: { project: projectId },
      query: {
        kind: kindFilter || undefined,
        tag: tagFilter || undefined,
        status: statusFilter === 'all' ? undefined : statusFilter,
        starred: starredOnly ? true : undefined,
        q: qFilter || undefined,
        limit: PAGE_SIZE + 1,
        offset: (page - 1) * PAGE_SIZE,
      },
    }).then((result) => {
      if (cancelled) return;
      if (result.data) {
        // One extra row is requested to detect whether a next page exists.
        setHasNext(result.data.entries.length > PAGE_SIZE);
        setEntries(result.data.entries.slice(0, PAGE_SIZE));
      } else {
        setError(apiErrorMessage(result.error));
        setEntries([]);
        setHasNext(false);
      }
      setLoading(false);
    });
    return () => {
      cancelled = true;
    };
  }, [projectId, kindFilter, tagFilter, statusFilter, starredOnly, qFilter, page, reload]);

  const hasFilters = Boolean(searchInput || tagInput || kindFilter || statusFilter !== 'active' || starredOnly);
  const activeFilterCount = [tagInput, kindFilter, statusFilter !== 'active', starredOnly].filter(Boolean).length;

  function clearFilters() {
    setSearchInput('');
    setTagInput('');
    setSearchParams({}, { replace: true });
  }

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
    <Stack gap={6} className="entries-page">
      <PageHeader
        title="Entries"
        description="Config, template, and prompt documents with immutable version history."
        actions={
          editable ? (
            <Button variant={showCreate ? 'secondary' : 'primary'} onClick={() => setShowCreate((open) => !open)}>
              <PlusIcon size={16} />
              {showCreate ? 'Close editor' : 'New entry'}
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
                    onChange={(event) => setNewKind(event.target.value as EntryKind)}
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
                    onChange={(event) => setNewFormat(event.target.value as EntryFormat)}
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

      <Card className="entries-card">
        <CardHeader
          title="Entry library"
          description={loading ? 'Loading…' : `${entries.length} ${entries.length === 1 ? 'entry' : 'entries'} on this page`}
          actions={
            <Button variant="secondary" size="sm" disabled={loading} onClick={() => setReload((value) => value + 1)}>
              <RefreshIcon size={15} />
              Refresh
            </Button>
          }
        />
        <div className="app-toolbar entries-toolbar">
          <div className="app-toolbar__field">
            <TextField
              label="Search"
              value={searchInput}
              onChange={(event) => setSearchInput(event.target.value)}
              placeholder="Search by name…"
            />
          </div>
          <Button
            variant="secondary"
            aria-expanded={filtersOpen}
            aria-controls="entry-filters"
            onClick={() => setFiltersOpen((open) => !open)}
          >
            Filters{activeFilterCount ? ` (${activeFilterCount})` : ''}
            <ChevronDownIcon size={14} />
          </Button>
        </div>
        <div id="entry-filters" className={`entries-filters-panel${filtersOpen || activeFilterCount ? ' entries-filters-panel--open' : ''}`}>
          <div className="app-toolbar__field">
            <SelectField
              label="Kind"
              value={kindFilter}
              onChange={(event) => updateParams({ kind: event.target.value })}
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
              onChange={(event) => updateParams({ status: event.target.value })}
            >
              <option value="active">Active</option>
              <option value="archived">Archived</option>
              <option value="all">All</option>
            </SelectField>
          </div>
          <div className="app-toolbar__field">
            <TextField
              label="Tag"
              value={tagInput}
              onChange={(event) => setTagInput(event.target.value)}
              placeholder="Filter by tag…"
            />
          </div>
          <label className="ds-check app-toolbar__check">
            <input
              type="checkbox"
              checked={starredOnly}
              onChange={(event) => updateParams({ starred: event.target.checked ? 'true' : null })}
            />
            <span>Starred only</span>
          </label>
        </div>

        {hasFilters ? (
          <div className="entries-filter-summary">
            <span>{activeFilterCount ? `${activeFilterCount} ${activeFilterCount === 1 ? 'filter' : 'filters'} applied` : 'Search applied'}</span>
            <Button variant="ghost" size="sm" onClick={clearFilters}>Clear filters</Button>
          </div>
        ) : null}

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
            title={hasFilters ? "No matching entries" : "No entries yet"}
            description={hasFilters ? "Try a different name, kind, status, or tag." : "Create your first config, template, or prompt to get started."}
            action={
              hasFilters ? <Button variant="secondary" onClick={clearFilters}>Clear filters</Button> : undefined
            }
          />
        ) : (
          <>
            <Table className="entries-table" aria-label="Registry entries">
              <thead>
                <tr>
                  <th scope="col">Entry</th>
                  <th scope="col">Kind</th>
                  <th scope="col">Status</th>
                  <th scope="col">Updated</th>
                </tr>
              </thead>
              <tbody>
                {entries.map((entry) => (
                  <tr key={entry.id}>
                    <td className="entries-table__identity">
                      <Link className="entries-table__name" to={`/projects/${projectId}/entries/${entry.id}`}>{entry.name}</Link>
                      <p className="entries-table__description">{entry.description || 'No description'}</p>
                    </td>
                    <td><KindBadge kind={entry.kind} /></td>
                    <td><span className={`entries-status entries-status--${entry.status}`}>{entry.status}</span></td>
                    <td className="entries-table__date">
                      <time dateTime={entry.updatedAt} title={new Date(entry.updatedAt).toLocaleString()}>{formatDate(entry.updatedAt)}</time>
                    </td>
                  </tr>
                ))}
              </tbody>
            </Table>
            <CardFooter>
              <Cluster justify="space-between" style={{ width: '100%' }}>
                <span className="ds-muted ds-small">Page {page}</span>
                <Cluster gap={2}>
                  <Button
                    variant="secondary"
                    size="sm"
                    disabled={page <= 1}
                    onClick={() => updateParams({ page: String(page - 1) }, { keepPage: true })}
                  >
                    Previous
                  </Button>
                  <Button
                    variant="secondary"
                    size="sm"
                    disabled={!hasNext}
                    onClick={() => updateParams({ page: String(page + 1) }, { keepPage: true })}
                  >
                    Next
                  </Button>
                </Cluster>
              </Cluster>
            </CardFooter>
          </>
        )}
      </Card>
    </Stack>
  );
}
