(* Successful and documented responses: status, description, emitted headers, and the
   codec. The public constructors are re-exported as {!Orest_web.Response}; the
   {!Internal} submodule is the representation shared with the compiler. *)

type t = Api_contract.response

type 'output header = {
  header_name : string;
  header_description : string option;
  header_schema : Yojson.Safe.t;
  header_value : 'output -> string;
}

type 'a json_response = {
  codec : 'a Api_codec.Response.t;
  response_status : Dream.status;
  response_description : string;
  response_headers : 'a header list;
}

(* The two success representations are one type so an endpoint builder has a single
   [~response] argument. [No_content] is the only bodyless success; {!no_content}
   constructs it, and the compiler matches it through {!Internal.view}. *)
type 'output success =
  | Json : 'output json_response -> 'output success
  | No_content : unit header list -> unit success

(* A fixed header is just a header whose value ignores the output. One constructor means
   a reader never has to choose between [response_header] and [derived_response_header]. *)
let header ?description ?(schema = `Assoc [ ("type", `String "string") ]) ~name ~value
    () =
  {
    header_name = name;
    header_description = description;
    header_schema = schema;
    header_value = value;
  }

let documented ?headers ?schema ~status ~description () =
  ({ status; description; schema; headers = Option.value ~default:[] headers } : t)

(* The component a codec registers, if any, is a good default description for a success
   response: a DTO documented as [Team] renders as ["Team"]. *)
let component_name schema =
  match schema with
  | `Assoc fields -> (
      match List.assoc_opt "x-component-name" fields with
      | Some (`String name) -> Some name
      | _ -> None)
  | _ -> None

let json ?(status = `OK) ?(headers = []) ?description codec =
  (* [status] is a plain Dream.status for simplicity; the two statuses that forbid a body
     fail fast rather than emit an invalid response. *)
  (match Dream.status_to_int status with
  | 204 | 205 ->
      invalid_arg "Response.json: 204 and 205 must be built with Response.no_content"
  | _ -> ());
  let response_description =
    match description with
    | Some description -> description
    | None -> (
        match component_name (Api_codec.Response.schema codec) with
        | Some name -> name
        | None -> "Successful response")
  in
  Json
    {
      codec;
      response_status = status;
      response_description;
      response_headers = headers;
    }

let no_content ?(headers = []) () = No_content headers
let codec json = json.codec
let status json = json.response_status
let headers json = json.response_headers

(* The contract keeps the header's name, description, and schema; the value is only
   meaningful at runtime, so the documented copy carries an empty one. *)
let document_header (header : 'output header) : Api_contract.response_header =
  {
    Api_contract.header_name = header.header_name;
    header_value = "";
    header_description = header.header_description;
    header_schema = header.header_schema;
  }

let emit_headers headers output =
  List.map
    (fun (header : 'output header) -> (header.header_name, header.header_value output))
    headers

let documented_json_response json =
  documented
    ~headers:(List.map document_header json.response_headers)
    ~status:(string_of_int (Dream.status_to_int json.response_status))
    ~description:json.response_description
    ~schema:(Api_codec.Response.schema json.codec)
    ()

module Internal = struct
  let codec = codec
  let status = status
  let headers = headers
  let document_header = document_header
  let emit_headers = emit_headers
  let documented_json_response = documented_json_response
end
