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

type error =
  | Status of {
      status : int;
      code : string option;
      message : string option;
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

let method_name : Api_contract.http_method -> string = function
  | `GET -> "GET"
  | `POST -> "POST"
  | `PUT -> "PUT"
  | `PATCH -> "PATCH"
  | `DELETE -> "DELETE"

(* An operation that documents a token gets the client's, in the documented scheme; a
   public one never sees it. *)
let authorization client (security : Api_contract.security) =
  match security with
  | No_security -> []
  | Required_token scheme | Optional_token scheme -> (
      match client.token () with
      | Some token -> [ ("Authorization", scheme.header_scheme ^ " " ^ token) ]
      | None -> [])

(* The framework's default error body is [{"error", "code", ...}]; another policy's body
   is kept whole in [body]. *)
let status_error (response : Api_client.response) =
  let field name =
    match Yojson.Safe.from_string response.body with
    | `Assoc fields -> (
        match List.assoc_opt name fields with
        | Some (`String value) -> Some value
        | _ -> None)
    | _ -> None
    | exception Yojson.Json_error _ -> None
  in
  Status
    {
      status = response.status;
      code = field "code";
      message = field "error";
      body = response.body;
    }

let call client spec =
  let contract = Spec.contract spec in
  Route.format (Spec.route spec) (fun target wire ->
      let body = Api_codec.Request.encode (Spec.body spec) wire in
      let content_type =
        match body with
        | Some _ -> [ ("Content-Type", "application/json") ]
        | None -> []
      in
      let request : Api_client.request =
        {
          method_ = method_name contract.meth;
          url = client.base_url ^ Route.render target;
          headers =
            client.headers @ target.headers
            @ authorization client contract.security
            @ content_type;
          body = Option.map Yojson.Safe.to_string body;
        }
      in
      let+ response = client.transport request in
      match response with
      | Error diagnostic -> Error (Transport diagnostic)
      | Ok response when response.status >= 200 && response.status < 300 ->
          Response.Internal.decode (Spec.response spec) response.body
          |> Result.map_error (fun message -> Invalid_response message)
      | Ok response -> Error (status_error response))
