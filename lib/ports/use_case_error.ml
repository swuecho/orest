type t =
  | Not_found of string
  | Forbidden of string
  | Conflict of string
  | Dependency_failure of App_error.t

let of_dependency = function
  | App_error.Not_found resource -> Not_found resource
  | App_error.Forbidden resource -> Forbidden resource
  | App_error.Conflict resource -> Conflict resource
  | error -> Dependency_failure error

let required ~resource operation =
  Lwt_result.bind operation (function
    | Some value -> Lwt_result.return value
    | None -> Lwt_result.fail (Not_found resource))
