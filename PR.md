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

**"Handlers return an `App_effect.t`"**, a subsection of the quickstart, explains the
part newcomers find most confusing:

- what `'a App_effect.t` is: a promise of either the value to send or an `App_error`;
- why a handler can't just return its record;
- that `App_effect.return` wraps a value rather than ending the function;
- a table mapping FastAPI's `return`, `raise HTTPException(404)` and `await` to
  `App_effect.return`, `App_effect.fail` and `let*`;
- which `App_error` constructors give which statuses, and why raising an exception is
  wrong (it becomes an opaque 500);
- a compiled example endpoint that uses all three.

**New `make quickstart-check`, run by `make check` and so by CI.** It copies the
quickstart's dune stanza verbatim into a temporary directory and builds two programs
with it, then deletes the directory:

1. the first code block, the complete program a newcomer copies, with the project's
   warnings as they are;
2. every code block in the section, in order, so a later snippet is checked in the
   context it extends. Only the unused-value warning is off here, because a snippet's
   endpoint is unused until the reader adds it to the server list.

A missing section or block fails, so the check can't pass by finding nothing.

Two smaller changes:

- The README docs library links `lwt.unix` for the example's `Lwt_main.run`.
- The starter's README no longer points to the removed `Group` for shared tags.

## Why

A newcomer's first code was the 88-line starter. FastAPI's first page is a working
API in a few lines, and this gives orest-web the equivalent before the reference
sections.

A newcomer also meets `App_effect.return` in the first handler they read, with
nothing on the page saying what it is or why a plain `return` won't do.

The quickstart's OCaml was already compiled with the rest of the README. But that
README library already links every library the example needs, so a dune stanza that
leaves one out would still pass `make check`. That happened twice while writing this
PR:

- the first draft's stanza lacked `orest-web.openapi` and
  `orest-web.validation_support`;
- the stanza lacked `orest-web.app_kernel`, without which a reader's first
  `App_effect.fail (App_error.Not_found …)` doesn't compile.

Hence the separate check.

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
- **The `App_effect` example, run as written:** I served `find_greeting` (plus an
  endpoint that raises). `GET /greetings/ada` → 200; `GET /greetings/bob` → 404
  `{"error":"greeting","code":"not_found"}`; the raising endpoint → 500
  `{"code":"internal_error"}`. That matches what the section says.
- **The check fails when it should**, with each breakage applied to the README one at
  a time:

  | Breakage | Result |
  | --- | --- |
  | stanza missing `orest-web.app_kernel` | `This constructor has type App_error.t` |
  | stanza missing `orest-web.openapi` | `Unbound module Openapi` |
  | section renamed | `no dune block in the "## Quickstart" section` |
  | type error in the `App_effect` snippet | type error |
  | unused value in the copyable program | warning 32 as an error |

  It passes again on the README as committed, and leaves no directory behind.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
