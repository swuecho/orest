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

type t = {
  me : actor:User_id.t -> me App_effect.t;
  create_team : actor:User_id.t -> Team_slug.t -> string -> Team.t App_effect.t;
  list_teams : actor:User_id.t -> Team.t list App_effect.t;
  get_team : actor:User_id.t -> Team_id.t -> Team.t App_effect.t;
  update_team : actor:User_id.t -> Team_id.t -> string -> Team.t App_effect.t;
  delete_team : actor:User_id.t -> Team_id.t -> unit App_effect.t;
  list_team_members : actor:User_id.t -> Team_id.t -> Team_member.t list App_effect.t;
  list_team_users : actor:User_id.t -> Team_id.t -> User_summary.t list App_effect.t;
  upsert_team_member :
    actor:User_id.t -> Team_id.t -> User_id.t -> Team_role.t -> unit App_effect.t;
  remove_team_member : actor:User_id.t -> Team_id.t -> User_id.t -> unit App_effect.t;
  create_project :
    actor:User_id.t ->
    Team_id.t ->
    Project_slug.t ->
    string ->
    string option ->
    Project.t App_effect.t;
  list_projects : actor:User_id.t -> Project.t list App_effect.t;
  list_team_projects : actor:User_id.t -> Team_id.t -> Project.t list App_effect.t;
  get_project : actor:User_id.t -> Project_id.t -> Project.t App_effect.t;
  update_project :
    actor:User_id.t -> Project_id.t -> string -> string option -> Project.t App_effect.t;
  delete_project : actor:User_id.t -> Project_id.t -> unit App_effect.t;
  list_project_members :
    actor:User_id.t -> Project_id.t -> Project_member.t list App_effect.t;
  list_project_users :
    actor:User_id.t -> Project_id.t -> User_summary.t list App_effect.t;
  upsert_project_member :
    actor:User_id.t -> Project_id.t -> User_id.t -> Team_role.t -> unit App_effect.t;
  remove_project_member :
    actor:User_id.t -> Project_id.t -> User_id.t -> unit App_effect.t;
  list_project_tags :
    actor:User_id.t -> Project_id.t -> Project_tag.t list App_effect.t;
  upsert_project_tag :
    actor:User_id.t ->
    Project_id.t ->
    Tag_name.t ->
    tag_input ->
    Project_tag.t App_effect.t;
  delete_project_tag :
    actor:User_id.t -> Project_id.t -> Tag_name.t -> unit App_effect.t;
}

let rec traverse f = function
  | [] -> App_effect.return []
  | head :: tail ->
      let* value = f head in
      let* values = traverse f tail in
      App_effect.return (value :: values)

