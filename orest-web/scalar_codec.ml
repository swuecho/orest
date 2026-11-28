type 'a t = {
  schema : Yojson.Safe.t;
  parse : string -> ('a, string) result;
  print : 'a -> string;
}

let make ~schema ~parse ~print = { schema; parse; print }
let parse codec = codec.parse
let print codec = codec.print
let schema codec = codec.schema

let map decode encode codec =
  {
    schema = codec.schema;
    parse = (fun value -> Result.map decode (codec.parse value));
    print = (fun value -> codec.print (encode value));
  }

let refine parse unparse codec =
  {
    schema = codec.schema;
    parse = (fun value -> Result.bind (codec.parse value) parse);
    print = (fun value -> codec.print (unparse value));
  }

(* The wire form is unchanged; only the documented schema gains a named component
   flagged as an identifier kind. *)
let brand ~component codec =
  { codec with schema = Openapi_schema_runtime.brand component codec.schema }

let string_schema = `Assoc [ ("type", `String "string") ]
let integer_schema = `Assoc [ ("type", `String "integer") ]
let number_schema = `Assoc [ ("type", `String "number") ]
let boolean_schema = `Assoc [ ("type", `String "boolean") ]
let string = make ~schema:string_schema ~parse:Result.ok ~print:Fun.id

let nonempty_string =
  make ~schema:string_schema ~print:Fun.id ~parse:(fun value ->
      let value = String.trim value in
      if String.equal value "" then Error "can't be blank" else Ok value)

let of_option = function Some value -> Ok value | None -> Error "is invalid"

let int =
  make ~schema:integer_schema ~print:string_of_int ~parse:(fun value ->
      of_option (int_of_string_opt value))

let int32 =
  make ~schema:integer_schema ~print:Int32.to_string ~parse:(fun value ->
      of_option (Int32.of_string_opt value))

let int64 =
  make ~schema:integer_schema ~print:Int64.to_string ~parse:(fun value ->
      of_option (Int64.of_string_opt value))

(* Database identifiers cross the wire as strings (see [Dtosupport.Id]); path parameters
   are already strings in the URL, so this only documents them. *)
let id =
  make ~schema:string_schema ~print:Int64.to_string ~parse:(fun value ->
      of_option (Int64.of_string_opt (String.trim value)))

let branded_id ~component ~of_int64 ~to_int64 =
  map of_int64 to_int64 (brand ~component id)

(* Fifteen significant digits read naturally and are exact for most values; seventeen
   are always exact. *)
let print_float value =
  let short = Printf.sprintf "%.15g" value in
  match float_of_string_opt short with
  | Some parsed when Float.equal parsed value -> short
  | _ -> Printf.sprintf "%.17g" value

let float =
  make ~schema:number_schema ~print:print_float ~parse:(fun value ->
      of_option (float_of_string_opt value))

(* Boolean query values are conventionally [true]/[false]; [1]/[0] are accepted for
   clients that use them, case-insensitively and with surrounding whitespace. *)
let bool =
  make ~schema:boolean_schema ~print:string_of_bool ~parse:(fun value ->
      match String.lowercase_ascii (String.trim value) with
      | "true" | "1" -> Ok true
      | "false" | "0" -> Ok false
      | _ -> Error "must be true or false")

let uuid =
  let schema = Openapi_schema_runtime.with_format "uuid" string_schema in
  make ~schema ~print:Fun.id ~parse:(fun value ->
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

let print_date time =
  let year, month, day = Ptime.to_date time in
  Printf.sprintf "%04d-%02d-%02d" year month day

let date =
  let schema = Openapi_schema_runtime.with_format "date" string_schema in
  make ~schema ~print:print_date ~parse:(fun value ->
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

let parse_date_time value =
  match Ptime.of_rfc3339 value with
  | Ok (time, _, _) -> Ok time
  | Error _ -> Error "is not an RFC 3339 timestamp"

(* The fewest fractional digits that keep the instant exact; Ptime's resolution is the
   picosecond, so twelve always are. *)
let print_date_time time =
  let render frac_s = Ptime.to_rfc3339 ~frac_s ~tz_offset_s:0 time in
  let exact text =
    match parse_date_time text with
    | Ok parsed -> Ptime.equal parsed time
    | Error _ -> false
  in
  match List.find_opt (fun frac_s -> exact (render frac_s)) [ 0; 3; 6; 9 ] with
  | Some frac_s -> render frac_s
  | None -> render 12

let date_time =
  let schema = Openapi_schema_runtime.with_format "date-time" string_schema in
  make ~schema ~print:print_date_time ~parse:parse_date_time

let enumeration ~print values =
  let named = List.map (fun value -> (print value, value)) values in
  let names = List.map fst named in
  if List.length (List.sort_uniq String.compare names) <> List.length names then
    invalid_arg "Scalar_codec.enumeration: two values print the same name";
  let schema =
    `Assoc
      [
        ("type", `String "string");
        ("enum", `List (List.map (fun name -> `String name) names));
      ]
  in
  make ~schema ~print ~parse:(fun value ->
      match List.assoc_opt value named with
      | Some value -> Ok value
      | None -> Error "is invalid")

(* [or_else left right] accepts either wire form, documenting both as an [anyOf], and
   prints the left one. *)
let or_else left right =
  {
    schema = `Assoc [ ("anyOf", `List [ left.schema; right.schema ]) ];
    parse =
      (fun value ->
        match left.parse value with Ok _ as ok -> ok | Error _ -> right.parse value);
    print = left.print;
  }
