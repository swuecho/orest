open Lwt.Syntax

(* [gzip;q=0] refuses it, and [*] accepts any coding not named. *)
let accepts_gzip accept_encoding =
  let codings =
    String.split_on_char ',' accept_encoding
    |> List.map (fun coding ->
        match String.split_on_char ';' coding with
        | [] -> ("", 1.)
        | name :: params ->
            let q =
              List.find_map
                (fun param ->
                  match String.split_on_char '=' (String.trim param) with
                  | [ name; value ]
                    when String.equal (String.lowercase_ascii (String.trim name)) "q" ->
                      float_of_string_opt (String.trim value)
                  | _ -> None)
                params
            in
            (String.lowercase_ascii (String.trim name), Option.value q ~default:1.))
  in
  match List.assoc_opt "gzip" codings with
  | Some q -> q > 0.
  | None -> ( match List.assoc_opt "*" codings with Some q -> q > 0. | None -> false)

let compressible content_type =
  let media =
    String.lowercase_ascii
      (String.trim (List.hd (String.split_on_char ';' content_type)))
  in
  String.starts_with ~prefix:"text/" media
  && not (String.equal media "text/event-stream")
  || List.mem media
       [
         "application/json";
         "application/javascript";
         "application/xml";
         "application/problem+json";
         "image/svg+xml";
       ]
  || String.ends_with ~suffix:"+json" media
  || String.ends_with ~suffix:"+xml" media

let gzip input =
  let i = De.bigstring_create De.io_buffer_size in
  let o = De.bigstring_create De.io_buffer_size in
  let w = De.Lz77.make_window ~bits:15 in
  let q = De.Queue.create 0x1000 in
  let output = Buffer.create (String.length input / 2) in
  let position = ref 0 in
  let refill buffer =
    let length = min (String.length input - !position) De.io_buffer_size in
    for k = 0 to length - 1 do
      Bigarray.Array1.unsafe_set buffer k (String.unsafe_get input (!position + k))
    done;
    position := !position + length;
    length
  in
  let flush buffer length =
    for k = 0 to length - 1 do
      Buffer.add_char output (Bigarray.Array1.unsafe_get buffer k)
    done
  in
  (* The header's modification time is optional; zero says there is none (RFC 1952),
     which also keeps equal bodies byte-identical. *)
  let cfg = Gz.Higher.configuration Gz.Unix (fun () -> 0l) in
  Gz.Higher.compress ~level:6 ~w ~q ~refill ~flush () cfg i o;
  Buffer.contents output

let add_vary response =
  let has_accept_encoding =
    Dream.headers response "Vary"
    |> List.exists (fun value ->
        String.split_on_char ',' value
        |> List.exists (fun v ->
            String.equal "accept-encoding" (String.lowercase_ascii (String.trim v))))
  in
  if not has_accept_encoding then Dream.add_header response "Vary" "Accept-Encoding"

(* A strong tag gets the suffix inside its quotes; a weak tag already says the bytes may
   differ, so it is left as it is. *)
let gzip_etag tag =
  if String.length tag >= 2 && tag.[0] = '"' && tag.[String.length tag - 1] = '"' then
    String.sub tag 0 (String.length tag - 1) ^ "-gzip\""
  else tag

let middleware ?(min_bytes = 1024) handler request =
  let* response = handler request in
  (* A 304 from [Conditional_get] drops [Content-Type], but RFC 9110 §15.4.5 requires
     keeping the same [Vary] header that a 200 would carry. *)
  if Dream.status response = `Not_Modified then (
    add_vary response;
    Lwt.return response)
  else
    let content_type =
      Option.value (Dream.header response "Content-Type") ~default:""
    in
    if
      Dream_adapter.streamed response
      || Option.is_some (Dream.header response "Content-Encoding")
      || not (compressible content_type)
    then Lwt.return response
    else (
      add_vary response;
      let accepted =
        match Dream.header request "Accept-Encoding" with
        | Some value -> accepts_gzip value
        | None -> false
      in
      if (not accepted) || Dream.method_ request = `HEAD then Lwt.return response
      else
        match Dream.status response with
        | `No_Content | `Not_Modified -> Lwt.return response
        | _ ->
            let+ body = Dream.body response in
            if String.length body < min_bytes then response
            else
              let compressed = gzip body in
              if String.length compressed >= String.length body then response
              else (
                Dream.set_body response compressed;
                Dream.set_header response "Content-Encoding" "gzip";
                Option.iter
                  (fun tag -> Dream.set_header response "ETag" (gzip_etag tag))
                  (Dream.header response "ETag");
                response))
