# Small test fixtures

A test drives the same `Http.handler` that `Server.run` serves, in process and
without a socket: build it with `Server.handler`, then send requests with
`Orest_web_testing.Http_harness.send`. Only the data behind the handler decides
whether the test needs a database.

## A database of the test's own

The [starter test](../../starter/test/notes_test.ml) needs PostgreSQL: start the
development database with `docker compose up -d db`, or set `DATABASE_URL` to a
server on which the test user may create databases. The test then:

1. creates a database named after its process id, so parallel runs do not collide;
2. applies every migration in `starter/db/migrations/` (embedded into the test by a
   dune `rule`, so the test needs no path to them);
3. connects an `Orest_qb.Database.t` and registers an `at_exit` that closes the pool
   and drops the database;
4. builds the real handler over that pool:

```ocaml
let handler =
  Server.handler ~logger:false ~title:"Notes API" Server_settings.default
    ~shutdown:(Server_shutdown.create ())
    (Starter_app.Notes.endpoints ~token:"test-token" database)

let send = Http_harness.send handler
let write = send ~token:"test-token"
```

Each assertion then reads like a request:

```ocaml
Http_assert.json (`List []) (send "/notes");
Http_assert.status 401 (send ~method_:`POST ~json:{|{"title":"hi"}|} "/notes")
```

The suite runs against one database in order, so a later step can rely on the rows
an earlier one wrote. To isolate tests from each other instead, empty the tables (and
restart their id sequences) before each one.

## Replace one dependency

Pass a function, not a global, to the code under test, and a test can replace one
operation while keeping the rest real. The starter's endpoints take the database and
the write token as arguments (`Notes.endpoints ~token database`); an application with
more dependencies groups them in a record, and a test overrides one field with a
record update:

```ocaml
let ports = { real_ports with find_user = (fun _ -> App_effect.return None) }
```

Wrap an existing function to record calls or inject a failure on a particular call,
rather than reimplementing its behaviour. See
[ports and adapters](ports-and-adapters.md) for that structure.

## Without a database

The framework's own tests in `orest-web/test/` build endpoints over inline values and
need no database; `make test-framework` runs them. The in-memory example in
`orest-web/examples/starter/` is the same notes API over a `Hashtbl`, a template for a
test fixture that needs no PostgreSQL at all.

## Run only what you are changing

```sh
make test TEST=endpoint_test          # one suite, by its file name without .ml
make test-watch TEST=endpoint_test    # rerun it on edits
make test-watch                       # watch all tests
```

`TEST` selects a suite under `test/` or `orest-web/test/`. Focused runs use
`dune exec`, so they execute even if the previous result was cached. The watcher
remains active after a failure and reruns when source dependencies change; Ctrl-C
stops it. It builds in `_build_test_watch`, separate from editor builds; set
`BUILD_DIR` to override it for one command, or `TEST_WATCH_BUILD_DIR` to change the
default.

Run `make test` for all tests or `make test-framework` for the reusable framework
alone, which needs no database. These commands keep Dune's test caching.
