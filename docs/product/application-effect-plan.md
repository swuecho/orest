# Reader + Result + Lwt application effect plan

## Status

This document is a design and migration plan. It does not imply that every
application service must use the proposed effect. The implementation should
begin with a small pilot and be retained only if it produces clearer programs,
stronger tests, or useful policy composition.

## Summary

Introduce a small application effect with the following meaning:

```ocaml
type ('environment, 'error, 'value) t =
  'environment -> ('value, 'error) result Lwt.t
```

An operation of this type:

- declares the environment of capabilities it needs;
- can fail with an expected, typed error;
- can asynchronously produce a successful value;
- does not start its asynchronous work until an environment is supplied and
  the operation is run.

This is an OCaml `Reader + Result + Lwt` effect. It is conceptually similar to
`ZIO[R, E, A]`, while remaining a small project-owned abstraction rather than
attempting to reproduce the ZIO runtime.

The effect should initially be used only inside the application layer. Dream
controllers, endpoint descriptors, outbound ports, PostgreSQL adapters, domain
functions, and generated SQL should keep their existing interfaces.

## Goals

- Make the dependencies of application programs explicit in their types.
- Separate a business program from the environment used to execute it.
- Preserve typed application failures through `App_error.t`.
- Preserve Lwt exceptions and cancellation rather than converting them into
  expected application failures.
- Make clock, randomness, password hashing, repositories, and future runtime
  policies easy to replace in tests.
- Provide a small set of reusable composition operations.
- Preserve the current controller-facing service APIs during the pilot.
- Allow incremental adoption by complex services without forcing trivial
  services to use the abstraction.

## Non-goals

- Reimplement ZIO in OCaml.
- Introduce a global service locator.
- Put every repository and runtime service into one universal environment.
- Replace the ports-and-adapters architecture.
- Convert pure domain functions into effects.
- Convert Caqti or generated query APIs into the application effect.
- Hide unexpected exceptions in `App_error.t`.
- Add concurrency, retry, timeout, tracing, or resource-management frameworks
  before the core abstraction has demonstrated value.

## Architectural boundary

The initial dependency flow remains:

```text
Dream controller
    |
    | calls a provided service
    v
Application program: Reader + Result + Lwt
    |
    | invokes ordinary port functions
    v
Outbound port: ('a, App_error.t) result Lwt.t
    |
    v
Infrastructure adapter: Caqti and PostgreSQL
```

Ports remain the interoperability boundary. An application program lifts a
port operation into `App_effect.t` when it needs to call it.

## Phase 1: Core effect module

Add:

```text
lib/application/app_effect.ml
lib/application/app_effect.mli
```

Keep the foundational type generic:

```ocaml
type ('environment, 'error, 'value) t =
  'environment -> ('value, 'error) result Lwt.t
```

Application modules may define a local alias when useful:

```ocaml
type ('environment, 'value) app =
  ('environment, App_error.t, 'value) App_effect.t
```

### Constructors

The first API should provide:

```ocaml
val succeed :
  'value ->
  ('environment, 'error, 'value) t

val fail :
  'error ->
  ('environment, 'error, 'value) t

val from_result :
  ('value, 'error) result ->
  ('environment, 'error, 'value) t

val from_lwt :
  (unit -> 'value Lwt.t) ->
  ('environment, 'error, 'value) t

val from_result_lwt :
  (unit -> ('value, 'error) result Lwt.t) ->
  ('environment, 'error, 'value) t
```

The Lwt constructors accept thunks rather than promises that have already been
created. Lwt work can start when a promise is constructed; requiring a thunk
keeps effect execution behind `run`.

### Environment operations

Provide:

```ocaml
val environment :
  ('environment, 'error, 'environment) t

val asks :
  ('environment -> 'value) ->
  ('environment, 'error, 'value) t

val local :
  ('outer -> 'inner) ->
  ('inner, 'error, 'value) t ->
  ('outer, 'error, 'value) t
```

`asks` retrieves a capability or configuration value. `local` lets a program
that needs a smaller environment run inside a larger environment through an
explicit projection.

Example:

```ocaml
let current_time =
  App_effect.asks (fun environment ->
    Runtime.Clock.now environment.clock)
```

### Composition operations

Provide:

