open App_effect.Syntax

type tag_input = {
  display_name : string option;
  color : string option;
  protected : bool;
  position : int;
}

type team_view = { team : Team.t; role : Team_role.t }
type project_view = { project : Project.t; role : Team_role.t option }
type me = { teams : team_view list; projects : project_view list }
type t = { transaction : Transaction_port.t; repositories : Repository_set.t }

let rec traverse f = function
  | [] -> App_effect.return []
  | head :: tail ->
      let* value = f head in
      let* values = traverse f tail in
      App_effect.return (value :: values)

let require_team service ~actor ~team ~min_role =
  let workspace = service.repositories.workspace in
  let* role = workspace.team_role actor team in
  match role with
  | Some role when Team_role.rank role >= Team_role.rank min_role ->
      App_effect.return role
  | Some _ -> App_effect.fail (App_error.Forbidden "team")
  | None -> App_effect.fail (App_error.Not_found "team")

let require_project service ~actor ~project ~min_role =
  let workspace = service.repositories.workspace in
  let* role = workspace.project_role actor project in
  match role with
  | Some role when Team_role.rank role >= Team_role.rank min_role ->
      App_effect.return role
  | Some _ -> App_effect.fail (App_error.Forbidden "project")
  | None -> App_effect.fail (App_error.Not_found "project")

let me service ~actor =
  let workspace = service.repositories.workspace in
  (* Provision the shared default project so a brand-new user always has a
     workspace to switch to. The registry routes do the same lazily. *)
  let* _ = workspace.ensure_default_project actor in
  let* teams = workspace.list_teams_for_user actor in
  let* projects = workspace.list_projects_for_user actor in
  let* teams =
    traverse
      (fun (team : Team.t) ->
        let+ role = workspace.team_role actor team.id in
        { team; role = Option.value role ~default:Team_role.Viewer })
      teams
  in
  let+ projects =
    traverse
      (fun (project : Project.t) ->
        let+ role = workspace.project_role actor project.id in
        { project; role })
      projects
  in
  { teams; projects }

let create_team { transaction; repositories; _ } ~actor slug name =
  transaction.run ~operation:"CreateTeam" repositories (fun repositories ->
      let* team =
        repositories.workspace.create_team { slug; name; created_by = actor }
      in
      let* () =
        repositories.workspace.upsert_team_member team.id actor Team_role.Owner
      in
      App_effect.return team)

let list_teams service ~actor =
  let workspace = service.repositories.workspace in
  workspace.list_teams_for_user actor

let get_team service ~actor team_id =
  let workspace = service.repositories.workspace in
  let* _ = require_team service ~actor ~team:team_id ~min_role:Team_role.Viewer in
  Application_result.required ~resource:"team" (workspace.find_team team_id)

let update_team service ~actor team_id name =
  let workspace = service.repositories.workspace in
  let* _ = require_team service ~actor ~team:team_id ~min_role:Team_role.Admin in
  Application_result.required ~resource:"team" (workspace.update_team team_id name)

let delete_team service ~actor team_id =
  let workspace = service.repositories.workspace in
  let* _ = require_team service ~actor ~team:team_id ~min_role:Team_role.Owner in
  workspace.delete_team team_id

let list_team_members service ~actor team_id =
  let workspace = service.repositories.workspace in
  let* _ = require_team service ~actor ~team:team_id ~min_role:Team_role.Viewer in
  workspace.list_team_members team_id

let list_team_users service ~actor team_id =
  let workspace = service.repositories.workspace in
  let* _ = require_team service ~actor ~team:team_id ~min_role:Team_role.Viewer in
  workspace.list_team_users team_id

let upsert_team_member service ~actor team_id user_id role =
  let workspace = service.repositories.workspace in
  let* _ = require_team service ~actor ~team:team_id ~min_role:Team_role.Admin in
  workspace.upsert_team_member team_id user_id role

let remove_team_member service ~actor team_id user_id =
  let workspace = service.repositories.workspace in
  let* _ = require_team service ~actor ~team:team_id ~min_role:Team_role.Admin in
  let* members = workspace.list_team_members team_id in
  let target =
    List.find_opt
      (fun (member : Team_member.t) -> User_id.equal member.user_id user_id)
      members
  in
  let owner_count =
    List.fold_left
      (fun count (member : Team_member.t) ->
        if Team_role.equal member.role Team_role.Owner then count + 1 else count)
      0 members
  in
  match target with
  | Some member when Team_role.equal member.role Team_role.Owner && owner_count <= 1 ->
      App_effect.fail (App_error.Conflict "a team must keep at least one owner")
  | _ -> workspace.remove_team_member team_id user_id

