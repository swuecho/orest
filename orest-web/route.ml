type 'a param = {
  name : string;
  description : string option;
  codec : 'a Scalar_codec.t;
}

type ('handler, 'result) t =
  | End : ('result, 'result) t
  | Static : string * ('handler, 'result) t -> ('handler, 'result) t
  | Param : 'a param * ('handler, 'result) t -> ('a -> 'handler, 'result) t
  | Query :
      ('a, 'a) Request_decoder.t * ('handler, 'result) t
      -> ('a -> 'handler, 'result) t

let param ?description ~name codec = { name; description; codec }
let root = End

let rec concat : type h m r. (h, m) t -> (m, r) t -> (h, r) t =
 fun left right ->
  match left with
  | End -> right
  | Static (segment, rest) -> Static (segment, concat rest right)
  | Param (param, rest) -> Param (param, concat rest right)
  | Query (decoder, rest) -> Query (decoder, concat rest right)

let static segment =
  if String.equal segment "" || String.contains segment '/' || segment.[0] = ':' then
    invalid_arg
      (Printf.sprintf "route segment %S must be one literal path segment" segment);
  Static (segment, End)

let ( / ) route segment = concat route (static segment)

let rec parameter_names : type h r. (h, r) t -> string list = function
  | End -> []
  | Static (_, rest) -> parameter_names rest
  | Param (param, rest) -> param.name :: parameter_names rest
  | Query (_, rest) -> parameter_names rest

(* [scope outer inner] prepends [outer] to [inner], so a shared prefix such as
   [/: project_id] is named once and reused by every route under it. The prefix's path
   parameters become the handler's leading arguments; a parameter declared on both
   sides would resolve to the same path parameter value, so the combination is rejected. *)
let scope : type a b c. (a, b) t -> (b, c) t -> (a, c) t =
 fun outer inner ->
  let names = parameter_names outer in
  let rec check = function
    | [] -> ()
    | name :: rest ->
        if List.mem name names then
          invalid_arg (Printf.sprintf "route parameter %S is declared twice" name);
        check rest
  in
  check (parameter_names inner);
  concat outer inner

(* Two parameters with one name would resolve to the same path parameter value, so the
   second silently receives the first's segment. *)
let ( /: ) route param =
  if List.mem param.name (parameter_names route) then
    invalid_arg (Printf.sprintf "route parameter %S is declared twice" param.name);
  concat route (Param (param, End))

(* Query and header inputs add one handler argument, like a path parameter. Their names
   live in another namespace, so they are checked per operation by the endpoint. *)
let ( /? ) route decoder = concat route (Query (decoder, End))

let rec segments : type h r. (h, r) t -> string list = function
  | End -> []
  | Static (segment, rest) -> segment :: segments rest
  | Param (param, rest) -> (":" ^ param.name) :: segments rest
  | Query (_, rest) -> segments rest

let pattern route = "/" ^ String.concat "/" (segments route)

let rec parameters : type h r. (h, r) t -> Api_contract.parameter list = function
  | End -> []
  | Static (_, rest) -> parameters rest
  | Param (param, rest) ->
      {
        Api_contract.name = param.name;
        location = `Path;
        required = true;
        description = param.description;
        schema = Scalar_codec.schema param.codec;
      }
      :: parameters rest
  | Query (decoder, rest) -> Request_decoder.parameters decoder @ parameters rest

let decode param request =
  (match Http.path_param request param.name with
    | Some value -> Scalar_codec.parse param.codec value
    | None -> Error "is required")
  |> Result.map_error (fun message -> [ { Validation.field = param.name; message } ])

let rec errors : type h r. (h, r) t -> Http.request -> Validation.error list =
 fun route request ->
  match route with
  | End -> []
  | Static (_, rest) -> errors rest request
  | Param (param, rest) ->
      (match decode param request with Ok _ -> [] | Error invalid -> invalid)
      @ errors rest request
  | Query (decoder, rest) ->
      (match Request_decoder.decode decoder request with
        | Error (App_error.Invalid_input invalid) -> invalid
        | Ok _ | Error _ -> [])
      @ errors rest request

let rec apply : type h r. (h, r) t -> Http.request -> h -> (r, App_error.t) result =
 fun route request handler ->
  match route with
  | End -> Ok handler
  | Static (_, rest) -> apply rest request handler
  | Param (param, rest) -> (
      match decode param request with
      | Ok value -> apply rest request (handler value)
      | Error invalid -> Error (App_error.Invalid_input (invalid @ errors rest request))
      )
  | Query (decoder, rest) -> (
      match Request_decoder.decode decoder request with
      | Ok value -> apply rest request (handler value)
      | Error (App_error.Invalid_input invalid) ->
          Error (App_error.Invalid_input (invalid @ errors rest request))
      | Error error -> Error error)

(* RFC 3986 unreserved characters pass through; every other byte of a segment is
   percent-encoded, so a printed value cannot add a segment or end the path. *)
let percent_encode value =
  let buffer = Buffer.create (String.length value) in
  String.iter
    (fun character ->
      match character with
      | 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '-' | '.' | '_' | '~' ->
          Buffer.add_char buffer character
      | character ->
          Buffer.add_string buffer (Printf.sprintf "%%%02X" (Char.code character)))
    value;
  Buffer.contents buffer

type target = {
  path : string;
  query : (string * string) list;
  headers : (string * string) list;
}

let target_of path inputs =
  let at location =
    List.filter_map
      (fun (where, name, value) ->
        if where = location then Some (name, value) else None)
      inputs
  in
  {
    path = "/" ^ String.concat "/" (List.rev path);
    query = at `Query;
    headers = at `Header;
  }

(* The client direction of [apply]: a curried function with the handler's leading
   argument types that collects every argument, renders the target, and hands it to
   [finish]. *)
let format : type h r. (h, r) t -> (target -> r) -> h =
 fun route finish ->
  let rec go : type h.
      (h, r) t -> string list -> (Request_decoder.location * string * string) list -> h
      =
   fun route path inputs ->
    match route with
    | End -> finish (target_of path inputs)
    | Static (segment, rest) -> go rest (segment :: path) inputs
    | Param (param, rest) ->
        fun value ->
          go rest (percent_encode (Scalar_codec.print param.codec value) :: path) inputs
    | Query (decoder, rest) ->
        fun value -> go rest path (inputs @ Request_decoder.encode decoder value)
  in
  go route [] []

let render target =
  match target.query with
  | [] -> target.path
  | query ->
      target.path ^ "?"
      ^ String.concat "&"
          (List.map
             (fun (name, value) -> percent_encode name ^ "=" ^ percent_encode value)
             query)

(* [apply] followed by [format], fused so that it needs no handler: each input is parsed
   and printed back by its own codec. *)
let reformat : type h r. (h, r) t -> Http.request -> (target, App_error.t) result =
 fun route request ->
  let rec go : type h.
      (h, r) t ->
      string list ->
      (Request_decoder.location * string * string) list ->
      (target, App_error.t) result =
   fun route path inputs ->
    match route with
    | End -> Ok (target_of path inputs)
    | Static (segment, rest) -> go rest (segment :: path) inputs
    | Param (param, rest) -> (
        match decode param request with
        | Ok value ->
            go rest
              (percent_encode (Scalar_codec.print param.codec value) :: path)
              inputs
        | Error invalid ->
            Error (App_error.Invalid_input (invalid @ errors rest request)))
    | Query (decoder, rest) -> (
        match Request_decoder.decode decoder request with
        | Ok value -> go rest path (inputs @ Request_decoder.encode decoder value)
        | Error (App_error.Invalid_input invalid) ->
            Error (App_error.Invalid_input (invalid @ errors rest request))
        | Error error -> Error error)
  in
  go route [] []