```ocaml
val map :
  ('value -> 'next) ->
  ('environment, 'error, 'value) t ->
  ('environment, 'error, 'next) t

val bind :
  ('environment, 'error, 'value) t ->
  ('value -> ('environment, 'error, 'next) t) ->
  ('environment, 'error, 'next) t

val map_error :
  ('error -> 'next_error) ->
  ('environment, 'error, 'value) t ->
  ('environment, 'next_error, 'value) t

val catch :
  ('environment, 'error, 'value) t ->
  ('error -> ('environment, 'next_error, 'value) t) ->
  ('environment, 'next_error, 'value) t
```

Also provide syntax operators:

```ocaml
module Syntax : sig
  val ( let* ) :
    ('environment, 'error, 'value) t ->
    ('value -> ('environment, 'error, 'next) t) ->
    ('environment, 'error, 'next) t

  val ( let+ ) :
    ('environment, 'error, 'value) t ->
    ('value -> 'next) ->
    ('environment, 'error, 'next) t
end
```

The API should stay deliberately small. Helpers should be added only after
repeated use demonstrates that they represent shared control flow.

### Running an effect

Provide:

```ocaml
val run :
  'environment ->
  ('environment, 'error, 'value) t ->
  ('value, 'error) result Lwt.t
```

Conceptually:

```ocaml
let run environment operation = operation environment
```

`run` marks the interpreter boundary at which a program receives concrete
dependencies and begins executing.

## Error, exception, and cancellation semantics

The typed error channel represents expected application failures. It must not
indiscriminately absorb defects or cancellation.

The core effect should follow these rules:

- `Error error` represents an expected typed failure.
- An unexpected exception remains a failed Lwt promise with its backtrace.
- `Lwt.Canceled` remains cancellation.
- `bind`, `map`, `map_error`, and `catch` handle only the typed result channel.
- Infrastructure adapters remain responsible for translating understood
  database failures into application-facing errors.
- The core module must not include a general automatic
  `exn -> App_error.Infrastructure_failure` conversion.

The three outcome classes remain distinct:

```text
Expected failure     Error App_error.t
Unexpected defect    Failed Lwt promise
Cancellation         Canceled Lwt promise
```

If controlled exception lifting is eventually required, make classification
explicit:

```ocaml
val attempt :
  map_exception:(exn -> 'error) ->
  (unit -> 'value Lwt.t) ->
  ('environment, 'error, 'value) t
```

This helper should be used only where the caller understands how to classify
the possible exceptions.

## Phase 2: Test the core effect

Add focused semantic tests before migrating production services.

### Laziness

Constructing an effect must not execute the underlying operation:

```ocaml
let executed = ref false

let operation =
  App_effect.from_result_lwt (fun () ->
    executed := true;
    Lwt.return (Ok 42))
```

Before `run`, `executed` must be false. After `run`, it must be true.

### Successful composition

Verify that `bind` passes the successful value to the next operation and that
`map` transforms only successful values.

### Short-circuiting

Verify that a failed operation prevents subsequent operations from running.

### Environment access

Verify that `environment` and `asks` read the environment supplied to `run`,
not a captured global value.

### Local projection

Verify that `local` can execute a small-environment program inside a larger
environment.

### Error transformation and recovery

Verify `map_error` and `catch` for typed errors.

### Exception preservation

Verify that an unexpected exception remains a failed Lwt promise and is not
converted to `Error`.

### Cancellation preservation

Verify that cancellation is not converted to a typed error or accidentally
recovered by `catch`.

These tests define the semantic contract of the effect and should remain even
if the internal implementation changes.

## Phase 3: User-service pilot

The user service is the preferred first pilot because it uses two repository
ports, a clock, password hashing, token configuration, branching failures, and
several multi-step workflows.

### Feature-specific environment

Define an environment owned by `Realworld_user_service`:

```ocaml
type environment = {
  users : Realworld_user_port.t;
  profiles : Realworld_profile_port.t;
  clock : Runtime.Clock.t;
  password_hashing : Runtime.Password_hashing.t;
  token_secret : string;
}
```

Do not place this record in a global application environment. Its narrowness
documents exactly what user workflows may access.

### Program representation

Define:

