type t = string * string * (string list -> int)

let with_options ?anonymous name options arguments run =
  let anonymous =
    match anonymous with
    | Some anonymous -> anonymous
    | None -> fun argument -> raise (Arg.Bad ("unexpected argument " ^ argument))
  in
  match
    Arg.parse_argv ~current:(ref 0)
      (Array.of_list (name :: arguments))
      options anonymous (name ^ " [options]")
  with
  | () -> run ()
  | exception Arg.Bad message ->
      prerr_string message;
      2
  | exception Arg.Help message ->
      print_string message;
      0

let all steps = List.fold_left (fun status step -> max status (step ())) 0 steps

let usage program commands =
  Printf.eprintf "usage: %s <command> [options]\n\n" (Filename.basename program);
  List.iter
    (fun (name, summary, _) -> Printf.eprintf "  %-13s %s\n" name summary)
    commands;
  2

let dispatch ?(argv = Sys.argv) commands =
  match Array.to_list argv with
  | program :: name :: arguments -> (
      match
        List.find_opt (fun (candidate, _, _) -> String.equal candidate name) commands
      with
      | Some (_, _, run) -> run arguments
      | None -> usage program commands)
  | [ program ] -> usage program commands
  | [] -> usage "tool" commands
