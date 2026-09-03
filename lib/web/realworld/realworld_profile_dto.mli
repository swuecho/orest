type profile

val profile_openapi_schema : Yojson.Safe.t
val profile_to_yojson : profile -> Yojson.Safe.t
val response_openapi_schema : Yojson.Safe.t
val of_view : Realworld_profile_view.t -> profile
val response : Realworld_profile_view.t -> Yojson.Safe.t
val response_codec : Realworld_profile_view.t Api_codec.Response.t
