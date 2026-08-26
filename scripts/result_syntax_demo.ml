let checked name result =
  Printf.printf "Evaluating %s\n%!" name;
  result

let show_result = function
  | Ok value -> Printf.printf "Result: Ok %S\n\n" value
  | Error error -> Printf.printf "Result: Error %S\n\n" error

(** The compiler rewrites:

    let+ value = result in String.uppercase_ascii value

    into a call to the [( let+ )] operator:

    ( let+ ) result (fun value -> String.uppercase_ascii value)

    Opening [Result.Syntax] brings this definition into scope:

    let ( let+ ) result f = Result.map f result

    Substituting that definition gives the final expression:

    Result.map (fun value -> String.uppercase_ascii value) result *)
let let_plus_demo () =
  let open Result.Syntax in
  Printf.printf "1. How let+ is rewritten\n";
  Printf.printf
    "let+ value = result in uppercase value\n\
     -> ( let+ ) result (fun value -> uppercase value)\n\
     -> Result.map (fun value -> uppercase value) result\n\n";
  Printf.printf "Running the let+ form:\n";
  let with_let_plus =
    let+ value = checked "let+ value" (Ok "article") in
    String.uppercase_ascii value
  in
  show_result with_let_plus;
  Printf.printf "Running the Result.map form:\n";
  let with_map =
    Result.map String.uppercase_ascii (checked "map value" (Ok "article"))
  in
  show_result with_map

let let_star_demo () =
  let open Result.Syntax in
  Printf.printf "2. let* sequences operations and stops after an Error\n";
  let result =
    let* title = checked "title" (Error "invalid title") in
    let+ body = checked "body" (Ok "body") in
    title ^ body
  in
  show_result result

let and_plus_demo () =
  let open Result.Syntax in
  Printf.printf "3. How and+ is rewritten\n";
  Printf.printf
    "let+ title = title_result\n\
     and+ body = body_result in combine title body\n\
     -> Result.map\n\
     (fun (title, body) -> combine title body)\n\
     (Result.product title_result body_result)\n\n";
  let result =
    let+ title = checked "title" (Error "invalid title")
    and+ body = checked "body" (Ok "body") in
    title ^ body
  in
  show_result result

let () =
  let_plus_demo ();
  let_star_demo ();
  and_plus_demo ()