let create_project ({ transaction; repositories; _ } as service) ~actor team_id slug
    name description =
  let* _ = require_team service ~actor ~team:team_id ~min_role:Team_role.Admin in
  transaction.run ~operation:"CreateProject" repositories (fun repositories ->
      let* project =
        repositories.workspace.create_project
          { team_id; slug; name; description; created_by = actor }
      in
      let* () =
        repositories.workspace.upsert_project_member project.id actor Team_role.Owner
      in
      App_effect.return project)

let list_projects service ~actor =
  let workspace = service.repositories.workspace in
  workspace.list_projects_for_user actor

let list_team_projects service ~actor team_id =
  let workspace = service.repositories.workspace in
  let* _ = require_team service ~actor ~team:team_id ~min_role:Team_role.Viewer in
  let+ projects = workspace.list_projects_for_user actor in
  List.filter
    (fun (project : Project.t) -> Team_id.equal project.team_id team_id)
    projects

let get_project service ~actor project_id =
  let workspace = service.repositories.workspace in
  let* _ =
    require_project service ~actor ~project:project_id ~min_role:Team_role.Viewer
  in
  Application_result.required ~resource:"project" (workspace.find_project project_id)

let update_project service ~actor project_id name description =
  let workspace = service.repositories.workspace in
  let* _ =
    require_project service ~actor ~project:project_id ~min_role:Team_role.Admin
  in
  Application_result.required ~resource:"project"
    (workspace.update_project project_id { name; description })

let delete_project service ~actor project_id =
  let workspace = service.repositories.workspace in
  let* _ =
    require_project service ~actor ~project:project_id ~min_role:Team_role.Admin
  in
  workspace.delete_project project_id

let list_project_members service ~actor project_id =
  let workspace = service.repositories.workspace in
  let* _ =
    require_project service ~actor ~project:project_id ~min_role:Team_role.Viewer
  in
  workspace.list_project_members project_id

let list_project_users service ~actor project_id =
  let workspace = service.repositories.workspace in
  let* _ =
    require_project service ~actor ~project:project_id ~min_role:Team_role.Viewer
  in
  workspace.list_project_users project_id

let upsert_project_member service ~actor project_id user_id role =
  let workspace = service.repositories.workspace in
  let* _ =
    require_project service ~actor ~project:project_id ~min_role:Team_role.Admin
  in
  workspace.upsert_project_member project_id user_id role

let remove_project_member service ~actor project_id user_id =
  let workspace = service.repositories.workspace in
  let* _ =
    require_project service ~actor ~project:project_id ~min_role:Team_role.Admin
  in
  let* members = workspace.list_project_members project_id in
  let target =
    List.find_opt
      (fun (member : Project_member.t) -> User_id.equal member.user_id user_id)
      members
  in
  let owner_count =
    List.fold_left
      (fun count (member : Project_member.t) ->
        if Team_role.equal member.role Team_role.Owner then count + 1 else count)
      0 members
  in
  match target with
  | Some member when Team_role.equal member.role Team_role.Owner && owner_count <= 1 ->
      App_effect.fail (App_error.Conflict "a project must keep at least one owner")
  | _ -> workspace.remove_project_member project_id user_id

let list_project_tags service ~actor project_id =
  let workspace = service.repositories.workspace in
  let* _ =
    require_project service ~actor ~project:project_id ~min_role:Team_role.Viewer
  in
  workspace.list_project_tags project_id

let upsert_project_tag service ~actor project_id tag (input : tag_input) =
  let workspace = service.repositories.workspace in
  let* _ =
    require_project service ~actor ~project:project_id ~min_role:Team_role.Admin
  in
  let update : Workspace_port.tag_update =
    {
      display_name = input.display_name;
      color = input.color;
      protected = input.protected;
      position = input.position;
    }
  in
  let* () = workspace.upsert_project_tag project_id tag update actor in
  let* tags = workspace.list_project_tags project_id in
  Application_result.required ~resource:"tag"
    (App_effect.return
       (List.find_opt
          (fun (tag_row : Project_tag.t) -> Tag_name.equal tag_row.name tag)
          tags))

let delete_project_tag service ~actor project_id tag =
  let workspace = service.repositories.workspace in
  let* _ =
    require_project service ~actor ~project:project_id ~min_role:Team_role.Admin
  in
  workspace.delete_project_tag project_id tag
