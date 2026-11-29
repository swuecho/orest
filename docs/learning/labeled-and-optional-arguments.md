# Labeled and optional arguments

The framework's builders, such as `Spec`, `Response`, `Route`, and
`Authentication`, take most of their inputs by label. Labels make a long call
readable, and four rules explain nearly every surprise they cause.

## Labels and punning

```ocaml
let param ?description ~name codec = { name; description; codec }
```

In a definition, `~name` declares a labeled parameter and binds a variable
called `name`. A caller passes it as `~name:"id"`, in any position:

```ocaml
Route.param ~name:"id" ~description:"API key identifier" codec
Route.param ~description:"API key identifier" ~name:"id" codec
```

Both calls are the same. When the caller already has a variable with the
label's name, `~name` alone passes it. This is called punning: `~name` means
`~name:name`.

A builder call reads as a list of named fields followed by its one positional
argument, here the route:

```ocaml
Spec.post ~tags:[ "Account" ] ~summary:"Log in" ~operation_id:"loginUser"
  ~body:Account_dto.login_codec
  ~response:(user_response "Authenticated user")
  ~security:Authentication.Security.public
  Route.(root / "api" / "users" / "login")
```

## Optional arguments and defaults

```ocaml
let header ?description ?(schema = `Assoc [ ("type", `String "string") ])
    ~name ~value () = ...
```

- Inside the function, `?description` is a `string option`.
- `?(schema = default)` is a plain `Yojson.Safe.t`, with `default` used when the
  caller leaves it out.
- A caller passes the value itself, `~description:"Request id"`, not
  `Some "Request id"`.

## When an omitted optional argument is filled in

OCaml fills in an omitted optional argument only once the function is applied to
a **positional argument that comes after it** in the type. Until then, the
application is partial and still waiting for the optional one:

```ocaml
let header ?description ?(schema = "string") ~name () = ...

header ~name:"x" ()  (* the header: both optionals defaulted *)
header ~name:"x"     (* still a function:
                        ?description:'a -> ?schema:string -> unit -> ... *)
```

That is why [`Response.header`](../../orest-web/response.mli) and
`Response.documented` end in `unit ->`, and why their calls end in `()`. Without
a positional argument after them, the optional arguments could never be left
out.

[`Route.param`](../../orest-web/route.mli) needs no `()`, because its last
argument, the codec, is positional.

The compiler flags a definition with no positional argument after its optional
ones:

```ocaml
let g ?(x = 1) ~y = x + y
(* Warning 16 [unerasable-optional-argument]: this optional argument cannot be
   erased. *)
```

## Forwarding an optional argument with `?label`

A wrapper that passes its own optional argument on writes `?label` at the call
site. That passes the `option` as it is, `None` included.
[`authentication.ml`](../../orest-web/authentication.ml) does this:

```ocaml
let scheme ?name ?description ?kind ~scheme () =
  let documented = security_scheme ?name ?description ?kind scheme in
  ...
```

Writing `~description` there would be a type error, because `~description`
expects a `string` and `description` is a `string option` at that point.
`?description:None` and `?description:(Some "text")` are the explicit forms.

## Labels and higher-order functions

A labeled function cannot be passed where an unlabeled one is expected:

```ocaml
let add ~step n = n + step

List.map add [ 1; 2 ]
(* Error: The value add has type step:int -> int -> int
          but an expression was expected of type 'a -> 'b
          The first argument is labeled step,
          but an unlabeled argument was expected *)
```

Supply the label first, `List.map (add ~step:1) [ 1; 2 ]`, or wrap it,
`List.map (fun n -> add ~step:1 n) [ 1; 2 ]`.

## Exercises

1. Copy `Response.header`'s signature into `utop`, remove the `unit ->`, and read
   warning 16.
2. Write a wrapper `bearer ?description ()` that forwards `?description` to a
   function taking `?description`. Then change the call to `~description` and
   read the error.
3. Reorder the labels of a `Spec.post` call in `starter/src/notes.ml` and confirm that
   `make check` still passes.
