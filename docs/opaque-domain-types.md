# Opaque domain types in OCaml

## Summary

The opaque domain type pattern gives values with different meanings different
static types, even when they share the same runtime representation.

For example, these identifiers are all stored as PostgreSQL `BIGINT` values:

```ocaml
User_id.t
Article_id.t
Comment_id.t
```

They are intentionally incompatible in application code. The compiler rejects
passing a comment ID to an operation that requires a user ID.

The pattern also protects validated string values:

```ocaml
Email.t
Username.t
Slug.t
Password_hash.t
```

Code outside their defining modules cannot inspect their representation or
construct arbitrary values without using an approved constructor.

## Implementation

An identifier module has a private implementation:

```ocaml
(* user_id.ml *)

type t = int64

let of_int64 value = value
let to_int64 value = value
let equal = Int64.equal
```

Its interface hides the representation:

```ocaml
(* user_id.mli *)

type t

val of_int64 : int64 -> t
val to_int64 : t -> int64
val equal : t -> t -> bool
```

Although `User_id.t` is represented by `int64` at runtime, other modules see it
as an abstract type.

The corresponding article module defines another abstract type:

```ocaml
type Article_id.t
```

Therefore, this does not compile:

```ocaml
let user_id : User_id.t = User_id.of_int64 1L
let article_id : Article_id.t = Article_id.of_int64 1L

User_id.equal user_id article_id
```

The equal runtime values do not imply equal domain meanings.

## Validated value objects

String-backed domain values validate or normalize their input before returning
an opaque value:

```ocaml
(* email.mli *)

type t

val parse : string -> (t, string) result
val to_string : t -> string
```

Usage:

```ocaml
match Email.parse raw_email with
| Ok email -> register email
| Error message -> reject_input message
```

Once a function receives `Email.t`, it does not need to check whether the value
is blank or structurally invalid again.

Feature validation translates domain parsing errors into field-aware API
errors:

```ocaml
let domain field parse value =
  match parse value with
  | Ok value -> Ok value
  | Error message -> Validation.invalid field message

let email = domain "email" Email.parse
```

This separates two responsibilities:

- The domain value defines what constitutes a valid email.
- The validation layer associates that error with an input field and response
  format.

## Boundary conversions

Opaque values should remain intact inside the application. Convert them only
at system boundaries.

### HTTP input

Path parameters begin as strings and are parsed before calling a service:

```ocaml
Endpoint.param "slug" Slug.parse
@@ fun slug request ->
Endpoint.respond request Article_dto.response
  (article_service.get ~viewer_id slug)
```

The service receives `Slug.t`, never an arbitrary path string.

### HTTP output

DTO encoders convert domain values to JSON primitives:

```ocaml
`Assoc
  [ ("slug", `String (Slug.to_string article.slug));
    ("id", `Intlit (Comment_id.to_int64 comment.id |> Int64.to_string)) ]
```

Domain entities do not know about JSON.

### PostgreSQL input

Repository adapters convert domain values into query parameters:

```ocaml
Queries.FavoriteArticle.execute db
  { user_id = User_id.to_int64 user_id;
    slug = Slug.to_string slug }
```

SQL-generated modules continue to use database-native primitives. The adapter
owns the conversion.

### PostgreSQL output

Rows are converted back into domain values immediately:

```ocaml
{ id = Article_id.of_int64 row.id;
  slug = stored Slug.parse row.slug;
  author_id = User_id.of_int64 row.author_id }
```

String values loaded from storage are passed through the same parser used at
input boundaries. This preserves the invariant even if data was inserted by a
different client.

## Domain entities

Entities use opaque values directly:

```ocaml
type Realworld_comment.t =
  { id : Comment_id.t;
    article_id : Article_id.t;
    author_id : User_id.t;
    body : string;
    author : Realworld_profile.t;
    ... }
```

Authorization comparisons become explicit:

```ocaml
if not (User_id.equal comment.author_id current_user_id) then
  Error (App_error.Forbidden "comment")
```

Using a feature-specific equality function documents which identity is being
compared and prevents cross-entity comparisons.

## Separate password-bearing records

Opaque values also help limit sensitive data exposure. A public user does not
contain a password hash:

```ocaml
type Realworld_user.t =
  { id : User_id.t;
    email : Email.t;
    username : Username.t;
    bio : string option;
    image : string option }
```

Authentication queries return a separate record:

```ocaml
type login_record =
  { user : Realworld_user.t;
    password_hash : Password_hash.t }
```

Only login code receives `login_record`. Controllers, profiles, articles, and
token authentication carry the public user type without password material.

## Slug policy

The `Slug` module centralizes both normalization and uniqueness policy:

```ocaml
val generate : title:string -> Slug.t
val of_title : string -> Slug.t
val parse : string -> (Slug.t, string) result
```

- `generate` creates a collision-resistant slug for a new article.
- `of_title` applies the API's rename policy.
- `parse` validates a slug received at a boundary.

Services no longer assemble or normalize slugs independently.

## When to use an opaque type

Use an opaque type when at least one of the following is true:

- Two values share a primitive representation but must not be interchanged.
- A value has an invariant that should be checked once.
- A value requires normalization before storage or comparison.
- A value is sensitive and should only be handled by specific modules.
- Construction should be limited to trusted boundaries.

Good candidates include identifiers, email addresses, usernames, slugs,
currency amounts, and password hashes.

Avoid wrapping every string or integer. Article descriptions and pagination
counts, for example, do not gain much from distinct opaque types unless they
acquire meaningful invariants.

## Adding a new opaque type

1. Create an implementation containing the primitive representation.
2. Add an `.mli` with abstract `type t`.
3. Expose only validated constructors or explicit boundary constructors.
4. Provide conversion functions required by DTO and repository adapters.
5. Provide domain operations such as `equal` rather than exposing primitives.
6. Replace primitives from the domain outward toward HTTP and SQL boundaries.
7. Add parser, normalization, and round-trip tests.

Example:

```ocaml
(* category_id.ml *)
type t = int64
let of_int64 value = value
let to_int64 value = value
let equal = Int64.equal
```

```ocaml
(* category_id.mli *)
type t
val of_int64 : int64 -> t
val to_int64 : t -> int64
val equal : t -> t -> bool
```

Then change application signatures before changing adapters:

```ocaml
val get_category : Category_id.t -> category result_lwt
```

Compiler errors identify every remaining boundary that still uses the raw
primitive.

## Tradeoffs

- More modules and explicit conversions are required.
- Large migrations touch controllers, services, repositories, and tests.
- Generated SQL types cannot directly use the opaque types.
- Debugging sometimes requires explicit `to_string` or `to_int64` calls.

These costs are concentrated at boundaries. In return, the application core
receives stronger guarantees, clearer signatures, and fewer opportunities for
cross-feature identity mistakes.

## Pattern rule

The central rule is:

```text
Parse once at an input boundary.
Keep the opaque value throughout the application.
Convert back only at an output or persistence boundary.
```

Following this rule makes domain invariants visible to the OCaml type checker
instead of relying on variable names and developer discipline.
