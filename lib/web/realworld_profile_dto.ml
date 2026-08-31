type profile = {
  username : string;
  bio : string option; [@openapi.required]
  image : string option; [@openapi.required]
  following : bool;
}
[@@deriving to_yojson, openapi_schema] [@@openapi.component "Profile"]

type response = { profile : profile }
[@@deriving to_yojson, openapi_schema] [@@openapi.component "ProfileResponse"]

let of_view (view : Realworld_profile_view.t) =
  let profile = view.profile in
  {
    username = Username.to_string profile.username;
    bio = profile.bio;
    image = profile.image;
    following = view.following;
  }

let response profile = response_to_yojson { profile = of_view profile }

let response_codec =
  Api_codec.Response.make ~schema:response_openapi_schema ~encode:response
