import { useState, type FormEvent } from 'react';
import { Link, useNavigate, useParams } from 'react-router-dom';
import { asTeamId } from '@api/routes';
import {
  Alert,
  Button,
  Card,
  CardBody,
  Cluster,
  PageHeader,
  Stack,
  TextField,
} from '../design-system';
import { apiErrorMessage } from '../api/errors';
import { useWorkspace } from '../workspace/WorkspaceContext';

/** A dedicated project form, mirroring the team creation page. */
export function NewProjectPage() {
  const { team: teamParam } = useParams();
  const teamId = asTeamId(teamParam ?? '');
  const { team: findTeam, createProject } = useWorkspace();
  const team = findTeam(teamId);
  const navigate = useNavigate();
  const [name, setName] = useState('');
  const [slug, setSlug] = useState('');
  const [slugEdited, setSlugEdited] = useState(false);
  const [description, setDescription] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function submit(event: FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const project = await createProject(
        teamId,
        slug.trim(),
        name.trim(),
        description.trim() || undefined,
      );
      navigate(`/projects/${project.id}/entries`);
    } catch (caught) {
      setError(caught instanceof Error ? caught.message : apiErrorMessage(caught));
    } finally {
      setBusy(false);
    }
  }

  return (
    <Stack gap={6}>
      <PageHeader
        title="Create a project"
        description={team ? `A new project in ${team.name}.` : 'A new project in this team.'}
      />
      <Card>
        <CardBody>
          <form onSubmit={submit}>
            <Stack gap={4}>
              <TextField
                label="Project name"
                value={name}
                required
                placeholder="Checkout"
                onChange={(event) => {
                  setName(event.target.value);
                  if (!slugEdited) {
                    setSlug(
                      event.target.value
                        .toLowerCase()
                        .trim()
                        .replace(/[^a-z0-9]+/g, '-')
                        .replace(/^-|-$/g, ''),
                    );
                  }
                }}
              />
              <TextField
                label="Project identifier"
                hint="A globally unique identifier, using lowercase letters, numbers and hyphens."
                required
                value={slug}
                onChange={(event) => {
                  setSlugEdited(true);
                  setSlug(event.target.value);
                }}
              />
              <TextField
                label="Description"
                value={description}
                placeholder="Optional"
                onChange={(event) => setDescription(event.target.value)}
              />
              {error ? <Alert tone="danger">{error}</Alert> : null}
              <Cluster justify="flex-end">
                <Link className="ds-button ds-button--secondary ds-button--md" to={`/teams/${teamId}/projects`}>Cancel</Link>
                <Button type="submit" loading={busy} disabled={!name.trim() || !slug.trim()}>
                  Create project
                </Button>
              </Cluster>
            </Stack>
          </form>
        </CardBody>
      </Card>
    </Stack>
  );
}
