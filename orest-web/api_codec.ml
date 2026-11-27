module Request = struct
  type 'domain presence = Required | Optional of 'domain | Ignored of 'domain
  type payload = Json of Yojson.Safe.t | Form of Form_data.t
  type media = [ `Json | `Form ]

  (* [media] says which payload [decode] reads, so the server parses the body it
     expects and the contract documents the matching media types. *)
  type ('wire, 'domain) t = {
    media : media;
    decode : payload -> ('wire, string) result;
    encode : 'wire -> payload option;
    validate : 'wire -> 'domain Validation.t;
    schema : Yojson.Safe.t;
    presence : 'domain presence;
  }

  let make ~decode ~encode ~validate ~schema =
    {
      media = `Json;
      decode =
        (function Json json -> decode json | Form _ -> Error "expected a JSON body");
      encode = (fun wire -> Some (Json (encode wire)));
      validate;
      schema;
      presence = Required;
    }

  let form ~decode ~encode ~validate ~schema =
    {
      media = `Form;
      decode =
        (function Form form -> decode form | Json _ -> Error "expected a form body");
      encode = (fun wire -> Some (Form (encode wire)));
      validate;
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
          schema = codec.schema;
          presence = Optional None;
        }

  let no_body =
    {
      media = `Json;
      decode = (fun _ -> Ok ());
      encode = (fun () -> None);
      validate = Validation.valid;
      schema = `Null;
      presence = Ignored ();
    }

  let decode codec = codec.decode
  let encode codec = codec.encode
  let validate codec = codec.validate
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
