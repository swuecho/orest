(** The client interpreter for endpoint specs.

    [call client spec] is a function with the handler's argument types minus the
    context: the route's path parameters and query inputs, then the body a client sends.
    It formats the route, encodes the inputs and the body with the spec's own codecs,
    sends the exchange over the client's {!Api_client.transport}, and decodes the
    success body with the spec's response codec. The server and the client therefore
    read one description, and a changed spec is a compile error at every call:

    {[
      let* entry =
        Client.call client (Registry_api.get_project_registry_entry ()) project id ()
    ]}

    A spec is shared as a [unit ->] function precisely so that this instantiation and
    the server's can differ. *)

type t

val make :
  ?token:(unit -> string option) ->
  ?headers:(string * string) list ->
  transport:Api_client.transport ->
  base_url:string ->
  unit ->
  t
(** [base_url] may carry a trailing slash, which is ignored. [token] is read on every
    call; the client sends it to every operation that documents a token, in the
    [Authorization] header formatted with the documented scheme, or as the documented
    cookie ([Cookie: <name>=<token>]). [headers] are added to every request. A JSON body
    is sent as [application/json] and a form body as the {!Orest_web.Form_data.encode} encoding:
    URL-encoded, or multipart when it carries a file. *)

type error =
  | Status of {
      status : int;
      code : string option;
      message : string option;
      body : string;
    }
      (** The server answered with a status outside [2xx]. [code] and [message] are read
          from the framework's default error body ([{"code", "error"}]) when the body
          has that shape. *)
  | Transport of string  (** The transport could not complete the exchange. *)
  | Invalid_response of string
      (** A [2xx] body that the spec's response codec could not decode. *)

val pp_error : Format.formatter -> error -> unit

val call :
  t -> ('fn, 'bw -> ('ow, error) result Lwt.t, 'bw, 'b, 'out, 'ow) Spec.t -> 'fn
(** [call client spec] is the client's half of [Endpoint.implement]: see the module
    description. *)
