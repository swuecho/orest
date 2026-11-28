(* Transport-neutral requests and responses. The status table is Dream's, so a status
   crosses the Dream adapter without conversion and every existing [~status] argument
   keeps its meaning. *)

type status =
  [ `Continue
  | `Switching_Protocols
  | `OK
  | `Created
  | `Accepted
  | `Non_Authoritative_Information
  | `No_Content
  | `Reset_Content
  | `Partial_Content
  | `Multiple_Choices
  | `Moved_Permanently
  | `Found
  | `See_Other
  | `Not_Modified
  | `Temporary_Redirect
  | `Permanent_Redirect
  | `Bad_Request
  | `Unauthorized
  | `Payment_Required
  | `Forbidden
  | `Not_Found
  | `Method_Not_Allowed
  | `Not_Acceptable
  | `Proxy_Authentication_Required
  | `Request_Timeout
  | `Conflict
  | `Gone
  | `Length_Required
  | `Precondition_Failed
  | `Payload_Too_Large
  | `URI_Too_Long
  | `Unsupported_Media_Type
  | `Range_Not_Satisfiable
  | `Expectation_Failed
  | `Misdirected_Request
  | `Too_Early
  | `Upgrade_Required
  | `Precondition_Required
  | `Too_Many_Requests
  | `Request_Header_Fields_Too_Large
  | `Unavailable_For_Legal_Reasons
  | `Internal_Server_Error
  | `Not_Implemented
  | `Bad_Gateway
  | `Service_Unavailable
  | `Gateway_Timeout
  | `HTTP_Version_Not_Supported
  | `Status of int ]

let status_to_int : [< status ] -> int = function
  | `Continue -> 100
  | `Switching_Protocols -> 101
  | `OK -> 200
  | `Created -> 201
  | `Accepted -> 202
  | `Non_Authoritative_Information -> 203
  | `No_Content -> 204
  | `Reset_Content -> 205
  | `Partial_Content -> 206
  | `Multiple_Choices -> 300
  | `Moved_Permanently -> 301
  | `Found -> 302
  | `See_Other -> 303
  | `Not_Modified -> 304
  | `Temporary_Redirect -> 307
  | `Permanent_Redirect -> 308
  | `Bad_Request -> 400
  | `Unauthorized -> 401
  | `Payment_Required -> 402
  | `Forbidden -> 403
  | `Not_Found -> 404
  | `Method_Not_Allowed -> 405
  | `Not_Acceptable -> 406
  | `Proxy_Authentication_Required -> 407
  | `Request_Timeout -> 408
  | `Conflict -> 409
  | `Gone -> 410
  | `Length_Required -> 411
  | `Precondition_Failed -> 412
  | `Payload_Too_Large -> 413
  | `URI_Too_Long -> 414
  | `Unsupported_Media_Type -> 415
  | `Range_Not_Satisfiable -> 416
  | `Expectation_Failed -> 417
  | `Misdirected_Request -> 421
  | `Too_Early -> 425
  | `Upgrade_Required -> 426
  | `Precondition_Required -> 428
  | `Too_Many_Requests -> 429
  | `Request_Header_Fields_Too_Large -> 431
  | `Unavailable_For_Legal_Reasons -> 451
  | `Internal_Server_Error -> 500
  | `Not_Implemented -> 501
  | `Bad_Gateway -> 502
  | `Service_Unavailable -> 503
  | `Gateway_Timeout -> 504
  | `HTTP_Version_Not_Supported -> 505
  | `Status code -> code

let int_to_status : int -> status = function
  | 100 -> `Continue
  | 101 -> `Switching_Protocols
  | 200 -> `OK
  | 201 -> `Created
  | 202 -> `Accepted
  | 203 -> `Non_Authoritative_Information
  | 204 -> `No_Content
  | 205 -> `Reset_Content
  | 206 -> `Partial_Content
  | 300 -> `Multiple_Choices
  | 301 -> `Moved_Permanently
  | 302 -> `Found
  | 303 -> `See_Other
  | 304 -> `Not_Modified
  | 307 -> `Temporary_Redirect
  | 308 -> `Permanent_Redirect
  | 400 -> `Bad_Request
  | 401 -> `Unauthorized
  | 402 -> `Payment_Required
  | 403 -> `Forbidden
  | 404 -> `Not_Found
  | 405 -> `Method_Not_Allowed
  | 406 -> `Not_Acceptable
  | 407 -> `Proxy_Authentication_Required
  | 408 -> `Request_Timeout
  | 409 -> `Conflict
  | 410 -> `Gone
  | 411 -> `Length_Required
  | 412 -> `Precondition_Failed
  | 413 -> `Payload_Too_Large
  | 414 -> `URI_Too_Long
  | 415 -> `Unsupported_Media_Type
  | 416 -> `Range_Not_Satisfiable
  | 417 -> `Expectation_Failed
  | 421 -> `Misdirected_Request
  | 425 -> `Too_Early
  | 426 -> `Upgrade_Required
  | 428 -> `Precondition_Required
  | 429 -> `Too_Many_Requests
  | 431 -> `Request_Header_Fields_Too_Large
  | 451 -> `Unavailable_For_Legal_Reasons
  | 500 -> `Internal_Server_Error
  | 501 -> `Not_Implemented
  | 502 -> `Bad_Gateway
  | 503 -> `Service_Unavailable
  | 504 -> `Gateway_Timeout
  | 505 -> `HTTP_Version_Not_Supported
  | code -> `Status code

