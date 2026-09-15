// Coercions from an untrusted string into a branded identifier.
//
// The generated client marks each identifier kind as a nominal type, so a route param
// or a form value — always a plain string — must be cast here at the boundary into the
// typed layer. There is one per `x-brand` component in the contract; add a line when a
// new identifier kind is introduced.
import type {
  ActivityId,
  ApiKeyId,
  CommentId,
  EntryId,
  ProjectId,
  TeamId,
  UserId,
} from '@api';

export const asActivityId = (value: string): ActivityId => value as ActivityId;
export const asApiKeyId = (value: string): ApiKeyId => value as ApiKeyId;
export const asCommentId = (value: string): CommentId => value as CommentId;
export const asEntryId = (value: string): EntryId => value as EntryId;
export const asProjectId = (value: string): ProjectId => value as ProjectId;
export const asTeamId = (value: string): TeamId => value as TeamId;
export const asUserId = (value: string): UserId => value as UserId;
