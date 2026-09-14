import { useCallback, useEffect, useState, type FormEvent } from 'react';
import { createApiKey, listApiKeys, revokeApiKey, type ApiKey } from '@api';
import { apiErrorMessage } from '../api/errors';
import { useApi } from '../api/useApi';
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
  return new Date(value).toLocaleString();
}

/** The one-time secret is only ever shown right after creation. */
type Revealed = { name: string; secret: string };

export function ApiKeysPage() {
  const toast = useToast();
  const api = useApi();
  const { projects } = useWorkspace();

  const [keys, setKeys] = useState<ApiKey[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [reload, setReload] = useState(0);

  const [name, setName] = useState('');
  const [expiresAt, setExpiresAt] = useState('');
  const [creating, setCreating] = useState(false);
  const [revealed, setRevealed] = useState<Revealed | null>(null);

  const [confirmRevoke, setConfirmRevoke] = useState<ApiKey | null>(null);

  const load = useCallback(async () => {
    setLoading(true);
    setError(null);
    const result = await listApiKeys({});
    if (result.data) {
      setKeys(result.data.apiKeys);
    } else {
      setError(apiErrorMessage(result.error));
    }
    setLoading(false);
  }, []);

  useEffect(() => {
    void load();
  }, [load, reload]);

  async function onCreate(event: FormEvent) {
    event.preventDefault();
    setCreating(true);
    const result = await api(
      createApiKey({
        body: {
          name: name.trim(),
          expiresAt: expiresAt ? new Date(expiresAt).toISOString() : null,
        },
      }),
    );
    setCreating(false);
    if (!result) return;
    setKeys((current) => [result.data.apiKey, ...current]);
    setRevealed({ name: result.data.apiKey.name, secret: result.data.secret });
    setName('');
    setExpiresAt('');
    toast.success('API key created. Copy the secret now.');
  }

  async function onRevoke() {
    if (!confirmRevoke) return;
    const target = confirmRevoke;
    setConfirmRevoke(null);
    const result = await api(revokeApiKey({ path: { id: target.id } }));
    if (!result) return;
    setKeys((current) =>
      current.map((key) => (key.id === result.data.id ? result.data : key)),
    );
    toast.success(`Revoked "${target.name}".`);
  }

  function copySecret() {
    if (!revealed) return;
    void navigator.clipboard?.writeText(revealed.secret);
    toast.success('Secret copied to clipboard.');
  }

  return (
    <Stack gap={6}>
      <PageHeader
        title="API keys"
        description="Long-lived credentials for services that read this registry. A key acts as you, so grant only the access it needs."
      />

      <Alert tone="info" title="Account-wide, not project-scoped">
        A key authenticates as your account and inherits your roles in every project
        you belong to
        {projects.length > 0 ? ` (${projects.map((project) => project.name).join(', ')})` : ''}
        . To limit what a service can reach, create a dedicated user and add it to the
        team or project with the least role it needs.
      </Alert>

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

      <Card>
        <CardHeader
          title="Create a key"
          description="Give it a recognizable name and, optionally, an expiry."
        />
        <CardBody>
          <form onSubmit={onCreate}>
            <Cluster gap={3} align="flex-end">
              <TextField
                label="Name"
                value={name}
                onChange={(event) => setName(event.target.value)}
                placeholder="billing-service prod"
                required
              />
              <TextField
                label="Expires at"
                type="datetime-local"
                value={expiresAt}
                onChange={(event) => setExpiresAt(event.target.value)}
                hint="Optional"
              />
              <Button type="submit" loading={creating}>
                <PlusIcon size={15} />
                Create key
              </Button>
            </Cluster>
          </form>
        </CardBody>
      </Card>

      <Card>
        <CardHeader
          title="Your keys"
          description="Revoke any key that is no longer needed."
          actions={
            <Button variant="secondary" size="sm" onClick={() => setReload((v) => v + 1)}>
              <RefreshIcon size={15} />
              Refresh
            </Button>
          }
        />
        {loading ? (
          <CardBody>
            <span className="ds-muted ds-small">Loading…</span>
          </CardBody>
        ) : keys.length === 0 ? (
          <EmptyState
            icon={<KeyIcon size={20} />}
            title="No API keys"
            description="Create one above to let a service authenticate."
          />
        ) : (
          <Table>
            <thead>
              <tr>
                <th>Name</th>
                <th>Prefix</th>
                <th>Created</th>
                <th>Last used</th>
                <th>Status</th>
                <th />
              </tr>
            </thead>
            <tbody>
              {keys.map((key) => {
                const revoked = Boolean(key.revokedAt);
                return (
                  <tr key={key.id}>
                    <td>{key.name}</td>
                    <td className="ds-mono ds-small">{key.prefix}…</td>
                    <td className="ds-muted ds-small">{formatDate(key.createdAt)}</td>
                    <td className="ds-muted ds-small">{formatDate(key.lastUsedAt)}</td>
                    <td>
                      {revoked ? (
                        <Badge tone="neutral">revoked</Badge>
                      ) : (
                        <Badge tone="success">active</Badge>
                      )}
                    </td>
                    <td className="ds-table__actions">
                      {revoked ? null : (
                        <Button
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
        title="Revoke this API key?"
        description="Any service using this key will be signed out immediately. This cannot be undone."
        confirmLabel="Revoke key"
        onConfirm={onRevoke}
        onCancel={() => setConfirmRevoke(null)}
      />
    </Stack>
  );
}
