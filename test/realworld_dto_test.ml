open OUnit2

let parsed parse value =
  match parse value with Ok value -> value | Error message -> assert_failure message

let profile : Realworld_profile.t =
  {
    id = User_id.of_int64 7L;
    username = parsed Username.parse "alice";
    bio = None;
    image = Some "avatar.png";
  }

let profile_view : Realworld_profile_view.t = { profile; following = true }

let article : Realworld_article.t =
  {
    id = Article_id.of_int64 11L;
    slug = parsed Slug.parse "typed-boundaries";
    title = parsed Article_title.parse "Typed boundaries";
    description = parsed Article_description.parse "DTO regression";
    body = parsed Article_body.parse "Full body";
    tag_list = List.map (parsed Article_tag.parse) [ "ocaml"; "api" ];
    created_at = Ptime.epoch;
    updated_at = Ptime.epoch;
    favorites_count = 3L;
    author_id = profile.id;
  }

let article_view : Realworld_article_view.t =
  { article; author = profile_view; favorited = true }

let assoc name = function
  | `Assoc fields -> List.assoc name fields
  | _ -> assert_failure (name ^ " is not an object")

let test_profile_json _ =
  assert_equal
    (`Assoc
       [
         ( "profile",
           `Assoc
             [
               ("username", `String "alice");
               ("bio", `Null);
               ("image", `String "avatar.png");
               ("following", `Bool true);
             ] );
       ])
    (Realworld_profile_dto.response profile_view)

let test_article_json _ =
  let json = Realworld_article_dto.response article_view |> assoc "article" in
  assert_equal (`String "typed-boundaries") (assoc "slug" json);
  assert_equal (`String "Full body") (assoc "body" json);
  assert_equal (`String "1970-01-01T00:00:00.000000-00:00") (assoc "createdAt" json);
  assert_equal (`Intlit "3") (assoc "favoritesCount" json);
  assert_equal `Null (json |> assoc "author" |> assoc "bio")

let test_article_summary_omits_body _ =
  let summary =
    Realworld_article_dto.list_response [ article_view ] 1L
    |> assoc "articles" |> Yojson.Safe.Util.to_list |> List.hd
  in
  assert_bool "article summaries must omit body"
    (match summary with
    | `Assoc fields -> not (List.mem_assoc "body" fields)
    | _ -> false)

let test_user_json _ =
  let user : Realworld.user =
    {
      id = profile.id;
      email = parsed Email.parse "alice@example.com";
      username = profile.username;
      bio = None;
      image = profile.image;
    }
  in
  let json = Realworld_user_dto.response user "token" |> assoc "user" in
  assert_equal (`String "alice@example.com") (assoc "email" json);
  assert_equal (`String "token") (assoc "token" json);
  assert_equal `Null (assoc "bio" json)

let test_comment_tags_and_errors _ =
  let comment : Realworld_comment.t =
    {
      id = Comment_id.of_int64 13L;
      article_id = article.id;
      author_id = profile.id;
      body = parsed Comment_body.parse "Nice";
      created_at = Ptime.epoch;
      updated_at = Ptime.epoch;
    }
  in
  let comment_view : Realworld_comment_view.t = { comment; author = profile_view } in
  assert_equal (`Intlit "13")
    (Realworld_comment_dto.response comment_view |> assoc "comment" |> assoc "id");
  assert_equal
    (`Assoc [ ("tags", `List [ `String "ocaml"; `String "api" ]) ])
    (Realworld_tag_dto.response [ "ocaml"; "api" ]);
  assert_equal
    (`Assoc [ ("errors", `Assoc [ ("title", `List [ `String "can't be blank" ]) ]) ])
    (Realworld_error_dto.one "title" "can't be blank")

let test_unknown_request_fields_are_rejected _ =
  let json =
    Yojson.Safe.from_string
      {|{"user":{"email":"alice@example.com","password":"secret","extra":true}}|}
  in
  assert_bool "the decoder must match additionalProperties=false"
    (Result.is_error (Realworld_user_dto.login_request_of_yojson json))

let test_missing_token_rendering _ =
  let response =
    Realworld_http.respond_error (Dream.request "") App_error.Missing_token
    |> Lwt_main.run
  in
  assert_equal 401 (Dream.status response |> Dream.status_to_int);
  assert_equal
    (`Assoc [ ("errors", `Assoc [ ("token", `List [ `String "is missing" ]) ]) ])
    (Dream.body response |> Lwt_main.run |> Yojson.Safe.from_string)

let suite =
  "realworld-dto"
  >::: [
         "profile JSON" >:: test_profile_json;
         "article JSON" >:: test_article_json;
         "article summary" >:: test_article_summary_omits_body;
         "user JSON" >:: test_user_json;
         "comment, tags, and errors" >:: test_comment_tags_and_errors;
         "unknown request fields" >:: test_unknown_request_fields_are_rejected;
         "missing token rendering" >:: test_missing_token_rendering;
       ]

let () = run_test_tt_main suite
