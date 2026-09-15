# Frontend data layer

The UI does not hand-write request plumbing. The endpoint contract is the single
source, and `client/openapi-ts.config.ts` generates the layers below from it:

| Plugin | Output | Alias | What it gives the UI |
| --- | --- | --- | --- |
| `@hey-api/typescript` | `types.gen.ts` | `@api` (types) | Models and per-operation `*Data`, `*Response`, `*Error` types. |
| `@hey-api/client-fetch` + `@hey-api/sdk` | `sdk.gen.ts`, `client.gen.ts` | `@api` | The fetch client and one function per operation. |
| `zod` | `zod.gen.ts` | `@api/zod` | Runtime schemas for every component, for validating at the edge. |
| `@tanstack/react-query` | `@tanstack/react-query.gen.ts` | `@api/query` | `queryOptions`, `infiniteQueryOptions`, and mutation options per operation. |

Two post-processing scripts add a fourth module outside the plugin pipeline.
`scripts/brand_types.mjs` rewrites the identifier aliases into nominal types in
both `types.gen.ts` and `zod.gen.ts`, and `scripts/generate_routes.mjs` emits
`routes.gen.ts`, aliased as `@api/routes`.
That module exports the `asProjectId` / `asUserId` / … coercions for turning an
untrusted string (a route param, a form value) into the matching branded id, plus
one typed URL builder per operation. See
[Generated TypeScript client](typescript-client.md) for both.

Because the query keys and query functions come from the contract, a rename, a
new required parameter, or a changed payload shape is a TypeScript error at the
call site rather than a runtime surprise. Nothing in the generated directory is
committed; regenerate with `make client` (or `make dev-ui`).

## Queries

Prefer a generated `*Options` value over a hand-written `useEffect`. It carries
the query key, the request, and the response type together:

```tsx
import { useQuery } from '@tanstack/react-query';
import { listProjectUsersOptions } from '@api/query';

const query = useQuery(listProjectUsersOptions({ path: { project: projectId } }));
query.data?.users; // UserSummary[] | undefined
query.isPending;   // boolean
query.error;       // ErrorMessage | null (typed from the contract)
```

`useUserDirectory` (`ui/src/workspace/useUserDirectory.ts`) is the reference:
it replaced a `useEffect` + `useState` pair with `useQuery` and keeps its public
shape, so call sites did not change. The generated `*InfiniteOptions` variant is
the building block for paginated lists.

## Errors

The SDK is generated with `throwOnError`. For TanStack Query that means a failed
request rejects with:

- the **parsed JSON error body** (`{ error, code, details? }`) when the server
  answers a documented error status, and
- an **`Error`** for a transport or network failure.

`code` is a stable, machine-readable value derived from the error constructor
(never from the message), documented as a union in the generated `ErrorMessage`
type. Branch on it instead of matching strings:

```ts
import { apiErrorCode, apiErrorMessage } from '../api/errors';

switch (apiErrorCode(error)) {
  case 'not_found':
    return notFoundView();
  case 'conflict':
    return conflictView();
  case 'invalid_input':
    return fieldErrors(error);
  default:
    return toast.error(apiErrorMessage(error));
}
```

A registered application error uses its registered name as its code. The
TypeScript union grows with the registry, so a new code is a compile error at
any exhaustive switch. Codes are coarse on purpose: `unauthorized` covers a
missing token, an invalid token, and bad credentials, all answered with 401.

`ui/src/api/queryClient.ts` retries a transport failure (no `code`) or
`unavailable`, and never a documented 4xx. `apiErrorMessage`
(`ui/src/api/errors.ts`) turns either shape into one readable line, including
validation `details`.

## Validating responses

Zod schemas let the UI fail loudly in development when the server and the
contract disagree, instead of rendering `undefined`:

```ts
import { zRegistryEntry } from '@api/zod';

const entry = zRegistryEntry.parse(payload);
```

Use this at trust boundaries (a hand-written fetch, a WebSocket message, data
read from storage). The generated id schemas are branded too, so
`zRegistryEntry.parse(payload)` yields the contract type rather than a
structurally similar object with plain strings: its `id` is an `EntryId` and the
result is assignable to `RegistryEntry`. Generated queries already return the
contract type; `ui/src/workspace/navigation.ts` validates the persisted scope
selection this way rather than casting it.

## Provider

`ui/src/main.tsx` installs one `QueryClientProvider`. Its defaults live in
`ui/src/api/queryClient.ts`: a 30 second `staleTime`, no refetch-on-focus, and
transport-only retries. Adjust caching per query by passing options alongside
the generated value, e.g. `useQuery({ ...listProjectsOptions(), staleTime: 0 })`.

## Adoption in the UI

Reads use the generated `*Options` with `useQuery`, and writes use the generated
`*Mutation` with `useMutation` plus `queryClient.invalidateQueries` for the lists
they change:

```tsx
const entries = useQuery(listProjectRegistryEntriesOptions({ path, query }));
const create = useMutation(createProjectRegistryEntryMutation());
create.mutate(vars, {
  onSuccess: () => queryClient.invalidateQueries({
    queryKey: listProjectRegistryEntriesQueryKey({ path: { project } }),
  }),
  onError: (error) => toast.error(apiErrorMessage(error)),
});
```

- `useWorkspace` reads `/api/me` with `getMeOptions`; `reload` invalidates
  `getMeQueryKey` instead of re-running a manual loader, and team/project creation
  uses generated mutations.
- `EntriesPage`, `ApiKeysPage`, `TeamPage`, and `ProjectSettingsPage` read with
  generated queries and write with generated mutations, invalidating the query
  keys they affect.
- `EntryPage` reads the detail, versions, tag catalogue, comments, activity, a
  selected version, and a resolved tag with queries, and its writes are generated
  mutations that invalidate the affected keys. Its local drafts are seeded once per
  entry, so a background refetch cannot clobber an edit in progress.
- `AuthContext` restores the session with `getCurrentUserOptions` and logs in or
  registers with generated mutations.
- `useUserDirectory` reads the project/team user directory with a query.
- `navigation.ts` validates the `localStorage` scope selection with a Zod schema.

The hand-written `useApi` helper and `result.ts` were removed once the last page
migrated; `ApiError` now lives in `api/errors.ts`.

## Development loop

Run the API and the UI in two shells:

```sh
make dev      # database, migrations, API on :8080 (restarts on edits)
make dev-ui   # regenerate the client, then Vite on :5173
```

`make dev-ui` regenerates the typed client before starting Vite, then keeps a
watcher running that polls the API's `/openapi.json`. When a backend edit makes
`make dev` restart the API with a changed contract, the watcher rewrites
`client/src/generated` and Vite reloads, so no manual `make client` is needed.
The watcher (`scripts/watch_client.mjs`) compares document content, so a
formatting-only difference does not trigger a rebuild. Run `make client-watch`
to get the same behavior with a separately started UI; set `PORT` if the API is
not on the default `8080`.

To work on the UI without a database, run `make mock` instead of `make dev`: it
serves an example for every documented operation on the same `:8080`, from the
same in-process ports as the OpenAPI export (`scripts/mock_server.ml`).

Both targets export the contract through a dedicated `_build_client` directory
(`CLIENT_BUILD_DIR`). Sharing the API watcher's `_build_dev` instead makes the
export attach to that watcher's Dune RPC and hang, so the two commands can run
side by side only because their build directories differ.