```ocaml
type 'value effect =
  (environment, App_error.t, 'value) App_effect.t

type program = {
  register :
    Realworld_user_input.registration ->
    (Realworld.user * string) effect;

  login :
    Realworld_user_input.credentials ->
    (Realworld.user * string) effect;

  authenticate :
    string ->
    Realworld.user effect;

  update :
    User_id.t ->
    Realworld_user_input.update ->
    (Realworld.user * string) effect;
}
```

A representative operation would look like:

```ocaml
let register input =
  let open App_effect.Syntax in
  let* environment = App_effect.environment in
  let* email_owner =
    App_effect.from_result_lwt (fun () ->
      environment.users.by_email input.email)
  in
  match email_owner with
  | Some _ ->
      App_effect.fail (App_error.Conflict "email")
  | None ->
      (* Continue the workflow. *)
      ...
```

### Preserve the controller-facing service API

The pilot should not force Reader types into the web layer. Preserve the
existing service type:

```ocaml
type t = {
  register :
    Realworld_user_input.registration ->
    (Realworld.user * string, App_error.t) result Lwt.t;
  (* ... *)
}
```

Add a provider that interprets the program:

```ocaml
val provide : environment -> program -> t
```

Conceptually:

```ocaml
let provide environment program =
  {
    register =
      (fun input ->
        App_effect.run environment (program.register input));
    login =
      (fun input ->
        App_effect.run environment (program.login input));
    authenticate =
      (fun token ->
        App_effect.run environment (program.authenticate token));
    update =
      (fun user_id input ->
        App_effect.run environment (program.update user_id input));
  }
```

Production wiring becomes:

```ocaml
let user_environment =
  Realworld_user_service.
    {
      users = user_repository;
      profiles = profile_repository;
      clock;
      password_hashing = Password_hasher.runtime;
      token_secret = config.jwt_secret;
    }
in
let users =
  Realworld_user_service.provide
    user_environment
    Realworld_user_service.program
```

Controllers continue to call a conventional service record and require no
effect-specific changes.

### User-program tests

Build a deterministic environment:

```ocaml
let test_environment =
  {
    users = fake_users;
    profiles = fake_profiles;
    clock = Runtime.Clock.create ~now:(fun () -> 1_000.);
    password_hashing =
      Runtime.Password_hashing.create
        ~hash:(fun password -> "hashed:" ^ password)
        ~verify:(fun ~password encoded ->
          String.equal encoded ("hashed:" ^ password));
    token_secret = "test-secret";
  }
```

Run programs directly:

```ocaml
App_effect.run test_environment
  (Realworld_user_service.program.register registration)
```

Test at least:

- registration reads the repositories in the expected order;
- a duplicate email prevents username lookup, hashing, and insertion;
- a duplicate username prevents hashing and insertion;
- registration hashes through the supplied password service;
- login verifies through the supplied password service;
- issued and verified tokens use the supplied clock;
- repository errors propagate without being rewritten;
- a failed operation prevents later effects from executing.

## Phase 4: Article-service pilot

Migrate the article service only after the user-service pilot is passing and
readable.

Its environment should be narrow:

```ocaml
type environment = {
  articles : Realworld_article_port.t;
  randomness : Runtime.Randomness.t;
}
```

Article creation reads randomness through the environment:

```ocaml
let create ~author_id article =
  let open App_effect.Syntax in
  let* environment = App_effect.environment in
  let suffix =
    Runtime.Randomness.bytes environment.randomness 4
    |> Hex.of_string
    |> Hex.show
  in
  let slug =
    Slug.with_suffix
      ~title:(Article_title.to_string article.title)
      ~suffix
  in
  ...
```

The update, delete, favorite, and unfavorite workflows will test whether the
effect improves multi-step repository composition and typed authorization
failures.

As with the user service, provide the article program at the composition root
and preserve the current controller-facing API.

## Keep ports concrete

Keep port functions in their existing form:

```ocaml
Email.t ->
Realworld.login_record option result_lwt
```

Do not initially change them to return `App_effect.t`. Repository adapters
already capture their database dependency during construction, and making the
Reader effect part of every port would spread the abstraction into
infrastructure without improving application dependency visibility.

Application programs lift port calls explicitly:

```ocaml
App_effect.from_result_lwt (fun () ->
  environment.users.by_email email)
```

If this becomes repetitive, add a local application helper:

```ocaml
let call operation = App_effect.from_result_lwt operation
```

Do not change the core effect API solely to conceal one layer of adaptation.

## Avoid a global environment

