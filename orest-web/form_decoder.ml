(* Bidirectional HTML form decoders: field/file extraction with accumulating validation,
   form encoding for clients, and OpenAPI object schema generation. *)

type property = { name : string; required : bool; schema : Yojson.Safe.t }

type ('r, 'a) t = {
  properties : property list;
  decode : Form_data.t -> 'a Validation.t;
  encode : 'r -> Form_data.t;
}

let decode decoder form = decoder.decode form
let encode decoder value = decoder.encode value

let schema ?component decoder =
  let required =
    List.filter_map
      (fun property -> if property.required then Some property.name else None)
      decoder.properties
  in
  let properties =
    List.map (fun property -> (property.name, property.schema)) decoder.properties
  in
  Openapi_schema_runtime.record ?component ~required properties

let with_description description schema =
  match description with
  | None -> schema
  | Some text ->
      Openapi_schema_runtime.constrain [ ("description", `String text) ] schema

let file_schema ?description ?(content_media_type = "application/octet-stream") () =
  `Assoc
    ([ ("type", `String "string"); ("contentMediaType", `String content_media_type) ]
    @
    match description with
    | Some text -> [ ("description", `String text) ]
    | None -> [])

let succeed value =
  { properties = []; decode = (fun _ -> Ok value); encode = (fun _ -> Form_data.empty) }

let required_field ?description ~name codec =
  {
    properties =
      [
        {
          name;
          required = true;
          schema = with_description description (Scalar_codec.schema codec);
        };
      ];
    decode = Form_data.parse_field ~name codec;
    encode =
      (fun value ->
        { Form_data.fields = [ (name, Scalar_codec.print codec value) ]; files = [] });
  }

let optional_field ?description ~name codec =
  {
    properties =
      [
        {
          name;
          required = false;
          schema = with_description description (Scalar_codec.schema codec);
        };
      ];
    decode = Form_data.parse_optional_field ~name codec;
    encode =
      (function
      | None -> Form_data.empty
      | Some value ->
          { Form_data.fields = [ (name, Scalar_codec.print codec value) ]; files = [] });
  }

let repeated_field ?description ~name codec =
  {
    properties =
      [
        {
          name;
          required = false;
          schema =
            with_description description
              (Openapi_schema_runtime.array (Scalar_codec.schema codec));
        };
      ];
    decode =
      (fun form ->
        let values = Form_data.fields form name in
        Validation.parsed_list ~field:name (Scalar_codec.parse codec) values);
    encode =
      (fun values ->
        {
          Form_data.fields =
            List.map (fun value -> (name, Scalar_codec.print codec value)) values;
          files = [];
        });
  }

let with_file_name name (file : Form_data.file) = { file with name }

let required_file ?description ?content_media_type name =
  {
    properties =
      [
        {
          name;
          required = true;
          schema = file_schema ?description ?content_media_type ();
        };
      ];
    decode =
      (fun form ->
        match Form_data.file form name with
        | Some file -> Ok file
        | None -> Validation.invalid name "is required");
    encode =
      (fun file -> { Form_data.fields = []; files = [ with_file_name name file ] });
  }

let optional_file ?description ?content_media_type name =
  {
    properties =
      [
        {
          name;
          required = false;
          schema = file_schema ?description ?content_media_type ();
        };
      ];
    decode = (fun form -> Ok (Form_data.file form name));
    encode =
      (function
      | None -> Form_data.empty
      | Some file -> { Form_data.fields = []; files = [ with_file_name name file ] });
  }

let repeated_file ?description ?content_media_type name =
  {
    properties =
      [
        {
          name;
          required = false;
          schema =
            Openapi_schema_runtime.array
              (file_schema ?description ?content_media_type ());
        };
      ];
    decode = (fun form -> Ok (Form_data.files form name));
    encode =
      (fun files ->
        { Form_data.fields = []; files = List.map (with_file_name name) files });
  }

let default fallback decoder =
  {
    properties = decoder.properties;
    decode =
      (fun form -> Result.map (Option.value ~default:fallback) (decoder.decode form));
    encode = (fun value -> decoder.encode (Some value));
  }

let field get decoder =
  {
    properties = decoder.properties;
    decode = decoder.decode;
    encode = (fun record -> decoder.encode (get record));
  }

let validate check decoder =
  {
    properties = decoder.properties;
    decode = (fun form -> Result.bind (decoder.decode form) check);
    encode = decoder.encode;
  }

module Syntax = struct
  let ( let+ ) decoder f =
    {
      properties = decoder.properties;
      decode = (fun form -> Result.map f (decoder.decode form));
      encode = decoder.encode;
    }

  let ( and+ ) left right =
    {
      properties = left.properties @ right.properties;
      decode =
        (fun form ->
          let open Validation.Syntax in
          let+ a = left.decode form and+ b = right.decode form in
          (a, b));
      encode =
        (fun value ->
          let a = left.encode value and b = right.encode value in
          { Form_data.fields = a.fields @ b.fields; files = a.files @ b.files });
    }
end

let to_request_codec ?component decoder =
  Api_codec.Request.form_validated
    ~decode:(fun form -> decoder.decode form)
    ~encode:(fun value -> decoder.encode value)
    ~schema:(schema ?component decoder)
