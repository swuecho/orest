import { useState, type FormEvent } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import type { ApiKey } from '@api';
import {
  createApiKeyMutation,
  listApiKeysOptions,
  listApiKeysQueryKey,
  revokeApiKeyMutation,
} from '@api/query';
import { apiErrorMessage } from '../api/errors';
import { KeyIcon, PlusIcon, RefreshIcon, TrashIcon } from '../components/icons';
import {
  Alert,
  Badge,
  Button,
  Card,
  CardBody,
  CardHeader,
  Cluster,
  ConfirmDialog,
  EmptyState,
  Stack,
  Table,
  TextField,
  PageHeader,
  useToast,
} from '../design-system';
import { useWorkspace } from '../workspace/WorkspaceContext';

function formatDate(value: string | null | undefined): string {
  if (!value) return '—';
  return new Date(value).toLocaleDateString(undefined, { month: 'short', day: 'numeric', year: 'numeric' });
}

/** The one-time secret is only ever shown right after creation. */
type Revealed = { name: string; secret: string };

export function ApiKeysPage() {
  const toast = useToast();
  const queryClient = useQueryClient();
  const { projects } = useWorkspace();

  const keysQuery = useQuery(listApiKeysOptions());
  const keys = keysQuery.data?.apiKeys ?? [];
  const loading = keysQuery.isPending;
  const error = keysQuery.error ? apiErrorMessage(keysQuery.error) : null;

  const [name, setName] = useState('');
  const [expiresAt, setExpiresAt] = useState('');
  const [revealed, setRevealed] = useState<Revealed | null>(null);

  const [confirmRevoke, setConfirmRevoke] = useState<ApiKey | null>(null);

  const createKey = useMutation(createApiKeyMutation());
  const revokeKey = useMutation(revokeApiKeyMutation());

  function onCreate(event: FormEvent) {
    event.preventDefault();
    createKey.mutate(
      {
        body: {
          name: name.trim(),
          expiresAt: expiresAt ? new Date(expiresAt).toISOString() : null,
        },
      },
      {
        onSuccess: (data) => {
          setRevealed({ name: data.apiKey.name, secret: data.secret });
          setName('');
          setExpiresAt('');
          void queryClient.invalidateQueries({ queryKey: listApiKeysQueryKey() });
          toast.success('API key created. Copy the secret now.');
        },
        onError: (mutationError) => toast.error(apiErrorMessage(mutationError)),
      },
    );
  }

  function onRevoke() {
    if (!confirmRevoke) return;
    const target = confirmRevoke;
    setConfirmRevoke(null);
    revokeKey.mutate(
      { path: { id: target.id } },
      {
        onSuccess: () => {
          void queryClient.invalidateQueries({ queryKey: listApiKeysQueryKey() });
          toast.success(`Revoked "${target.name}".`);
        },
        onError: (mutationError) => toast.error(apiErrorMessage(mutationError)),
      },
    );
  }

  async function copySecret() {
    if (!revealed) return;
    try {
      await navigator.clipboard.writeText(revealed.secret);
      toast.success('Secret copied to clipboard.');
    } catch {
      toast.error('Could not copy the secret. Select and copy it manually.');
    }
  }

  return (
    <Stack gap={6} className="api-keys-page">
      <PageHeader
        title="API keys"
        description="Manage credentials for services and integrations that read your registry."
      />

      <aside className="api-keys-access" aria-label="API key access">
        <span className="api-keys-access__icon"><KeyIcon size={20} /></span>
        <div>
          <h2>Account-wide access</h2>
          <p>Keys act as your account and inherit your roles across all your projects.
            {' '}For limited access, use a dedicated user with only the roles it needs.</p>
          {projects.length > 0 ? <div className="api-keys-access__projects" aria-label="Accessible projects">
            {projects.map((project) => <span key={project.id}>{project.name}</span>)}
          </div> : null}
        </div>
      </aside>

      {error ? <Alert tone="danger">{error}</Alert> : null}

      {revealed ? (
        <Alert tone="info" title={`Secret for "${revealed.name}"`}>
          <Stack gap={3}>
            <span>
              Copy this secret now — it is shown only once. Store it in your service's
              secret manager, then use it as a bearer token.
            </span>
            <Cluster gap={3} align="center">
              <code className="app-secret">{revealed.secret}</code>
              <Button variant="secondary" size="sm" onClick={copySecret}>
                Copy
              </Button>
              <Button variant="ghost" size="sm" onClick={() => setRevealed(null)}>
                Dismiss
              </Button>
            </Cluster>
          </Stack>
        </Alert>
      ) : null}

      <Card className="api-keys-create">
        <CardHeader
          title="Create a key"
          description="Name your integration so you can recognize it later."
        />
        <CardBody>
          <form onSubmit={onCreate}>
            <div className="api-keys-form">
              <TextField
                label="Name"
                value={name}
                onChange={(event) => setName(event.target.value)}
                placeholder="e.g. billing-service production"
                hint="Use a service name and environment."
                required
              />
              <TextField
                label="Expiration (optional)"
                type="datetime-local"
                value={expiresAt}
                onChange={(event) => setExpiresAt(event.target.value)}
                hint="Local time. Leave blank for no expiration."
              />
              <Button type="submit" loading={createKey.isPending} disabled={!name.trim()}>
                <PlusIcon size={15} />
                Create key
              </Button>
            </div>
          </form>
        </CardBody>
      </Card>

      <Card className="api-keys-list">
        <CardHeader
          title="Your keys"
          description={loading ? 'Loading credentials…' : `${keys.length} ${keys.length === 1 ? 'key' : 'keys'} · Revoke credentials you no longer use.`}
          actions={
            <Button variant="secondary" size="sm" disabled={loading} onClick={() => void keysQuery.refetch()}>
              <RefreshIcon size={15} />
              Refresh
            </Button>
          }
        />
        {loading ? (
          <CardBody>
            <span className="ds-muted ds-small">Loading…</span>
          </CardBody>
        ) : error ? (
          <CardBody><p className="ds-muted">Unable to load keys. Try refreshing the list.</p></CardBody>
        ) : keys.length === 0 ? (
          <EmptyState
            icon={<KeyIcon size={20} />}
            title="No API keys"
            description="Create one above to let a service authenticate."
          />
        ) : (
          <Table className="api-keys-table" aria-label="API keys">
            <thead>
              <tr>
                <th scope="col">Key</th>
                <th scope="col">Created</th>
                <th scope="col">Last used</th>
                <th scope="col">Expires</th>
                <th scope="col">Status</th>
                <th scope="col"><span className="api-keys-sr-only">Actions</span></th>
              </tr>
            </thead>
            <tbody>
              {keys.map((key) => {
                const revoked = Boolean(key.revokedAt);
                const expired = Boolean(key.expiresAt && new Date(key.expiresAt).getTime() <= Date.now());
                return (
                  <tr key={key.id}>
                    <td><div className="api-keys-identity"><span className="api-keys-identity__icon"><KeyIcon size={18} /></span><div><strong>{key.name}</strong><code>{key.prefix}…</code></div></div></td>
                    <td className="ds-muted ds-small">{formatDate(key.createdAt)}</td>
                    <td className="ds-muted ds-small">{key.lastUsedAt ? formatDate(key.lastUsedAt) : 'Never used'}</td>
                    <td className="ds-muted ds-small">{key.expiresAt ? formatDate(key.expiresAt) : 'No expiration'}</td>
                    <td>
                      {revoked ? (
                        <Badge tone="neutral">Revoked</Badge>
                      ) : expired ? (
                        <Badge tone="warning">Expired</Badge>
                      ) : (
                        <Badge tone="success">Active</Badge>
                      )}
                    </td>
                    <td className="ds-table__actions">
                      {revoked ? null : (
                        <Button
                          aria-label={`Revoke ${key.name}`}
                          variant="danger-ghost"
                          size="sm"
                          onClick={() => setConfirmRevoke(key)}
                        >
                          <TrashIcon size={15} />
                          Revoke
                        </Button>
                      )}
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </Table>
        )}
      </Card>

      <ConfirmDialog
        open={confirmRevoke !== null}
        tone="danger"
        title={confirmRevoke ? `Revoke “${confirmRevoke.name}”?` : "Revoke this API key?"}
        description="Any service using this key will be signed out immediately. This cannot be undone."
        confirmLabel="Revoke key"
        onConfirm={onRevoke}
        onCancel={() => setConfirmRevoke(null)}
      />
    </Stack>
  );
}
