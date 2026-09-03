(** JSON conversion, domain validation, and OpenAPI schema kept in one typed value. *)

module Request : sig
  type ('wire, 'domain) t

  val make :
    decode:(Yojson.Safe.t -> ('wire, string) result) ->
    validate:('wire -> 'domain Validation.t) ->
    schema:Yojson.Safe.t ->
    ('wire, 'domain) t

  val identity :
    decode:(Yojson.Safe.t -> ('value, string) result) ->
    schema:Yojson.Safe.t ->
    ('value, 'value) t

  val decode : ('wire, 'domain) t -> Yojson.Safe.t -> ('wire, string) result
  val validate : ('wire, 'domain) t -> 'wire -> 'domain Validation.t
  val schema : ('wire, 'domain) t -> Yojson.Safe.t
end

module Response : sig
  type 'domain t

  val make : encode:('domain -> Yojson.Safe.t) -> schema:Yojson.Safe.t -> 'domain t
  val encode : 'domain t -> 'domain -> Yojson.Safe.t
  val schema : 'domain t -> Yojson.Safe.t
  val list : 'domain t -> 'domain list t
  val string : string t

  val wrap : ?component:string -> key:string -> 'domain t -> 'domain t
  (** [wrap ~key codec] encodes as the single-key object [{key: codec}], the envelope
      shape of [{"user": ...}] or [{"comments": [...]}], with the matching object schema
      registered as [component] when given. *)
end
