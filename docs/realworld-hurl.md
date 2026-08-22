# Running the RealWorld Hurl specification tests

This guide runs the official
[RealWorld API Hurl suite](https://github.com/realworld-apps/realworld/tree/main/specs/api)
against the local OCaml server.

## Prerequisites

Install and start:

- PostgreSQL
- OCaml and the project's OPAM dependencies
- Dune
- sqlc
- Hurl
- Git

Confirm the main tools are available:

```sh
psql --version
dune --version
sqlc version
hurl --version
git --version
```

## 1. Build the application

From the project root:

```sh
sqlc generate
dune build ./bin/main.exe
```

## 2. Pull the official specification

Clone the RealWorld repository outside this project:

```sh
git clone --depth 1 https://github.com/realworld-apps/realworld.git /tmp/realworld
```

The Hurl runner will be located at:

```text
/tmp/realworld/specs/api/run-api-tests-hurl.sh
```

## 3. Create an isolated test database

The examples below use the current operating-system user as the PostgreSQL
user. Supply `-U` or a complete connection URL if your setup differs.

```sh
createdb realworld_hurl_test
psql -d realworld_hurl_test -v ON_ERROR_STOP=1 -f db/schema.sql
```

Using an isolated database prevents the suite's users, articles, comments, and
relationships from mixing with development data.

## 4. Start the API

In the project root, start the server in one terminal:

```sh
DATABASE_URL=postgresql://localhost/realworld_hurl_test \
PORT=18081 \
JWT_SECRET=local-hurl-test-secret \
dune exec ./bin/main.exe
```

The RealWorld API will be available under:

```text
http://localhost:18081/api
```

## 5. Run the official Hurl suite

In a second terminal:

```sh
cd /tmp/realworld/specs/api
HOST=http://localhost:18081 ./run-api-tests-hurl.sh
```

Pass only the origin in `HOST`. Do **not** append `/api`; the Hurl files already
add `/api` to every request path. Appending it would send requests to
`/api/api/...` and produce 404 responses.

A successful run ends with output similar to:

```text
Executed files:    13
Executed requests: 154
Succeeded files:   13 (100.0%)
Failed files:      0 (0.0%)
```

The exact request count may change when the upstream suite is updated.

## Running selected files

Pass one or more Hurl files to the runner:

```sh
HOST=http://localhost:18081 ./run-api-tests-hurl.sh \
  hurl/auth.hurl \
  hurl/articles.hurl
```

The runner uses one job, so files execute sequentially. It also generates a
unique value for usernames, email addresses, and other test data on each run.

## Cleanup

Stop the server with `Ctrl+C`, then remove the isolated database and temporary
specification checkout:

```sh
dropdb realworld_hurl_test
rm -rf /tmp/realworld
```

Only remove `/tmp/realworld` if it is the temporary checkout created by this
guide.

## Troubleshooting

### All requests return 404

Check that `HOST` does not end in `/api`:

```sh
HOST=http://localhost:18081 ./run-api-tests-hurl.sh
```

### Database connection fails

Confirm PostgreSQL is running and adjust `DATABASE_URL` for the correct host,
port, user, password, and database.

### Tables are missing

Recreate the isolated database or apply the current schema again:

```sh
psql -d realworld_hurl_test -v ON_ERROR_STOP=1 -f db/schema.sql
```

### Port 18081 is already in use

Choose another port and use the same value in both commands:

```sh
PORT=18082 dune exec ./bin/main.exe
HOST=http://localhost:18082 ./run-api-tests-hurl.sh
```