let create ~(transaction : Transaction_port.t) ~(repositories : Repository_set.t) =
  let workspace = repositories.workspace in
  let require_team ~actor ~team ~min_role =
    let* role = workspace.team_role actor team in
    match role with
    | Some role when Team_role.rank role >= Team_role.rank min_role ->
        App_effect.return role
    | Some _ -> App_effect.fail (App_error.Forbidden "team")
    | None -> App_effect.fail (App_error.Not_found "team")
  in
  let require_project ~actor ~project ~min_role =
    let* role = workspace.project_role actor project in
    match role with
    | Some role when Team_role.rank role >= Team_role.rank min_role ->
        App_effect.return role
    | Some _ -> App_effect.fail (App_error.Forbidden "project")
    | None -> App_effect.fail (App_error.Not_found "project")
  in
  let me ~actor =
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
  in
  let create_team ~actor slug name =
    transaction.run ~operation:"CreateTeam" repositories (fun repositories ->
        let* team =
          repositories.workspace.create_team { slug; name; created_by = actor }
        in
        let* () =
          repositories.workspace.upsert_team_member team.id actor Team_role.Owner
        in
        App_effect.return team)
  in
  let list_teams ~actor = workspace.list_teams_for_user actor in
  let get_team ~actor team_id =
    let* _ = require_team ~actor ~team:team_id ~min_role:Team_role.Viewer in
    Application_result.required ~resource:"team" (workspace.find_team team_id)
  in
  let update_team ~actor team_id name =
    let* _ = require_team ~actor ~team:team_id ~min_role:Team_role.Admin in
    Application_result.required ~resource:"team" (workspace.update_team team_id name)
  in
  let delete_team ~actor team_id =
    let* _ = require_team ~actor ~team:team_id ~min_role:Team_role.Owner in
    workspace.delete_team team_id
  in
  let list_team_members ~actor team_id =
    let* _ = require_team ~actor ~team:team_id ~min_role:Team_role.Viewer in
    workspace.list_team_members team_id
  in
  let list_team_users ~actor team_id =
    let* _ = require_team ~actor ~team:team_id ~min_role:Team_role.Viewer in
    workspace.list_team_users team_id
  in
  let upsert_team_member ~actor team_id user_id role =
    let* _ = require_team ~actor ~team:team_id ~min_role:Team_role.Admin in
    workspace.upsert_team_member team_id user_id role
  in
  let remove_team_member ~actor team_id user_id =
    let* _ = require_team ~actor ~team:team_id ~min_role:Team_role.Admin in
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
    | Some member when Team_role.equal member.role Team_role.Owner && owner_count <= 1
      ->
        App_effect.fail (App_error.Conflict "a team must keep at least one owner")
    | _ -> workspace.remove_team_member team_id user_id
  in
  let create_project ~actor team_id slug name description =
    let* _ = require_team ~actor ~team:team_id ~min_role:Team_role.Admin in
    transaction.run ~operation:"CreateProject" repositories (fun repositories ->
        let* project =
          repositories.workspace.create_project
            { team_id; slug; name; description; created_by = actor }
        in
        let* () =
          repositories.workspace.upsert_project_member project.id actor
            Team_role.Owner
        in
        App_effect.return project)
  in
  let list_projects ~actor = workspace.list_projects_for_user actor in
  let list_team_projects ~actor team_id =
    let* _ = require_team ~actor ~team:team_id ~min_role:Team_role.Viewer in
    let+ projects = workspace.list_projects_for_user actor in
    List.filter
      (fun (project : Project.t) -> Team_id.equal project.team_id team_id)
      projects
  in
  let get_project ~actor project_id =
    let* _ = require_project ~actor ~project:project_id ~min_role:Team_role.Viewer in
    Application_result.required ~resource:"project" (workspace.find_project project_id)
  in
  let update_project ~actor project_id name description =
    let* _ = require_project ~actor ~project:project_id ~min_role:Team_role.Admin in
    Application_result.required ~resource:"project"
      (workspace.update_project project_id { name; description })
  in
  let delete_project ~actor project_id =
    let* _ = require_project ~actor ~project:project_id ~min_role:Team_role.Admin in
    workspace.delete_project project_id
  in
  let list_project_members ~actor project_id =
    let* _ = require_project ~actor ~project:project_id ~min_role:Team_role.Viewer in
    workspace.list_project_members project_id
  in
  let list_project_users ~actor project_id =
    let* _ = require_project ~actor ~project:project_id ~min_role:Team_role.Viewer in
    workspace.list_project_users project_id
  in
  let upsert_project_member ~actor project_id user_id role =
    let* _ = require_project ~actor ~project:project_id ~min_role:Team_role.Admin in
    workspace.upsert_project_member project_id user_id role
  in
  let remove_project_member ~actor project_id user_id =
    let* _ = require_project ~actor ~project:project_id ~min_role:Team_role.Admin in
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
    | Some member when Team_role.equal member.role Team_role.Owner && owner_count <= 1
      ->
        App_effect.fail (App_error.Conflict "a project must keep at least one owner")
    | _ -> workspace.remove_project_member project_id user_id
  in
  let list_project_tags ~actor project_id =
    let* _ = require_project ~actor ~project:project_id ~min_role:Team_role.Viewer in
    workspace.list_project_tags project_id
  in
  let upsert_project_tag ~actor project_id tag (input : tag_input) =
    let* _ = require_project ~actor ~project:project_id ~min_role:Team_role.Admin in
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
  in
  let delete_project_tag ~actor project_id tag =
    let* _ = require_project ~actor ~project:project_id ~min_role:Team_role.Admin in
    workspace.delete_project_tag project_id tag
  in
  {
    me;
    create_team;
    list_teams;
    get_team;
    update_team;
    delete_team;
    list_team_members;
    list_team_users;
    upsert_team_member;
    remove_team_member;
    create_project;
    list_projects;
    list_team_projects;
    get_project;
    update_project;
    delete_project;
    list_project_members;
    list_project_users;
    upsert_project_member;
    remove_project_member;
    list_project_tags;
    upsert_project_tag;
    delete_project_tag;
  }
