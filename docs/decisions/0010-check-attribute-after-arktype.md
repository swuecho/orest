# 0010 — One `[@check]` attribute that takes ArkType definitions

## Context

A request field's value rules were nine attributes, one per JSON Schema keyword:
`[@openapi.minLength "1"] [@openapi.maxLength "20"]`, `[@openapi.min "0"]`,
`[@openapi.enum "a,b"]`, and so on. Their payloads were unchecked strings, a range with
its ends swapped compiled, a reader had to translate keyword names back into the rule,
and `pattern` was documented but refused by `request_codec` because nothing could check
it at runtime.

[ArkType](https://arktype.io), a TypeScript validator, writes the same rules as strings
that read like the type they narrow: `"3 <= string < 16"`, `"string.email"`,
`"'free' | 'team'"`, `"number % 5"`, `"/^[a-z]+$/"`. It shares ideas this framework
already has (one declaration gives the static type, the runtime check, and the JSON
Schema; errors accumulate by path) and adds two it lacked: an intersection reduces to
its tightest form, and an unsatisfiable definition is rejected where it is written.

## Decision

A field carries one `[@check "..."]` whose payload is an ArkType definition of the
field's value, in ArkType's own syntax. The OCaml type remains the type: the
definition's subject must agree with it (`string`, `number` for `int` and `float`,
`T[]` for a list or array), and the definition only narrows it.

- **Terms:** bounds on either side and ranges, `==` for an exact length, `%` divisors,
  `/regex/`, literal unions with `|`, intersections with `&`, and the keywords that
  only accept or reject: identifiers (`string.email`, `string.uuid` and its versions,
  `string.url`, `string.ip` and its versions), dates (`string.date`,
  `string.date.iso`, `string.date.epoch`), character sets and encodings, numeric
  strings, `string.semver`, the `.preformatted` forms of ArkType's case and trim
  morphs, and `number.integer` / `number.safe` / `number.epoch`.
- **Where a keyword cannot match ArkType exactly, it is stricter and says so:**
  `string.date` accepts ISO 8601 only (ArkType defers to the engine's `Date.parse`),
  checked field by field rather than against the calendar; case keywords look at ASCII
  letters. Keywords that need code rather than a pattern (`string.creditCard`'s
  checksum, `string.json`) are not offered.
- **ArkType's semantics:** the tighter bound wins, divisors combine to their least
  common multiple, a strict bound on a number stays exclusive (`exclusiveMinimum`), a
  left bound needs a right bound, and an empty intersection is a compile error,
  including one that is empty only because the field is an `int` or a length is whole.
- **Runtime:** the JSON Schema validator gains `pattern` (via ocaml-re's Perl syntax;
  the PPX compiles each pattern so an unsupported one fails the build),
  `exclusiveMinimum`/`exclusiveMaximum`, `multipleOf`, and `allOf`. Each pattern is one
  `allOf` part carrying its keyword's `format` and a `description` that the mismatch
  message is built from ("must be an email address").
- The per-keyword attributes are removed. `[@openapi.format]` and
  `[@openapi.description]` remain as annotations rather than rules.

The reference is [`[@check]` in ArkType syntax](../product/check-syntax.md).

## Alternatives

- **An OCaml expression payload (`[@check 1 <= string <= 20]`).** The first version of
  this change. It reuses OCaml's parser, but `|` is not an expression operator, regex
  literals do not exist, and `string[]` does not parse, so unions, patterns, and arrays
  each needed an invented spelling (`||`, `=~`, `list`). Rejected for a string payload
  that is ArkType verbatim; its lexer is small and its errors quote the definition.
- **Keep the per-keyword attributes beside `[@check]`.** Two ways to write one rule;
  rejected by the one-way-per-concept invariant.
- **ArkType's whole language: morphs, unions of types, item rules, `Date`.** A morph
  is a conversion, which `[@parse]`, `[@validate]`, and `[@wire]` already own; a field
  has one OCaml type, so a union of types has nothing to narrow; item rules and dates
  need a different runtime. Each is a compile error that names the alternative.
- **A regex engine with ECMA-262 semantics.** None exists for OCaml without a C
  dependency. ocaml-re covers the patterns validation uses, and the PPX rejects the
  rest at build time rather than letting them fail at runtime.

## Consequences

Rules read as what they allow, can be copied to and from a TypeScript ArkType schema,
and more mistakes are build errors. Patterns are now enforced on requests. `orest-web`
depends on `re`. The keyword list is deliberately short: each keyword is a tested
pattern, and adding one is a row in `check_string_keywords` plus a test. Messages keep
the framework's existing wording rather than ArkType's, so every `422` reads alike.