type body = { read : unit -> string option Lwt.t; close : unit -> unit Lwt.t }

let string_body text =
  let remaining = ref (if String.equal text "" then None else Some text) in
  {
    read =
      (fun () ->
        let chunk = !remaining in
        remaining := None;
        Lwt.return chunk);
    close =
      (fun () ->
        remaining := None;
        Lwt.return_unit);
  }

type meth =
  [ `GET | `POST | `PUT | `PATCH | `DELETE | `HEAD | `OPTIONS | `Other of string ]

type request = {
  meth : meth;
  target : string;
  client : string option;
  headers : (string * string) list;
  query : (string * string) list;
  path_params : (string * string) list;
  request_id : string option;
  body_limit : int option;
  idempotency : Idempotency.store option;
  body : body;
}

let request ?(meth = `GET) ?(target = "/") ?client ?(headers = []) ?(query = [])
    ?(path_params = []) ?request_id ?body_limit ?idempotency ?(body = string_body "") ()
    =
  {
    meth;
    target;
    client;
    headers;
    query;
    path_params;
    request_id;
    body_limit;
    idempotency;
    body;
  }

let meth request = request.meth
let target request = request.target

let path request =
  match String.index_opt request.target '?' with
  | Some index -> String.sub request.target 0 index
  | None -> request.target

let client request = request.client

(* Header names are case-insensitive (RFC 9110 §5.1). *)
let headers request name =
  let name = String.lowercase_ascii name in
  List.filter_map
    (fun (key, value) ->
      if String.equal (String.lowercase_ascii key) name then Some value else None)
    request.headers

let header request name = List.nth_opt (headers request name) 0
let query request name = List.assoc_opt name request.query

let queries request name =
  List.filter_map
    (fun (key, value) -> if String.equal key name then Some value else None)
    request.query

(* RFC 6265 §4.2.1: [cookie-pair *( ";" SP cookie-pair )]. Parsing is lenient about
   whitespace, as §5.4 user agents are not uniform, and never decodes a value: the
   specification defines no encoding, and a signed value is verified byte for byte.
   HTTP/2 may split the header, so every [Cookie] header contributes in order. *)
let cookies request =
  headers request "Cookie"
  |> List.concat_map (String.split_on_char ';')
  |> List.filter_map (fun pair ->
      match String.index_opt pair '=' with
      | None -> None
      | Some index -> (
          let name = String.trim (String.sub pair 0 index) in
          let value =
            String.trim (String.sub pair (index + 1) (String.length pair - index - 1))
          in
          match name with "" -> None | name -> Some (name, value)))

let cookie request name = List.assoc_opt name (cookies request)
let path_param request name = List.assoc_opt name request.path_params
let request_id request = request.request_id
let body_limit request = request.body_limit
let body (request : request) = request.body
let idempotency (request : request) = request.idempotency
let with_body (request : request) body = { request with body }

type stream = (string -> unit Lwt.t) -> unit Lwt.t

type response = {
  status : status;
  headers : (string * string) list;
  body : string;
  stream : stream option;
}

(* A header a builder owns replaces any of that name the caller passed, as Dream's
   [json] does for the content type. Every other header, repeated or not, is kept in
   order. *)
let replacing name value headers =
  let lowercase = String.lowercase_ascii name in
  List.filter
    (fun (key, _) -> not (String.equal (String.lowercase_ascii key) lowercase))
    headers
  @ [ (name, value) ]

let bytes ?(headers = []) ~status ~content_type body =
  {
    status :> status;
    headers = replacing "Content-Type" content_type headers;
    body;
    stream = None;
  }

let json ?headers ~status body =
  bytes ?headers ~status ~content_type:"application/json" body

let html ?headers ~status body =
  bytes ?headers ~status ~content_type:"text/html; charset=utf-8" body

let redirect ?(headers = []) ?(status = `Found) location =
  { status; headers = replacing "Location" location headers; body = ""; stream = None }

let empty ?(headers = []) status =
  { status :> status; headers; body = ""; stream = None }

type same_site = [ `Strict | `Lax | `None ]

let set_cookie ?path ?domain ?max_age ?(http_only = false) ?(secure = false) ?same_site
    name value =
  let parts =
    [ name ^ "=" ^ value ]
    @ (match path with Some p -> [ "Path=" ^ p ] | None -> [])
    @ (match domain with Some d -> [ "Domain=" ^ d ] | None -> [])
    @ (match max_age with
      | Some seconds -> [ "Max-Age=" ^ string_of_int seconds ]
      | None -> [])
    @ (if http_only then [ "HttpOnly" ] else [])
    @ (if secure then [ "Secure" ] else [])
    @
    match same_site with
    | None -> []
    | Some `Strict -> [ "SameSite=Strict" ]
    | Some `Lax -> [ "SameSite=Lax" ]
    | Some `None -> [ "SameSite=None" ]
  in
  ("Set-Cookie", String.concat "; " parts)

let stream ?(headers = []) ~status ~content_type write =
  {
    status :> status;
    headers = replacing "Content-Type" content_type headers;
    body = "";
    stream = Some write;
  }
