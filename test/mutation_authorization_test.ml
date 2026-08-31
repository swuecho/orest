open OUnit2
open Todo_backend_domain
open Todo_backend_ports
open Todo_backend_application

let parsed parse value = Result.get_ok (parse value)
let owner = User_id.of_int64 1L
let other = User_id.of_int64 2L

let profile : Realworld_profile.t =
  { id = owner; username = parsed Username.parse "owner"; bio = None; image = None }

let article : Realworld_article.t =
  {
    id = Article_id.of_int64 10L;
    slug = Slug.of_title "article";
    title = parsed Article_title.parse "Article";
    description = parsed Article_description.parse "Description";
    body = parsed Article_body.parse "Body";
    tag_list = [];
    created_at = Ptime.epoch;
    updated_at = Ptime.epoch;
    favorites_count = 0L;
    author_id = owner;
  }

let article_view : Realworld_article_view.t =
  { article; author = { profile; following = false }; favorited = false }

let test_article_witness _context =
  (match Mutation_authorization.article ~actor:owner article_view with
  | Ok witness -> assert_equal owner (Mutation_authorization.article_actor witness)
  | Error _ -> assert_failure "owner should receive an authorization witness");
  assert_equal (Error (App_error.Forbidden "article"))
    (Mutation_authorization.article ~actor:other article_view)

let () =
  run_test_tt_main
    ("mutation authorization" >::: [ "article witness" >:: test_article_witness ])
