module Request = struct
  type 'domain presence = Required | Optional of 'domain | Ignored of 'domain

  type ('wire, 'domain) t = {
    decode : Yojson.Safe.t -> ('wire, string) result;
    encode : 'wire -> Yojson.Safe.t option;
    validate : 'wire -> 'domain Validation.t;
    schema : Yojson.Safe.t;
    presence : 'domain presence;
  }

  let make ~decode ~encode ~validate ~schema =
    {
      decode;
      encode = (fun wire -> Some (encode wire));
      validate;
      schema;
      presence = Required;
    }

  let optional codec =
    match codec.presence with
    | Ignored _ -> invalid_arg "Api_codec.Request.optional: no_body has no body to omit"
    | Required | Optional _ ->
        {
          decode = (fun json -> Result.map Option.some (codec.decode json));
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
