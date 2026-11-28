(* The client direction of an endpoint spec: Route.format renders the target, the
   body codec encodes the wire body, and the response codec decodes the answer. *)

open Lwt.Syntax

type t = {
  token : unit -> string option;
  headers : (string * string) list;
  transport : Api_client.transport;
  base_url : string;
}

let make ?(token = fun () -> None) ?(headers = []) ~transport ~base_url () =
  let base_url =
    if String.ends_with ~suffix:"/" base_url then
      String.sub base_url 0 (String.length base_url - 1)
    else base_url
  in
  { token; headers; transport; base_url }

let with_token token client = { client with token }
let with_headers headers client = { client with headers = client.headers @ headers }

type 'a response = { status : int; headers : (string * string) list; value : 'a }

type error =
  | Status of {
      status : int;
      code : string option;
      message : string option;
      details : (string * string) list;
      body : string;
    }
  | Transport of string
  | Invalid_response of string

let pp_error formatter = function
  | Status { status; code; message; _ } ->
      Format.fprintf formatter "HTTP %d%s%s" status
        (match code with Some code -> " " ^ code | None -> "")
        (match message with Some message -> ": " ^ message | None -> "")
  | Transport diagnostic -> Format.fprintf formatter "transport: %s" diagnostic
  | Invalid_response message -> Format.fprintf formatter "invalid response: %s" message

let to_app_error ~component ~operation = function
  | Status { status = 422; details = _ :: _ as details; _ } ->
      App_error.invalid_input
        (List.map
           (fun (field, message) -> ({ field; message } : App_error.validation_error))
           details)
  | Status { status = 401; _ } -> App_error.Unauthorized
  | Status { status = 403; message; _ } ->
      App_error.Forbidden (Option.value message ~default:"Forbidden")
  | Status { status = 404; message; _ } ->
      App_error.Not_found (Option.value message ~default:"Not found")
  | Status { status = 409; message; _ } ->
      App_error.Conflict (Option.value message ~default:"Conflict")
  | Status { status = 429; _ } -> App_error.Too_many_requests
  | Status { status; _ } as error ->
      let kind =
        if status = 502 || status = 503 || status = 504 then App_error.Unavailable
        else App_error.Unexpected
      in
      App_error.infrastructure_failure ~component ~operation ~kind
        ~diagnostic:(Format.asprintf "%a" pp_error error)
  | Transport diagnostic ->
      App_error.infrastructure_failure ~component ~operation ~kind:App_error.Unavailable
        ~diagnostic
  | Invalid_response diagnostic ->
      App_error.infrastructure_failure ~component ~operation ~kind:App_error.Unexpected
        ~diagnostic

let method_name : Api_contract.http_method -> string = function
  | `GET -> "GET"
  | `POST -> "POST"
  | `PUT -> "PUT"
  | `PATCH -> "PATCH"
  | `DELETE -> "DELETE"

(* An operation that documents a token gets the client's, in the documented scheme or
   cookie; a public one never sees it. *)
let authorization client (security : Api_contract.security) =
  match security with
  | No_security -> []
  | Required_token scheme | Optional_token scheme -> (
      match (client.token (), scheme.scheme_kind) with
      | None, _ -> []
      | Some token, Cookie_token cookie -> [ ("Cookie", cookie ^ "=" ^ token) ]
      | Some token, (Header_token | Http_bearer) ->
          [ ("Authorization", scheme.header_scheme ^ " " ^ token) ])

(* The framework's default error body is [{"error", "code", ...}]; another policy's body
   is kept whole in [body]. *)
let status_error (response : Api_client.response) =
  let fields =
    match Yojson.Safe.from_string response.body with
    | `Assoc fields -> fields
    | _ | (exception Yojson.Json_error _) -> []
  in
  let field name =
    match List.assoc_opt name fields with
    | Some (`String value) -> Some value
    | _ -> None
  in
  let details =
    match List.assoc_opt "details" fields with
    | Some (`List items) ->
        List.filter_map
          (function
            | `Assoc entry -> (
                match
                  (List.assoc_opt "field" entry, List.assoc_opt "message" entry)
                with
                | Some (`String name), Some (`String message) -> Some (name, message)
                | _ -> None)
            | _ -> None)
          items
    | _ -> []
  in
  Status
    {
      status = response.status;
      code = field "code";
      message = field "error";
      details;
      body = response.body;
    }

let send client spec target wire =
  let contract = Spec.contract spec in
  let content_type, body =
    match Api_codec.Request.encode (Spec.body spec) wire with
    | None -> ([], None)
    | Some (Api_codec.Request.Json json) ->
        ([ ("Content-Type", "application/json") ], Some (Yojson.Safe.to_string json))
    | Some (Api_codec.Request.Form form) ->
        let content_type, body = Form_data.encode form in
        ([ ("Content-Type", content_type) ], Some body)
  in
  let request : Api_client.request =
    {
      method_ = method_name contract.meth;
      url = client.base_url ^ Route.render target;
      headers =
        client.headers @ target.headers
        @ authorization client contract.security
        @ content_type;
      body;
    }
  in
  let+ response = client.transport request in
  match response with
  | Error diagnostic -> Error (Transport diagnostic)
  | Ok response when response.status >= 200 && response.status < 300 -> (
      match Response.Internal.decode (Spec.response spec) response.body with
      | Ok value -> Ok { status = response.status; headers = response.headers; value }
      | Error message -> Error (Invalid_response message))
  | Ok response -> Error (status_error response)

let call_response (type fn c bw b out ow h) client
    (spec : (fn, c, bw, b, out, ow, (ow response, error) result Lwt.t, h, c) Spec.t) :
    fn =
  match Spec.arity spec with
  | Spec.No_body ->
      Route.format (Spec.route spec) (fun target -> send client spec target ())
  | Spec.Body ->
      Route.format (Spec.route spec) (fun target wire -> send client spec target wire)

let call (type fn c bw b out ow h) client
    (spec : (fn, c, bw, b, out, ow, (ow, error) result Lwt.t, h, c) Spec.t) : fn =
  match Spec.arity spec with
  | Spec.No_body ->
      Route.format (Spec.route spec) (fun target ->
          let+ result = send client spec target () in
          Result.map (fun response -> response.value) result)
  | Spec.Body ->
      Route.format (Spec.route spec) (fun target wire ->
          let+ result = send client spec target wire in
          Result.map (fun response -> response.value) result)
