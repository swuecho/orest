module Endpoint = Realworld_endpoint

let routes (service : Realworld_user_service.t) =
  let login =
    Endpoint.decode Realworld_user_dto.login_request_of_yojson
    @@ fun body ->
    Endpoint.validate
      (Realworld_user_validation.credentials
         ~email:body.user.email ~password:body.user.password)
    @@ fun credentials request ->
    Endpoint.respond request
      (fun (user, token) -> Realworld_user_dto.response user token)
      (service.login credentials)
  in
  let register =
    Endpoint.decode Realworld_user_dto.registration_request_of_yojson
    @@ fun body ->
    Endpoint.validate
      (Realworld_user_validation.registration ~email:body.user.email
         ~username:body.user.username ~password:body.user.password)
    @@ fun registration request ->
    Endpoint.respond request ~status:`Created
      (fun (user, token) -> Realworld_user_dto.response user token)
      (service.register registration)
  in
  let current =
    Endpoint.required_user service.authenticate
    @@ fun user request ->
    let token = Option.value ~default:"" (Realworld_http.token request) in
    Http.json (Realworld_user_dto.response user token)
  in
  let update =
    Endpoint.required_user service.authenticate
    @@ fun user ->
    Endpoint.decode Realworld_user_dto.update_request_of_yojson
    @@ fun body ->
    let update = body.user in
    let nullable = function
      | Realworld_user_dto.Absent -> None
      | Realworld_user_dto.Present value -> Some value
    in
    Endpoint.validate
      (Realworld_user_validation.update ~email:update.email
         ~username:update.username ~password:update.password
         ~bio:(nullable update.bio) ~image:(nullable update.image))
    @@ fun command request ->
    Endpoint.respond request
      (fun (user, token) -> Realworld_user_dto.response user token)
      (service.update user.id command)
  in
  [ Dream.post "/api/users/login" login;
    Dream.post "/api/users" register;
    Dream.get "/api/user" current;
    Dream.put "/api/user" update ]
