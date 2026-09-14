(** Typed route patterns.

    A route is written left to right from [root]. Its type records, as a curried
    function type, the path parameters a handler receives:

    {[
      let slug = Route.param ~name:"slug" slug_codec
      Route.(root / "api" / "articles" /: slug) : (Slug.t -> 'r, 'r) Route.t
      Route.(root / "api" / "tags")             : ('r, 'r) Route.t
    ]}

    One value therefore provides the Dream pattern, the OpenAPI parameter metadata, and
    the decoder that applies parsed parameters to a handler, so the three can never
    disagree. *)

type 'a param
(** A named, typed path parameter. *)

type ('handler, 'result) t
(** A route whose path parameters, applied in order to a ['handler], produce a
    ['result]. A route without parameters has type [('r, 'r) t]. *)

val param : ?description:string -> name:string -> 'a Request_decoder.Codec.t -> 'a param

val root : ('result, 'result) t
(** The route ["/"]. *)

val ( / ) : ('handler, 'result) t -> string -> ('handler, 'result) t
(** Appends one literal segment. Raises [Invalid_argument] if the segment is empty,
    contains ['/'], or starts with [':']. *)

val ( /: ) : ('handler, 'a -> 'result) t -> 'a param -> ('handler, 'result) t
(** Appends a parameter segment. Raises [Invalid_argument] if the route already has a
    parameter of the same name, which would otherwise shadow it. *)

val prefix : string list -> ('handler, 'result) t -> ('handler, 'result) t
(** Prepends literal segments without changing the handler's parameter types. Segments
    follow the same validation rules as [(/)]. *)

val pattern : ('handler, 'result) t -> string
(** The Dream route pattern, such as ["/api/articles/:slug"]. *)

val parameters : ('handler, 'result) t -> Api_contract.parameter list
(** OpenAPI path parameters in route order. *)

val apply :
  ('handler, 'result) t -> Dream.request -> 'handler -> ('result, App_error.t) result
(** [apply route request handler] parses every parameter from a request matched by
    [pattern route] and applies them to [handler]. All invalid parameters are reported
    together as one [App_error.Invalid_input], labelled with their names. *)
