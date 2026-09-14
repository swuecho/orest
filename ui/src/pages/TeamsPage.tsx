import { useState, type FormEvent } from 'react';
import { Link, useNavigate } from 'react-router-dom';
import { Alert, Badge, Button, Card, CardBody, Cluster, EmptyState, PageHeader, Spinner, Stack, TextField } from '../design-system';
import { apiErrorMessage } from '../api/errors';
import { useWorkspace } from '../workspace/WorkspaceContext';
import { roleLabel } from '../workspace/roles';
import { ChevronRightIcon, PlusIcon } from '../components/icons';

export function TeamsPage({ shared = false }: { shared?: boolean }) {
  const { teams, projects, loading, error, reload } = useWorkspace();
  const sharedProjects = projects.filter((project) => !teams.some((team) => team.id === project.teamId));
  const items = shared ? sharedProjects : teams;
  return <Stack gap={6}>
    <PageHeader title={shared ? 'Shared with me' : 'Your teams'}
      description={shared ? 'Projects you can access directly without being a member of their team.' : 'Choose a team to explore its projects and manage shared access.'}
      actions={!shared ? (
        <Link className="ds-button ds-button--primary ds-button--md" to="/teams/new">
          <PlusIcon size={16} />
          New team
        </Link>
      ) : undefined} />
    {loading ? <Spinner /> : error ? <Alert tone="danger">{error}<Button variant="secondary" onClick={() => void reload()}>Try again</Button></Alert> : items.length === 0 ?
      <EmptyState title={shared ? 'No shared projects' : 'No teams yet'} description={shared ? 'Projects shared directly with you appear here when you do not belong to their team.' : 'Create a team, or open Shared with me to find projects you can access.'}
        action={!shared ? <Link className="ds-button ds-button--secondary ds-button--md" to="/shared-projects">Open Shared with me</Link> : undefined} /> :
      <div className="team-directory">{items.map((item) => <Link className="team-directory-card" key={item.id}
        to={shared ? `/projects/${item.id}/entries` : `/teams/${item.id}/projects`}>
        <span className="team-directory-card__mark">{item.name.slice(0, 1).toUpperCase()}</span>
        <div><strong>{item.name}</strong><p>{shared ? 'Shared project' : `${projects.filter((project) => project.teamId === item.id).length} projects`}</p></div>
        <Badge tone="neutral">{roleLabel(item.role)}</Badge><ChevronRightIcon size={16} aria-hidden />
      </Link>)}</div>}
  </Stack>;
}

export function NewTeamPage() {
  const { createTeam } = useWorkspace();
  const navigate = useNavigate();
  const [name, setName] = useState('');
  const [slug, setSlug] = useState('');
  const [slugEdited, setSlugEdited] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  async function submit(event: FormEvent) {
    event.preventDefault();
    setBusy(true); setError(null);
    try {
      const team = await createTeam(slug.trim(), name.trim());
      navigate(`/teams/${team.id}/projects`);
    } catch (caught) {
      setError(caught instanceof Error ? caught.message : apiErrorMessage(caught));
    } finally { setBusy(false); }
  }
  return <Stack gap={6}>
    <PageHeader title="Create a team" description="A shared home for your projects and members." />
    <Card><CardBody><form onSubmit={submit}><Stack gap={4}>
      <TextField label="Team name" value={name} required placeholder="Acme" onChange={(event) => {
        setName(event.target.value);
        if (!slugEdited) setSlug(event.target.value.toLowerCase().trim().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, ''));
      }} />
      <TextField label="Team identifier" hint="A unique identifier, using lowercase letters, numbers and hyphens." required value={slug} onChange={(event) => { setSlugEdited(true); setSlug(event.target.value); }} />
      {error ? <Alert tone="danger">{error}</Alert> : null}
      <Cluster justify="flex-end"><Link className="ds-button ds-button--secondary ds-button--md" to="/teams">Cancel</Link><Button type="submit" loading={busy} disabled={!name.trim() || !slug.trim()}>Create team</Button></Cluster>
    </Stack></form></CardBody></Card>
  </Stack>;
}
