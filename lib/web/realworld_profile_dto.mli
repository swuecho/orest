type profile =
  { username : string;
    bio : string option;
    image : string option;
    following : bool }

val profile_openapi_schema : Yojson.Safe.t
val profile_to_yojson : profile -> Yojson.Safe.t
val response_openapi_schema : Yojson.Safe.t
val of_domain : Realworld.profile -> profile
val response : Realworld.profile -> Yojson.Safe.t
