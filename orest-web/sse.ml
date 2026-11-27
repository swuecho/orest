type 'a event = {
  data : 'a;
  name : string option;
  id : string option;
  retry : int option;
}

let event ?name ?id ?retry data = { data; name; id; retry }

type !'a t = { produce : ('a event -> unit Lwt.t) -> unit Lwt.t }

let make produce = { produce }
let of_list events = make (fun send -> Lwt_list.iter_s send events)

(* A field value ends at a line break (LF or CR), so [name] and [id] keep only what
   precedes one; [data] is split into a line each. *)
let first_line value =
  let stop =
    match (String.index_opt value '\n', String.index_opt value '\r') with
    | Some a, Some b -> Some (min a b)
    | Some i, None | None, Some i -> Some i
    | None, None -> None
  in
  match stop with Some i -> String.sub value 0 i | None -> value

let format encode event =
  let buffer = Buffer.create 64 in
  let field name value =
    Buffer.add_string buffer name;
    Buffer.add_string buffer ": ";
    Buffer.add_string buffer value;
    Buffer.add_char buffer '\n'
  in
  Option.iter (fun name -> field "event" (first_line name)) event.name;
  Option.iter (fun id -> field "id" (first_line id)) event.id;
  Option.iter (fun retry -> field "retry" (string_of_int retry)) event.retry;
  String.split_on_char '\n' (encode event.data)
  |> List.iter (fun line ->
      field "data"
        (if String.ends_with ~suffix:"\r" line then
           String.sub line 0 (String.length line - 1)
         else line));
  Buffer.add_char buffer '\n';
  Buffer.contents buffer

let keep_alive = ": keep-alive\n\n"

let split_lines body =
  let n = String.length body in
  let rec go start i acc =
    if i >= n then List.rev (String.sub body start (n - start) :: acc)
    else
      match body.[i] with
      | '\n' -> go (i + 1) (i + 1) (String.sub body start (i - start) :: acc)
      | '\r' ->
          let next = if i + 1 < n && body.[i + 1] = '\n' then i + 2 else i + 1 in
          go next next (String.sub body start (i - start) :: acc)
      | _ -> go start (i + 1) acc
  in
  go 0 0 []

(* The event stream interpretation of the HTML standard: lines end at LF, CR, or CRLF;
   a blank line dispatches; [:] starts a comment; a field's value drops one leading
   space. *)
let parse body =
  let lines = split_lines body in
  let empty = ([], None, None, None) in
  let dispatch (data, name, id, retry) events =
    match data with
    | [] -> events
    | lines -> { data = String.concat "\n" (List.rev lines); name; id; retry } :: events
  in
  let rec go lines ((data, name, id, retry) as current) events =
    match lines with
    | [] -> List.rev (dispatch current events)
    | "" :: rest -> go rest empty (dispatch current events)
    | line :: rest when String.starts_with ~prefix:":" line -> go rest current events
    | line :: rest ->
        let field, value =
          match String.index_opt line ':' with
          | None -> (line, "")
          | Some i ->
              let value = String.sub line (i + 1) (String.length line - i - 1) in
              ( String.sub line 0 i,
                if String.starts_with ~prefix:" " value then
                  String.sub value 1 (String.length value - 1)
                else value )
        in
        let current =
          match field with
          | "data" -> (value :: data, name, id, retry)
          | "event" -> (data, Some value, id, retry)
          | "id" -> (data, name, Some value, retry)
          | "retry" -> (
              match int_of_string_opt value with
              | Some ms -> (data, name, id, Some ms)
              | None -> current)
          | _ -> current
        in
        go rest current events
  in
  go lines empty []

module Internal = struct
  let run stream send = stream.produce send
end
