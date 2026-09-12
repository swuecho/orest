(* PostgreSQL implementation of the workspace port: teams, projects, membership,
   roles, and the tag catalogue. Effective project role is the greater of the team
   role and any project-level override. *)

open App_effect.Syntax

let parse_role ~operation role =
  Stored_value.parse ~operation ~field:"role" Team_role.of_string role

let decode_team ~operation (row : Queries.team_row) : (Team.t, App_error.t) result =
  let open Result.Syntax in
  let+ slug = Stored_value.parse ~operation ~field:"slug" Team_slug.parse row.slug in
  ({
     id = Team_id.of_int64 row.id;
     slug;
     name = row.name;
     is_personal = row.is_personal;
     created_by = User_id.of_int64 row.created_by;
     created_at = row.created_at;
   }
    : Team.t)

let decode_project ~operation (row : Queries.project_row) :
    (Project.t, App_error.t) result =
  let open Result.Syntax in
  let+ slug = Stored_value.parse ~operation ~field:"slug" Project_slug.parse row.slug in
  ({
     id = Project_id.of_int64 row.id;
     team_id = Team_id.of_int64 row.team_id;
     slug;
     name = row.name;
     description = row.description;
     created_by = User_id.of_int64 row.created_by;
     created_at = row.created_at;
     archived_at = row.archived_at;
   }
    : Project.t)

let decode_team_member ~operation (row : Queries.ListTeamMembers.row) :
    (Team_member.t, App_error.t) result =
  let open Result.Syntax in
  let+ role = parse_role ~operation row.role in
  ({
     team_id = Team_id.of_int64 row.team_id;
     user_id = User_id.of_int64 row.user_id;
     role;
     created_at = row.created_at;
   }
    : Team_member.t)

let decode_project_member ~operation (row : Queries.ListProjectMembers.row) :
    (Project_member.t, App_error.t) result =
  let open Result.Syntax in
  let+ role = parse_role ~operation row.role in
  ({
     project_id = Project_id.of_int64 row.project_id;
     user_id = User_id.of_int64 row.user_id;
     role;
     created_at = row.created_at;
   }
    : Project_member.t)

let decode_user_summary ~operation (row : Queries.list_team_users_row) :
    (User_summary.t, App_error.t) result =
  let open Result.Syntax in
  let+ username =
    Stored_value.parse ~operation ~field:"username" Username.parse row.username
  in
  ({ id = User_id.of_int64 row.id; username; image = row.image } : User_summary.t)

let decode_project_tag ~operation (row : Queries.ListProjectTags.row) :
    (Project_tag.t, App_error.t) result =
  let open Result.Syntax in
  let+ name = Stored_value.parse ~operation ~field:"name" Tag_name.parse row.name in
  ({
     project_id = Project_id.of_int64 row.project_id;
     name;
     display_name = row.display_name;
     color = row.color;
     protected = row.protected;
     position = Int32.to_int row.position;
     created_by = Option.map User_id.of_int64 row.created_by;
     created_at = row.created_at;
   }
    : Project_tag.t)