Do not introduce an environment resembling:

```ocaml
type environment = {
  database : Database.t;
  users : Realworld_user_port.t;
  profiles : Realworld_profile_port.t;
  articles : Realworld_article_port.t;
  comments : Realworld_comment_port.t;
  tags : Realworld_tag_port.t;
  clock : Runtime.Clock.t;
  randomness : Runtime.Randomness.t;
  password_hashing : Runtime.Password_hashing.t;
  config : Config.t;
}
```

This would let every application operation access every dependency and would
weaken the current narrow-port discipline. It would be a service locator
disguised as Reader.

Prefer feature-specific or use-case-specific environments:

```text
User environment       users + profiles + clock + password hashing
Article environment    articles + randomness
Comment environment    comments + article lookup
Profile environment    profiles
```

When a larger program invokes a smaller one, use `local` with an explicit
projection from the larger environment to the smaller one.

## Phase 5: Evaluate before wider adoption

After the user and article pilots, evaluate the abstraction against concrete
criteria.

Continue adoption only if it provides several of these benefits:

- less dependency plumbing in multi-step workflows;
- clearer dependency requirements;
- easier deterministic testing;
- improved separation between program definition and execution;
- reusable timeout, tracing, or finalization policies;
- less repetitive `Lwt_result` handling;
- easier composition between application workflows.

Stop or roll back if it produces:

- larger and harder-to-read signatures;
- environments that merely duplicate constructor arguments;
- excessive lifting of `result Lwt.t` operations;
- confusing type-inference failures;
- a global environment containing all repositories;
- effect terminology leaking into the domain or HTTP layers;
- no meaningful improvement in testing or composition.

Trivial services should not be migrated merely for consistency. For example,
the tag service currently delegates one function directly to its repository;
Reader would add no value unless a future cross-cutting requirement changes
that workflow.

At the end of the pilots, make an explicit decision:

1. Adopt the effect for complex application services.
2. Retain it only for the workflows where it has demonstrated value.
3. Remove it and keep constructor injection if that remains clearer.

## Phase 6: Optional policies

Add policies only after the core effect and service pilots are stable.

### Timeout

```ocaml
val timeout :
  seconds:float ->
  on_timeout:'error ->
  ('environment, 'error, 'value) t ->
  ('environment, 'error, 'value) t
```

Timeout must preserve ordinary success, typed failure, unexpected exceptions,
and cancellation semantics.

### Retry

```ocaml
val retry :
  policy:Retry_policy.t ->
  retry_if:('error -> bool) ->
  ('environment, 'error, 'value) t ->
  ('environment, 'error, 'value) t
```

Retry remains opt-in. It should be limited to classified transient failures
and operations known to be safe to repeat. Writes must not be retried without
an idempotency strategy.

### Finalization

```ocaml
val ensuring :
  (unit -> unit Lwt.t) ->
  ('environment, 'error, 'value) t ->
  ('environment, 'error, 'value) t
```

This should use `Lwt.finalize` and run its finalizer after success, typed
failure, exception, or cancellation.

### Contextual logging

A narrow environment may eventually include a logging or request-context
capability. Application programs can then annotate operations without
depending on Dream request values.

None of these policies belongs in the first implementation. Adding them before
the pilot would turn a small abstraction into an unproven framework.

## Expected files for the complete pilot

```text
lib/application/app_effect.ml
lib/application/app_effect.mli
lib/application/realworld_user_service.ml
lib/application/realworld_user_service.mli
lib/application/realworld_article_service.ml
lib/application/realworld_article_service.mli
bin/main.ml
test/app_effect_test.ml
test/realworld_user_service_test.ml
test/realworld_article_service_test.ml
test/dune
docs/product/application-effect-plan.md
README.md
```

No domain, web, port, or infrastructure signature should need to change during
the pilot.

## Delivery sequence

Implement the proposal in four independently reviewable increments:

1. Add `App_effect` and its semantic tests without migrating a production
   service.
2. Convert the user service internally while preserving its public API.
3. Add deterministic user-program tests and update production wiring.
4. Convert the article service, add its program tests, and evaluate whether the
   abstraction should be retained or expanded.

Each increment must pass:

```sh
dune build @all
dune runtest
```

The first implementation should favor transparent code over completeness. The
effect earns wider use only by making real application workflows clearer,
safer, or easier to test.
