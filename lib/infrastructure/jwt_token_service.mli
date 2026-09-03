val create : now:(unit -> float) -> secret:string -> lifetime:float -> Token_service.t
(** [create ~now ~secret ~lifetime] issues HS256 tokens that expire [lifetime] seconds
    after [now ()] and verifies tokens signed with [secret]. *)
