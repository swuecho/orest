type 'a param = {
  name : string;
  description : string option;
  codec : 'a Scalar_codec.t;
}

type ('handler, 'result) t =
  | End : ('result, 'result) t
  | Static : string * ('handler, 'result) t -> ('handler, 'result) t
  | Param : 'a param * ('handler, 'result) t -> ('a -> 'handler, 'result) t
  | Inputs : 'a Request_decoder.t * ('handler, 'result) t -> ('a -> 'handler, 'result) t

let param ?description ~name codec = { name; description; codec }
let root = End

let rec concat : type h m r. (h, m) t -> (m, r) t -> (h, r) t =
 fun left right ->
  match left with
  | End -> right
  | Static (segment, rest) -> Static (segment, concat rest right)
  | Param (param, rest) -> Param (param, concat rest right)
  | Inputs (decoder, rest) -> Inputs (decoder, concat rest right)

let static segment =
  if String.equal segment "" || String.contains segment '/' || segment.[0] = ':' then
    invalid_arg
      (Printf.sprintf "route segment %S must be one literal path segment" segment);
  Static (segment, End)

let prefix segments route =
  List.fold_right (fun segment rest -> concat (static segment) rest) segments route

let ( / ) route segment = concat route (static segment)

let rec parameter_names : type h r. (h, r) t -> string list = function
  | End -> []
  | Static (_, rest) -> parameter_names rest
  | Param (param, rest) -> param.name :: parameter_names rest
  | Inputs (_, rest) -> parameter_names rest

(* [scope outer inner] prepends [outer] to [inner], so a shared prefix such as
   [/: project_id] is named once and reused by every route under it. The prefix's path
   parameters become the handler's leading arguments; a parameter declared on both
   sides would resolve to the same Dream.param value, so the combination is rejected. *)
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

(* Two parameters with one name would resolve to the same Dream.param value, so the
   second silently receives the first's segment. *)
let ( /: ) route param =
  if List.mem param.name (parameter_names route) then
    invalid_arg (Printf.sprintf "route parameter %S is declared twice" param.name);
  concat route (Param (param, End))

(* Query and header inputs occupy no path segment; the decoder's value becomes the
   handler's next argument, like a path parameter's. *)
let ( /? ) route decoder = concat route (Inputs (decoder, End))

let rec segments : type h r. (h, r) t -> string list = function
  | End -> []
  | Static (segment, rest) -> segment :: segments rest
  | Param (param, rest) -> (":" ^ param.name) :: segments rest
  | Inputs (_, rest) -> segments rest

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
  | Inputs (decoder, rest) -> Request_decoder.parameters decoder @ parameters rest

let decode param request =
  Scalar_codec.parse param.codec (Dream.param request param.name)
  |> Result.map_error (fun message -> [ { Validation.field = param.name; message } ])

let rec errors : type h r. (h, r) t -> Dream.request -> Validation.error list =
 fun route request ->
  match route with
  | End -> []
  | Static (_, rest) -> errors rest request
  | Param (param, rest) ->
      (match decode param request with Ok _ -> [] | Error invalid -> invalid)
      @ errors rest request
  | Inputs (decoder, rest) ->
      (match Request_decoder.decode decoder request with
        | Error (App_error.Invalid_input invalid) -> invalid
        | Ok _ | Error _ -> [])
      @ errors rest request

let rec apply : type h r. (h, r) t -> Dream.request -> h -> (r, App_error.t) result =
 fun route request handler ->
  match route with
  | End -> Ok handler
  | Static (_, rest) -> apply rest request handler
  | Param (param, rest) -> (
      match decode param request with
      | Ok value -> apply rest request (handler value)
      | Error invalid -> Error (App_error.Invalid_input (invalid @ errors rest request))
      )
  | Inputs (decoder, rest) -> (
      match Request_decoder.decode decoder request with
      | Ok value -> apply rest request (handler value)
      | Error (App_error.Invalid_input invalid) ->
          Error (App_error.Invalid_input (invalid @ errors rest request))
      | Error error -> Error error)
