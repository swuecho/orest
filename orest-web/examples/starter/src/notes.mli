(** A notes API: the smallest complete feature built on orest-web.

    Anyone may list and read notes; creating and deleting one requires the bearer token
    the application was started with. Notes live in memory, so the example needs no
    database. *)

type store
(** The notes, in memory. *)

val create_store : unit -> store

val endpoints : token:string -> store -> Orest_web.Endpoint.t list
(** Every notes endpoint. [token] is the one bearer token that may write. *)
