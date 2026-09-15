(** Validate a JSON value against the subset of JSON Schema that
    {!Openapi_schema_runtime} and the [openapi_schema] ppx emit.

    It supports [type] (including a list of types), [properties], [required],
    [additionalProperties: false], [items], [prefixItems], [minItems]/[maxItems],
    [enum], [const], [minLength]/[maxLength], [minimum]/[maximum], [anyOf], and [oneOf].
    Annotations such as [format], [description], [x-component-name], and [x-brand] are
    ignored: they document the value, they do not constrain it.

    This is a test- and tooling-time validator for the framework's own schemas, not a
    general-purpose JSON Schema engine. Unknown keywords are ignored rather than
    rejected, so a schema can carry documentation the validator does not know. *)

type error = { path : string; message : string }
(** A violation at [path], a JSONPath-like location rooted at ["$"], e.g.
    ["$.user.email: is required"]. *)

val pp_error : Format.formatter -> error -> unit

val validate : schema:Yojson.Safe.t -> Yojson.Safe.t -> (unit, error list) result
(** [validate ~schema value] is [Ok ()] when [value] satisfies [schema], and
    [Error errors] with every violation found otherwise. All violations are returned,
    not just the first. *)
