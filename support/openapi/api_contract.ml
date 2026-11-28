type http_method = [ `GET | `POST | `PUT | `PATCH | `DELETE ]
type parameter_location = [ `Path | `Query | `Header ]

type parameter = {
  name : string;
  location : parameter_location;
  required : bool;
  description : string option;
  schema : Yojson.Safe.t;
}

type response_header = {
  header_name : string;
  header_value : string;
  header_description : string option;
  header_schema : Yojson.Safe.t;
}

let json_media_types = [ "application/json" ]

type response = {
  status : string;
      (** A status code such as ["200"], or ["default"] for a response whose status the
          handler chooses. *)
  description : string;
  schema : Yojson.Safe.t option;
  media_types : string list;
      (** The media types [schema] is documented under, {!json_media_types} for a JSON
          body. Unused when [schema] is [None]. *)
  headers : response_header list;
}

type request_body = {
  schema : Yojson.Safe.t;
  required : bool;
  media_types : string list;
      (** The media types the body is accepted in, documented each with [schema]:
          {!json_media_types} for a JSON body. *)
}

type scheme_kind =
  | Header_token
      (** A custom [Authorization] scheme sent with the complete value, documented as an
          OpenAPI [apiKey] header scheme. *)
  | Http_bearer
      (** The standard [Authorization: Bearer <token>] form, documented as an OpenAPI
          HTTP bearer scheme so generated clients format the header themselves. *)
  | Cookie_token of string
      (** A credential sent in the cookie of this name, documented as an OpenAPI
          [apiKey] scheme [in: cookie]. *)

type security_scheme = {
  scheme_name : string;  (** The OpenAPI [securitySchemes] key, such as [TokenAuth]. *)
  scheme_kind : scheme_kind;
  header_scheme : string;
      (** The [Authorization] scheme clients send, such as [Token] or [Bearer]. Empty
          for [Cookie_token], whose cookie name the kind carries. *)
  description : string;
}

type security =
  | No_security
  | Required_token of security_scheme
  | Optional_token of security_scheme

type operation = {
  meth : http_method;
  path : string;
  tags : string list;
  summary : string;
  summary_explicit : bool;
  description : string option;
  operation_id : string;
  deprecated : bool;
  parameters : parameter list;
  request_body : request_body option;
  responses : response list;
  security : security;
}
