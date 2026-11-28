let serve ~title ~interface ~port operations =
  let mock = Contract_mock.handler operations in
  let settings = { Server_settings.default with interface; port } in
  Lwt_main.run
    (Server.run ~title ~docs:false ~routes:[ Router.any "/**" mock ] settings [])
