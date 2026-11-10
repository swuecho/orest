(** Compare the contract with a committed snapshot, so a change that would break an
    existing client fails. *)

val run : baseline:string -> update:bool -> Api_contract.operation list -> int
(** The process exit status: [0] when nothing breaking changed (compatible changes are
    printed), [1] for a breaking change, [2] for a missing or unreadable baseline. With
    [update] the operations are written to [baseline] instead. *)
