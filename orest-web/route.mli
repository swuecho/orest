(** Typed route patterns.

    A route is written left to right from [root]. Its type records, as a curried
    function type, the path parameters a handler receives:

    {[
      let slug = Route.param ~name:"slug" slug_codec
      Route.(root / "api" / "articles" /: slug) : (Slug.t -> 'r, 'r) Route.t
      Route.(root / "api" / "tags")             : ('r, 'r) Route.t
    ]}

    Query and header inputs join the route the same way, as one {!Request_decoder}
    argument after the path parameters:

    {[
      Route.(root / "api" / "articles" /? article_query) : (query -> 'r, 'r) Route.t
    ]}

    One value therefore provides the route pattern, the OpenAPI parameter metadata, and
    the decoder that applies parsed parameters to a handler, so the three can never
    disagree. *)

type 'a param
(** A named, typed path parameter. *)

type ('handler, 'result) t
(** A route whose path parameters, applied in order to a ['handler], produce a
    ['result]. A route without parameters has type [('r, 'r) t]. *)

val param : ?description:string -> name:string -> 'a Scalar_codec.t -> 'a param

val root : ('result, 'result) t
(** The route ["/"]. *)

val ( / ) : ('handler, 'result) t -> string -> ('handler, 'result) t
(** Appends one literal segment. Raises [Invalid_argument] if the segment is empty,
    contains ['/'], or starts with [':']. *)

val ( /: ) : ('handler, 'a -> 'result) t -> 'a param -> ('handler, 'result) t
(** Appends a parameter segment. Raises [Invalid_argument] if the route already has a
    parameter of the same name, which would otherwise shadow it. *)

val ( /? ) :
  ('handler, 'a -> 'result) t -> ('a, 'a) Request_decoder.t -> ('handler, 'result) t
(** Appends query and header inputs as one argument. Their parameters are documented
    after the route's path parameters that precede them. *)

val scope : ('handler, 'mid) t -> ('mid, 'result) t -> ('handler, 'result) t
(** [scope outer inner] prepends [outer] to [inner], so a shared prefix route is written
    once and reused under every route of a resource:

    {[
    let project = Route.(root /: project_id)
    let route = Route.scope project Route.(root / "entries" /: entry_id)
    (* handler : project_id -> entry_id -> ... *)
    ]}

    The prefix's parameters become the handler's leading arguments, in route order.

    Bind a reusable prefix as a {e function}, taking the inner route and returning
    [scope prefix inner]:

    {[
    let project route = Route.scope Route.(root /: project_id) route
    ]}

    The partially applied [Route.scope Route.(root /: project_id)] is a value, not a
    syntactic function, so the value restriction leaves its route type weakly
    polymorphic: the first endpoint that uses it fixes the handler type for every later
    one, and the second fails to typecheck. Eta-expanding generalizes it, which is why a
    shared prefix is written as a one-argument function rather than a value. Raises
    [Invalid_argument] if the two routes declare a parameter of the same name, which
    would otherwise resolve to a single path parameter value. *)

val pattern : ('handler, 'result) t -> string
(** The route pattern, such as ["/api/articles/:slug"], in the [:name] syntax a router
    matches. *)

val parameters : ('handler, 'result) t -> Api_contract.parameter list
(** OpenAPI path parameters in route order. *)

val apply :
  ('handler, 'result) t -> Http.request -> 'handler -> ('result, App_error.t) result
(** [apply route request handler] parses every path parameter and query or header input
    from a request matched by [pattern route] and applies them to [handler] in order.
    All invalid parameters are reported together as one [App_error.Invalid_input],
    labelled with their names. *)

type target = {
  path : string;  (** The concrete path, each parameter printed and percent-encoded. *)
  query : (string * string) list;
  headers : (string * string) list;
}
(** Where a request built from a route goes, and the inputs it carries. *)

val format : ('handler, 'result) t -> (target -> 'result) -> 'handler
(** [format route finish] is the client direction of {!apply}: a curried function taking
    the same leading arguments as a handler of [route], which prints each one with its
    codec and passes the rendered {!target} to [finish]. For every route and arguments,
    a router matching [target.path] against {!pattern} and {!apply} recover the
    arguments. *)

val render : target -> string
(** The request target a client sends: the path, then the query with every name and
    value percent-encoded except RFC 3986 unreserved characters, so any server decodes
    the same values. *)

val reformat : ('handler, 'result) t -> Http.request -> (target, App_error.t) result
(** [reformat route request] is {!apply} followed by {!format} without a handler: it
    parses every input of [request] and prints it back with the same codec. For a
    request a client built with {!format}, the result is the same target. Invalid inputs
    are reported together, as by {!apply}. *)
