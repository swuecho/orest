let run ~start ~commit ~rollback operation =
  let open Lwt.Syntax in
  let* started = start () in
  match started with
  | Error _ as error -> Lwt.return error
  | Ok () ->
      let committed = ref false in
      let cleanup_error = ref None in
      let* result =
        Lwt.finalize
          (fun () ->
            let* result = operation () in
            match result with
            | Error _ as error -> Lwt.return error
            | Ok value -> (
                let+ result = commit () in
                match result with
                | Error error -> Error error
                | Ok () ->
                    committed := true;
                    Ok value))
          (fun () ->
            if !committed then Lwt.return_unit
            else
              let+ result = rollback () in
              match result with
              | Ok () -> ()
              | Error error -> cleanup_error := Some error)
      in
      Lwt.return
        (match !cleanup_error with None -> result | Some error -> Error error)
