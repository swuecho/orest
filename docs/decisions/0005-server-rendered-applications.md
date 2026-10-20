# 0005 — Server-rendered applications: HTML, redirects, forms, and cookies

**Status: accepted (2026-10-20).** Amends
[ADR 0003](0003-framework-scope-ergonomics-first.md), which deferred these features
until a concrete consumer needed them.

## Context

ADR 0003 scoped `orest-web` to what the registry API exercises: JSON request and
response bodies and a bearer token in the `Authorization` header. It listed HTML, redirects,
binary bodies, form and multipart bodies, and cookies as gaps. It deferred each one
until a concrete requirement appeared, because a feature that no caller uses cannot be
verified by the derived artifacts.

Such a requirement now exists. An OCaml port of Basecamp's Campfire chat (a Rails
application) is being built against the installed `orest-web` opam package, in a
separate repository. The port must keep Rails' URLs, cookies, and server-rendered HTML,
so that existing browsers, bookmarks, and sessions keep working. A single Rails
controller action does all of the following:

- reads the session from a signed cookie rather than an `Authorization` header;
- accepts an HTML form, either `application/x-www-form-urlencoded` or
  `multipart/form-data` with a file upload. Field names such as `user[ids][]` repeat,
  and their order matters;
- answers with rendered HTML, a `302` redirect, or a turbo-stream. The answer can
  depend on the outcome, so one endpoint can return different statuses and media types;
- redirects to the sign-in page, rather than answering a JSON `401`, when the session
  is missing.

In the current framework, a request carries no method, target, client address, or
cookies. A success is either `Response.json` or `Response.no_content`. A request body
is always JSON. An authentication policy can only read a token from `Authorization`,
and every error is answered with the JSON error body.

## Decision

The framework gains the smallest typed additions that let this consumer declare its
endpoints with the DSL, without a second endpoint mechanism. Each addition is
documented in its `.mli` and tested in `orest-web/test`.

1. **Request facts.** `Http.meth`, `Http.target`, `Http.path`, `Http.client`,
   `Http.cookies`, and `Http.cookie`. Cookies are parsed from the `Cookie` header as
   RFC 6265 cookie pairs, and values are not URL-decoded: a Rails cookie value is
   URL-safe base64 with `--` separators, and the application verifies it byte for
   byte. The Dream interpreter fills the new fields.
2. **Response builders.** `Http.html`, `Http.redirect`, and `Http.bytes`. A response
   can carry several `Set-Cookie` headers. The Dream interpreter emits a repeated
   header name as separate headers.
3. **A handler-built success.** `Response.http ~media_types ()`: the handler returns
   the complete `Http.response`. The contract documents it as the `default` response,
   with a string schema under each media type. A contract response, and a request body,
   now record their media types (`Api_contract.response.media_types` and
   `request_body.media_types`). JSON is written as before, so the committed contract
   artifacts do not move.
4. **Form bodies.** A core `Form_data` module parses and encodes URL-encoded and
   multipart bodies, keeping field order and repeated names. It has no Dream
   dependency, as required by [ADR 0004](0004-transport-neutral-core-and-interpreters.md).
   `Api_codec.Request.form` accepts both form media types. `Request_body` applies the
   same size limits as for JSON. An endpoint's `max_body_bytes` can raise the limit
   above the server's JSON limit for uploads.
5. **Authentication from the whole request.** `Authentication.make ~security resolve`
   is the general constructor. `public`, `scheme`, and `bearer` are special cases of it.
   `Authentication.Security.cookie` documents an OpenAPI `apiKey` scheme with
   `in: cookie`. A handler still receives only its context, so a controller that
   needs the request's method, target, or other cookies uses a policy whose context
   is the request itself. This adds no second way to pass the request in.
6. **Non-JSON error answers.** `Error_policy.make ?respond ?respond_request_error` adds
   hooks that can answer an error with any `Http.response`: for example, a redirect to
   the sign-in page or an HTML `404`. The policy still logs infrastructure failures,
   and the router fallbacks in `Server.handler` (`404`, `405`, and escaped exceptions)
   use the same hooks.

The following stay out of the framework.

- **WebSockets (Action Cable) and streamed or range file downloads.** They are not
  request/response exchanges that the contract can describe. They stay plain Dream
  routes, mounted with `Server.handler ?routes`, which already exists for this.
- **Rails-specific behaviour.** Signed and encrypted cookies, the `Set-Cookie`
  attributes Rails chooses, nested-parameter parsing (`user[ids][]` into a tree), CSRF
  tokens, the flash, and `_method` overrides belong to the application. The framework
  provides the raw facts each one needs: ordered fields, raw cookie values, and the
  method. It does not choose a Rails convention for every consumer.

## Alternatives

- **Serve the HTML application with plain Dream routes beside the typed API.** This
  needs no framework change. It was rejected because the port would lose the
  framework's benefits on most of its surface: typed routes, the exception boundary,
  one error policy, and an endpoint index that a reviewer can read. It would also end
  up with two ways to declare an endpoint in one application.
- **A separate `Html_endpoint` DSL.** This would duplicate `Spec` and `Endpoint` in
  order to change only the body and response kinds. The existing GADT and codec seams
  (`Response.success`, `Api_codec.Request.t`) already allow new kinds, which is the
  reason ADR 0004 made them values.
- **A typed `Response.html` and a typed redirect as separate success constructors.**
  These were rejected because one Rails action chooses its answer at runtime: it
  renders on a validation failure and redirects on success. With one constructor per
  shape, the handler could return only one of them. A handler-built `Http.response` is
  the honest type, and the contract documents it as `default`.
- **Nested-parameter decoding in `Form_data`.** This was rejected because Rack's
  bracket grammar is a Rails convention, not part of HTML forms. The flat, ordered
  list is lossless, so the application can build the tree it needs.
- **URL-decoding cookie values.** This was rejected because RFC 6265 does not define an
  encoding for cookie values. Decoding would corrupt a value that contains `%` or `+`
  and is compared byte for byte.

## Consequences

The framework now has a second consumer with different needs, and that is the
condition under which ADR 0003 said its rule must be re-argued. The additions are
limited to what Campfire uses. Conditional requests, problem+json, streaming, and
idempotency keys remain deferred under ADR 0003's rule.

The registry API does not change. Its contract baseline, route index, and schema index
are byte-identical, because a JSON body and a JSON response render exactly as before.
The contract now carries media types, so a later change to a media type is reported
by `api_contract_diff`.

The new features have no caller in this repository. They are tested only by the
framework's own tests (`orest-web/test`), not by an application. This is the cost ADR
0003 warned about. It is accepted because the caller exists in another repository.

This record is wrong if the Campfire port stops using the framework, or if it needs a
Rails behaviour in every consumer. In that case, the behaviour should be provided by a
library layered on `orest-web`, not added to the core.
