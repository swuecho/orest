(* Tags and an error policy shared by a group of endpoints. *)

type t = { tags : string list; policy : Error_policy.t option }

let make ?(tags = []) ?policy () = { tags; policy }

module Internal = struct
  let tags group tags =
    match (tags, group) with
    | Some tags, _ -> tags
    | None, Some group -> group.tags
    | None, None -> []

  let policy group policy =
    match (policy, group) with
    | Some policy, _ -> policy
    | None, Some { policy = Some policy; _ } -> policy
    | None, _ -> Error_policy.make ()
end
