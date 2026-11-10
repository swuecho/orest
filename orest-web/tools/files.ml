let read_file path =
  let channel = open_in_bin path in
  Fun.protect
    ~finally:(fun () -> close_in channel)
    (fun () -> really_input_string channel (in_channel_length channel))

let write_file path contents =
  let channel = open_out path in
  Fun.protect
    ~finally:(fun () -> close_out channel)
    (fun () -> output_string channel contents)

(* A minimal substring search, so the tools do not depend on a regex library. *)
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
