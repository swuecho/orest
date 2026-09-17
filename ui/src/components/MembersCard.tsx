import { useState, type FormEvent } from 'react';
import {
  Badge,
  Button,
  Card,
  CardBody,
  CardHeader,
  Cluster,
  EmptyState,
  ConfirmDialog,
  SelectField,
  Table,
  TextField,
  useToast,
} from '../design-system';
import { ASSIGNABLE_ROLES, roleLabel, type Role } from '../workspace/roles';
import type { UserDirectory } from '../workspace/useUserDirectory';
import { PlusIcon, UsersIcon } from './icons';
import { formatDateTime } from '../lib/format';

/** The shape both team and project member lists share. */
export type MemberRow = { userId: string; role: Role; createdAt: string };

type MembersCardProps = {
  title?: string;
  /** Caption explaining whether these roles apply to a team or a single project. */
  description?: string;
  members: MemberRow[];
  directory: UserDirectory;
  canManage: boolean;
  /** Persists the member and resolves `true` when the change was applied. */
  addMember: (userId: string, role: Role) => Promise<boolean>;
  /** Removes the member and resolves `true` when the change was applied. */
  removeMember: (userId: string) => Promise<boolean>;
  emptyTitle?: string;
  emptyDescription?: string;
};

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
  const [role, setRole] = useState<Role>('member');
  const [busy, setBusy] = useState(false);
  const [pendingRemoval, setPendingRemoval] = useState<MemberRow | null>(null);

  async function onAdd(event: FormEvent) {
    event.preventDefault();
    const id = directory.resolve(userId);
    if (!id) {
      toast.error('Choose a person from the directory or enter a valid user ID.');
      return;
    }
    setBusy(true);
    const applied = await addMember(id, role);
    setBusy(false);
    if (!applied) return;
    setUserId('');
    toast.success(`Saved access for ${directory.name(id)}.`);
  }

  async function onRemove(id: string) {
    const applied = await removeMember(id);
    if (applied) toast.success(`Removed direct access for ${directory.name(id)}.`);
  }

  const ownerCount = members.filter((member) => member.role === 'owner').length;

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
                <td className="ds-muted ds-small"><time dateTime={member.createdAt}>{formatDateTime(member.createdAt)}</time></td>
                <td>
                  {canManage ? (
                    <Button
                      variant="danger-ghost"
                      size="sm"
                      disabled={member.role === 'owner' && ownerCount <= 1}
                      title={member.role === 'owner' && ownerCount <= 1 ? 'A project or team must keep at least one owner.' : 'Remove direct access'}
                      onClick={() => setPendingRemoval(member)}
                    >
                      Remove access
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
                label="Person"
                value={userId}
                onChange={(event) => setUserId(event.target.value)}
                placeholder="Username, email, or user ID…"
                list="member-directory"
                autoComplete="off"
              />
              <datalist id="member-directory">
                {directory.users.filter((user) => !members.some((member) => member.userId === user.id)).map((user) => (
                  <option key={user.id} value={user.username} />
                ))}
              </datalist>
              <SelectField
                label="Role"
                value={role}
                onChange={(event) => setRole(event.target.value as Role)}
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
      <ConfirmDialog
        open={Boolean(pendingRemoval)}
        tone="danger"
        title={`Remove ${pendingRemoval ? directory.name(pendingRemoval.userId) : ''}?`}
        description="This removes direct access only. Access inherited from the team is not affected."
        confirmLabel="Remove access"
        onConfirm={() => {
          if (pendingRemoval) void onRemove(pendingRemoval.userId);
          setPendingRemoval(null);
        }}
        onCancel={() => setPendingRemoval(null)}
      />
    </Card>
  );
}
