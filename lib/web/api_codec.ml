module Request = struct
  type ('wire, 'domain) t = {
    decode : Yojson.Safe.t -> ('wire, string) result;
    validate : 'wire -> 'domain Validation.t;
    schema : Yojson.Safe.t;
  }

  let make ~decode ~validate ~schema = { decode; validate; schema }
  let identity ~decode ~schema = make ~decode ~validate:Validation.valid ~schema
  let decode codec = codec.decode
  let validate codec = codec.validate
  let schema codec = codec.schema
end

module Response = struct
  type 'domain t = { encode : 'domain -> Yojson.Safe.t; schema : Yojson.Safe.t }

  let make ~encode ~schema = { encode; schema }
  let encode codec = codec.encode
  let schema codec = codec.schema

  let list codec =
    {
      encode = (fun values -> `List (List.map codec.encode values));
      schema = `Assoc [ ("type", `String "array"); ("items", codec.schema) ];
    }
end
