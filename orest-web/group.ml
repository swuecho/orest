(* Shared route prefixes, tags, and an error policy for a group of endpoints. *)

type t = { prefix : string list; tags : string list; policy : Policy.t option }

(* A literal prefix has no parameters, so prepending it leaves the handler type alone.
   Building it here validates the segments when the group is made. *)
let prefix_route segments = List.fold_left Route.( / ) Route.root segments

let make ?(prefix = []) ?(tags = []) ?policy () =
  ignore (prefix_route prefix);
  { prefix; tags; policy }

let merge group tags policy route =
  match group with
  | None -> (tags, policy, route)
  | Some group ->
      ( Some (Option.value tags ~default:group.tags),
        (match policy with Some policy -> Some policy | None -> group.policy),
        Route.scope (prefix_route group.prefix) route )

module Internal = struct
  let merge = merge
end
