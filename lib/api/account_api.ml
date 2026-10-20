(* The account wire contract: registration, login, and the current user, implemented
   in [Account_controller]. The paths ([POST /api/users], [POST /api/users/login],
   [GET|PUT /api/user]) and operation ids are historical, so existing clients keep
   working. *)

let user_response ?status description =
  Response.json ?status ~description Account_dto.response_codec

let login_user () =
  Spec.post ~tags:[ "Account" ] ~summary:"Log in" ~operation_id:"loginUser"
    ~body:Account_dto.login_codec
    ~response:(user_response "Authenticated user")
    ~security:Authentication.Security.public
    Route.(root / "api" / "users" / "login")

let register_user () =
  Spec.post ~tags:[ "Account" ] ~summary:"Register a user" ~operation_id:"registerUser"
    ~body:Account_dto.registration_codec
    ~response:(user_response ~status:`Created "Registered user")
    ~security:Authentication.Security.public
    Route.(root / "api" / "users")

let get_current_user () =
  Spec.get ~tags:[ "Account" ] ~summary:"Get the current user"
    ~operation_id:"getCurrentUser"
    ~response:(user_response "Current user")
    ~security:Api_security.bearer.required
    Route.(root / "api" / "user")

let update_current_user () =
  Spec.put ~tags:[ "Account" ] ~summary:"Update the current user"
    ~operation_id:"updateCurrentUser" ~body:Account_dto.update_codec
    ~response:(user_response "Updated user")
    ~security:Api_security.bearer.required
    Route.(root / "api" / "user")
