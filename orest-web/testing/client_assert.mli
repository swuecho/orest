(** Assertions over typed {!Orest_web_client.Client} call results, independent of a test
    runner. Failures raise [Failure] with a diagnostic formatting the client error. *)

val ok : ('a, Orest_web_client.Client.error) result -> 'a
(** Unwrap a successful client result, or fail with the formatted
    {!Orest_web_client.Client.error}. *)

val status : int -> ('a, Orest_web_client.Client.error) result -> unit
(** Assert that a client call failed with the expected HTTP status code. *)

val error_code : int -> string -> ('a, Orest_web_client.Client.error) result -> unit
(** Assert that a client call failed with the expected HTTP status and machine-readable
    error [code]. *)

val validation :
  field:string -> string -> ('a, Orest_web_client.Client.error) result -> unit
(** Assert that a client call failed with HTTP 422 and a validation detail pairing
    [field] with the expected message. *)
