(* Every DTO validator reports each invalid field, not only the first.

   Independent field checks combine with [Validation.Syntax], whose [and+] concatenates
   errors. Each case calls a validator directly (it runs after the codec's declared
   constraints) with several fields invalid at once. *)

open OUnit2
open Orest_api
open Orest_account_web
open Orest_registry_web
open Orest_workspace_web

let long = String.make 4097 'x'

let fields = function
  | Ok _ -> [ "<valid>" ]
  | Error errors -> List.map (fun (error : Validation.error) -> error.field) errors

let test_account _ =
  assert_equal ~printer:(String.concat ",") [ "email"; "password" ]
    (fields
       (Account_controller.validate_login
          { user = { email = "not-an-email"; password = "" } }));
  assert_equal ~printer:(String.concat ",")
    [ "email"; "username"; "password" ]
    (fields
       (Account_controller.validate_registration
          { user = { username = "  "; email = "not-an-email"; password = "short" } }));
  let absent : Account_dto.update_fields_patch =
    {
      email = Json_field.Absent;
      username = Json_field.Absent;
      password = Json_field.Absent;
      bio = Json_field.Absent;
      image = Json_field.Absent;
    }
  in
  assert_equal ~printer:(String.concat ",")
    [ "email"; "username"; "password" ]
    (fields
       (Account_controller.validate_update
          {
            user =
              {
                absent with
                email = Json_field.Value "invalid";
                username = Json_field.Value "";
                password = Json_field.Value "";
              };
          }));
  assert_equal ~printer:(String.concat ",") [ "user" ]
    (fields (Account_controller.validate_update { user = absent }))
    ~msg:"an empty update stops before the field checks"

let test_workspace_tag _ =
  assert_equal ~printer:(String.concat ",") [ "displayName"; "color" ]
    (fields
       (Workspace_controller.validate_tag
          {
            display_name = Some long;
            color = Some long;
            protected = None;
            position = None;
          }))

let test_registry _ =
  assert_equal ~printer:(String.concat ",")
    [ "kind"; "name"; "format"; "description"; "message" ]
    (fields
       (Registry_controller.validate_create
          {
            kind = "nope";
            name = "";
            content = "c";
            format = "nope";
            description = Some long;
            message = Some long;
          }));
  assert_equal ~printer:(String.concat ",") [ "format"; "message" ]
    (fields
       (Registry_controller.validate_save
          { content = "c"; format = "nope"; message = Some long; base_version = None }));
  assert_equal ~printer:(String.concat ",")
    [ "description"; "visibility"; "status" ]
    (fields
       (Registry_controller.validate_update
          { description = Some long; visibility = Some "nope"; status = Some "nope" }));
  assert_equal ~printer:(String.concat ",") [ "body"; "version" ]
    (fields
       (Registry_dto.validate_create_comment
          { body = ""; version = Some 0; parent_id = None }))

let () =
  run_test_tt_main
    ("dto validation"
    >::: [
           "account" >:: test_account;
           "workspace tag" >:: test_workspace_tag;
           "registry" >:: test_registry;
         ])
