import { useState, type FormEvent } from 'react';
import {
  Badge,
  Button,
  Card,
  CardBody,
  CardHeader,
  Cluster,
  EmptyState,
  SelectField,
  Table,
  TextField,
  useToast,
} from '../design-system';
import { ASSIGNABLE_ROLES, roleLabel } from '../workspace/roles';
import type { UserDirectory } from '../workspace/useUserDirectory';
import { PlusIcon, UsersIcon } from './icons';

/** The shape both team and project member lists share. */
export type MemberRow = { userId: string; role: string; createdAt: string };

type MembersCardProps = {
  title?: string;
  /** Caption explaining whether these roles apply to a team or a single project. */
  description?: string;
  members: MemberRow[];
  directory: UserDirectory;
  canManage: boolean;
  /** Persists the member and resolves `true` when the change was applied. */
  addMember: (userId: string, role: string) => Promise<boolean>;
  /** Removes the member and resolves `true` when the change was applied. */
  removeMember: (userId: string) => Promise<boolean>;
  emptyTitle?: string;
  emptyDescription?: string;
};

function formatDate(value: string): string {
  return new Date(value).toLocaleString();
}

/**
 * The member list + add form, shared by team and project scopes.
 *
 * The two scopes differ only in their endpoints, so the parent owns the API
 * calls (through `addMember` / `removeMember`) while this component owns the
 * table, the inline form, validation, and feedback.
 */
export function MembersCard({
  title = 'Members',
  description,
  members,
  directory,
  canManage,
  addMember,
  removeMember,
  emptyTitle = 'No members',
  emptyDescription,
}: MembersCardProps) {
  const toast = useToast();
  const [userId, setUserId] = useState('');
  const [role, setRole] = useState('member');
  const [busy, setBusy] = useState(false);

  async function onAdd(event: FormEvent) {
    event.preventDefault();
    const id = userId.trim();
    if (!/^[0-9]+$/.test(id) || Number(id) < 1) {
      toast.error('Enter a numeric user id.');
      return;
    }
    setBusy(true);
    const applied = await addMember(id, role);
    setBusy(false);
    if (!applied) return;
    setUserId('');
    toast.success(`Saved member #${id}.`);
  }

  async function onRemove(id: string) {
    const applied = await removeMember(id);
    if (applied) toast.success(`Removed member #${id}.`);
  }

  return (
    <Card>
      <CardHeader title={title} description={description} />
      {members.length === 0 ? (
        <EmptyState
          icon={<UsersIcon size={20} />}
          title={emptyTitle}
          description={emptyDescription}
        />
      ) : (
        <Table>
          <thead>
            <tr>
              <th>User</th>
              <th>Role</th>
              <th>Added</th>
              <th />
            </tr>
          </thead>
          <tbody>
            {members.map((member) => (
              <tr key={member.userId}>
                <td>{directory.name(member.userId)}</td>
                <td>
                  <Badge tone="neutral">{roleLabel(member.role)}</Badge>
                </td>
                <td className="ds-muted ds-small">{formatDate(member.createdAt)}</td>
                <td>
                  {canManage ? (
                    <Button variant="danger-ghost" size="sm" onClick={() => onRemove(member.userId)}>
                      Remove
                    </Button>
                  ) : null}
                </td>
              </tr>
            ))}
          </tbody>
        </Table>
      )}
      {canManage ? (
        <CardBody>
          <form onSubmit={onAdd}>
            <Cluster gap={3} align="flex-end">
              <TextField
                label="User id"
                value={userId}
                onChange={(event) => setUserId(event.target.value)}
                placeholder="42"
              />
              <SelectField
                label="Role"
                value={role}
                onChange={(event) => setRole(event.target.value)}
              >
                {ASSIGNABLE_ROLES.map((value) => (
                  <option key={value} value={value}>
                    {roleLabel(value)}
                  </option>
                ))}
              </SelectField>
              <Button type="submit" variant="secondary" loading={busy}>
                <PlusIcon size={15} />
                Add member
              </Button>
            </Cluster>
          </form>
        </CardBody>
      ) : null}
    </Card>
  );
}
