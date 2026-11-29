# Dune, opam, and the build model

An OCaml build involves several different systems that are easy to blur
together. The compiler checks modules. Dune constructs and executes a build
graph. opam selects and installs packages into a switch. Generators such as
PPX rewriters and qb-pg-parse create more OCaml source at different points in that
process.

This chapter builds a precise model of those responsibilities using this
repository as the running example.

## Learning objectives

After this chapter, you should be able to:

- distinguish an OCaml module, Dune library, Dune project, opam package, and
  opam switch;
- read the repository's library, executable, test, and PPX stanzas;
- explain wrapped and unwrapped libraries;
- predict what `dune build`, `@all`, `runtest`, and `fmt` do;
- distinguish committed generated source from transient PPX output;
- install development and test dependencies intentionally;
- understand local pins, version constraints, caches, and lock files;
- diagnose common “library not found,” stale build, and generation failures.

## The five layers

Start with five separate concepts:

```text
opam switch
  └── installed opam packages
        └── tools and libraries visible to Dune

Dune project
  └── Dune stanzas and dependency graph
        └── OCaml compilation units
              └── generated and handwritten source files
```

### OCaml compilation unit

A file named `email.ml` defines the compilation unit `Email`. An optional
`email.mli` declares the public interface that other units may use.

The compiler consumes units in dependency order. It does not search the
repository for arbitrary source files or install third-party libraries. Dune
calculates those inputs and invokes the compiler correctly.

### Dune library or executable

A Dune stanza groups compilation units into a build target and declares its
dependencies:

```lisp
(library
 (name lifecycle_support)
 (public_name orest-web.lifecycle)
 (wrapped false)
 (libraries lwt))
```

This creates the Dune library `lifecycle_support` (installed as
`orest-web.lifecycle`). It contains the source modules under `support/lifecycle/`
and depends on the Dune library `lwt`.

### Dune project

[`dune-project`](../../dune-project) identifies the source tree and the Dune
language used to interpret its configuration:

```lisp
(lang dune 3.12)
(name orest)
```

`(lang dune 3.12)` is a configuration-language version, not a request to
install exactly Dune 3.12. A newer compatible Dune can interpret that syntax.
The opam manifest separately requires Dune 3.19 or newer.

### opam package

An opam package is a distributable unit with metadata, dependencies, build
instructions, and version constraints. This repository's core package manifest is
[`orest-web.opam`](../../orest-web.opam); each companion package has its own.

The package name comes from the filename: `orest-web`. It does not need to
match the Dune project name or any Dune library name.

### opam switch

An opam switch is an isolated installed package universe. It normally contains:

- one OCaml compiler selection;
- Dune and development tools;
- installed third-party libraries;
- package pins and repository metadata.

Two shells in the same checkout can use different switches and therefore see
different compilers or library versions.

## How Dune discovers this repository

Dune starts at `dune-project`, walks relevant subdirectories, reads files named
`dune`, and builds one dependency graph. Directory layout does not create
library boundaries by itself; stanzas do.

This repository deliberately creates several libraries (the generated
[architecture map](../product/architecture-map.md) lists them all):

```text
app_kernel, validation_support, dto_support, openapi
        ↑
orest_web                      (the core)
        ↑
orest_web_runtime  ──>  orest_http_cohttp
        ↑
starter_app  ──>  orest_qb

all required libraries
        ↑
starter/bin/main.exe
```

That graph enforces much of the intended architecture. For example, the core
`orest_web` does not list `orest_http_cohttp`; it cannot accidentally use an HTTP
server unless one is added to its `(libraries ...)` field, and
`make architecture-rules` rejects that.

## Reading a library stanza

Consider [`orest-web/runtime/dune`](../../orest-web/runtime/dune), shortened:

```lisp
(library
 (name orest_web_runtime)
 (public_name orest-web.runtime)
 (preprocess
  (pps ppx_deriving_yojson ppx_openapi_schema))
 (flags
  (:standard -open Openapi -open App_kernel -open Orest_web))
 (libraries
  orest_web
  orest_http_cohttp
  app_kernel
  openapi
  lwt
  lwt.unix
  yojson))
```

