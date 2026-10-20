let field name = function `Assoc fields -> List.assoc_opt name fields | _ -> None

let resolve document segments =
  let rec loop json = function
    | [] -> Some json
    | segment :: rest -> (
        match field segment json with Some json -> loop json rest | None -> None)
  in
  loop document segments

(* JSON Pointer escaping: [~1] is [/] and [~0] is [~]. *)
let unescape segment =
  let buffer = Buffer.create (String.length segment) in
  let rec loop index =
    if index < String.length segment then
      if segment.[index] = '~' && index + 1 < String.length segment then (
        match segment.[index + 1] with
        | '0' ->
            Buffer.add_char buffer '~';
            loop (index + 2)
        | '1' ->
            Buffer.add_char buffer '/';
            loop (index + 2)
        | _ ->
            Buffer.add_char buffer segment.[index];
            loop (index + 1))
      else begin
        Buffer.add_char buffer segment.[index];
        loop (index + 1)
      end
  in
  loop 0;
  Buffer.contents buffer

let template_parameters path =
  let length = String.length path in
  let rec scan index acc =
    if index >= length then List.rev acc
    else if path.[index] = '{' then
      match String.index_from_opt path (index + 1) '}' with
      | Some close ->
          scan (close + 1) (String.sub path (index + 1) (close - index - 1) :: acc)
      | None -> List.rev acc
    else scan (index + 1) acc
  in
  scan 0 []

let methods = [ "get"; "put"; "post"; "delete"; "options"; "head"; "patch"; "trace" ]

let errors document =
  let errors = ref [] in
  let fail message = errors := message :: !errors in
  let component kind =
    match field "components" document with
    | Some components -> field kind components
    | None -> None
  in
  let names kind =
    match component kind with Some (`Assoc fields) -> List.map fst fields | _ -> []
  in
  let security_schemes = names "securitySchemes" in
  let operation_ids = Hashtbl.create 64 in
  let record_operation_id where id =
    match Hashtbl.find_opt operation_ids id with
    | None -> Hashtbl.add operation_ids id where
    | Some previous ->
        fail (Printf.sprintf "%s: duplicate operationId %S (also %s)" where id previous)
  in
  let rec check_refs path json =
    match json with
    | `Assoc fields ->
        (match List.assoc_opt "$ref" fields with
        | Some (`String reference) ->
            let prefix = "#/" in
            if not (String.starts_with ~prefix reference) then
              fail
                (Printf.sprintf "%s: external $ref %S is not supported" path reference)
            else
              let pointer =
                String.sub reference (String.length prefix)
                  (String.length reference - String.length prefix)
              in
              let segments = List.map unescape (String.split_on_char '/' pointer) in
              if resolve document segments = None then
                fail (Printf.sprintf "%s: unresolved $ref %S" path reference)
        | _ -> ());
        List.iter (fun (name, value) -> check_refs (path ^ "/" ^ name) value) fields
    | `List items ->
        List.iteri
          (fun index value -> check_refs (Printf.sprintf "%s/%d" path index) value)
          items
    | _ -> ()
  in
  let check_response where status response =
    match field "description" response with
    | Some (`String _) -> ()
    | _ -> fail (Printf.sprintf "%s: response %s has no description" where status)
  in
  let check_security where operation =
    match field "security" operation with
    | None -> ()
    | Some (`List requirements) ->
        List.iter
          (fun requirement ->
            match requirement with
            | `Assoc schemes ->
                List.iter
                  (fun (name, _) ->
                    if not (List.mem name security_schemes) then
                      fail
                        (Printf.sprintf "%s: undefined security scheme %S" where name))
                  schemes
            | _ -> fail (where ^ ": security requirement is not an object"))
          requirements
    | Some _ -> fail (where ^ ": security is not an array")
  in
  let check_parameters where ~template inherited operation =
    let parameters =
      match field "parameters" operation with Some (`List p) -> p | _ -> []
    in
    let seen = ref [] in
    let declare parameter =
      match (field "name" parameter, field "in" parameter) with
      | Some (`String name), Some (`String location) ->
          let key = (name, location) in
          if List.mem key !seen then
            fail (Printf.sprintf "%s: duplicate parameter %S in %s" where name location);
          seen := key :: !seen;
          if String.equal location "path" then
            begin match field "required" parameter with
            | Some (`Bool true) -> ()
            | _ ->
                fail
                  (Printf.sprintf "%s: path parameter %S must be required" where name)
            end
      | _ -> fail (where ^ ": parameter without a name and location")
    in
    List.iter declare inherited;
    List.iter declare parameters;
    let declared =
      !seen
      |> List.filter_map (fun (name, location) ->
          if String.equal location "path" then Some name else None)
      |> List.sort_uniq String.compare
    in
    let expected = List.sort_uniq String.compare template in
    if declared <> expected then
      fail
        (Printf.sprintf "%s: path parameters [%s] do not match template [%s]" where
           (String.concat ", " declared) (String.concat ", " expected))
  in
  let check_request_body where operation =
    match field "requestBody" operation with
    | None -> ()
    | Some body -> (
        match field "content" body with
        | Some (`Assoc (_ :: _ as media)) ->
            List.iter
              (fun (media_type, entry) ->
                match field "schema" entry with
                | Some _ -> ()
                | None ->
                    fail
                      (Printf.sprintf "%s: requestBody has no %s schema" where
                         media_type))
              media
        | _ -> fail (where ^ ": requestBody has no content"))
  in
  let check_operation where ~template ~inherited operation =
    (match field "operationId" operation with
    | Some (`String id) when not (String.equal id "") -> record_operation_id where id
    | _ -> fail (where ^ ": missing operationId"));
    (match field "responses" operation with
    | Some (`Assoc responses) ->
        if responses = [] then fail (where ^ ": no responses");
        if
          not
            (List.exists
               (fun (status, _) ->
                 (String.length status > 0 && status.[0] = '2')
                 || String.equal status "default")
               responses)
        then fail (where ^ ": no success response");
        List.iter
          (fun (status, response) -> check_response where status response)
          responses
    | _ -> fail (where ^ ": missing responses object"));
    check_security where operation;
    check_parameters where ~template inherited operation;
    check_request_body where operation
  in
  check_refs "" document;
  (match field "paths" document with
  | Some (`Assoc paths) ->
      List.iter
        (fun (path, item) ->
          match item with
          | `Assoc operations ->
              let inherited =
                match List.assoc_opt "parameters" operations with
                | Some (`List parameters) -> parameters
                | _ -> []
              in
              let template = template_parameters path in
              List.iter
                (fun (name, operation) ->
                  if List.mem name methods then
                    check_operation
                      (Printf.sprintf "%s %s" (String.uppercase_ascii name) path)
                      ~template ~inherited operation)
                operations
          | _ -> fail (Printf.sprintf "path %s is not an object" path))
        paths
  | Some _ -> fail "paths is not an object"
  | None -> fail "missing paths");
  List.rev !errors

let validate document =
  match errors document with [] -> () | errors -> failwith (String.concat "\n" errors)
