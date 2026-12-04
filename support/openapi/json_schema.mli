(** Validate a JSON value against the subset of JSON Schema that
    {!Openapi_schema_runtime} and the [openapi_schema] ppx emit.

    It supports [type] (including a list of types), [properties], [required],
    [additionalProperties: false], [items], [prefixItems], [minItems]/[maxItems],
    [enum], [const], [minLength]/[maxLength], [pattern], [minimum]/[maximum],
    [exclusiveMinimum]/[exclusiveMaximum], [multipleOf], [allOf], [anyOf], and [oneOf].
    Annotations such as [format], [x-component-name], and [x-brand] are ignored: they
    document the value, they do not constrain it. A [description] beside a [pattern]
    names what the pattern expects, so a mismatch reads ["must be an email address"]
    rather than quoting the expression. A [pattern] is read with ocaml-re's Perl syntax:
    the common ECMA-262 subset without lookaround or backreferences.

    Used for contract tests and tooling, and for the supported field constraints in
    derived request codecs. It is not a general-purpose JSON Schema engine. Unknown
    keywords are ignored rather than rejected; request derivation separately rejects
    unsupported validation constraints. String lengths count Unicode code points. *)

type error = { path : string; message : string }
(** A violation at [path], a JSONPath-like location rooted at ["$"], e.g.
    ["$.user.email: is required"]. *)

val pp_error : Format.formatter -> error -> unit

val validate : schema:Yojson.Safe.t -> Yojson.Safe.t -> (unit, error list) result
(** [validate ~schema value] is [Ok ()] when [value] satisfies [schema], and
    [Error errors] with every violation found otherwise. All violations are returned,
    not just the first. *)
