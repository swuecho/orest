open Orest_web
module Database = Orest_qb.Database

(* The table, as qb sees it: a record type and one column per field, matching
   db/migrations/001_notes.sql. [qb-migrate up] compares the database with the
   migrations; keep this module in step with them by hand, or generate it with
   [qb-pg-parse gen]. *)
module Table = struct
  type t = { id : int; title : string; body : string; created_at : Ptime.t }

  let id = Qb.column "id" Qb.int (fun n -> n.id) ~primary_key:true ~auto_increment:true
  let title = Qb.column "title" Qb.text (fun n -> n.title)
  let body = Qb.column "body" Qb.text (fun n -> n.body)
  let created_at = Qb.column "created_at" Qb.ptime (fun n -> n.created_at)

  let table =
    Qb.(
      table "notes"
        (let+ id = col id
         and+ title = col title
         and+ body = col body
         and+ created_at = col created_at in
         { id; title; body; created_at }))
end

(* The wire types. Each deriver adds one thing: [to_yojson]/[of_yojson] the JSON
   conversion, [openapi_schema] the schema, and [response_codec]/[request_codec] the
   typed codec an endpoint takes. *)
type note = { id : int; title : string; body : string }
[@@deriving yojson, openapi_schema, response_codec]

type note_input = { title : string; body : string option [@default None] }
[@@deriving to_yojson, of_yojson { strict = true }, openapi_schema, request_codec]

let note_of_row (row : Table.t) = { id = row.id; title = row.title; body = row.body }
let note_codec = Api_codec.Response.contramap note_of_row note_response

(* A write is a changeset: the typed changes, the rules they must follow, and the
   constraints the database may refuse them with. An error of either kind is answered
   [422] with the field it is about. *)
let validated cs =
  Qb.Changeset.(
    cs
    |> validate_required [ field Table.title ]
    |> validate Table.title [ length ~min:1 ~max:80 () ]
    |> validate Table.body [ length ~max:10_000 () ]
    |> unique_constraint Table.title)

let changes (input : note_input) cs =
  let cs = Qb.Changeset.put Table.title (String.trim input.title) cs in
  match input.body with Some body -> Qb.Changeset.put Table.body body cs | None -> cs

(* A path parameter is typed once and reused: a malformed id answers 422 before the
   handler runs. *)
let note_id = Route.param ~name:"id" ~description:"Note identifier" Scalar_codec.int

let find database id =
  let open App_effect.Syntax in
  let* row =
    Database.run ~operation:"find_note" database (fun db ->
        Qb.(from Table.table |> where Ops.(Table.id = id) |> Qb_lwt.first db))
  in
  match row with
  | Some row -> App_effect.return row
  | None -> App_effect.fail (App_error.Not_found "note")

let endpoints ~token database =
  (* A real service verifies the token and loads the user here. *)
  let writer =
    Authentication.bearer (fun candidate ->
        if String.equal candidate token then App_effect.return "writer"
        else App_effect.fail App_error.Invalid_credentials)
  in
  let writer = Authentication.map Authentication.principal writer.required in
  let tags = [ "Notes" ] in
  let list () () =
    Database.run ~operation:"list_notes" database (fun db ->
        Qb.(from Table.table |> order_by [ asc Table.id ] |> Qb_lwt.all db))
  in
  let get id () () = find database id in
  let create _writer input =
    Qb.Changeset.for_insert Table.table
    |> changes input |> validated
    |> Database.insert_changeset ~operation:"create_note" database
  in
  let update id _writer input =
    let open App_effect.Syntax in
    let* row = find database id in
    Qb.Changeset.for_update Table.table row
    |> changes input |> validated
    |> Database.update_changeset ~operation:"update_note" ~resource:"note" database
  in
  let delete id _writer () =
    let open App_effect.Syntax in
    let* deleted =
      Database.run ~operation:"delete_note" database (fun db ->
          Qb.(from Table.table |> where Ops.(Table.id = id) |> Qb_lwt.delete_count db))
    in
    if deleted = 0 then App_effect.fail (App_error.Not_found "note")
    else App_effect.return ()
  in
  [
    Endpoint.implement ~auth:Authentication.public
      (Spec.get ~tags ~operation_id:"listNotes"
         ~response:(Response.json (Api_codec.Response.list note_codec))
         ~security:Authentication.Security.public
         Route.(root / "notes"))
      list;
    Endpoint.implement ~auth:Authentication.public
      (Spec.get ~tags ~operation_id:"getNote" ~response:(Response.json note_codec)
         ~security:Authentication.Security.public
         Route.(root / "notes" /: note_id))
      get;
    Endpoint.implement ~auth:writer
      (Spec.post ~tags ~operation_id:"createNote" ~body:note_input_codec
         ~response:(Response.json ~status:`Created note_codec)
         ~security:(Authentication.security writer)
         Route.(root / "notes"))
      create;
    Endpoint.implement ~auth:writer
      (Spec.put ~tags ~operation_id:"updateNote" ~body:note_input_codec
         ~response:(Response.json note_codec)
         ~security:(Authentication.security writer)
         Route.(root / "notes" /: note_id))
      update;
    Endpoint.implement ~auth:writer
      (Spec.delete ~tags ~operation_id:"deleteNote" ~response:(Response.no_content ())
         ~security:(Authentication.security writer)
         Route.(root / "notes" /: note_id))
      delete;
  ]
