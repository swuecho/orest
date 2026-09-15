(** Compare two API contracts.

    The contract is the single description of the API, so a change to it can break
    clients. {!diff} classifies each difference between an earlier contract and the
    current one as [Breaking] (an existing client can stop working) or [Compatible], so
    a CI job can fail on the former. Only changes visible to a client are considered:
    tags, summaries, descriptions, response descriptions, and schema annotations that
    only affect the generated client (`x-brand`, `x-component-name`) are ignored. *)

type severity = Breaking | Compatible
type change = { severity : severity; operation_id : string; description : string }

val diff :
  old:Api_contract.operation list -> current:Api_contract.operation list -> change list
(** [diff ~old ~current] is every client-visible difference, sorted by operation id and
    then description. [Breaking] changes describe what a client must adapt to. *)

val is_breaking : change -> bool
val pp_change : Format.formatter -> change -> unit

(** {2 Snapshot}

    A JSON encoding of the client-visible parts of a contract, for storing a baseline in
    version control. Fields the diff ignores (tags, summaries, descriptions, response
    headers) are not written, and schemas are replaced by a digest, so the file stays
    small and stable. The digest strips the generated-client annotations (`x-brand`,
    `x-component-name`), so adding a brand does not churn the baseline. Because schemas
    are digested, a live contract must be passed through {!Snapshot.digest} before it is
    compared with a baseline. *)

module Snapshot : sig
  val to_yojson : Api_contract.operation list -> Yojson.Safe.t
  val of_yojson : Yojson.Safe.t -> (Api_contract.operation list, string) result

  val digest : Api_contract.operation list -> Api_contract.operation list
  (** [digest operations] replaces every schema with its digest, matching what
      {!to_yojson} writes and {!of_yojson} reads. Use it to bring a live contract into
      the same shape as a baseline before calling {!diff}. *)
end
