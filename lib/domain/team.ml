(* A team is a domain value and, for the API, its own wire type: the derivers below
   produce the JSON codec and the OpenAPI schema from this one record. Each identifier
   contributes its branded component and the timestamp its format through its own codec,
   so the response needs no separate DTO or conversion. *)

type t = {
  id : Team_id.t;
  slug : Team_slug.t;
  name : string;
  is_personal : bool;
  created_by : User_id.t;
  created_at : Timestamp.t;
}
[@@deriving yojson, openapi_schema]
[@@openapi.component "Team"]
[@@openapi.rename_all "camelCase"]
