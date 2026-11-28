(* Endpoint conventions that keep the contract readable.

   The framework already rejects duplicate routes and operation ids. This check adds the
   conventions that are not type errors but make the endpoint surface harder to read: an
   operation id that is not lowerCamelCase, an operation with no tag or summary, and an
   explicit [~summary] that merely repeats the summary the framework derives from the
   operation id. *)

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

(* A module's suffix says which layer it belongs to, so the tree stays greppable and the
   module map groups predictably. [module_layers] pairs a suffix with the directory its
   modules belong under. The source scan already excludes test directories. *)
let layer_violations ~module_layers root =
  let problems = ref [] in
  List.iter
    (fun file ->
      let name = Filename.basename file in
      List.iter
        (fun (suffix, expected) ->
          if
            Filename.check_suffix name ("_" ^ suffix ^ ".ml")
            && not (String.starts_with ~prefix:expected file)
          then
            problems :=
              Printf.sprintf "%s: a %s module belongs under %s/" file suffix expected
              :: !problems)
        module_layers)
    (Files.source_files root);
  List.rev !problems

(* Every violated convention, as one message each; empty when they all hold. *)
let problems ~root ~module_layers operations =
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
        add (Printf.sprintf "%s: empty summary" operation.operation_id)
      else if
        operation.summary_explicit
        && String.equal operation.summary (humanize operation.operation_id)
      then
        add
          (Printf.sprintf
             "%s: ~summary:%S repeats the derived summary; omit the argument"
             operation.operation_id operation.summary))
    operations;
  List.iter add (layer_violations ~module_layers root);
  List.rev !problems
