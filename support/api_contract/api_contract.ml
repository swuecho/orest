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

type security_scheme = {
  scheme_name : string;  (** The OpenAPI [securitySchemes] key, such as [TokenAuth]. *)
  header_scheme : string;
      (** The [Authorization] scheme clients send, such as [Token]. *)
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
