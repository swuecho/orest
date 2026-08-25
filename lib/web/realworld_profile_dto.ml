type profile = {
  username : string;
  bio : string option; [@openapi.required]
  image : string option; [@openapi.required]
  following : bool;
}
[@@deriving to_yojson, openapi_schema] [@@openapi.component "Profile"]

type response = { profile : profile }
[@@deriving to_yojson, openapi_schema] [@@openapi.component "ProfileResponse"]

let of_domain (profile : Realworld.profile) =
  {
    username = Username.to_string profile.username;
    bio = profile.bio;
    image = profile.image;
    following = profile.following;
  }

let response profile = response_to_yojson { profile = of_domain profile }
