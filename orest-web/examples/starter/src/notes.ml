open Orest_web

(* The wire types. Each deriver adds one thing: [to_yojson]/[of_yojson] the JSON
   conversion, [openapi_schema] the schema, and [response_codec]/[request_codec] the
   typed codec an endpoint takes (here [note_response] and [new_note_codec]). *)
type note = { id : int; text : string }
[@@deriving to_yojson, openapi_schema, response_codec]

type new_note = { text : string }
[@@deriving of_yojson { strict = true }, openapi_schema, request_codec]

type store = { notes : (int, note) Hashtbl.t; mutable next_id : int }

let create_store () = { notes = Hashtbl.create 16; next_id = 1 }

(* A request body is decoded, then validated into the value the handler receives: here
   the text, trimmed and required to be non-empty. A failure answers 422 with the field
   named. *)
let new_note_body =
  new_note_codec ~validate:(fun (body : new_note) ->
      Validation.string ~trim:true ~field:"text"
        [ (Validation.nonempty, "must not be empty") ]
        body.text)

(* A path parameter is typed once and reused. Its codec parses the segment, so a
   handler receives an [int], and a malformed id answers 422 before the handler runs. *)
let note_id = Route.param ~name:"id" ~description:"Note identifier" Scalar_codec.int

let find store id =
  match Hashtbl.find_opt store.notes id with
  | Some note -> App_effect.return note
  | None -> App_effect.fail (App_error.Not_found "note")

let endpoints ~token store =
  (* A real service verifies the token and loads the user here. The writer's identity
     is projected once with [Authentication.map], so handlers receive a plain string. *)
  let writer =
    Authentication.bearer (fun candidate ->
        if String.equal candidate token then App_effect.return "writer"
        else App_effect.fail App_error.Invalid_credentials)
  in
  let writer = Authentication.map Authentication.principal writer.required in
  let notes = Group.make ~tags:[ "Notes" ] () in
  (* A handler receives the route's path parameters, then the authentication context,
     then the validated body (for [post]/[put]/[patch]), then the lazily decoded query
     and header parameters, which these endpoints ignore. *)
  let list () _ =
    Hashtbl.to_seq_values store.notes
    |> List.of_seq
    |> List.sort (fun (a : note) b -> Int.compare a.id b.id)
    |> App_effect.return
  in
  let get id () _ = find store id in
  let create _writer text _ =
    let note = { id = store.next_id; text } in
    store.next_id <- store.next_id + 1;
    Hashtbl.replace store.notes note.id note;
    App_effect.return note
  in
  let delete id _writer _ =
    let open App_effect.Syntax in
    let* _ = find store id in
    Hashtbl.remove store.notes id;
    App_effect.return ()
  in
  [
    Endpoint.get ~group:notes
      Route.(root / "notes")
      list ~auth:Authentication.public ~operation_id:"listNotes"
      ~response:(Response.json (Api_codec.Response.list note_response));
    Endpoint.get ~group:notes
      Route.(root / "notes" /: note_id)
      get ~auth:Authentication.public ~operation_id:"getNote"
      ~response:(Response.json note_response);
    Endpoint.post ~group:notes
      Route.(root / "notes")
      create ~auth:writer ~operation_id:"createNote" ~body:new_note_body
      ~response:(Response.json ~status:`Created note_response);
    Endpoint.delete ~group:notes
      Route.(root / "notes" /: note_id)
      delete ~auth:writer ~operation_id:"deleteNote" ~response:(Response.no_content ());
  ]
