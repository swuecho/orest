(* Shared route prefixes, tags, and an error policy for a group of endpoints. The public
   constructor is re-exported from {!Endpoint}. *)

open Endpoint_policy

type group = { prefix : string list; tags : string list; policy : policy option }

let group ?(prefix = []) ?(tags = []) ?policy () =
  ignore (Route.prefix prefix Route.root);
  { prefix; tags; policy }

let grouped group tags policy route =
  match group with
  | None -> (tags, policy, route)
  | Some group ->
      ( Some (Option.value tags ~default:group.tags),
        (match policy with Some policy -> Some policy | None -> group.policy),
        Route.prefix group.prefix route )
