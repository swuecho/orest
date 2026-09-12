(* HTTP delivery for the registry feature. Controllers parse inputs and invoke the
   entry service; they contain no persistence or versioning rules. *)

type authentication = Realworld.user Authentication.scheme

let user_id (authenticated : Realworld.user Authentication.authenticated) =
  (Authentication.principal authenticated : Realworld.user).id

let entry_id =
  Route.param ~name:"id" ~description:"Entry identifier" Parameter.Codec.int64

let version_number =
  Route.param ~name:"number" ~description:"Version number" Parameter.Codec.int32

let tag_name =
  Route.param ~name:"tag" ~description:"Tag name"
    Parameter.Codec.(refine Tag_name.parse string)

let list_request =
  let open Request_decoder.Syntax in
  let+ kind =
    Request_decoder.optional_query ~name:"kind" ~description:"Filter by kind"
      Parameter.Codec.(refine Entry_kind.of_string string)
  and+ tag =
    Request_decoder.optional_query ~name:"tag" ~description:"Filter by tag"
      Parameter.Codec.(refine Tag_name.parse string)
  and+ query =
    Request_decoder.optional_query ~name:"q" ~description:"Filter by name"
      Parameter.Codec.string
  and+ limit =
    Request_decoder.optional_query ~name:"limit"
      ~description:"Maximum number of entries (1-100)"
      Parameter.Codec.(refine Pagination.Limit.of_int32 int32)
  and+ offset =
    Request_decoder.optional_query ~name:"offset"
      ~description:"Number of entries to skip"
      Parameter.Codec.(refine Pagination.Offset.of_int32 int32)
  in
  ({
     kind;
     tag;
     query;
     pagination =
       Pagination.make
         ~limit:(Option.value limit ~default:Pagination.Limit.default)
         ~offset:(Option.value offset ~default:Pagination.Offset.zero);
   }
    : Entry_filter.t)

let resolve_request =
  Request_decoder.optional_query ~name:"tag" ~description:"Tag to resolve"
    Parameter.Codec.(refine Tag_name.parse string)

