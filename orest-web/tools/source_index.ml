let declarations ~root ~needles =
  let table = Hashtbl.create 256 in
  List.iter
    (fun file ->
      String.split_on_char '\n' (Files.read_file file)
      |> List.iteri (fun index line ->
          List.iter
            (fun needle ->
              match Files.find_substring_from line needle 0 with
              | None -> ()
              | Some at -> (
                  let start = at + String.length needle in
                  let rest = String.sub line start (String.length line - start) in
                  match String.index_opt rest '"' with
                  | None -> ()
                  | Some stop ->
                      let name = String.sub rest 0 stop in
                      if String.length name > 0 && not (Hashtbl.mem table name) then
                        Hashtbl.add table name (Printf.sprintf "%s:%d" file (index + 1))
                  ))
            needles))
    (Files.source_files root);
  fun name -> Option.value (Hashtbl.find_opt table name) ~default:""

let operation_ids ~root = declarations ~root ~needles:[ "~operation_id:\"" ]
