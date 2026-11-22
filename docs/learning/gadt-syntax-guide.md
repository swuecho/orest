# Understanding OCaml GADT syntax

This guide explains how to read generalized algebraic data type (GADT) syntax,
especially declarations containing `_`, explicit constructor result types, and
locally abstract types. The examples begin with small standalone types and then
connect the ideas to this project's endpoint implementation.

## Begin with an ordinary parameterized type

An ordinary variant can have a type parameter:

```ocaml
type 'a box =
  | Box of 'a
```

The parameter `'a` is a type slot. It can be filled with different types:

```ocaml
Box 42       (* int box *)
Box "hello"  (* string box *)
```

The constructor's inferred signature is:

```ocaml
Box : 'a -> 'a box
```

It accepts an `'a` and produces an `'a box`.

## What `_` means in a type declaration

A GADT version can be written as:

```ocaml
type _ box =
  | Box : 'a -> 'a box
```

The `_` means that `box` has one type parameter, but the declaration does not
give that parameter one shared name at the top.

It helps to picture `_` as an empty type slot:

```text
type _ box
     ^
     one unnamed type slot
```

The constructor result says what fills that slot:

```ocaml
Box : 'a -> 'a box
                  ^
                  the slot contains 'a
```

The underscore does not mean `unit`, an unknown runtime value, or a value that
OCaml ignores. It stands for a type parameter whose precise value is described
by each constructor.

## Why GADTs commonly use `_`

In an ordinary variant, every constructor returns the general type declared at
the top. A GADT constructor may return a particular instance of that type:

```ocaml
type _ value =
  | Int : int -> int value
  | String : string -> string value
```

The constructors fill the same slot differently:

```text
Int constructor      -> slot = int
String constructor   -> slot = string
```

Therefore:

```ocaml
Int 42          (* int value *)
String "hello"  (* string value *)
```

Using `_` at the top emphasizes that there is no single arbitrary type shared
by every constructor. Each constructor states its own result type.

## Read a GADT constructor from right to left

Consider:

```ocaml
Int : int -> int value
```

First read the result on the right:

```ocaml
int value
```

This says that `Int` constructs an `int value`.

Then read its input:

```ocaml
int ->
```

So the whole declaration means:

> `Int` accepts an `int` and constructs a value whose type slot is fixed to
> `int`.

For a constructor with several arguments:

```ocaml
Pair : 'a * 'b -> ('a * 'b) value
```

read the result first: it constructs an `('a * 'b) value`. Then read the input:
it stores a pair containing an `'a` and a `'b`.

## Multiple underscores mean multiple type slots

This declaration:

```ocaml
type (_, _) conversion
```

means that `conversion` takes two type parameters. Give the slots temporary
names while reading:

```text
type (input, output) conversion
```

A GADT can constrain both slots:

```ocaml
type (_, _) conversion =
  | Int_to_string : (int, string) conversion
  | Parse_int : (string, int option) conversion
```

The constructor result `(int, string) conversion` means:

```text
input slot  = int
output slot = string
```

The names are only a reading aid. OCaml matches parameters by position.

## The main power: pattern matching refines types

A GADT constructor is evidence about its type parameters. Pattern matching
opens that evidence:

```ocaml
let extract : type a. a value -> a = function
  | Int number -> number
  | String text -> text
```

The function promises to accept an `a value` and return an `a`. The actual `a`
is not known when the function begins.

In the first branch, matching `Int` proves:

```text
a = int
```

Therefore `number`, which is an `int`, is a valid return value of type `a`.

In the second branch, matching `String` proves:

```text
a = string
```

Therefore `text`, which is a `string`, is also a valid return value of type
`a`.

An ordinary variant match selects runtime behavior. A GADT match can
additionally give the type checker new equalities inside each branch.

## What `type a.` means

The syntax in the previous example is called a locally abstract type:

```ocaml
let extract : type a. a value -> a = ...
```

Read it as:

> For any type `a`, this function accepts an `a value` and returns an `a`.

The name `a` represents one fixed but initially unknown type during the
function body. Pattern matching may refine it in an individual GADT branch.

This explicit syntax is often necessary because ordinary inferred type
variables can become fixed by the first branch before OCaml examines later
branches.

For multiple parameters:

```ocaml
let run : type input output.
    (input, output) conversion -> input -> output =
 fun conversion input ->
  match conversion with
  | Int_to_string -> string_of_int input
  | Parse_int -> int_of_string_opt input
```

In the first branch, OCaml learns that `input = int` and `output = string`. In
the second branch, it learns that `input = string` and
`output = int option`.

## Phantom types versus GADT evidence

A phantom parameter does not appear in a type's stored data:

```ocaml
type read_only
type writable

type 'permission file_handle = {
  descriptor : Unix.file_descr;
}
```

The `'permission` parameter labels the handle at compile time, even though the
record stores no permission value. Functions can restrict the label:

```ocaml
val write : writable file_handle -> string -> unit
```

A GADT can construct and inspect such labels. The two techniques are often
used together:

- phantom types carry compile-time state;
- GADT constructors create evidence for particular states;
- GADT pattern matching reveals that evidence.

## Applying this to endpoint methods

The endpoint module privately declares:

```ocaml
type _ endpoint_method =
  | Get_method : no_body endpoint_method
  | Post_method : 'body endpoint_method
  | Put_method : 'body endpoint_method
  | Patch_method : has_body endpoint_method
  | Delete_method : no_body endpoint_method
```

There is one unnamed slot: the request-body state.

Read each constructor's result:

```text
Get_method     -> body state = no_body
Post_method    -> body state = any 'body
Put_method     -> body state = any 'body
Patch_method   -> body state = has_body
Delete_method  -> body state = no_body
```

