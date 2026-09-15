(* A team is a domain value and, for the API, its own wire type: the derivers below
   produce the JSON codec and the OpenAPI schema from this one record. Each identifier
   contributes its branded component and the timestamp its format through its own codec,
   so the response needs no separate DTO or conversion. *)

type t = {
  id : Team_id.t;
  slug : Team_slug.t;
  name : string;
  is_personal : bool; [@key "isPersonal"]
  created_by : User_id.t; [@key "createdBy"]
  created_at : Timestamp.t; [@key "createdAt"]
}
[@@deriving to_yojson, openapi_schema] [@@openapi.component "Team"]

(* [ppx_deriving_yojson] names the codec of a [type t] [to_yojson]; the schema deriver
   names it [t_openapi_schema], so only that alias is needed for
   {!Api_codec.Response.of_module}. *)
let openapi_schema = t_openapi_schema
