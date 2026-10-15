open OUnit2

(* The workspace unit of work composes two repository writes through the domain
   transaction port. The in-memory transaction double snapshots the store, so a failed
   second write leaves neither a team nor a project behind. The PostgreSQL integration
   test proves the same guarantee for the real adapter. *)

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
let actor = User_id.of_int64 1L

let test_team_commit _ =
  let ports = Fake_ports.create () in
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
  let ports =
    Fake_ports.with_workspace
      (fun workspace ->
        {
          workspace with
          upsert_team_member =
            (fun _ _ _ -> App_effect.fail (App_error.Conflict "member write failed"));
        })
      (Fake_ports.create ())
  in
  let workspace = service ports in
  let result =
    run (Workspace_service.create_team workspace ~actor (team_slug "broken") "Broken")
  in
  assert_equal (Error (App_error.Conflict "member write failed")) result;
  assert_equal (Ok None) (run (ports.workspace.find_team_by_slug (team_slug "broken")));
  assert_equal (Ok []) (run (ports.workspace.list_teams_for_user actor))

let test_project_commit _ =
  let ports = Fake_ports.create () in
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
  let ports =
    Fake_ports.with_workspace
      (fun workspace ->
        {
          workspace with
          upsert_project_member =
            (fun _ _ _ -> App_effect.fail (App_error.Conflict "member write failed"));
        })
      (Fake_ports.create ())
  in
  let workspace = service ports in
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

let test_nested_rejected _ =
  let ports = Fake_ports.create () in
  let repositories = repositories ports in
  let result =
    run
      (ports.transaction.run ~operation:"outer" repositories (fun _ ->
           ports.transaction.run ~operation:"inner" repositories (fun _ ->
               App_effect.return ())))
  in
  assert_bool "nested transaction rejected" (Result.is_error result)

let () =
  run_test_tt_main
    ("workspace transaction"
    >::: [
           "team commits with its owner" >:: test_team_commit;
           "team rolls back when the owner write fails" >:: test_team_rollback;
           "project commits with its owner" >:: test_project_commit;
           "project rolls back when the owner write fails" >:: test_project_rollback;
           "nested transaction rejected" >:: test_nested_rejected;
         ])