`Post_method : 'body endpoint_method` is polymorphic. It does not fix the slot,
so POST can be used with either the bodyless or body-bearing operation shapes
supported by the project.

By contrast, `Get_method` fixes the slot to `no_body`. It cannot be used where
`has_body endpoint_method` is required.

## Understanding the three operation slots

The internal endpoint operation begins with three unnamed parameters:

```ocaml
type (_, _, _) operation =
```

Give them names while reading:

```text
operation<body, context, output>
```

Now consider the bodyless JSON constructor:

```ocaml
Without_body :
  'request Request_decoder.t
  * ('context -> 'request -> Dream.request ->
   ('output, App_error.t) result Lwt.t)
  -> (no_body, 'context, 'output) operation
```

Start from the result after the last arrow:

```ocaml
(no_body, 'context, 'output) operation
```

It fills the slots like this:

```text
body    = no_body
context = the handler's 'context
output  = the handler's successful 'output
```

Then read the stored handler:

```ocaml
'context ->
'request ->
Dream.request ->
('output, App_error.t) result Lwt.t
```

The same `'request` name occurs in the decoder and handler, but not in the constructor
result. This makes it existential: the constructor may package any request type, while
proving internally that its decoder and handler agree. The `'context` and `'output`
variables still occur in the constructor result because other specification fields
must agree with them.

The body-bearing constructor adds a validated input:

```ocaml
With_body :
  'request Request_decoder.t
  * ('raw, 'input) json_body
  * ('context -> 'request -> 'input -> Dream.request ->
     ('output, App_error.t) result Lwt.t)
  -> (has_body, 'context, 'output) operation
```

Its first slot is fixed to `has_body`, and the handler must accept the same
`'input` produced by the body descriptor.

The success representation is not an operation slot. It is a separate private GADT
value whose constructor fixes the successful result:

```ocaml
type 'output success = private
  | Json : 'output json_response -> 'output success
  | No_content : unit header list -> unit success
```

Matching `No_content` reveals `'output = unit`, so a bodyless 204 cannot return a
resource; matching `Json` reveals the codec whose output type the handler must
produce. Keeping the representation out of the operation index means one builder
accepts either response, and the operation constructors above never mention it.

## Repeated slots enforce agreement

The endpoint specification connects its fields with repeated type parameters:

```ocaml
type ('body, 'context, 'output) specification = {
  meth : 'body endpoint_method;
  authentication : 'context authentication;
  operation : ('body, 'context, 'output) operation;
  success : 'output success;
}
```

The repetition is the real design:

- method and operation share `'body`;
- authentication and operation share `'context`;
- operation and success share `'output`.

For example, this combination agrees:

```ocaml
{
  meth = Get_method;
  authentication = Authenticated auth;
  operation = Without_body (Request_decoder.succeed (), handler);
  success = Json response;
}
```

`Get_method` and `Without_body` both set the body slot to `no_body`. `Without_body`
and `Json` both fix the output slot to the handler's result, and `Json`'s codec must
encode that same type. Replacing `Json response` with `No_content ()` refines
`'output` to `unit`, so the same handler must return `unit`.

This combination cannot compile:

```ocaml
{
  meth = Get_method;
  authentication = Authenticated auth;
  operation = With_body (Request_decoder.succeed (), body, handler);
  success = Json response;
}
```

It would require the shared body slot to satisfy both:

```text
'body = no_body
'body = has_body
```

Because `no_body` and `has_body` are distinct types, the invalid endpoint is
rejected before it can run.

## A mechanical recipe for reading GADTs

When a declaration looks intimidating, use this process:

1. Count the `_` parameters.
2. Assign each slot a temporary descriptive name.
3. For every constructor, find the result after the last `->`.
4. Record which slots that result fixes and which remain polymorphic.
5. Read the constructor inputs and find repeated type-variable names.
6. In surrounding records and functions, find where the same slots are
   repeated across values.
7. When reading a pattern match, note which type equalities each constructor
   reveals in its branch.

For example:

```ocaml
type (_, _) example =
  | First : int -> (int, string) example
```

Mechanical reading:

```text
two slots: input and output
constructor result: (int, string) example
therefore input = int and output = string
constructor stores one int
```

## Common misconceptions

### `_` means any type

Not exactly. At the declaration header it means an unnamed parameter slot.
Individual constructors may allow any type in that slot or fix it to one
specific type.

For example:

```ocaml
Post_method : 'body endpoint_method
```

allows any body type, while:

```ocaml
Get_method : no_body endpoint_method
```

allows only `no_body`.

### The type slots are runtime fields

They are not. The indices exist for type checking and generally add no runtime
payload. A constructor only stores the arguments written before its result
type.

### GADTs perform runtime validation

They do not replace validation of external data. GADTs prevent programmers
from assembling internally inconsistent typed values. JSON, path parameters,
database data, and other external inputs still require runtime validation.

### More GADT parameters always mean a better design

Every index increases the amount readers must understand. An index is useful
when it prevents a meaningful invalid combination. Ordinary variants, records,
and functions remain preferable when no type refinement is needed.

## Compact mental model

Keep these three ideas in mind:

1. `_` creates an unnamed type slot.
2. A GADT constructor fills or constrains its slots through its result type.
3. Pattern matching on the constructor reveals those constraints to OCaml.

In this project, repeated slots make the HTTP method, body shape,
authentication context, handler output, and response representation agree at
compile time.

## Related documentation

- [Type-indexed endpoint tutorial](../product/type-indexed-endpoint-tutorial.md)
- [Typed authentication contexts](../product/typed-authentication-contexts.md)
- [Typed sqlc query cardinality](../history/typed-query-cardinality.md) (superseded)
- [Endpoint combinator pattern](../product/endpoint-combinator-pattern.md)
