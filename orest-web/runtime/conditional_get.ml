open Lwt.Syntax

let etag_of_body body = "\"" ^ Digest.to_hex (Digest.string body) ^ "\""

(* The opaque part of a tag, for the weak comparison [If-None-Match] uses: without a
   [W/] prefix, and without the [-gzip] marker Compression adds inside the quotes. *)
let opaque tag =
  let tag = String.trim tag in
  let tag =
    if String.starts_with ~prefix:"W/" tag then String.sub tag 2 (String.length tag - 2)
    else tag
  in
  let suffix = "-gzip\"" in
  if String.ends_with ~suffix tag then
    String.sub tag 0 (String.length tag - String.length suffix) ^ "\""
  else tag

let matches ~if_none_match tag =
  let wanted = opaque tag in
  String.split_on_char ',' if_none_match
  |> List.exists (fun candidate ->
      let candidate = String.trim candidate in
      String.equal candidate "*" || String.equal (opaque candidate) wanted)

(* The headers a 304 repeats from the 200 it stands for (RFC 9110 §15.4.5). *)
let kept_on_not_modified =
  [ "cache-control"; "content-location"; "date"; "etag"; "expires"; "vary" ]

let not_modified (response : Http.response) =
  let headers =
    response.headers
    |> List.filter (fun (name, _) ->
        List.mem (String.lowercase_ascii name) kept_on_not_modified)
  in
  Http.empty ~headers `Not_Modified

let middleware handler request =
  let+ response = handler request in
  match Http.meth request with
  | (`GET | `HEAD) when response.Http.status = `OK && not (Http.is_streamed response)
    -> (
      let response, tag =
        match Http.response_header response "ETag" with
        | Some tag -> (response, tag)
        | None ->
            let tag = etag_of_body response.body in
            (Http.set_header response "ETag" tag, tag)
      in
      match Http.header request "If-None-Match" with
      | Some if_none_match when matches ~if_none_match tag -> not_modified response
      | _ -> response)
  | _ -> response
