(* What a body that does not decode is answered with.

   A decoder derived by [ppx_deriving_yojson] reports only where it stopped, as an OCaml
   path: [Main.note_input.title] for a missing or mistyped field, [Main.note_input] for a
   value that is not an object or, in a strict record, an unknown field. That names
   nothing a client knows, so the body is compared with the codec's schema, which says
   what is wrong with every field in the words of the contract. Any other message was
   written by the author of a decoder and is kept. *)
module Malformed = struct
  let of_message message : Request_error.malformed = { message; details = [] }

  let derived_path message =
    let is_name part =
      part <> ""
      && String.for_all
           (function
             | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '\'' -> true | _ -> false)
           part
    in
    let is_module part = part.[0] >= 'A' && part.[0] <= 'Z' in
    match String.split_on_char '.' message with
    | first :: (_ :: _ as rest) as parts
      when List.for_all is_name parts && is_module first -> (
        match List.filter (fun part -> not (is_module part)) rest with
        | [ _type ] -> Some `Type
        | [ _type; _field ] -> Some `Field
        | _ -> None)
    | _ -> None

  let rec allow_unknown_fields : Yojson.Safe.t -> Yojson.Safe.t = function
    | `Assoc members ->
        `Assoc
          (List.filter_map
             (function
               | "additionalProperties", `Bool false -> None
               | name, member -> Some (name, allow_unknown_fields member))
             members)
    | `List items -> `List (List.map allow_unknown_fields items)
    | other -> other

  let field_of_path path =
    let drop n = String.sub path n (String.length path - n) in
    if String.starts_with ~prefix:"$." path then drop 2 else drop 1

  let explain ~schema json message : Request_error.malformed =
    match derived_path message with
    | None -> of_message message
    | Some stopped -> (
        (* A strict record stops at an unknown field, before it reads the others. One
           that got as far as a field ignores unknown ones, so they are not the error. *)
        let schema =
          match stopped with `Type -> schema | `Field -> allow_unknown_fields schema
        in
        match Json_schema.validate ~schema json with
        | Ok () -> of_message "the body does not match the documented schema"
        | Error violations ->
            let named, whole_body =
              List.partition_map
                (fun ({ path; message } : Json_schema.error) ->
                  match field_of_path path with
                  | "" -> Right ("the body " ^ message)
                  | field -> Left ({ field; message } : Validation.error))
                violations
            in
            let sentence ({ field; message } : Validation.error) =
              field ^ " " ^ message
            in
            {
              message = String.concat ", " (whole_body @ List.map sentence named);
              details = named;
            })
end

module Request = struct
  type 'domain presence = Required | Optional of 'domain | Ignored of 'domain
  type payload = Json of Yojson.Safe.t | Form of Form_data.t
  type media = [ `Json | `Form ]

  (* [media] says which payload [decode] reads, so the server parses the body it
     expects and the contract documents the matching media types. *)
  type ('wire, 'domain) t = {
    media : media;
    decode : payload -> ('wire, Request_error.malformed) result;
    encode : 'wire -> payload option;
    validate : 'wire -> 'domain Validation.t;
    decode_and_validate :
      payload ->
      ( 'domain,
        [ `Malformed of Request_error.malformed | `Invalid of Validation.error list ]
      )
      result;
    schema : Yojson.Safe.t;
    presence : 'domain presence;
  }

  let default_decode_and_validate decode validate payload =
    match decode payload with
    | Error malformed -> Error (`Malformed malformed)
    | Ok wire -> (
        match validate wire with
        | Ok domain -> Ok domain
        | Error errors -> Error (`Invalid errors))

  let make ~decode ~encode ~validate ~schema =
    let decode = function
      | Json json -> Result.map_error (Malformed.explain ~schema json) (decode json)
      | Form _ -> Error (Malformed.of_message "expected a JSON body")
    in
    {
      media = `Json;
      decode;
      encode = (fun wire -> Some (Json (encode wire)));
      validate;
      decode_and_validate = default_decode_and_validate decode validate;
      schema;
      presence = Required;
    }

  let form ~decode ~encode ~validate ~schema =
    let decode = function
      | Form form -> Result.map_error Malformed.of_message (decode form)
      | Json _ -> Error (Malformed.of_message "expected a form body")
    in
    {
      media = `Form;
      decode;
      encode = (fun wire -> Some (Form (encode wire)));
      validate;
      decode_and_validate = default_decode_and_validate decode validate;
      schema;
      presence = Required;
    }

  let format_validation_errors errors =
    String.concat ", "
      (List.map
         (fun (e : Validation.error) -> Printf.sprintf "%s %s" e.field e.message)
         errors)

  let form_validated ~decode ~encode ~schema =
    let decode_and_validate = function
      | Form form -> (
          match decode form with
          | Ok value -> Ok value
          | Error errors -> Error (`Invalid errors))
      | Json _ -> Error (`Malformed (Malformed.of_message "expected a form body"))
    in
    let decode_plain = function
      | Form form ->
          Result.map_error
            (fun errors -> Malformed.of_message (format_validation_errors errors))
            (decode form)
      | Json _ -> Error (Malformed.of_message "expected a form body")
    in
    {
      media = `Form;
      decode = decode_plain;
      encode = (fun wire -> Some (Form (encode wire)));
      validate = Validation.valid;
      decode_and_validate;
      schema;
      presence = Required;
    }

  let and_then check codec =
    match codec.presence with
    | Optional _ | Ignored _ ->
        invalid_arg
          "Api_codec.Request.and_then: apply it to a required body, before optional"
    | Required ->
        {
          media = codec.media;
          decode = codec.decode;
          encode = codec.encode;
          validate = (fun wire -> Result.bind (codec.validate wire) check);
          decode_and_validate =
            (fun payload ->
              match codec.decode_and_validate payload with
              | Error _ as error -> error
              | Ok domain -> (
                  match check domain with
                  | Ok next -> Ok next
                  | Error errors -> Error (`Invalid errors)));
          schema = codec.schema;
          presence = Required;
        }

  let optional codec =
    match codec.presence with
    | Ignored _ -> invalid_arg "Api_codec.Request.optional: no_body has no body to omit"
    | Required | Optional _ ->
        {
          media = codec.media;
          decode = (fun payload -> Result.map Option.some (codec.decode payload));
          encode = (function None -> None | Some wire -> codec.encode wire);
          validate =
            (function
            | None -> Ok None
            | Some wire -> Result.map Option.some (codec.validate wire));
          decode_and_validate =
            (fun payload -> Result.map Option.some (codec.decode_and_validate payload));
          schema = codec.schema;
          presence = Optional None;
        }

  let no_body =
    {
      media = `Json;
      decode = (fun _ -> Ok ());
      encode = (fun () -> None);
      validate = Validation.valid;
      decode_and_validate = (fun _ -> Ok ());
      schema = `Null;
      presence = Ignored ();
    }

  let decode codec payload =
    Result.map_error
      (fun (malformed : Request_error.malformed) -> malformed.message)
      (codec.decode payload)

  let encode codec = codec.encode
  let validate codec = codec.validate
  let decode_and_validate codec = codec.decode_and_validate
  let schema codec = codec.schema
  let presence codec = codec.presence
  let media codec = codec.media

  let media_types codec =
    match (codec.presence, codec.media) with
    | Ignored _, _ -> []
    | (Required | Optional _), `Json -> Api_contract.json_media_types
    | (Required | Optional _), `Form -> [ Form_data.urlencoded; Form_data.multipart ]

  let check_fields fields =
    let errors =
      List.concat_map
        (fun (field, schema, value) ->
          match Json_schema.validate ~schema value with
          | Ok () -> []
          | Error errors ->
              List.map
                (fun (error : Json_schema.error) ->
                  ({ field; message = error.message } : Validation.error))
                errors)
        fields
    in
    match errors with [] -> Ok () | _ -> Error errors
end

module Response = struct
  type ('domain, 'wire) t = {
    encode : 'domain -> Yojson.Safe.t;
    decode : Yojson.Safe.t -> ('wire, string) result;
    schema : Yojson.Safe.t;
  }

  let make ~encode ~decode ~schema = { encode; decode; schema }

  let contramap f codec =
    {
      encode = (fun value -> codec.encode (f value));
      decode = codec.decode;
      schema = codec.schema;
    }

  let encode codec = codec.encode
  let decode codec = codec.decode
  let schema codec = codec.schema

  let list codec =
    {
      encode = (fun values -> `List (List.map codec.encode values));
      decode =
        (function
        | `List items ->
            List.fold_right
              (fun item decoded ->
                Result.bind decoded (fun rest ->
                    Result.map (fun value -> value :: rest) (codec.decode item)))
              items (Ok [])
        | _ -> Error "expected an array");
      schema = `Assoc [ ("type", `String "array"); ("items", codec.schema) ];
    }

  let string =
    {
      encode = (fun value -> `String value);
      decode = (function `String value -> Ok value | _ -> Error "expected a string");
      schema = `Assoc [ ("type", `String "string") ];
    }

  type 'a page = { items : 'a list; next_cursor : string option }

  let page ?component codec =
    let items = list codec in
    {
      encode =
        (fun page ->
          `Assoc
            [
              ("items", items.encode page.items);
              ( "next_cursor",
                match page.next_cursor with Some c -> `String c | None -> `Null );
            ]);
      decode =
        (function
        | `Assoc fields -> (
            let next_cursor =
              match List.assoc_opt "next_cursor" fields with
              | Some (`String c) -> Ok (Some c)
              | Some `Null | None -> Ok None
              | Some _ -> Error "next_cursor: expected a string or null"
            in
            match (List.assoc_opt "items" fields, next_cursor) with
            | Some value, Ok next_cursor ->
                Result.map (fun items -> { items; next_cursor }) (items.decode value)
            | None, _ -> Error "missing items"
            | _, Error message -> Error message)
        | _ -> Error "expected an object");
      schema =
        Openapi_schema_runtime.record ?component ~required:[ "items"; "next_cursor" ]
          [
            ("items", items.schema);
            ( "next_cursor",
              `Assoc
                [
                  ("type", `List [ `String "string"; `String "null" ]);
                  ( "description",
                    `String
                      "The cursor of the next page, to send as the cursor parameter; \
                       null on the last page." );
                ] );
          ];
    }

  let wrap ?component ~key codec =
    {
      encode = (fun value -> `Assoc [ (key, codec.encode value) ]);
      decode =
        (function
        | `Assoc fields -> (
            match List.assoc_opt key fields with
            | Some value -> codec.decode value
            | None -> Error ("missing " ^ key))
        | _ -> Error "expected an object");
      schema =
        Openapi_schema_runtime.record ?component ~required:[ key ]
          [ (key, codec.schema) ];
    }
end
