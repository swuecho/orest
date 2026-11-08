<!-- Pull request description. Follows .github/pull_request_template.md. The
     update-pr-body job copies this file into the pull request body on every push. -->

# Derived request codecs are values; whole-record checks use `and_then`

Stacked on #53 (the README quickstart), whose lines it edits. Review after #53; once
#53 merges, retarget this to `main`.

## What changed

- **`[@@deriving request_codec]` now defines `<name>_codec` as a ready codec value**
  instead of a function waiting for `~validate`. A body with nothing more to check is
  just `~body:greeting_request_codec`, where it used to be
  `~body:(greeting_request_codec ~validate:Validation.valid)`. Field constraints and
  `[@parse]`/`[@validate]` conversions still run inside it.
- **New `Api_codec.Request.and_then check codec`.** It runs `check` after the codec's
  own validation, for a rule that spans fields or a conversion into an application
  type: `create_request_codec |> Api_codec.Request.and_then validate_create`. The wire
  form, schema and encoding are unchanged.
  - It applies to a required body only. On an `optional` codec or `no_body` it raises
    `Invalid_argument`, because `check` would never see their value for a missing
    body. This mirrors how `optional` already rejects `no_body`.
- **Migrated every derived-codec use**, with `~validate` gone from derived codecs, so
  there's one way to add a whole-record step:
  - 8 that passed `Validation.valid` drop the argument: the workspace bodies, the
    quickstart and two doc examples;
  - 12 that passed a real validator now use `and_then`: account, API key, registry,
    the workspace tag, the starter and the tutorial.
- The hand-built `Api_codec.Request.make` and `form` keep `~validate`, since they
  construct a codec from scratch.

## Why

A reader asked why the quickstart's body had to be spelled
`~body:(greeting_request_codec ~validate:Validation.valid)`, repeating something that
looks automatic. The `~validate` argument existed for the minority of bodies with a
whole-record step, yet every use had to pass it, and 8 of the 20 derived codecs
passed the no-op.

Naming the codec in `~body` stays. OCaml has no runtime type information, so a spec
can't find a codec from the handler's type the way FastAPI does.

## Contract and architecture

No contract change: `make review` reports no review risks and the contract matches
the baseline (57 operations). Validation order and results are unchanged.

- **Breaking for framework users:** a derived `<name>_codec` is no longer a function.
  The fix is mechanical: `X_codec ~validate:Validation.valid` becomes `X_codec`, and
  `X_codec ~validate:f` becomes `X_codec |> Api_codec.Request.and_then f`.
- The module map gains a summary for `orest-web/test/codec_policy_test.ml`, which now
  has a header comment.

## Verification

- `make check` passes, including the compiled README, tutorial and
  derived-boundaries examples, and `make quickstart-check`.
- **New `test_and_then`** in `orest-web/test/codec_policy_test.ml` checks that:
  - `and_then` runs after the codec's validation and not when that validation fails;
  - its errors pass through;
  - schema, decoding and encoding are unchanged;
  - it rejects `optional` and `no_body` codecs.
- `test/derived_request_test.ml` and `test/dto_validation_test.ml` pass with the new
  spelling.
- **A local build issue, not caused by this change:** `make quickstart-check` once hit
  a dune "I/O error: main.pp.mli" in my own `_build`. Dune reported building that file
  while it was missing on disk. The same check passed three times in a row in a fresh
  build directory, and again after deleting `_build`, so it was stale local state
  rather than the check or this change.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