The important fields are:

- `name` gives other stanzas the library name they place in `(libraries ...)`.
- `wrapped` controls the public module namespace.
- `flags` adds compiler flags while retaining `:standard` defaults.
- `preprocess` runs PPX transformations before compilation.
- `libraries` declares link and compile dependencies.

The abbreviated example omits several dependencies present in the actual
stanza. When reading build behavior, trust the file rather than an explanatory
excerpt.

### Keep `:standard`

This pattern extends Dune's normal compiler flags:

```lisp
(flags (:standard -open Orest_domain))
```

Without `:standard`, the stanza replaces the defaults. That can silently drop
warnings, debugging information, or profile-specific settings.

### Declare direct dependencies

If a module imports `Yojson`, its library should list `yojson` directly even
when another dependency also uses Yojson. Relying on transitive visibility
makes boundaries unclear and can break when the intermediate dependency
changes.

Names such as `lwt.unix` and `mirage-crypto-rng.unix` select specific
sublibraries. Installing the parent opam package does not mean every Dune
sublibrary is linked automatically.

## Wrapped and unwrapped libraries

With:

```lisp
(library
 (name orest_web_runtime)
 (wrapped true))   ; the default
```

the source unit `Server` is publicly namespaced as:

```ocaml
Orest_web_runtime.Server
```

Dune generates the wrapper module `Orest_web_runtime`. This prevents common
module names from colliding across libraries.

An application often writes `open Orest_web_runtime` (as `starter/bin/main.ml`
does) or passes `-open Orest_web` in its dune flags, allowing source code to write
`Server` rather than the fully qualified name. The
module still belongs to the wrapper; `-open` only changes name resolution in
that compilation unit.

An unwrapped library (`(wrapped false)`) makes its listed modules directly
visible. That is convenient, but it places names into the consumer's top-level
module namespace and therefore increases collision risk. Every library this
repository installs is wrapped except `orest-web.lifecycle`, whose two modules
(`Scoped_resource`, `Transaction_scope`) are deliberately top-level. Most have one module named after the library
(`api_contract_diff` exports `Api_contract_diff`), so wrapping changes no path. The ones with
generic module names, or several modules, are opened where they are listed
(`-open App_kernel`, `-open Validation_support`, `-open Dto_support`,
`-open Openapi`), and `Orest_web` re-exports
`App_effect`, `App_error`, `Validation`, and `Json_field`.

Use wrapped libraries by default. Choose unwrapped libraries only when their
small, intentional public namespace is part of the design.

## Executables and tests

[`starter/bin/dune`](../../starter/bin/dune) contains an executable stanza:

```lisp
(executable
 (name main)
 (libraries starter_app orest-web orest-web-qb orest-web.runtime lwt lwt.unix))
```

Its primary native target is `starter/bin/main.exe`. Run it through Dune with:

```sh
opam exec -- dune exec ./starter/bin/main.exe
```

The `test` stanza is related to an executable but attaches it to Dune's test
alias:

```lisp
(test
 (name router_test)
 (libraries orest_web orest_web_runtime ounit2))
```

Building the test executable proves that it compiles. Building the `runtest`
alias executes it and checks the exit status.

## Targets, aliases, and commands

A target is a concrete build output such as `_build/default/starter/bin/main.exe`. An
alias is a named group of build actions and dependencies.

### `dune build`

With no target, `dune build` builds the default alias in the current directory
and its descendants. It is a useful quick build, but an explicit CI target
makes intent clearer.

### `dune build @all`

`@all` asks Dune to build all standard buildable targets under the selected
scope. In this repository that catches library, executable, test, script, and
PPX compilation failures. It builds test executables but does not substitute
for running the test suite.

### `dune runtest`

`dune runtest` is the command form of building the `runtest` alias. It executes
test stanzas and reruns only actions whose inputs have changed.

### `dune fmt`

