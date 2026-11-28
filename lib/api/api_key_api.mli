(** The machine-credential wire contract: minting, listing, and revoking API keys.

    One spec per operation, implemented by [Api_key_controller] and read by the contract
    tools. *)

val list_api_keys :
  unit -> ('r, 'r, 'ret, Api_key.t list, Api_key_dto.api_key list) Spec.no_body
(** List API keys. *)

val create_api_key :
  unit ->
  ( 'r,
    'r,
    'ret,
    Api_key_dto.create_request,
    Api_key_dto.create_request,
    Api_key.t * string,
    Api_key_dto.create_response )
  Spec.with_body
(** Create an API key. *)

val revoke_api_key :
  unit -> (Api_key_id.t -> 'r, 'r, 'ret, Api_key.t, Api_key_dto.api_key) Spec.no_body
(** Revoke an API key. *)