let endpoints ~(auth : authentication) (service : Entry_service.t) =
  let group = Endpoint.group ~prefix:[ "api"; "registry" ] ~tags:[ "Registry" ] () in
  let required = auth.required in
  let list context = service.list (Handler_context.params context) in
  let create context =
    service.create
      ~author_id:(user_id (Handler_context.auth context))
      (Handler_context.body context)
  in
  let get id _context = service.get (Entry_id.of_int64 id) in
  let update id context =
    service.update_description (Entry_id.of_int64 id) (Handler_context.body context)
  in
  let delete id _context = service.delete (Entry_id.of_int64 id) in
  let list_versions id _context = service.list_versions (Entry_id.of_int64 id) in
  let get_version id number _context =
    service.get_version (Entry_id.of_int64 id) (Int32.to_int number)
  in
  let save id context =
    service.save
      ~user_id:(user_id (Handler_context.auth context))
      (Entry_id.of_int64 id)
      (Handler_context.body context)
  in
  let resolve id context =
    service.resolve (Entry_id.of_int64 id) (Handler_context.params context)
  in
  let assign id tag context =
    let open App_effect.Syntax in
    let* () =
      service.assign
        ~user_id:(user_id (Handler_context.auth context))
        (Entry_id.of_int64 id) tag
        (Handler_context.body context)
    in
    service.get (Entry_id.of_int64 id)
  in
  let unassign id tag _context =
    let open App_effect.Syntax in
    let* () = service.unassign (Entry_id.of_int64 id) tag in
    service.get (Entry_id.of_int64 id)
  in
  let list_tags _context = service.list_tags () in
  let delete_tag tag _context = service.delete_tag tag in
  let entry_response ?status description =
    Endpoint.json_response ?status ~description Registry_dto.entry_codec
  in
  let entry_detail_response ?status description =
    Endpoint.json_response ?status ~description Registry_dto.entry_detail_codec
  in
  [
    Endpoint.Json.get
      Route.(root / "tags")
      list_tags ~auth:required ~request:Endpoint.no_request
      ~response:
        (Endpoint.json_response ~description:"Tags in use" Registry_dto.tags_codec)
      ~summary:"List tags" ~operation_id:"listRegistryTags" ~group;
    Endpoint.No_content.delete
      Route.(root / "tags" /: tag_name)
      delete_tag ~auth:required ~request:Endpoint.no_request ~summary:"Delete a tag"
      ~operation_id:"deleteRegistryTag" ~group;
    Endpoint.Json.get
      Route.(root / "entries")
      list ~auth:required ~request:list_request
      ~response:
        (Endpoint.json_response ~description:"Registry entries"
           Registry_dto.entry_list_codec)
      ~summary:"List entries" ~operation_id:"listRegistryEntries" ~group;
    Endpoint.Json.post
      Route.(root / "entries")
      create ~auth:required ~request:Endpoint.no_request ~body:Registry_dto.create_body
      ~response:(entry_detail_response ~status:`Created "Created entry")
      ~summary:"Create an entry" ~operation_id:"createRegistryEntry" ~group;
    Endpoint.Json.get
      Route.(root / "entries" /: entry_id)
      get ~auth:required ~request:Endpoint.no_request
      ~response:(entry_detail_response "Entry")
      ~summary:"Get an entry" ~operation_id:"getRegistryEntry" ~group;
    Endpoint.Json.patch
      Route.(root / "entries" /: entry_id)
      update ~auth:required ~request:Endpoint.no_request ~body:Registry_dto.update_body
      ~response:(entry_response "Updated entry")
      ~summary:"Update an entry" ~operation_id:"updateRegistryEntry" ~group;
    Endpoint.No_content.delete
      Route.(root / "entries" /: entry_id)
      delete ~auth:required ~request:Endpoint.no_request ~summary:"Delete an entry"
      ~operation_id:"deleteRegistryEntry" ~group;
    Endpoint.Json.get
      Route.(root / "entries" /: entry_id / "versions")
      list_versions ~auth:required ~request:Endpoint.no_request
      ~response:
        (Endpoint.json_response ~description:"Versions" Registry_dto.version_list_codec)
      ~summary:"List versions" ~operation_id:"listRegistryVersions" ~group;
    Endpoint.Json.post
      Route.(root / "entries" /: entry_id / "versions")
      save ~auth:required ~request:Endpoint.no_request ~body:Registry_dto.save_body
      ~response:
        (Endpoint.json_response ~description:"Saved version"
           Registry_dto.save_response_codec)
      ~summary:"Save a version" ~operation_id:"saveRegistryVersion" ~group;
    Endpoint.Json.get
      Route.(root / "entries" /: entry_id / "versions" /: version_number)
      get_version ~auth:required ~request:Endpoint.no_request
      ~response:
        (Endpoint.json_response ~description:"Version" Registry_dto.version_codec)
      ~summary:"Get a version" ~operation_id:"getRegistryVersion" ~group;
    Endpoint.Json.get
      Route.(root / "entries" /: entry_id / "resolve")
      resolve ~auth:required ~request:resolve_request
      ~response:
        (Endpoint.json_response ~description:"Resolved version"
           Registry_dto.version_codec)
      ~summary:"Resolve an entry" ~operation_id:"resolveRegistryEntry" ~group;
    Endpoint.Json.put
      Route.(root / "entries" /: entry_id / "tags" /: tag_name)
      assign ~auth:required ~request:Endpoint.no_request ~body:Registry_dto.assign_body
      ~response:(entry_detail_response "Assigned tag")
      ~summary:"Assign a tag" ~operation_id:"assignRegistryTag" ~group;
    Endpoint.Json.delete
      Route.(root / "entries" /: entry_id / "tags" /: tag_name)
      unassign ~auth:required ~request:Endpoint.no_request
      ~response:(entry_detail_response "Unassigned tag")
      ~summary:"Unassign a tag" ~operation_id:"unassignRegistryTag" ~group;
  ]

let routes ~auth ~service = endpoints ~auth service |> Endpoint.dream_routes
