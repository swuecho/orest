module Codec = struct
  type 'a t = { schema : Yojson.Safe.t; parse : string -> ('a, string) result }

  let make ~schema parse = { schema; parse }
  let parse codec = codec.parse
  let string_schema = `Assoc [ ("type", `String "string") ]
  let integer_schema = `Assoc [ ("type", `String "integer") ]
  let string = make ~schema:string_schema Result.ok

  let nonempty_string =
    make ~schema:string_schema (fun value ->
        let value = String.trim value in
        if String.equal value "" then Error "can't be blank" else Ok value)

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
end

type 'a t = {
  metadata : Api_contract.parameter;
  decode : Dream.request -> ('a, App_error.t) result;
}

let metadata descriptor = descriptor.metadata
let decode descriptor = descriptor.decode

let parse ~name codec value =
  codec.Codec.parse value |> Result.map_error (App_error.invalid name)

let descriptor ?description ~required ~location ~name ~schema decode =
  { metadata = { Api_contract.name; location; required; description; schema }; decode }

let path ?description ~name codec =
  descriptor ?description ~required:true ~location:`Path ~name
    ~schema:codec.Codec.schema (fun request ->
      Dream.param request name |> parse ~name codec)

let required_query ?description ~name codec =
  descriptor ?description ~required:true ~location:`Query ~name
    ~schema:codec.Codec.schema (fun request ->
      match Dream.query request name with
      | None -> Error (App_error.invalid name "is required")
      | Some value -> parse ~name codec value)

let optional_query ?description ~name codec =
  descriptor ?description ~required:false ~location:`Query ~name
    ~schema:codec.Codec.schema (fun request ->
      match Dream.query request name with
      | None -> Ok None
      | Some value -> parse ~name codec value |> Result.map Option.some)

let repeated_query ?description ~name codec =
  let schema = `Assoc [ ("type", `String "array"); ("items", codec.Codec.schema) ] in
  descriptor ?description ~required:false ~location:`Query ~name ~schema (fun request ->
      let rec loop parsed = function
        | [] -> Ok (List.rev parsed)
        | value :: rest -> (
            match parse ~name codec value with
            | Ok value -> loop (value :: parsed) rest
            | Error _ as error -> error)
      in
      loop [] (Dream.queries request name))

let required_header ?description ~name codec =
  descriptor ?description ~required:true ~location:`Header ~name
    ~schema:codec.Codec.schema (fun request ->
      match Dream.header request name with
      | None -> Error (App_error.invalid name "is required")
      | Some value -> parse ~name codec value)

let optional_header ?description ~name codec =
  descriptor ?description ~required:false ~location:`Header ~name
    ~schema:codec.Codec.schema (fun request ->
      match Dream.header request name with
      | None -> Ok None
      | Some value -> parse ~name codec value |> Result.map Option.some)
