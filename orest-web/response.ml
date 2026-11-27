(* Successful and documented responses: status, description, emitted headers, and the
   codec. {!Internal} renders and documents a success for the endpoint compiler. *)

type t = Api_contract.response

type 'output header = {
  header_name : string;
  header_description : string option;
  header_schema : Yojson.Safe.t;
  header_value : 'output -> string;
}

type ('a, 'wire) json_response = {
  codec : ('a, 'wire) Api_codec.Response.t;
  response_status : Http.status;
  response_description : string;
  response_headers : 'a header list;
}

type http_response = { http_description : string; http_media_types : string list }

type ('a, 'wire) events_response = {
  event_codec : ('a, 'wire) Api_codec.Response.t;
  events_description : string;
  keep_alive : float option;
}

(* The success representations are one type so an endpoint builder has a single
   [~response] argument. [No_content] is the only bodyless success; [Http] hands the
   whole response to the handler. *)
type ('output, 'wire) success =
  | Json : ('output, 'wire) json_response -> ('output, 'wire) success
  | No_content : unit header list -> (unit, unit) success
  | Http : http_response -> (Http.response, string) success
  | Events : ('a, 'wire) events_response -> ('a Sse.t, 'wire Sse.event list) success
  | Map : ('a -> 'b) * ('b, 'wire) success -> ('a, 'wire) success

let contramap f response = Map (f, response)

(* A fixed header is just a header whose value ignores the output. One constructor means
   a reader never has to choose between [response_header] and [derived_response_header]. *)
let header ?description ?(schema = `Assoc [ ("type", `String "string") ]) ~name ~value
    () =
  {
    header_name = name;
    header_description = description;
    header_schema = schema;
    header_value = value;
  }

let documented ?headers ?schema ?(media_types = Api_contract.json_media_types) ~status
    ~description () =
  ({
     status;
     description;
     schema;
     media_types;
     headers = Option.value ~default:[] headers;
   }
    : t)

(* The component a codec registers, if any, is a good default description for a success
   response: a DTO documented as [Team] renders as ["Team"]. *)
let component_name schema =
  match schema with
  | `Assoc fields -> (
      match List.assoc_opt "x-component-name" fields with
      | Some (`String name) -> Some name
      | _ -> None)
  | _ -> None

