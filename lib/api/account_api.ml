(* The account wire contract: registration, login, and the current user, implemented
   in [Account_controller]. The paths ([POST /api/users], [POST /api/users/login],
   [GET|PUT /api/user]) and operation ids are historical, so existing clients keep
   working. *)

module Api = Spec.Scope (struct
  include Spec.Defaults

  let tags = [ "Account" ]
  let scope route = Route.scope Route.(root / "api") route
end)

let user_response ?status description =
  Response.json ?status ~description Account_dto.response_codec

(* Login is public (no Authorization header) yet answers 401 on invalid credentials,
   so it keeps 401 from the default error catalogue while omitting 403. *)
let login_policy =
  let error_responses =
    Error_policy.error_responses (Error_policy.make ())
    |> List.filter (fun (response : Response.t) ->
        not (String.equal response.status "403"))
  in
  Error_policy.make ~error_responses ()

let login_user () =
  Api.post ~summary:"Log in" ~operation_id:"loginUser" ~policy:login_policy
    ~body:Account_dto.login_request_codec
    ~response:(user_response "Authenticated user")
    Route.(root / "users" / "login")

let register_user () =
  Api.post ~summary:"Register a user" ~operation_id:"registerUser"
    ~body:Account_dto.registration_request_codec
    ~response:(user_response ~status:`Created "Registered user")
    Route.(root / "users")

let get_current_user () =
  Api.get ~summary:"Get the current user" ~operation_id:"getCurrentUser"
    ~response:(user_response "Current user")
    ~security:Api_security.bearer.required
    Route.(root / "user")

let update_current_user () =
  Api.put ~summary:"Update the current user" ~operation_id:"updateCurrentUser"
    ~body:Account_dto.update_request_codec
    ~response:(user_response "Updated user")
    ~security:Api_security.bearer.required
    Route.(root / "user")
