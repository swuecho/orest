(* An endpoint's description: everything [Endpoint.implement] needs except the handler
   and the authentication policy, and everything the contract is derived from. *)

type ('bw, 'b, 'ret, 'h, 'c) body_arity =
  | No_body : (unit, unit, 'ret, 'ret, 'ret) body_arity
  | Body : ('bw, 'b, 'ret, 'b -> 'ret, 'bw -> 'ret) body_arity

type ('fn, 'r, 'bw, 'b, 'out, 'ow, 'ret, 'h, 'c) t = {
  route : ('fn, 'r) Route.t;
  arity : ('bw, 'b, 'ret, 'h, 'c) body_arity;
  body : ('bw, 'b) Api_codec.Request.t;
  response : ('out, 'ow) Response.success;
  policy : Error_policy.t;
  max_body_bytes : int option;
  idempotent : bool;
  contract : Api_contract.operation;
}

type ('fn, 'r, 'ret, 'bw, 'b, 'out, 'ow) with_body =
  ('fn, 'r, 'bw, 'b, 'out, 'ow, 'ret, 'b -> 'ret, 'bw -> 'ret) t

type ('fn, 'r, 'ret, 'out, 'ow) no_body =
  ('fn, 'r, unit, unit, 'out, 'ow, 'ret, 'ret, 'ret) t

type ('fn, 'r, 'ret, 'body, 'out) wire =
  ('fn, 'r, 'ret, 'body, 'body, 'out, 'out) with_body

type ('fn, 'r, 'ret, 'bw, 'b, 'out) wire_response =
  ('fn, 'r, 'ret, 'bw, 'b, 'out, 'out) with_body

type ('fn, 'r, 'ret, 'out) wire_no_body = ('fn, 'r, 'ret, 'out, 'out) no_body

let location_name = function `Path -> "path" | `Query -> "query" | `Header -> "header"

(* OpenAPI requires (name, in) to be unique per operation, and two query parameters of
   one name would be decoded twice with the second silently winning. *)
let check_unique_parameters ~operation_id (parameters : Api_contract.parameter list) =
  let rec loop seen = function
    | [] -> ()
    | (parameter : Api_contract.parameter) :: rest ->
        let key = (parameter.name, parameter.location) in
        if List.mem key seen then
          invalid_arg
            (Printf.sprintf "endpoint %s: %s parameter %S is declared twice"
               operation_id
               (location_name parameter.location)
               parameter.name);
        loop (key :: seen) rest
  in
  loop [] parameters

(* A default summary for an operation that omits one: [listTeamMembers] reads as
   "List team members". An explicit summary always wins. *)
let humanize_operation_id operation_id =
  let buffer = Buffer.create (String.length operation_id + 8) in
  String.iteri
    (fun index character ->
      match character with
      | 'A' .. 'Z' ->
          if index > 0 then Buffer.add_char buffer ' ';
          Buffer.add_char buffer (Char.lowercase_ascii character)
      | character -> Buffer.add_char buffer character)
    operation_id;
  String.capitalize_ascii (Buffer.contents buffer)

(* The request body and its error responses as documented. A request error may share a
   status with an application error, for example when malformed JSON is answered with
   422; the catalogue documents each status once. *)
let document_body body ~policy =
  let documented required =
    ( Some
        {
          Api_contract.schema = Api_codec.Request.schema body;
          required;
          media_types = Api_codec.Request.media_types body;
        },
      Error_policy.request_error_responses policy )
  in
  match Api_codec.Request.presence body with
  | Api_codec.Request.Required -> documented true
  | Api_codec.Request.Optional _ -> documented false
  | Api_codec.Request.Ignored _ -> (None, [])

(* The header an idempotent operation accepts. It is documented here and read by the
   endpoint, not decoded by the route, so the handler never sees it. *)
let idempotency_key_parameter : Api_contract.parameter =
  {
    name = Idempotency.header;
    location = `Header;
    required = false;
    description =
      Some
        "A unique value for this request. A retry with the same key is answered with \
         the first response instead of running again.";
    schema =
      `Assoc
        [
          ("type", `String "string");
          ("minLength", `Int 1);
          ("maxLength", `Int Idempotency.max_key_length);
        ];
  }

let make meth ?(tags = []) ?(policy = Error_policy.make ()) ?description
    ?(deprecated = false) ?max_body_bytes ?(idempotent = false) ?summary ~security
    ~operation_id ~arity ~body ~response route =
  let parameters =
    Route.parameters route @ if idempotent then [ idempotency_key_parameter ] else []
  in
  check_unique_parameters ~operation_id parameters;
  let request_body, request_errors = document_body body ~policy in
  (* A public operation with a derived error catalogue omits 401 and 403 because it has
     no authentication scheme or principal. An explicit [~error_responses] list is kept
     verbatim so public credential endpoints (such as login) can document 401. *)
  let error_responses = Error_policy.error_responses ~security policy in
  let responses = Response.Internal.document response :: error_responses in
  let undocumented (candidate : Response.t) =
    not
      (List.exists
         (fun (response : Response.t) -> response.status = candidate.status)
         responses)
  in
  let contract : Api_contract.operation =
    {
      meth;
      path = Route.pattern route;
      tags;
      summary = Option.value summary ~default:(humanize_operation_id operation_id);
      summary_explicit = Option.is_some summary;
      description;
      operation_id;
      deprecated;
      parameters;
      request_body;
      responses = responses @ List.filter undocumented request_errors;
      security;
    }
  in
  { route; arity; body; response; policy; max_body_bytes; idempotent; contract }

(* Each builder is eta-expanded: a partial application of [make] would be weakly
   polymorphic, fixing its types at the first use. *)
let get ?tags ?policy ?description ?deprecated ?summary ~security ~operation_id
    ~response route =
  make `GET ?tags ?policy ?description ?deprecated ?summary ~security ~operation_id
    ~arity:No_body ~body:Api_codec.Request.no_body ~response route

let delete ?tags ?policy ?description ?deprecated ?summary ~security ~operation_id
    ~response route =
  make `DELETE ?tags ?policy ?description ?deprecated ?summary ~security ~operation_id
    ~arity:No_body ~body:Api_codec.Request.no_body ~response route

let post_no_body ?tags ?policy ?description ?deprecated ?idempotent ?summary ~security
    ~operation_id ~response route =
  make `POST ?tags ?policy ?description ?deprecated ?idempotent ?summary ~security
    ~operation_id ~arity:No_body ~body:Api_codec.Request.no_body ~response route

let post ?tags ?policy ?description ?deprecated ?max_body_bytes ?idempotent ?summary
    ~security ~operation_id ~body ~response route =
  make `POST ?tags ?policy ?description ?deprecated ?max_body_bytes ?idempotent ?summary
    ~security ~operation_id ~arity:Body ~body ~response route

let put ?tags ?policy ?description ?deprecated ?max_body_bytes ?summary ~security
    ~operation_id ~body ~response route =
  make `PUT ?tags ?policy ?description ?deprecated ?max_body_bytes ?summary ~security
    ~operation_id ~arity:Body ~body ~response route

let patch ?tags ?policy ?description ?deprecated ?max_body_bytes ?idempotent ?summary
    ~security ~operation_id ~body ~response route =
  make `PATCH ?tags ?policy ?description ?deprecated ?max_body_bytes ?idempotent
    ?summary ~security ~operation_id ~arity:Body ~body ~response route

let contract spec = spec.contract
let route spec = spec.route
let arity spec = spec.arity
let body spec = spec.body
let response spec = spec.response
let policy spec = spec.policy
let max_body_bytes spec = spec.max_body_bytes
let idempotent spec = spec.idempotent

let validate_body check spec =
  { spec with body = Api_codec.Request.and_then check spec.body; arity = Body }

let contramap_response f spec =
  { spec with response = Response.contramap f spec.response }

module type SCOPE = sig
  type 'a prefix

  val tags : string list
  val security : Api_contract.security
  val policy : Error_policy.t option
  val scope : ('h, 'r) Route.t -> ('h prefix, 'r) Route.t
end

module Defaults = struct
  type 'a prefix = 'a

  let tags = []
  let security = Authentication.Security.public
  let policy = None
  let scope route = route
end

module Scope (S : SCOPE) = struct
  let resolve_policy = function Some policy -> Some policy | None -> S.policy

  let get ?(tags = S.tags) ?policy ?description ?deprecated ?summary
      ?(security = S.security) ~operation_id ~response route =
    get ~tags ?policy:(resolve_policy policy) ?description ?deprecated ?summary
      ~security ~operation_id ~response (S.scope route)

  let delete ?(tags = S.tags) ?policy ?description ?deprecated ?summary
      ?(security = S.security) ~operation_id ~response route =
    delete ~tags ?policy:(resolve_policy policy) ?description ?deprecated ?summary
      ~security ~operation_id ~response (S.scope route)

  let post_no_body ?(tags = S.tags) ?policy ?description ?deprecated ?idempotent
      ?summary ?(security = S.security) ~operation_id ~response route =
    post_no_body ~tags ?policy:(resolve_policy policy) ?description ?deprecated
      ?idempotent ?summary ~security ~operation_id ~response (S.scope route)

  let post ?(tags = S.tags) ?policy ?description ?deprecated ?max_body_bytes ?idempotent
      ?summary ?(security = S.security) ~operation_id ~body ~response route =
    post ~tags ?policy:(resolve_policy policy) ?description ?deprecated ?max_body_bytes
      ?idempotent ?summary ~security ~operation_id ~body ~response (S.scope route)

  let put ?(tags = S.tags) ?policy ?description ?deprecated ?max_body_bytes ?summary
      ?(security = S.security) ~operation_id ~body ~response route =
    put ~tags ?policy:(resolve_policy policy) ?description ?deprecated ?max_body_bytes
      ?summary ~security ~operation_id ~body ~response (S.scope route)

  let patch ?(tags = S.tags) ?policy ?description ?deprecated ?max_body_bytes
      ?idempotent ?summary ?(security = S.security) ~operation_id ~body ~response route
      =
    patch ~tags ?policy:(resolve_policy policy) ?description ?deprecated ?max_body_bytes
      ?idempotent ?summary ~security ~operation_id ~body ~response (S.scope route)
end

type any = Any : ('fn, 'r, 'bw, 'b, 'out, 'ow, 'ret, 'h, 'c) t -> any

let method_name : Api_contract.http_method -> string = function
  | `GET -> "GET"
  | `POST -> "POST"
  | `PUT -> "PUT"
  | `PATCH -> "PATCH"
  | `DELETE -> "DELETE"

(* Parameter segments with different names — such as [/items/:id] and [/items/:slug] —
   match the same URLs and shadow each other in the router, so uniqueness compares
   parameterized segments by position rather than by parameter name. *)
let normalize_path path =
  String.split_on_char '/' path
  |> List.map (fun segment ->
      if String.length segment > 0 && (segment.[0] = ':' || segment.[0] = '{') then ":*"
      else segment)
  |> String.concat "/"

(* Two operations on one method and path shadow each other in the router, and two
   sharing an operation id collide in the OpenAPI document. Both are silent at runtime,
   so they are rejected whenever a list is assembled into routes or contracts. *)
let check_unique (operations : Api_contract.operation list) =
  let describe (operation : Api_contract.operation) =
    Printf.sprintf "%s %s (%s)" (method_name operation.meth) operation.path
      operation.operation_id
  in
  let conflict kind operation previous =
    invalid_arg
      (Printf.sprintf "duplicate %s: %s conflicts with %s" kind (describe operation)
         (describe previous))
  in
  let rec loop routes operation_ids = function
    | [] -> ()
    | (operation : Api_contract.operation) :: rest ->
        let route = (operation.meth, normalize_path operation.path) in
        Option.iter (conflict "route" operation) (List.assoc_opt route routes);
        Option.iter
          (conflict "operation id" operation)
          (List.assoc_opt operation.operation_id operation_ids);
        loop
          ((route, operation) :: routes)
          ((operation.operation_id, operation) :: operation_ids)
          rest
  in
  loop [] [] operations

let contracts specs =
  let operations = List.map (fun (Any spec) -> spec.contract) specs in
  check_unique operations;
  operations

let reformat (Any spec) request = Route.reformat spec.route request