`dune fmt` runs formatting rules configured through `.ocamlformat`. Formatting
may promote changes back to source files, so CI should also ensure formatting
left the Git working tree unchanged.

Generated SQL files and vendored sources appear in `.ocamlformat-ignore`; they
are controlled by their generator or upstream project rather than handwritten
formatting policy.

### Alias scope

`@alias` is recursive from the workspace root. `dir/@alias` selects the alias
under a particular directory. This distinction is useful when running only a
subset of tests while developing.

## Incremental builds and `_build`

Dune stores derived files, dependency information, preprocessed source, and
compiler output under `_build/`. It fingerprints rule inputs and rebuilds only
what is affected by a change.

Do not edit files under `_build`; they are disposable outputs. Do not copy an
`_build` directory between incompatible switches and assume it remains valid.
Dune normally detects toolchain changes, but a separate build directory is a
useful diagnostic when another Dune process or stale state is suspected:

```sh
opam exec -- dune build --build-dir _build_check @all
```

`dune clean` removes normal build output. `dune shutdown` stops the persistent
Dune instance associated with a build directory. Use these deliberately; a
clean rebuild is a diagnostic tool, not the normal first response to every
compiler error.

## PPX preprocessing

A PPX rewriter transforms the parsed OCaml abstract syntax tree before the
compiler type-checks the resulting program.

The web library declares:

```lisp
(preprocess
 (pps ppx_deriving_yojson ppx_openapi_schema ppx_derive_validate))
```

The conceptual pipeline is:

```text
handwritten .ml
  → parse into OCaml AST
  → run the PPX driver and registered transformations
  → type-check transformed AST
  → compile module
```

The generated definitions normally live only in `_build`; they are not
committed source files. Dune tracks the PPX executables and configuration as
build dependencies, so changing a rewriter rebuilds affected consumers.

A PPX implementation is declared as a special library:

```lisp
(library
 (name ppx_openapi_schema)
 (kind ppx_rewriter)
 (libraries ppxlib yojson))
```

The `kind` tells Dune that the library participates in preprocessing rather
than behaving only as an ordinary runtime library. See [PPX rewriting](ppx-guide.md)
for the AST-level model.

## External code generation

Query generation is different from PPX preprocessing. An application that writes
its SQL by hand can run `qb-pg-parse queries`, which reads the migrations and the
query files, checks each query against the schema the migrations build, and writes
one module with a typed function per query. That module is committed generated
source, so a build does not need the generator; a dune `rule` enabled only when the
tool is on the path (`enabled_if %{bin-available:qb-pg-parse}`) writes a fresh copy
under `_build`, and a `diff` action under `runtest` fails while the committed copy is
stale. `dune promote` copies the new one into the source tree.

The starter does not generate queries: it builds them with qb's typed builder (see
[typed queries](../product/typed-queries.md)), so only the migrations under
`starter/db/migrations/` are hand-written SQL.

This distinction is essential:

- PPX output is transient and regenerated by Dune.
- `queries.ml` is persistent, regenerated by Dune where the tool exists, and checked
  against its inputs by a test.
- the OpenAPI TypeScript client is another explicit external generation step.

## What opam installs

The manifest declares constraints rather than one fully resolved environment:

```opam
depends: [
  "ocaml" {>= "5.0"}
  "dune" {>= "3.19"}
  "ounit2" {with-test}
  "ocamlformat" {= "0.29.0" & with-dev-setup}
]
```

Without a lock file, opam's solver chooses versions compatible with the
current repositories, pins, compiler, and already installed packages.

### Dependency filters

`{with-test}` means the dependency is needed when test dependencies are
requested. `{with-dev-setup}` marks development tooling. These commands select
the corresponding groups:

```sh
opam install . --deps-only --with-test --with-dev-setup
```

`--deps-only` installs dependencies of the local package without installing
the application package itself into the switch. That is convenient for a
development checkout because Dune builds directly from source.

Omitting `--with-test` can leave `ounit2` unavailable. Omitting
`--with-dev-setup` can leave the pinned `ocamlformat` unavailable.

