# Reading guide

Two generated indices make most questions answerable without tracing code. Start with
the one that matches the question, then follow it to the file it names.

| Question | Read |
| --- | --- |
| Which library may depend on which? | [Architecture map](architecture-map.md) (`make architecture`) |
| Which file owns this module? | [Module map](module-map.md) (`make module-map`) |
| What changed on this branch, and what should I check? | `make review` |

Read the diff, then the `.mli` of each changed module, then the tests that pin the
behaviour. The implementation is the least informative part; the interface and the tests
are the specification.

## Where to start by task

- **Build your first API:** [Your first API in 15 minutes](first-api-in-15-minutes.md)
  and [`starter/README.md`](../../starter/README.md).
- **Learn the endpoint DSL with a running example:**
  [Executable endpoint tutorial](type-indexed-endpoint-tutorial.md), checked with
  `make docs-examples` (also part of `make check`).
- **Understand the framework architecture:** [`orest-web/README.md`](../../orest-web/README.md)
  and [Dependency and directory guide](dependency-and-directory-guide.md).
- **Learn request and response codecs:** [Request and response codecs, step by
  step](codec-derivers-tutorial.md), and the [`[@check]` field-rule
  reference](check-syntax.md), both checked with `make docs-examples`.
- **Design endpoints and DTOs:** [Endpoint combinator pattern](endpoint-combinator-pattern.md)
  and [DTO convention](dto-convention.md).
- **Use typed clients and contract checks:** [Typed OCaml client](ocaml-client.md),
  [Generated TypeScript client](typescript-client.md), and
  [Contract checks and the mock server](contract-checks.md).
- **Configure telemetry and deadlines:**
  [Request deadlines and telemetry](observability-and-deadlines.md).
- **Set up a local dev environment:** [Project setup](setup.md).
