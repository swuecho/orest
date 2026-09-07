type profile = {
  username : string;
  bio : string option; [@openapi.required]
  image : string option; [@openapi.required]
  following : bool;
}
[@@deriving to_yojson, openapi_schema] [@@openapi.component "Profile"]

let of_view (view : Realworld_profile_view.t) =
  let profile = view.profile in
  {
    username = Username.to_string profile.username;
    bio = profile.bio;
    image = profile.image;
    following = view.following;
  }

let profile_codec =
  Api_codec.Response.make ~schema:profile_openapi_schema ~encode:profile_to_yojson
  |> Api_codec.Response.contramap of_view

let response_codec =
  Api_codec.Response.wrap ~key:"profile" ~component:"ProfileResponse" profile_codec

let response = Api_codec.Response.encode response_codec
let response_openapi_schema = Api_codec.Response.schema response_codec
