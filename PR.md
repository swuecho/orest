<!-- Pull request description. Follows .github/pull_request_template.md. The
     update-pr-body job copies this file into the pull request body on every push. -->

# Improve the registry entry page and add owner-by-email

## What changed

The registry entry page is reworked around the tasks people actually do there, and the
project user directory now carries an email address so an owner can be added by address
instead of a numeric id.

**Adding an owner by email.** `UserSummary` gains `email`, and `Email` gains the same
`Wire.String_value` codec `Username` already has, so the derived record can carry it. The
team and project `users` queries select `u.email`. On the page, the owner form resolves a
typed email (also username or id) against the project directory and autocompletes it.

**Versions and tags are one section.** Tags render as badges on the version they point to,
each with a `×` to remove. Assignment is contextual: a `+ Tag` action on a version row
opens an inline tag field (project-catalogue autocomplete) whose target is the row, so the
version dropdown is gone. The form warns when the tag already points elsewhere
("This moves “prod” from v3."), and protected tags are hidden from the catalogue for users
who cannot move them.

**Version preview.** The preview has a Content/Changes toggle. `Changes` is a plain-text
line diff against the previous version (`ui/src/lib/diff.ts`, LCS, guarded for large
inputs), so it works for every format. Copy copies a version's content; Load into editor
drops an older version into the content editor.

**Saving.** The change note moved out of the form into a dialog opened by **Save new
version** (and `Cmd/Ctrl+S`). Save is disabled until the content differs. The metadata
description moved out of the Details dialog into the Content card and **auto-saves on
blur**; Details owns only visibility and status, and no longer commits a description draft.

**Entry page shell.** The Details panel is a dialog and the activity feed is a dialog
behind a header icon, so the page is one column. Added relative timestamps, retry buttons
on failed queries, a `latest` badge column, the content format inline with the Content
label, and an **API** dialog with copyable `…/resolve` URLs.

**Design system.** Added a generic `Dialog` (native `<dialog>`), shared with
`ConfirmDialog` through a `useModalDialog` hook, plus an `ActivityIcon`.

The tag-assignment activity summary now names the version. `Entry_port.assign` takes the
resolved `Entry_version.t` instead of a bare version id, so the adapter writes
`Assigned tag "prod" to version 3`; the tag history is readable without a lookup.

## Why

The owner field asked for a numeric user id, which nobody knows. The version and tag
cards were two lists that had to be cross-referenced, and tagging required picking a
version number from a dropdown disconnected from the row. Description and change-note
edits were buried in dialogs or a permanent field. The page also mixed a sticky sidebar
with a long central column.

Each change is scoped to one task: add an owner, tag a version, compare a version, save
content, read history.

## Contract and architecture

`make review` reports two breaking contract changes, both intended and additive:

```
breaking listProjectUsers: response 200 changed schema
breaking listTeamUsers: response 200 changed schema
2 breaking contract change(s)
```

The only contract change is a required `email: string` on the `UserSummary` component
(`contract/schemas.md`), reached through both directory endpoints. The diff tool flags any
success-response schema change as breaking; the field is additive, no operation was added,
removed, or re-pathed (still 57 operations), and the regenerated TypeScript client and UI
build against it. This is the deliberate way to make owner-by-email possible without a new
endpoint. `make contract-baseline` was run; the diff is two response digests plus one
schema-index line.

Nothing under `lib/application` gained a dependency; the change is a domain field, two
queries, and a port argument. The module map is unchanged (no new modules; two new UI
files are outside the OCaml map).

## Verification

- `make verify` (check + docs + check-client) passes.
- `make check` passes contract baseline, route/schema/error indices, endpoint
  conventions, hygiene, architecture rules and map, module map, docs graph, and trace.
- Tests extended:
  - `test/registry_test.ml` "user directory" asserts the directory exposes the email.
  - `test/registry_test.ml` "activity feed" asserts the tag summary names the version
    (`Assigned tag "dev" to version 2`).
- `make review` reports no review-risk warnings.

## Also in this branch

- `ui/src/lib/format.ts` adds `formatRelative` (absolute fallback beyond a week), used for
  versions and activity.
- `ui/src/components/CodeEditor.tsx` remeasures on resize, so an editor mounted in a
  hidden container lays out correctly when shown.
- `ui/src/components/MembersCard.tsx` accepts an email in its person field, since the
  shared directory resolver now matches email too.
