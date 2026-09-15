(* Fixture endpoints for the client generator test. They exercise every parameter
   location, a JSON body, JSON and no-content responses, public and authenticated
   operations, and a required header. The same [contracts] drive both the generated
   client and the server handler it is tested against, so the two cannot drift. *)

open Orest_web

type principal = { subject : string }

(* A typed request body, so the generated client can take an encoder and a domain value
   rather than raw JSON. *)
type note = { text : string } [@@deriving to_yojson, of_yojson, openapi_schema]

let token_auth =
  Authentication.scheme ~scheme:"Token" (fun token ->
      if String.equal token "secret" then App_effect.return { subject = token }
      else App_effect.fail App_error.Unauthorized)

let json_schema = `Assoc [ ("type", `String "object") ]

let json_response ?(status = `OK) ~description () =
  Endpoint.json_response ~status ~description
    (Api_codec.Response.make ~schema:json_schema ~encode:(fun json -> json))

let json_body =
  Api_codec.Request.identity ~schema:json_schema ~decode:(fun json -> Ok json)

let note_body =
  Api_codec.Request.identity ~schema:note_openapi_schema ~decode:note_of_yojson

let id = Route.param ~name:"id" Request_decoder.Codec.id

let search_request =
  let open Request_decoder.Syntax in
  let+ tags = Request_decoder.repeated_query ~name:"tag" Request_decoder.Codec.string
  and+ limit = Request_decoder.required_query ~name:"limit" Request_decoder.Codec.int32
  and+ offset =
    Request_decoder.optional_query ~name:"offset" Request_decoder.Codec.int32
  in
  (tags, limit, offset)

let get_entry =
  Endpoint.Json.get
    Route.(root / "entries" /: id)
    (fun id _context ->
      App_effect.return (`Assoc [ ("id", `String (Int64.to_string id)) ]))
    ~auth:Authentication.public ~summary:"Get entry" ~operation_id:"getEntry"
    ~response:(json_response ~description:"Entry" ())

let create_entry =
  Endpoint.Json.post
    Route.(root / "entries")
    (fun context -> App_effect.return (Handler_context.body context))
    ~auth:Authentication.public ~summary:"Create entry" ~operation_id:"createEntry"
    ~body:json_body
    ~response:(json_response ~status:`Created ~description:"Created" ())

let delete_entry =
  Endpoint.No_content.delete
    Route.(root / "entries" /: id)
    (fun _id _context -> App_effect.return ())
    ~auth:Authentication.public ~summary:"Delete entry" ~operation_id:"deleteEntry"

let create_note =
  Endpoint.Json.post
    Route.(root / "notes")
    (fun context -> App_effect.return (note_to_yojson (Handler_context.body context)))
    ~auth:Authentication.public ~summary:"Create note" ~operation_id:"createNote"
    ~body:note_body
    ~response:(json_response ~status:`Created ~description:"Created" ())

let patch_note =
  Endpoint.Json.patch_optional
    Route.(root / "notes" /: id)
    (fun id context ->
      App_effect.return
        (`Assoc
           [
             ("id", `String (Int64.to_string id));
             ( "text",
               match Handler_context.body context with
               | Some note -> `String note.text
               | None -> `Null );
           ]))
    ~auth:Authentication.public ~summary:"Patch note" ~operation_id:"patchNote"
    ~body:note_body
    ~response:(json_response ~description:"Patched" ())

let get_secret =
  Endpoint.Json.get
    Route.(root / "secret")
    (fun context ->
      let authenticated = Handler_context.auth context in
      let principal = Authentication.principal authenticated in
      App_effect.return (`Assoc [ ("subject", `String principal.subject) ]))
    ~auth:token_auth.required ~summary:"Secret" ~operation_id:"getSecret"
    ~response:(json_response ~description:"Secret" ())

let search =
  Endpoint.Json.get
    Route.(root / "search")
    (fun context ->
      let tags, limit, offset = Handler_context.params context in
      App_effect.return
        (`Assoc
           [
             ("tags", `List (List.map (fun tag -> `String tag) tags));
             ("limit", `Int (Int32.to_int limit));
             ( "offset",
               match offset with
               | Some value -> `Int (Int32.to_int value)
               | None -> `Null );
           ]))
    ~auth:Authentication.public ~summary:"Search" ~operation_id:"search"
    ~request:search_request
    ~response:(json_response ~description:"Search" ())

let get_traced =
  let request =
    Request_decoder.required_header ~name:"X-Trace-Id" Request_decoder.Codec.string
  in
  Endpoint.Json.get
    Route.(root / "traced")
    (fun context ->
      let trace = Handler_context.params context in
      App_effect.return (`Assoc [ ("trace", `String trace) ]))
    ~auth:Authentication.public ~summary:"Traced" ~operation_id:"getTraced" ~request
    ~response:(json_response ~description:"Traced" ())

let endpoints =
  [
    get_entry;
    create_entry;
    create_note;
    patch_note;
    delete_entry;
    get_secret;
    search;
    get_traced;
  ]

let contracts = Endpoint.contracts endpoints

let settings : Server.settings =
  {
    interface = "127.0.0.1";
    port = 0;
    cors_allow_origin = "*";
    cors = Server.default_cors;
    max_json_body_bytes = 4096;
    security_headers = Security_headers.default;
    request_timeout_seconds = None;
    shutdown_timeout_seconds = 1.;
  }

let handler () =
  Server.handler ~logger:false ~title:"Client fixture" settings
    ~shutdown:(Server_shutdown.create ()) endpoints
