type ('resource, 'error) t = {
  acquire : unit -> ('resource, 'error) result Lwt.t;
  release : 'resource -> unit Lwt.t;
}

let make ~acquire ~release = { acquire; release }

let use resource operation =
  let open Lwt.Syntax in
  let* acquired = resource.acquire () in
  match acquired with
  | Error _ as error -> Lwt.return error
  | Ok value ->
      Lwt.finalize (fun () -> operation value) (fun () -> resource.release value)
