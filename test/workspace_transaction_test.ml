open OUnit2

(* The workspace unit of work composes two repository writes through the transaction
   port, against PostgreSQL. A rollback test runs the real transaction and replaces one
   scoped write with a failing one inside it, so what rolls back is the database's own
   transaction. *)

let repositories (ports : App.ports) : Repository_set.t =
  {
    accounts = ports.accounts;
    entries = ports.entries;
    workspace = ports.workspace;
    api_keys = ports.api_keys;
  }

let service (ports : App.ports) : Workspace_service.t =
  { transaction = ports.transaction; repositories = repositories ports }

let run computation = Lwt_main.run computation
let unwrap = function Ok value -> value | Error _ -> assert_failure "expected success"
let team_slug value = Result.get_ok (Team_slug.parse value)
let project_slug value = Result.get_ok (Project_slug.parse value)

(* Teams and memberships reference a real user. *)
let create_actor (ports : App.ports) =
  let account =
    run
      (ports.accounts.create
         ~email:(Result.get_ok (Email.parse "owner@example.com"))
         ~username:(Result.get_ok (Username.parse "owner"))
         ~password_hash:(Password_hash.of_string "unused"))
    |> unwrap
  in
  account.id

(* The real transaction port, handing the unit of work its scoped repositories with
   [break] applied. *)
let breaking (ports : App.ports) break : App.ports =
  {
    ports with
    transaction =
      {
        run =
          (fun ~operation repositories f ->
            ports.transaction.run ~operation repositories (fun scoped ->
                f (break scoped)));
      };
  }

let failing_member_write (write : Workspace_port.t -> Workspace_port.t)
    (scoped : Repository_set.t) =
  { scoped with workspace = write scoped.workspace }

let test_team_commit _ =
  let ports = Harness.ports () in
  let actor = create_actor ports in
  let workspace = service ports in
  let team =
    run
      (Workspace_service.create_team workspace ~actor (team_slug "platform") "Platform")
    |> unwrap
  in
  let members = run (ports.workspace.list_team_members team.id) |> unwrap in
  assert_equal
    [ (actor, Team_role.Owner) ]
    (List.map (fun (member : Team_member.t) -> (member.user_id, member.role)) members)

let test_team_rollback _ =
  let ports = Harness.ports () in
  let actor = create_actor ports in
  let workspace =
    service
      (breaking ports
         (failing_member_write (fun workspace ->
              {
                workspace with
                upsert_team_member =
                  (fun _ _ _ ->
                    App_effect.fail (App_error.Conflict "member write failed"));
              })))
  in
  let result =
    run (Workspace_service.create_team workspace ~actor (team_slug "broken") "Broken")
  in
  assert_equal (Error (App_error.Conflict "member write failed")) result;
  assert_equal (Ok None) (run (ports.workspace.find_team_by_slug (team_slug "broken")));
  assert_equal (Ok []) (run (ports.workspace.list_teams_for_user actor))

let test_project_commit _ =
  let ports = Harness.ports () in
  let actor = create_actor ports in
  let workspace = service ports in
  let team =
    run
      (Workspace_service.create_team workspace ~actor (team_slug "platform") "Platform")
    |> unwrap
  in
  let project =
    run
      (Workspace_service.create_project workspace ~actor team.id (project_slug "site")
         "Site" None)
    |> unwrap
  in
  let members = run (ports.workspace.list_project_members project.id) |> unwrap in
  assert_equal
    [ (actor, Team_role.Owner) ]
    (List.map
       (fun (member : Project_member.t) -> (member.user_id, member.role))
       members)

let test_project_rollback _ =
  let ports = Harness.ports () in
  let actor = create_actor ports in
  let workspace =
    service
      (breaking ports
         (failing_member_write (fun workspace ->
              {
                workspace with
                upsert_project_member =
                  (fun _ _ _ ->
                    App_effect.fail (App_error.Conflict "member write failed"));
              })))
  in
  (* The team is written in its own transaction and stays committed. *)
  let team =
    run
      (Workspace_service.create_team workspace ~actor (team_slug "platform") "Platform")
    |> unwrap
  in
  let result =
    run
      (Workspace_service.create_project workspace ~actor team.id (project_slug "site")
         "Site" None)
  in
  assert_equal (Error (App_error.Conflict "member write failed")) result;
  assert_equal (Ok None)
    (run (ports.workspace.find_project_by_slug (project_slug "site")))

let () =
  run_test_tt_main
    ("workspace transaction"
    >::: [
           "team commits with its owner" >:: test_team_commit;
           "team rolls back when the owner write fails" >:: test_team_rollback;
           "project commits with its owner" >:: test_project_commit;
           "project rolls back when the owner write fails" >:: test_project_rollback;
         ])