let json ?(status = `OK) ?(headers = []) ?description codec =
  (* [status] is a plain Http.status for simplicity; the two statuses that forbid a body
     fail fast rather than emit an invalid response. *)
  (match Http.status_to_int status with
  | 204 | 205 ->
      invalid_arg "Response.json: 204 and 205 must be built with Response.no_content"
  | _ -> ());
  let response_description =
    match description with
    | Some description -> description
    | None -> (
        match component_name (Api_codec.Response.schema codec) with
        | Some name -> name
        | None -> "Successful response")
  in
  Json
    {
      codec;
      response_status = status;
      response_description;
      response_headers = headers;
    }

let no_content ?(headers = []) () = No_content headers

let http ?(description = "Response rendered by the handler") ~media_types () =
  if media_types = [] then invalid_arg "Response.http: media_types must not be empty";
  Http { http_description = description; http_media_types = media_types }

let events ?(keep_alive = Some 15.) ?description codec =
  let events_description =
    match description with
    | Some description -> description
    | None -> (
        match component_name (Api_codec.Response.schema codec) with
        | Some name -> "A stream of " ^ name ^ " events"
        | None -> "A stream of events")
  in
  Events { event_codec = codec; events_description; keep_alive }

let string_schema = `Assoc [ ("type", `String "string") ]

(* The contract keeps the header's name, description, and schema; the value is only
   meaningful at runtime, so the documented copy carries an empty one. *)
let document_header (header : 'output header) : Api_contract.response_header =
  {
    Api_contract.header_name = header.header_name;
    header_value = "";
    header_description = header.header_description;
    header_schema = header.header_schema;
  }

let emit_headers headers output =
  List.map
    (fun (header : 'output header) -> (header.header_name, header.header_value output))
    headers

let rec render : type output wire. (output, wire) success -> output -> Http.response =
 fun success output ->
  match success with
  | Map (f, inner) -> render inner (f output)
  | Json json ->
      Http.json ~status:json.response_status
        ~headers:(emit_headers json.response_headers output)
        (Yojson.Safe.to_string (Api_codec.Response.encode json.codec output))
  | No_content headers -> Http.empty ~headers:(emit_headers headers output) `No_Content
  | Http _ -> output
  | Events events ->
      let encode value =
        Yojson.Safe.to_string (Api_codec.Response.encode events.event_codec value)
      in
      (* Proxies buffer a response unless told otherwise; an event must arrive when it
         is sent. Writes are serialized so keep-alive comments never interleave with
         event frames, and each sent event resets the silence timer. *)
      Http.stream ~status:`OK ~content_type:"text/event-stream"
        ~headers:[ ("Cache-Control", "no-cache"); ("X-Accel-Buffering", "no") ]
        (fun write ->
          let lock = Lwt_mutex.create () in
          let locked_write chunk = Lwt_mutex.with_lock lock (fun () -> write chunk) in
          let last_sent = ref (Unix.gettimeofday ()) in
          let send event =
            let open Lwt.Syntax in
            let+ () = locked_write (Sse.format encode event) in
            last_sent := Unix.gettimeofday ()
          in
          let produce = Sse.Internal.run output send in
          match events.keep_alive with
          | None -> produce
          | Some period ->
              let open Lwt.Syntax in
              let rec beat () =
                let idle = Unix.gettimeofday () -. !last_sent in
                let wait = period -. idle in
                if wait > 0. then
                  let* () = Lwt_unix.sleep wait in
                  beat ()
                else
                  let* () = locked_write Sse.keep_alive in
                  last_sent := Unix.gettimeofday ();
                  beat ()
              in
              (* The beat never ends on its own: the stream ends with the producer. *)
              Lwt.pick [ produce; beat () ])

let rec document : type output wire. (output, wire) success -> t = function
  | Map (_, inner) -> document inner
  | Json json ->
      documented
        ~headers:(List.map document_header json.response_headers)
        ~status:(string_of_int (Http.status_to_int json.response_status))
        ~description:json.response_description
        ~schema:(Api_codec.Response.schema json.codec)
        ()
  | No_content headers ->
      documented
        ~headers:(List.map document_header headers)
        ~status:"204" ~description:"No content" ()
  | Http http ->
      documented ~schema:string_schema ~media_types:http.http_media_types
        ~status:"default" ~description:http.http_description ()
  | Events events ->
      documented
        ~schema:(Api_codec.Response.schema events.event_codec)
        ~media_types:[ "text/event-stream" ] ~status:"200"
        ~description:events.events_description ()

(* A client's half of [render]: the wire value a success body carries. A [204] has no
   body to read. *)
let rec decode : type output wire.
    (output, wire) success -> string -> (wire, string) result =
 fun success body ->
  match success with
  | Map (_, inner) -> decode inner body
  | No_content _ -> Ok ()
  | Http _ -> Ok body
  | Events events ->
      Sse.parse body
      |> List.fold_left
           (fun acc (event : string Sse.event) ->
             Result.bind acc (fun decoded ->
                 match Yojson.Safe.from_string event.data with
                 | exception Yojson.Json_error message -> Error message
                 | json ->
                     Api_codec.Response.decode events.event_codec json
                     |> Result.map (fun data -> { event with Sse.data } :: decoded)))
           (Ok [])
      |> Result.map List.rev
  | Json json -> (
      match Yojson.Safe.from_string body with
      | value -> Api_codec.Response.decode json.codec value
      | exception Yojson.Json_error message -> Error message)

module Internal = struct
  let render = render
  let document = document
  let decode = decode
end
