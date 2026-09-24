module Request = struct
  type 'domain presence = Required | Optional of 'domain | Ignored of 'domain

  type ('wire, 'domain) t = {
    decode : Yojson.Safe.t -> ('wire, string) result;
    validate : 'wire -> 'domain Validation.t;
    schema : Yojson.Safe.t;
    presence : 'domain presence;
  }

  let make ~decode ~validate ~schema = { decode; validate; schema; presence = Required }
  let identity ~decode ~schema = make ~decode ~validate:Validation.valid ~schema

  module type Json = sig
    type t

    val of_yojson : Yojson.Safe.t -> (t, string) result
    val openapi_schema : Yojson.Safe.t
  end

  let of_module (type wire) (module Json : Json with type t = wire) ~validate =
    make ~decode:Json.of_yojson ~schema:Json.openapi_schema ~validate

  let optional codec =
    match codec.presence with
    | Ignored _ -> invalid_arg "Api_codec.Request.optional: no_body has no body to omit"
    | Required | Optional _ ->
        {
          decode = (fun json -> Result.map Option.some (codec.decode json));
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
      validate = Validation.valid;
      schema = `Null;
      presence = Ignored ();
    }

  let decode codec = codec.decode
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
  type 'domain t = { encode : 'domain -> Yojson.Safe.t; schema : Yojson.Safe.t }

  let make ~encode ~schema = { encode; schema }

  module type Json = sig
    type t

    val to_yojson : t -> Yojson.Safe.t
    val openapi_schema : Yojson.Safe.t
  end

  let of_module (type wire) (module Json : Json with type t = wire) =
    make ~encode:Json.to_yojson ~schema:Json.openapi_schema

  let contramap f codec = { codec with encode = (fun value -> codec.encode (f value)) }
  let encode codec = codec.encode
  let schema codec = codec.schema

  let list codec =
    {
      encode = (fun values -> `List (List.map codec.encode values));
      schema = `Assoc [ ("type", `String "array"); ("items", codec.schema) ];
    }

  let string =
    {
      encode = (fun value -> `String value);
      schema = `Assoc [ ("type", `String "string") ];
    }

  let wrap ?component ~key codec =
    {
      encode = (fun value -> `Assoc [ (key, codec.encode value) ]);
      schema =
        Openapi_schema_runtime.record ?component ~required:[ key ]
          [ (key, codec.schema) ];
    }
end
