# Typed OCaml client

An OCaml consumer calls the API through the same endpoint specs the server
implements. Each spec in `lib/api` (see the
[decision record](../decisions/0004-transport-neutral-core-and-interpreters.md))
describes one operation: its route, query inputs, body codec, response codec, and
documented security. The server attaches a handler with `Endpoint.implement`; a
client calls the spec with `Client.call`. There is no generated code, and so no
generated file that can fall out of date.

## Parts

- `orest-web.client` (`Orest_web_client.Client`) is the client interpreter.
  `Client.call client spec` is a function taking the handler's arguments minus the
  authentication context: the route's path parameters and query inputs, then the
  body.
- `lib/api` (`orest_api`) holds the application's specs and wire types. A consumer
  links it; it depends on no server and no adapter, and `make architecture-rules`
  keeps it that way.
- `orest-web.api_client` (`Api_client`) holds only the request, response, and
  transport types the client and a transport share.
- `orest-web-client-unix` (`Api_client_unix`) is a separate package providing a
  network transport, so a consumer that only runs in-process does not install
  `httpun`.

## Use

```ocaml
let client =
  Client.make
    ~token:(fun () -> Some (Token_store.current ()))
    ~transport:(Api_client_unix.transport ~timeout:10. ())
    ~base_url:"http://registry.internal:8080" ()

let* entry =
  Client.call client (Registry_api.get_project_registry_entry ()) project id ()
```

`project` is a `Project_id.t` and `id` an `Entry_id.t`, exactly as the server's
handler receives them. The trailing `()` is the body, which a `get` does not have. The
result is `(Registry_dto.entry_detail, Client.error) result`: the wire value the spec's
response codec decodes. A spec that changes, such as a parameter added, a body type
changed, or a route moved, is a compile error at every call.

Each argument is printed by its spec's codec, so the client sends exactly what the
server parses: path segments and query values are percent-encoded by
`Route.render`, and the body is encoded by the spec's request codec. The token is
sent, in the documented scheme, only to operations whose spec documents one.

## Transports

`Client.make` takes any `Api_client.transport`:

```ocaml
type request = { method_ : string; url : string;
                 headers : (string * string) list; body : string option }
type response = { status : int; headers : (string * string) list; body : string }
type transport = request -> (response, string) result Lwt.t
```

- `Orest_web_runtime.Router.transport handler` runs the exchange in-process
  through an `Http.handler`, with no socket. The application tests use it through `Harness.client`,
  which also validates each exchange against the contract
  (`Orest_web_testing.Conformance.transport`).
- `Api_client_unix.transport` is an HTTP/1.1 client over a fresh TCP connection per
  request. It frames the response with `httpun-lwt-unix`, and `~timeout` bounds the
  whole exchange. Only `http://` is supported: `https://` returns a transport error
  rather than connecting without verifying a certificate, because the `lwt_ssl`
  binding available here offers no server-name indication. A deployment that needs
  TLS supplies its own transport; nothing else changes.

A transport reports connection-level problems as `Error diagnostic`; an HTTP error
status is a completed exchange that the client interprets.

## Errors

`Client.error` distinguishes:

- `Status` — the server answered outside `2xx`. `code` and `message` are read from
  the framework's default error body when it has that shape, and `body` keeps the
  whole answer.
- `Transport` — the transport could not complete the exchange.
- `Invalid_response` — a `2xx` body the spec's response codec could not decode.

`Client.pp_error` renders any of them for logs and test failures.

## History

The previous OCaml client was generated from the type-erased contract and called by
operation id; [the typed-payloads plan](../history/typed-payloads-plan.md) records
why a codegen-free typed client was first thought impossible, and the decision
record above records what changed.
