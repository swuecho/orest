(* Endpoint conventions that keep the contract readable.

   The framework already rejects duplicate routes and operation ids. This check adds the
   conventions that are not type errors but make the endpoint surface harder to read: an
   operation id that is not lowerCamelCase, an operation with no tag or summary, and a
   [~summary] that merely repeats the summary the framework derives from the operation id.
   The last one is checked in the source, because the derived and the explicit summary are
   indistinguishable once they reach the contract. *)

let humanize operation_id =
  let buffer = Buffer.create (String.length operation_id + 8) in
  String.iteri
    (fun index character ->
      match character with
      | 'A' .. 'Z' ->
          if index > 0 then Buffer.add_char buffer ' ';
          Buffer.add_char buffer (Char.lowercase_ascii character)
      | character -> Buffer.add_char buffer character)
    operation_id;
  let text = Buffer.contents buffer in
  if String.length text = 0 then text
  else
    String.make 1 (Char.uppercase_ascii text.[0])
    ^ String.sub text 1 (String.length text - 1)

let is_lower_camel value =
  String.length value > 0
  && (match value.[0] with 'a' .. 'z' -> true | _ -> false)
  && String.for_all
       (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' -> true | _ -> false)
       value

let read_file path =
  let channel = open_in_bin path in
  Fun.protect
    ~finally:(fun () -> close_in channel)
    (fun () -> really_input_string channel (in_channel_length channel))

let find_substring_from haystack needle from =
  let length = String.length haystack and width = String.length needle in
  let rec loop index =
    if index + width > length then None
    else if String.sub haystack index width = needle then Some index
    else loop (index + 1)
  in
  loop from

let rec source_files directory =
  match Sys.readdir directory with
  | exception Sys_error _ -> []
  | entries ->
      Array.fold_left
        (fun files name ->
          if
            String.starts_with ~prefix:"_build" name
            || name = "node_modules" || name = ".git"
            || (String.length name > 0 && name.[0] = '.')
          then files
          else
            let path = Filename.concat directory name in
            if Sys.is_directory path then
              if Filename.basename path = "test" then files
              else source_files path @ files
            else if Filename.check_suffix name ".ml" then path :: files
            else files)
        [] entries

type token = { summary : string option; operation : string; position : int }

(* Collect the [~summary] and [~operation_id] literals with their offsets, so each
   explicit summary can be paired with the operation it belongs to. Endpoint builders
   write [~summary] before [~operation_id], which is what the pairing relies on. *)
let tokens text =
  let found = ref [] in
  let scan needle make =
    let start = ref 0 in
    let rec loop () =
      match find_substring_from text needle !start with
      | None -> ()
      | Some at ->
          let value_start = at + String.length needle in
          (match String.index_from_opt text value_start '"' with
          | None -> ()
          | Some stop ->
              found :=
                make (String.sub text value_start (stop - value_start)) at :: !found);
          start := value_start;
          loop ()
    in
    loop ()
  in
  scan "~summary:\"" (fun value at ->
      { summary = Some value; operation = ""; position = at });
  scan "~operation_id:\"" (fun value at ->
      { summary = None; operation = value; position = at });
  List.sort (fun left right -> compare left.position right.position) !found

(* A module's suffix says which layer it belongs to, so the tree stays greppable and the
   module map groups predictably. The source scan already excludes test directories. *)
let layer_of_suffix suffix =
  match suffix with
  | "controller" | "dto" -> Some "lib/web"
  | "repository" -> Some "lib/infrastructure"
  | "port" -> Some "lib/ports"
  | _ -> None

let layer_violations root =
  let problems = ref [] in
  List.iter
    (fun file ->
      let name = Filename.basename file in
      List.iter
        (fun suffix ->
          if Filename.check_suffix name ("_" ^ suffix ^ ".ml") then
            match layer_of_suffix suffix with
            | Some expected when not (String.starts_with ~prefix:expected file) ->
                problems :=
                  Printf.sprintf "%s: a %s module belongs under %s/" file suffix
                    expected
                  :: !problems
            | _ -> ())
        [ "controller"; "dto"; "repository"; "port" ])
    (source_files root);
  List.rev !problems

let redundant_summaries root =
  let problems = ref [] in
  List.iter
    (fun file ->
      let pending = ref None in
      List.iter
        (fun token ->
          match (token.summary, !pending) with
          | Some summary, _ -> pending := Some summary
          | None, Some summary ->
              if String.equal summary (humanize token.operation) then
                problems :=
                  Printf.sprintf
                    "%s: ~summary:%S on %s repeats the derived summary; omit the \
                     argument"
                    file summary token.operation
                  :: !problems;
              pending := None
          | None, None -> ())
        (tokens (read_file file)))
    (source_files root);
  List.rev !problems

let () =
  let config = Harness.config ~env:[ ("PUBLIC_API_URL", "http://localhost:8080") ] () in
  let operations =
    App.endpoints ~runtime:(Harness.runtime ~config ()) (Fake_ports.create ())
    |> Endpoint.contracts
  in
  let problems = ref [] in
  let add message = problems := message :: !problems in
  List.iter
    (fun (operation : Api_contract.operation) ->
      if not (is_lower_camel operation.operation_id) then
        add
          (Printf.sprintf "%s: operation id is not lowerCamelCase"
             operation.operation_id);
      if operation.tags = [] then
        add (Printf.sprintf "%s: no tag" operation.operation_id);
      if String.trim operation.summary = "" then
        add (Printf.sprintf "%s: empty summary" operation.operation_id))
    operations;
  List.iter add (redundant_summaries "lib");
  List.iter add (layer_violations "lib");
  match List.rev !problems with
  | [] ->
      Printf.printf "endpoint conventions hold (%d operations)\n"
        (List.length operations)
  | problems ->
      List.iter (fun message -> Printf.eprintf "%s\n" message) problems;
      Printf.eprintf "%d endpoint convention(s) violated\n" (List.length problems);
      exit 1
