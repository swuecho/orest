<!-- Pull request description. Follows .github/pull_request_template.md. The
     update-pr-body job copies this file into the pull request body on every push. -->

# Open the framework README with a one-file quickstart

## What changed

`orest-web/README.md` now opens with a **Quickstart**: a complete API in about 30
lines of one file, the dune stanza to build it, and the `curl` commands to try it.
The file has:

- a `GET /hello/:name` with a typed path parameter;
- a `POST /greetings` whose body is checked by a `[@validate]` field, answering 201
  (or 422 naming the field);
- the OpenAPI document at `/docs`.

**New `make quickstart-check`, run by `make check` and so by CI.** It copies the
quickstart's code block and dune stanza verbatim into a temporary directory, builds
the executable they describe, and deletes the directory. A missing section or block
fails, so the check can't pass by finding nothing.

Two smaller changes:

- The README docs library links `lwt.unix` for the example's `Lwt_main.run`.
- The starter's README no longer points to the removed `Group` for shared tags.

## Why

A newcomer's first code was the 88-line starter. FastAPI's first page is a working
API in a few lines, and this gives orest-web the equivalent before the reference
sections.

The quickstart's OCaml was already compiled with the rest of the README. But that
README library already links every library the example needs, so a dune stanza that
leaves one out would still pass `make check`. The first draft's stanza had exactly
that bug, hence the separate check.

## Contract and architecture

No contract, route index or architecture change. The non-documentation changes:

- one library in the docs test's `dune`;
- the `quickstart-check` target and `scripts/quickstart_check.sh`;
- a `.gitignore` line for the check's temporary directory.

## Verification

- `make check` passes, ending with `quickstart in orest-web/README.md builds as
  written`.
- **Built and run as written:** I copied the README's OCaml block and dune stanza
  into a scratch directory, started the server on :8080, and ran the README's `curl`
  lines. Results: `GET /hello/ada` → 200 `{"message":"Hello, ada"}`; a valid
  `POST /greetings` → 201; an empty name → 422 naming the field; `/docs` → 200;
  `/openapi.json` lists both routes.
- **The check fails when it should:**
  - with a stanza missing `orest-web.openapi`, the original bug: `Unbound module
    Openapi`;
  - with the section renamed: `no main.ml block in the "## Quickstart" section`.

  It passes again on the README as committed, and leaves no directory behind.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