### Build instructions in the manifest

When opam builds the package, it uses:

```opam
build: [
  ["dune" "subst"] {dev}
  ["dune" "build" "-p" name "-j" jobs]
]
```

Filters and variables are evaluated by opam:

- `{dev}` selects the command for a development package context.
- `name` expands to the package name.
- `jobs` expands to opam's configured parallel job count.
- `-p` asks Dune for package-oriented release building.

The `run-test` field similarly tells opam how to execute package tests when
testing is enabled.

## The active switch and `opam exec`

`eval "$(opam env)"` changes environment variables in the current shell so
commands resolve against the selected switch. A common failure mode is creating
or changing a switch in one shell and running Dune from another shell whose
environment still points elsewhere.

This form avoids relying on the caller's shell setup:

```sh
opam exec -- dune build @all
```

It runs the command in the current opam switch environment. It does not choose
a different switch automatically; inspect `opam switch show` when unsure.

## Pins and qb

qb is not on opam, so the project pins its packages from a local checkout:

```sh
for package in qb qb-lwt qb-pg-parse qb-migrate; do
  opam pin add --no-action "$package" ../qb
done
```

A pin overrides the normal package source and often its version selection.
Here it tells opam to treat a sibling directory as the package source.

Important consequences:

- moving or deleting that directory breaks the pin;
- editing the pinned checkout changes the package source;
- `--no-action` records the pin without immediately rebuilding packages;
- the later dependency installation performs the required installation;
- CI checks out `QB_VERSION` before creating the same local pins.

Use `opam pin list` and `opam show qb` to inspect what opam
has selected. A package being present on disk does not make it visible to Dune;
it must be installed or pinned into the active switch.

## Constraints, lock files, and reproducibility

Version constraints describe an allowed set. A lock file records one resolved
set. They solve different problems.

Broad constraints allow compatible dependency updates without editing the
project, which is useful for library ecosystem testing. They also mean two
fresh installations at different times can select different versions.

A lock workflow improves application reproducibility:

1. Define intentional version ranges in the package manifest.
2. Resolve them against known opam repositories and pins.
3. Record the selected package versions in a committed lock artifact.
4. Make CI and deployment install from that resolution.
5. Refresh it deliberately and test the update.

Do not treat a dependency cache as a lock file. A cache is an optimization and
may disappear; a lock is reviewed source that defines the environment.

The pinned qb revision, OCaml compiler version, opam repository state, native
system libraries, Node lock file, and downloaded Hurl version are all part of
the wider reproducibility story even though they are controlled by different
tools.

## Dune cache versus opam cache

These caches store different work:

- An opam cache avoids rebuilding or downloading installed packages.
- A Dune cache reuses compilation artifacts produced by Dune rules.

A cache key must include every input that can make an artifact incompatible,
such as operating system, architecture, compiler, dependency resolution, and
relevant manifests. An overly broad key can restore stale dependencies; an
overly specific key never produces useful hits.

Even after a cache hit, the build graph remains authoritative. CI should still
run dependency validation, compilation, and tests rather than treating cache
presence as proof of correctness.

## Diagnosing common failures

### `Library ... not found`

Work outward from the failing source:

1. Is the library spelled correctly in the nearest Dune stanza?
2. Is the providing opam package installed in the active switch?
3. Does `opam exec -- ocamlfind query <library>` find it?
4. Did the shell activate the intended switch?
5. Is the name a sublibrary such as `lwt.unix` rather than `lwt`?

Do not add a random package until you know whether the missing name is an opam
package, Dune library, or OCaml module; those namespaces often differ.

### `Unbound module`

Check whether:

- the source file belongs to a Dune library;
- the consumer lists that library;
- the library is wrapped and therefore requires a wrapper prefix;
- a generated source file is missing;
- an `.mli` intentionally hides the module member or value.

### A PPX attribute or extension is uninterpreted