let create (database : Database.t) : Workspace_port.t =
  let ensure_default_project user_id =
    let user = User_id.to_int64 user_id in
    let operation = "EnsureDefaultProject" in
    let transaction =
      Database.with_transaction ~operation database (fun db ->
          let open Lwt_result.Syntax in
          let* projects = Queries.ListProjectsForUser.execute db { user_id = user } in
          match projects with
          | (project : Queries.project_row) :: _ -> Lwt_result.return project.id
          | [] -> (
              (* Dev/demo default: new users join the shared project so everyone sees
                 the same data. Make this configurable before a real deployment. *)
              let* shared = Queries.GetProjectBySlug.execute db { slug = "default" } in
              match shared with
              | (project : Queries.project_row) :: _ ->
                  let* () =
                    Queries.AddProjectMember.execute db
                      { project_id = project.id; user_id = user; role = "member" }
                  in
                  Lwt_result.return project.id
              | [] ->
                  let* team =
                    Queries.CreateTeam.execute db
                      {
                        slug = Printf.sprintf "u-%Ld" user;
                        name = "Personal";
                        is_personal = true;
                        created_by = user;
                      }
                  in
                  let* () =
                    Queries.AddTeamMember.execute db
                      { team_id = team.id; user_id = user; role = "owner" }
                  in
                  let* project =
                    Queries.CreateProject.execute db
                      {
                        team_id = team.id;
                        slug = Printf.sprintf "main-%Ld" user;
                        name = "Main";
                        description = None;
                        created_by = user;
                      }
                  in
                  let* () =
                    Queries.AddProjectMember.execute db
                      { project_id = project.id; user_id = user; role = "owner" }
                  in
                  Lwt_result.return project.id))
    in
    let+ project_id = transaction in
    Project_id.of_int64 project_id
  in
  let project_role user_id project_id =
    let user = User_id.to_int64 user_id in
    let project = Project_id.to_int64 project_id in
    let operation = "ProjectRole" in
    let* project_row =
      Database.execute_first database Queries.GetProjectById.query { id = project }
        ~decode:(fun row -> Ok row)
    in
    match project_row with
    | None -> App_effect.return None
    | Some (project_row : Queries.project_row) ->
        let* team_row =
          Database.execute_first database Queries.GetTeamRole.query
            { team_id = project_row.team_id; user_id = user } ~decode:(fun row ->
              Ok row)
        in
        let* membership_row =
          Database.execute_first database Queries.GetProjectRole.query
            { project_id = project; user_id = user } ~decode:(fun row -> Ok row)
        in
        let team =
          Option.map (fun (row : Queries.GetTeamRole.row) -> row.role) team_row
        in
        let membership =
          Option.map (fun (row : Queries.GetProjectRole.row) -> row.role) membership_row
        in
        let to_option = function
          | None -> Ok None
          | Some role -> Result.map Option.some (parse_role ~operation role)
        in
        let combine =
          let open Result.Syntax in
          let+ team = to_option team and+ membership = to_option membership in
          match (team, membership) with
          | None, None -> None
          | Some role, None | None, Some role -> Some role
          | Some left, Some right -> Some (Team_role.max left right)
        in
        App_effect.of_result combine
  in
  let project_tag_protected project_id tag =
    let project = Project_id.to_int64 project_id in
    let name = Tag_name.to_string tag in
    let+ tags =
      Database.execute_list database Queries.ListProjectTags.query
        { project_id = project } ~decode:(fun row -> Ok row)
    in
    List.exists
      (fun (row : Queries.ListProjectTags.row) ->
        String.equal row.name name && row.protected)
      tags
  in
  let create_team (request : Workspace_port.new_team) =
    let operation = Queries.CreateTeam.operation in
    let conflict =
      Postgres_error.known_conflict ~constraints:[ ("teams_slug_key", "team") ]
    in
    let transaction =
      Database.with_transaction ~operation database (fun db ->
          let open Lwt_result.Syntax in
          let* team =
            Queries.CreateTeam.execute db
              {
                slug = Team_slug.to_string request.slug;
                name = request.name;
                is_personal = false;
                created_by = User_id.to_int64 request.created_by;
              }
          in
          let+ () =
            Queries.AddTeamMember.execute db
              {
                team_id = team.id;
                user_id = User_id.to_int64 request.created_by;
                role = "owner";
              }
          in
          team)
      |> App_effect.map_error conflict
    in
    let* row = transaction in
    App_effect.of_result (decode_team ~operation row)
  in
  let find_team team_id =
    Database.execute_first database Queries.GetTeamById.query
      { id = Team_id.to_int64 team_id }
      ~decode:(decode_team ~operation:Queries.GetTeamById.operation)
  in
  let find_team_by_slug slug =
    Database.execute_first database Queries.GetTeamBySlug.query
      { slug = Team_slug.to_string slug }
      ~decode:(decode_team ~operation:Queries.GetTeamBySlug.operation)
  in
  let list_teams_for_user user_id =
    Database.execute_list database Queries.ListTeamsForUser.query
      { user_id = User_id.to_int64 user_id }
      ~decode:(decode_team ~operation:Queries.ListTeamsForUser.operation)
  in
  let update_team team_id name =
    Database.execute_first database Queries.UpdateTeam.query
      { name; id = Team_id.to_int64 team_id }
      ~decode:(decode_team ~operation:Queries.UpdateTeam.operation)
  in
  let delete_team team_id =
    Database.execute database Queries.DeleteTeam.query { id = Team_id.to_int64 team_id }
  in
  let team_role user_id team_id =
    let+ row =
      Database.execute_first database Queries.GetTeamRole.query
        { team_id = Team_id.to_int64 team_id; user_id = User_id.to_int64 user_id }
        ~decode:(fun row -> Ok row)
    in
    match row with
    | None -> None
    | Some (row : Queries.GetTeamRole.row) ->
        Result.to_option (Team_role.of_string row.role)
  in
  let list_team_members team_id =
    Database.execute_list database Queries.ListTeamMembers.query
      { team_id = Team_id.to_int64 team_id }
      ~decode:(decode_team_member ~operation:Queries.ListTeamMembers.operation)
  in
  let list_team_users team_id =
    Database.execute_list database Queries.ListTeamUsers.query
      { team_id = Team_id.to_int64 team_id }
      ~decode:(decode_user_summary ~operation:Queries.ListTeamUsers.operation)
  in
  let upsert_team_member team_id user_id role =
    Database.execute database Queries.AddTeamMember.query
      {
        team_id = Team_id.to_int64 team_id;
        user_id = User_id.to_int64 user_id;
        role = Team_role.to_string role;
      }
  in
  let remove_team_member team_id user_id =
    Database.execute database Queries.RemoveTeamMember.query
      { team_id = Team_id.to_int64 team_id; user_id = User_id.to_int64 user_id }
  in
  let create_project (request : Workspace_port.new_project) =
    let operation = Queries.CreateProject.operation in
    let conflict =
      Postgres_error.known_conflict ~constraints:[ ("projects_slug_key", "project") ]
    in
    let transaction =
      Database.with_transaction ~operation database (fun db ->
          let open Lwt_result.Syntax in
          let* project =
            Queries.CreateProject.execute db
              {
                team_id = Team_id.to_int64 request.team_id;
                slug = Project_slug.to_string request.slug;
                name = request.name;
                description = request.description;
                created_by = User_id.to_int64 request.created_by;
              }
          in
          let+ () =
            Queries.AddProjectMember.execute db
              {
                project_id = project.id;
                user_id = User_id.to_int64 request.created_by;
                role = "owner";
              }
          in
          project)
      |> App_effect.map_error conflict
    in
    let* row = transaction in
    App_effect.of_result (decode_project ~operation row)
  in
  let find_project project_id =
    Database.execute_first database Queries.GetProjectById.query
      { id = Project_id.to_int64 project_id }
      ~decode:(decode_project ~operation:Queries.GetProjectById.operation)
  in
  let find_project_by_slug slug =
    Database.execute_first database Queries.GetProjectBySlug.query
      { slug = Project_slug.to_string slug }
      ~decode:(decode_project ~operation:Queries.GetProjectBySlug.operation)
  in
  let list_projects_for_user user_id =
    Database.execute_list database Queries.ListProjectsForUser.query
      { user_id = User_id.to_int64 user_id }
      ~decode:(decode_project ~operation:Queries.ListProjectsForUser.operation)
  in
  let update_project project_id (update : Workspace_port.project_update) =
    Database.execute_first database Queries.UpdateProject.query
      {
        name = update.name;
        description = update.description;
        id = Project_id.to_int64 project_id;
      }
      ~decode:(decode_project ~operation:Queries.UpdateProject.operation)
  in
  let delete_project project_id =
    Database.execute database Queries.DeleteProject.query
      { id = Project_id.to_int64 project_id }
  in
  let list_project_members project_id =
    Database.execute_list database Queries.ListProjectMembers.query
      { project_id = Project_id.to_int64 project_id }
      ~decode:(decode_project_member ~operation:Queries.ListProjectMembers.operation)
  in
  let list_project_users project_id =
    Database.execute_list database Queries.ListProjectUsers.query
      { project_id = Project_id.to_int64 project_id }
      ~decode:(decode_user_summary ~operation:Queries.ListProjectUsers.operation)
  in
  let upsert_project_member project_id user_id role =
    Database.execute database Queries.AddProjectMember.query
      {
        project_id = Project_id.to_int64 project_id;
        user_id = User_id.to_int64 user_id;
        role = Team_role.to_string role;
      }
  in
  let remove_project_member project_id user_id =
    Database.execute database Queries.RemoveProjectMember.query
      {
        project_id = Project_id.to_int64 project_id;
        user_id = User_id.to_int64 user_id;
      }
  in
  let list_project_tags project_id =
    Database.execute_list database Queries.ListProjectTags.query
      { project_id = Project_id.to_int64 project_id }
      ~decode:(decode_project_tag ~operation:Queries.ListProjectTags.operation)
  in
  let upsert_project_tag project_id tag (update : Workspace_port.tag_update) author =
    Database.execute database Queries.UpsertProjectTag.query
      {
        project_id = Project_id.to_int64 project_id;
        name = Tag_name.to_string tag;
        display_name = update.display_name;
        color = update.color;
        protected = update.protected;
        position = Int32.of_int update.position;
        created_by = Some (User_id.to_int64 author);
      }
  in
  let delete_project_tag project_id tag =
    Database.execute database Queries.DeleteProjectTag.query
      { project_id = Project_id.to_int64 project_id; name = Tag_name.to_string tag }
  in
  {
    ensure_default_project;
    project_role;
    project_tag_protected;
    create_team;
    find_team;
    find_team_by_slug;
    list_teams_for_user;
    update_team;
    delete_team;
    team_role;
    list_team_members;
    list_team_users;
    upsert_team_member;
    remove_team_member;
    create_project;
    find_project;
    find_project_by_slug;
    list_projects_for_user;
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
