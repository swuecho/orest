# Generated OCaml client

`Api_contract.operation` is the single description of the API. The server, the
OpenAPI document, and now an OCaml client are all derived from it. The client
has three parts:

- `orest-web.api_client` (`Api_client`) is a transport-agnostic runtime that
  turns one operation plus its arguments into an HTTP exchange and interprets
  the response.
- `orest-web.client_generator` (`Client_generator`) emits an OCaml module with
  one function per operation, calling the runtime.
- `orest-web-client-unix` (`Api_client_unix`) is a separate package providing an
  HTTP/1.1 network transport, for a consumer that talks to a running server over
  a socket. Keeping it separate is deliberate: `orest-web` itself depends on no
  HTTP client, so a server-only consumer does not install `httpun`.

Because all three use the same contract as the server, a parameter that is
added, renamed, made required, or removed becomes a compile error in a consumer
rather than a runtime surprise. This is the tapir-style property: one
description, typed clients for free. The payload is typed too: a generated
operation takes the consumer's own decoder for the response and, when it has one,
the consumer's own encoder for the request body, so both directions carry an
application value rather than raw JSON.

## Generate

```sh
make client-ocaml
# or
dune exec ./scripts/generate_client.exe -- \
  --output client/ocaml/orest_api_client.ml
```

The default output, `client/ocaml/orest_api_client.ml`, is ignored by Git. It
is **not** compiled into this repository; it is a starting point for an OCaml
consumer. Generating does not require `DATABASE_URL`, a running database, or a
listening server: the command builds the endpoints with `Harness.contract_endpoints`,
exactly as the OpenAPI export does.

The generated code references `Api_client` and `Yojson.Safe.t`, so a consumer
library depends on `orest-web.api_client` and `yojson`. A call that you want
typed also references the consumer's own DTO decoder (for example
`Registry_entry.of_yojson`), which is why the generator does not need to know the
application types.

## Use

Build a client from the same endpoint list that serves the API:

```ocaml
let operations = Orest_web.Endpoint.contracts App.endpoints
let client =
  Api_client.make
    ~auth:(fun () -> Some (Token_store.current ()))
    ~transport:(Api_client.dream_transport handler)  (* in-process *)
    ~base_url:"http://localhost:8080"
    ~operations
    ()

let () =
  match Api_client.call_json
          ~operation_id:"getProjectRegistryEntry"
          ~path:[ ("project", project); ("id", entry) ] client with
  | Ok json -> ...
  | Error error -> ...
```

Or use the generated facade, whose labels come from the contract, and pass the
application's decoder so the result is typed:

```ocaml
match Orest_api_client.get_project_registry_entry
        ~project ~id ~decode:Registry_entry.of_yojson client with
| Ok (entry : Registry_entry.t) -> ...
| Error error -> ...
```

Pass `~decode:Api_client.json_decoder` to keep the raw `Yojson.Safe.t` result, so
a call site can choose how much typing it wants.

The generated functions make path parameters required labelled arguments, query
and header parameters labelled arguments (`~name` when required, `?name` when
optional), a repeated query parameter a list, the success decoder `~decode`, and,
for an operation with a request body, the encoder `~encode` and the value `~body`
(or `?body`). The client is the final positional argument, so the optional
arguments work at every call site.

## Typed payloads

Both directions of the payload are typed by the consumer, not by the generator. A
JSON operation takes `~decode`, and the result type is inferred from it; an
operation with a request body takes `~encode` and `~body`:

```ocaml
match Orest_api_client.create_note
        ~encode:Note.to_yojson ~body:{ Note.text = "hello" }
        ~decode:Note.of_yojson client with
| Ok (note : Note.t) -> ...
| Error error -> ...
```

Pass `~decode:Api_client.json_decoder` and `~encode:(fun json -> json)` to keep a
raw `Yojson.Safe.t`, so a call site chooses how much typing it wants. Request-body
validation still runs on the server; the encoder only produces the wire value.

## What the generator types, and what it does not

The contract carries JSON Schemas, not application types. The generator uses
them to infer only the outer shape of the *call*: a parameter's `integer` becomes
`int`, `boolean` becomes `bool`, an array becomes a list, and everything else
remains `string`.

Payloads are typed by the consumer through `~decode` and `~encode`, so the
generator never invents OCaml record and variant types from JSON Schema, which
would duplicate the DTO modules the application already has and would be lossy
for `oneOf`, `anyOf`, and `$ref`. The generator types the shape of the call; the
application types the shape of the payload.

## Transports

`Api_client.make` takes any `transport`:

```ocaml
type request = { method_ : string; url : string;
                 headers : (string * string) list; body : string option }
type response = { status : int; headers : (string * string) list; body : string }
type transport = request -> (response, string) result Lwt.t
```

`Api_client.dream_transport handler` runs the exchange in-process through a
Dream handler, which is what the tests use and what a same-process consumer
wants.

For a real socket, the separate `orest-web-client-unix` package provides
`Api_client_unix.transport`, an HTTP/1.1 client over a fresh TCP connection per
request:

```ocaml
let client =
  Api_client.make
    ~transport:(Api_client_unix.transport ~timeout:10. ())
    ~base_url:"http://inventory.internal:8080"
    ~operations
    ()
```

It resolves the URL's host and port, sends the request, and frames the response
with `httpun-lwt-unix` (`Content-Length`, chunked, or connection-close).
`~timeout` bounds the whole exchange. Only `http://` is supported: `https://`
returns a transport error rather than connecting without verifying a
certificate, because the `lwt_ssl` binding available here offers no server-name
indication. A deployment that needs TLS supplies its own {!Api_client.transport}
through the same `~transport` argument; nothing else changes.

A transport reports connection-level problems as `Error diagnostic`; an
HTTP error status is a successful exchange that the runtime turns into
`Unexpected_status`.

## Errors

`Api_client.error` distinguishes:

- `Unknown_operation` — a hand-written call named an id not in the contract.
- `Transport` — the transport could not complete the exchange.
- `Missing_parameter` — a parameter the contract marks required was not sent.
- `Unexpected_status` — the response status is not a documented success.
- `Invalid_response` — a success body did not decode as its documented schema.

`Api_client.pp_error` renders any of them for logs and test failures.

## Tests

`support/client_generator/test` is the reference. At build time a dune rule
generates a client from a fixture contract and compiles it into the test, so a
generator change that emits unbuildable code fails the build. The same test
then drives the generated functions in-process against the fixture's Dream
handler, covering path, query, and header parameters, a JSON body, JSON and
no-content responses, authentication, and the error cases above.
