(* HTML form bodies, parsed and encoded without an HTTP server: the URL-encoded
   serializer of the WHATWG URL standard and RFC 7578 multipart/form-data. *)

type file = { name : string; filename : string; content_type : string; data : string }
type t = { fields : (string * string) list; files : file list }

let empty = { fields = []; files = [] }
let field form name = List.assoc_opt name form.fields

let fields form name =
  List.filter_map
    (fun (key, value) -> if String.equal key name then Some value else None)
    form.fields

let files form name =
  List.filter
    (fun (file : file) ->
      String.equal file.name name && not (String.equal file.filename ""))
    form.files

let file form name = List.nth_opt (files form name) 0

let required_field ~name form =
  match field form name with
  | Some value -> Validation.valid value
  | None -> Validation.invalid name "is required"

let parse_field ~name codec form =
  match field form name with
  | None -> Validation.invalid name "is required"
  | Some value ->
      Scalar_codec.parse codec value
      |> Result.map_error (fun msg -> [ { Validation.field = name; message = msg } ])

let parse_optional_field ~name codec form =
  match field form name with
  | None -> Validation.valid None
  | Some value ->
      Scalar_codec.parse codec value
      |> Result.map Option.some
      |> Result.map_error (fun msg -> [ { Validation.field = name; message = msg } ])

let urlencoded = "application/x-www-form-urlencoded"
let multipart = "multipart/form-data"
let ( let* ) = Result.bind

(* ---- application/x-www-form-urlencoded ---- *)

let hex_value = function
  | '0' .. '9' as digit -> Some (Char.code digit - Char.code '0')
  | 'a' .. 'f' as digit -> Some (Char.code digit - Char.code 'a' + 10)
  | 'A' .. 'F' as digit -> Some (Char.code digit - Char.code 'A' + 10)
  | _ -> None

let form_decode text =
  let length = String.length text in
  let buffer = Buffer.create length in
  let rec loop index =
    if index >= length then Ok (Buffer.contents buffer)
    else
      match text.[index] with
      | '+' ->
          Buffer.add_char buffer ' ';
          loop (index + 1)
      | '%' -> (
          let digit offset =
            if index + offset < length then hex_value text.[index + offset] else None
          in
          match (digit 1, digit 2) with
          | Some high, Some low ->
              Buffer.add_char buffer (Char.chr ((high * 16) + low));
              loop (index + 3)
          | _ -> Error (Printf.sprintf "invalid percent-encoding in %S" text))
      | character ->
          Buffer.add_char buffer character;
          loop (index + 1)
  in
  loop 0

let parse_urlencoded body =
  let parse_pair pair =
    match String.index_opt pair '=' with
    | None ->
        let* name = form_decode pair in
        Ok (name, "")
    | Some index ->
        let* name = form_decode (String.sub pair 0 index) in
        let* value =
          form_decode (String.sub pair (index + 1) (String.length pair - index - 1))
        in
        Ok (name, value)
  in
  let* fields =
    String.split_on_char '&' body
    |> List.filter (fun pair -> not (String.equal pair ""))
    |> List.fold_left
         (fun fields pair ->
           let* fields = fields in
           let* field = parse_pair pair in
           Ok (field :: fields))
         (Ok [])
  in
  Ok { fields = List.rev fields; files = [] }

(* The WHATWG serializer leaves alphanumerics and [*-._] alone and sends a space as
   [+]. *)
