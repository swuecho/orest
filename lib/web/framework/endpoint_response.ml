(* Successful responses: status, documentation, and emitted headers. The public
   interface is {!Endpoint}; this module holds the representation shared by the
   compiler and the builders. *)

type response = Api_contract.response

type 'output response_header = {
  header_name : string;
  header_description : string option;
  header_schema : Yojson.Safe.t;
  header_value : 'output -> string;
}

type json_status =
  [ `OK | `Created | `Accepted | `Non_Authoritative_Information | `Partial_Content ]

type 'a json_response = {
  codec : 'a Api_codec.Response.t;
  response_status : Dream.status;
  response_description : string;
  response_headers : 'a response_header list;
}

let response ?headers ?schema ~status ~description () =
  ({ status; description; schema; headers = Option.value ~default:[] headers }
    : response)

let response_header ?description ?(schema = `Assoc [ ("type", `String "string") ]) ~name
    ~value () =
  {
    header_name = name;
    header_description = description;
    header_schema = schema;
    header_value = (fun _ -> value);
  }

let derived_response_header ?description
    ?(schema = `Assoc [ ("type", `String "string") ]) ~name ~value () =
  {
    header_name = name;
    header_description = description;
    header_schema = schema;
    header_value = value;
  }

(* The contract keeps the header's name, description, and schema; the value is only
   meaningful at runtime, so the documented copy carries an empty one. *)
let document_header (header : 'output response_header) : Api_contract.response_header =
  {
    Api_contract.header_name = header.header_name;
    header_value = "";
    header_description = header.header_description;
    header_schema = header.header_schema;
  }

let emit_headers headers output =
  List.map
    (fun (header : 'output response_header) ->
      (header.header_name, header.header_value output))
    headers

let status_string status = string_of_int (Dream.status_to_int status)

(* The component a codec registers, if any, is a good default description for a success
   response: a DTO documented as [Team] renders as ["Team"]. *)
let component_name schema =
  match schema with
  | `Assoc fields -> (
      match List.assoc_opt "x-component-name" fields with
      | Some (`String name) -> Some name
      | _ -> None)
  | _ -> None

let json_response ?(status = `OK) ?(headers = []) ?description codec =
  let response_description =
    match description with
    | Some description -> description
    | None -> (
        match component_name (Api_codec.Response.schema codec) with
        | Some name -> name
        | None -> "Successful response")
  in
  {
    codec;
    response_status = (status :> Dream.status);
    response_description;
    response_headers = headers;
  }

let documented_json_response json =
  response
    ~headers:(List.map document_header json.response_headers)
    ~status:(status_string json.response_status)
    ~description:json.response_description
    ~schema:(Api_codec.Response.schema json.codec)
    ()