Check that the PPX library appears in `(preprocess (pps ...))`, that the package
is installed, and that the rewriter supports the selected OCaml/ppxlib version.
Inspect preprocessed output before changing runtime dependencies.

### Generated query types do not match SQL

In an application that commits `qb-pg-parse` output, Dune compiles the committed
module without the tool and cannot notice that it is stale. Install `qb-pg-parse`,
run `dune runtest` and `dune promote`, and inspect the diff.

### Dune reports another instance or RPC problem

First determine whether a real watch-mode or build process owns the directory.
If not, use `dune shutdown`. A separate `--build-dir` can distinguish source
errors from build-directory state without deleting useful output.

### It works locally but fails in CI

Compare:

- compiler and Dune versions;
- active pins and dependency filters;
- native packages such as `libpq`;
- generated files and uncommitted changes;
- environment variables;
- cached dependency keys.

The correct fix is to declare the missing input, not to rely on the accidental
contents of a developer machine.

## A change-to-command map

| Change | Minimum relevant commands |
|---|---|
| Ordinary `.ml` or `.mli` | `dune build @all`, `dune runtest` |
| Dune stanza | `dune build @all`, affected tests |
| opam dependency | reinstall dependencies, then build and test |
| `.ocamlformat` or handwritten OCaml | `dune fmt`, then build and test |
| SQL query or migration | regenerate committed queries (if any), build, test, `qb-migrate up` |
| PPX implementation | build all PPX consumers and PPX failure tests |
| OpenAPI DTO or endpoint | export the spec and regenerate/typecheck the client |
| Migration | migration apply, rerun, and verify, and the integration suite |

“Minimum” does not mean sufficient for every risky change; it identifies the
first build edge affected by the edit.

## Design checklist

When adding code or a dependency, ask:

1. Which OCaml compilation unit owns the code?
2. Which Dune library should contain that unit?
3. Is the dependency direction architecturally allowed?
4. Is the dependency declared directly in the Dune stanza?
5. Which opam package provides it, and with what constraint?
6. Is it runtime, test-only, or development-only?
7. Does generation happen through Dune or an external committed step?
8. Which targets, aliases, and integration checks prove the change?
9. Does the change affect cache keys or the reproducible environment?

## Exercises

1. Starting from `starter/src/notes.ml`, trace every Dune library and opam
   package required to compile it.
2. Remove one direct library from a temporary copy of a Dune stanza and explain
   the resulting error before restoring it.
3. Compare the module name of `orest-web/runtime/server.ml` inside and outside
   the wrapped runtime library.
4. Use Dune's verbose output to identify the PPX command that preprocesses a
   DTO such as `note_input` in the starter.
5. Change a query in a temporary branch on a machine without `qb-pg-parse`.
   Explain why Dune cannot detect generated-source drift there, and what changes
   once the tool is installed.
6. Create a separate opam switch and compare its installed packages with the
   main development switch.
7. Classify every dependency in `orest-web.opam` as runtime, test, or
   development tooling, and identify any constraint that affects
   reproducibility.
8. Build with a separate Dune build directory and locate the compiled wrapper
   module for `orest_web_runtime`.

## Knowledge check

- Why can the Dune language be 3.12 while the opam dependency requires Dune
  3.19 or newer?
- How does an OCaml module differ from a Dune library and an opam package?
- What public name does a wrapped library give to `email.ml`?
- Does `dune build @all` execute every test?
- Where does PPX-generated code live, and where does qb-generated code live?
- Why can a local opam pin break after moving a directory?
- What do `--with-test`, `--with-dev-setup`, and `--deps-only` change?
- Why is a cache not a substitute for a lock file?
- What should you inspect before responding to `Library ... not found`?

## Related documentation

- [Project setup](../product/setup.md)
- [Dependency and directory guide](../product/dependency-and-directory-guide.md)
- [PPX rewriting and extension development](ppx-guide.md)
- [PPX development tutorial](ppx-rewriting-tutorial.md)
- [Advanced OCaml engineering toolbox](advanced-ocaml-toolbox.md)