let form_encode text =
  let buffer = Buffer.create (String.length text) in
  String.iter
    (function
      | ('A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '*' | '-' | '.' | '_') as character ->
          Buffer.add_char buffer character
      | ' ' -> Buffer.add_char buffer '+'
      | character ->
          Buffer.add_string buffer (Printf.sprintf "%%%02X" (Char.code character)))
    text;
  Buffer.contents buffer

(* ---- Header values with parameters: [type; name="value"; other=token] ---- *)

let is_space character = character = ' ' || character = '\t'

(* A quoted string starting after its opening quote. A backslash escapes a quote or a
   backslash; before anything else it is literal, because a browser sending a Windows
   path does not escape it. Returns the value and the index after the closing quote. *)
let quoted_string text start =
  let length = String.length text in
  let buffer = Buffer.create 16 in
  let rec loop index =
    if index >= length then Error "unterminated quoted string"
    else
      match text.[index] with
      | '"' -> Ok (Buffer.contents buffer, index + 1)
      | '\\'
        when index + 1 < length && (text.[index + 1] = '"' || text.[index + 1] = '\\')
        ->
          Buffer.add_char buffer text.[index + 1];
          loop (index + 2)
      | character ->
          Buffer.add_char buffer character;
          loop (index + 1)
  in
  loop start

(* [media; name=value; ...] with lower-cased names. A parameter without [=] is
   ignored, as RFC 9110 parsers commonly do. *)
let header_value text =
  let length = String.length text in
  let rec skip index =
    if index < length && (is_space text.[index] || text.[index] = ';') then
      skip (index + 1)
    else index
  in
  let rec until stop index =
    if index < length && not (stop text.[index]) then until stop (index + 1) else index
  in
  let kind_end = until (fun character -> character = ';') 0 in
  let kind = String.lowercase_ascii (String.trim (String.sub text 0 kind_end)) in
  let rec parameters index acc =
    let index = skip index in
    if index >= length then Ok (List.rev acc)
    else
      let name_end =
        until (fun character -> character = '=' || character = ';') index
      in
      let name =
        String.lowercase_ascii (String.trim (String.sub text index (name_end - index)))
      in
      if name_end >= length || text.[name_end] = ';' then parameters name_end acc
      else
        let value_start = skip_spaces (name_end + 1) in
        if value_start < length && text.[value_start] = '"' then
          let* value, next = quoted_string text (value_start + 1) in
          parameters next ((name, value) :: acc)
        else
          let value_end = until (fun character -> character = ';') value_start in
          let value =
            String.trim (String.sub text value_start (value_end - value_start))
          in
          parameters value_end ((name, value) :: acc)
  and skip_spaces index =
    if index < length && is_space text.[index] then skip_spaces (index + 1) else index
  in
  let* parameters = parameters kind_end [] in
  Ok (kind, parameters)

let multipart_boundary content_type =
  match header_value content_type with
  | Ok (kind, parameters) when String.equal kind multipart -> (
      match List.assoc_opt "boundary" parameters with
      | Some "" | None -> None
      | Some boundary -> Some boundary)
  | Ok _ | Error _ -> None

(* ---- multipart/form-data ---- *)

(* The first index at or after [start] where [pattern] occurs in [text]. *)
let find text ~pattern start =
  let length = String.length text and size = String.length pattern in
  let first = pattern.[0] in
  let rec matches_at index offset =
    offset >= size
    || (text.[index + offset] = pattern.[offset] && matches_at index (offset + 1))
  in
  let rec search index =
    if index + size > length then None
    else
      match String.index_from_opt text index first with
      | None -> None
      | Some index ->
          if index + size > length then None
          else if matches_at index 1 then Some index
          else search (index + 1)
  in
  search start

let header_lines block =
  String.split_on_char '\n' block
  |> List.filter_map (fun line ->
      let line =
        if String.ends_with ~suffix:"\r" line then
          String.sub line 0 (String.length line - 1)
        else line
      in
      match String.index_opt line ':' with
      | None -> None
      | Some index ->
          Some
            ( String.lowercase_ascii (String.trim (String.sub line 0 index)),
              String.trim (String.sub line (index + 1) (String.length line - index - 1))
            ))

let part ~headers ~data (form : t) =
  let* disposition =
    match List.assoc_opt "content-disposition" headers with
    | Some value -> header_value value
    | None -> Error "multipart part has no Content-Disposition"
  in
  match disposition with
  | "form-data", parameters -> (
      match List.assoc_opt "name" parameters with
      | None -> Error "multipart part has no name"
      | Some name -> (
          match List.assoc_opt "filename" parameters with
          | None -> Ok { form with fields = (name, data) :: form.fields }
          | Some filename ->
              let content_type =
                Option.value
                  (List.assoc_opt "content-type" headers)
                  ~default:"application/octet-stream"
              in
              Ok
                {
                  form with
                  files = { name; filename; content_type; data } :: form.files;
                }))
  | kind, _ -> Error (Printf.sprintf "multipart part is %S, not form-data" kind)

(* RFC 2046 §5.1.1: a delimiter is CRLF, two dashes, and the boundary; the first may
   start the body without the CRLF. After a delimiter come optional transport padding
   and CRLF, or two dashes for the close delimiter. *)
let parse_multipart ~boundary body =
  if String.equal boundary "" then Error "multipart boundary is empty"
  else
    let dash_boundary = "--" ^ boundary in
    let delimiter = "\r\n" ^ dash_boundary in
    let length = String.length body in
    let rec after_delimiter index form =
      if index + 1 < length && body.[index] = '-' && body.[index + 1] = '-' then
        Ok { fields = List.rev form.fields; files = List.rev form.files }
      else
        let rec padding index =
          if index < length && is_space body.[index] then padding (index + 1) else index
        in
        let index = padding index in
        if index + 1 < length && body.[index] = '\r' && body.[index + 1] = '\n' then
          next_part (index + 2) form
        else Error "malformed multipart delimiter line"
    and next_part start form =
      match find body ~pattern:delimiter start with
      | None -> Error "multipart body has no closing delimiter"
      | Some stop ->
          let* headers, data_start =
            if start + 1 < stop && body.[start] = '\r' && body.[start + 1] = '\n' then
              Ok ("", start + 2)
            else
              match find body ~pattern:"\r\n\r\n" start with
              | Some blank when blank + 4 <= stop ->
                  Ok (String.sub body start (blank - start), blank + 4)
              | Some _ | None ->
                  Error "multipart part has no blank line after its headers"
          in
          let* form =
            part ~headers:(header_lines headers)
              ~data:(String.sub body data_start (stop - data_start))
              form
          in
          after_delimiter (stop + String.length delimiter) form
    in
    let first =
      if String.starts_with ~prefix:dash_boundary body then Some 0
      else find body ~pattern:delimiter 0 |> Option.map (fun index -> index + 2)
    in
    match first with
    | None -> Error "multipart body has no delimiter"
    | Some index -> after_delimiter (index + String.length dash_boundary) empty

(* A quoted parameter value: quote and backslash are escaped, and CR and LF are sent
   percent-encoded, as the HTML standard has browsers do. *)
let quote value =
  let buffer = Buffer.create (String.length value + 2) in
  Buffer.add_char buffer '"';
  String.iter
    (function
      | ('"' | '\\') as character ->
          Buffer.add_char buffer '\\';
          Buffer.add_char buffer character
      | '\r' -> Buffer.add_string buffer "%0D"
      | '\n' -> Buffer.add_string buffer "%0A"
      | character -> Buffer.add_char buffer character)
    value;
  Buffer.add_char buffer '"';
  Buffer.contents buffer

let boundary_alphabet = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"

let generated_boundary state =
  "orest-form-"
  ^ String.init 24 (fun _ ->
      boundary_alphabet.[Random.State.int state (String.length boundary_alphabet)])

let occurs_in form boundary =
  let pattern = "--" ^ boundary in
  let contains text = Option.is_some (find text ~pattern 0) in
  List.exists (fun (name, value) -> contains name || contains value) form.fields
  || List.exists
       (fun file -> contains file.name || contains file.filename || contains file.data)
       form.files

let rec fresh_boundary state form =
  let boundary = generated_boundary state in
  if occurs_in form boundary then fresh_boundary state form else boundary

let token_safe text =
  String.for_all
    (function
      | 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '-' | '_' | '.' -> true | _ -> false)
    text

let encode ?boundary form =
  match form.files with
  | [] ->
      ( urlencoded,
        String.concat "&"
          (List.map
             (fun (name, value) -> form_encode name ^ "=" ^ form_encode value)
             form.fields) )
  | files ->
      let boundary =
        match boundary with
        | Some boundary -> boundary
        | None -> fresh_boundary (Random.State.make_self_init ()) form
      in
      let buffer = Buffer.create 1024 in
      let add = Buffer.add_string buffer in
      List.iter
        (fun (name, value) ->
          add ("--" ^ boundary ^ "\r\n");
          add ("Content-Disposition: form-data; name=" ^ quote name ^ "\r\n\r\n");
          add value;
          add "\r\n")
        form.fields;
      List.iter
        (fun file ->
          add ("--" ^ boundary ^ "\r\n");
          add
            ("Content-Disposition: form-data; name=" ^ quote file.name ^ "; filename="
           ^ quote file.filename ^ "\r\n");
          add ("Content-Type: " ^ file.content_type ^ "\r\n\r\n");
          add file.data;
          add "\r\n")
        files;
      add ("--" ^ boundary ^ "--\r\n");
      let parameter = if token_safe boundary then boundary else quote boundary in
      (multipart ^ "; boundary=" ^ parameter, Buffer.contents buffer)
