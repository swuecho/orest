# Endpoint implementation: without and with GADTs

This note compares the two implementations of `Endpoint`. The complete non-GADT
version is retained in
[`docs/product/reference/endpoint_without_gadt.ml`](reference/endpoint_without_gadt.ml). It is
an exact snapshot of `lib/web/endpoint.ml` at commit `022e755`, the parent of the
initial GADT conversion. That commit predates this repository's history (the
framework was split out of an application repository later), so the snapshot file
is the record.

The active implementation is [`orest-web/endpoint.ml`](../../orest-web/endpoint.ml). It has
continued to evolve since the initial GADT conversion: typed `Request_decoder`
values, the `Route` DSL, the derived error catalogue, and the removal of the
untyped `Raw` builder. The snapshot therefore shows APIs that no longer exist,
such as `Raw`, string paths, and hand-written error-response lists, and it builds
Dream handlers, a server the framework has since dropped
([ADR 0009](../decisions/0009-standalone-http-server-replaces-dream.md)); read it for
the design comparison, not as a reference for the current surface. The comparison below focuses on the design change rather
than incidental differences between the historical and current APIs.

## Short version

Both versions execute the same HTTP pipeline and expose convenient endpoint builders.
The difference is where invalid endpoint combinations are rejected.

| Question | Without GADTs | With GADTs |
| --- | --- | --- |
| Where is the pipeline assembled? | Separately in each builder/helper | Once in `compile` |
| Can GET accidentally be paired with a body internally? | Yes; conventions and builder choice prevent it | No; the method/body indices disagree |
| Can a 204 endpoint return a JSON value internally? | Yes; separate helpers must be used correctly | No; the `No_content` success value fixes the output type to `unit` |
| Does auth determine the handler context type? | Each auth helper wires this manually | `authentication` carries the context type |
| Must a decoder agree with the handler argument? | Each builder signature enforces its own pairing | The existential request type ties them together in `operation` |
| Amount of type machinery | Low | Higher |
| Duplication when adding route shapes | Higher | Lower in execution, but builders still provide ergonomic wrappers |
| Best use | Small, stable endpoint surface | Growing endpoint DSL where illegal combinations matter |

## Without GADTs: functions enforce the convention

The reference version constructs a Dream handler directly in every public builder.
For example, an authenticated JSON body endpoint is assembled by composing ordinary
functions:

```ocaml
let post_json_with_auth ~auth ~body ~response path operation =
  let handler request =
    with_json_body_and_auth auth body response operation request
  in
  post
    ~security:(Authentication.security auth)
    ~request_schema:body.body_schema
    ~responses:[ Response.Internal.documented_json_response response ]
    path handler
```

This is easy to read locally: authentication, body decoding, validation, and response
encoding are visible as normal function calls. Its weakness appears while extending
the module. `post_json_with_auth`, `put_json_with_auth`, and similar builders repeat
the same assembly rules. Nothing in a shared specification type prevents a maintainer
from wiring a GET to body decoding, documenting JSON while returning 204, or choosing
a security declaration that differs from the authentication policy.

The public builder signatures still provide useful safety to callers. The missing
safety is mainly inside the endpoint implementation, where new combinations are
defined.

## With GADTs: values carry the invariant

The GADT version first described an endpoint using indexed values. The method index
shown here was later removed; see [Since: the method index](#since-the-method-index).


```ocaml
type _ endpoint_method =
  | Get_method : no_body endpoint_method
  | Post_method : 'body endpoint_method
  | Put_method : 'body endpoint_method
  | Patch_method : has_body endpoint_method
  | Delete_method : no_body endpoint_method

type (_, _, _) operation =
  | Without_body :
      'request Request_decoder.t
      * ('context -> 'request -> Dream.request -> 'output result_lwt)
      -> (no_body, 'context, 'output) operation
  | With_body :
      'request Request_decoder.t
      * ('raw, 'input) json_body
      * ('context -> 'request -> 'input -> Dream.request -> 'output result_lwt)
      -> (has_body, 'context, 'output) operation
```

The shared `'body` index connects the method to the operation. The `'output` index
connects the handler result to the success value: `compile` receives a specification
whose `operation` produces `'output` and whose `success` is a `'output success`, so a
JSON codec's output type and a 204's `unit` are checked against the same slot.
`'context` connects authentication to the handler. The request decoder's type is
existential, but the constructor requires the corresponding handler argument to be
the same type.

The representation itself is a private GADT value rather than a type index:

```ocaml
type 'output success = private
  | Json : 'output json_response -> 'output success
  | No_content : unit header list -> unit success
```

`compile` therefore matches only the valid method/body pairs and renders the success
value once, assembling authentication, request decoding, body decoding, validation,
execution, response encoding, and OpenAPI metadata in one place.

## Concrete failures caught by the GADT version

These examples cannot be represented by the active specification type:

```ocaml
(* GET plus a body: [no_body] cannot equal [has_body]. *)
{ meth = Get_method; operation = With_body (...); ... }

(* A 204 response whose handler returns a resource: [No_content] fixes the
   output slot to [unit]. *)
Endpoint.delete route ~response:(Response.no_content ())
  (fun _context -> App_effect.return "not unit")

(* A JSON response whose codec encodes a different type than the handler returns. *)
Endpoint.get route ~response:(Response.json int_codec)
  (fun _context -> App_effect.return "not an int")
```

Compile-failure coverage for these invariants lives in
[`orest-web/test/endpoint_type_safety_test.ml`](../../orest-web/test/endpoint_type_safety_test.ml).

## Since: the method index

The `endpoint_method` index and the `'body` index of `operation` have since been
removed. `Endpoint.get` and `Endpoint.delete` are the only builders that construct a
`Without_body` operation, and `post`, `put`, and `patch` the only ones that construct
`With_body`, so the pairing the index enforced is decided in one place by which builder
is called, and `compile` now takes the method as a plain `Api_contract.http_method`. The
`'context` and `'output` indices, which do connect values a caller supplies, remain:
`operation` is `('context, 'output) operation`, and the success response is still a
`'output Response.success`, now abstract rather than a private GADT.

## Trade-off and recommendation

The non-GADT version wins on immediate familiarity and gives a useful baseline for
understanding what the type indices replace. The GADT version is preferable for the
active code because the endpoint surface includes authentication, typed request
parameters, optional bodies, JSON responses, and 204 responses. Those dimensions
create enough combinations that central compilation and compile-time rejection pay
for the additional type syntax.

Keep the historical implementation as a learning and design reference; keep the GADT
implementation as the production path. Do not compile both modules into the web
library: two endpoint implementations would invite drift and make it unclear which
one defines the contract.
