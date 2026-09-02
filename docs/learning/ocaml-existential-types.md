# Existential types in OCaml GADTs

An existential type lets a value contain a type chosen when the value is
constructed while hiding that choice from code that later consumes the value.

The consumer does not know which hidden type was chosen. It knows only the
relationships and operations packaged alongside that type.

## Begin with a visible type parameter

Consider an ordinary parameterized type:

```ocaml
type 'request endpoint = {
  decode : string -> 'request;
  handle : 'request -> string;
}
```

The request type remains visible in the resulting type:

```ocaml
let int_endpoint : int endpoint = {
  decode = int_of_string;
  handle = string_of_int;
}
```

The caller can see that this endpoint uses `int`. The `'request` parameter is
therefore not existential.

## Hide the request type inside a constructor

A GADT constructor can instead package the request type without exposing it in
the constructor result:

```ocaml
type endpoint =
  | Endpoint : {
      decode : string -> 'request;
      handle : 'request -> string;
    } -> endpoint
```

The constructor has this shape:

```text
constructor argument                 constructor result

decode : string -> 'request
handle : 'request -> string          endpoint
                   ^                 ^
                   appears here      absent here
```

Because `'request` does not occur in the result `endpoint`, the chosen request
type is hidden after construction. It is an **existential type variable**.

## What “existential” means

The constructor says:

> There exists some type `request` for which this value contains a decoder
> producing it and a handler consuming it.

In logic-like notation:

```text
endpoint =
  exists request.
    {
      decode : string -> request;
      handle : request -> string;
    }
```

The word `exists` gives existential types their name. This notation explains
the idea; it is not OCaml source syntax.

The packaged type could be `int`:

```ocaml
let int_endpoint =
  Endpoint {
    decode = int_of_string;
    handle = string_of_int;
  }
```

Or it could be a record:

```ocaml
type login_request = {
  username : string;
}

let login_endpoint =
  Endpoint {
    decode = (fun text -> { username = text });
    handle = (fun request -> "Hello, " ^ request.username);
  }
```

Both values have the same visible type:

```ocaml
int_endpoint   : endpoint
login_endpoint : endpoint
```

Their internal request types differ, but that difference is sealed inside
each `Endpoint` value.

## Hidden does not mean unrelated

The repeated `'request` name is essential:

```ocaml
decode : string -> 'request;
handle : 'request -> string;
```

It proves that the decoder produces the exact type that the handler accepts.
The concrete identity of that type is hidden, but the equality between the two
uses is preserved.

This declaration would express something weaker:

```ocaml
type endpoint =
  | Endpoint : {
      decode : string -> 'decoded;
      handle : 'request -> string;
    } -> endpoint
```

Here, `'decoded` and `'request` are independent existential variables. Nothing
proves that the decoder's output can be passed to the handler.

## Opening an existential package

Pattern matching opens the package:

```ocaml
let execute (Endpoint specification) text =
  let request = specification.decode text in
  specification.handle request
```

Within this match branch, OCaml effectively knows:

```text
There is some fixed type r.

decode : string -> r
handle : r -> string
```

It still does not reveal what `r` is. That knowledge is unnecessary: the
decoder's result can be passed to the handler because both operations use the
same `r`.

## The hidden type cannot escape

The following function cannot return the decoded value as an ordinary,
uniform result:

```ocaml
let decode_only (Endpoint specification) text =
  specification.decode text
```

For one endpoint the result might be `int`; for another it might be
`login_request`. Both inputs have type `endpoint`, so there is no single visible
return type that describes both results.

The existential value must normally be consumed while its package is open, or
be placed into another package that hides its type again.

## Existential versus universal types

Universal and existential variables differ in who chooses the type.

A polymorphic identity function has a universal type:

```ocaml
val identity : 'a -> 'a
```

Conceptually:

```text
for every type a, identity accepts an a and returns an a
```

The caller chooses `a`, and the implementation must work for every choice.

An existential package has the opposite ownership:

```text
there exists a type a chosen by the package producer
```

The producer chooses one particular type. The consumer knows that the type
exists but cannot assume which type it is.

| Quantification | Who chooses the type? | Meaning |
| --- | --- | --- |
| Universal | Caller | The implementation works for every type |
| Existential | Constructor or producer | The package contains one hidden type |

## Identify existential variables in a GADT constructor

Consider a GADT with several visible indices:

```ocaml
type (_, _, _) specification =
  | Specification : {
      decode : string -> 'request;
      handle : 'context -> 'request -> 'output;
    } -> ('context, string, 'output) specification
```

Inspect the constructor result after the final arrow:

```ocaml
('context, string, 'output) specification
```

- `'context` appears in the result, so it remains a visible GADT index.
- `'output` appears in the result, so it also remains visible.
- `'request` does not appear in the result, so it is existential.

The constructor may choose any request type, but its decoder and handler must
agree on that choice. Other values can still refer to the visible `context`
and `output` indices.

## Applying the rule to this project's endpoint operation

The bodyless JSON operation contains this constructor:

```ocaml
Without_body :
  'request Request_decoder.t
  * ('context -> 'request -> Dream.request ->
     ('output, App_error.t) result Lwt.t)
  -> (no_body, 'context, 'output, json_output) operation
```

Read the constructor result first:

```ocaml
(no_body, 'context, 'output, json_output) operation
```

It exposes the body, context, output, and representation indices. It does not
mention `'request`.

The same `'request` nevertheless appears twice in the constructor arguments:

```ocaml
'request Request_decoder.t

'context -> 'request -> Dream.request ->
('output, App_error.t) result Lwt.t
```

Consequently, `Without_body` means:

> Choose any internal request type. Package a decoder producing that type with
> a handler consuming the same type. Hide the request type in the resulting
> operation while continuing to expose its context and output types.

This lets different operations use different decoded request types while the
endpoint machinery executes them through one common `operation` interface.

## Heterogeneous collections

Existential packaging also permits values with different hidden types to share
one visible container type:

```ocaml
let endpoints : endpoint list =
  [
    Endpoint {
      decode = int_of_string;
      handle = string_of_int;
    };
    Endpoint {
      decode = (fun name -> { username = name });
      handle = (fun request -> request.username);
    };
  ]
```

The first element hides `int`; the second hides `login_request`. Both elements
still have the visible type `endpoint`.

## A sealed-box mental model

Picture an existential value as a sealed box:

```text
+---------------------------------+
| hidden type: request            |
|                                 |
| decode : string -> request      |
| handle : request -> output      |
+---------------------------------+
               |
               v
        visible type: endpoint
```

Outside the box, code cannot name or assume the request type. After pattern
matching, it may connect the packaged operations because the type checker knows
that their occurrences of `request` refer to the same hidden type.

## A reliable reading procedure

For each GADT constructor:

1. Find the result type after the final `->`.
2. List the type variables that appear in that result.
3. Treat those variables as visible GADT indices.
4. Find variables that occur in constructor arguments but not in its result.
5. Treat those variables as existential to that constructor application.
6. Look for repeated existential names; each repetition expresses an internal
   type equality.

Given this constructor:

```ocaml
| Specification : {
    decoder : body -> 'request;
    handler : 'context -> 'request -> 'output;
  } -> ('context, body, 'output) specification
```

read it as:

> `Specification` chooses some request type. It packages a decoder that
> produces that type and a handler that consumes it. The request type is
> hidden, while the context, body, and output types remain visible in the
> resulting `specification`.

In short, an existential type is a type chosen and hidden by a constructor.
Code can manipulate values of that type through operations packaged with the
same constructor, without ever learning the type's concrete identity.
