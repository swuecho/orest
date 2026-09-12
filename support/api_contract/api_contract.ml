type http_method = [ `GET | `POST | `PUT | `PATCH | `DELETE ]
type parameter_location = [ `Path | `Query | `Header ]

type parameter = {
  name : string;
  location : parameter_location;
  required : bool;
  description : string option;
  schema : Yojson.Safe.t;
}

type response = { status : string; description : string; schema : Yojson.Safe.t option }

type scheme_kind =
  | Header_token
      (** A custom [Authorization] scheme sent with the complete value, documented as an
          OpenAPI [apiKey] header scheme. *)
  | Http_bearer
      (** The standard [Authorization: Bearer <token>] form, documented as an OpenAPI
          HTTP bearer scheme so generated clients format the header themselves. *)

type security_scheme = {
  scheme_name : string;  (** The OpenAPI [securitySchemes] key, such as [TokenAuth]. *)
  scheme_kind : scheme_kind;
  header_scheme : string;
      (** The [Authorization] scheme clients send, such as [Token] or [Bearer]. *)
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
  operation_id : string;
  parameters : parameter list;
  request_schema : Yojson.Safe.t option;
  responses : response list;
  security : security;
}
