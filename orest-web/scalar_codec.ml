type 'a t = { schema : Yojson.Safe.t; parse : string -> ('a, string) result }

let make ~schema parse = { schema; parse }
let parse codec = codec.parse
let schema codec = codec.schema
let map f codec = { codec with parse = (fun value -> Result.map f (codec.parse value)) }

let refine f codec =
  { codec with parse = (fun value -> Result.bind (codec.parse value) f) }

(* The wire form is unchanged; only the documented schema gains a named, branded
   component, so a generated client uses a nominal type for it. *)
let brand ~component codec =
  { codec with schema = Openapi_schema_runtime.brand component codec.schema }

let string_schema = `Assoc [ ("type", `String "string") ]
let integer_schema = `Assoc [ ("type", `String "integer") ]
let number_schema = `Assoc [ ("type", `String "number") ]
let boolean_schema = `Assoc [ ("type", `String "boolean") ]
let string = make ~schema:string_schema Result.ok

let nonempty_string =
  make ~schema:string_schema (fun value ->
      let value = String.trim value in
      if String.equal value "" then Error "can't be blank" else Ok value)

let int =
  make ~schema:integer_schema (fun value ->
      match int_of_string_opt value with
      | Some value -> Ok value
      | None -> Error "is invalid")

let int32 =
  make ~schema:integer_schema (fun value ->
      match Int32.of_string_opt value with
      | Some value -> Ok value
      | None -> Error "is invalid")

let int64 =
  make ~schema:integer_schema (fun value ->
      match Int64.of_string_opt value with
      | Some value -> Ok value
      | None -> Error "is invalid")

(* Database identifiers cross the wire as strings (see [Dtosupport.Id]); path parameters
   are already strings in the URL, so this only documents them. *)
let id =
  make ~schema:string_schema (fun value ->
      match Int64.of_string_opt (String.trim value) with
      | Some value -> Ok value
      | None -> Error "is invalid")

let float =
  make ~schema:number_schema (fun value ->
      match float_of_string_opt value with
      | Some value -> Ok value
      | None -> Error "is invalid")

(* Boolean query values are conventionally [true]/[false]; [1]/[0] are accepted for
   clients that use them, case-insensitively and with surrounding whitespace. *)
let bool =
  make ~schema:boolean_schema (fun value ->
      match String.lowercase_ascii (String.trim value) with
      | "true" | "1" -> Ok true
      | "false" | "0" -> Ok false
      | _ -> Error "must be true or false")

let uuid =
  let schema = Openapi_schema_runtime.with_format "uuid" string_schema in
  make ~schema (fun value ->
      let value = String.lowercase_ascii (String.trim value) in
      let groups = [ 8; 4; 4; 4; 12 ] in
      let parts = String.split_on_char '-' value in
      let hex character =
        (character >= '0' && character <= '9') || (character >= 'a' && character <= 'f')
      in
      if
        List.length parts = List.length groups
        && List.for_all2
             (fun part length -> String.length part = length && String.for_all hex part)
             parts groups
      then Ok value
      else Error "is not a UUID")

let date =
  let schema = Openapi_schema_runtime.with_format "date" string_schema in
  make ~schema (fun value ->
      match String.split_on_char '-' (String.trim value) with
      | [ year; month; day ] -> (
          match
            (int_of_string_opt year, int_of_string_opt month, int_of_string_opt day)
          with
          | Some year, Some month, Some day -> (
              match Ptime.of_date (year, month, day) with
              | Some time -> Ok time
              | None -> Error "is not a date")
          | _ -> Error "is not a date")
      | _ -> Error "is not a date")

let date_time =
  let schema = Openapi_schema_runtime.with_format "date-time" string_schema in
  make ~schema (fun value ->
      match Ptime.of_rfc3339 value with
      | Ok (time, _, _) -> Ok time
      | Error _ -> Error "is not an RFC 3339 timestamp")

let enumeration values =
  let names = List.map fst values in
  let schema =
    `Assoc
      [
        ("type", `String "string");
        ("enum", `List (List.map (fun name -> `String name) names));
      ]
  in
  make ~schema (fun value ->
      match List.assoc_opt value values with
      | Some value -> Ok value
      | None -> Error "is invalid")

(* [or_else left right] accepts either wire form, documenting both as an [anyOf]. *)
let or_else left right =
  {
    schema = `Assoc [ ("anyOf", `List [ left.schema; right.schema ]) ];
    parse =
      (fun value ->
        match left.parse value with Ok _ as ok -> ok | Error _ -> right.parse value);
  }
