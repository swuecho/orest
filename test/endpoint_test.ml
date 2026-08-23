let name_of_yojson = function
  | `Assoc fields ->
      (match List.assoc_opt "name" fields with
       | Some (`String name) -> Ok name
       | _ -> Error "name must be a string")
  | _ -> Error "expected an object"

let validate_name name =
  let name = String.trim name in
  if name = "" then Validation.invalid "name" "can't be blank"
  else Validation.valid name

let run body =
  Dream.request body
  |> Realworld_endpoint.decode_and_validate_body name_of_yojson validate_name
  |> Lwt_main.run

let () =
  match run "{" with
  | Error (App_error.Invalid_request _) -> ()
  | _ -> assert false

let () =
  match run {|{"name":"   "}|} with
  | Error (App_error.Invalid_input errors) ->
      assert
        (errors
         = [ { Validation.field = "name"; message = "can't be blank" } ])
  | _ -> assert false

let () =
  assert (run {|{"name":" Alice "}|} = Ok "Alice")
