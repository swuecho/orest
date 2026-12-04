# `[@check]`: field rules in ArkType syntax

`[@check "..."]` puts a rule on one field of a record that derives `request_codec`,
`response_codec`, `openapi_schema`, or `patch`. The rule is an
[ArkType](https://arktype.io) definition, the same string you would write in TypeScript:

```text
ArkType                                   orest
type({ handle: "3 <= string < 16" })      handle : string; [@check "3 <= string < 16"]
type({ email: "string.email" })           email : string; [@check "string.email"]
type({ plan: "'free' | 'team'" })         plan : string; [@check "'free' | 'team'"]
type({ seats: "0 < number <= 50" })       seats : int; [@check "0 < number <= 50"]
```

From that one string the PPX writes:

- the **JSON Schema** keywords for the field (`minLength`, `exclusiveMinimum`,
  `pattern`, `enum`, …), so the OpenAPI document and a generated client describe the
  rule;
- for a `request_codec`, the **check** that runs before the handler: a value that
  breaks the rule is a `422` naming the field, and the errors of every field are
  reported together;
- a **compile error** at the field for a rule that is malformed, contradicts the OCaml
  type, or can never be satisfied.

Every OCaml block on this page is compiled and run by `make docs-examples` (and so by
`make check`); each message shown is asserted, not described. The
[codec tutorial](codec-derivers-tutorial.md) shows `[@check]` in context, with
endpoints and HTTP responses.

## Contents

1. [How to read a definition](#1-how-to-read-a-definition)
2. [Writing the string](#2-writing-the-string)
3. [Bounds](#3-bounds)
4. [Keywords](#4-keywords)
5. [Regular expressions](#5-regular-expressions)
6. [Divisors](#6-divisors)
7. [Literal unions](#7-literal-unions)
8. [Intersections with `&`](#8-intersections-with-)
9. [Options, lists, and patches](#9-options-lists-and-patches)
10. [What a client sees](#10-what-a-client-sees)
11. [Compile-time errors](#11-compile-time-errors)
12. [Differences from ArkType](#12-differences-from-arktype)
13. [Recipes](#13-recipes)
14. [Grammar](#14-grammar)

The examples share one helper: it runs a request codec's checks on a value and returns
`(field, message)` pairs, the same pairs a `422` body lists under `details`.

```ocaml
open Orest_web

let errors codec value =
  match Api_codec.Request.validate codec value with
  | Ok _ -> []
  | Error errors -> List.map (fun (e : Validation.error) -> (e.field, e.message)) errors
```

## 1. How to read a definition

In ArkType the definition *is* the type. In OCaml the record field already declares the
type, so the definition **describes the same value and narrows it**. Its subject (the
word being compared) must agree with the field's OCaml type:

| OCaml field type | ArkType subject | What a bound measures |
| --- | --- | --- |
| `string` | `string`, or a `string.*` keyword | length, in Unicode code points |
| `int`, `int32`, `int64`, `nativeint` | `number`, or a `number.*` keyword | the value |
| `float` | `number`, or a `number.*` keyword | the value |
| `string list`, `string array` | `string[]` | the item count |
| `int list`, `float array`, … | `number[]` | the item count |
| a list of any other type | `unknown[]` | the item count |
| `t option`, `t Json_field.t` | the subject of `t` | the present value only |

Anything else (`bool`, a record, a variant) has nothing `[@check]` can narrow; put the
rule on the fields of the nested record instead.

Writing the wrong subject is a compile error that names the right one, for example
`[@check "string >= 1"]` on an `int` field reports *this field is int, so its subject
is number, not string*.

## 2. Writing the string

The payload is an OCaml string literal. Use an ordinary string for most rules:

```text
[@check "1 <= string <= 20"]
[@check "'draft' | 'published'"]
```

Use a **quoted string** `{|...|}` whenever the rule contains a backslash or a double
quote, which is to say almost every regular expression, so that you write the regex
exactly as ArkType or JavaScript would:

```text
[@check {|/^\d{4}-\d{2}$/|}]          the regex is ^\d{4}-\d{2}$
[@check "/^\\d{4}-\\d{2}$/"]          the same, escaped for an ordinary string
```

Whitespace between tokens is free: `"1<=string<=20"` and `"1 <= string <= 20"` are the
same rule.

## 3. Bounds

A bound compares the subject with a number, on either side:

| Write | Means |
| --- | --- |
| `string >= 1` | at least 1 character |
| `string < 16` | fewer than 16 characters |
| `string == 8` | exactly 8 characters (`==` is for lengths and item counts) |
| `number > 0` | above 0 (exclusive) |
| `number <= 50` | at most 50 |
| `3 <= string < 16` | a range: both bounds at once |
| `0 < number <= 1.5` | a range with an exclusive lower end |
| `string[] <= 5` | at most 5 items |

As in ArkType, a bound written on the **left** of the subject needs a bound on the
right as well (`5 < number` alone is an error that suggests `number > 5`), and both
sides of a range use `<` or `<=`.

**Lengths and item counts are whole numbers**, so a strict bound becomes the inclusive
one next to it: `string < 16` is `maxLength: 15`. **Numbers keep their strictness**:
`number > 0` is `exclusiveMinimum: 0`, which is what ArkType's own JSON Schema output
says, and on an `int` field it accepts `1` and rejects `0`.

```ocaml
type account = {
  handle : string; [@check "3 <= string < 16"]
  pin : string; [@check "string == 4"]
  seats : int; [@check "0 < number <= 50"]
  ratio : float; [@check "0 <= number < 1"]
  tags : string list; [@check "string[] <= 3"]
}
[@@deriving request_codec]

let ok = { handle = "ada"; pin = "1234"; seats = 1; ratio = 0.; tags = [] }

let () =
  assert (errors account_codec ok = []);
  assert (
    errors account_codec { ok with handle = "ab" }
    = [ ("handle", "is shorter than the minimum length (2 vs 3)") ]);
  assert (
    errors account_codec { ok with handle = "abcdefghijklmnop" }
    = [ ("handle", "is longer than the maximum length (16 vs 15)") ]);
  assert (
    errors account_codec { ok with pin = "123" }
    = [ ("pin", "is shorter than the minimum length (3 vs 4)") ]);
  assert (
    errors account_codec { ok with seats = 0 }
    = [ ("seats", "is not above the exclusive minimum (0 vs 0)") ]);
  assert (
    errors account_codec { ok with ratio = 1. }
    = [ ("ratio", "is not below the exclusive maximum (1 vs 1)") ]);
  assert (
    errors account_codec { ok with tags = [ "a"; "b"; "c"; "d" ] }
    = [ ("tags", "has too many items (4 > 3)") ])
```

String lengths count Unicode code points, not bytes: `"你好"` has length 2.

## 4. Keywords

A keyword is a named rule from ArkType's library. A string keyword is checked by a
regular expression and documented with a `format` where JSON Schema has one; its
message is `must be` followed by the description in the last column.

**Identifiers and addresses**

| Keyword | Accepts | Rejects | `format` | must be … |
| --- | --- | --- | --- | --- |
| `string.email` | `ada@example.com` | `ada@`, `ada@example` | `email` | an email address |
| `string.uuid` | any version: `123e4567-e89b-12d3-a456-426614174000` | 31 hex digits, no dashes | `uuid` | a UUID |
| `string.uuid.v1` … `string.uuid.v8` | that version (the 13th hex digit) with the RFC 9562 variant (`8`, `9`, `a`, `b`): `f47ac10b-58cc-4372-a567-0e02b2c3d479` is a v4 | another version or variant | `uuid` | a version N UUID |
| `string.url` | `https://example.com/a?b=c`, `ftp://files.example.com/x` | `example.com`, `https://` | `uri` | a URL |
| `string.ip` | an IPv4 or IPv6 address | `256.0.0.1`, `2001:db8::g` | | an IP address |
| `string.ip.v4` | `10.0.0.42`, `255.255.255.255` | `256.1.1.1`, `01.2.3.4`, `1.2.3` | `ipv4` | an IPv4 address |
| `string.ip.v6` | `2001:db8::1`, `::`, `::1`, `::ffff:192.0.2.128` | `2001:db8:::1`, nine groups | `ipv6` | an IPv6 address |

**Dates**

| Keyword | Accepts | Rejects | `format` | must be … |
| --- | --- | --- | --- | --- |
| `string.date` | an ISO 8601 date, optionally with a time: `2024-02-29`, `2024-02-29T13:45`, `2024-02-29T13:45:30.123Z`, `2024-02-29 13:45:30+05:30` | `2024-13-01`, `2024/02/29`, `Feb 29 2024`, `24:00` | | an ISO 8601 date |
| `string.date.iso` | the same as `string.date` | | | an ISO 8601 date |
| `string.date.epoch` | an integer string of milliseconds within JavaScript's `Date` range, ±8640000000000000: `1700000000000`, `-86400000` | `8640000000000001`, `1.5`, `007` | | an integer string representing a safe Unix timestamp |

ArkType's `string.date` accepts anything JavaScript's `Date.parse` does, which is
implementation-defined beyond ISO 8601. Here it accepts the ISO 8601 form only, the one
every engine must parse, so a value is accepted or rejected the same way everywhere. A
date is checked field by field (month `01`-`12`, day `01`-`31`, hour `00`-`23`), not
against the calendar: `2023-02-30` passes. To get a `Ptime.t` or a calendar-checked
date in the handler, parse the field with `[@parse]` or `[@wire]` instead.

**Character sets and encodings**

| Keyword | Accepts | Rejects | `format` | must be … |
| --- | --- | --- | --- | --- |
| `string.alpha` | letters `A-Z a-z` only, or empty | `abc1`, `é` | | only letters |
| `string.alphanumeric` | letters and digits only, or empty | `abc_123` | | only letters and digits |
| `string.digits` | digits `0-9` only, or empty | `-1`, `1.0` | | only digits |
| `string.hex` | `0-9 a-f A-F`, at least one | `0x1f`, empty | | hex characters |
| `string.base64` | padded standard base64: `TWFu`, `TWE=`, `TQ==` | `TQ=`, `TW-_` | `byte` | base64-encoded |
| `string.base64.url` | URL-safe base64, padding optional: `TW-_`, `TQ` | `TW+/` | | base64url-encoded |

**Numbers and versions written as strings**

| Keyword | Accepts | Rejects | `format` | must be … |
| --- | --- | --- | --- | --- |
| `string.integer` | `0`, `42`, `-7` | `007`, `-0`, `+1`, `1.0` | | a well-formed integer string |
| `string.numeric` | `0`, `3`, `-0.5`, `10.25` | `.5`, `1.`, `01`, `1e5` | | a well-formed numeric string |
| `string.semver` | `1.2.3`, `1.0.0-rc.1+build.5` | `1.2`, `01.2.3`, `v1.2.3` | | a semantic version |

**Already-formatted text**

ArkType's `string.trim`, `string.lower`, `string.upper`, and `string.capitalize`
*change* the value. Their `.preformatted` forms only check that the value is already in
that form, which is what `[@check]` can do:

| Keyword | Accepts | Rejects | must be … |
| --- | --- | --- | --- |
| `string.trim.preformatted` | no leading or trailing whitespace: `a b` | ` a`, `a ` | trimmed |
| `string.lower.preformatted` | no uppercase `A-Z`: `abc 1-2` | `Abc` | only lowercase |
| `string.upper.preformatted` | no lowercase `a-z`: `ABC 1-2` | `aBC` | only uppercase |
| `string.capitalize.preformatted` | does not start with `a-z`: `Hello world` | `hello` | capitalized |

The case keywords look at ASCII letters only, so `é` counts as neither upper nor
lower case.

**Numbers**

| Keyword | On an `int` | On a `float` | Message |
| --- | --- | --- | --- |
| `number.integer` | nothing to add: the type is whole | `multipleOf: 1` | is not a multiple of 1 (…) |
| `number.safe` | `-(2^53 - 1)` to `2^53 - 1` | the same | is below the minimum / is above the maximum (…) |
| `number.epoch` | ±8640000000000000 (milliseconds) | the same, and whole | is above the maximum (…) / is not a multiple of 1 (…) |

Every string keyword is pinned by `test/check_attribute_test.ml` with values it must
accept and values it must reject; adding a keyword without them fails the test.

`string.alpha`, `string.alphanumeric`, and `string.digits` accept the empty string, as
in ArkType; add `string >= 1` to require a character. A keyword is also a subject, so
it takes a bound directly: `string.email <= 254`.

```ocaml
type contact = {
  email : string; [@check "string.email <= 254"]
  id : string; [@check "string.uuid"]
  homepage : string option; [@check "string.url"]
  code : string; [@check "string.alphanumeric & string >= 1"]
  release : string; [@check "string.semver"]
}
[@@deriving request_codec]

let ok =
  {
    email = "ada@example.com";
    id = "123e4567-e89b-12d3-a456-426614174000";
    homepage = Some "https://example.com";
    code = "A1";
    release = "1.0.0";
  }

let () =
  assert (errors contact_codec ok = []);
  assert (errors contact_codec { ok with email = "ada@" } = [ ("email", "must be an email address") ]);
  assert (errors contact_codec { ok with id = "123" } = [ ("id", "must be a UUID") ]);
  assert (
    errors contact_codec { ok with homepage = Some "example.com" }
    = [ ("homepage", "must be a URL") ]);
  assert (errors contact_codec { ok with homepage = None } = []);
  assert (errors contact_codec { ok with code = "a-1" } = [ ("code", "must be only letters and digits") ]);
  assert (
    errors contact_codec { ok with code = "" }
    = [ ("code", "is shorter than the minimum length (0 vs 1)") ]);
  assert (errors contact_codec { ok with release = "1.0" } = [ ("release", "must be a semantic version") ])
```

The newer keywords work the same way:

```ocaml
type device = {
  address : string; [@check "string.ip"]
  gateway : string; [@check "string.ip.v4"]
  serial : string; [@check "string.uuid.v4"]
  seen_on : string; [@check "string.date"]
  seen_at : string; [@check "string.date.epoch"]
  firmware : string; [@check "string.base64"]
  label : string; [@check "string.trim.preformatted & string >= 1"]
}
[@@deriving request_codec]

let ok =
  {
    address = "2001:db8::1";
    gateway = "192.168.0.1";
    serial = "f47ac10b-58cc-4372-a567-0e02b2c3d479";
    seen_on = "2024-02-29T13:45:30Z";
    seen_at = "1709214330000";
    firmware = "TWFu";
    label = "Kitchen";
  }

let () =
  assert (errors device_codec ok = []);
  assert (
    errors device_codec
      {
        address = "2001:db8:::1";
        gateway = "::1";
        serial = "f47ac10b-58cc-3372-a567-0e02b2c3d479";
        seen_on = "29/02/2024";
        seen_at = "1.5";
        firmware = "TQ=";
        label = " Kitchen";
      }
    = [
        ("address", "must be an IP address");
        ("gateway", "must be an IPv4 address");
        ("serial", "must be a version 4 UUID");
        ("seen_on", "must be an ISO 8601 date");
        ("seen_at", "must be an integer string representing a safe Unix timestamp");
        ("firmware", "must be base64-encoded");
        ("label", "must be trimmed");
      ])
```

ArkType keywords that **change** the value (morphs such as `string.trim`,
`string.lower`, or anything ending in `.parse`) are a compile error. Where a
`.preformatted` keyword exists the error names it, for input that must already be in
that form; otherwise it points to
[`[@validate]` and `[@parse]`](codec-derivers-tutorial.md#6-parse-fields-into-domain-types),
which are how a field is converted. A keyword `[@check]` does not know is a compile
error that lists the ones it does.

## 5. Regular expressions

A regex is written between slashes, as in ArkType. Like JSON Schema's `pattern` it
**searches** the string, so anchor it with `^…$` to match the whole value:

```ocaml
type page = {
  slug : string; [@check {|/^[a-z0-9]+(-[a-z0-9]+)*$/|}]
  ticket : string; [@check {|/^[A-Z]+-\d+$/ & string <= 20|}]
  note : string; [@check "/urgent/"]
}
[@@deriving request_codec]

let ok = { slug = "hello-world"; ticket = "OPS-12"; note = "this is urgent" }

let () =
  assert (errors page_codec ok = []);
  assert (
    errors page_codec { ok with slug = "Hello World" }
    = [ ("slug", "does not match the pattern /^[a-z0-9]+(-[a-z0-9]+)*$/") ]);
  assert (
    errors page_codec { ok with ticket = "ops-12" }
    = [ ("ticket", {|does not match the pattern /^[A-Z]+-\d+$/|}) ]);
  (* Unanchored: "urgent" anywhere in the note is enough. *)
  assert (errors page_codec { ok with note = "urgent!" } = [])
```

The pattern is checked with [ocaml-re](https://github.com/ocaml/ocaml-re)'s Perl
syntax, which covers what validation patterns use: character classes (`[a-z]`, `\d`,
`\w`, `\s`), anchors, groups, alternation, and repetition (`*`, `+`, `?`, `{n,m}`).
Lookaround (`(?=…)`, `(?!…)`) and backreferences are not supported, and **the PPX
compiles each pattern**, so an unsupported one is a compile error rather than a
surprise at runtime. Flags (`/abc/i`) are not supported either; write the variants
into the class (`[Aa][Bb][Cc]`).

## 6. Divisors

`number % n` requires a multiple of the positive integer `n` (`multipleOf`). Several
divisors combine to their least common multiple, as ArkType reduces them:

```ocaml
type order = {
  boxes : int; [@check "number % 6 & 0 < number <= 600"]
  weight : float; [@check "number.integer"]
}
[@@deriving request_codec]

let () =
  assert (errors order_codec { boxes = 12; weight = 3. } = []);
  assert (errors order_codec { boxes = 8; weight = 3. } = [ ("boxes", "is not a multiple of 6 (8)") ]);
  assert (errors order_codec { boxes = 12; weight = 2.5 } = [ ("weight", "is not a multiple of 1 (2.5)") ])
```

## 7. Literal unions

Literals joined by `|` form a closed set (`enum`). String literals take single or
double quotes; numbers are written plainly. A generated TypeScript client turns the set
into a union type such as `'free' | 'team'`.

```ocaml
type subscription = {
  plan : string; [@check "'free' | 'team' | 'enterprise'"]
  region : string; [@check {|"eu" | "us"|}]
  priority : int; [@check "1 | 2 | 3"]
}
[@@deriving request_codec]

let () =
  assert (errors subscription_codec { plan = "team"; region = "eu"; priority = 1 } = []);
  assert (
    errors subscription_codec { plan = "pro"; region = "apac"; priority = 4 }
    = [
        ("plan", "is not one of the allowed values");
        ("region", "is not one of the allowed values");
        ("priority", "is not one of the allowed values");
      ])
```

A single literal is a set of one. A `|` joins **literals only**: `string.email | string.uuid`
is a compile error (see [Differences from ArkType](#12-differences-from-arktype)). When
the set is part of your domain rather than one field, prefer an OCaml variant with
[`[@wire]`](codec-derivers-tutorial.md#6-parse-fields-into-domain-types) so the handler
receives the variant instead of a string.

## 8. Intersections with `&`

`&` requires every part, exactly as in ArkType. Parts reduce the way ArkType reduces
them:

| Parts | Becomes |
| --- | --- |
| `number > 1 & number >= 3` | `number >= 3`: the tighter bound wins |
| `number >= 3 & number > 3` | `number > 3`: on a tie the exclusive bound wins |
| `number % 4 & number % 6` | `number % 12`: divisors combine |
| `string.email & /\.org$/` | both patterns, each checked and reported on its own |
| `number >= 10 & number <= 2` | a compile error: the intersection is unsatisfiable |

An empty intersection is reported where it is written, as ArkType does, including the
cases that are empty only because the field is an `int` (`number > 3 & number < 4`)
or because a length is whole (`string > 3 & string < 4`).

```ocaml
type org_member = { address : string [@check {|string.email & /\.org$/|}] }
[@@deriving request_codec]

let () =
  assert (errors org_member_codec { address = "ada@example.org" } = []);
  assert (
    errors org_member_codec { address = "ada@example.com" }
    = [ ("address", {|does not match the pattern /\.org$/|}) ]);
  assert (
    errors org_member_codec { address = "nope" }
    = [ ("address", "must be an email address"); ("address", {|does not match the pattern /\.org$/|}) ])
```

## 9. Options, lists, and patches

An `option` field (and a `Json_field.t` field of a derived patch) is checked **only
when a value is present**. `None` and `null` pass; whether the field may be omitted is
decided by `[@default]`, as everywhere else.

```ocaml
type profile = {
  bio : string option; [@check "string <= 10"] [@default None]
  age : int option; [@check "0 <= number <= 150"] [@default None]
}
[@@deriving request_codec]

let () =
  assert (errors profile_codec { bio = None; age = None } = []);
  assert (
    errors profile_codec { bio = Some "far too long a bio"; age = Some 200 }
    = [
        ("bio", "is longer than the maximum length (18 vs 10)");
        ("age", "is above the maximum (200 vs 150)");
      ])
```

On a list or array, `[@check]` bounds the **item count**. Rules on each item
(ArkType's `string.email[]` or `(string <= 5)[]`) are not supported; write the item
as its own record or domain type and check it there, or parse the items with
`[@parse]`.

## 10. What a client sees

The rule is part of the field's JSON Schema, so the OpenAPI document and generated
clients carry it. Bounds, divisors, and sets are plain keywords; each pattern (a regex
or a string keyword) is one entry of an `allOf`, so a keyword keeps its own `format`
and the description its message is built from:

```ocaml
let () =
  let open Yojson.Safe.Util in
  let email =
    Api_codec.Request.schema contact_codec |> member "properties" |> member "email"
  in
  assert (member "maxLength" email = `Int 254);
  match member "allOf" email with
  | `List [ part ] ->
      assert (member "format" part = `String "email");
      assert (member "description" part = `String "an email address")
  | _ -> assert false (* hygiene: allow — one keyword is one allOf part *)
```

```json
"email": {
  "type": "string",
  "maxLength": 254,
  "allOf": [
    { "pattern": "^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}$",
      "format": "email",
      "description": "an email address" }
  ]
}
```

Over HTTP, a body that breaks rules is a `422` listing every field, in the error
policy's format:

```json
{
  "error": "email must be an email address, seats is not above the exclusive minimum (0 vs 0)",
  "code": "invalid_input",
  "details": [
    { "field": "email", "message": "must be an email address" },
    { "field": "seats", "message": "is not above the exclusive minimum (0 vs 0)" }
  ]
}
```

The rules run after the body is decoded and before any `[@parse]`, `[@validate]`, or
`Api_codec.Request.and_then` step, so those steps receive values that already satisfy
them. On a response type the rule documents the schema only; nothing checks what a
handler returns, apart from contract tests that validate responses against the schema.

## 11. Compile-time errors

Every error is located at the field and quotes the definition. The common ones, with
the fix:

| You wrote | The PPX says | Write instead |
| --- | --- | --- |
| `string >= 1` on an `int` | this field is int, so its subject is number, not string | `number >= 1` |
| `number[] <= 1` on a `string list` | its subject is string[], not number[] | `string[] <= 1` |
| `string` | string alone adds no constraint; the OCaml type already says it | remove the attribute |
| `5 < number` | a left bound needs a right bound; write number > 5 | `number > 5` |
| `10 > number > 2` | a range is written with < or <= on both sides | `2 < number < 10` |
| `number == 3` | == is an exact length or item count; a number is a literal: write 3 | `3` |
| `string >= -1` | a length limit is a non-negative integer | `string >= 0` |
| `10 <= number <= 2` | the intersection of >= 10 and <= 2 is unsatisfiable | fix the range |
| `number > 3 & number < 4` on an `int` | … is unsatisfiable for an int | widen the range |
| `string % 2` | % divides a number | a regex, or a `number` field |
| `/a(?=b)/` | /a(?=b)/ is not a supported regex | a pattern without lookaround |
| `/abc/i` | regex flags are not supported | `/[Aa][Bb][Cc]/` |
| `'a' \| string >= 1` | literals combine only with other literals, by \| | two fields, or `[@validate]` |
| `string.email \| string.uuid` | a union of constraints is not supported | `[@validate]`, or a variant with `[@wire]` |
| `'a' \| 'b'` on an `int` | a literal must be a value of the field's type (number) | `1 \| 2` |
| `string.trim` | string.trim is an ArkType morph … use string.trim.preformatted | `string.trim.preformatted` to reject untrimmed input, or `[@validate]` with `Validation.string ~trim:true` to trim it |
| `string.date.parse` | string.date.parse is an ArkType morph … Use [@validate] or [@parse] | `[@parse]` into a `Ptime.t` |
| `string.creditCard` | unknown keyword string.creditCard; [@check] knows … | a regex, or `[@parse]` for a checksum |
| `string.email[]` | constraints on array items are not supported | a record or domain type per item |
| `[@check string >= 1]` | [@check] takes an ArkType definition as a string | `[@check "string >= 1"]` |
| `[@check]` on a `bool` | [@check] narrows a string, int, float, list, or array field | |

The full list, each with its message, is pinned by
`test/openapi_schema_error_test.ml`.

## 12. Differences from ArkType

`[@check]` takes ArkType's syntax for the part of ArkType that **narrows** a value
whose shape the OCaml type already fixes. What it leaves out, and why:

| ArkType | Here | Why |
| --- | --- | --- |
| A definition is the whole type (`"string"`) | the OCaml field declares the type; `[@check]` only narrows it | one source for the type |
| Object shapes, `"key?"`, defaults `"= 5"` | record fields, `option`, `[@default]` | the record is the shape |
| `"string \| null"` | `string option` | the OCaml type says it; one way per concept |
| Unions of types (`"string \| number"`, `string.email \| string.uuid`) | literal unions only | a field has one OCaml type; JSON Schema `enum` covers literals |
| Morphs (`string.trim`, `.parse`, `=>`) | `[@validate]`, `[@parse]`, `[@wire]` | a check accepts or rejects; conversion has its own attributes |
| Item rules (`string.email[]`, `(string <= 5)[]`) | the item count only | the derived check sees the list's length |
| Regex flags (`/x/i`) | none | JSON Schema `pattern` has no flags |
| Lookaround, backreferences | not supported | the runtime is ocaml-re's Perl syntax; the PPX rejects them up front |
| `Date` bounds (`Date < d'2025-01-01'`) | none | parse dates with `[@parse]` or `[@wire]` |
| `==` on a number (`number == 5`) | the literal `5` | `==` is ArkType's exact length |
| The full keyword library | the keywords in [Keywords](#4-keywords) | each one is a tested pattern; add more the same way |
| `string.date` accepts whatever `Date.parse` does | ISO 8601 only, checked field by field | `Date.parse` is engine-specific beyond ISO 8601 |
| `string.creditCard`, `string.json`, `string.regex` | not supported | each needs code (a checksum, a parser), not a pattern; use `[@parse]` |
| `string.ip.v6` zone ids (`fe80::1%eth0`) | not accepted | rarely meaningful across hosts |
| Messages like *must be at least length 3 (was 2)* | the framework's existing messages | one message style across every `422` |

A rule that needs more than this, such as a check across fields or one that calls a
service, belongs in
[`Api_codec.Request.and_then`](codec-derivers-tutorial.md#7-rules-that-span-fields).

## 13. Recipes

```text
Required, non-empty text          [@check "string >= 1"]   (trimming is a conversion: [@validate])
A display name                    [@check "1 <= string <= 80"]
A username                        [@check {|3 <= string <= 20 & /^[a-z0-9_]+$/|}]
A URL slug                        [@check {|/^[a-z0-9]+(-[a-z0-9]+)*$/ & string <= 64|}]
An email column of varchar(254)   [@check "string.email <= 254"]
An external id                    [@check "string.uuid"]
A page size                       [@check "1 <= number <= 100"]
A positive amount in cents (int)  [@check "number > 0"]
A probability (float)             [@check "0 <= number <= 1"]
A percentage in steps of 5        [@check "0 <= number <= 100 & number % 5"]
An ISO country code               [@check {|/^[A-Z]{2}$/|}]
A hex colour                      [@check {|/^#[0-9a-fA-F]{6}$/|}]
A fixed-length PIN                [@check "string == 4 & string.digits"]
At most 10 tags                   [@check "string[] <= 10"]
A sort direction                  [@check "'asc' | 'desc'"]
```

Several of them, checked:

```ocaml
type recipes = {
  username : string; [@check {|3 <= string <= 20 & /^[a-z0-9_]+$/|}]
  colour : string; [@check {|/^#[0-9a-fA-F]{6}$/|}]
  step : int; [@check "0 <= number <= 100 & number % 5"]
  pin_code : string; [@check "string == 4 & string.digits"]
  direction : string; [@check "'asc' | 'desc'"]
}
[@@deriving request_codec]

let () =
  assert (
    errors recipes_codec
      { username = "ada_99"; colour = "#00ff7f"; step = 35; pin_code = "0042"; direction = "asc" }
    = []);
  assert (
    errors recipes_codec
      { username = "Ada"; colour = "#00ff7"; step = 33; pin_code = "42ab"; direction = "up" }
    = [
        ("username", "does not match the pattern /^[a-z0-9_]+$/");
        ("colour", "does not match the pattern /^#[0-9a-fA-F]{6}$/");
        ("step", "is not a multiple of 5 (33)");
        ("pin_code", "must be only digits");
        ("direction", "is not one of the allowed values");
      ])
```

## 14. Grammar

```text
definition := branch ("|" branch)*            "|" joins literals only
branch     := term ("&" term)*
term       := subject [op limit]               string >= 1     string.email <= 254
            | limit lop subject lop limit      3 <= string < 16
            | subject "%" divisor              number % 5
            | "/" regex "/"                    /^[a-z]+$/
            | literal                          'draft'   "draft"   3   0.5
subject    := string | number | keyword | item "[]"
item       := string | number | unknown
keyword    := string.email | string.uuid | string.uuid.v1 … string.uuid.v8
            | string.url | string.ip | string.ip.v4 | string.ip.v6
            | string.date | string.date.iso | string.date.epoch
            | string.alpha | string.alphanumeric | string.digits | string.hex
            | string.base64 | string.base64.url
            | string.integer | string.numeric | string.semver
            | string.trim.preformatted | string.lower.preformatted
            | string.upper.preformatted | string.capitalize.preformatted
            | number.integer | number.safe | number.epoch
op         := < | <= | > | >= | ==
lop        := < | <=
limit      := an integer, or a decimal on a number subject (may be negative)
divisor    := a positive integer
```

`&` binds tighter than `|`, as in ArkType. The implementation is `check_constraints` in
`support/ppx_openapi_schema/ppx_openapi_schema.ml`; the reasons for this design are in
[decision 0010](../decisions/0010-check-attribute-after-arktype.md).
