# 0010 — One `[@check]` attribute, in a syntax borrowed from ArkType

## Context

A request field's value rules were nine attributes, one per JSON Schema keyword:
`[@openapi.minLength "1"] [@openapi.maxLength "20"]`, `[@openapi.min "0"]`,
`[@openapi.enum "a,b"]`, and so on. Their payloads were strings, so `"wrong"` or a
range with its ends swapped compiled and was caught only by a second pass, and a reader
had to translate keyword names back into the rule.

[ArkType](https://arktype.io), a TypeScript validator, writes the same rules as
expressions that read like the type they narrow — `"1 <= string <= 20"`,
`"number > 0"`, `"'a' | 'b'"` — and it shares the ideas this framework already has: one
declaration is the static type, the runtime check, and the JSON Schema; errors
accumulate by path; and an impossible definition (an empty range) is rejected when it is
defined, not when a value fails it.

## Decision

A field carries one `[@check e]`, an OCaml expression whose subject is the field's
type name: `1 <= string <= 20` (length), `0 < int <= 10` (value), `list <= 5` (item
count), `string =~ "re"` (pattern), `"a" || "b"` (string enum), clauses joined by `&&`.
The PPX lowers it to the same JSON Schema keywords as before, so the schema, the
generated client, and the `422` messages do not change. It rejects, at the field: a
subject that is not the field's type, a bound given twice, a negative length, a
non-literal bound, a strict bound on a `float`, and an empty range (after a strict
integer bound becomes the inclusive one next to it). The per-keyword attributes are
removed; `[@openapi.format]` and `[@openapi.description]` remain, as annotations rather
than rules.

## Alternatives

- **Keep the per-keyword attributes beside `[@check]`.** Two ways to write one rule;
  rejected by the one-way-per-concept invariant.
- **A string payload, as ArkType does (`[@check "1 <= string <= 20"]`).** Needs its own
  lexer and gives up OCaml's parser and locations. An expression payload already parses
  `1 <= string <= 20` as `(1 <= string) <= 20`, which the PPX reads as a range.
- **ArkType's named keywords (`string.email`, `number.integer`) and morphs.** Formats
  are not checked at runtime yet, and conversion already has `[@parse]`, `[@validate]`,
  and `[@wire]`; adding them would be a second vocabulary for those.

## Consequences

A rule reads as what it allows, and more mistakes are compile errors. The grammar is
small and closed: anything outside it is a located PPX error naming what is expected.
Exclusive float bounds (`exclusiveMinimum`) and checked formats would each extend the
grammar and the runtime check together.
