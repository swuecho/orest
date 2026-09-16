// Nominal identifier types, owned at the hand-written boundary.
//
// The OpenAPI contract names each identifier scalar (`x-brand` / `x-component-name`), so
// the generated client emits a *structural* alias (`ProjectId = string`). Nominality —
// the guarantee that an `EntryId` cannot be passed where a `ProjectId` is expected — is
// a data-layer concern, not a projection concern, so it lives here instead of being
// patched into the generated output. Each `asXId` is the one place an untrusted string
// (a route param, a form value, a server payload field) becomes a branded id.
//
// There is one entry per `x-brand` component in the contract; add a line when a new
// identifier kind is introduced. Naming the wire alias in the import means deleting the
// component fails this file rather than silently widening the brand to `string`.
import type {
  ActivityId as WireActivityId,
  ApiKeyId as WireApiKeyId,
  CommentId as WireCommentId,
  EntryId as WireEntryId,
  ProjectId as WireProjectId,
  TeamId as WireTeamId,
  UserId as WireUserId,
} from '@api';

export type ActivityId = WireActivityId & { readonly __brand: 'ActivityId' };
export type ApiKeyId = WireApiKeyId & { readonly __brand: 'ApiKeyId' };
export type CommentId = WireCommentId & { readonly __brand: 'CommentId' };
export type EntryId = WireEntryId & { readonly __brand: 'EntryId' };
export type ProjectId = WireProjectId & { readonly __brand: 'ProjectId' };
export type TeamId = WireTeamId & { readonly __brand: 'TeamId' };
export type UserId = WireUserId & { readonly __brand: 'UserId' };

export const asActivityId = (value: string): ActivityId => value as ActivityId;
export const asApiKeyId = (value: string): ApiKeyId => value as ApiKeyId;
export const asCommentId = (value: string): CommentId => value as CommentId;
export const asEntryId = (value: string): EntryId => value as EntryId;
export const asProjectId = (value: string): ProjectId => value as ProjectId;
export const asTeamId = (value: string): TeamId => value as TeamId;
export const asUserId = (value: string): UserId => value as UserId;
