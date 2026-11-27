type 'a t = 'a Api_codec.Response.page = {
  items : 'a list;
  next_cursor : string option;
}

let response ?component codec = Api_codec.Response.page ?component codec

(* ---------- base64url, unpadded (RFC 4648 §5) ---------- *)

let alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"

let base64url input =
  let n = String.length input in
  let out = Buffer.create ((n + 2) / 3 * 4) in
  let byte i = Char.code input.[i] in
  let emit k = Buffer.add_char out alphabet.[k land 63] in
  let rec go i =
    if i + 2 < n then (
      let v = (byte i lsl 16) lor (byte (i + 1) lsl 8) lor byte (i + 2) in
      emit (v lsr 18);
      emit (v lsr 12);
      emit (v lsr 6);
      emit v;
      go (i + 3))
    else if i + 1 < n then (
      let v = (byte i lsl 16) lor (byte (i + 1) lsl 8) in
      emit (v lsr 18);
      emit (v lsr 12);
      emit (v lsr 6))
    else if i < n then (
      let v = byte i lsl 16 in
      emit (v lsr 18);
      emit (v lsr 12))
  in
  go 0;
  Buffer.contents out

let of_base64url input =
  let value c =
    match c with
    | 'A' .. 'Z' -> Some (Char.code c - 65)
    | 'a' .. 'z' -> Some (Char.code c - 71)
    | '0' .. '9' -> Some (Char.code c + 4)
    | '-' -> Some 62
    | '_' -> Some 63
    | _ -> None
  in
  let n = String.length input in
  if n mod 4 = 1 then None
  else
    let out = Buffer.create (n * 3 / 4) in
    let rec go i acc bits =
      if i = n then Some (Buffer.contents out)
      else
        match value input.[i] with
        | None -> None
        | Some v ->
            let acc = (acc lsl 6) lor v and bits = bits + 6 in
            if bits >= 8 then (
              Buffer.add_char out (Char.chr ((acc lsr (bits - 8)) land 255));
              go (i + 1) acc (bits - 8))
            else go (i + 1) acc bits
    in
    go 0 0 0

(* ---------- cursors ---------- *)

type 'key cursor = {
  encode : 'key -> Yojson.Safe.t;
  decode : Yojson.Safe.t -> ('key, string) result;
}

let cursor ~encode ~decode = { encode; decode }

let int_cursor =
  cursor
    ~encode:(fun n -> `Int n)
    ~decode:(function `Int n -> Ok n | _ -> Error "expected an integer key")

let string_cursor =
  cursor
    ~encode:(fun s -> `String s)
    ~decode:(function `String s -> Ok s | _ -> Error "expected a string key")

let token cursor key = base64url (Yojson.Safe.to_string (cursor.encode key))

let read cursor token =
  let invalid = Error "is not a valid cursor" in
  match of_base64url token with
  | None -> invalid
  | Some json -> (
      match Yojson.Safe.from_string json with
      | exception Yojson.Json_error _ -> invalid
      | value -> (
          match cursor.decode value with Ok key -> Ok key | Error _ -> invalid))

(* ---------- requests ---------- *)

type 'key request = { after : 'key option; limit : int }

let query ?(default_limit = 20) ?(max_limit = 100) cursor =
  if default_limit < 1 || default_limit > max_limit then
    invalid_arg "Page.query: default_limit must be between 1 and max_limit";
  let cursor_codec =
    Scalar_codec.make
      ~schema:
        (`Assoc
           [
             ("type", `String "string");
             ( "description",
               `String
                 "The next_cursor of the previous page; absent for the first page." );
           ])
      ~parse:(read cursor) ~print:(token cursor)
  in
  let limit_codec =
    Scalar_codec.make
      ~schema:
        (`Assoc
           [
             ("type", `String "integer");
             ("minimum", `Int 1);
             ("maximum", `Int max_limit);
             ("default", `Int default_limit);
           ])
      ~parse:(fun text ->
        match int_of_string_opt (String.trim text) with
        | Some n when n >= 1 && n <= max_limit -> Ok n
        | Some _ -> Error (Printf.sprintf "must be between 1 and %d" max_limit)
        | None -> Error "must be an integer")
      ~print:string_of_int
  in
  let open Request_decoder.Syntax in
  let+ after =
    Request_decoder.optional_query ~name:"cursor" cursor_codec
    |> Request_decoder.field (fun r -> r.after)
  and+ limit =
    Request_decoder.optional_query ~name:"limit" limit_codec
    |> Request_decoder.default default_limit
    |> Request_decoder.field (fun r -> r.limit)
  in
  { after; limit }

(* ---------- responses ---------- *)

let of_rows cursor ~limit ~key rows =
  let rec take n = function
    | x :: rest when n > 0 -> x :: take (n - 1) rest
    | _ -> []
  in
  let kept = take limit rows in
  let more = List.length rows > limit in
  let next_cursor =
    if more then
      match List.rev kept with
      | last :: _ -> Some (token cursor (key last))
      | [] -> None
    else None
  in
  { items = kept; next_cursor }
