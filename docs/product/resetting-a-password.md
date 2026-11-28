# Resetting a password

The API has no password-reset flow. A signed-in user changes their own password with
`PUT /api/user`. A user who is locked out needs an operator to write a new hash into
the database.

## Changing your password while signed in

If you still hold a valid token, send the new password in an `UpdateUserRequest`.
Passwords must be at least 8 characters long.

```sh
curl -X PUT http://localhost:8080/api/user \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"user":{"password":"my-new-password"}}'
```

## Resetting a forgotten password

Passwords are stored as Argon2id hashes in `app_users.password_hash`. To reset one,
hash the new password with the project's own hasher and then update the row.

1. Make the hash on a development machine with the source checked out. `read -s`
   keeps the password out of your shell history:

   ```sh
   read -rs NEW_PASSWORD && export NEW_PASSWORD
   HASH=$(echo 'print_string (Argon2id.hash (Sys.getenv "NEW_PASSWORD"));;' \
     | dune utop --build-dir _build_utop support/argon2_support -- -stdin)
   unset NEW_PASSWORD
   ```

   The separate `--build-dir` lets this run while `dune build --watch` holds the lock
   on `_build`.

   `HASH` now holds a string beginning `$argon2id$v=19$`. Hashing the same password
   twice gives a different string each time, because every hash gets its own random
   salt. That is expected.

2. Write the hash into the user's row. The psql variables keep the shell from
   expanding the `$` characters in the hash:

   ```sh
   psql "$DATABASE_URL" -v hash="$HASH" -v email="you@example.com" <<'SQL'
   UPDATE app_users SET password_hash = :'hash' WHERE email = :'email';
   SQL
   ```

   psql should print `UPDATE 1`. `UPDATE 0` means no user has that email.

3. Sign in with `POST /api/users/login` and the new password.

The `DATABASE_URL` to use depends on where the database runs:

- **The local Compose database:**
  `postgresql://orest:orest@localhost:5439/orest` (see [Project setup](setup.md)).
- **A deployed host:** the `DATABASE_URL` line in `~/apps/orest/orest.env` (see
  [Deploying to a single host](deployment.md)). The host has no OCaml toolchain, so
  make the hash on your development machine and run only the `psql` step on the
  host. The hash does not depend on the machine that made it.

For throwaway local data, you can also register a new user with `POST /api/users`.
