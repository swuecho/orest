open Todo_backend_domain
open OUnit2

let user_id value = User_id.of_int64 value
let article_id value = Article_id.of_int64 value
let comment_id value = Comment_id.of_int64 value

let valid parse value =
  match parse value with Ok parsed -> parsed | Error message -> invalid_arg message

let profile id username : Realworld_profile.t =
  { id; username = valid Username.parse username; bio = None; image = None }

let article ~id ~(author : Realworld_profile.t) : Realworld_article.t =
  {
    id;
    slug = Slug.of_title "Clean Architecture";
    title = valid Article_title.parse "Clean Architecture";
    description = valid Article_description.parse "Domain authorization";
    body = valid Article_body.parse "Keep pure rules in the domain.";
    tag_list = [];
    created_at = Ptime.epoch;
    updated_at = Ptime.epoch;
    favorites_count = 0L;
    author_id = author.id;
  }

let comment ~id ~article_id ~author : Realworld_comment.t =
  {
    id;
    article_id;
    author_id = author.Realworld_profile.id;
    body = valid Comment_body.parse "A comment";
    created_at = Ptime.epoch;
    updated_at = Ptime.epoch;
  }

let test_article_modification _ =
  let owner_id = user_id 1L in
  let other_id = user_id 2L in
  let value = article ~id:(article_id 10L) ~author:(profile owner_id "owner") in
  OUnit2.assert_bool "owner may modify article"
    (Realworld_article.can_be_modified_by owner_id value);
  OUnit2.assert_bool "non-owner may not modify article"
    (not (Realworld_article.can_be_modified_by other_id value))

let test_comment_article_membership _ =
  let owner = profile (user_id 1L) "owner" in
  let first_article = article ~id:(article_id 10L) ~author:owner in
  let second_article = article ~id:(article_id 11L) ~author:owner in
  let value = comment ~id:(comment_id 20L) ~article_id:first_article.id ~author:owner in
  OUnit2.assert_bool "comment belongs to its article"
    (Realworld_comment.belongs_to_article first_article value);
  OUnit2.assert_bool "comment does not belong to another article"
    (not (Realworld_comment.belongs_to_article second_article value))

let test_comment_deletion _ =
  let owner_id = user_id 1L in
  let other_id = user_id 2L in
  let owner = profile owner_id "owner" in
  let value = comment ~id:(comment_id 20L) ~article_id:(article_id 10L) ~author:owner in
  OUnit2.assert_bool "author may delete comment"
    (Realworld_comment.can_be_deleted_by owner_id value);
  OUnit2.assert_bool "non-author may not delete comment"
    (not (Realworld_comment.can_be_deleted_by other_id value))

let test_role_capability_matrix _ =
  let allow role capability = Access.allows role capability in
  assert_bool "viewer may view" (allow Team_role.Viewer Capability.View);
  assert_bool "viewer may not create"
    (not (allow Team_role.Viewer Capability.Create_entry));
  assert_bool "member may create" (allow Team_role.Member Capability.Create_entry);
  assert_bool "member may move a normal tag"
    (allow Team_role.Member Capability.Move_tag);
  assert_bool "member may not move a protected tag"
    (not (allow Team_role.Member Capability.Move_protected_tag));
  assert_bool "admin may move a protected tag"
    (allow Team_role.Admin Capability.Move_protected_tag);
  assert_bool "admin may manage members"
    (allow Team_role.Admin Capability.Manage_members);
  assert_bool "admin may not delete the project"
    (not (allow Team_role.Admin Capability.Manage_project));
  assert_bool "owner may delete the project"
    (allow Team_role.Owner Capability.Manage_project)

let test_role_order _ =
  assert_equal ~printer:Team_role.to_string Team_role.Admin
    (Team_role.max Team_role.Viewer Team_role.Admin);
  assert_equal ~printer:Team_role.to_string Team_role.Owner
    (Team_role.max Team_role.Owner Team_role.Member);
  assert_bool "ranks are ordered"
    (Team_role.rank Team_role.Viewer < Team_role.rank Team_role.Member
    && Team_role.rank Team_role.Member < Team_role.rank Team_role.Admin
    && Team_role.rank Team_role.Admin < Team_role.rank Team_role.Owner)

let () =
  OUnit2.run_test_tt_main
    ("domain authorization"
    >::: [
           "article modification" >:: test_article_modification;
           "comment article membership" >:: test_comment_article_membership;
           "comment deletion" >:: test_comment_deletion;
           "role capability matrix" >:: test_role_capability_matrix;
           "role order" >:: test_role_order;
         ])
