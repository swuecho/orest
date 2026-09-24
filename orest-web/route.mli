(** Typed route patterns.

    A route is written left to right from [root]. Its type records, as a curried
    function type, the path parameters a handler receives:

    {[
      let slug = Route.param ~name:"slug" slug_codec
      Route.(root / "api" / "articles" /: slug) : (Slug.t -> 'r, 'r) Route.t
      Route.(root / "api" / "tags")             : ('r, 'r) Route.t
    ]}

    Query and header inputs join the route with [( /? )]: the decoder's value is one
    more handler argument, in route order, so an endpoint without inputs has no argument
    for them.

    {[
      Route.(root / "api" / "articles" /? list_request)  : (list_params -> 'r, 'r) Route.t
    ]}

    One value therefore provides the Dream pattern, the OpenAPI parameter metadata, and
    the decoder that applies parsed inputs to a handler, so they can never disagree. *)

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
  ('handler, 'a -> 'result) t -> 'a Request_decoder.t -> ('handler, 'result) t
(** Appends query and header inputs. They occupy no path segment; the decoded value is
    the handler's next argument. A decoder composed with [Request_decoder.Syntax]
    reports every invalid input together with the path parameters' errors. *)

val prefix : string list -> ('handler, 'result) t -> ('handler, 'result) t
(** Prepends literal segments without changing the handler's parameter types. Segments
    follow the same validation rules as [(/)]. *)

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
    shared prefix is written as a one-argument function rather than a [Group.t]-style
    value. Raises [Invalid_argument] if the two routes declare a parameter of the same
    name, which would otherwise resolve to a single [Dream.param] value. *)

val pattern : ('handler, 'result) t -> string
(** The Dream route pattern, such as ["/api/articles/:slug"]. *)

val parameters : ('handler, 'result) t -> Api_contract.parameter list
(** OpenAPI path, query, and header parameters in route order. *)

val apply :
  ('handler, 'result) t -> Dream.request -> 'handler -> ('result, App_error.t) result
(** [apply route request handler] parses every path parameter and input from a request
    matched by [pattern route] and applies them to [handler]. All invalid parameters are
    reported together as one [App_error.Invalid_input], labelled with their names. *)
