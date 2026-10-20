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
  Response.json ~status ~description
    (Api_codec.Response.make ~schema:json_schema
       ~encode:(fun json -> json)
       ~decode:Result.ok)

let json_body =
  Api_codec.Request.make ~validate:Validation.valid ~schema:json_schema
    ~decode:(fun json -> Ok json)
    ~encode:Fun.id

let note_body =
  Api_codec.Request.make ~validate:Validation.valid ~schema:note_openapi_schema
    ~decode:note_of_yojson ~encode:note_to_yojson

let id = Route.param ~name:"id" Scalar_codec.id

let search_request =
  let open Request_decoder.Syntax in
  let+ tags =
    Request_decoder.repeated_query ~name:"tag" Scalar_codec.string
    |> Request_decoder.field (fun (tags, _, _) -> tags)
  and+ limit =
    Request_decoder.required_query ~name:"limit" Scalar_codec.int32
    |> Request_decoder.field (fun (_, limit, _) -> limit)
  and+ offset =
    Request_decoder.optional_query ~name:"offset" Scalar_codec.int32
    |> Request_decoder.field (fun (_, _, offset) -> offset)
  in
  (tags, limit, offset)

let get_entry =
  Endpoint.implement ~auth:Authentication.public
    (Spec.get ~summary:"Get entry" ~operation_id:"getEntry"
       ~response:(json_response ~description:"Entry" ())
       ~security:Authentication.Security.public
       Route.(root / "entries" /: id))
    (fun id _ () -> App_effect.return (`Assoc [ ("id", `String (Int64.to_string id)) ]))

let create_entry =
  Endpoint.implement ~auth:Authentication.public
    (Spec.post ~summary:"Create entry" ~operation_id:"createEntry" ~body:json_body
       ~response:(json_response ~status:`Created ~description:"Created" ())
       ~security:Authentication.Security.public
       Route.(root / "entries"))
    (fun _ body -> App_effect.return body)

let delete_entry =
  Endpoint.implement ~auth:Authentication.public
    (Spec.delete ~summary:"Delete entry" ~operation_id:"deleteEntry"
       ~response:(Response.no_content ()) ~security:Authentication.Security.public
       Route.(root / "entries" /: id))
    (fun _id _ () -> App_effect.return ())

let create_note =
  Endpoint.implement ~auth:Authentication.public
    (Spec.post ~summary:"Create note" ~operation_id:"createNote" ~body:note_body
       ~response:(json_response ~status:`Created ~description:"Created" ())
       ~security:Authentication.Security.public
       Route.(root / "notes"))
    (fun _ note -> App_effect.return (note_to_yojson note))

let patch_note =
  Endpoint.implement ~auth:Authentication.public
    (Spec.patch ~summary:"Patch note" ~operation_id:"patchNote"
       ~body:(Api_codec.Request.optional note_body)
       ~response:(json_response ~description:"Patched" ())
       ~security:Authentication.Security.public
       Route.(root / "notes" /: id))
    (fun id _ note ->
      App_effect.return
        (`Assoc
           [
             ("id", `String (Int64.to_string id));
             ("text", match note with Some note -> `String note.text | None -> `Null);
           ]))

let get_secret =
  Endpoint.implement ~auth:token_auth.required
    (Spec.get ~summary:"Secret" ~operation_id:"getSecret"
       ~response:(json_response ~description:"Secret" ())
       ~security:(Authentication.security token_auth.required)
       Route.(root / "secret"))
    (fun authenticated () ->
      let principal = Authentication.principal authenticated in
      App_effect.return (`Assoc [ ("subject", `String principal.subject) ]))

let search =
  Endpoint.implement ~auth:Authentication.public
    (Spec.get ~summary:"Search" ~operation_id:"search"
       ~response:(json_response ~description:"Search" ())
       ~security:Authentication.Security.public
       Route.(root / "search" /? search_request))
    (fun (tags, limit, offset) _ () ->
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

let get_traced =
  let request =
    Request_decoder.required_header ~name:"X-Trace-Id" Scalar_codec.string
  in
  Endpoint.implement ~auth:Authentication.public
    (Spec.get ~summary:"Traced" ~operation_id:"getTraced"
       ~response:(json_response ~description:"Traced" ())
       ~security:Authentication.Security.public
       Route.(root / "traced" /? request))
    (fun trace _ () -> App_effect.return (`Assoc [ ("trace", `String trace) ]))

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

let settings : Server_settings.t =
  {
    interface = "127.0.0.1";
    port = 0;
    cors_allow_origin = "*";
    cors = Cors.default;
    max_json_body_bytes = 4096;
    security_headers = Security_headers.default;
    request_timeout_seconds = None;
    shutdown_timeout_seconds = 1.;
  }

let handler () =
  Server.handler ~logger:false ~title:"Client fixture" settings
    ~shutdown:(Server_shutdown.create ()) endpoints
